// planEvents ve buildRoster (PROJE.md §3.4, §4 "Etkinlik", "Katılımcı listesi").
//
// planEvents: dersin haftalık programından ve sınıfından dönemin etkinliklerini üretir; tatiller düşer.
//   Program, sınıf ya da dönem değişince yalnızca GELECEKTEKİ ve PLANLANMIŞ oturumlar güncellenir.
//   Dokunulmayanlar: geçmiş ya da başlamış oturumlar, telafiler (kind: "makeup") ve panelde elle düzenlenenler
//   (edited: true ya da roomOverride: true; "Oturumu düzenle" bunları yazar).
//   Programdan çıkan oturum silinmez: status "cancelled", cancelReason "schedule" olur (cihaz düştüğünü görür).
//   Öğretmen ve bölüm (oturumu kimin görüp cihaza yükleyeceği) ise bitmemiş BÜTÜN oturumlara yazılır: telafiler, elle
//   düzenlenenler ve sürmekte olanlar dahil. Yoksa derse sonradan atanan öğretmen önceden açılmış telafiyi hiç görmez.
// buildRoster: dersin aktif kayıtlarından gelecekteki oturumların katılımcı listesini (roster) yeniden yazar.
//
// Saat: Türkiye 2016'dan beri yaz saati uygulamıyor; Europe/Istanbul sabit UTC+3. Saatler UTC tutulur.

import { Timestamp, type DocumentData, type Firestore } from 'firebase-admin/firestore';

export const TZ_OFFSET_MIN = 180; // UTC+3
const DAY = 86_400_000;

export interface Slot {
  day: number; // 1 = Pazartesi … 7 = Pazar
  start: string; // "10:00"
  end: string; // "11:50"
  roomId?: string; // yoksa dersin sınıfı
}

export interface Term {
  startDate: string; // "2026-09-21"
  endDate: string; // "2027-01-08"
  holidays?: (string | { start: string; end: string })[];
}

export interface PlannedEvent {
  id: string;
  date: string; // yerel tarih
  startAt: number; // UTC ms
  endAt: number;
  roomId: string | null;
}

const DATE = /^\d{4}-\d{2}-\d{2}$/;
const TIME = /^([01]\d|2[0-3]):[0-5]\d$/;

function parseDate(s: string): number {
  if (!DATE.test(s)) throw new Error(`tarih bekleniyor: ${s}`);
  const [y, m, d] = s.split('-').map(Number);
  return Date.UTC(y, m - 1, d); // yerel günün başı, UTC takviminde
}
const fmtDate = (t: number) => new Date(t).toISOString().slice(0, 10);
const minutes = (hhmm: string) => Number(hhmm.slice(0, 2)) * 60 + Number(hhmm.slice(3));
/** Yerel gün + yerel saat → UTC ms. */
const toUtc = (day: number, hhmm: string) => day + (minutes(hhmm) - TZ_OFFSET_MIN) * 60_000;

function holidaySet(holidays: Term['holidays']): Set<string> {
  const out = new Set<string>();
  for (const h of holidays ?? []) {
    if (typeof h === 'string') {
      if (DATE.test(h)) out.add(h);
    } else if (h && DATE.test(h.start) && DATE.test(h.end)) {
      for (let t = parseDate(h.start); t <= parseDate(h.end); t += DAY) out.add(fmtDate(t));
    }
  }
  return out;
}

/** Geçerli program satırları; bozuk satır atlanır. */
export function validSlots(schedule: unknown): Slot[] {
  if (!Array.isArray(schedule)) return [];
  return schedule.filter(
    (s): s is Slot =>
      s &&
      Number.isInteger(s.day) &&
      s.day >= 1 &&
      s.day <= 7 &&
      TIME.test(s.start) &&
      TIME.test(s.end) &&
      minutes(s.start) < minutes(s.end),
  );
}

/**
 * Programı dönemin günlerine açar. Yalnızca başlangıcı `from`'dan sonra olan oturumlar döner.
 * Kimlik deterministiktir: <courseId>-<YYYY-MM-DD>-<HHMM>; yeniden planlama aynı belgeye yazar.
 */
