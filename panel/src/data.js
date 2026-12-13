// Firestore sorguları. Kurallar listeyi ancak sorgu yetkiyi kanıtlıyorsa verir: kurum yöneticisi bütün
// dersleri ve oturumları, öğretmen instructorUids'inde olduklarını, bölüm yöneticisi bölümlerininkini sorgular.
import {
  collection,
  deleteDoc,
  doc,
  getDocs,
  onSnapshot,
  query,
  serverTimestamp,
  setDoc,
  Timestamp,
  updateDoc,
  where,
  writeBatch,
} from 'firebase/firestore';
import { sendPasswordResetEmail } from 'firebase/auth';
import { auth, call, db } from './firebase.js';
import { session } from './session.js';

const instCol = (...path) => collection(db, 'institutions', session.inst, ...path);
const instDoc = (...path) => doc(db, 'institutions', session.inst, ...path);

/** Rolüne göre sorgular; birden çok rolün sonuçları kimliğe göre birleşir. */
function scoped(name, extra) {
  if (session.instAdmin) return [query(instCol(name), ...extra)];
  const qs = [];
  if (session.roles.includes('instructor')) qs.push(query(instCol(name), where('instructorUids', 'array-contains', session.user.uid), ...extra));
  const depts = session.claims.depts ?? [];
  if (session.roles.includes('dept_admin') && depts.length) qs.push(query(instCol(name), where('departmentId', 'in', depts.slice(0, 30)), ...extra));
  return qs;
}

/** Birden çok sorguyu dinler, birleşik ve sıralı listeyi verir. Dönen fonksiyon dinlemeyi bırakır. */
function watchMany(qs, cb, sort, onError) {
  const parts = qs.map(() => new Map());
  const emit = () => {
    const all = new Map();
    for (const p of parts) for (const [k, v] of p) all.set(k, v);
    cb([...all.values()].sort(sort));
  };
  if (!qs.length) cb([]);
  const offs = qs.map((q, i) =>
    onSnapshot(
      q,
      (snap) => {
        parts[i] = new Map(snap.docs.map((d) => [d.id, { id: d.id, ...d.data() }]));
        emit();
      },
      onError,
    ),
  );
  return () => offs.forEach((f) => f());
}

const byStart = (a, b) => a.startAt.toMillis() - b.startAt.toMillis();

export const watchEventsBetween = (from, to, cb, onError) =>
  watchMany(
    scoped('events', [where('startAt', '>=', Timestamp.fromMillis(from)), where('startAt', '<', Timestamp.fromMillis(to))]),
    cb,
    byStart,
    onError,
  );

export const watchCourses = (cb, onError) =>
  watchMany(scoped('courses', []), cb, (a, b) => String(a.code).localeCompare(String(b.code), 'tr'), onError);

// Yalnızca courseId süzgeci kurallarda öğretmenin yetkisini kanıtlamaz; rol süzgeci de eklenir, sıralama istemcide.
export const watchCourseEvents = (courseId, cb, onError) =>
  watchMany(scoped('events', [where('courseId', '==', courseId)]), cb, byStart, onError);

export const watchEvent = (id, cb, onError) =>
  onSnapshot(instDoc('events', id), (s) => cb(s.exists() ? { id: s.id, ...s.data() } : null), onError);

export const watchAttendance = (eventId, cb, onError) =>
  onSnapshot(instCol('events', eventId, 'attendance'), (s) => cb(s.docs.map((d) => ({ id: d.id, ...d.data() }))), onError);

/** Cihazın makbuz kaydı (cihaz internete çıkınca yüklenir): Yolda sayısı için. */
export const watchIssued = (eventId, cb) =>
  onSnapshot(instCol('events', eventId, 'issued'), (s) => cb(s.docs.map((d) => d.id)), () => cb([]));

/** Öğretmene bildir istekleri (öğrenci başına bir istek, belge kimliği öğrencinin kimliği). Okunamazsa boş. */
export const watchRequests = (eventId, cb) =>
  onSnapshot(instCol('events', eventId, 'requests'), (s) => cb(s.docs.map((d) => ({ id: d.id, ...d.data() }))), () => cb([]));

const closed = (status) => ({ status, closedBy: session.user.uid, closedAt: serverTimestamp() });

/** İsteği kapatır: "closed" (Kapat) ya da "fixed" (öğrencinin kaydı düzeltildi). */
export const closeRequest = (eventId, sid, status = 'closed') => updateDoc(instDoc('events', eventId, 'requests', sid), closed(status));

export const watchEnrollments = (courseId, cb, onError) =>
  onSnapshot(instCol('courses', courseId, 'enrollments'), (s) => cb(s.docs.map((d) => ({ id: d.id, ...d.data() }))), onError);

