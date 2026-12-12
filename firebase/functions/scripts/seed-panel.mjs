// Panel denemesi için emulator verisi (yalnızca emulator): seed-dpu.mjs'in üstüne bir öğretmen hesabı,
// açık telafi oturumunda birkaç yoklama, bir "Listede yok" kaydı ve geçen haftanın kapanmış oturumu.
//   PROJECT=demo-burda FIRESTORE_EMULATOR_HOST=127.0.0.1:8080 FIREBASE_AUTH_EMULATOR_HOST=127.0.0.1:9099 \
//     DEVICE_KEY=<32 bayt base64> NOW_EVENT=1 node scripts/seed-dpu.mjs
//   PROJECT=demo-burda FIRESTORE_EMULATOR_HOST=127.0.0.1:8080 FIREBASE_AUTH_EMULATOR_HOST=127.0.0.1:9099 node scripts/seed-panel.mjs
// Giriş: ogretmen@burda.test / 123456 (Öğretmen · Danışman). Bütün adlar ve numaralar sentetiktir.
import { initializeApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { getFirestore, Timestamp } from 'firebase-admin/firestore';

const env = process.env;
if (!env.FIRESTORE_EMULATOR_HOST || !env.FIREBASE_AUTH_EMULATOR_HOST || !env.PROJECT?.startsWith('demo-')) {
  console.error('Yalnızca emulator: PROJECT=demo-…, FIRESTORE_EMULATOR_HOST ve FIREBASE_AUTH_EMULATOR_HOST verilmeli.');
  process.exit(1);
}
initializeApp({ projectId: env.PROJECT });
const db = getFirestore();
const auth = getAuth();
const inst = db.doc('institutions/dpu');
const MIN = 60_000;

// Öğretmen hesabı ve üyeliği: setClaimsMember tetikleyicisi claim'leri yazar.
const email = 'ogretmen@burda.test';
const user = await auth.getUserByEmail(email).catch(() => auth.createUser({ email, password: '123456', displayName: 'Dr. Murat Kaya' }));
await inst.collection('members').doc(user.uid).set({ name: 'Dr. Murat Kaya', email, roles: ['instructor', 'advisor'], departmentIds: ['bm'] });
await inst.collection('courses').doc('bm305').update({ instructorUids: [user.uid] }); // planEvents oturumlara kopyalar

// Açık telafi oturumu: seed-dpu.mjs NOW_EVENT=1 ile yazdı.
const open = (await inst.collection('events').where('kind', '==', 'makeup').where('status', '==', 'open').get()).docs[0];
if (!open) {
  console.error('Açık telafi oturumu yok: önce seed-dpu.mjs NOW_EVENT=1 çalıştırın.');
  process.exit(1);
}
await open.ref.update({ instructorUids: [user.uid] });
const ev = open.data();
const deviceId = env.DEVICE_ID ?? 'esp-f640d4'; // deneme kayıtlarının cihazı (oturumun cihazı öğretmen yükleyince eklenir)
const start = ev.startAt.toMillis();

const students = (await inst.collection('students').where('synthetic', '==', true).get()).docs
  .map((d) => ({ sid: d.id, ...d.data() }))
  .sort((a, b) => a.sid.localeCompare(b.sid));
const app = (s, min, extra = {}) => ({
  instId: 'dpu',
  studentId: s.sid,
  deviceId,
  deviceTime: Timestamp.fromMillis(start + min * MIN),
  timeSource: 'ntp',
  receivedAt: Timestamp.fromMillis(start + min * MIN + 4000),
  phoneKeyId: `seed${s.sid}`,
  listed: true,
  flags: [],
  source: 'app',
  status: null,
  no: s.no,
  name: s.name,
  ...extra,
});
const batch = db.batch();
// 14 öğrenci geldi: ilk 12'si zamanında, 2'si geç (lateAfterMin 15).
students.slice(0, 12).forEach((s, i) => batch.set(open.ref.collection('attendance').doc(s.sid), app(s, -4 + i)));
students.slice(12, 14).forEach((s, i) => batch.set(open.ref.collection('attendance').doc(s.sid), app(s, 18 + i * 3)));
// Listede olmayan öğrenci (başka bölümden): Derse ekle ile listeye alınır.
const guest = { sid: 's-misafir', no: '202613179001', name: 'Deniz Akın' };
batch.set(inst.collection('students').doc(guest.sid), { no: guest.no, name: guest.name, departmentId: 'ee', status: 'active', createdBy: 'app', synthetic: true }, { merge: true });
batch.set(open.ref.collection('attendance').doc(guest.sid), app(guest, 6, { listed: false, flags: ['unlisted'] }));

// Geçen haftanın kapanmış oturumu (Salı 10:00–11:50): ders ayrıntısında ortalama devam için.
const past = Date.parse('2026-12-08T10:00:00+03:00');
const pastRef = inst.collection('events').doc('bm305-2026-12-08-1000');
batch.set(pastRef, {
  courseId: 'bm305', termId: '2026-guz', departmentId: 'bm', instructorUids: [user.uid],
  title: 'Nesnelerin İnterneti · 2026-12-08', roomId: 'B204', roomOverride: false, deviceIds: [deviceId],
  startAt: Timestamp.fromMillis(past), endAt: Timestamp.fromMillis(past + 110 * MIN),
  kind: 'regular', openBeforeMin: 10, lateAfterMin: 15, roster: students.map((s) => s.sid), rosterAt: Timestamp.fromMillis(past - 86_400_000),
  status: 'closed', closedAt: Timestamp.fromMillis(past + 120 * MIN),
  counts: { present: 19, late: 2, absent: 2, excused: 1, unlisted: 0, roster: students.length },
});
students.slice(0, 21).forEach((s, i) => {
  const a = app(s, i < 19 ? i - 5 : 20 + i);
  a.deviceTime = Timestamp.fromMillis(past + (i < 19 ? i - 5 : 20 + i) * MIN);
  batch.set(pastRef.collection('attendance').doc(s.sid), a);
});
batch.set(pastRef.collection('attendance').doc(students[21].sid), {
  instId: 'dpu', studentId: students[21].sid, source: 'manual', listed: true, flags: [], status: 'excused',
  reason: 'Belgeli mazeret', note: null, editedBy: user.uid, editedAt: Timestamp.fromMillis(past + 200 * MIN), no: students[21].no, name: students[21].name,
});
await batch.commit();

console.log(`öğretmen: ${email} / 123456 (uid ${user.uid})`);
console.log(`açık oturum ${open.id}: 14 kayıt + 1 listede yok; geçen hafta: bm305-2026-12-08-1000 (kapalı)`);
