// planEvents ve buildRoster. Beklenen sayılar ve saatler Python'la bağımsız hesaplandı.
//   npm test (birim) · npm run test:emulator (Firestore)
import assert from 'node:assert/strict';
import { before, beforeEach, describe, it } from 'node:test';

import { initializeApp } from 'firebase-admin/app';
import { FieldValue, getFirestore, Query, Timestamp, Transaction, type Firestore } from 'firebase-admin/firestore';

import { buildRoster, coursesOnDefaults, expandSchedule, heldBack, planCourse, planCourses, planFieldsChanged, validSlots, type OldEvent, type Term } from '../plan.js';
import { editEventCore } from '../schedule.js';

const TERM: Term = {
  startDate: '2026-09-21',
  endDate: '2027-01-08',
  holidays: ['2026-10-29', { start: '2026-12-31', end: '2027-01-01' }],
};
const TUE = { day: 2, start: '10:00', end: '11:50' };
const THU = { day: 4, start: '13:00', end: '14:50', roomId: 'A201' };
const BEFORE_TERM = Date.UTC(2026, 0, 1);
const NOW = 1796720400000; // 2026-12-08 12:00 İstanbul

describe('expandSchedule', () => {
  it('dönemin bütün salılarını üretir, saatleri UTC tutar', () => {
    const es = expandSchedule('bm305', [TUE], 'B204', TERM, BEFORE_TERM);
    assert.equal(es.length, 16);
    assert.equal(es[0].date, '2026-09-22');
    assert.equal(es.at(-1)!.date, '2027-01-05');
    const dec8 = es.find((e) => e.date === '2026-12-08')!;
    assert.equal(dec8.id, 'bm305-2026-12-08-1000');
    assert.equal(dec8.startAt, 1796713200000); // 07:00 UTC
    assert.equal(dec8.endAt - dec8.startAt, 110 * 60_000);
    assert.equal(dec8.roomId, 'B204');
  });

  it('tatilleri (gün ve aralık) düşer, satırın sınıfını kullanır', () => {
    const es = expandSchedule('bm305', [THU], 'B204', TERM, BEFORE_TERM);
    assert.equal(es.length, 14);
    assert.ok(!es.some((e) => ['2026-10-29', '2026-12-31'].includes(e.date)));
    assert.ok(es.every((e) => e.roomId === 'A201'));
  });

  it('yalnızca gelecekteki oturumları verir', () => {
    const es = expandSchedule('bm305', [TUE, THU], 'B204', TERM, NOW);
    assert.equal(es.length, 8);
    assert.ok(es.every((e) => e.startAt > NOW));
    assert.deepEqual(es.map((e) => e.date).slice(0, 2), ['2026-12-10', '2026-12-15']); // sıralı
  });

  it('bozuk program satırlarını atlar', () => {
    assert.deepEqual(validSlots([{ day: 0, start: '10:00', end: '11:00' }, { day: 2, start: '25:00', end: '26:00' }, { day: 2, start: '11:00', end: '10:00' }, null, TUE]), [TUE]);
    assert.deepEqual(expandSchedule('x', 'bozuk', null, TERM, BEFORE_TERM), []);
  });

  it('planı etkilemeyen ders alanları yeniden planlatmaz', () => {
    assert.equal(planFieldsChanged({ name: 'A', activeCount: 1 }, { name: 'A', activeCount: 2 }), false);
    assert.equal(planFieldsChanged({ schedule: [TUE] }, { schedule: [THU] }), true);
    assert.equal(planFieldsChanged(undefined, { name: 'A' }), true);
  });
});

// ---------- heldBack ----------
// Panel önizlemede aynı kuralı uygular ve bu tabloyu sınar. Saatler Türkiye saati, ders "d". 14 Aralık 2026 Pazartesi.
const T = (s: string) => Date.parse(`${s.replace(' ', 'T')}:00+03:00`);
const idOf = (s: string) => `d-${s.slice(0, 10)}-${s.slice(11).replace(':', '')}`;
/** Asıl saati `s` olan oturum belgesi; `at`: taşındığı saat. */
const doc = (s: string, o: Record<string, unknown> = {}, at = s): OldEvent => ({ id: idOf(s), kind: 'regular', status: 'planned', startAt: T(at), openBeforeMin: 10, ...o });
const IPTAL = { status: 'cancelled', cancelReason: 'Hoca hasta', edited: true };
const DUSTU = { status: 'cancelled', cancelReason: 'schedule' };
const TASINDI = { edited: true };
const telafi = (s: string, o: Record<string, unknown> = {}): OldEvent => ({ ...doc(s), id: `d-telafi-${idOf(s).slice(2)}`, kind: 'makeup', edited: true, ...o });
/** Oturumların saatlerinden haftalık program. */
const weeklyOf = (at: number[]) => at.map((t) => new Date(t + 3 * 3_600_000)).map((d) => ({ day: d.getUTCDay() || 7, start: d.toISOString().slice(11, 16), end: '23:59' }));

