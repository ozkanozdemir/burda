// DPÜ deneme verisi: kurum, bölüm, dönem, sınıf, cihaz (anahtarıyla), Nesnelerin İnterneti dersi ve 24 öğrenci.
// Öğrenci adları ve numaraları sentetiktir (synthetic: true). Tekrar çalıştırmak güvenlidir (aynı belgeleri yazar).
//
// Dersin haftalık programından oturumları planEvents, listeleri buildRoster üretir (yayınlanmış tetikleyiciler).
// NOW_EVENT=1 verilirse şu an açık bir telafi oturumu da yazılır. Cihazı yoktur: öğretmen uygulamadan yükler
// (Cihaza yükle, deviceTicket) ya da karta `event <kimlik>` verilir.
// Cihaz sınıfa bağlı değildir: IT numarası DEVICE_NO (varsayılan 7), ağ adı burda-007, ağ şifresi AP_PSK
// (network/current'a yazılır; kartta `ap burda-007 <şifre>` ile aynısı olmalı).
//
// Gerçek proje (Application Default Credentials; bir kez `gcloud auth application-default login`):
//   PROJECT=burda-yoklama DEVICE_KEY=<kartın 'key new' çıktısı> NOW_EVENT=1 node scripts/seed-dpu.mjs
// Emulator:
//   PROJECT=demo-burda FIRESTORE_EMULATOR_HOST=127.0.0.1:8080 DEVICE_KEY=... node scripts/seed-dpu.mjs
import { initializeApp } from 'firebase-admin/app';
import { getFirestore, Timestamp } from 'firebase-admin/firestore';

const env = process.env;
const PROJECT = env.PROJECT;
if (!PROJECT) {
  console.error('PROJECT verilmeli (burda-yoklama ya da demo-burda).');
  process.exit(1);
}
const deviceKey = Buffer.from(env.DEVICE_KEY ?? '', 'base64');
if (deviceKey.length !== 32) {
  console.error("DEVICE_KEY (32 bayt, kartın 'key new' çıktısı) base64 olarak verilmeli.");
  process.exit(1);
}
const DEVICE_ID = env.DEVICE_ID ?? 'esp-f640d4';
const DEVICE_NO = Number(env.DEVICE_NO ?? 7);
const SSID = `burda-${String(DEVICE_NO).padStart(3, '0')}`;
const AP_PSK = env.AP_PSK ?? null;
const KV = Number(env.KV ?? 1);

initializeApp({ projectId: PROJECT });
const db = getFirestore();
const inst = db.doc('institutions/dpu');

const FIRST = ['Elif', 'Yusuf', 'Zeynep', 'Mehmet', 'Ayşe', 'Emre', 'Defne', 'Burak', 'Ece', 'Kerem', 'Selin', 'Arda',
  'Merve', 'Can', 'İrem', 'Onur', 'Buse', 'Mert', 'Derya', 'Kaan', 'Seda', 'Ozan', 'Nil', 'Tolga'];
const LAST = ['Yılmaz', 'Kaya', 'Demir', 'Şahin', 'Çelik', 'Yıldız', 'Aydın', 'Öztürk', 'Arslan', 'Doğan', 'Kılıç', 'Aslan',
  'Çetin', 'Koç', 'Kurt', 'Özdemir', 'Polat', 'Erdoğan', 'Güneş', 'Aksoy', 'Tekin', 'Kaplan', 'Bulut', 'Turan'];
const students = FIRST.map((f, i) => ({
  sid: `s-${String(i + 1).padStart(2, '0')}`,
  no: `20261317${String(i + 1).padStart(4, '0')}`,
  name: `${f} ${LAST[(i * 7) % LAST.length]}`,
}));

