// editEvent: oturumu taşıma, iptal ve telafi. Emulator yoksa atlanır:
//   npm run test:emulator
import assert from 'node:assert/strict';
import { before, beforeEach, describe, it } from 'node:test';

import { initializeApp } from 'firebase-admin/app';
import { getFirestore, Timestamp, type Firestore } from 'firebase-admin/firestore';

import type { Caller } from '../checkin.js';
import { editEventCore } from '../schedule.js';

const host = process.env.FIRESTORE_EMULATOR_HOST;
const PROJECT = 'demo-schedule';
const D = 'institutions/dpu';
const NOW = Date.parse('2026-12-14T09:00:00+03:00'); // Pazartesi
const at = (iso: string) => Timestamp.fromMillis(Date.parse(iso));

const murat: Caller = { uid: 'u-murat', token: { inst: 'dpu', roles: ['instructor'] } };
const kemal: Caller = { uid: 'u-kemal', token: { inst: 'dpu', roles: ['instructor'] } };
const bolum = (dept: string): Caller => ({ uid: 'u-bolum', token: { inst: 'dpu', roles: ['dept_admin'], depts: [dept] } });

describe('editEvent (emulator)', { skip: !host && 'FIRESTORE_EMULATOR_HOST yok' }, () => {
  let db: Firestore;
  const call = (c: Caller | undefined, data: Record<string, unknown>, now = NOW) => editEventCore(db, c, { inst: 'dpu', ...data }, now);
  const rejects = (p: Promise<unknown>, reason: string) => assert.rejects(p, { reason });
  const ev = async (id: string) => (await db.doc(`${D}/events/${id}`).get()).data()!;

  before(() => {
    initializeApp({ projectId: PROJECT });
    db = getFirestore();
  });

  beforeEach(async () => {
    await fetch(`http://${host}/emulator/v1/projects/${PROJECT}/databases/(default)/documents`, { method: 'DELETE' });
    const event = (start: string, end: string, extra: Record<string, unknown> = {}) => ({
      courseId: 'bm305',
      departmentId: 'bm',
      instructorUids: ['u-murat'],
      roomId: 'B204',
      deviceIds: ['burda-007'],
      startAt: at(start),
      endAt: at(end),
      kind: 'regular',
      openBeforeMin: 10,
      roster: ['s-ali'],
      status: 'planned',
      ...extra,
    });
    await Promise.all([
      db.doc(D).set({ name: 'DPÜ', defaults: { openBeforeMin: 10, lateAfterMin: 15 } }),
      db.doc(`${D}/rooms/B204`).set({ code: 'B204' }),
      db.doc(`${D}/rooms/A201`).set({ code: 'A201' }),
      db.doc(`${D}/courses/bm305`).set({ code: 'BM305', name: 'Nesnelerin İnterneti', termId: '2026-guz', roomId: 'B204', departmentId: 'bm', instructorUids: ['u-murat'] }),
      db.doc(`${D}/courses/bm305/enrollments/s-ali`).set({ instId: 'dpu', studentId: 's-ali', status: 'active' }),
      db.doc(`${D}/courses/bm305/enrollments/s-veli`).set({ instId: 'dpu', studentId: 's-veli', status: 'active' }),
      db.doc(`${D}/courses/bm305/enrollments/s-eski`).set({ instId: 'dpu', studentId: 's-eski', status: 'dropped' }),
      db.doc(`${D}/events/sali`).set(event('2026-12-15T10:00:00+03:00', '2026-12-15T11:50:00+03:00')),
      db.doc(`${D}/events/simdi`).set(event('2026-12-14T09:05:00+03:00', '2026-12-14T10:50:00+03:00', { status: 'open' })),
    ]);
  });

  it('planlı oturumu taşır, cihaz listesini boşaltır, planEvents dokunmasın diye işaretler', async () => {
    await call(murat, { action: 'move', eventId: 'sali', date: '2026-12-17', start: '13:00', end: '14:50', roomId: 'A201' });
    const e = await ev('sali');
    assert.equal(e.startAt.toMillis(), Date.parse('2026-12-17T13:00:00+03:00'));
    assert.equal(e.endAt.toMillis(), Date.parse('2026-12-17T14:50:00+03:00'));
    assert.deepEqual([e.roomId, e.roomOverride, e.edited, e.deviceIds, e.title], ['A201', true, true, [], 'Nesnelerin İnterneti · 2026-12-17']);
  });

  it('yoklaması açılmış oturumu taşımaz; geçmişe, ters saate ve olmayan sınıfa taşımaz', async () => {
    await rejects(call(murat, { action: 'move', eventId: 'simdi', date: '2026-12-17', start: '13:00', end: '14:50' }), 'started');
    await rejects(call(murat, { action: 'move', eventId: 'sali', date: '2026-12-13', start: '13:00', end: '14:50' }), 'past');
    await rejects(call(murat, { action: 'move', eventId: 'sali', date: '2026-12-17', start: '15:00', end: '14:50' }), 'range');
    await rejects(call(murat, { action: 'move', eventId: 'sali', date: '2026-12-17', start: '13:00', end: '14:50', roomId: 'Z999' }), 'room');
  });

  it('iptal eder ve aynı listeyle telafi açar', async () => {
    const r = await call(murat, { action: 'cancel', eventId: 'sali', reason: 'Bölüm toplantısı', makeup: { date: '2026-12-18', start: '15:00', end: '16:50' } });
    assert.deepEqual(r, { eventId: 'sali', makeupId: 'bm305-telafi-2026-12-18-1500' });
    const e = await ev('sali');
    assert.deepEqual([e.status, e.cancelReason, e.deviceIds, e.makeupId], ['cancelled', 'Bölüm toplantısı', [], r.makeupId]);
    const m = await ev(r.makeupId!);
    assert.deepEqual([m.kind, m.status, m.roomId, m.roomOverride, m.makeupFor, m.roster], ['makeup', 'planned', 'B204', false, 'sali', ['s-ali', 's-veli']]);
    assert.deepEqual([m.openBeforeMin, m.lateAfterMin, m.instructorUids, m.departmentId, m.termId], [10, 15, ['u-murat'], 'bm', '2026-guz']);
    assert.equal(m.startAt.toMillis(), Date.parse('2026-12-18T15:00:00+03:00'));
  });

  it('kaydı olan oturumu iptal etmez, telafiyi de açmaz', async () => {
    await db.doc(`${D}/events/simdi/attendance/s-ali`).set({ source: 'app' });
    await rejects(call(murat, { action: 'cancel', eventId: 'simdi', reason: 'x', makeup: { date: '2026-12-18', start: '15:00', end: '16:50' } }), 'taken');
    assert.equal((await ev('simdi')).status, 'open');
    assert.equal((await db.doc(`${D}/events/bm305-telafi-2026-12-18-1500`).get()).exists, false);
    // Kaydı yoksa açık oturum iptal edilebilir.
    await db.doc(`${D}/events/simdi/attendance/s-ali`).delete();
    await call(murat, { action: 'cancel', eventId: 'simdi', reason: 'Öğretmen izinli' });
    assert.equal((await ev('simdi')).status, 'cancelled');
    await rejects(call(murat, { action: 'cancel', eventId: 'simdi', reason: 'tekrar' }), 'closed');
  });

  it('ek oturum açar; aynı saate ikincisini (çakışma) açmaz', async () => {
    const r = await call(murat, { action: 'add', courseId: 'bm305', date: '2026-12-19', start: '10:00', end: '11:50', roomId: 'A201' });
    assert.equal(r.eventId, 'bm305-telafi-2026-12-19-1000');
    assert.deepEqual([(await ev(r.eventId!)).roomOverride, (await ev(r.eventId!)).kind], [true, 'makeup']);
    await rejects(call(murat, { action: 'add', courseId: 'bm305', date: '2026-12-19', start: '10:00', end: '11:50' }), 'overlap');
  });

  it('dersin başka bir oturumuyla çakışan saate taşımaz, telafi açmaz', async () => {
    await rejects(call(murat, { action: 'add', courseId: 'bm305', date: '2026-12-15', start: '11:00', end: '12:00' }), 'overlap');
    await rejects(call(murat, { action: 'cancel', eventId: 'simdi', reason: 'x', makeup: { date: '2026-12-15', start: '09:00', end: '10:30' } }), 'overlap');
    await rejects(call(murat, { action: 'move', eventId: 'sali', date: '2026-12-14', start: '10:00', end: '11:00' }), 'overlap');
    // İptal edilen oturumun kendi saatine telafi açılabilir; oturum kendi saatinin üstüne taşınabilir.
    await call(murat, { action: 'cancel', eventId: 'sali', reason: 'Bina boşaltıldı', makeup: { date: '2026-12-15', start: '10:30', end: '11:50' } });
    await db.doc(`${D}/events/sali2`).set({ ...(await ev('simdi')), status: 'planned', startAt: at('2026-12-22T10:00:00+03:00'), endAt: at('2026-12-22T11:50:00+03:00') });
    await call(murat, { action: 'move', eventId: 'sali2', date: '2026-12-22', start: '10:30', end: '12:00' });
  });

  it('dersin öğretmeni ya da bölümün yöneticisi olmayanı reddeder', async () => {
    await rejects(call(kemal, { action: 'move', eventId: 'sali', date: '2026-12-17', start: '13:00', end: '14:50' }), 'role');
    await rejects(call(bolum('ee'), { action: 'add', courseId: 'bm305', date: '2026-12-19', start: '10:00', end: '11:50' }), 'role');
    await rejects(call({ uid: 'u-murat', token: { inst: 'baska', roles: ['instructor'] } }, { action: 'cancel', eventId: 'sali', reason: 'x' }), 'role');
    await rejects(call(undefined, { action: 'cancel', eventId: 'sali', reason: 'x' }), 'auth');
    assert.ok(await call(bolum('bm'), { action: 'cancel', eventId: 'sali', reason: 'Resmi tatil' }));
  });

  it('bozuk istekleri reddeder', async () => {
    await rejects(call(murat, { action: 'sil', eventId: 'sali' }), 'format:action');
    await rejects(call(murat, { action: 'cancel', eventId: 'sali', reason: '' }), 'format:reason');
    await rejects(call(murat, { action: 'move', eventId: 'yok', date: '2026-12-17', start: '13:00', end: '14:50' }), 'event');
    await rejects(call(murat, { action: 'add', courseId: 'bm305', date: '17.12.2026', start: '13:00', end: '14:50' }), 'format:date');
  });

  it('iptal edilmiş ya da başka saate taşınmış telafinin saatine yeni telafi açılır', async () => {
    const t = { action: 'add', courseId: 'bm305', date: '2026-12-19', start: '10:00', end: '11:50' };
    const id = 'bm305-telafi-2026-12-19-1000';
    assert.equal((await call(murat, t)).eventId, id);
    await call(murat, { action: 'cancel', eventId: id, reason: 'Vazgeçildi' });
    assert.equal((await call(murat, t)).eventId, `${id}-2`);
    await call(murat, { action: 'move', eventId: `${id}-2`, date: '2026-12-20', start: '10:00', end: '11:50' });
    const r = await call(murat, { action: 'cancel', eventId: 'sali', reason: 'x', makeup: { date: '2026-12-19', start: '10:00', end: '11:50' } });
    assert.equal(r.makeupId, `${id}-3`);
    assert.deepEqual([(await ev(id)).status, (await ev(`${id}-2`)).status, (await ev(`${id}-3`)).makeupFor], ['cancelled', 'planned', 'sali']);
    await rejects(call(murat, t), 'overlap');
  });

  it('dersin kodunu telafiye yazar', async () => {
    const r = await call(murat, { action: 'add', courseId: 'bm305', date: '2026-12-19', start: '10:00', end: '11:50' });
    assert.equal((await ev(r.eventId!)).code, 'BM305');
  });

  it('aynı anda çakışan iki istekten biri overlap alır', async () => {
    const reasons = (rs: PromiseSettledResult<unknown>[]) => rs.map((r) => (r.status === 'fulfilled' ? 'ok' : ((r.reason as { reason?: string }).reason ?? String(r.reason)))).sort();
    const add = { action: 'add', courseId: 'bm305', date: '2026-12-20', start: '10:00', end: '11:50' };
    assert.deepEqual(reasons(await Promise.allSettled([call(murat, add), call(bolum('bm'), add)])), ['ok', 'overlap']);
    // Saatleri kaymış iki istek: kimlikler farklı, çakışma yalnızca işlemdeki denetimden görülür.
    const next = { ...add, date: '2026-12-21' };
    assert.deepEqual(reasons(await Promise.allSettled([call(murat, next), call(bolum('bm'), { ...next, start: '11:00' })])), ['ok', 'overlap']);
    await db.doc(`${D}/events/carsamba`).set({ ...(await ev('sali')), startAt: at('2026-12-16T10:00:00+03:00'), endAt: at('2026-12-16T11:50:00+03:00') });
    const w = { action: 'move', date: '2026-12-22', start: '12:00', end: '13:00' };
    assert.deepEqual(reasons(await Promise.allSettled([call(murat, { ...w, eventId: 'sali' }), call(murat, { ...w, eventId: 'carsamba' })])), ['ok', 'overlap']);
  });

  it('aynı anda iki iptalden biri closed alır, tek telafi açılır', async () => {
    const c = (start: string, end: string) => call(murat, { action: 'cancel', eventId: 'sali', reason: 'x', makeup: { date: '2026-12-18', start, end } });
    const rs = await Promise.allSettled([c('09:00', '10:00'), c('15:00', '16:00')]);
    assert.deepEqual(rs.map((r) => (r.status === 'fulfilled' ? 'ok' : r.reason.reason)).sort(), ['closed', 'ok']);
    const made = await db.collection(`${D}/events`).where('kind', '==', 'makeup').get();
    assert.deepEqual(made.docs.map((x) => x.id), [(await ev('sali')).makeupId]);
  });
});
