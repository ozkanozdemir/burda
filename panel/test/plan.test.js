// Ders formunun önizlemesi (src/plan.js). HELD tablosu sunucudakiyle aynıdır: firebase/functions/src/test/plan.test.ts.
import assert from 'node:assert/strict';
import { test } from 'node:test';
import { coursePlan, heldBack } from '../src/plan.js';

// Saatler Türkiye saati, ders "d". 14 Aralık 2026 Pazartesi.
const T = (s) => Date.parse(`${s.replace(' ', 'T')}:00+03:00`);
const idOf = (s) => `d-${s.slice(0, 10)}-${s.slice(11).replace(':', '')}`;
/** Asıl saati `s` olan oturum belgesi; `at`: taşındığı saat. */
const doc = (s, o = {}, at = s) => ({ id: idOf(s), kind: 'regular', status: 'planned', startAt: T(at), openBeforeMin: 10, ...o });
const IPTAL = { status: 'cancelled', cancelReason: 'Hoca hasta', edited: true };
const DUSTU = { status: 'cancelled', cancelReason: 'schedule' };
const TASINDI = { edited: true };
const telafi = (s, o = {}) => ({ ...doc(s), id: `d-telafi-${idOf(s).slice(2)}`, kind: 'makeup', edited: true, ...o });
/** Oturumların saatlerinden haftalık program. */
const weeklyOf = (at) => at.map((t) => new Date(t + 3 * 3_600_000)).map((d) => ({ day: d.getUTCDay() || 7, start: d.toISOString().slice(11, 16), end: '23:59' }));

const HELD = [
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

for (const c of HELD) {
  test(`atlanan oturum: ${c.ne}`, () => {
    const now = T(c.now ?? '2026-12-10 12:00');
    const weekly = weeklyOf([...c.program, ...(c.weekly ?? [])].map(T));
    assert.deepEqual([...heldBack('d', weekly, c.program.map((s) => ({ id: idOf(s), startAt: T(s) })), c.docs, now)].sort(), c.held.map(idOf).sort());
  });
}

// ---------- önizleme ----------
const TERM = { startDate: '2026-12-01', endDate: '2026-12-31', holidays: ['2026-12-29'] };
const NOW = T('2026-12-10 12:00');
const slot = (day, start, end = `${Number(start.slice(0, 2)) + 1}:50`, roomId = 'B204') => ({ day, start, end, roomId });
/** Salı 10:00 dersinin kayıtlı oturumları: 1 ve 8'i geçmiş, 29'u tatil. */
const saved = () => ['2026-12-01', '2026-12-08', '2026-12-15', '2026-12-22'].map((d) => ({ ...doc(`${d} 10:00`, { status: d < '2026-12-10' ? 'closed' : 'planned', roomId: 'B204' }), endAt: T(`${d} 11:50`) }));
const plan = (slots, events) => coursePlan('d', slots, TERM, events, NOW);

test('önizleme: yeni ders yalnız gelecekteki günleri sayar', () => {
  const p = coursePlan('', [slot(2, '10:00')], TERM, [], NOW);
  assert.deepEqual([p.total, p.first, p.last, p.done], [2, T('2026-12-15 10:00'), T('2026-12-22 10:00'), 0]);
  assert.deepEqual(p.holidays.map((h) => h.date), ['2026-12-29']);
});

test('önizleme: değişmeyen ders hiçbir şey değiştirmez', () => {
  const p = plan([slot(2, '10:00')], saved());
  assert.deepEqual([p.total, p.done, p.change, p.held], [4, 2, { added: 0, dropped: 0, moved: 0 }, []]);
});

test('önizleme: saat değişince iptal edilen ve taşınan ders öyle kalır, toplam şişmez', () => {
  const es = saved();
  Object.assign(es[2], IPTAL);
  Object.assign(es[3], TASINDI, { startAt: T('2026-12-23 13:00'), endAt: T('2026-12-23 14:50') });
  const p = plan([slot(2, '14:00')], es);
  assert.deepEqual(p.held, [T('2026-12-15 14:00'), T('2026-12-22 14:00')]);
  assert.deepEqual(p.change, { added: 0, dropped: 0, moved: 0 });
  assert.equal(p.total, 3); // iki geçmiş ve taşınan ders
});

test('önizleme: saat, bitiş ve sınıf değişikliği oturumu taşır; eklenen gün eklenir, çıkan düşer', () => {
  assert.deepEqual(plan([slot(2, '14:00')], saved()).change, { added: 0, dropped: 0, moved: 2 });
  assert.deepEqual(plan([slot(2, '10:00', '11:50', 'B205')], saved()).change, { added: 0, dropped: 0, moved: 2 });
  assert.deepEqual(plan([slot(2, '10:00'), slot(4, '10:00')], saved()).change, { added: 3, dropped: 0, moved: 0 }); // 17, 24, 31 Aralık
  assert.deepEqual(plan([slot(4, '10:00')], saved()).change, { added: 3, dropped: 2, moved: 0 });
});

test('önizleme: düşmüş ders başlamasına az kala programa dönerse yine açılır', () => {
  const now = T('2026-12-15 09:55');
  const es = [{ ...doc('2026-12-15 10:00', DUSTU), endAt: T('2026-12-15 11:50') }];
  assert.equal(coursePlan('d', [{ day: 2, start: '10:00', end: '11:50' }], { startDate: '2026-12-15', endDate: '2026-12-15' }, es, now).change.added, 1);
});