const now = Date.now();
const writes = [
  inst.set(
    {
      name: 'Kütahya Dumlupınar Üniversitesi',
      shortName: 'DPÜ',
      studentNoPattern: '2026[0-9]{8}',
      defaults: { openBeforeMin: 10, lateAfterMin: 15 },
      absenceLimitPct: 30,
      editWindowDays: 14,
    },
    { merge: true },
  ),
  inst.collection('departments').doc('bm').set({ code: 'BM', name: 'Bilgisayar Mühendisliği' }),
  inst.collection('terms').doc('2026-guz').set({
    name: '2026 Güz',
    startDate: '2026-09-21',
    endDate: '2027-01-08',
    holidays: ['2026-10-29', { start: '2026-12-31', end: '2027-01-01' }],
  }),
  inst.collection('rooms').doc('B204').set({ code: 'B204', building: 'Mühendislik Fakültesi', capacity: 70 }),
  inst.collection('devices').doc(DEVICE_ID).set({ name: SSID, no: DEVICE_NO, ssid: SSID, enabled: true, keyVersion: KV }),
  inst.collection('network').doc('current').set({ aps: [{ deviceId: DEVICE_ID, no: DEVICE_NO, ssid: SSID, psk: AP_PSK }] }),
  inst.collection('deviceSecrets').doc(DEVICE_ID).set({ key: deviceKey.toString('base64'), version: KV, createdAt: Timestamp.now() }),
];
for (const s of students) {
  writes.push(
    inst.collection('students').doc(s.sid).set(
      { no: s.no, name: s.name, departmentId: 'bm', status: 'active', createdBy: 'panel', synthetic: true },
      { merge: true },
    ),
  );
}
await Promise.all(writes);

// Ders ve kayıtlar: ders yazılınca planEvents dönemin oturumlarını, kayıtlar yazılınca buildRoster listeleri üretir.
const course = inst.collection('courses').doc('bm305');
await course.set(
  {
    code: 'BM305',
    name: 'Nesnelerin İnterneti',
    departmentId: 'bm',
    termId: '2026-guz',
    roomId: 'B204',
    instructorUids: [],
    schedule: [{ day: 2, start: '10:00', end: '11:50' }],
  },
  { merge: true },
);
const batch = db.batch();
for (const s of students) {
  batch.set(course.collection('enrollments').doc(s.sid), {
    instId: 'dpu',
    studentId: s.sid,
    no: s.no,
    name: s.name,
    departmentId: 'bm',
    status: 'active',
    kind: null,
    source: 'manual',
    updatedAt: Timestamp.now(),
  });
}
await batch.commit();

let nowEvent = null;
if (env.NOW_EVENT === '1') {
  // Şu an açık telafi oturumu: planEvents dokunmaz (kind: makeup, edited).
  const d = new Date(now + 3 * 3600_000).toISOString().slice(0, 10).replace(/-/g, '');
  nowEvent = `bm305-telafi-${d}`;
  await inst.collection('events').doc(nowEvent).set({
    courseId: 'bm305',
    termId: '2026-guz',
    departmentId: 'bm',
    instructorUids: [],
    title: `Nesnelerin İnterneti · telafi`,
    roomId: 'B204',
    roomOverride: false,
    deviceIds: [], // öğretmen yükleyince eklenir
    startAt: Timestamp.fromMillis(now - 10 * 60_000),
    endAt: Timestamp.fromMillis(now + 3 * 3600_000),
    kind: 'makeup',
    edited: true,
    openBeforeMin: 10,
    lateAfterMin: 15,
    roster: students.map((s) => s.sid).sort(),
    rosterAt: Timestamp.now(),
    status: 'open',
  });
}

console.log(`${PROJECT}: DPÜ, bölüm BM, dönem 2026 Güz, sınıf B204, cihaz ${DEVICE_ID} (${SSID}) kv${KV}, BM305 Nesnelerin İnterneti, ${students.length} öğrenci`);
console.log(`öğrenci numaraları: ${students[0].no} … ${students.at(-1).no}`);
if (nowEvent) console.log(`açık telafi oturumu: ${nowEvent} (karta: event ${nowEvent})`);