export async function memberNames(uids) {
  if (!uids?.length) return {};
  const snap = await getDocs(query(instCol('members'), where('__name__', 'in', uids.slice(0, 30)))).catch(() => null);
  return Object.fromEntries((snap?.docs ?? []).map((d) => [d.id, d.data().name ?? d.data().email ?? d.id]));
}

/**
 * Elle düzeltme (PROJE.md §4.1): kayıt silinmez; durum, gerekçe ve not yazılır, edits'e değişmez bir satır eklenir.
 * Kaydı olmayan öğrenci için source: "manual" kayıt açılır.
 */
export async function correct(event, sid, att, { to, from, reason, note, no, name, fixRequest = false }) {
  const uid = session.user.uid;
  const ref = instDoc('events', event.id, 'attendance', sid);
  const b = writeBatch(db);
  const fields = { status: to, reason, note: note || null, editedBy: uid, editedAt: serverTimestamp() };
  if (att) {
    b.update(ref, fields);
  } else {
    b.set(ref, { instId: session.inst, studentId: sid, source: 'manual', listed: true, flags: [], no: no ?? null, name: name ?? null, ...fields });
  }
  b.set(doc(collection(ref, 'edits')), { from: from ?? null, to, reason, note: note || null, by: uid, at: serverTimestamp() });
  // Öğrencinin açık "Öğretmene bildir" isteği aynı yazımda "Düzeltildi" olarak kapanır.
  if (fixRequest) b.update(instDoc('events', event.id, 'requests', sid), closed('fixed'));
  await b.commit();
}

/** Derse ekle: Listede yok kaydındaki öğrenciyi dersin listesine ekler ve kaydı listeye alır. */
export async function addToCourse(event, att) {
  const uid = session.user.uid;
  const b = writeBatch(db);
  b.set(instDoc('courses', event.courseId, 'enrollments', att.id), {
    instId: session.inst,
    studentId: att.id,
    no: att.no ?? null,
    name: att.name ?? null,
    departmentId: event.departmentId ?? null,
    status: 'active',
    kind: null,
    source: 'manual',
    addedBy: uid,
    updatedAt: serverTimestamp(),
  });
  b.update(instDoc('events', event.id, 'attendance', att.id), { listed: true, editedBy: uid, editedAt: serverTimestamp() });
  await b.commit();
}

// ---------- kurum verisi: bölümler, dönemler, sınıflar, kullanıcılar ----------

/** Bir koleksiyonun bütün belgeleri, kimliğe ya da verilen alana göre sıralı. */
const watchAll = (name, cb, by = 'id') =>
  onSnapshot(
    instCol(name),
    (s) => cb(s.docs.map((d) => ({ id: d.id, ...d.data() })).sort((a, b) => String(a[by] ?? a.id).localeCompare(String(b[by] ?? b.id), 'tr'))),
    () => cb([]),
  );
export const watchDepartments = (cb) => watchAll('departments', cb, 'name');
export const watchTerms = (cb) => watchAll('terms', cb, 'startDate');
export const watchRooms = (cb) => watchAll('rooms', cb, 'code');
export const watchMembers = (cb) => watchAll('members', cb, 'name');

export const watchCourse = (id, cb, onError) =>
  onSnapshot(instDoc('courses', id), (s) => cb(s.exists() ? { id: s.id, ...s.data() } : null), onError);

/** Yeni ders (kimlik koddan ve dönemden: "bm309-2027-bahar") ya da var olan dersin güncellenmesi. planEvents oturumları üretir. */
export async function saveCourse(id, data) {
  if (id) {
    await updateDoc(instDoc('courses', id), { ...data, updatedAt: serverTimestamp() });
    return id;
  }
  const newId = `${slug(data.code)}-${data.termId}`;
  await setDoc(instDoc('courses', newId), { ...data, createdBy: session.user.uid, updatedAt: serverTimestamp() });
  return newId;
}

/** Firestore ve cihaz için güvenli kimlik parçası: küçük harf, Türkçe harfler sadeleşir. */
export function slug(s) {
  return String(s)
    .toLocaleLowerCase('tr-TR')
    .replace(/[çğıöşü]/g, (c) => ({ ç: 'c', ğ: 'g', ı: 'i', ö: 'o', ş: 's', ü: 'u' })[c])
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-+|-+$/g, '');
}

/**
 * Kayıt değişikliklerini yazar (Liste ekle). Her değişiklik: { courseId, sid, no, name, departmentId, status, kind }.
 * Kayıt silinmez; listeden çıkan "dropped" olur. buildRoster gelecekteki oturumların listesini yeniden yazar.
 */
