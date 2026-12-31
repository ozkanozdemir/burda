// Kurum yöneticisinin panelden çağırdığı işler.
//   provisionDevice (PROJE.md §3.4, §3.5 Cihaz ekle, R11): cihazın ürettiği anahtarı deviceSecrets'a yazar,
//     cihazın Auth hesabını açar ve parolasını bir kez döner. Anahtar yenilemede sürüm artmalıdır.
//     Cihaz sınıfa bağlı değildir: IT numara verir (etiket ve ağ adı burda-007), öğretmen dersten önce alıp yükler.
//   unlinkStudentAccount: yanlış numara yazan hesabı öğrenciden ayırır; öğrenci ardından claimStudentNo ile doğru numarayı yazar.
//     Öğrenci kendi hesabını da ayırabilir: numara doğrulanmadığı için (K1) başkasının numarasını almak isteyen
//     zaten yeni bir hesapla alabiliyor; kendi kendini ayırmak yeni bir açık yaratmaz.

import { randomBytes } from 'node:crypto';

import { FieldValue, Timestamp, type DocumentData, type Firestore } from 'firebase-admin/firestore';

import type { Caller } from './checkin.js';
import { refreshClaims, type AuthLike } from './claims.js';
import { CheckinError as ApiError } from './receipt.js';

/** provisionDevice'ın Auth'tan kullandıkları; testlerde sahtesi verilir. */
export interface DeviceAuth extends AuthLike {
  getUser(uid: string): Promise<{ email?: string; customClaims?: Record<string, unknown> }>;
  createUser(p: { uid: string; email: string; password: string }): Promise<unknown>;
  updateUser(uid: string, p: { password: string; disabled?: boolean }): Promise<unknown>;
}

const ID = /^[A-Za-z0-9_-]{1,100}$/;
const DEVICE_ID = /^[A-Za-z0-9_-]{3,40}$/;

function str(d: Record<string, unknown>, k: string, re: RegExp): string {
  const v = d[k];
  if (typeof v !== 'string' || !re.test(v)) throw new ApiError(`format:${k}`, 'invalid-argument');
  return v;
}

const roles = (c: Caller) => (Array.isArray(c.token.roles) ? (c.token.roles as unknown[]) : []);
const isAdmin = (c: Caller) => c.token.admin === true;
const instAdmin = (c: Caller, inst: string) => isAdmin(c) || (c.token.inst === inst && roles(c).includes('inst_admin'));

export interface ProvisionResult {
  deviceId: string;
  kv: number;
  /** IT numarası ve ondan gelen ağ adı; panel ağ adını ve şifresini USB ile cihaza yazar (`ap <ssid> <psk>`). */
  no: number;
  ssid: string;
  psk: string;
  /** Cihazın Auth hesabı: panel USB ile cihaza yazar, bir daha gösterilmez. */
  email: string;
  password: string;
  status: 'created' | 'rekeyed';
}

/** IT numarasından ağ adı: 7 → "burda-007". Etikete de bu yazılır. */
export const ssidOf = (no: number) => `burda-${String(no).padStart(3, '0')}`;

/**
 * Eski sürüme dönülmez: çalınan cihazın eski anahtarı yeniden geçerli olmasın. Kartın sayacı bir bayttır, 255'ten sonra
 * 1'e döner (firmware/src/token.cpp); yalnızca o adım kabul edilir, kayıtlı anahtarın kendisiyle değil.
 */
function checkKeyVersion(secret: DocumentData | undefined, kv: number, key: string): void {
  const cur = secret?.version;
  if (typeof cur !== 'number' || kv > cur || (cur === 255 && kv === 1 && key !== secret!.key)) return;
  throw new ApiError('kv', 'failed-precondition');
}

/**
 * İstek: { inst, deviceId, key (base64, 32 bayt, cihazın `key new` çıktısı), kv, no (IT numarası, 1–999), psk? (ağ şifresi, sabit) }.
 * Panel anahtarı yalnızca aktarır, saklamaz (PROJE.md §8).
 */
