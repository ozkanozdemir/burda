// Emulator'e uçtan uca deneme verisi yükler: test öğrencisi (custom claim'li), cihaz, anahtarı, etkinlik.
// Yalnızca emulator'e yazar; FIREBASE_AUTH_EMULATOR_HOST ve FIRESTORE_EMULATOR_HOST yoksa çalışmaz.
//
//   DEVICE_KEY=<kartın 'key new' çıktısı> PHONE_PUBKEY=<uygulamadan kopyalanan pubKey> \
//   FIREBASE_AUTH_EMULATOR_HOST=127.0.0.1:9099 FIRESTORE_EMULATOR_HOST=127.0.0.1:8080 \
//   node scripts/seed-emulator.mjs
import { createHash } from 'node:crypto';

import { initializeApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { getFirestore, Timestamp } from 'firebase-admin/firestore';

const env = process.env;
if (!env.FIREBASE_AUTH_EMULATOR_HOST || !env.FIRESTORE_EMULATOR_HOST) {
  console.error('Emulator adresleri yok; gerçek projeye yazmamak için durdu.');
  process.exit(1);
}
const deviceKey = Buffer.from(env.DEVICE_KEY ?? '', 'base64');
const point = Buffer.from(env.PHONE_PUBKEY ?? '', 'base64');
if (deviceKey.length !== 32 || point.length !== 65) {
  console.error('DEVICE_KEY (32 bayt) ve PHONE_PUBKEY (65 bayt) base64 olarak verilmeli.');
  process.exit(1);
}

const INST = 'dpu';
const SID = 's-test';
const DEVICE_ID = env.DEVICE_ID ?? 'esp-f640d4';
const EVENT_ID = env.EVENT_ID ?? 'faz0-test';
const KV = Number(env.KV ?? 1);
// Test hesabı yalnızca emulator'de; uygulamanın varsayılan alanlarıyla aynı.
const EMAIL = 'ogrenci@burda.test';
const PASSWORD = 'burda-test-1234';

initializeApp({ projectId: 'demo-burda' });
const auth = getAuth();
const db = getFirestore();

const user = await auth.getUserByEmail(EMAIL).catch(() => auth.createUser({ uid: 'u-ogrenci', email: EMAIL, password: PASSWORD }));
await auth.setCustomUserClaims(user.uid, { inst: INST, sid: SID, roles: ['student'] });

const now = Date.now();
const inst = db.doc(`institutions/${INST}`);
const keyId = createHash('sha256').update(point).digest('hex').slice(0, 32);
await Promise.all([
  inst.set({ name: 'Kütahya Dumlupınar Üniversitesi (deneme)' }),
  inst.collection('devices').doc(DEVICE_ID).set({ name: 'burda-TEST', roomId: 'B204', enabled: true, keyVersion: KV }),
  inst.collection('deviceSecrets').doc(DEVICE_ID).set({ key: deviceKey.toString('base64'), version: KV, createdAt: Timestamp.now() }),
  inst.collection('events').doc(EVENT_ID).set({
    title: 'Faz 2 denemesi',
    roomId: 'B204',
    deviceIds: [DEVICE_ID],
    startAt: Timestamp.fromMillis(now - 10 * 60_000),
    endAt: Timestamp.fromMillis(now + 4 * 3600_000),
    openBeforeMin: 10,
    status: 'open',
    roster: [SID],
  }),
  inst.collection('students').doc(SID).set({
    no: '2026000',
    authUids: [user.uid],
    phones: [{ keyId, pubKey: point.toString('base64'), label: 'deneme telefonu', pairedAt: Timestamp.now() }],
    phoneKeyIds: [keyId],
  }),
]);
console.log(`hazır: ${EMAIL} → ${SID}, cihaz ${DEVICE_ID} kv${KV}, etkinlik ${EVENT_ID} (${new Date(now + 4 * 3600_000).toLocaleTimeString('tr-TR')}'e kadar), telefon ${keyId}`);
