// Firestore sorguları. Kurallar listeyi ancak sorgu yetkiyi kanıtlıyorsa verir: kurum yöneticisi bütün
// dersleri ve oturumları, öğretmen instructorUids'inde olduklarını, bölüm yöneticisi bölümlerininkini sorgular.
import {
  arrayRemove,
  arrayUnion,
  collection,
  deleteDoc,
  doc,
  getDoc,
  getDocFromCache,
  getDocs,
  getDocsFromServer,
  onSnapshot,
  query,
  queryEqual,
  refEqual,
  runTransaction,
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
import { classify } from './attendance.js';
import { offlineSince } from './ui.js';

const instCol = (...path) => collection(db, 'institutions', session.inst, ...path);
const instDoc = (...path) => doc(db, 'institutions', session.inst, ...path);

const open = new Set(); // süren dinlemeler: { ref, known }
const sameRef = (a, b) => (a.type === 'document' || b.type === 'document' ? a.type === b.type && refEqual(a, b) : queryEqual(a, b));

/**
 * Belgeyi ya da sorguyu dinler; ilk cevabı sunucu onaylayana kadar vermez. Önbellek yarım ya da boş olabilir, ondan
 * "ders yok" ya da "cihaz kayıtlı değil" denmez. Sunucuya ulaşılamazsa onError({ code: 'unavailable' }) gelir ama
 * dinleme sürer: cevap sonradan gelirse cb yine çağrılır, ekran hatasını o zaman siler.
 *
 * Bırakılan dinleme yarım dakika daha, bağlantı kopuksa gelene kadar açık kalır. Aynı veriyi isteyen yeni ekran onu
 * beklemeden gösterir: Bugün ile yoklama listesi arasında internet yokken de gidip gelinir.
 */
function listen(ref, cb, onError) {
  const me = { ref, known: [...open].some((o) => o.known && sameRef(o.ref, ref)), cached: false };
  let left = false;
  open.add(me);
  const late = me.known ? 0 : setTimeout(() => onError?.({ code: 'unavailable' }), offlineSince.value ? 0 : 8000);
  const off = onSnapshot(
    ref,
    { includeMetadataChanges: true }, // önbellekle aynı olan cevabın sunucuca onaylandığı da duyulsun
    (s) => {
      me.cached = s.metadata.fromCache;
      if (left || (!me.known && me.cached)) return;
      me.known = true;
      clearTimeout(late);
      cb(s);
    },
    (e) => {
      open.delete(me);
      clearTimeout(late);
      if (!left) onError?.(e);
    },
  );
  const shut = () => {
    if (session.user && me.known && (me.cached || offlineSince.value)) return setTimeout(shut, 5000);
    open.delete(me);
    off();
  };
  return () => {
    left = true;
    clearTimeout(late);
    if (session.user) setTimeout(shut, 30_000);
    else shut();
  };
}
const docsOf = (s) => s.docs.map((d) => ({ id: d.id, ...d.data() }));
const docOf = (s) => (s.exists() ? { id: s.id, ...s.data() } : null);
/** Okuma yetkisi yoksa boş liste; sunucuya ulaşılamıyorsa bilinmiyor, bir şey verilmez. */
const none = (cb, v = []) => (e) => e.code === 'unavailable' || cb(v);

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
  const parts = qs.map(() => null);
  const emit = () => {
    if (parts.includes(null)) return; // ilk sorgu tek başına yarım liste gösterir (öğretmen ve bölüm yöneticisi olan kişide)
    const all = new Map();
    for (const p of parts) for (const [k, v] of p) all.set(k, v);
    cb([...all.values()].sort(sort));
  };
  if (!qs.length) cb([]);
  const offs = qs.map((q, i) =>
    listen(
      q,
      (snap) => {
        parts[i] = new Map(docsOf(snap).map((d) => [d.id, d]));
        emit();
      },
      (e) => {
        onError?.(e);
        if (qs.length === 1 || e.code === 'unavailable') return;
        parts[i] ??= new Map(); // öteki sorgunun bildikleri yine görünür
        emit();
      },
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

/** cb(oturum ya da null, önbellekten mi): bağlantı sonradan kopunca ikinci değer true olur, sayılar tazelenmiyor demektir. */
export const watchEvent = (id, cb, onError) =>
  listen(instDoc('events', id), (s) => cb(docOf(s), s.metadata.fromCache), onError);

export const watchAttendance = (eventId, cb, onError) =>
  listen(instCol('events', eventId, 'attendance'), (s) => cb(docsOf(s)), onError);

/** Cihazın makbuz kaydı (cihaz internete çıkınca yüklenir): Yolda sayısı için. */
export const watchIssued = (eventId, cb) =>
  onSnapshot(instCol('events', eventId, 'issued'), (s) => cb(s.docs.map((d) => d.id)), () => cb([]));

/** Öğretmene bildir istekleri (öğrenci başına bir istek, belge kimliği öğrencinin kimliği). Okunamazsa boş. */
export const watchRequests = (eventId, cb) =>
  onSnapshot(instCol('events', eventId, 'requests'), (s) => cb(docsOf(s)), () => cb([]));

const closed = (status) => ({ status, closedBy: session.user.uid, closedAt: serverTimestamp() });

/** İsteği kapatır: "closed" (Kapat) ya da "fixed" (öğrencinin kaydı düzeltildi). */
export const closeRequest = (eventId, sid, status = 'closed') => updateDoc(instDoc('events', eventId, 'requests', sid), closed(status));

export const watchEnrollments = (courseId, cb, onError) =>
  listen(instCol('courses', courseId, 'enrollments'), (s) => cb(docsOf(s)), onError);

export async function memberNames(uids) {
  if (!uids?.length) return {};
  const snap = await getDocs(query(instCol('members'), where('__name__', 'in', uids.slice(0, 30)))).catch(() => null);
  return Object.fromEntries((snap?.docs ?? []).map((d) => [d.id, d.data().name ?? d.data().email ?? d.id]));
}

/** Cihazın adı ("burda-007"); okunamıyorsa boş. */
export const deviceName = async (id) => (await getDoc(instDoc('devices', id)).catch(() => null))?.data()?.name ?? '';

/**
 * Elle düzeltme (PROJE.md §4.1): kayıt silinmez; durum, gerekçe ve not yazılır, edits'e değişmez bir satır eklenir.
 * Kaydı olmayan öğrenci için source: "manual" kayıt açılır.
 */
export async function correct(event, sid, att, { to, from, reason, note, no, name, fixRequest = false }) {
  const uid = session.user.uid;
  const ref = instDoc('events', event.id, 'attendance', sid);
  // Pencere açıkken makbuz gelmiş olabilir: var olan kaydın üstüne yenisi yazılmaz (kurallar reddeder).
  if (!att) {
    att = (await getDocFromCache(ref).catch(() => null))?.data() ?? null;
    if (att) from = classify(att, event, (event.roster ?? []).includes(sid));
  }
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

/**
 * Derse ekle: Listede yok kaydındaki öğrenciyi dersin listesine ekler ve kaydı listeye alır. Dersi bırakmış ya da
 * dondurmuş öğrencinin kaydı zaten vardır; adı, bölümü ve türü (Alttan, Erasmus) korunur.
 */
export async function addToCourse(event, att) {
  const uid = session.user.uid;
  const ref = instDoc('courses', event.courseId, 'enrollments', att.id);
  const old = (await getDocFromCache(ref).catch(() => null))?.data(); // liste iki ekranda da dinleniyor
  const b = writeBatch(db);
  b.set(ref, {
    instId: session.inst,
    studentId: att.id,
    no: old?.no ?? att.no ?? null,
    name: old?.name ?? att.name ?? null,
    departmentId: old?.departmentId ?? event.departmentId ?? null,
    status: 'active',
    kind: old?.kind ?? null,
    source: 'manual',
    addedBy: uid,
    updatedAt: serverTimestamp(),
  });
  b.update(instDoc('events', event.id, 'attendance', att.id), { listed: true, editedBy: uid, editedAt: serverTimestamp() });
  await b.commit();
}

// ---------- kurum verisi: bölümler, dönemler, sınıflar, kullanıcılar ----------

/** Bir koleksiyonun bütün belgeleri, kimliğe ya da verilen alana göre sıralı. */
const watchAll = (name, cb, by = 'id', onError = none(cb)) =>
  listen(instCol(name), (s) => cb(docsOf(s).sort((a, b) => String(a[by] ?? a.id).localeCompare(String(b[by] ?? b.id), 'tr'))), onError);
export const watchDepartments = (cb, onError) => watchAll('departments', cb, 'name', onError);
export const watchTerms = (cb, onError) => watchAll('terms', cb, 'startDate', onError);
export const watchRooms = (cb, onError) => watchAll('rooms', cb, 'code', onError);
export const watchMembers = (cb, onError) => watchAll('members', cb, 'name', onError);

export const watchCourse = (id, cb, onError) => listen(instDoc('courses', id), (s) => cb(docOf(s)), onError);

/** Yeni ders (kimlik koddan ve dönemden: "bm309-2027-bahar") ya da var olan dersin güncellenmesi. planEvents oturumları üretir. */
export async function saveCourse(id, data) {
  if (id) {
    await updateDoc(instDoc('courses', id), { ...data, updatedAt: serverTimestamp() });
    return id;
  }
  const newId = `${slug(data.code)}-${data.termId}`;
  // Aynı kimlikteki dersin üstüne yazılmaz. Okuma yetkisi yoksa ders ya yoktur ya da başkasınındır; ikincisinde kurallar yazmayı
  // reddeder. Sunucuya ulaşılamadıysa yazılmaz: yazım sırada beklerken aynı ders başka yerde açılıp ezilebilirdi.
  const old = await getDoc(instDoc('courses', newId)).catch((e) => {
    if (e.code === 'unavailable') throw e;
    return null;
  });
  if (old?.exists()) throw Object.assign(new Error('exists'), { reason: 'exists' });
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
 * En çok 400'lük parçalarla yazar, her parçadan sonra onWritten(yazılan sayısı): yarıda kesilirse kaçının yazıldığı bilinir.
 * Bir parçada en çok 10 ders olur, çünkü kurallar her ders için ayrı belge okur ve bunun sınırı vardır.
 */
export async function applyEnrollments(changes, onWritten = () => {}) {
  const uid = session.user.uid;
  const all = [...changes].sort((a, b) => (a.courseId < b.courseId ? -1 : a.courseId > b.courseId ? 1 : 0));
  for (let i = 0; i < all.length; ) {
    const b = writeBatch(db);
    const from = i;
    const courses = new Set();
    for (; i < all.length && i - from < 400; i++) {
      const c = all[i];
      if (courses.size === 10 && !courses.has(c.courseId)) break;
      courses.add(c.courseId);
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
    onWritten(i);
  }
}

/**
 * Öğrenci numaralarına karşılık gelen öğrenci belgeleri. Yalnızca yöneticiler okuyabilir, öğretmende boş döner. Bağlantı hatası
 * yutulmaz: belgesi olan öğrenci yok sanılırsa ikinci bir kimlikle yazılır.
 */
export async function studentsByNo(nos) {
  const out = new Map();
  for (let i = 0; i < nos.length; i += 30) {
    const snap = await getDocsFromServer(query(instCol('students'), where('no', 'in', nos.slice(i, i + 30)))).catch((e) => {
      if (e.code !== 'permission-denied') throw e;
    });
    if (!snap) break;
    for (const d of snap?.docs ?? []) out.set(String(d.data().no), { id: d.id, ...d.data() });
  }
  return out;
}

/** Dersin bütün kayıtları (bir kez, sunucudan: internet yokken getDocs boş liste döner ve herkes yeni sanılır). */
export async function enrollmentsOf(courseId) {
  const snap = await getDocsFromServer(instCol('courses', courseId, 'enrollments'));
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
export const watchDevices = (cb, onError = none(cb)) =>
  listen(instCol('devices'), (s) => cb(docsOf(s).sort((a, b) => (a.no ?? 1e9) - (b.no ?? 1e9) || a.id.localeCompare(b.id))), onError);
/** Sunucuya varmamış yazımımız verilmez: kapatılamayan cihaz "Devre dışı" görünmesin. */
export const watchDevice = (id, cb, onError) => listen(instDoc('devices', id), (s) => s.metadata.hasPendingWrites || cb(docOf(s)), onError);
/** Cihazın yüklendiği oturumlar, yenisi önce (sorgu yalnız kurum yöneticisinindir; sıralama istemcide, dizin gerekmez). */
export const watchDeviceEvents = (id, cb, onError) =>
  listen(query(instCol('events'), where('deviceIds', 'array-contains', id)), (s) => cb(docsOf(s).sort((a, b) => byStart(b, a))), onError);
export const watchNetwork = (cb, onError = none(cb, null)) => listen(instDoc('network', 'current'), (s) => cb(s.data() ?? null), onError);

/** Kaybolan ya da çalınan cihaz: bu andan sonraki makbuzları reddedilir, öncekiler geçerli kalır (submitCheckin). */
export const disableDevice = (id) => updateDoc(instDoc('devices', id), { enabled: false, disabledAt: serverTimestamp(), disabledBy: session.user.uid });

/** Cihazı kurar ya da anahtarını yeniler. Anahtar karttan gelir, burada saklanmaz. */
export const provisionDevice = ({ deviceId, key, kv, no }) => call('provisionDevice', { inst: session.inst, deviceId, key, kv, no });

// ---------- ayarlar (kurum yöneticisi; kurallar yazmayı yalnızca ona açar) ----------
/** Kurum belgesi; sunucuya henüz varmamış kendi yazımımız verilmez (reddedilirse ekranda kaydolmuş görünmesin). */
export const watchInstitution = (cb, onError) =>
  listen(instDoc(), (s) => s.metadata.hasPendingWrites || cb(s.data() ?? null), onError);
export const saveInstitution = (fields) => updateDoc(instDoc(), { ...fields, updatedAt: serverTimestamp() });
export const saveDepartment = (id, data) => setDoc(instDoc('departments', id), data, { merge: true });
export const saveTerm = (id, data) => setDoc(instDoc('terms', id), data, { merge: true });
export const saveRoom = (id, data) => setDoc(instDoc('rooms', id), data, { merge: true });
/** Yeni bölüm, dönem ya da sınıf: aynı kimlikte belge varsa üstüne yazmaz, e.reason "exists" ile reddeder. */
export const createRecord = (name, id, data) =>
  runTransaction(db, async (t) => {
    if ((await t.get(instDoc(name, id))).exists()) throw Object.assign(new Error('exists'), { reason: 'exists' });
    t.set(instDoc(name, id), data);
  });
/** Tatil: "2026-10-29" ya da { start, end }. Liste baştan yazılmaz; aynı anda eklenen başka tatil silinmez. */
export const addHoliday = (id, h) => updateDoc(instDoc('terms', id), { holidays: arrayUnion(h) });
export const removeHoliday = (id, h) => updateDoc(instDoc('terms', id), { holidays: arrayRemove(h) });

/**
 * E-postayla kişi ekler (hesabı yoksa açılır) ve yeni hesaba şifre belirleme bağlantısı gönderir.
 * Kişi eklendi ama e-posta gitmediyse hata değil, mailed: false döner.
 */
export async function inviteMember({ email, name, roles, departmentIds }) {
  const r = await call('inviteMember', { inst: session.inst, email, name, roles, departmentIds });
  const mailed = r.created && (await sendPasswordResetEmail(auth, email.trim().toLowerCase()).then(() => true, () => false));
  return { ...r, mailed };
}
export const updateMember = (uid, data) => updateDoc(instDoc('members', uid), { ...data, updatedAt: serverTimestamp() });
export const removeMember = (uid) => deleteDoc(instDoc('members', uid));
export const resendInvite = (email) => sendPasswordResetEmail(auth, email);
