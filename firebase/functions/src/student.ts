// claimStudentNo (PROJE.md §3.3 adım 2, §4 "Öğrenci kaydı", K1): uygulamada yazılan öğrenci numarasını hesaba bağlar.
// Numara doğrulanmaz. Kurumda kayıtlıysa hesap o öğrenciye bağlanır, değilse yeni öğrenci açılır (createdBy: "app").
// Numara başka hesaba da bağlıysa yine kabul edilir; panel öğrencinin hesap sayısını gösterir (R6).

import { FieldValue, type Firestore } from 'firebase-admin/firestore';

import { refreshClaims, type AuthLike } from './claims.js';
import type { Caller } from './checkin.js';
import { CheckinError as ClaimError } from './receipt.js';

export interface ClaimResult {
  status: 'linked' | 'created' | 'already';
  sid: string;
  /** Bu numaraya bağlı başka hesap sayısı (bilgi; panelde uyarı olur). */
  otherAccounts: number;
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
  const claim = () => db.runTransaction(async (tx): Promise<ClaimResult> => {
    const [mine, byNo] = await Promise.all([
      tx.get(students.where('authUids', 'array-contains', uid).limit(2)),
      tx.get(students.where('no', '==', no).limit(2)),
    ]);

    // Hesap zaten bir öğrenciye bağlı: aynı numaraysa sorun yok, başka numaraya geçilemez.
    if (!mine.empty) {
      const s = mine.docs[0];
      if (mine.size === 1 && s.data().no === no) {
        return { status: 'already', sid: s.id, otherAccounts: (s.data().authUids?.length ?? 1) - 1 };
      }
      throw new ClaimError('already-linked', 'failed-precondition');
    }

    if (byNo.size > 1) throw new ClaimError('duplicate', 'failed-precondition'); // aynı numaralı iki öğrenci: panel düzeltmeli
    if (byNo.size === 1) {
      const s = byNo.docs[0];
      tx.update(s.ref, { authUids: FieldValue.arrayUnion(uid) });
      return { status: 'linked', sid: s.id, otherAccounts: s.data().authUids?.length ?? 0 };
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
    return { status: 'created', sid: ref.id, otherAccounts: 0 };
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
  return result;
}
