// inviteMember (PROJE.md §3.5 "Ayarlar · Kullanıcılar ve roller", K6): kurum yöneticisi e-postayla kişi ekler.
// Üyelik belgesi Auth uid'iyle tutulur (members/{uid}); kişinin hesabı yoksa şifresiz açılır. Panel ardından şifre belirleme
// bağlantısını e-postaya gönderir (sendPasswordResetEmail); kişi isterse aynı e-postanın Google hesabıyla da girer.
// Rolleri ve kapsamı sonradan panel doğrudan değiştirir (kurallar: members yazma kurum yöneticisinin); claim'leri
// setClaimsMember tetikleyicisi yazar.
//
// İstek: { inst, email, name?, roles: [...], departmentIds?: [...] }. Cevap: { uid, created }; created: hesap bu davetle
// açıldı ya da daha hiç kullanılmamış, yani kişiye şifre belirleme bağlantısı gerekiyor.
// Uygulamada herkes herhangi bir e-postayla hesap açabilir. E-postası doğrulanmamış hesabı kullanan, o e-postanın sahibi
// olmayabilir; rol ona geçmesin diye hesap silinip boş açılır, yeni hesaba yalnız e-postaya giden bağlantıyla girilir. Şifre
// değiştirip oturum kapatmak yetmez: iptal anı saniyeye yuvarlanır, o saniyede alınmış belirteç geçerli kalır.
// Öğrenci bağı yeni hesaba da yazılır. Eskisi listede kalır: açık duran uygulamanın belirteci bir saate kadar geçerlidir,
// o sürede gönderdiği makbuz reddedilmesin.
// Ret: "member" kişi zaten bu kurumda (belgesine dokunulmaz), "other-inst" hesap başka bir kurumda.

import { FieldValue, type DocumentData, type Firestore } from 'firebase-admin/firestore';

import type { Caller } from './checkin.js';
import { computeClaims } from './claims.js';
import { CheckinError as ApiError } from './receipt.js';

/** Hesabın (UserRecord) burada kullanılan alanları. */
interface Account {
  uid: string;
  emailVerified: boolean;
  customClaims?: Record<string, unknown>;
  providerData: { providerId: string }[];
  metadata: { lastSignInTime?: string | null };
}
export interface MemberAuth {
  getUserByEmail(email: string): Promise<Account>;
  createUser(p: { email: string; displayName?: string; emailVerified: boolean }): Promise<Account>;
  deleteUser(uid: string): Promise<void>;
}

const ID = /^[A-Za-z0-9_-]{1,100}$/;
const EMAIL = /^[^\s@]{1,64}@[^\s@]{1,190}\.[^\s@]{2,}$/;
export const MEMBER_ROLES = ['inst_admin', 'dept_admin', 'instructor', 'advisor'];

/** Kullanılmış ama e-postasının sahibinin kullandığı bilinmeyen hesap. Sistem yöneticisininki elle verilmiştir, bilinir. */
const unproven = (u: Account) => !u.emailVerified && (u.providerData.length > 0 || !!u.metadata.lastSignInTime) && u.customClaims?.admin !== true;

const hasRole = (m: DocumentData | undefined, role: string) => Array.isArray(m?.roles) && m.roles.includes(role);