export function expandSchedule(courseId: string, schedule: unknown, courseRoomId: string | null, term: Term, from: number): PlannedEvent[] {
  const slots = validSlots(schedule);
  if (!slots.length) return [];
  const first = parseDate(term.startDate);
  const last = parseDate(term.endDate);
  const off = holidaySet(term.holidays);
  const out: PlannedEvent[] = [];
  for (let day = first; day <= last; day += DAY) {
    const date = fmtDate(day);
    if (off.has(date)) continue;
    const weekday = ((new Date(day).getUTCDay() + 6) % 7) + 1; // 1 = Pazartesi
    for (const s of slots) {
      if (s.day !== weekday) continue;
      const startAt = toUtc(day, s.start);
      if (startAt <= from) continue;
      out.push({
        id: `${courseId}-${date}-${s.start.replace(':', '')}`,
        date,
        startAt,
        endAt: toUtc(day, s.end),
        roomId: s.roomId ?? courseRoomId,
      });
    }
  }
  return out.sort((a, b) => a.startAt - b.startAt);
}

const ms = (t: unknown) => (t instanceof Timestamp ? t.toMillis() : undefined);
/**
 * planEvents'in yeniden yazabileceği oturum: yoklaması henüz açılmamış (startAt − openBeforeMin gelecekte), planlanmış ya
 * da programdan düşmüş, elle düzenlenmemiş. Açılmış oturum (öğrenciler makbuz alıyor olabilir) iptal edilmez, kaymaz.
 */
const replannable = (e: DocumentData, now: number) =>
  (ms(e.startAt) ?? 0) - (typeof e.openBeforeMin === 'number' ? e.openBeforeMin : 10) * 60_000 > now &&
  e.kind !== 'makeup' &&
  e.edited !== true &&
  e.roomOverride !== true &&
  (e.status === 'planned' || (e.status === 'cancelled' && e.cancelReason === 'schedule'));

const same = (a: unknown, b: unknown) => JSON.stringify(a) === JSON.stringify(b);

export interface PlanResult {
  created: number;
  updated: number;
  cancelled: number;
  unchanged: number;
}

