// Panelin yönetim sayfalarını denemek için emulator verisi (yalnızca emulator): seed-dpu.mjs'in üstüne bir kurum yöneticisi,
// ikinci bir öğretmen, ikinci bölüm, gelecek dönem ve iki sınıf.
//   PROJECT=demo-burda FIRESTORE_EMULATOR_HOST=127.0.0.1:8080 FIREBASE_AUTH_EMULATOR_HOST=127.0.0.1:9099 node scripts/seed-admin.mjs
// Giriş: yonetici@burda.test / 123456 (Kurum yöneticisi). Bütün adlar sentetiktir.
import { initializeApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { getFirestore } from 'firebase-admin/firestore';

const env = process.env;
if (!env.FIRESTORE_EMULATOR_HOST || !env.FIREBASE_AUTH_EMULATOR_HOST || !env.PROJECT?.startsWith('demo-')) {
  console.error('Yalnızca emulator: PROJECT=demo-…, FIRESTORE_EMULATOR_HOST ve FIREBASE_AUTH_EMULATOR_HOST verilmeli.');
  process.exit(1);
}
initializeApp({ projectId: env.PROJECT });
const db = getFirestore();
const auth = getAuth();
const inst = db.doc('institutions/dpu');

async function member(email, name, roles, departmentIds) {
  const user = await auth.getUserByEmail(email).catch(() => auth.createUser({ email, password: '123456', displayName: name }));
  await inst.collection('members').doc(user.uid).set({ name, email, roles, departmentIds });
  return user.uid;
}

await Promise.all([
  member('yonetici@burda.test', 'Ayşe Demir', ['inst_admin'], []),
  member('ogretmen2@burda.test', 'Dr. Selin Aktaş', ['instructor'], ['bm']),
  inst.collection('departments').doc('ee').set({ code: 'EE', name: 'Elektrik-Elektronik Mühendisliği' }),
  inst.collection('terms').doc('2027-bahar').set({
    name: '2027 Bahar',
    startDate: '2027-02-15',
    endDate: '2027-05-28',
    holidays: ['2027-04-23', '2027-05-01', '2027-05-19'],
  }),
  inst.collection('rooms').doc('A201').set({ code: 'A201', building: 'Mühendislik Fakültesi', capacity: 120 }),
  inst.collection('rooms').doc('AMFI1').set({ code: 'Amfi 1', building: 'Mühendislik Fakültesi', capacity: 200 }),
]);
console.log('yönetici: yonetici@burda.test / 123456 · öğretmen: ogretmen2@burda.test / 123456');
