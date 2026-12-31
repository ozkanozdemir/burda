// planEvents ve buildRoster (PROJE.md §3.4, §4 "Etkinlik", "Katılımcı listesi").
//
// planEvents: dersin haftalık programından ve sınıfından dönemin etkinliklerini üretir; tatiller düşer.
//   Program, sınıf ya da dönem değişince yalnızca GELECEKTEKİ ve PLANLANMIŞ oturumlar güncellenir.
//   Dokunulmayanlar: geçmiş ya da başlamış oturumlar, telafiler (kind: "makeup") ve panelde elle düzenlenenler
//   (edited: true ya da roomOverride: true; "Oturumu düzenle" bunları yazar).
//   Ders saati değişince elle iptal edilen ya da taşınan dersin yerine ikinci bir oturum açılmaz (heldBack).
//   Programdan çıkan oturum silinmez: status "cancelled", cancelReason "schedule" olur (cihaz düştüğünü görür).
//   Öğretmen ve bölüm (oturumu kimin görüp cihaza yükleyeceği) ile dersin kodu ise bitmemiş BÜTÜN oturumlara yazılır:
//   telafiler, elle düzenlenenler ve sürmekte olanlar dahil. Yoksa derse sonradan atanan öğretmen önceden açılmış telafiyi
//   hiç görmez. Yoklama kuralları (openBeforeMin, lateAfterMin) da öyle, ama yalnızca yoklaması açılmamış oturumlara.
// buildRoster: dersin aktif kayıtlarından gelecekteki oturumların katılımcı listesini (roster) yeniden yazar.
//
// Saat: Türkiye 2016'dan beri yaz saati uygulamıyor; Europe/Istanbul sabit UTC+3. Saatler UTC tutulur.

import { FieldValue, Timestamp, type DocumentData, type Firestore } from 'firebase-admin/firestore';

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

const ms = (t: unknown) => (t instanceof Timestamp ? t.toMillis() : typeof t === 'number' ? t : undefined);
/** Yoklaması henüz açılmamış: startAt − openBeforeMin gelecekte. */
const unopened = (e: DocumentData, now: number) => (ms(e.startAt) ?? 0) - (typeof e.openBeforeMin === 'number' ? e.openBeforeMin : 10) * 60_000 > now;
/**
 * planEvents'in yeniden yazabileceği oturum: yoklaması henüz açılmamış, planlanmış ya da programdan düşmüş, elle
 * düzenlenmemiş. Açılmış oturum (öğrenciler makbuz alıyor olabilir) iptal edilmez, kaymaz.
 */
const replannable = (e: DocumentData, now: number) =>
  e.kind !== 'makeup' &&
  e.edited !== true &&
  e.roomOverride !== true &&
  ((e.status === 'planned' && unopened(e, now)) || (e.status === 'cancelled' && e.cancelReason === 'schedule'));

/** Oturum belgesinin heldBack'in baktığı alanları. startAt: Timestamp ya da ms. */
export type OldEvent = { id: string } & DocumentData; // status, startAt, openBeforeMin, kind, edited, roomOverride, cancelReason, dayOff, makeupId

/** Oturumun asıl başlangıcı (kimliğinden, UTC ms) ve bu gün ve saat haftalık programda duruyor mu. Telafi kimliğinde null. */
function slotOf(courseId: string, schedule: unknown, id: string): { at: number; weekly: boolean } | null {
  const m = id.startsWith(`${courseId}-`) && /^(\d{4}-\d{2}-\d{2})-(\d{2})(\d{2})$/.exec(id.slice(courseId.length + 1));
  if (!m) return null;
  const day = parseDate(m[1]);
  const start = `${m[2]}:${m[3]}`;
  const weekday = ((new Date(day).getUTCDay() + 6) % 7) + 1;
  return { at: toUtc(day, start), weekly: validSlots(schedule).some((s) => s.day === weekday && s.start === start) };
}

interface At {
  id: string;
  at: number; // asıl başlangıç, UTC ms
}

/** İki listeden birbirine en yakın en çok `n` çifti çıkarır, b'den çıkanları döner. Eşitlikte erken olan önce. */
function takeNearest(a: At[], b: At[], n: number): At[] {
  const early = (x: At, y: At) => x.at - y.at || (x.id < y.id ? -1 : 1);
  a.sort(early);
  b.sort(early);
  const out: At[] = [];
  while (out.length < n && a.length && b.length) {
    let [i, j, best] = [0, 0, Infinity];
    a.forEach((x, k) =>
      b.forEach((y, l) => {
        const d = Math.abs(x.at - y.at);
        if (d < best) [i, j, best] = [k, l, d];
      }),
    );
    a.splice(i, 1);
    out.push(...b.splice(j, 1));
  }
  return out;
}