/** Bir dersin gelecekteki oturumlarını programına göre oluşturur, günceller ya da iptal eder. */
export async function planCourse(db: Firestore, inst: string, courseId: string, now = Date.now()): Promise<PlanResult> {
  const instRef = db.doc(`institutions/${inst}`);
  const events = instRef.collection('events');
  // Bir gün öncesinden: sürmekte olan oturumlar da gelsin (öğretmen/bölüm için). Planlama yalnızca başlamamışlara bakar.
  const [courseSnap, recentSnap] = await Promise.all([
    instRef.collection('courses').doc(courseId).get(),
    events.where('courseId', '==', courseId).where('startAt', '>', Timestamp.fromMillis(now - DAY)).get(),
  ]);
  const existing = new Map(recentSnap.docs.filter((d) => (ms(d.data().startAt) ?? 0) > now).map((d) => [d.id, d.data()]));
  const course = courseSnap.data();
  const result: PlanResult = { created: 0, updated: 0, cancelled: 0, unchanged: 0 };

  let wanted: PlannedEvent[] = [];
  const base: Record<string, unknown> = {};
  if (course && course.status !== 'archived' && typeof course.termId === 'string') {
    const [termSnap, instSnap, enrollSnap] = await Promise.all([
      instRef.collection('terms').doc(course.termId).get(),
      instRef.get(),
      instRef.collection('courses').doc(courseId).collection('enrollments').where('status', '==', 'active').get(),
    ]);
    const term = termSnap.data() as Term | undefined;
    if (term && DATE.test(term.startDate ?? '') && DATE.test(term.endDate ?? '')) {
      wanted = expandSchedule(courseId, course.schedule, course.roomId ?? null, term, now);
    }
    const defaults = instSnap.data()?.defaults ?? {};
    Object.assign(base, {
      courseId,
      termId: course.termId,
      departmentId: course.departmentId ?? null,
      instructorUids: Array.isArray(course.instructorUids) ? course.instructorUids : [],
      kind: 'regular',
      openBeforeMin: course.openBeforeMin ?? defaults.openBeforeMin ?? 10,
      lateAfterMin: course.lateAfterMin ?? defaults.lateAfterMin ?? 15,
      roster: enrollSnap.docs.map((d) => d.id).sort(),
    });
  }

  const writes: [string, Record<string, unknown>][] = [];
  const wantedIds = new Set<string>();
  const kept = new Set<string>(); // unchanged sayılanlar
  for (const w of wanted) {
    wantedIds.add(w.id);
    const old = existing.get(w.id);
    if (old && !replannable(old, now)) {
      result.unchanged++;
      kept.add(w.id);
      continue; // elle düzenlenmiş ya da başlamış
    }
    const doc = {
      ...base,
      title: `${course!.name ?? course!.code ?? courseId} · ${w.date}`,
      roomId: w.roomId,
      roomOverride: false,
      startAt: Timestamp.fromMillis(w.startAt),
      endAt: Timestamp.fromMillis(w.endAt),
      status: 'planned',
    };
    const changed = !old || Object.entries(doc).some(([k, v]) => !same(old[k] instanceof Timestamp ? old[k].toMillis() : old[k], v instanceof Timestamp ? v.toMillis() : v));
    if (!changed) {
      result.unchanged++;
      kept.add(w.id);
      continue;
    }
    // Cihaz sınıfa bağlı değil: öğretmen dersten önce IT'den aldığı cihaza yükler (deviceTicket), cihaz o an eklenir.
    const fresh = old ? {} : { deviceIds: [] };
    writes.push([w.id, { ...doc, ...fresh, cancelReason: null, rosterAt: Timestamp.fromMillis(now), updatedAt: Timestamp.fromMillis(now) }]);
    if (old) result.updated++;
    else result.created++;
  }
  // Programdan çıkan, hâlâ planlı oturumlar iptal edilir.
  for (const [id, old] of existing) {
    if (wantedIds.has(id) || !replannable(old, now) || old.status === 'cancelled') continue;
    writes.push([id, { status: 'cancelled', cancelReason: 'schedule', updatedAt: Timestamp.fromMillis(now) }]);
    result.cancelled++;
  }
  // Öğretmen ve bölüm: yukarıda yazılmayan, bitmemiş, iptal ya da kapanmamış her oturuma.
  if ('instructorUids' in base) {
    const written = new Set(writes.map(([id]) => id));
    const access = { instructorUids: base.instructorUids, departmentId: base.departmentId };
    for (const d of recentSnap.docs) {
      const e = d.data();
      if (written.has(d.id) || (ms(e.endAt) ?? 0) <= now || e.status === 'cancelled' || e.status === 'closed') continue;
      if (same(e.instructorUids ?? [], access.instructorUids) && same(e.departmentId ?? null, access.departmentId)) continue;
      writes.push([d.id, { ...access, updatedAt: Timestamp.fromMillis(now) }]);
      result.updated++;
      if (kept.delete(d.id)) result.unchanged--;
    }
  }

  for (let i = 0; i < writes.length; i += 400) {
    const batch = db.batch();
    for (const [id, data] of writes.slice(i, i + 400)) batch.set(events.doc(id), data, { merge: true });
    await batch.commit();
  }
  return result;
}

/** Dersin aktif kayıtlarından gelecekteki (başlamamış, iptal edilmemiş) oturumların listesini yazar. */
export async function buildRoster(db: Firestore, inst: string, courseId: string, now = Date.now()): Promise<number> {
  const instRef = db.doc(`institutions/${inst}`);
  const [enrollSnap, eventsSnap] = await Promise.all([
    instRef.collection('courses').doc(courseId).collection('enrollments').where('status', '==', 'active').get(),
    instRef.collection('events').where('courseId', '==', courseId).where('startAt', '>', Timestamp.fromMillis(now)).get(),
  ]);
  const roster = enrollSnap.docs.map((d) => d.id).sort();
  const targets = eventsSnap.docs.filter((e) => e.data().status !== 'cancelled' && !same(e.data().roster, roster));
  for (let i = 0; i < targets.length; i += 400) {
    const batch = db.batch();
    for (const e of targets.slice(i, i + 400)) batch.update(e.ref, { roster, rosterAt: Timestamp.fromMillis(now) });
    await batch.commit();
  }
  await instRef.collection('courses').doc(courseId).set({ activeCount: roster.length }, { merge: true });
  return targets.length;
}

/** Ders belgesinde planı etkileyen alanlar; yalnızca sayaç gibi alanlar değiştiyse yeniden planlanmaz. */
export const PLAN_FIELDS = ['name', 'code', 'termId', 'roomId', 'schedule', 'departmentId', 'instructorUids', 'openBeforeMin', 'lateAfterMin', 'status'];

export function planFieldsChanged(before: DocumentData | undefined, after: DocumentData | undefined): boolean {
  if (!before || !after) return true;
  return PLAN_FIELDS.some((k) => !same(before[k], after[k]));
}
