import { initializeApp } from 'firebase-admin/app';
import { getFirestore } from 'firebase-admin/firestore';
import { HttpsError, onCall } from 'firebase-functions/v2/https';

import { submitCheckinCore } from './checkin.js';
import { CheckinError } from './receipt.js';

initializeApp();

// Firestore europe-west3'te; Function da orada çalışır.
const region = 'europe-west3';

/**
 * Uygulamanın cihazdan aldığı makbuzu doğrular ve yoklamayı yazar (PROJE.md §3.3, K17).
 * İstek: { receipt }. Cevap: { status: "ok" | "unlisted" | "already", recordedAt }.
 * Ret: HttpsError, details.reason uygulamada gösterilir.
 */
export const submitCheckin = onCall({ region }, async (req) => {
  try {
    const caller = req.auth ? { uid: req.auth.uid, token: req.auth.token as Record<string, unknown> } : undefined;
    return await submitCheckinCore(getFirestore(), caller, req.data);
  } catch (e) {
    if (e instanceof CheckinError) throw new HttpsError(e.code, e.reason, { reason: e.reason });
    throw e;
  }
});