/**
 * Programda olduğu halde açılmayacak oturumların kimlikleri. Kimlik gün ve saati taşıdığı için ders saati değişince elle
 * iptal edilmiş ya da taşınmış ders programda yok görünür ve o güne ikinci bir oturum açılırdı.
 * `schedule`: dersin haftalık programı. `program`: ondan çıkan, tatilleri düşülmüş BÜTÜN dönem oturumları. `existing`:
 * dersin bütün oturumları. Firestore'a dokunmaz; panel aynısını önizlemede kullanır.
 *   Önce gün gün, sonra hafta hafta (Pazartesi–Pazar): atlanan = min(elle, max(0, boş − düşen)), en yakın saatler.
 *   elle:  saati haftalık programdan çıkmış, elle düzenlenmiş oturum; günü ve saati kimliğinden.
 *   düşen: saati haftalık programdan çıkmış, planlı duran oturum; boşlardan biri onun yerine açılır.
 *   boş:   programda olup belgesi olmayan ya da daha önce saati programdan çıktığı için iptal olan oturum.
 * Saati programda duran ama günü tatil ya da dönem dışı olan oturum hiçbirine girmez: başka dersin yerini tutmaz, yerine
 * ders açılmaz, günü geri gelince kendisi açılır (dayOff).
 * Haftada yalnızca yapılacak (ya da yapılmış) elle oturum sayılır: taşınan, ya da iptal edilip telafisi duran. Telafisiz
 * iptal yalnızca kendi gününü kapatır; ders başka güne alındıysa o gün açılır.
 */
