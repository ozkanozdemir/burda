// Ders formunun önizlemesi: haftalık saat değişince hangi oturum açılır, kalır, düşer. Sunucudaki planCourse ve heldBack
// (functions/src/plan.ts) ile aynı kural; orada değişen burada da değişir. Firebase'e bağlı değildir, testleri test/plan.test.js.
import { openAt, phase } from './attendance.js';
import { expandSchedule, localParts, ms } from './format.js';

const DAY = 86_400_000;
const dayOf = (at) => Math.floor((at + 3 * 3_600_000) / DAY);
const weekOf = (at) => Math.floor((dayOf(at) + 3) / 7); // 1 Ocak 1970 Perşembe
const weekdayOf = (at) => ((((dayOf(at) + 3) % 7) + 7) % 7) + 1; // 1 = Pazartesi

/** Sunucunun yeniden yazabileceği oturum: yoklaması açılmamış ya da programdan düşmüş, elle dokunulmamış, telafi değil. */
const movable = (e, now) => e.kind !== 'makeup' && !e.edited && !e.roomOverride && ((e.status === 'planned' && openAt(e) > now) || (e.status === 'cancelled' && e.cancelReason === 'schedule'));

/** İki listeden birbirine en yakın en çok `n` çifti çıkarır, b'den çıkanları döner. Eşitlikte erken olan önce. */
function takeNearest(a, b, n) {
  const early = (x, y) => x.at - y.at || (x.id < y.id ? -1 : 1);
  a.sort(early);
  b.sort(early);
  const out = [];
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
 * Programda olduğu halde açılmayacak oturumların kimlikleri: yerindeki ders elle iptal edilmiş ya da taşınmıştır.
 * `slots`: haftalık saatler. `program`: onlardan çıkan, tatilleri düşülmüş BÜTÜN dönem oturumları [{ id, startAt }].
 * `events`: dersin bütün oturumları. Gerekçesi sunucudaki heldBack'te.
 */
export function heldBack(courseId, slots, program, events, now) {
  const docs = new Map(events.map((e) => [e.id, e]));
  const wanted = new Map(program.map((w) => [w.id, w.startAt]));
  const takesPlace = (e) => !!e && (e.status !== 'cancelled' || takesPlace(docs.get(e.makeupId)));
  const groups = () => {
    const all = new Map();
    return { all, get: (k) => all.get(k) ?? all.set(k, { manual: [], empty: [], dropped: [] }).get(k) };
  };
  const days = groups();
  const weeks = groups();
  for (const [id, at] of wanted) {
    const old = docs.get(id);
    if (at > now && (!old || (old.status === 'cancelled' && !old.dayOff && movable(old, now)))) days.get(dayOf(at)).empty.push({ id, at });
  }
  for (const e of events) {
    // Asıl günü ve saati kimliğindedir.
    const from = e.id.startsWith(`${courseId}-`) && /^(\d{4}-\d{2}-\d{2})-(\d{2})(\d{2})$/.exec(e.id.slice(courseId.length + 1));
    if (e.kind === 'makeup' || !from) continue;
    const start = `${from[2]}:${from[3]}`;
    const at = Date.parse(`${from[1]}T${start}:00+03:00`);
    // Saati programda duruyorsa ya yerindedir ya da yalnız günü yoktur (tatil, dönem dışı): başka dersin yerini tutmaz.
    if (slots.some((s) => Number(s.day) === weekdayOf(at) && s.start === start)) continue;
    const day = days.get(dayOf(at));
    if (e.edited || e.roomOverride) day.manual.push({ id: e.id, at });
    else if (e.status === 'planned' && movable(e, now)) day.dropped.push({ id: e.id, at });
  }
  const held = new Set();
  const settle = (g) => {
    for (const x of takeNearest(g.manual, g.empty, g.empty.length - g.dropped.length)) held.add(x.id);
    takeNearest(g.dropped, g.empty, Infinity);
  };
  for (const d of days.all.values()) {
    settle(d);
    // Telafisiz iptal yalnız kendi gününü kapatır.
    for (const x of d.manual) if (takesPlace(docs.get(x.id))) weeks.get(weekOf(x.at)).manual.push(x);
    for (const x of d.empty) weeks.get(weekOf(x.at)).empty.push(x);
    for (const x of d.dropped) weeks.get(weekOf(x.at)).dropped.push(x);
  }
  for (const w of weeks.all.values()) settle(w);
  return held;
}

/**
 * Ders bu saatlerle kaydedilirse ortaya çıkacak oturumlar. `courseId` yeni derste boş, `events` boş listedir.
 * held: açılmayacak oturumların başlangıçları (ms). change: bugünküne göre fark.
 */
export function coursePlan(courseId, slots, term, events, now) {
  const all = expandSchedule(slots, term, -Infinity);
  // Aynı gün ve saate iki satır tek oturumdur, sonuncusu geçer.
  const program = new Map(all.sessions.map((s) => [`${courseId}-${s.date}-${s.start.replace(':', '')}`, s]));
  const old = new Map(events.map((e) => [e.id, e]));
  const held = heldBack(courseId, slots, [...program].map(([id, s]) => ({ id, startAt: s.startAt })), events, now);
  const stay = events.filter((e) => !movable(e, now) && e.status !== 'cancelled');
  const starts = stay.map((e) => ms(e.startAt));
  const change = { added: 0, dropped: 0, moved: 0 };
  // Aynı günde biri düşüp öteki eklenirse oturumun saati değişmiş demektir.
  const gone = events.filter((e) => movable(e, now) && e.status !== 'cancelled' && !program.has(e.id)).map((e) => localParts(e.startAt).date);
  for (const [id, s] of program) {
    const e = old.get(id);
    if (s.startAt <= now || held.has(id) || (e && !movable(e, now))) continue;
    starts.push(s.startAt);
    if (!e || e.status === 'cancelled') {
      const same = gone.indexOf(s.date);
      if (same < 0) change.added++;
      else (gone.splice(same, 1), change.moved++);
    } else if (localParts(e.endAt).time !== s.end || (e.roomId ?? '') !== s.roomId) change.moved++;
  }
  change.dropped = gone.length;
  starts.sort((a, b) => a - b);
  return {
    total: starts.length,
    first: starts[0],
    last: starts.at(-1),
    done: stay.filter((e) => phase(e, now) === 'done').length,
    holidays: all.holidays.filter((s) => s.startAt > now),
    held: [...program].filter(([id]) => held.has(id)).map(([, s]) => s.startAt),
    change,
  };
}