export async function applyEnrollments(changes) {
  const uid = session.user.uid;
  for (let i = 0; i < changes.length; i += 400) {
    const b = writeBatch(db);
    for (const c of changes.slice(i, i + 400)) {
      b.set(
        instDoc('courses', c.courseId, 'enrollments', c.sid),
        {
          instId: session.inst,
          studentId: c.sid,
          no: c.no ?? null,
          name: c.name ?? null,
          departmentId: c.departmentId ?? null,
          status: c.status,
          kind: c.kind ?? null,
          source: 'manual',
          addedBy: uid,
          updatedAt: serverTimestamp(),
        },
        { merge: true },
      );
    }
    await b.commit();
  }
}

/** Öğrenci numaralarına karşılık gelen öğrenci belgeleri (yalnızca yöneticiler okuyabilir; okuyamazsa boş). */
export async function studentsByNo(nos) {
  const out = new Map();
  for (let i = 0; i < nos.length; i += 30) {
    const snap = await getDocs(query(instCol('students'), where('no', 'in', nos.slice(i, i + 30)))).catch(() => null);
    for (const d of snap?.docs ?? []) out.set(String(d.data().no), { id: d.id, ...d.data() });
  }
  return out;
}

/** Dersin bütün kayıtları (bir kez okunur; Liste ekle önizlemesi için). */
export async function enrollmentsOf(courseId) {
  const snap = await getDocs(instCol('courses', courseId, 'enrollments'));
  return snap.docs.map((d) => ({ id: d.id, ...d.data() }));
}

/** Tek kaydın durumu: aktif, bıraktı, dondurdu. */
export const setEnrollmentStatus = (courseId, sid, status) =>
  updateDoc(instDoc('courses', courseId, 'enrollments', sid), { status, addedBy: session.user.uid, updatedAt: serverTimestamp() });

// ---------- oturumlar: taşı, iptal et, telafi (editEvent Function'ı; kurallar istemciye kapalı) ----------
export const moveEvent = (eventId, w) => call('editEvent', { inst: session.inst, action: 'move', eventId, ...w });
export const cancelEvent = (eventId, reason, makeup) => call('editEvent', { inst: session.inst, action: 'cancel', eventId, reason, ...(makeup ? { makeup } : {}) });
export const addEvent = (courseId, w) => call('editEvent', { inst: session.inst, action: 'add', courseId, ...w });

// ---------- cihazlar ----------
export const watchDevices = (cb) =>
  onSnapshot(
    instCol('devices'),
    (s) => cb(s.docs.map((d) => ({ id: d.id, ...d.data() })).sort((a, b) => (a.no ?? 1e9) - (b.no ?? 1e9) || a.id.localeCompare(b.id))),
    () => cb([]),
  );
export const watchDevice = (id, cb) => onSnapshot(instDoc('devices', id), (s) => cb(s.exists() ? { id: s.id, ...s.data() } : null), () => cb(null));
export const watchNetwork = (cb) => onSnapshot(instDoc('network', 'current'), (s) => cb(s.data() ?? null), () => cb(null));

/** Kaybolan ya da çalınan cihaz: bu andan sonraki makbuzları reddedilir, öncekiler geçerli kalır (submitCheckin). */
export const disableDevice = (id) => updateDoc(instDoc('devices', id), { enabled: false, disabledAt: serverTimestamp(), disabledBy: session.user.uid });

/** Cihazı kurar ya da anahtarını yeniler. Anahtar karttan gelir, burada saklanmaz. */
export const provisionDevice = ({ deviceId, key, kv, no }) => call('provisionDevice', { inst: session.inst, deviceId, key, kv, no });

// ---------- ayarlar (kurum yöneticisi; kurallar yazmayı yalnızca ona açar) ----------
export const saveInstitution = (fields) => updateDoc(instDoc(), { ...fields, updatedAt: serverTimestamp() });
export const saveDepartment = (id, data) => setDoc(instDoc('departments', id), data, { merge: true });
export const saveTerm = (id, data) => setDoc(instDoc('terms', id), data, { merge: true });
export const saveRoom = (id, data) => setDoc(instDoc('rooms', id), data, { merge: true });

/** E-postayla kişi ekler (hesabı yoksa açılır) ve yeni hesaba şifre belirleme bağlantısı gönderir. */
export async function inviteMember({ email, name, roles, departmentIds }) {
  const r = await call('inviteMember', { inst: session.inst, email, name, roles, departmentIds });
  if (r.created) await sendPasswordResetEmail(auth, email.trim().toLowerCase());
  return r;
}
export const updateMember = (uid, data) => updateDoc(instDoc('members', uid), { ...data, updatedAt: serverTimestamp() });
export const removeMember = (uid) => deleteDoc(instDoc('members', uid));
export const resendInvite = (email) => sendPasswordResetEmail(auth, email);
