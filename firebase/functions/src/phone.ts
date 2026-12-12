// registerPhone (PROJE.md §3.3 adım 4–5, K17, K18): telefonun açık anahtarını öğrencinin phones listesine yazar.
// Bir öğrencinin tek etkin telefonu olur (K18): yeni telefon eşleşince öncekiler kaldırılır (removedAt) ve
// submitCheckin onların sonraki makbuzlarını reddeder. Bir telefon anahtarı da tek öğrenciye bağlıdır.
// Kaldırılan anahtar geri eklenemez: kaybolan telefonun anahtarı yeniden canlanmasın, uygulama yeni anahtar üretir.

import { createPublicKey } from 'node:crypto';

import { Timestamp, type Firestore } from 'firebase-admin/firestore';

import type { Caller } from './checkin.js';
import { CheckinError as ApiError, phoneKeyId } from './receipt.js';

export interface RegisterResult {
  status: 'registered' | 'already';
  keyId: string;
  /** Bu eşleştirmeyle kaldırılan önceki telefon sayısı. */
  replaced: number;
}

const SPKI_P256 = Buffer.from('3059301306072a8648ce3d020106082a8648ce3d030107034200', 'hex');

/** iOS'un 65 baytlık noktasını ya da Android'in 91 baytlık SPKI'sini kabul eder, eğri üstünde olduğunu doğrular. */
export function parsePhoneKey(b64: unknown): Buffer {
  if (typeof b64 !== 'string' || b64.length > 200) throw new ApiError('format:pubKey', 'invalid-argument');
  const raw = Buffer.from(b64, 'base64');
  const point = raw.length === 91 && raw.subarray(0, 26).equals(SPKI_P256) ? raw.subarray(26) : raw;
  if (point.length !== 65 || point[0] !== 0x04) throw new ApiError('format:pubKey', 'invalid-argument');
  try {
    createPublicKey({ key: Buffer.concat([SPKI_P256, point]), format: 'der', type: 'spki' });
  } catch {
    throw new ApiError('format:pubKey', 'invalid-argument'); // P-256 eğrisinde değil
  }
  return Buffer.from(point);
}

const linked = (s: Record<string, unknown> | undefined, uid: string) => Array.isArray(s?.authUids) && s.authUids.includes(uid);

interface Phone {
  keyId: string;
  pubKey: string;
  label?: string;
  pairedAt?: Timestamp;
  removedAt?: Timestamp;
}

export async function registerPhoneCore(db: Firestore, caller: Caller | undefined, data: unknown): Promise<RegisterResult> {
  if (!caller) throw new ApiError('auth', 'unauthenticated');
  const { inst, sid, roles } = caller.token;
  if (typeof inst !== 'string' || typeof sid !== 'string' || !Array.isArray(roles) || !roles.includes('student')) {
    throw new ApiError('role', 'permission-denied'); // önce claimStudentNo
  }
  const d = (data ?? {}) as Record<string, unknown>;
  const point = parsePhoneKey(d.pubKey);
  const label = typeof d.label === 'string' ? d.label.trim().slice(0, 40) : '';
  const keyId = phoneKeyId(point);

  const students = db.collection(`institutions/${inst}/students`);
  const ref = students.doc(sid);
  return db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    if (!snap.exists) throw new ApiError('student', 'not-found');
    // Numara başka hesaba geçtiyse eski hesabın belirteci süresi dolana kadar claim taşır; telefon ekleyemez (K18).
    if (!linked(snap.data(), caller.uid)) throw new ApiError('account', 'permission-denied');
    const phones = (snap.data()?.phones ?? []) as Phone[];
    const active = (ps: Phone[]) => ps.filter((p) => !p.removedAt).length;

    const existing = phones.find((p) => p.keyId === keyId);
    if (existing?.removedAt) throw new ApiError('removed', 'failed-precondition');
    if (existing) return { status: 'already', keyId, replaced: 0 };

    // Anahtar başka öğrenciye bağlıysa reddet: aynı telefonla iki öğrenci adına makbuz kullanılamaz (§6).
    // phones dizisi nesne tuttuğu için sorgulanamaz; kurumdaki öğrencilerin anahtar kimlikleri phoneKeyIds'te de tutulur.
    const others = await tx.get(students.where('phoneKeyIds', 'array-contains', keyId).limit(2));
    if (others.docs.some((o) => o.id !== sid)) throw new ApiError('taken', 'failed-precondition');

    // Tek etkin telefon: öncekiler aynı anda kaldırılır.
    const now = Timestamp.now();
    const replaced = active(phones);
    const next: Phone[] = [
      ...phones.map((p) => (p.removedAt ? p : { ...p, removedAt: now })),
      { keyId, pubKey: point.toString('base64'), ...(label ? { label } : {}), pairedAt: now },
    ];
    tx.update(ref, { phones: next, phoneKeyIds: next.map((p) => p.keyId) });
    return { status: 'registered', keyId, replaced };
  });
}

