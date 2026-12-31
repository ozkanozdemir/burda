// editEvent (PROJE.md §3.5 "Etkinlikler", "Oturumu düzenle"): tek oturumu taşır ya da iptal eder, telafi ya da ek oturum açar.
// Dersin haftalık programına dokunmaz; değişen oturum "edited" olur, planEvents bir daha yazmaz. Kurallar oturum yazmayı
// istemciye kapatır (öğrenci listesi, cihazlar ve saatler backend'den gelir); panel bu Function'ı çağırır.
//
// İstek: { inst, action, ... }
//   move:   { eventId, date, start, end, roomId? }   yoklaması açılmamış planlı oturum; yeni saat gelecekte
//   cancel: { eventId, reason, makeup?: { date, start, end, roomId? } }   kaydı olmayan planlı ya da açık oturum
//   add:    { courseId, date, start, end, roomId? }   telafi ya da ek oturum (tek sefer, dersin listesiyle)
// Cevap: { eventId?, makeupId? }
//
// Taşınan ya da iptal edilen oturumun cihaz listesi boşalır: cihazdaki bilet eski saati taşır, öğretmen yeniden yükler.

import { FieldValue, Timestamp, type DocumentData, type Firestore, type Transaction } from 'firebase-admin/firestore';

import type { Caller } from './checkin.js';
import { DEFAULT_OPEN_BEFORE_MIN } from './checkin.js';
import { TZ_OFFSET_MIN } from './plan.js';
import { CheckinError as ApiError } from './receipt.js';
import { canLoad } from './ticket.js';

const ID = /^[A-Za-z0-9_-]{1,100}$/;
const DATE = /^\d{4}-\d{2}-\d{2}$/;
const TIME = /^([01]\d|2[0-3]):[0-5]\d$/;
const MAX_LEN_MS = 8 * 3600_000;
const AHEAD_MS = 400 * 86_400_000;
const ms = (t: unknown) => (t instanceof Timestamp ? t.toMillis() : 0);
const str = (x: unknown) => (typeof x === 'string' ? x : '');

interface When {
  date: string;
  start: string;
  startAt: number;
  endAt: number;
  roomId: string | null;
}

/** Yerel tarih ve saatler (İstanbul, UTC+3) → UTC; gelecekte, makul uzunlukta. */
function when(d: Record<string, unknown>, now: number, prefix = ''): When {
  const date = str(d.date);
  const start = str(d.start);
  const end = str(d.end);
  if (!DATE.test(date)) throw new ApiError(`format:${prefix}date`, 'invalid-argument');
  if (!TIME.test(start) || !TIME.test(end)) throw new ApiError(`format:${prefix}time`, 'invalid-argument');
  const day = Date.parse(`${date}T00:00:00Z`);
  const at = (hhmm: string) => day + (Number(hhmm.slice(0, 2)) * 60 + Number(hhmm.slice(3)) - TZ_OFFSET_MIN) * 60_000;
  const startAt = at(start);
  const endAt = at(end);
  if (Number.isNaN(day) || endAt <= startAt || endAt - startAt > MAX_LEN_MS) throw new ApiError(`${prefix}range`, 'invalid-argument');
  if (startAt <= now) throw new ApiError(`${prefix}past`, 'failed-precondition');
  if (startAt > now + AHEAD_MS) throw new ApiError(`${prefix}far`, 'invalid-argument');
  const roomId = d.roomId == null || d.roomId === '' ? null : str(d.roomId);
  if (roomId !== null && !ID.test(roomId)) throw new ApiError(`format:${prefix}roomId`, 'invalid-argument');
  return { date, start, startAt, endAt, roomId };
}

const openAt = (e: DocumentData) => ms(e.startAt) - (typeof e.openBeforeMin === 'number' ? e.openBeforeMin : DEFAULT_OPEN_BEFORE_MIN) * 60_000;

type Result = { eventId?: string; makeupId?: string };

/** Denetimler ve yazma tek işlemde: aynı anda gelen iki istekten sonraki, öncekinin yazdığını görür (ör. overlap, closed). */
export const editEventCore = (db: Firestore, caller: Caller | undefined, data: unknown, now = Date.now()): Promise<Result> =>
  db.runTransaction((tx) => edit(db, tx, caller, data, now));