export async function provisionDeviceCore(
  db: Firestore,
  auth: DeviceAuth,
  caller: Caller | undefined,
  data: unknown,
): Promise<ProvisionResult> {
  if (!caller) throw new ApiError('auth', 'unauthenticated');
  const d = (data ?? {}) as Record<string, unknown>;
  const inst = str(d, 'inst', ID);
  if (!instAdmin(caller, inst)) throw new ApiError('role', 'permission-denied');
  const deviceId = str(d, 'deviceId', DEVICE_ID);
  const no = d.no;
  if (!Number.isInteger(no) || (no as number) < 1 || (no as number) > 999) throw new ApiError('format:no', 'invalid-argument');
  // WPA2 şifresi 8–63 yazdırılabilir ASCII karakter.
  if (d.psk !== undefined && (typeof d.psk !== 'string' || !/^[\x20-\x7E]{8,63}$/.test(d.psk))) throw new ApiError('format:psk', 'invalid-argument');
  const key = typeof d.key === 'string' ? Buffer.from(d.key, 'base64') : Buffer.alloc(0);
  if (key.length !== 32 || key.toString('base64') !== d.key) throw new ApiError('format:key', 'invalid-argument');
  const kv = d.kv;
  if (!Number.isInteger(kv) || (kv as number) < 1 || (kv as number) > 255) throw new ApiError('format:kv', 'invalid-argument');
  const ssid = ssidOf(no as number);

  const instRef = db.doc(`institutions/${inst}`);
  const networkRef = instRef.collection('network').doc('current');
  // Ön kontrol: reddedilecek istek Auth hesabı açmasın (işlem içinde yeniden bakılır).
  const [secret, sameNo] = await Promise.all([
    instRef.collection('deviceSecrets').doc(deviceId).get(),
    instRef.collection('devices').where('no', '==', no).get(),
  ]);
  // Bir numara tek cihazda: etiket ve ağ adı karışmasın.
  if (sameNo.docs.some((x) => x.id !== deviceId)) throw new ApiError('no-taken', 'failed-precondition');
  checkKeyVersion(secret.data(), kv as number, d.key as string);

  // Auth hesabı önce: setClaimsDevice tetikleyicisi belge yazılınca hesabı bulabilsin.
  const email = `${deviceId.toLowerCase()}@devices.burda`;
  const password = randomBytes(24).toString('base64url');
  let status: ProvisionResult['status'] = 'created';
  try {
    await auth.createUser({ uid: deviceId, email, password });
  } catch (e) {
    const code = (x: unknown) => (x as { code?: string }).code;
    if (code(e) !== 'auth/uid-already-exists' && code(e) !== 'auth/email-already-exists') throw e;
    // Var olan hesap bu cihazın hesabı olmalı: kişi hesabının ya da başka kurumun cihazının parolası sıfırlanmasın. E-posta
    // başka hesapta da olabilir (kimlikleri yalnızca büyük-küçük harfle ayrılan iki cihaz).
    const user = await auth.getUser(deviceId).catch((x) => {
      if (code(x) !== 'auth/user-not-found') throw x;
    });
    if (user?.email !== email) throw new ApiError('account', 'failed-precondition');
    const owner = user.customClaims?.inst;
    if (typeof owner === 'string' && owner !== inst) throw new ApiError('inst', 'failed-precondition');
    await auth.updateUser(deviceId, { password, disabled: false });
    status = 'rekeyed';
  }

  // Yoklama ağının şifresi sabittir ve veritabanında durur (network/current; uygulamalar oradan alır, K14).
  // İstekte verilirse o, yoksa cihazın kayıtlı şifresi korunur (devre dışı cihazınki deviceSecrets'ta durur, aşağıda);
  // hiç yoksa bir kez üretilir.
  // Numara, sürüm ve ağ listesi işlem içinde yeniden okunur: aynı anda iki kurulum aynı numarayı alamasın, ağ listesini
  // birbirinin üstüne yazmasın.
  const secretRef = instRef.collection('deviceSecrets').doc(deviceId);
  const psk = await db.runTransaction(async (tx) => {
    const [sec, same, net] = await Promise.all([
      tx.get(secretRef),
      tx.get(instRef.collection('devices').where('no', '==', no)),
      tx.get(networkRef),
    ]);
    if (same.docs.some((x) => x.id !== deviceId)) throw new ApiError('no-taken', 'failed-precondition');
    checkKeyVersion(sec.data(), kv as number, d.key as string);
    const list = (net.data()?.aps ?? []) as Record<string, unknown>[];
    const old = list.find((a) => a.deviceId === deviceId);
    const known = [d.psk, old?.psk, sec.data()?.psk].find((x) => typeof x === 'string') as string | undefined;
    const psk = known ?? randomBytes(9).toString('base64url');
    const aps = [...list.filter((a) => a.deviceId !== deviceId), { deviceId, no, ssid, psk }];
    tx.set(networkRef, { aps }, { merge: true });
    tx.set(secretRef, { key: d.key, version: kv, psk, createdAt: Timestamp.now() });
    tx.set(
      instRef.collection('devices').doc(deviceId),
      {
        name: ssid,
        no,
        ssid,
        roomId: FieldValue.delete(),
        enabled: true,
        disabledAt: FieldValue.delete(),
        keyVersion: kv,
        provisionedAt: Timestamp.now(),
        provisionedBy: caller.uid,
      },
      { merge: true },
    );
    return psk;
  });

  await refreshClaims(db, auth, deviceId, inst);
  return { deviceId, kv: kv as number, no: no as number, ssid, psk, email, password, status };
}