interface HeldCase {
  ne: string;
  now?: string;
  weekly?: string[]; // programda duran ama tatile düşen saatler
  program: string[]; // dönemin bütün oturumları, tatiller düşülmüş
  docs: OldEvent[];
  held: string[];
}
const HELD: HeldCase[] = [
  { ne: 'elle dokunulmamış ders yeni saatine geçer', program: ['2026-12-15 14:00'], docs: [doc('2026-12-15 10:00')], held: [] },
  { ne: 'iptal edilen ders saati değişince de iptal kalır', program: ['2026-12-15 14:00'], docs: [doc('2026-12-15 10:00', IPTAL)], held: ['2026-12-15 14:00'] },
  { ne: 'taşınan ders saati değişince tek kalır', program: ['2026-12-15 14:00'], docs: [doc('2026-12-15 10:00', TASINDI, '2026-12-17 13:00')], held: ['2026-12-15 14:00'] },
  { ne: 'yalnız sınıfı değiştirilen ders de elle sayılır', program: ['2026-12-15 14:00'], docs: [doc('2026-12-15 10:00', { roomOverride: true })], held: ['2026-12-15 14:00'] },
  { ne: 'gün değişince telafisiz iptal yeni günü kapatmaz', program: ['2026-12-16 10:00'], docs: [doc('2026-12-15 10:00', IPTAL)], held: [] },
  { ne: 'gün değişince taşınan ders o haftanın dersidir', program: ['2026-12-16 10:00'], docs: [doc('2026-12-15 10:00', TASINDI, '2026-12-18 13:00')], held: ['2026-12-16 10:00'] },
  { ne: 'başka haftaya taşınan ders asıl haftasını tutar', program: ['2026-12-16 10:00', '2026-12-23 10:00'], docs: [doc('2026-12-15 10:00', TASINDI, '2026-12-22 13:00')], held: ['2026-12-16 10:00'] },
  { ne: 'gün değişince telafisi duran iptal o haftanın dersidir', program: ['2026-12-16 10:00'], docs: [doc('2026-12-15 10:00', { ...IPTAL, makeupId: 'd-telafi-2026-12-19-1000' }), telafi('2026-12-19 10:00')], held: ['2026-12-16 10:00'] },
  { ne: 'telafisi de iptal edildiyse yeni gün açılır', program: ['2026-12-16 10:00'], docs: [doc('2026-12-15 10:00', { ...IPTAL, makeupId: 'd-telafi-2026-12-19-1000' }), telafi('2026-12-19 10:00', IPTAL)], held: [] },
  {
    ne: 'iptal edilen telafinin kendi telafisi duruyorsa o haftanın dersidir',
    program: ['2026-12-16 10:00'],
    docs: [doc('2026-12-15 10:00', { ...IPTAL, makeupId: 'd-telafi-2026-12-19-1000' }), telafi('2026-12-19 10:00', { ...IPTAL, makeupId: 'd-telafi-2026-12-20-1000' }), telafi('2026-12-20 10:00')],
    held: ['2026-12-16 10:00'],
  },
  { ne: 'telafinin kendisi elle oturum sayılmaz', program: ['2026-12-15 14:00'], docs: [telafi('2026-12-15 10:00')], held: [] },
  { ne: 'taşınan ders programda duruyorsa eklenen yeni gün açılır', program: ['2026-12-15 10:00', '2026-12-17 13:00'], docs: [doc('2026-12-15 10:00', TASINDI, '2026-12-18 13:00')], held: [] },
  { ne: 'asıl günü geçmiş ama programda duran ders de öyle', now: '2026-12-16 12:00', program: ['2026-12-15 10:00', '2026-12-17 13:00'], docs: [doc('2026-12-15 10:00', TASINDI, '2026-12-18 13:00')], held: [] },
  { ne: 'günde iki dersten iptal edilene yakın olan açılmaz', program: ['2026-12-15 11:00', '2026-12-15 14:00'], docs: [doc('2026-12-15 10:00', IPTAL), doc('2026-12-15 13:00')], held: ['2026-12-15 11:00'] },
  { ne: 'aynı gün düşen ders varsa yeni saat onun yerine açılır', program: ['2026-12-15 14:00'], docs: [doc('2026-12-15 10:00', IPTAL), doc('2026-12-15 13:00')], held: [] },
  { ne: 'haftada düşen ders varsa yeni gün onun yerine açılır', program: ['2026-12-16 10:00'], docs: [doc('2026-12-15 10:00', TASINDI, '2026-12-18 13:00'), doc('2026-12-17 10:00')], held: [] },
  { ne: 'ders ikiye çıkarsa en yakın saat atlanır', program: ['2026-12-15 08:00', '2026-12-15 11:00'], docs: [doc('2026-12-15 10:00', IPTAL)], held: ['2026-12-15 11:00'] },
  { ne: 'eşit uzaklıkta erken olan atlanır', program: ['2026-12-15 11:00', '2026-12-15 09:00'], docs: [doc('2026-12-15 10:00', IPTAL)], held: ['2026-12-15 09:00'] },
  { ne: 'haftada en yakın gün atlanır', program: ['2026-12-16 10:00', '2026-12-18 10:00'], docs: [doc('2026-12-15 10:00', TASINDI, '2026-12-19 13:00')], held: ['2026-12-16 10:00'] },
  { ne: 'hafta Pazar günü biter', program: ['2026-12-21 10:00'], docs: [doc('2026-12-20 10:00', TASINDI, '2026-12-22 13:00')], held: [] },
  {
    ne: 'önce gün, sonra hafta: iptal kendi gününü, taşınan başka günü kapatır',
    program: ['2026-12-15 11:00', '2026-12-17 10:00'],
    docs: [doc('2026-12-15 10:00', IPTAL), doc('2026-12-15 13:00', TASINDI, '2026-12-16 13:00')],
    held: ['2026-12-15 11:00', '2026-12-17 10:00'],
  },
  {
    ne: 'günü değişmeyen dersin yeni saati, başka günden taşınan ders yüzünden atlanmaz',
    program: ['2026-12-15 14:00', '2026-12-17 10:00'],
    docs: [doc('2026-12-15 13:00'), doc('2026-12-16 10:00', TASINDI, '2026-12-18 13:00')],
    held: ['2026-12-17 10:00'],
  },
  { ne: 'programdan düşmüş belge canlandırılmaz', program: ['2026-12-15 14:00'], docs: [doc('2026-12-15 10:00', IPTAL), doc('2026-12-15 14:00', DUSTU)], held: ['2026-12-15 14:00'] },
  { ne: 'eskiden açılmış, planlı duran ikinci oturuma karışmaz', program: ['2026-12-15 14:00'], docs: [doc('2026-12-15 10:00', IPTAL), doc('2026-12-15 14:00')], held: [] },
  { ne: 'saati geçmiş istek zaten açılmaz', now: '2026-12-15 15:00', program: ['2026-12-15 14:00'], docs: [doc('2026-12-15 10:00', IPTAL)], held: [] },
  { ne: 'yoklaması açılmış ders düşmez, yerine ders açılmaz', now: '2026-12-15 09:55', program: ['2026-12-15 14:00'], docs: [doc('2026-12-15 08:00', IPTAL), doc('2026-12-15 10:00')], held: ['2026-12-15 14:00'] },
  { ne: 'asıl günü tatil olan taşınmış ders başka dersin yerini tutmaz', weekly: ['2026-12-15 10:00'], program: ['2026-12-17 13:00'], docs: [doc('2026-12-15 10:00', TASINDI, '2026-12-18 13:00')], held: [] },
  { ne: 'tatil yüzünden düşen ders günü geri gelince her zaman açılır', program: ['2026-12-17 13:00'], docs: [doc('2026-12-15 10:00', TASINDI, '2026-12-18 13:00'), doc('2026-12-17 13:00', { ...DUSTU, dayOff: true })], held: [] },
];

