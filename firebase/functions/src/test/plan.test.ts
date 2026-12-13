// planEvents ve buildRoster. Beklenen sayılar ve saatler Python'la bağımsız hesaplandı.
//   npm test (birim) · npm run test:emulator (Firestore)
import assert from 'node:assert/strict';
import { before, beforeEach, describe, it } from 'node:test';

import { initializeApp } from 'firebase-admin/app';
import { getFirestore, Timestamp, type Firestore } from 'firebase-admin/firestore';

import { buildRoster, expandSchedule, planCourse, planFieldsChanged, validSlots, type Term } from '../plan.js';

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

const host = process.env.FIRESTORE_EMULATOR_HOST;
const PROJECT = 'demo-plan';
const D = 'institutions/dpu';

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
});
