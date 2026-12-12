// claimStudentNo (PROJE.md §3.3 adım 2, §4 "Öğrenci kaydı", K1): uygulamada yazılan öğrenci numarasını hesaba bağlar.
// Numara doğrulanmaz. Kurumda kayıtlıysa hesap o öğrenciye bağlanır, değilse yeni öğrenci açılır (createdBy: "app").
// Bir öğrencinin tek etkin hesabı olur (K18): numara yeni bir hesaba bağlanınca önceki hesaplar ayrılır,
// claim'leri düşer ve oturumları kapatılır. Numara doğrulanmadığı için bu, başkasının numarasını yazanın
// onu oturumdan atabileceği anlamına gelir; panel hesap değişimini gösterir (R6).

import { FieldValue, type Firestore } from 'firebase-admin/firestore';

import { refreshClaims, type AuthLike } from './claims.js';
import type { Caller } from './checkin.js';
import { CheckinError as ClaimError } from './receipt.js';

export interface ClaimResult {
  status: 'linked' | 'created' | 'already';
  sid: string;
  /** Bu bağlamayla öğrenciden ayrılıp oturumu kapatılan önceki hesap sayısı. */
  signedOut: number;
}

const ID = /^[A-Za-z0-9_-]{1,100}$/;
const DEFAULT_NO = /^[0-9]{5,12}$/;

/** Kurumun studentNoPattern'i varsa onunla, yoksa 5–12 haneli sayı olarak doğrular. */
function validNo(no: string, pattern: unknown): boolean {
  if (typeof pattern === 'string' && pattern) {
    try {
      return new RegExp(`^(?:${pattern})$`).test(no);
    } catch {
      return DEFAULT_NO.test(no); // kurum ayarı bozuksa varsayılan
    }
  }
  return DEFAULT_NO.test(no);
}

export async function claimStudentNoCore(
  db: Firestore,
  auth: AuthLike,
  caller: Caller | undefined,
  data: unknown,
): Promise<ClaimResult> {
  if (!caller) throw new ClaimError('auth', 'unauthenticated');
  const d = (data ?? {}) as Record<string, unknown>;
  const inst = d.inst;
  const no = typeof d.no === 'string' ? d.no.trim() : '';
  const departmentId = d.departmentId;
  if (typeof inst !== 'string' || !ID.test(inst)) throw new ClaimError('format:inst', 'invalid-argument');
  if (departmentId !== undefined && (typeof departmentId !== 'string' || !ID.test(departmentId))) {
    throw new ClaimError('format:departmentId', 'invalid-argument');
  }
  // Hesap başka bir kuruma bağlıysa (ör. başka üniversitenin öğretmeni) bu kurumda öğrenci olamaz.
  const tokenInst = caller.token.inst;
  if (typeof tokenInst === 'string' && tokenInst !== inst) throw new ClaimError('inst', 'failed-precondition');

  const instRef = db.doc(`institutions/${inst}`);
  const instSnap = await instRef.get();
  if (!instSnap.exists) throw new ClaimError('inst', 'not-found');
  if (!validNo(no, instSnap.data()?.studentNoPattern)) throw new ClaimError('format:no', 'invalid-argument');
  if (departmentId !== undefined && !(await instRef.collection('departments').doc(departmentId as string).get()).exists) {
    throw new ClaimError('department', 'not-found');
  }

  const students = instRef.collection('students');
  const uid = caller.uid;
  let kicked: string[] = [];
  const claim = () => db.runTransaction(async (tx): Promise<ClaimResult> => {
    kicked = [];
    const [mine, byNo] = await Promise.all([
      tx.get(students.where('authUids', 'array-contains', uid).limit(2)),
      tx.get(students.where('no', '==', no).limit(2)),
    ]);

    // Hesap zaten bir öğrenciye bağlı: aynı numaraysa sorun yok, başka numaraya geçilemez.
    if (!mine.empty) {
      const s = mine.docs[0];
      if (mine.size === 1 && s.data().no === no) {
        kicked = (s.data().authUids ?? []).filter((u: string) => u !== uid);
        if (kicked.length) tx.update(s.ref, { authUids: [uid], accountChangedAt: FieldValue.serverTimestamp() });
        return { status: 'already', sid: s.id, signedOut: kicked.length };
      }
      throw new ClaimError('already-linked', 'failed-precondition');
    }

    if (byNo.size > 1) throw new ClaimError('duplicate', 'failed-precondition'); // aynı numaralı iki öğrenci: panel düzeltmeli
    if (byNo.size === 1) {
      const s = byNo.docs[0];
      // Tek etkin hesap: önceki hesaplar ayrılır (oturumları aşağıda kapatılır).
      kicked = (s.data().authUids ?? []).filter((u: string) => u !== uid);
      tx.update(s.ref, {
        authUids: [uid],
        ...(kicked.length ? { accountChangedAt: FieldValue.serverTimestamp() } : {}),
      });
      return { status: 'linked', sid: s.id, signedOut: kicked.length };
    }

    // Belge kimliği numaradan türetilir: aynı yeni numarayı aynı anda yazan iki hesap tek öğrenci açar.
    const ref = students.doc(`n-${no}`);
    tx.create(ref, {
      no,
      ...(departmentId ? { departmentId } : {}),
      ...(typeof caller.token.email === 'string' ? { email: caller.token.email } : {}),
      status: 'active',
      authUids: [uid],
      phones: [],
      createdBy: 'app',
      createdAt: FieldValue.serverTimestamp(),
    });
    return { status: 'created', sid: ref.id, signedOut: 0 };
  });

  // Aynı yeni numarayı başka bir hesap aynı anda açtıysa create ALREADY_EXISTS (6) ile düşer;
  // yeniden okunduğunda o öğrenci bulunur ve bu hesap ona bağlanır.
  let result: ClaimResult;
  for (let attempt = 1; ; attempt++) {
    try {
      result = await claim();
      break;
    } catch (e) {
      if ((e as { code?: unknown }).code !== 6 || attempt >= 3) throw e;
    }
  }

  // setClaimsStudent tetikleyicisi de yazar; burada hemen yazılır ki uygulama belirteci tazeleyip devam edebilsin.
  await refreshClaims(db, auth, uid, inst);
  // Ayrılan hesapların öğrenci claim'i düşer ve belirteçleri iptal edilir (setClaimsStudent de aynısını yapar).
  for (const old of kicked) await refreshClaims(db, auth, old, inst);
  return result;
}
