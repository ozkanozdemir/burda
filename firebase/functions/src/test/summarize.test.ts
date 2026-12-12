// summarize: durum sınıflandırması, devam özeti ve oturum kapatma.
//   npm test (birim) · npm run test:emulator (Firestore)
import assert from 'node:assert/strict';
import { before, beforeEach, describe, it } from 'node:test';

import { initializeApp } from 'firebase-admin/app';
import { getFirestore, Timestamp, type Firestore } from 'firebase-admin/firestore';

import { classify, closeDueEvents, summarizeStudent, summaryFrom } from '../summarize.js';

const START = Date.UTC(2026, 11, 8, 7, 0); // 10:00 İstanbul
const MIN = 60_000;
const at = (min: number) => ({ deviceTime: Timestamp.fromMillis(START + min * MIN), listed: true });
const EVENT = { startAt: Timestamp.fromMillis(START), lateAfterMin: 15 };

describe('classify', () => {
  it('saatten burda ve geç; elle durum saatin önüne geçer', () => {
    assert.equal(classify(at(5), EVENT, true), 'present');
    assert.equal(classify(at(15), EVENT, true), 'present'); // sınırda burda
    assert.equal(classify(at(16), EVENT, true), 'late');
    assert.equal(classify({ ...at(40), status: 'excused' }, EVENT, true), 'excused');
    assert.equal(classify({ ...at(5), status: 'absent' }, EVENT, true), 'absent');
  });

  it('listede olup kaydı olmayan gelmedi; listede olmayan özete girmez', () => {
    assert.equal(classify(undefined, EVENT, true), 'absent');
    assert.equal(classify(undefined, EVENT, false), null);
    assert.equal(classify({ ...at(5), listed: false }, EVENT, false), null);
    assert.equal(classify(at(5), EVENT, false), 'present'); // "Derse ekle" listed: true yaptı
  });
});

describe('summaryFrom', () => {
  it('oran mazeretlileri dışarıda bırakır; hak 14 × %30 = 4', () => {
    const s = summaryFrom({ e1: 'present', e2: 'late', e3: 'absent', e4: 'excused' }, 14, 30);
    assert.deepEqual(s, { present: 1, late: 1, absent: 1, excused: 1, held: 4, planned: 14, rate: 0.667, limit: 4, absencesLeft: 3 });
    assert.equal(summaryFrom({ e1: 'excused' }, 14, 30).rate, null);
  });
});

const host = process.env.FIRESTORE_EMULATOR_HOST;
const PROJECT = 'demo-summary';
const D = 'institutions/dpu';