export function heldBack(courseId: string, schedule: unknown, program: Pick<PlannedEvent, 'id' | 'startAt'>[], existing: OldEvent[], now: number): Set<string> {
  const docs = new Map(existing.map((e) => [e.id, e]));
  const wanted = new Map(program.map((w) => [w.id, w.startAt]));
  const takesPlace = (e: OldEvent | undefined): boolean => !!e && (e.status !== 'cancelled' || takesPlace(docs.get(e.makeupId)));

  const dayOf = (at: number) => Math.floor((at + TZ_OFFSET_MIN * 60_000) / DAY);
  const weekOf = (at: number) => Math.floor((dayOf(at) + 3) / 7); // 1 Ocak 1970 Perşembe
  const groups = () => {
    const all = new Map<number, { manual: At[]; empty: At[]; dropped: At[] }>();
    return { all, get: (k: number) => all.get(k) ?? all.set(k, { manual: [], empty: [], dropped: [] }).get(k)! };
  };
  const days = groups();
  const weeks = groups();

  for (const [id, at] of wanted) {
    const old = docs.get(id);
    if (at > now && (!old || (old.status === 'cancelled' && !old.dayOff && replannable(old, now)))) days.get(dayOf(at)).empty.push({ id, at });
  }
  for (const e of existing) {
    const slot = slotOf(courseId, schedule, e.id);
    if (e.kind === 'makeup' || !slot || slot.weekly) continue;
    const day = days.get(dayOf(slot.at));
    if (e.edited === true || e.roomOverride === true) day.manual.push({ id: e.id, at: slot.at });
    else if (e.status === 'planned' && replannable(e, now)) day.dropped.push({ id: e.id, at: slot.at });
  }

  const held = new Set<string>();
  const settle = (g: { manual: At[]; empty: At[]; dropped: At[] }) => {
    for (const x of takeNearest(g.manual, g.empty, g.empty.length - g.dropped.length)) held.add(x.id);
    takeNearest(g.dropped, g.empty, Infinity);
  };
  for (const d of days.all.values()) {
    settle(d);
    for (const x of d.manual) if (takesPlace(docs.get(x.id))) weeks.get(weekOf(x.at)).manual.push(x);
    for (const x of d.empty) weeks.get(weekOf(x.at)).empty.push(x);
    for (const x of d.dropped) weeks.get(weekOf(x.at)).dropped.push(x);
  }
  for (const w of weeks.all.values()) settle(w);
  return held;
}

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
  const courseRef = instRef.collection('courses').doc(courseId);
  const events = instRef.collection('events');
  // Okuma ve yazma tek işlemde: aynı anda çalışan planlamaların eskisi yenisini, planlama da o sırada elle taşınan oturumu ezmesin.
  return db.runTransaction(async (tx) => {
    // Dersin bütün oturumları: öne taşınmış oturumun kimliği asıl gününü taşır, tarihe göre okunsa yok sanılıp yeniden açılırdı.
    const [courseSnap, eventsSnap] = await Promise.all([tx.get(courseRef), tx.get(events.where('courseId', '==', courseId))]);
    const existing = new Map<string, OldEvent>(eventsSnap.docs.map((d) => [d.id, { ...d.data(), id: d.id }]));
    const course = courseSnap.data();
    const result: PlanResult = { created: 0, updated: 0, cancelled: 0, unchanged: 0 };

    let program: PlannedEvent[] = [];
    const base: Record<string, unknown> = {};
    if (course && course.status !== 'archived' && typeof course.termId === 'string') {
      const [termSnap, instSnap, enrollSnap] = await Promise.all([
        tx.get(instRef.collection('terms').doc(course.termId)),
        tx.get(instRef),
        tx.get(courseRef.collection('enrollments').where('status', '==', 'active')),
      ]);
      const term = termSnap.data() as Term | undefined;
      if (term && DATE.test(term.startDate ?? '') && DATE.test(term.endDate ?? '')) {
        // Aynı gün ve saate iki satır tek kimliktir, sonuncusu geçer (panelin önizlemesi gibi); yoksa her planlama ötekini yazardı.
        program = [...new Map(expandSchedule(courseId, course.schedule, course.roomId ?? null, term, -Infinity).map((w) => [w.id, w])).values()];
      }
      const defaults = instSnap.data()?.defaults ?? {};
      Object.assign(base, {
        courseId,
        termId: course.termId,
        code: course.code ?? null,
        departmentId: course.departmentId ?? null,
        instructorUids: Array.isArray(course.instructorUids) ? course.instructorUids : [],
        kind: 'regular',
        openBeforeMin: course.openBeforeMin ?? defaults.openBeforeMin ?? 10,
        lateAfterMin: course.lateAfterMin ?? defaults.lateAfterMin ?? 15,
        roster: enrollSnap.docs.map((d) => d.id).sort(),
      });
    }

    const writes = new Map<string, Record<string, unknown>>();
    const wantedIds = new Set(program.map((w) => w.id));
    const kept = new Set<string>(); // unchanged sayılanlar
    const held = heldBack(courseId, course?.schedule, program, [...existing.values()], now);
    for (const w of program) {
      if (w.startAt <= now || held.has(w.id)) continue;
      const old = existing.get(w.id);
      if (old && !replannable(old, now)) {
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
        kept.add(w.id);
        continue;
      }
      // Cihaz sınıfa bağlı değil: öğretmen dersten önce IT'den aldığı cihaza yükler (deviceTicket), cihaz o an eklenir.
      const fresh = old ? { dayOff: FieldValue.delete() } : { deviceIds: [] };
      writes.set(w.id, { ...doc, ...fresh, cancelReason: null, rosterAt: Timestamp.fromMillis(now), updatedAt: Timestamp.fromMillis(now) });
      if (old) result.updated++;
      else result.created++;
    }
    // Programdan çıkan, hâlâ planlı oturumlar iptal edilir. dayOff: saati programda duruyor, yalnızca günü yok (tatil,
    // dönem tarihi, arşiv). Saati sonradan programdan da çıkarsa işaret kalkar.
    for (const [id, old] of existing) {
      if (wantedIds.has(id) || !replannable(old, now)) continue;
      const dayOff = slotOf(courseId, course?.schedule, id)?.weekly ? true : FieldValue.delete();
      if (old.status === 'cancelled') {
        if (old.dayOff && dayOff !== true) writes.set(id, { dayOff });
        continue;
      }
      writes.set(id, { status: 'cancelled', cancelReason: 'schedule', dayOff, updatedAt: Timestamp.fromMillis(now) });
      result.cancelled++;
    }
    // Öğretmen, bölüm ve kod: yukarıda yazılmayan, bitmemiş, iptal ya da kapanmamış her oturuma. Yoklama kuralları yalnızca
    // yoklaması açılmamış olana: açıldıktan sonra değişirse öğrencinin gördüğü pencere ve geç sınırı ders ortasında kayardı.
    if ('instructorUids' in base) {
      for (const [id, e] of existing) {
        if (writes.has(id) || (ms(e.endAt) ?? 0) <= now || e.status === 'cancelled' || e.status === 'closed') continue;
        const keys = ['instructorUids', 'departmentId', 'code', ...(unopened(e, now) ? ['openBeforeMin', 'lateAfterMin'] : [])];
        if (keys.every((k) => same(e[k] ?? null, base[k]))) continue;
        writes.set(id, { ...Object.fromEntries(keys.map((k) => [k, base[k]])), updatedAt: Timestamp.fromMillis(now) });
        result.updated++;
        kept.delete(id);
      }
    }

    for (const [id, data] of writes) tx.set(events.doc(id), data, { merge: true });
    result.unchanged = kept.size;
    return result;
  });
}

/**
 * Derslerin hepsini yeniden planlar (dönem ya da kurum kuralı değişti), en çok 10'u aynı anda. Bir dersin hatası ötekileri
 * durdurmaz. Planlanamayan ders sayısını döner.
 */
