// Firestore sorguları. Kurallar listeyi ancak sorgu yetkiyi kanıtlıyorsa verir: kurum yöneticisi bütün
// dersleri ve oturumları, öğretmen instructorUids'inde olduklarını, bölüm yöneticisi bölümlerininkini sorgular.
import {
  collection,
  doc,
  getDocs,
  onSnapshot,
  query,
  serverTimestamp,
  Timestamp,
  updateDoc,
  where,
  writeBatch,
} from 'firebase/firestore';
import { db } from './firebase.js';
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