/**
 * Devre dışı ya da silinmiş cihazın ağı uygulamalara inmez: network/current'tan çıkar, şifresi deviceSecrets'ta kalır
 * (karttaki şifre değişmedi). Yeniden etkinleşince geri konur. Güncel belgeye bakar; geç ya da iki kez çalışsa da olur.
 */
export async function syncDeviceNetwork(db: Firestore, inst: string, deviceId: string): Promise<void> {
  const instRef = db.doc(`institutions/${inst}`);
  const networkRef = instRef.collection('network').doc('current');
  const secretRef = instRef.collection('deviceSecrets').doc(deviceId);
  await db.runTransaction(async (tx) => {
    const [dev, sec, net] = await tx.getAll(instRef.collection('devices').doc(deviceId), secretRef, networkRef);
    const list = (net.data()?.aps ?? []) as Record<string, unknown>[];
    const ap = list.find((a) => a.deviceId === deviceId);
    const d = dev.data();
    const on = d !== undefined && d.enabled !== false;
    if (!on && ap) {
      tx.set(networkRef, { aps: list.filter((a) => a !== ap) }, { merge: true });
      if (typeof ap.psk === 'string') tx.set(secretRef, { psk: ap.psk }, { merge: true });
    } else if (on && !ap && typeof d.no === 'number' && typeof sec.data()?.psk === 'string') {
      tx.set(networkRef, { aps: [...list, { deviceId, no: d.no, ssid: ssidOf(d.no), psk: sec.data()!.psk }] }, { merge: true });
    }
  });
}

export interface UnlinkResult {
  status: 'unlinked' | 'not-linked';
  remainingAccounts: number;
}

/**
 * Hesabı öğrenciden ayırır (yanlış numara). İstek: { inst, sid, uid }.
 * Öğrencinin kendisi (uid = kendi hesabı), kurum yöneticisi ya da öğrencinin bölümünün bölüm yöneticisi çağırır.
 * Hesabın claim'leri hemen düşer, belirteci iptal edilir.
 */
export async function unlinkStudentAccountCore(
  db: Firestore,
  auth: AuthLike,
  caller: Caller | undefined,
  data: unknown,
): Promise<UnlinkResult> {
  if (!caller) throw new ApiError('auth', 'unauthenticated');
  const d = (data ?? {}) as Record<string, unknown>;
  const inst = str(d, 'inst', ID);
  const sid = str(d, 'sid', ID);
  const uid = str(d, 'uid', /^[A-Za-z0-9_-]{1,128}$/);

  const ref = db.doc(`institutions/${inst}/students/${sid}`);
  const result = await db.runTransaction(async (tx): Promise<UnlinkResult> => {
    const snap = await tx.get(ref);
    if (!snap.exists) throw new ApiError('student', 'not-found');
    const s = snap.data()!;
    const depts = Array.isArray(caller.token.depts) ? caller.token.depts : [];
    const deptAdmin = caller.token.inst === inst && roles(caller).includes('dept_admin') && depts.includes(s.departmentId);
    const self = caller.uid === uid && caller.token.inst === inst && caller.token.sid === sid;
    if (!self && !instAdmin(caller, inst) && !deptAdmin) throw new ApiError('role', 'permission-denied');

    const uids: string[] = Array.isArray(s.authUids) ? s.authUids : [];
    if (!uids.includes(uid)) return { status: 'not-linked', remainingAccounts: uids.length };
    tx.update(ref, { authUids: FieldValue.arrayRemove(uid) });
    return { status: 'unlinked', remainingAccounts: uids.length - 1 };
  });

  if (result.status === 'unlinked') await refreshClaims(db, auth, uid, inst);
  return result;
}