export async function planCourses(db: Firestore, inst: string, courseIds: string[], now?: number): Promise<number> {
  const queue = [...courseIds];
  let failed = 0;
  const work = async () => {
    for (let id = queue.shift(); id !== undefined; id = queue.shift()) {
      try {
        await planCourse(db, inst, id, now);
      } catch (err) {
        failed++;
        console.error(`planCourses: ${inst}/${id} planlanamadı`, err);
      }
    }
  };
  await Promise.all(Array.from({ length: 10 }, work));
  return failed;
}

/** Bitmemiş dönemlerin, yoklama kurallarından en az birini kurumdan alan dersleri: kurum varsayılanı değişince planlanır. */
export async function coursesOnDefaults(db: Firestore, inst: string, now = Date.now()): Promise<string[]> {
  const instRef = db.doc(`institutions/${inst}`);
  const terms = await instRef.collection('terms').where('endDate', '>=', fmtDate(now + TZ_OFFSET_MIN * 60_000)).get();
  const courses = await Promise.all(terms.docs.map((t) => instRef.collection('courses').where('termId', '==', t.id).get()));
  return courses
    .flatMap((c) => c.docs)
    .filter((c) => c.data().status !== 'archived' && (c.data().openBeforeMin == null || c.data().lateAfterMin == null))
    .map((c) => c.id);
}

/**
 * Dersin aktif kayıtlarından gelecekteki (başlamamış, iptal edilmemiş) oturumların listesini ve dersin activeCount'unu yazar.
 * Her kayıt yazımında ayrı çalışır, sırası garanti değildir: derse okumanın zamanı yazılır (rosterReadAt), daha yeni okunmuş
 * liste varsa bu çalışma yazmaz. `changedAt`: tetikleyen kaydın yazılma anı; dersteki liste ondan sonra okunduysa değişiklik
 * zaten içindedir, kayıtlar hiç okunmaz (400 kişilik liste 400 kez tetikler). Yazmadan çıkınca null, yoksa oturum sayısı döner.
 */
export async function buildRoster(db: Firestore, inst: string, courseId: string, now = Date.now(), changedAt?: Timestamp): Promise<number | null> {
  const instRef = db.doc(`institutions/${inst}`);
  const courseRef = instRef.collection('courses').doc(courseId);
  /** Dersteki liste `t`den sonra okunmuş. */
  const readSince = (course: DocumentData | undefined, t: Timestamp | undefined) => !!t && course?.rosterReadAt instanceof Timestamp && course.rosterReadAt >= t;
  if (changedAt && readSince((await courseRef.get()).data(), changedAt)) return null;
  const enrollSnap = await courseRef.collection('enrollments').where('status', '==', 'active').get();
  const roster = enrollSnap.docs.map((d) => d.id).sort();
  // Kilitleyen işlem yerine koşullu yazma (ders okunduğundan beri değişmediyse): aynı anda gelen onlarca çalışma aynı dersi
  // kilitleyip birbirini düşürüyordu. Böyle her turda biri yazar, ötekiler dersi yeniden okuyunca işin bittiğini görür.
  for (let left = 10; ; left--) {
    const [courseSnap, eventsSnap] = await Promise.all([
      courseRef.get(),
      instRef.collection('events').where('courseId', '==', courseId).where('startAt', '>', Timestamp.fromMillis(now)).get(),
    ]);
    const course = courseSnap.data();
    if (!course || readSince(course, changedAt) || readSince(course, enrollSnap.readTime)) return null; // silinmiş ders yeniden yaratılmaz
    const targets = eventsSnap.docs.filter((e) => e.data().status !== 'cancelled' && !same(e.data().roster, roster));
    const batch = db.batch();
    for (const e of targets) batch.update(e.ref, { roster, rosterAt: Timestamp.fromMillis(now) });
    batch.update(courseRef, { activeCount: roster.length, rosterReadAt: enrollSnap.readTime }, { lastUpdateTime: courseSnap.updateTime });
    try {
      await batch.commit();
      return targets.length;
    } catch (err) {
      // Ders ya da oturum bu arada değişti ya da silindi (FAILED_PRECONDITION, ABORTED, NOT_FOUND): yeniden okunur.
      if (!left || ![9, 10, 5].includes((err as { code?: number }).code ?? 0)) throw err;
    }
  }
}

/** Ders belgesinde planı etkileyen alanlar; yalnızca sayaç gibi alanlar değiştiyse yeniden planlanmaz. */
export const PLAN_FIELDS = ['name', 'code', 'termId', 'roomId', 'schedule', 'departmentId', 'instructorUids', 'openBeforeMin', 'lateAfterMin', 'status'];

export function planFieldsChanged(before: DocumentData | undefined, after: DocumentData | undefined): boolean {
  if (!before || !after) return true;
  return PLAN_FIELDS.some((k) => !same(before[k], after[k]));
}