export async function inviteMemberCore(
  db: Firestore,
  auth: MemberAuth,
  caller: Caller | undefined,
  data: unknown,
): Promise<{ uid: string; created: boolean }> {
  if (!caller) throw new ApiError('auth', 'unauthenticated');
  const d = (data ?? {}) as Record<string, unknown>;
  const inst = typeof d.inst === 'string' && ID.test(d.inst) ? d.inst : null;
  if (!inst) throw new ApiError('format:inst', 'invalid-argument');
  const roles = Array.isArray(caller.token.roles) ? caller.token.roles : [];
  if (!(caller.token.admin === true || (caller.token.inst === inst && roles.includes('inst_admin')))) throw new ApiError('role', 'permission-denied');
  const instRef = db.doc(`institutions/${inst}`);
  const members = instRef.collection('members');
  // Çıkarılan yöneticinin belirteci bir saate kadar geçerlidir; kendini geri davet edemesin (kurallar da böyle bakar).
  if (caller.token.admin !== true && !hasRole((await members.doc(caller.uid).get()).data(), 'inst_admin')) throw new ApiError('role', 'permission-denied');

  const email = typeof d.email === 'string' ? d.email.trim().toLowerCase() : '';
  if (!EMAIL.test(email)) throw new ApiError('format:email', 'invalid-argument');
  // Cihaz hesabı kişi olarak eklenmesin.
  if (email.endsWith('@devices.burda')) throw new ApiError('device', 'failed-precondition');
  const name = typeof d.name === 'string' ? d.name.trim().slice(0, 120) : '';
  const want = Array.isArray(d.roles) ? [...new Set(d.roles)] : [];
  if (!want.length || !want.every((r) => typeof r === 'string' && MEMBER_ROLES.includes(r))) throw new ApiError('format:roles', 'invalid-argument');
  const depts = Array.isArray(d.departmentIds) ? [...new Set(d.departmentIds)] : [];
  if (!depts.every((x) => typeof x === 'string' && ID.test(x))) throw new ApiError('format:departmentIds', 'invalid-argument');
  // Bölüm yöneticisinin kapsamı bölümleridir: en az biri olmalı, hepsi kurumda olmalı.
  if (want.includes('dept_admin') && !depts.length) throw new ApiError('depts', 'invalid-argument');
  const exist = await Promise.all(depts.map((x) => instRef.collection('departments').doc(x as string).get()));
  if (exist.some((s) => !s.exists)) throw new ApiError('dept', 'failed-precondition');

  const code = (e: unknown) => (e as { code?: unknown }).code;
  let ours = false; // hesabı bu davet açtı: boştur, alanlarına bakılmaz (Auth emulator'ü son girişi açılışta doldurur)
  const open = () =>
    auth.createUser({ email, ...(name ? { displayName: name } : {}), emailVerified: false }).then(
      (u) => ((ours = true), u),
      (e) => {
        if (code(e) !== 'auth/email-already-exists') throw e;
        return auth.getUserByEmail(email); // aynı anda gelen öteki davet ya da başka biri açtı
      },
    );
  let user = await auth.getUserByEmail(email).catch((e) => {
    if (code(e) !== 'auth/user-not-found') throw e;
    return open();
  });
  // Bir kişi tek kuruma bağlıdır: rolü süren hesap refreshClaims'te eski kurumunda kalır, burada eklenmiş gibi görünmesin.
  const current = user.customClaims?.inst;
  if (typeof current === 'string' && current !== inst && (await computeClaims(db, user.uid, current)).roles?.length) {
    throw new ApiError('other-inst', 'failed-precondition');
  }
  // Üyenin hesabına dokunulmaz.
  if ((await members.doc(user.uid).get()).exists) throw new ApiError('member', 'failed-precondition');
  const old = user.uid;
  // Silinen e-postayla araya giren yeniden hesap açabilir; açtığı da silinir.
  for (let i = 0; !ours && unproven(user); i++) {
    if (i === 5) throw new Error('hesap sürekli yeniden açılıyor');
    await auth.deleteUser(user.uid).catch((e) => {
      if (code(e) !== 'auth/user-not-found') throw e; // aynı anda gelen öteki davet sildi
    });
    user = await open();
  }
  // Öğrenci bağı yeni hesaba geçer; üyelikle birlikte yazılır, yoksa iki tetikleyici birbirinin claim'ini ezebilir.
  const linked = user.uid === old ? [] : (await instRef.collection('students').where('authUids', 'array-contains', old).get()).docs;
  const batch = db.batch();
  for (const s of linked) batch.update(s.ref, { authUids: FieldValue.arrayUnion(user.uid) });
  try {
    batch.create(members.doc(user.uid), {
      name: name || email.split('@')[0],
      email,
      roles: want,
      departmentIds: depts,
      invitedBy: caller.uid,
      invitedAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });
    await batch.commit();
  } catch (e) {
    if (code(e) !== 6) throw e; // 6: ALREADY_EXISTS
    throw new ApiError('member', 'failed-precondition');
  }
  // Hesabı önceki, yarıda kalmış bir davet de açmış olabilir: giriş yöntemi yoksa ya da hiç girilmediyse bağlantı gerekir.
  return { uid: user.uid, created: !user.providerData.length || !user.metadata.lastSignInTime };
}

/**
 * Kurumdan çıkan ya da öğretmenliği alınan kişiyi bütün derslerinden çıkarır; planEvents bitmemiş oturumlara taşır, geçmiş
 * oturumlarda kalır. Dönen: çıkarıldığı ders sayısı.
 */
export async function leaveCourses(
  db: Firestore,
  inst: string,
  uid: string,
  before: DocumentData | undefined,
  after: DocumentData | undefined,
): Promise<number> {
  // Kurumdan çıkanın rolüne bakılmaz: öğretmenliği daha önce alınmış ama dersleri temizlenmemiş olabilir.
  if (after && (!hasRole(before, 'instructor') || hasRole(after, 'instructor'))) return 0;
  const instRef = db.doc(`institutions/${inst}`);
  return db.runTransaction(async (tx) => {
    // Tetikleyici geç ya da ikinci kez çalışabilir: bu arada yeniden öğretmen yapılan kişi derslerinde kalır.
    if (hasRole((await tx.get(instRef.collection('members').doc(uid))).data(), 'instructor')) return 0;
    const courses = await tx.get(instRef.collection('courses').where('instructorUids', 'array-contains', uid));
    for (const c of courses.docs) tx.update(c.ref, { instructorUids: FieldValue.arrayRemove(uid), updatedAt: FieldValue.serverTimestamp() });
    return courses.size;
  });
}
