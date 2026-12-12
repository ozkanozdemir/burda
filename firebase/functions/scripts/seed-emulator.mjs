// Emulator'e uçtan uca deneme verisi yükler: test hesabı (claim'siz), panelden girilmiş gibi bir öğrenci
// (numarası 2026000, hesabı ve telefonu yok), cihaz, anahtarı ve etkinlik. Uygulama numarayı claimStudentNo ile
// bağlar, telefonu registerPhone ile eşleştirir. Yalnızca emulator'e yazar; adresleri yoksa çalışmaz.
//
//   DEVICE_KEY=<kartın 'key new' çıktısı> \
//   FIREBASE_AUTH_EMULATOR_HOST=127.0.0.1:9099 FIRESTORE_EMULATOR_HOST=127.0.0.1:8080 \
//   node scripts/seed-emulator.mjs
import { initializeApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { getFirestore, Timestamp } from 'firebase-admin/firestore';

const env = process.env;
if (!env.FIREBASE_AUTH_EMULATOR_HOST || !env.FIRESTORE_EMULATOR_HOST) {
  console.error('Emulator adresleri yok; gerçek projeye yazmamak için durdu.');
  process.exit(1);
}
const deviceKey = Buffer.from(env.DEVICE_KEY ?? '', 'base64');
if (deviceKey.length !== 32) {
  console.error('DEVICE_KEY (32 bayt) base64 olarak verilmeli.');
  process.exit(1);
}

const INST = 'dpu';
const SID = 's-test';
const NO = '2026000';
const DEVICE_ID = env.DEVICE_ID ?? 'esp-f640d4';
const EVENT_ID = env.EVENT_ID ?? 'faz0-test';
const KV = Number(env.KV ?? 1);
// Test hesabı yalnızca emulator'de; uygulamanın varsayılan alanlarıyla aynı.
const EMAIL = 'ogrenci@burda.test';
const PASSWORD = 'burda-test-1234';

initializeApp({ projectId: 'demo-burda' });
const auth = getAuth();
const db = getFirestore();

// Claim'ler numara bağlanınca gelir (claimStudentNo, setClaims).
await auth.getUserByEmail(EMAIL).catch(() => auth.createUser({ uid: 'u-ogrenci', email: EMAIL, password: PASSWORD }));

const now = Date.now();
const inst = db.doc(`institutions/${INST}`);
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
  inst.collection('rooms').doc('B204').set({ code: 'B204', capacity: 70, deviceIds: [DEVICE_ID] }),
  inst.collection('students').doc(SID).set({ no: NO, name: 'Deneme Öğrenci', createdBy: 'panel', authUids: [], phones: [], phoneKeyIds: [] }),
]);
console.log(`hazır: ${EMAIL} (numara ${NO} → ${SID}), cihaz ${DEVICE_ID} kv${KV}, etkinlik ${EVENT_ID} (${new Date(now + 4 * 3600_000).toLocaleTimeString('tr-TR')}'e kadar)`);
