// registerPhone (PROJE.md §3.3 adım 4–5, K1, K17): telefonun açık anahtarını öğrencinin phones listesine yazar.
// Bir öğrencinin birden çok telefonu olabilir; bir telefon anahtarı ise tek öğrenciye bağlıdır.
// Kaldırılan anahtar geri eklenemez: kaybolan telefonun anahtarı yeniden canlanmasın, uygulama yeni anahtar üretir.

import { createPublicKey } from 'node:crypto';

import { Timestamp, type Firestore } from 'firebase-admin/firestore';

import type { Caller } from './checkin.js';
import { CheckinError as ApiError, phoneKeyId } from './receipt.js';

export interface RegisterResult {
  status: 'registered' | 'already';
  keyId: string;
  phones: number; // öğrencinin etkin telefon sayısı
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
    const phones = (snap.data()?.phones ?? []) as Phone[];
    const active = (ps: Phone[]) => ps.filter((p) => !p.removedAt).length;

    const existing = phones.find((p) => p.keyId === keyId);
    if (existing?.removedAt) throw new ApiError('removed', 'failed-precondition');
    if (existing) return { status: 'already', keyId, phones: active(phones) };

    // Anahtar başka öğrenciye bağlıysa reddet: aynı telefonla iki öğrenci adına makbuz kullanılamaz (§6).
    // phones dizisi nesne tuttuğu için sorgulanamaz; kurumdaki öğrencilerin anahtar kimlikleri phoneKeyIds'te de tutulur.
    const others = await tx.get(students.where('phoneKeyIds', 'array-contains', keyId).limit(2));
    if (others.docs.some((o) => o.id !== sid)) throw new ApiError('taken', 'failed-precondition');

    const next: Phone[] = [...phones, { keyId, pubKey: point.toString('base64'), ...(label ? { label } : {}), pairedAt: Timestamp.now() }];
    tx.update(ref, { phones: next, phoneKeyIds: next.map((p) => p.keyId) });
    return { status: 'registered', keyId, phones: active(next) };
  });
}