describe('summarize (emulator)', { skip: !host && 'FIRESTORE_EMULATOR_HOST yok' }, () => {
  let db: Firestore;
  const NOW = START + 3 * 3600_000; // oturum 11:50'de bitti, şimdi 13:00
  const sum = (sid: string) => db.doc(`${D}/students/${sid}/courses/bm305`).get().then((s) => s.data());
  const ev = (id: string) => db.doc(`${D}/events/${id}`).get().then((s) => s.data()!);
  const event = (startAt: number, extra: Record<string, unknown> = {}) => ({
    courseId: 'bm305',
    termId: '2026-guz',
    roster: ['s-ali', 's-veli', 's-ayse', 's-zeynep'],
    startAt: Timestamp.fromMillis(startAt),
    endAt: Timestamp.fromMillis(startAt + 110 * MIN),
    lateAfterMin: 15,
    status: 'planned',
    ...extra,
  });

  before(() => {
    initializeApp({ projectId: PROJECT });
    db = getFirestore();
  });

  beforeEach(async () => {
    await fetch(`http://${host}/emulator/v1/projects/${PROJECT}/databases/(default)/documents`, { method: 'DELETE' });
    const writes = [
      db.doc(D).set({ name: 'DPÜ', absenceLimitPct: 30 }),
      db.doc(`${D}/events/e1`).set(event(START)),
      db.doc(`${D}/events/e1/attendance/s-ali`).set({ ...at(5), source: 'app' }),
      db.doc(`${D}/events/e1/attendance/s-veli`).set({ ...at(20), source: 'app' }),
      db.doc(`${D}/events/e1/attendance/s-ayse`).set({ source: 'manual', status: 'excused', listed: true }),
      db.doc(`${D}/events/e1/attendance/s-can`).set({ ...at(3), listed: false, source: 'app' }),
      db.doc(`${D}/events/iptal`).set(event(START - 7 * 86_400_000, { status: 'cancelled' })),
    ];
    // Dönemin kalan 13 oturumu (gelecekte): planlanan toplam 14.
    for (let w = 1; w <= 13; w++) writes.push(db.doc(`${D}/events/g${w}`).set(event(START + w * 7 * 86_400_000)));
    await Promise.all(writes);
  });

  it('bitişi geçmiş oturumu kapatır, sayıları ve özetleri yazar', async () => {
    assert.equal(await closeDueEvents(db, NOW), 1); // gelecekteki ve iptal edilmiş olanlar kapanmaz
    const e1 = await ev('e1');
    assert.equal(e1.status, 'closed');
    assert.deepEqual(e1.counts, { present: 1, late: 1, absent: 1, excused: 1, unlisted: 1, roster: 4 });
    assert.equal((await ev('g1')).status, 'planned');
    assert.equal((await ev('iptal')).status, 'cancelled');

    const ali = (await sum('s-ali'))!;
    assert.deepEqual([ali.present, ali.held, ali.planned, ali.rate, ali.limit, ali.absencesLeft], [1, 1, 14, 1, 4, 4]);
    assert.deepEqual(ali.sessions, { e1: 'present' });
    assert.equal((await sum('s-veli'))!.late, 1);
    const zeynep = (await sum('s-zeynep'))!;
    assert.deepEqual([zeynep.absent, zeynep.rate, zeynep.absencesLeft], [1, 0, 3]);
    assert.equal((await sum('s-ayse'))!.rate, null); // yalnızca mazeretli
    assert.equal(await sum('s-can'), undefined); // listede yok
  });

  it('kapandıktan sonraki düzeltme yalnızca o öğrenciyi ve sayıları günceller', async () => {
    await closeDueEvents(db, NOW);
    await db.doc(`${D}/events/e1/attendance/s-zeynep`).set({ source: 'manual', status: 'excused', listed: true });
    assert.equal(await summarizeStudent(db, 'dpu', 'e1', 's-zeynep'), 'excused');
    assert.deepEqual([(await sum('s-zeynep'))!.absent, (await sum('s-zeynep'))!.absencesLeft], [0, 4]);
    assert.deepEqual((await ev('e1')).counts, { present: 1, late: 1, absent: 0, excused: 2, unlisted: 1, roster: 4 });
  });

  it('"Derse ekle" ile listeye alınan öğrenci özete girer', async () => {
    await closeDueEvents(db, NOW);
    await db.doc(`${D}/events/e1/attendance/s-can`).update({ listed: true });
    assert.equal(await summarizeStudent(db, 'dpu', 'e1', 's-can'), 'present');
    assert.equal((await sum('s-can'))!.present, 1);
    assert.equal((await ev('e1')).counts.unlisted, 0);
  });

  it('oturumlar birikir: ikinci oturumda gelmeyen öğrencinin oranı düşer', async () => {
    await closeDueEvents(db, NOW);
    await db.doc(`${D}/events/g1/attendance/s-veli`).set({ ...at(7 * 24 * 60 + 2), source: 'app' });
    await closeDueEvents(db, START + 7 * 86_400_000 + 3 * 3600_000);
    const ali = (await sum('s-ali'))!;
    assert.deepEqual(ali.sessions, { e1: 'present', g1: 'absent' });
    assert.deepEqual([ali.held, ali.rate, ali.absencesLeft], [2, 0.5, 3]);
    assert.deepEqual((await sum('s-veli'))!.sessions, { e1: 'late', g1: 'present' });
  });

  it('cihaza yüklenmemiş, kaydı olmayan oturum kimseyi "Gelmedi" yapmaz; elle ilk kayıtla alınmış sayılır', async () => {
    await closeDueEvents(db, NOW);
    const week2 = START + 7 * 86_400_000 + 3 * 3600_000;
    await closeDueEvents(db, week2); // g1: cihaz yok, kayıt yok
    const g1 = await ev('g1');
    assert.deepEqual([g1.status, g1.untaken, g1.counts.absent], ['closed', true, 0]);
    assert.deepEqual([(await sum('s-ali'))!.sessions, (await sum('s-ali'))!.held], [{ e1: 'present' }, 1]);

    // Öğretmen yoklamayı elle aldı: kaydı olmayanlar artık "Gelmedi".
    await db.doc(`${D}/events/g1/attendance/s-ali`).set({ source: 'manual', status: 'present', listed: true });
    assert.equal(await summarizeStudent(db, 'dpu', 'g1', 's-ali'), 'present');
    assert.equal((await ev('g1')).untaken, undefined);
    assert.deepEqual((await sum('s-ali'))!.sessions, { e1: 'present', g1: 'present' });
    assert.deepEqual((await sum('s-zeynep'))!.sessions, { e1: 'absent', g1: 'absent' });

    // Cihaz yüklenmiş ama kimse gelmemişse herkes "Gelmedi".
    await db.doc(`${D}/events/g2`).update({ deviceIds: ['esp-7'] });
    await closeDueEvents(db, week2 + 7 * 86_400_000);
    assert.equal((await ev('g2')).counts.absent, 4);
  });

  it('açık oturumda kayıt özeti değiştirmez', async () => {
    await db.doc(`${D}/events/g1/attendance/s-ali`).set({ ...at(5), source: 'app' });
    assert.equal(await summarizeStudent(db, 'dpu', 'g1', 's-ali'), null);
    assert.equal(await sum('s-ali'), undefined);
  });
});
