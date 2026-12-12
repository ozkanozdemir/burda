import { initializeApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { getFirestore } from 'firebase-admin/firestore';
import { onDocumentWritten } from 'firebase-functions/v2/firestore';
import { HttpsError, onCall } from 'firebase-functions/v2/https';
import { logger } from 'firebase-functions/v2';

import { submitCheckinCore } from './checkin.js';
import { changedUids, refreshClaims } from './claims.js';
import { CheckinError } from './receipt.js';
import { claimStudentNoCore } from './student.js';
import { registerPhoneCore, removePhoneCore } from './phone.js';
import { provisionDeviceCore, unlinkStudentAccountCore } from './admin.js';

initializeApp();

// Firestore europe-west3'te; Function da orada çalışır.
const region = 'europe-west3';

type Caller = { uid: string; token: Record<string, unknown> };

/** Callable sarmalayıcı: çağıranı çıkarır, iş hatasını sebebiyle HttpsError'a çevirir (details.reason). */
const callable = <T>(core: (caller: Caller | undefined, data: unknown) => Promise<T>) =>
  onCall({ region }, async (req) => {
    try {
      const caller = req.auth ? { uid: req.auth.uid, token: req.auth.token as Record<string, unknown> } : undefined;
      return await core(caller, req.data);
    } catch (e) {
      if (e instanceof CheckinError) throw new HttpsError(e.code, e.reason, { reason: e.reason });
      throw e;
    }
  });

/**
 * Uygulamanın cihazdan aldığı makbuzu doğrular ve yoklamayı yazar (PROJE.md §3.3, K17).
 * İstek: { receipt }. Cevap: { status: "ok" | "unlisted" | "already", recordedAt }.
 */
export const submitCheckin = callable((c, d) => submitCheckinCore(getFirestore(), c, d));

/**
 * Uygulamada yazılan öğrenci numarasını hesaba bağlar, kayıt yoksa açar (PROJE.md §3.3, K1).
 * İstek: { inst, no, departmentId? }. Cevap: { status: "linked" | "created" | "already", sid, otherAccounts }.
 * Claim'ler hemen yazılır; uygulama ardından belirteci tazeler (getIdToken(true)).
 */
export const claimStudentNo = callable((c, d) => claimStudentNoCore(getFirestore(), getAuth(), c, d));

/**
 * Telefonun açık anahtarını öğrenciye kaydeder (PROJE.md §3.3).
 * İstek: { pubKey (65 baytlık nokta ya da 91 baytlık SPKI, base64), label? }. Cevap: { status, keyId, phones }.
 */
export const registerPhone = callable((c, d) => registerPhoneCore(getFirestore(), c, d));

/**
 * Telefonu kaldırır; bu andan sonraki makbuzları reddedilir. Öğrenci: { keyId }.
 * Kurum ya da bölüm yöneticisi: { inst, sid, keyId }. Cevap: { status: "removed" | "already", phones }.
 */
export const removePhone = callable((c, d) => removePhoneCore(getFirestore(), c, d));

/**
 * Cihazı kurar ya da anahtarını yeniler (PROJE.md §3.4, §3.5). Kurum yöneticisi çağırır.
 * İstek: { inst, deviceId, key, kv, roomId, name?, ssid? }. Cevap: { deviceId, kv, email, password, status }.
 */
export const provisionDevice = callable((c, d) => provisionDeviceCore(getFirestore(), getAuth(), c, d));

/** Hesabı öğrenciden ayırır (yanlış numara). İstek: { inst, sid, uid }. */
export const unlinkStudentAccount = callable((c, d) => unlinkStudentAccountCore(getFirestore(), getAuth(), c, d));

// ---------- setClaims (PROJE.md §3.4) ----------
// Kurallar ve submitCheckin kimliği custom claim'lerden okur. Kaynak belgelerden biri değişince
// o hesabın claim'leri baştan hesaplanır (src/claims.ts).

async function refresh(uid: string, inst?: string) {
  const r = await refreshClaims(getFirestore(), getAuth(), uid, inst);
  if (r !== 'unchanged') logger.info('setClaims', { uid, inst, result: r });
}

/** Sistem yöneticisi eklendi ya da çıkarıldı. */
export const setClaimsAdmin = onDocumentWritten({ document: 'admins/{uid}', region }, (e) => refresh(e.params.uid));

/** Panel kullanıcısının rolleri ya da bölümleri değişti. */
export const setClaimsMember = onDocumentWritten({ document: 'institutions/{inst}/members/{uid}', region }, (e) =>
  refresh(e.params.uid, e.params.inst),
);

/** Öğrenciye hesap bağlandı ya da çıkarıldı (authUids). */
export const setClaimsStudent = onDocumentWritten({ document: 'institutions/{inst}/students/{sid}', region }, async (e) => {
  const uids = changedUids(e.data?.before.data()?.authUids, e.data?.after.data()?.authUids);
  for (const uid of uids) await refresh(uid, e.params.inst);
});

/** Cihaz eklendi, kaldırıldı ya da devre dışı bırakıldı. Cihazın Auth uid'i cihaz kimliğidir. */
export const setClaimsDevice = onDocumentWritten({ document: 'institutions/{inst}/devices/{deviceId}', region }, async (e) => {
  const before = e.data?.before.data();
  const after = e.data?.after.data();
  if (before && after && before.enabled === after.enabled) return; // durum bildirimi, claim'i etkilemez
  await refresh(e.params.deviceId, e.params.inst);
});