describe('heldBack', () => {
  for (const c of HELD) {
    it(c.ne, () => {
      const held = heldBack('d', weeklyOf([...c.program, ...(c.weekly ?? [])].map(T)), c.program.map((s) => ({ id: idOf(s), startAt: T(s) })), c.docs, T(c.now ?? '2026-12-10 12:00'));
      assert.deepEqual([...held].sort(), c.held.map(idOf).sort());
    });
  }

  // Rastgele sıralar: program değişir, oturum iptal edilir, taşınır, telafi açılır, zaman ilerler; her adımda planlanır.
  // Tohumlu üreteç: düşen deneme aynı tohumla yeniden üretilir.
  const rng = (seed: number) => () => {
    seed = (seed + 0x6d2b79f5) | 0;
    let t = Math.imul(seed ^ (seed >>> 15), 1 | seed);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
  const HOUR = 3_600_000;
  const DAY = 24 * HOUR;
  const START = T('2026-12-14 00:00');
  const WEEKS = 3;
  const local = (t: number) => new Date(t + 3 * HOUR).toISOString();
  const evId = (t: number) => `d-${local(t).slice(0, 10)}-${local(t).slice(11, 16).replace(':', '')}`;
  type State = Map<string, OldEvent>;
  const programOf = (slots: number[]) => Array.from({ length: WEEKS }, (_, w) => slots.map((s) => START + w * 7 * DAY + s)).flat().map((startAt) => ({ id: evId(startAt), startAt }));
  /** planCourse'un oturum açma, canlandırma ve düşürme kuralı; değişiklik sayısını döner. */
  const plan = (st: State, slots: number[], now: number) => {
    const program = programOf(slots);
    const ids = new Set(program.map((w) => w.id));
    const held = heldBack('d', weeklyOf(program.map((w) => w.startAt)), program, [...st.values()], now);
    const movable = (e: OldEvent) => e.kind !== 'makeup' && !e.edited && ((e.status === 'planned' && e.startAt - 600_000 > now) || e.cancelReason === 'schedule');
    const opened: string[] = [];
    let dropped = 0;
    for (const [id, e] of st) if (!ids.has(id) && movable(e) && e.status === 'planned') (st.set(id, { ...e, ...DUSTU }), dropped++);
    for (const w of program) {
      const old = st.get(w.id);
      if (w.startAt <= now || held.has(w.id) || (old && !(movable(old) && old.status === 'cancelled'))) continue;
      st.set(w.id, { id: w.id, kind: 'regular', status: 'planned', startAt: w.startAt, openBeforeMin: 10 });
      opened.push(w.id);
    }
    return { opened, dropped, held };
  };
  const scenario = (seed: number, slotCount: (r: () => number) => number, check: (st: State, slots: number[], now: number, r: () => number) => void) => {
    const r = rng(seed);
    const pick = <X,>(a: X[]) => a[Math.floor(r() * a.length)];
    const slotsOf = () => [...new Set(Array.from({ length: slotCount(r) }, () => Math.floor(r() * 5) * DAY + (8 + Math.floor(r() * 5) * 2) * HOUR))];
    const st: State = new Map();
    let slots = slotsOf();
    let now = START - DAY;
    let made = 0;
    plan(st, slots, now);
    for (let step = 0; step < 8; step++) {
      const live = [...st.values()].filter((e) => e.status === 'planned' && e.startAt > now + HOUR);
      const e = live.length ? pick(live) : null;
      const k = r();
      const free = () => now + 2 * HOUR + Math.floor(r() * 14 * 24) * HOUR + 1_800_000; // yarım saat: program saatleriyle karışmaz
      if (k < 0.4) slots = slotsOf();
      else if (k < 0.55 && e) st.set(e.id, { ...e, ...IPTAL });
      else if (k < 0.7 && e) {
        const id = `d-telafi-${++made}`;
        st.set(id, { id, kind: 'makeup', status: 'planned', edited: true, startAt: free(), openBeforeMin: 10 });
        st.set(e.id, { ...e, ...IPTAL, makeupId: id });
      } else if (k < 0.9 && e) st.set(e.id, { ...e, edited: true, startAt: free() });
      else now += Math.floor(r() * 4 * 24) * HOUR;
      plan(st, slots, now);
      check(st, slots, now, r);
    }
  };

  it('rastgele: ikinci planlama hiçbir şey değiştirmez, zaman ilerleyince atlanan ders açılmaz, girdinin sırası önemsizdir', () => {
    let heldSeen = 0;
    for (let seed = 1; seed <= 4000; seed++) {
      scenario(seed, (r) => Math.floor(r() * 5), (st, slots, now, r) => {
        const program = programOf(slots);
        const again = plan(new Map(st), slots, now);
        assert.deepEqual([again.opened, again.dropped], [[], 0], `tohum ${seed}`);
        heldSeen += again.held.size;
        for (const id of again.held) assert.ok(!st.has(id) || st.get(id)!.cancelReason === 'schedule', `tohum ${seed}: ${id} belgesi duruyor`);
        assert.deepEqual(plan(new Map(st), slots, now + Math.floor(r() * 10 * 24) * HOUR).opened, [], `tohum ${seed}: sonradan açıldı`);
        const mixed = heldBack('d', weeklyOf(program.map((w) => w.startAt)), [...program].reverse(), [...st.values()].sort(() => r() - 0.5), now);
        assert.deepEqual([...mixed].sort(), [...again.held].sort(), `tohum ${seed}: sıra`);
      });
    }
    assert.ok(heldSeen > 10_000, `yalnız ${heldSeen} atlama denendi`);
  });

  it('rastgele: haftada tek saatli derste her haftaya en çok bir ders düşer', () => {
    const weekOf = (id: string) => Math.floor((Date.parse(id.slice(2, 12)) - Date.parse('2026-12-14')) / (7 * DAY));
    for (let seed = 1; seed <= 4000; seed++) {
      scenario(seed, () => 1, (st, _slots, now) => {
        // Geçmiş hafta sayılmaz: yapılmış dersin haftasında programın yeni günü yine açılır.
        const alive = (e?: OldEvent): boolean => !!e && (e.status !== 'cancelled' || alive(st.get(e.makeupId)));
        const perWeek = Array.from({ length: WEEKS }, () => 0);
        for (const e of st.values()) if (e.kind !== 'makeup' && alive(e)) perWeek[weekOf(e.id)]++;
        perWeek.forEach((n, w) => START + w * 7 * DAY > now && assert.ok(n <= 1, `tohum ${seed}, hafta ${w}: ${n} ders`));
      });
    }
  });

  it('rastgele: atlanan sayısı gün gün ve hafta hafta kurala uyar', () => {
    const dayOf = (t: number) => Math.floor((t - START) / DAY);
    for (let seed = 1; seed <= 5000; seed++) {
      const r = rng(seed);
      const some = (n: number, t: () => number) => [...new Set(Array.from({ length: Math.floor(r() * n) }, t))];
      const slot = () => START + Math.floor(r() * 7) * DAY + (8 + Math.floor(r() * 12)) * HOUR;
      const program = some(5, slot).map((startAt) => ({ id: evId(startAt), startAt }));
      const taken = new Set(program.map((w) => w.startAt));
      const free = some(8, slot).filter((t) => !taken.has(t));
      const docs: OldEvent[] = free.map((t) => ({ id: evId(t), kind: 'regular', status: 'planned', startAt: t, openBeforeMin: 10, ...(r() < 0.3 ? {} : r() < 0.5 ? IPTAL : TASINDI) }));
      const held = heldBack('d', weeklyOf(program.map((w) => w.startAt)), program, docs, START - DAY);
      const count = (xs: OldEvent[], d: number) => xs.filter((x) => dayOf(x.startAt) === d).length;
      const manual = docs.filter((e) => e.edited);
      const sum = { held: 0, empty: 0, dropped: 0, min: 0, max: 0 };
      for (let d = 0; d < 7; d++) {
        const [e, b, x] = [count(manual, d), count(program, d), count(docs.filter((y) => !y.edited), d)];
        const moved = count(manual.filter((y) => y.status === 'planned'), d);
        const skip = Math.min(e, Math.max(0, b - x));
        sum.held += skip;
        sum.empty += Math.max(0, b - skip - x);
        sum.dropped += Math.max(0, x - b);
        // Günde eşleşmeyenlerden kaçının taşınmış olduğu, hangisinin eşleştiğine bağlıdır.
        sum.min += Math.max(0, moved - skip);
        sum.max += Math.min(moved, e - skip);
      }
      const week = (n: number) => sum.held + Math.min(n, Math.max(0, sum.empty - sum.dropped));
      assert.ok(held.size >= week(sum.min) && held.size <= week(sum.max), `tohum ${seed}: ${held.size}, beklenen ${week(sum.min)}–${week(sum.max)}`);
      assert.ok([...held].every((id) => program.some((w) => w.id === id)));
    }
  });
});

const host = process.env.FIRESTORE_EMULATOR_HOST;
const PROJECT = 'demo-plan';
const D = 'institutions/dpu';

const sleep = (t: number) => new Promise((r) => setTimeout(r, t));
/** Ders kayıtlarının ilk okuması `t` ms geç döner: okumuş ama yazması gecikmiş bir çalışma. Geri alan işlevi döner. */
function slowFirstEnrollRead(t: number): () => void {
  let left = 1;
  const undo = [Query.prototype, Transaction.prototype].map((p) => {
    const proto = p as unknown as { get: (...a: unknown[]) => Promise<{ docs?: { ref: { parent: { id: string } } }[] }> };
    const get = proto.get;
    proto.get = async function (...a) {
      const s = await get.apply(this, a);
      if (left && s.docs?.[0]?.ref.parent.id === 'enrollments') {
        left--;
        await sleep(t);
      }
      return s;
    };
    return () => (proto.get = get);
  });
  return () => undo.forEach((f) => f());
}

describe('planEvents ve buildRoster (emulator)', { skip: !host && 'FIRESTORE_EMULATOR_HOST yok' }, () => {
  let db: Firestore;
  const ev = (id: string) => db.doc(`${D}/events/${id}`).get().then((s) => s.data());
  const future = async () =>
    (await db.collection(`${D}/events`).where('courseId', '==', 'bm305').get()).docs
      .map((d) => ({ id: d.id, ...d.data() }) as Record<string, unknown> & { id: string })
      .filter((e) => (e.startAt as Timestamp).toMillis() > NOW);

  before(() => {
    initializeApp({ projectId: PROJECT });
    db = getFirestore();
  });

  beforeEach(async () => {
    await fetch(`http://${host}/emulator/v1/projects/${PROJECT}/databases/(default)/documents`, { method: 'DELETE' });
    await Promise.all([
      db.doc(D).set({ name: 'DPÜ', defaults: { openBeforeMin: 10, lateAfterMin: 15 } }),
      db.doc(`${D}/terms/2026-guz`).set(TERM),
      db.doc(`${D}/rooms/B204`).set({ code: 'B204', deviceIds: ['burda-B204'] }),
      db.doc(`${D}/rooms/A201`).set({ code: 'A201', deviceIds: ['burda-A201'] }),
      db.doc(`${D}/courses/bm305`).set({
        code: 'BM305',
        name: 'Nesnelerin İnterneti',
        termId: '2026-guz',
        roomId: 'B204',
        departmentId: 'bm',
        instructorUids: ['u-murat'],
        schedule: [TUE],
      }),
      db.doc(`${D}/courses/bm305/enrollments/s-ali`).set({ instId: 'dpu', studentId: 's-ali', status: 'active' }),
      db.doc(`${D}/courses/bm305/enrollments/s-veli`).set({ instId: 'dpu', studentId: 's-veli', status: 'dropped' }),
    ]);
  });

  it('gelecekteki oturumları dersin bilgileri ve listesiyle oluşturur', async () => {
    assert.deepEqual(await planCourse(db, 'dpu', 'bm305', NOW), { created: 4, updated: 0, cancelled: 0, unchanged: 0 });
    const e = (await ev('bm305-2026-12-15-1000'))!;
    assert.equal(e.title, 'Nesnelerin İnterneti · 2026-12-15');
    // Cihaz sınıftan gelmez: öğretmen yükleyince eklenir.
    assert.deepEqual([e.roomId, e.deviceIds, e.status, e.kind, e.departmentId], ['B204', [], 'planned', 'regular', 'bm']);
    assert.deepEqual(e.instructorUids, ['u-murat']);
    assert.deepEqual(e.roster, ['s-ali']); // bırakan öğrenci listede değil
    assert.deepEqual([e.openBeforeMin, e.lateAfterMin], [10, 15]);
    assert.equal(await ev('bm305-2026-12-08-1000'), undefined); // bugünkü, başlamış oturum üretilmez
  });

  it('ikinci planlama hiçbir şey yazmaz', async () => {
    await planCourse(db, 'dpu', 'bm305', NOW);
    assert.deepEqual(await planCourse(db, 'dpu', 'bm305', NOW), { created: 0, updated: 0, cancelled: 0, unchanged: 4 });
  });

  it('program değişince eski oturumları iptal eder, yenilerini açar; geri gelince yeniden planlar', async () => {
    await planCourse(db, 'dpu', 'bm305', NOW);
    await db.doc(`${D}/courses/bm305`).update({ schedule: [THU] });
    assert.deepEqual(await planCourse(db, 'dpu', 'bm305', NOW), { created: 4, updated: 0, cancelled: 4, unchanged: 0 });
    const old = (await ev('bm305-2026-12-15-1000'))!;
    assert.deepEqual([old.status, old.cancelReason], ['cancelled', 'schedule']);
    assert.equal((await ev('bm305-2026-12-17-1300'))!.roomId, 'A201');
    await db.doc(`${D}/courses/bm305`).update({ schedule: [TUE, THU] });
    const r = await planCourse(db, 'dpu', 'bm305', NOW);
    assert.deepEqual([r.updated, r.cancelled], [4, 0]); // salılar planlıya döner
    assert.equal((await ev('bm305-2026-12-15-1000'))!.status, 'planned');
  });

  it('elle düzenlenmiş, telafi ve geçmiş oturumlara dokunmaz', async () => {
    await planCourse(db, 'dpu', 'bm305', NOW);
    await db.doc(`${D}/events/bm305-2026-12-15-1000`).update({ roomId: 'A201', roomOverride: true });
    await db.doc(`${D}/events/bm305-2026-12-22-1000`).update({ status: 'cancelled', edited: true, cancelReason: 'Hoca hasta' });
    await db.doc(`${D}/events/bm305-telafi`).set({ courseId: 'bm305', kind: 'makeup', status: 'planned', startAt: Timestamp.fromMillis(NOW + 3 * 86_400_000) });
    await db.doc(`${D}/events/bm305-2026-12-01-1000`).set({ courseId: 'bm305', status: 'closed', startAt: Timestamp.fromMillis(NOW - 7 * 86_400_000) });
    await db.doc(`${D}/courses/bm305`).update({ schedule: [] }); // ders programdan kalktı
    const r = await planCourse(db, 'dpu', 'bm305', NOW);
    assert.equal(r.cancelled, 2); // yalnızca elle dokunulmamış iki salı
    assert.equal((await ev('bm305-2026-12-15-1000'))!.status, 'planned');
    assert.equal((await ev('bm305-2026-12-22-1000'))!.cancelReason, 'Hoca hasta');
    assert.equal((await ev('bm305-telafi'))!.status, 'planned');
    assert.equal((await ev('bm305-2026-12-01-1000'))!.status, 'closed');
  });

  it('öğretmen ve bölüm bitmemiş bütün oturumlara geçer: telafi, elle düzenlenmiş, sürmekte olan', async () => {
    await planCourse(db, 'dpu', 'bm305', NOW);
    await db.doc(`${D}/events/bm305-2026-12-15-1000`).update({ roomId: 'A201', roomOverride: true });
    const old = { courseId: 'bm305', instructorUids: [], departmentId: 'bm' };
    await db.doc(`${D}/events/bm305-telafi`).set({ ...old, kind: 'makeup', status: 'planned', startAt: Timestamp.fromMillis(NOW + 3 * 86_400_000), endAt: Timestamp.fromMillis(NOW + 3 * 86_400_000 + 3_600_000) });
    await db.doc(`${D}/events/bm305-surer`).set({ ...old, kind: 'makeup', status: 'planned', startAt: Timestamp.fromMillis(NOW - 600_000), endAt: Timestamp.fromMillis(NOW + 3_000_000) });
    await db.doc(`${D}/events/bm305-bitti`).set({ ...old, kind: 'makeup', status: 'planned', startAt: Timestamp.fromMillis(NOW - 7_200_000), endAt: Timestamp.fromMillis(NOW - 3_600_000) });
    await db.doc(`${D}/events/bm305-iptal`).set({ ...old, kind: 'makeup', status: 'cancelled', startAt: Timestamp.fromMillis(NOW + 86_400_000), endAt: Timestamp.fromMillis(NOW + 90_000_000) });
    await db.doc(`${D}/courses/bm305`).update({ instructorUids: ['u-murat', 'u-ayse'] });
    const r = await planCourse(db, 'dpu', 'bm305', NOW);
    // 3 planlı salı yeniden yazılır; elle düzenlenmiş salı, telafi ve sürmekte olan yalnızca öğretmen alır.
    assert.deepEqual(r, { created: 0, updated: 6, cancelled: 0, unchanged: 0 });
    for (const id of ['bm305-2026-12-22-1000', 'bm305-2026-12-15-1000', 'bm305-telafi', 'bm305-surer']) {
      assert.deepEqual((await ev(id))!.instructorUids, ['u-murat', 'u-ayse'], id);
    }
    assert.equal((await ev('bm305-2026-12-15-1000'))!.roomId, 'A201'); // elle düzenleme korunur
    assert.deepEqual((await ev('bm305-bitti'))!.instructorUids, []); // bitmiş oturuma dokunulmaz
    assert.deepEqual((await ev('bm305-iptal'))!.instructorUids, []);
    assert.deepEqual(await planCourse(db, 'dpu', 'bm305', NOW), { created: 0, updated: 0, cancelled: 0, unchanged: 4 });
  });

  it('tatil eklenince o günün oturumu iptal olur', async () => {
    await planCourse(db, 'dpu', 'bm305', NOW);
    await db.doc(`${D}/terms/2026-guz`).update({ holidays: [...TERM.holidays!, '2026-12-22'] });
    assert.equal((await planCourse(db, 'dpu', 'bm305', NOW)).cancelled, 1);
    assert.equal((await ev('bm305-2026-12-22-1000'))!.status, 'cancelled');
  });

  it('ders silinince gelecekteki planlı oturumları iptal eder', async () => {
    await planCourse(db, 'dpu', 'bm305', NOW);
    await db.doc(`${D}/courses/bm305`).delete();
    assert.equal((await planCourse(db, 'dpu', 'bm305', NOW)).cancelled, 4);
  });

  it('yoklaması açılmış oturumu iptal etmez', async () => {
    await planCourse(db, 'dpu', 'bm305', NOW);
    await db.doc(`${D}/courses/bm305`).delete();
    const open = (await ev('bm305-2026-12-15-1000'))!.startAt.toMillis() - 5 * 60_000; // başlamasına 5 dk, pencere açık
    assert.equal((await planCourse(db, 'dpu', 'bm305', open)).cancelled, 3);
    assert.equal((await ev('bm305-2026-12-15-1000'))!.status, 'planned');
  });

  it('kurum ve ders yoklama kuralları oturuma geçer', async () => {
    await db.doc(`${D}/courses/bm305`).update({ lateAfterMin: 20 });
    await planCourse(db, 'dpu', 'bm305', NOW);
    const e = (await ev('bm305-2026-12-15-1000'))!;
    assert.deepEqual([e.openBeforeMin, e.lateAfterMin], [10, 20]);
  });

  it('öğrenci listesi değişince yalnızca gelecekteki oturumların listesi yazılır', async () => {
    await planCourse(db, 'dpu', 'bm305', NOW);
    await db.doc(`${D}/events/bm305-2026-12-01-1000`).set({ courseId: 'bm305', status: 'closed', roster: ['s-ali'], startAt: Timestamp.fromMillis(NOW - 7 * 86_400_000) });
    await db.doc(`${D}/courses/bm305/enrollments/s-veli`).update({ status: 'active' });
    await db.doc(`${D}/courses/bm305/enrollments/s-yeni`).set({ instId: 'dpu', studentId: 's-yeni', status: 'active' });
    assert.equal(await buildRoster(db, 'dpu', 'bm305', NOW), 4);
    for (const e of await future()) assert.deepEqual(e.roster, ['s-ali', 's-veli', 's-yeni']);
    assert.deepEqual((await ev('bm305-2026-12-01-1000'))!.roster, ['s-ali']); // geçmiş liste değişmez
    assert.equal((await db.doc(`${D}/courses/bm305`).get()).data()?.activeCount, 3);
    assert.equal(await buildRoster(db, 'dpu', 'bm305', NOW), 0); // değişmediyse yazmaz
  });

  it('yeniden planlama yüklenmiş cihazı silmez', async () => {
    await planCourse(db, 'dpu', 'bm305', NOW);
    await db.doc(`${D}/events/bm305-2026-12-15-1000`).update({ deviceIds: ['esp-7'] }); // öğretmen yükledi
    await db.doc(`${D}/courses/bm305`).update({ name: 'Nesnelerin İnterneti (yeni ad)' });
    await planCourse(db, 'dpu', 'bm305', NOW);
    const e = (await ev('bm305-2026-12-15-1000'))!;
    assert.deepEqual([e.title, e.deviceIds], ['Nesnelerin İnterneti (yeni ad) · 2026-12-15', ['esp-7']]);
  });

  // ---------- A1–A3, A6 ----------
  const course = (o: Record<string, unknown>) => db.doc(`${D}/courses/bm305`).update(o);
  const edit = (id: string, o: Record<string, unknown>) => db.doc(`${D}/events/${id}`).update({ edited: true, ...o });
  const at = (iso: string) => Timestamp.fromMillis(Date.parse(iso));
  const planned = async () => (await future()).filter((e) => e.status === 'planned').map((e) => e.id).sort();
  const NONE = { created: 0, updated: 0, cancelled: 0 };
  const settled = async () => assert.deepEqual({ ...(await planCourse(db, 'dpu', 'bm305', NOW)), unchanged: 0 }, { ...NONE, unchanged: 0 });

  it('öne taşınıp işlenmiş ya da şu an süren oturumu yeniden planlamaz', async () => {
    await planCourse(db, 'dpu', 'bm305', NOW);
    const done = { status: 'closed', startAt: at('2026-12-04T10:00:00+03:00'), endAt: at('2026-12-04T11:50:00+03:00'), roster: ['s-ali', 's-eski'], counts: { present: 2 } };
    const running = { startAt: Timestamp.fromMillis(NOW - 1_800_000), endAt: Timestamp.fromMillis(NOW + 1_800_000), roster: ['s-ali', 's-eski'] };
    await edit('bm305-2026-12-22-1000', done);
    await edit('bm305-2026-12-29-1000', running);
    await course({ name: 'Yeni ad' });
    await planCourse(db, 'dpu', 'bm305', NOW);
    const a = (await ev('bm305-2026-12-22-1000'))!;
    assert.deepEqual([a.status, a.startAt, a.roster, a.counts], ['closed', done.startAt, done.roster, done.counts]);
    const b = (await ev('bm305-2026-12-29-1000'))!;
    assert.deepEqual([b.status, b.startAt, b.roster], ['planned', running.startAt, running.roster]);
    await settled();
  });

  it('ders saati değişince elle iptal edilen ders iptal kalır, elle taşınan ders tek kalır', async () => {
    await planCourse(db, 'dpu', 'bm305', NOW);
    await edit('bm305-2026-12-15-1000', { status: 'cancelled', cancelReason: 'Hoca hasta' });
    await edit('bm305-2026-12-22-1000', { startAt: at('2026-12-24T15:00:00+03:00'), endAt: at('2026-12-24T16:50:00+03:00') });
    await course({ schedule: [{ ...TUE, start: '09:00', end: '10:50' }] });
    await planCourse(db, 'dpu', 'bm305', NOW);
    assert.deepEqual(await planned(), ['bm305-2026-12-22-1000', 'bm305-2026-12-29-0900', 'bm305-2027-01-05-0900']);
    assert.equal((await ev('bm305-2026-12-15-1000'))!.cancelReason, 'Hoca hasta');
    await settled();
    // Eski saate dönünce yine tek: elle yapılan yerinde, ötekiler eski belgelerine döner.
    await course({ schedule: [TUE] });
    await planCourse(db, 'dpu', 'bm305', NOW);
    assert.deepEqual(await planned(), ['bm305-2026-12-22-1000', 'bm305-2026-12-29-1000', 'bm305-2027-01-05-1000']);
    await settled();
  });

  it('dersin günü değişince: taşınan ya da telafisi olan ders o haftanın dersidir, telafisiz iptal yeni günü kapatmaz', async () => {
    await planCourse(db, 'dpu', 'bm305', NOW);
    const makeup = { courseId: 'bm305', kind: 'makeup', status: 'planned', startAt: at('2026-12-30T09:00:00+03:00'), endAt: at('2026-12-30T10:00:00+03:00') };
    await db.doc(`${D}/events/bm305-telafi-2026-12-30-0900`).set(makeup);
    await edit('bm305-2026-12-15-1000', { startAt: at('2026-12-18T10:00:00+03:00'), endAt: at('2026-12-18T11:50:00+03:00') });
    await edit('bm305-2026-12-22-1000', { status: 'cancelled', cancelReason: 'Hoca hasta' });
    await edit('bm305-2026-12-29-1000', { status: 'cancelled', cancelReason: 'Hoca hasta', makeupId: 'bm305-telafi-2026-12-30-0900' });
    await course({ schedule: [{ day: 3, start: '09:00', end: '10:50' }] }); // Salı → Çarşamba
    await planCourse(db, 'dpu', 'bm305', NOW);
    // 9 Aralık'ın haftasında (8 Aralık dersi yapıldı) Çarşamba yine açılır: o haftada elle dokunulmuş ders yok.
    const want = ['bm305-2026-12-09-0900', 'bm305-2026-12-15-1000', 'bm305-2026-12-23-0900', 'bm305-2027-01-06-0900', 'bm305-telafi-2026-12-30-0900'];
    assert.deepEqual(await planned(), want);
    await settled();
    // Telafi de iptal edilirse o haftanın dersi yeni gününde açılır.
    await edit('bm305-telafi-2026-12-30-0900', { status: 'cancelled' });
    assert.equal((await planCourse(db, 'dpu', 'bm305', NOW)).created, 1);
    assert.equal((await ev('bm305-2026-12-30-0900'))!.status, 'planned');
    await settled();
  });

  it('asıl günü geçmiş ama programda duran taşınmış ders, eklenen yeni günü kapatmaz', async () => {
    await planCourse(db, 'dpu', 'bm305', NOW);
    await edit('bm305-2026-12-15-1000', { startAt: at('2026-12-18T10:00:00+03:00'), endAt: at('2026-12-18T11:50:00+03:00') });
    await course({ schedule: [TUE, THU] });
    await planCourse(db, 'dpu', 'bm305', Date.parse('2026-12-16T12:00:00+03:00'));
    assert.equal((await ev('bm305-2026-12-17-1300'))?.status, 'planned');
  });

  it('eskiden açılmış ikinci oturuma dokunmaz', async () => {
    await planCourse(db, 'dpu', 'bm305', NOW);
    await edit('bm305-2026-12-15-1000', { status: 'cancelled', cancelReason: 'Hoca hasta' });
    await course({ schedule: [{ ...TUE, start: '14:00', end: '15:50' }] });
    await planCourse(db, 'dpu', 'bm305', NOW);
    const twin = (await ev('bm305-2026-12-22-1400'))!;
    await db.doc(`${D}/events/bm305-2026-12-15-1400`).set({ ...twin, title: 'Nesnelerin İnterneti · 2026-12-15', startAt: at('2026-12-15T14:00:00+03:00'), endAt: at('2026-12-15T15:50:00+03:00') });
    await settled();
    assert.equal((await ev('bm305-2026-12-15-1400'))!.status, 'planned');
  });

  it('aynı anda iki planlama: eski programı okumuş olan yenisini ezmez', async () => {
    const undo = slowFirstEnrollRead(400);
    try {
      const first = planCourse(db, 'dpu', 'bm305', NOW); // Salı programını okudu, yazması gecikti
      await sleep(150);
      await Promise.all([first, course({ schedule: [THU] }).then(() => planCourse(db, 'dpu', 'bm305', NOW))]);
    } finally {
      undo();
    }
    assert.deepEqual(await planned(), ['bm305-2026-12-10-1300', 'bm305-2026-12-17-1300', 'bm305-2026-12-24-1300', 'bm305-2027-01-07-1300']);
    await settled();
  });

  it('planlama sürerken elle taşınan oturum taşındığı yerde kalır', async () => {
    await planCourse(db, 'dpu', 'bm305', NOW);
    await course({ name: 'Yeni ad' }); // planlama bütün oturumları yeniden yazacak
    const undo = slowFirstEnrollRead(400);
    try {
      const admin = { uid: 'u-admin', token: { inst: 'dpu', roles: ['inst_admin'] } };
      const move = { inst: 'dpu', action: 'move', eventId: 'bm305-2026-12-22-1000', date: '2026-12-24', start: '13:00', end: '14:50' };
      await Promise.all([planCourse(db, 'dpu', 'bm305', NOW), sleep(150).then(() => editEventCore(db, admin, move, NOW))]);
    } finally {
      undo();
    }
    const e = (await ev('bm305-2026-12-22-1000'))!;
    assert.deepEqual([e.edited, e.startAt, e.title], [true, at('2026-12-24T13:00:00+03:00'), 'Yeni ad · 2026-12-24']);
    await settled();
  });

  it('yoklama kuralları açılmamış bütün oturumlara, dersin kodu bitmemiş bütün oturumlara geçer', async () => {
    await planCourse(db, 'dpu', 'bm305', NOW);
    await edit('bm305-2026-12-15-1000', { startAt: at('2026-12-16T10:00:00+03:00'), endAt: at('2026-12-16T11:50:00+03:00') });
    const old = { courseId: 'bm305', kind: 'makeup', status: 'planned', openBeforeMin: 10, lateAfterMin: 15 };
    const put = (id: string, from: number, to: number, o = {}) => db.doc(`${D}/events/${id}`).set({ ...old, startAt: Timestamp.fromMillis(NOW + from), endAt: Timestamp.fromMillis(NOW + to), ...o });
    await put('bm305-telafi', 86_400_000, 90_000_000);
    await put('bm305-acik', 300_000, 3_600_000); // başlamasına 5 dk: yoklaması açılmış
    await put('bm305-surer', -600_000, 3_000_000);
    await put('bm305-kapali', 86_400_000, 90_000_000, { status: 'closed' });
    await db.doc(D).update({ defaults: { openBeforeMin: 20, lateAfterMin: 5 } });
    await course({ code: 'BM 305' });
    await planCourse(db, 'dpu', 'bm305', NOW);
    const seen = async (id: string) => ev(id).then((e) => [e!.openBeforeMin, e!.lateAfterMin, e!.code]);
    assert.deepEqual(await seen('bm305-2026-12-22-1000'), [20, 5, 'BM 305']);
    assert.deepEqual(await seen('bm305-2026-12-15-1000'), [20, 5, 'BM 305']); // elle taşınmış
    assert.deepEqual((await ev('bm305-2026-12-15-1000'))!.startAt, at('2026-12-16T10:00:00+03:00'));
    assert.deepEqual(await seen('bm305-telafi'), [20, 5, 'BM 305']);
    assert.deepEqual(await seen('bm305-acik'), [10, 15, 'BM 305']);
    assert.deepEqual(await seen('bm305-surer'), [10, 15, 'BM 305']);
    assert.deepEqual(await seen('bm305-kapali'), [10, 15, undefined]);
    await settled();
    await course({ code: FieldValue.delete() });
    await planCourse(db, 'dpu', 'bm305', NOW);
    assert.equal((await ev('bm305-2026-12-22-1000'))!.code, null);
  });

  it('kurum varsayılanını kullanan, dönemi bitmemiş, arşivlenmemiş dersleri seçer; birinin hatası ötekini durdurmaz', async () => {
    const rules = { openBeforeMin: 5, lateAfterMin: 5 };
    const add = (id: string, o: Record<string, unknown>) => db.doc(`${D}/courses/${id}`).set({ name: id, termId: '2026-guz', schedule: [TUE], ...o });
    await db.doc(`${D}/terms/eski`).set({ startDate: '2026-02-01', endDate: '2026-12-07' });
    await db.doc(`${D}/terms/bugun`).set({ startDate: '2026-02-01', endDate: '2026-12-08' });
    await Promise.all([
      add('ozel', rules),
      add('yarim', { openBeforeMin: 5, lateAfterMin: null }),
      add('arsiv', { status: 'archived' }),
      add('gecmis', { termId: 'eski' }),
      add('sonGun', { termId: 'bugun' }),
      add('bozuk', { termId: 'a/b' }), // planCourse hata verir
    ]);
    assert.deepEqual((await coursesOnDefaults(db, 'dpu', NOW)).sort(), ['bm305', 'sonGun', 'yarim']);
    const log = console.error;
    const seen: unknown[] = [];
    console.error = (m) => seen.push(m);
    try {
      assert.equal(await planCourses(db, 'dpu', ['bozuk', ...Array.from({ length: 11 }, (_, i) => `yok${i}`), 'bm305'], NOW), 1);
    } finally {
      console.error = log;
    }
    assert.deepEqual(seen, ['planCourses: dpu/bozuk planlanamadı']);
    assert.equal((await planned()).length, 4);
  });

  it('rastgele program değişiklikleri ve elle düzenlemelerden sonra ikinci planlama hiçbir şey yazmaz', async () => {
    let seed = 20261208;
    const r = (n: number) => (seed = (seed * 48271) % 2147483647) % n;
    const hh = (h: number) => `${String(h).padStart(2, '0')}:00`;
    const slot = () => ({ day: 1 + r(5), start: hh(8 + r(8)), end: hh(17) });
    const admin = { uid: 'u-admin', token: { inst: 'dpu', roles: ['inst_admin'] } };
    let made = 0;
    let held = 0;
    for (let i = 0; i < 40; i++) {
      await course({ schedule: Array.from({ length: r(4) }, slot), lateAfterMin: 5 + r(20), instructorUids: [`u-${r(3)}`] });
      await planCourse(db, 'dpu', 'bm305', NOW);
      await settled();
      for (let j = r(3); j > 0; j--) {
        const live = (await future()).filter((e) => e.status === 'planned');
        if (!live.length) break;
        const from = 8 + r(8);
        const w = { date: `2026-12-${10 + r(20)}`, start: `${hh(from).slice(0, 2)}:30`, end: hh(from + 2) };
        const eventId = live[r(live.length)].id;
        const req = [{ action: 'cancel', reason: 'x' }, { action: 'cancel', reason: 'x', makeup: w }, { action: 'move', ...w }][r(3)];
        // Çakışan saat reddedilir; öteki istekler geçer.
        await editEventCore(db, admin, { inst: 'dpu', eventId, ...req }, NOW).then(() => made++, (e) => assert.equal(e.reason, 'overlap'));
      }
      await planCourse(db, 'dpu', 'bm305', NOW); // ör. bir haftayı tutan taşınmış ders iptal edildiyse yeni gün açılır
      await settled();
      const { schedule } = (await db.doc(`${D}/courses/bm305`).get()).data()!;
      const all = (await db.collection(`${D}/events`).get()).docs.map((d) => ({ ...d.data(), id: d.id }));
      held += heldBack('bm305', schedule, expandSchedule('bm305', schedule, 'B204', TERM, -Infinity), all, NOW).size;
    }
    assert.ok(made > 15 && held > 5, `${made} düzenleme, ${held} atlama`);
  });

  // ---------- tatil ve dönem değişikliği ----------
  const MON = { day: 1, start: '09:00', end: '10:50' };
  const WED = { day: 3, start: '09:00', end: '10:50' };
  const holidays = (list: string[]) => db.doc(`${D}/terms/2026-guz`).update({ holidays: [...TERM.holidays!, ...list] });
  const move = (eventId: string, date: string) => editEventCore(db, { uid: 'u-admin', token: { inst: 'dpu', roles: ['inst_admin'] } }, { inst: 'dpu', eventId, action: 'move', date, start: '15:00', end: '16:50' }, NOW);
  const status = async (id: string) => (await ev(id))?.status;

  it('taşınan dersin asıl günü de tatil olsa, tatili kaldırılan ders geri gelir', async () => {
    await course({ schedule: [MON, WED] });
    await planCourse(db, 'dpu', 'bm305', NOW);
    await move('bm305-2026-12-14-0900', '2026-12-18');
    for (const h of [['2026-12-14'], ['2026-12-14', '2026-12-16']]) {
      await holidays(h);
      await planCourse(db, 'dpu', 'bm305', NOW);
    }
    assert.equal(await status('bm305-2026-12-16-0900'), 'cancelled');
    await holidays(['2026-12-14']);
    await planCourse(db, 'dpu', 'bm305', NOW);
    const e = (await ev('bm305-2026-12-16-0900'))!;
    assert.deepEqual([e.status, e.cancelReason, 'dayOff' in e], ['planned', null, false]);
    assert.equal(await status('bm305-2026-12-14-0900'), 'planned'); // taşınan ders yerinde
  });

  it('tatil yüzünden başka güne alınan ders, programa sonradan eklenen günü kapatmaz', async () => {
    await course({ schedule: [MON] });
    await planCourse(db, 'dpu', 'bm305', NOW);
    await move('bm305-2026-12-14-0900', '2026-12-18');
    await holidays(['2026-12-14']);
    await planCourse(db, 'dpu', 'bm305', NOW);
    await course({ schedule: [MON, WED] });
    await planCourse(db, 'dpu', 'bm305', NOW);
    assert.equal(await status('bm305-2026-12-16-0900'), 'planned');
  });

  it('haftalık saati azalmış derste de tatil ya da dönem geri alınınca ders geri gelir', async () => {
    await course({ schedule: [MON, WED] });
    await planCourse(db, 'dpu', 'bm305', NOW);
    await move('bm305-2026-12-16-0900', '2026-12-18');
    await course({ schedule: [MON] });
    await planCourse(db, 'dpu', 'bm305', NOW);
    const undo = [() => holidays([]), () => db.doc(`${D}/terms/2026-guz`).update({ startDate: TERM.startDate }), () => course({ status: 'active' })];
    const change = [() => holidays(['2026-12-14']), () => db.doc(`${D}/terms/2026-guz`).update({ startDate: '2026-12-21' }), () => course({ status: 'archived' })];
    for (const [i, f] of change.entries()) {
      await f();
      await planCourse(db, 'dpu', 'bm305', NOW);
      assert.deepEqual([await status('bm305-2026-12-14-0900'), (await ev('bm305-2026-12-14-0900'))!.dayOff], ['cancelled', true]);
      await undo[i]();
      await planCourse(db, 'dpu', 'bm305', NOW);
      assert.equal(await status('bm305-2026-12-14-0900'), 'planned');
    }
    // Saat programdan çıkınca işaret kalkar: taşınan ders yeni günün yerini yine tutar.
    await holidays(['2026-12-14']);
    await planCourse(db, 'dpu', 'bm305', NOW);
    await course({ schedule: [] });
    await planCourse(db, 'dpu', 'bm305', NOW);
    assert.equal('dayOff' in (await ev('bm305-2026-12-14-0900'))!, false);
  });

  it('programdan düşmüş ders, yoklama saati gelmiş olsa da başlamadan programa dönerse açılır', async () => {
    await planCourse(db, 'dpu', 'bm305', NOW);
    await course({ schedule: [] });
    await planCourse(db, 'dpu', 'bm305', NOW);
    await course({ schedule: [TUE] });
    const start = Date.parse('2026-12-15T10:00:00+03:00');
    await planCourse(db, 'dpu', 'bm305', start - 5 * 60_000);
    assert.equal(await status('bm305-2026-12-15-1000'), 'planned');
    assert.equal(await status('bm305-2026-12-22-1000'), 'planned');
  });

  it('tatil eklenip kaldırılınca yüklü cihaz oturumda kalır; ders ileri alınınca açılmış yoklama yeni saati kapatmaz', async () => {
    await planCourse(db, 'dpu', 'bm305', NOW);
    await db.doc(`${D}/events/bm305-2026-12-15-1000`).update({ deviceIds: ['burda-B204'] });
    for (const h of [['2026-12-15'], []]) {
      await holidays(h);
      await planCourse(db, 'dpu', 'bm305', NOW);
    }
    const e = (await ev('bm305-2026-12-15-1000'))!;
    assert.deepEqual([e.status, e.deviceIds], ['planned', ['burda-B204']]);
    await course({ schedule: [{ ...TUE, start: '11:00', end: '12:50' }] });
    await planCourse(db, 'dpu', 'bm305', Date.parse('2026-12-15T09:52:00+03:00')); // 10:00'ın yoklaması 09:50'de açıldı
    assert.deepEqual([await status('bm305-2026-12-15-1000'), await status('bm305-2026-12-15-1100')], ['planned', 'planned']);
  });

  // ---------- A4: buildRoster ----------
  const enroll = (sid: string, status = 'active') => db.doc(`${D}/courses/bm305/enrollments/${sid}`).set({ instId: 'dpu', studentId: sid, status });
  const activeCount = async () => (await db.doc(`${D}/courses/bm305`).get()).data()?.activeCount;

  it('buildRoster silinmiş dersi yeniden yaratmaz', async () => {
    await planCourse(db, 'dpu', 'bm305', NOW);
    await db.doc(`${D}/courses/bm305`).delete();
    await enroll('s-yeni');
    await buildRoster(db, 'dpu', 'bm305', NOW);
    assert.equal((await db.doc(`${D}/courses/bm305`).get()).exists, false);
    assert.deepEqual((await ev('bm305-2026-12-15-1000'))!.roster, ['s-ali']);
  });

  it('geç biten eski buildRoster yeni listeyi ezmez', async () => {
    await planCourse(db, 'dpu', 'bm305', NOW);
    const undo = slowFirstEnrollRead(500);
    try {
      const late = buildRoster(db, 'dpu', 'bm305', NOW); // eski listeyi okudu
      await sleep(150);
      await enroll('s-yeni');
      await buildRoster(db, 'dpu', 'bm305', NOW);
      await late;
    } finally {
      undo();
    }
    for (const e of await future()) assert.deepEqual(e.roster, ['s-ali', 's-yeni']);
    assert.equal(await activeCount(), 2);
  });

  it('planCourse ile buildRoster aynı anda çalışınca liste güncel kalır', async () => {
    await planCourse(db, 'dpu', 'bm305', NOW);
    for (const [i, slow] of [true, false, false, false].entries()) {
      const undo = slow ? slowFirstEnrollRead(300) : () => {};
      try {
        // Planlama listeyi okuduktan sonra öğrenci eklenir; yeni açılan oturumlar da yeni listeyi almalı.
        await course({ schedule: i % 2 ? [TUE] : [TUE, THU] });
        const p = planCourse(db, 'dpu', 'bm305', NOW);
        await sleep(slow ? 100 : i * 5);
        await Promise.all([p, enroll(`s-yeni${i}`).then(() => buildRoster(db, 'dpu', 'bm305', NOW))]);
      } finally {
        undo();
      }
      const want = ['s-ali', ...Array.from({ length: i + 1 }, (_, k) => `s-yeni${k}`)];
      for (const e of (await future()).filter((x) => x.status === 'planned')) assert.deepEqual(e.roster, want, e.id);
      assert.equal(await activeCount(), i + 2);
    }
  });

  it('değişiklik zaten listedeyse buildRoster kayıtları okumadan çıkar', async () => {
    await planCourse(db, 'dpu', 'bm305', NOW);
    const first = (await enroll('s-1')).writeTime;
    assert.equal(await buildRoster(db, 'dpu', 'bm305', NOW, first), 4);
    assert.equal(await buildRoster(db, 'dpu', 'bm305', NOW, first), null); // aynı değişiklik ikinci kez
    const second = (await enroll('s-2')).writeTime;
    assert.equal(await buildRoster(db, 'dpu', 'bm305', NOW, first), null); // eski olay geç geldi
    assert.equal(await buildRoster(db, 'dpu', 'bm305', NOW, second), 4);
    assert.deepEqual((await ev('bm305-2026-12-15-1000'))!.roster, ['s-1', 's-2', 's-ali']);
  });
});