export interface RemoveResult {
  status: 'removed' | 'already';
  phones: number; // kalan etkin telefon sayısı
}

/**
 * Telefonu kaldırır (PROJE.md §3.3 adım 5): anahtar silinmez, removedAt alır. submitCheckin bu andan sonraki
 * makbuzları reddeder; daha önce alınmış makbuzlar 48 saat içinde yine gönderilebilir.
 * Öğrenci kendi telefonunu kaldırır: { keyId }. Kurum yöneticisi ya da öğrencinin bölüm yöneticisi
 * (ör. kaybolan telefon, öğrenci giriş yapamıyor): { inst, sid, keyId }.
 */
export async function removePhoneCore(db: Firestore, caller: Caller | undefined, data: unknown): Promise<RemoveResult> {
  if (!caller) throw new ApiError('auth', 'unauthenticated');
  const d = (data ?? {}) as Record<string, unknown>;
  const keyId = d.keyId;
  if (typeof keyId !== 'string' || !/^[0-9a-f]{32}$/.test(keyId)) throw new ApiError('format:keyId', 'invalid-argument');
  const t = caller.token;
  const roles = Array.isArray(t.roles) ? (t.roles as unknown[]) : [];
  const id = /^[A-Za-z0-9_-]{1,100}$/;

  // Öğrenci kendisi için; yönetici başka öğrenci için inst ve sid verir.
  const self = d.sid === undefined;
  const inst = self ? t.inst : d.inst;
  const sid = self ? t.sid : d.sid;
  if (typeof inst !== 'string' || !id.test(inst) || typeof sid !== 'string' || !id.test(sid)) {
    throw new ApiError(self ? 'role' : 'format:sid', self ? 'permission-denied' : 'invalid-argument');
  }
  if (self && !roles.includes('student')) throw new ApiError('role', 'permission-denied');

  const ref = db.doc(`institutions/${inst}/students/${sid}`);
  return db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    if (!snap.exists) throw new ApiError('student', 'not-found');
    const s = snap.data()!;
    if (self && !linked(s, caller.uid)) throw new ApiError('account', 'permission-denied');
    if (!self) {
      const depts = Array.isArray(t.depts) ? t.depts : [];
      const ok =
        t.admin === true ||
        (t.inst === inst && (roles.includes('inst_admin') || (roles.includes('dept_admin') && depts.includes(s.departmentId))));
      if (!ok) throw new ApiError('role', 'permission-denied');
    }

    const phones = (s.phones ?? []) as Phone[];
    const i = phones.findIndex((p) => p.keyId === keyId);
    if (i < 0) throw new ApiError('phone', 'not-found');
    const active = (ps: Phone[]) => ps.filter((p) => !p.removedAt).length;
    if (phones[i].removedAt) return { status: 'already', phones: active(phones) };

    const next = phones.map((p, j) => (j === i ? { ...p, removedAt: Timestamp.now() } : p));
    tx.update(ref, { phones: next });
    return { status: 'removed', phones: active(next) };
  });
}