async function edit(db: Firestore, tx: Transaction, caller: Caller | undefined, data: unknown, now: number): Promise<Result> {
  if (!caller) throw new ApiError('auth', 'unauthenticated');
  const d = (data ?? {}) as Record<string, unknown>;
  const inst = str(d.inst);
  if (!ID.test(inst)) throw new ApiError('format:inst', 'invalid-argument');
  const action = str(d.action);
  if (!['move', 'cancel', 'add'].includes(action)) throw new ApiError('format:action', 'invalid-argument');
  const instRef = db.doc(`institutions/${inst}`);

  // Ders: yetki ve yeni oturumun bilgileri dersten (öğretmenler, bölüm, dönem, kurallar).
  let event: DocumentData | undefined;
  const eventId = str(d.eventId);
  if (action !== 'add') {
    if (!ID.test(eventId)) throw new ApiError('format:eventId', 'invalid-argument');
    event = (await tx.get(instRef.collection('events').doc(eventId))).data();
    if (!event) throw new ApiError('event', 'not-found');
  }
  const courseId = action === 'add' ? str(d.courseId) : str(event!.courseId);
  if (!ID.test(courseId)) throw new ApiError('format:courseId', 'invalid-argument');
  const [courseSnap, instSnap] = await Promise.all([tx.get(instRef.collection('courses').doc(courseId)), tx.get(instRef)]);
  const course = courseSnap.data();
  if (!course) throw new ApiError('course', 'not-found');
  if (!canLoad(caller, inst, course) && !(event && canLoad(caller, inst, event))) throw new ApiError('role', 'permission-denied');

  const roomOk = async (roomId: string | null) => {
    if (roomId && !(await tx.get(instRef.collection('rooms').doc(roomId))).exists) throw new ApiError('room', 'failed-precondition');
  };
  const audit = { edited: true, updatedAt: FieldValue.serverTimestamp(), updatedBy: caller.uid };

  // Dersin iptal edilmemiş başka bir oturumuyla çakışan saat (ör. telafi haftaya, dersin kendi saatine düştü) kabul edilmez.
  const clash = async (w: When, except: string[]) => {
    const all = await tx.get(instRef.collection('events').where('courseId', '==', courseId));
    const hit = all.docs.find((x) => !except.includes(x.id) && x.data().status !== 'cancelled' && ms(x.data().startAt) < w.endAt && w.startAt < ms(x.data().endAt));
    if (hit) throw new ApiError('overlap', 'failed-precondition', { with: hit.id });
  };

  // Telafi ya da ek oturum: dersin aktif listesiyle, tek sefer.
  const makeup = async (w: When, makeupFor?: string) => {
    await Promise.all([roomOk(w.roomId), clash(w, makeupFor ? [makeupFor] : [])]);
    // Aynı saatte iptal edilmiş ya da başka saate taşınmış bir telafi varsa kimliği doludur: "-2", "-3"…
    const base = `${courseId}-telafi-${w.date}-${w.start.replace(':', '')}`;
    let id = base;
    for (let n = 2; (await tx.get(instRef.collection('events').doc(id))).exists; n++) id = `${base}-${n}`;
    const enroll = await tx.get(instRef.collection('courses').doc(courseId).collection('enrollments').where('status', '==', 'active'));
    const defaults = (instSnap.data()?.defaults ?? {}) as Record<string, unknown>;
    const roomId = w.roomId ?? course.roomId ?? null;
    return {
      id,
      ref: instRef.collection('events').doc(id),
      doc: {
        courseId,
        code: course.code ?? null,
        termId: course.termId ?? null,
        departmentId: course.departmentId ?? null,
        instructorUids: Array.isArray(course.instructorUids) ? course.instructorUids : [],
        title: `${course.name ?? course.code ?? courseId} · ${w.date}`,
        roomId,
        roomOverride: roomId !== (course.roomId ?? null),
        deviceIds: [],
        startAt: Timestamp.fromMillis(w.startAt),
        endAt: Timestamp.fromMillis(w.endAt),
        kind: 'makeup',
        openBeforeMin: course.openBeforeMin ?? defaults.openBeforeMin ?? DEFAULT_OPEN_BEFORE_MIN,
        lateAfterMin: course.lateAfterMin ?? defaults.lateAfterMin ?? 15,
        roster: enroll.docs.map((x) => x.id).sort(),
        rosterAt: Timestamp.fromMillis(now),
        status: 'planned',
        ...(makeupFor ? { makeupFor } : {}),
        createdBy: caller.uid,
        ...audit,
      },
    };
  };

  if (action === 'add') {
    const m = await makeup(when(d, now));
    tx.create(m.ref, m.doc);
    return { eventId: m.id };
  }

  const ref = instRef.collection('events').doc(eventId);

  if (action === 'move') {
    // Yoklaması açılmış oturum (öğrenciler makbuz alıyor olabilir) taşınmaz; planEvents'in kuralıyla aynı.
    if (event!.status !== 'planned' || openAt(event!) <= now) throw new ApiError('started', 'failed-precondition');
    const w = when(d, now);
    await Promise.all([roomOk(w.roomId), clash(w, [eventId])]);
    const roomId = w.roomId ?? event!.roomId ?? null;
    tx.update(ref, {
      startAt: Timestamp.fromMillis(w.startAt),
      endAt: Timestamp.fromMillis(w.endAt),
      roomId,
      roomOverride: roomId !== (course.roomId ?? null),
      title: `${course.name ?? course.code ?? courseId} · ${w.date}`,
      deviceIds: [],
      ...audit,
    });
    return { eventId };
  }

  // İptal: yoklaması alınmış (kaydı olan) ya da kapanmış oturum iptal edilmez, yoklama listesinden düzeltilir.
  const reason = str(d.reason).trim();
  if (!reason || reason.length > 80) throw new ApiError('format:reason', 'invalid-argument');
  if (!['planned', 'open'].includes(event!.status)) throw new ApiError('closed', 'failed-precondition');
  if (!(await tx.get(ref.collection('attendance').limit(1))).empty) throw new ApiError('taken', 'failed-precondition');
  const m = d.makeup && typeof d.makeup === 'object' ? await makeup(when(d.makeup as Record<string, unknown>, now, 'makeup.'), eventId) : null;
  tx.update(ref, { status: 'cancelled', cancelReason: reason, deviceIds: [], ...(m ? { makeupId: m.id } : {}), ...audit });
  if (m) tx.create(m.ref, m.doc);
  return { eventId, ...(m ? { makeupId: m.id } : {}) };
}
