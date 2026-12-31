// summarize: durum sınıflandırması, devam özeti ve oturum kapatma.
//   npm test (birim) · npm run test:emulator (Firestore)
import assert from 'node:assert/strict';
import { before, beforeEach, describe, it, type TestContext } from 'node:test';

import { initializeApp } from 'firebase-admin/app';
import { CollectionReference, getFirestore, Query, Timestamp, type Firestore } from 'firebase-admin/firestore';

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
    // Oturumun listesi başladıktan sonra değişmez; sayılardaki liste eklenen öğrenciyi de sayar.
    assert.deepEqual((await ev('e1')).counts, { present: 2, late: 1, absent: 1, excused: 1, unlisted: 0, roster: 5 });
  });

  it('kapandıktan sonra gelen "Listede yok" kaydı öğrenciye boş özet açmaz', async () => {
    await closeDueEvents(db, NOW);
    await db.doc(`${D}/events/e1/attendance/s-yeni`).set({ ...at(4), listed: false, source: 'app' });
    assert.equal(await summarizeStudent(db, 'dpu', 'e1', 's-yeni'), null);
    assert.equal(await sum('s-yeni'), undefined);
    assert.equal((await ev('e1')).counts.unlisted, 2);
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
    assert.deepEqual([g1.status, g1.untaken, g1.counts.absent, g1.counts.roster], ['closed', true, 0, 4]);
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

  // ---------- aynı anda gelen kayıtlar ----------

  /** İlk uyan sorgu okunur okunmaz araya girer: okuma ile yazma arasına düşen değişiklik. */
  const between = (t: TestContext, hit: (q: Query) => boolean, fn: () => Promise<unknown>) => {
    const get = Query.prototype.get;
    let done = false;
    t.mock.method(Query.prototype, 'get', async function (this: Query) {
      const snap = await get.call(this);
      if (!done && hit(this)) {
        done = true;
        await fn();
      }
      return snap;
    });
  };
  const records = (q: Query) => q instanceof CollectionReference && q.id === 'attendance';
  const att = (id: string, sid: string) => db.doc(`${D}/events/${id}/attendance/${sid}`);
  const manual = (status: string) => ({ source: 'manual', status, listed: true });

  it('eski okuma yeni sayıları ezmez', async (t) => {
    await closeDueEvents(db, NOW);
    await att('e1', 's-zeynep').set(manual('excused'));
    between(t, records, async () => {
      await att('e1', 's-ali').update({ status: 'absent' });
      await summarizeStudent(db, 'dpu', 'e1', 's-ali');
    });
    await summarizeStudent(db, 'dpu', 'e1', 's-zeynep');
    assert.deepEqual((await ev('e1')).counts, { present: 0, late: 1, absent: 1, excused: 2, unlisted: 1, roster: 4 });
    assert.deepEqual([(await sum('s-ali'))!.absent, (await sum('s-zeynep'))!.excused], [1, 1]);
  });

  it('aynı öğrencinin iki düzeltmesinden sonuncusu özette kalır', async (t) => {
    await closeDueEvents(db, NOW);
    await att('e1', 's-ali').update({ status: 'late' });
    between(t, records, async () => {
      await att('e1', 's-ali').update({ status: 'excused' });
      await summarizeStudent(db, 'dpu', 'e1', 's-ali');
    });
    await summarizeStudent(db, 'dpu', 'e1', 's-ali');
    assert.deepEqual((await sum('s-ali'))!.sessions, { e1: 'excused' });
    assert.equal((await ev('e1')).counts.excused, 2);
  });

  it('kapanırken gelen makbuz: sayılar da özet de makbuzu görür', async (t) => {
    between(t, records, async () => {
      await att('e1', 's-zeynep').set({ ...at(8), source: 'app' });
      await summarizeStudent(db, 'dpu', 'e1', 's-zeynep');
    });
    assert.equal(await closeDueEvents(db, NOW), 1);
    assert.deepEqual((await sum('s-zeynep'))!.sessions, { e1: 'present' });
    assert.deepEqual((await sum('s-ali'))!.sessions, { e1: 'present' }); // ötekiler de yazıldı
    assert.deepEqual((await ev('e1')).counts, { present: 2, late: 1, absent: 0, excused: 1, unlisted: 1, roster: 4 });
  });

  it('kapatma sırasında iptal edilen ya da ileri alınan oturum kapanmaz', async (t) => {
    await db.doc(`${D}/events/e2`).set(event(START - 86_400_000));
    between(t, () => true, async () => {
      await db.doc(`${D}/events/e1`).update({ status: 'cancelled' });
      await db.doc(`${D}/events/e2`).update({ endAt: Timestamp.fromMillis(NOW + 86_400_000) });
    });
    assert.equal(await closeDueEvents(db, NOW), 0);
    assert.deepEqual([(await ev('e1')).status, (await ev('e2')).status], ['cancelled', 'planned']);
    assert.equal(await sum('s-ali'), undefined);
  });

  it('bu arada silinen ya da iptal edilen oturumun özeti yazılmaz', async (t) => {
    await closeDueEvents(db, NOW);
    await att('e1', 's-ali').update({ status: 'absent' });
    between(t, records, () => db.doc(`${D}/events/e1`).update({ status: 'cancelled' }));
    assert.equal(await summarizeStudent(db, 'dpu', 'e1', 's-ali'), null);
    assert.equal((await sum('s-ali'))!.present, 1);
    t.mock.restoreAll();
    await db.doc(`${D}/events/e1`).update({ status: 'closed' });
    between(t, records, () => db.doc(`${D}/events/e1`).delete());
    assert.equal(await summarizeStudent(db, 'dpu', 'e1', 's-ali'), null);
    assert.equal(await ev('e1'), undefined);
  });

  it('elle ilk kayıtlar aynı anda gelirse herkesin özeti doğru yazılır', async () => {
    await closeDueEvents(db, START + 7 * 86_400_000 + 3 * 3600_000); // e1 ve g1 (cihaz yok, kayıt yok)
    assert.equal((await ev('g1')).untaken, true);
    const marks = { 's-ali': 'present', 's-veli': 'late', 's-ayse': 'excused' };
    await Promise.all(
      Object.entries(marks).map(async ([sid, status]) => {
        await att('g1', sid).set(manual(status));
        await summarizeStudent(db, 'dpu', 'g1', sid);
      }),
    );
    for (const [sid, status] of Object.entries({ ...marks, 's-zeynep': 'absent' })) assert.equal((await sum(sid))!.sessions.g1, status, sid);
    const g1 = await ev('g1');
    assert.equal(g1.untaken, undefined);
    assert.deepEqual(g1.counts, { present: 1, late: 1, absent: 1, excused: 1, unlisted: 0, roster: 4 });
  });

  // ---------- yarıda kalan özet ----------

  /** hit(n) doğruysa n'inci işlem (1'den) hata verir. Kapatma ve özet yazma ayrı işlemlerdir. */
  const failing = (t: TestContext, hit: (n: number) => boolean) => {
    const run = db.runTransaction.bind(db);
    let n = 0;
    t.mock.method(db, 'runTransaction', (...a: Parameters<typeof run>) => (hit(++n) ? Promise.reject(new Error('deneme hatası')) : run(...a)));
    t.mock.method(console, 'error', () => {});
  };
  const whole = async () => assert.deepEqual(await Promise.all(['s-ali', 's-veli', 's-ayse', 's-zeynep'].map(async (s) => (await sum(s))?.sessions.e1)), ['present', 'late', 'excused', 'absent']);

  it('özeti yarıda kalan oturum kapalı kalır, bir sonraki çalışmada tamamlanır; ötekiler kapanır', async (t) => {
    await db.doc(`${D}/events/e0`).set(event(START - 86_400_000, { deviceIds: ['esp-7'] }));
    failing(t, (n) => n > 1 && n !== 3); // iki kapatma işlemi geçer, bütün özetler düşer
    assert.equal(await closeDueEvents(db, NOW), 2);
    for (const id of ['e0', 'e1']) assert.deepEqual([(await ev(id)).status, (await ev(id)).summaryDue], ['closed', true]);
    assert.equal(await sum('s-ali'), undefined);
    t.mock.restoreAll();
    assert.equal(await closeDueEvents(db, NOW + 10 * MIN), 0);
    await whole();
    assert.equal((await sum('s-ali'))!.sessions.e0, 'absent');
    for (const id of ['e0', 'e1']) assert.equal('summaryDue' in (await ev(id)), false);
  });

  it('geçici hatada özet aynı çalışmada tamamlanır; biten özetin işareti kalmaz', async (t) => {
    failing(t, (n) => n === 2);
    assert.equal(await closeDueEvents(db, NOW), 1);
    await whole();
    assert.equal('summaryDue' in (await ev('e1')), false);
    t.mock.restoreAll();
    await closeDueEvents(db, START + 7 * 86_400_000 + 3 * 3600_000); // g1: yoklama alınmadı
    assert.deepEqual([(await ev('g1')).untaken, 'summaryDue' in (await ev('g1'))], [true, false]);
  });

  it('özeti düşen alınmamış oturum "Gelmedi" göstermez; elle kaydı olan alınmamış sayılmaz', async (t) => {
    await att('g2', 's-ali').set(manual('present'));
    failing(t, () => false);
    t.mock.method(Query.prototype, 'count', () => assert.fail('özet sayılar yazılmadan düştü'));
    assert.equal(await closeDueEvents(db, START + 14 * 86_400_000 + 3 * 3600_000), 3);
    assert.deepEqual(await Promise.all(['e1', 'g1', 'g2'].map(async (id) => [(await ev(id)).status, (await ev(id)).untaken, (await ev(id)).counts])), [['closed', undefined, undefined], ['closed', true, undefined], ['closed', undefined, undefined]]);
    t.mock.restoreAll();
    await closeDueEvents(db, NOW);
    await whole();
    assert.deepEqual([(await ev('g1')).untaken, (await ev('g2')).counts.absent, (await sum('s-ali'))!.sessions], [true, 3, { e1: 'present', g2: 'present' }]);
  });

  it('kapanış alınmamış dersi özetlerken ilk elle kayıt gelirse sınıfın "Gelmedi"leri silinip kalmaz', async (t) => {
    const run = db.runTransaction.bind(db);
    let n = 0;
    t.mock.method(db, 'runTransaction', async (...a: Parameters<typeof run>) => {
      // Sıra: e1 kapanır, özetlenir; g1 kapanır; g1'in özeti (4.) beklerken ilk kayıt gelir ve tetikleyicisi biter.
      if (++n === 4) {
        await att('g1', 's-ali').set(manual('present'));
        await summarizeStudent(db, 'dpu', 'g1', 's-ali');
      }
      return run(...a);
    });
    await closeDueEvents(db, START + 7 * 86_400_000 + 3 * 3600_000);
    t.mock.restoreAll();
    await closeDueEvents(db, NOW);
    assert.deepEqual(await Promise.all(['s-ali', 's-veli', 's-ayse', 's-zeynep'].map(async (s) => (await sum(s))!.sessions.g1)), ['present', 'absent', 'absent', 'absent']);
    assert.deepEqual([(await ev('g1')).counts.absent, 'summaryDue' in (await ev('g1'))], [3, false]);
  });

  it('elle ilk kaydın özeti yarıda kalırsa listedeki herkes sonra tamamlanır; yeniden çağrılan tetikleyici eksik kalanı yazar', async (t) => {
    await closeDueEvents(db, START + 7 * 86_400_000 + 3 * 3600_000); // e1 ve g1
    await att('g1', 's-ali').set(manual('present'));
    await att('e1', 's-veli').update({ status: 'excused' });
    failing(t, () => true);
    await assert.rejects(summarizeStudent(db, 'dpu', 'g1', 's-ali'), /deneme/);
    await assert.rejects(summarizeStudent(db, 'dpu', 'e1', 's-veli'), /deneme/);
    t.mock.restoreAll();
    assert.deepEqual([(await ev('g1')).summaryDue, (await ev('e1')).summaryDue], [true, undefined]); // işaret sayılarla birlikte konur
    await closeDueEvents(db, NOW);
    assert.deepEqual([(await sum('s-ali'))!.sessions.g1, (await sum('s-zeynep'))!.sessions.g1], ['present', 'absent']);
    assert.equal(await summarizeStudent(db, 'dpu', 'e1', 's-veli'), 'excused');
    assert.deepEqual([(await sum('s-veli'))!.sessions.e1, (await ev('e1')).counts.excused], ['excused', 2]);
    // İlk kayıt geri alınmış gibi: oturum yine alınmamış sayılır, özetlerden çıkar.
    await att('g1', 's-ali').delete();
    failing(t, () => true);
    await assert.rejects(summarizeStudent(db, 'dpu', 'g1', 's-ali'), /deneme/);
    t.mock.restoreAll();
    await closeDueEvents(db, NOW);
    assert.deepEqual([(await sum('s-ali'))!.sessions, (await sum('s-zeynep'))!.sessions], [{ e1: 'present' }, { e1: 'absent' }]);
  });

  it('özet yazılırken oturuma başka yazım girdiyse işaret kalır; iptal edilmişse kalkar', async (t) => {
    const run = db.runTransaction.bind(db);
    let n = 0;
    t.mock.method(db, 'runTransaction', async (...a: Parameters<typeof run>) => {
      const r = await run(...a);
      if (++n === 2) await db.doc(`${D}/events/e1`).update({ summaryDue: true, note: 'x' });
      return r;
    });
    await closeDueEvents(db, NOW);
    assert.ok(n >= 3, `${n} işlem: ikinci geçiş özeti yeniden yazmalı`);
    assert.equal('summaryDue' in (await ev('e1')), false);
    t.mock.restoreAll();
    await db.doc(`${D}/events/iptal`).update({ summaryDue: true });
    await closeDueEvents(db, NOW);
    assert.deepEqual([(await ev('iptal')).status, 'summaryDue' in (await ev('iptal'))], ['cancelled', false]);
  });

  it('50 öğrencinin kaydı aynı anda gelir: sayılar ve özetler doğru', async () => {
    const sids = Array.from({ length: 50 }, (_, i) => `s-${i}`);
    await db.doc(`${D}/events/e1`).update({ roster: sids, deviceIds: ['esp-7'] });
    await closeDueEvents(db, NOW);
    await Promise.all(
      sids.map(async (sid, i) => {
        await att('e1', sid).set({ ...at(i % 2 ? 5 : 20), source: 'app' });
        await summarizeStudent(db, 'dpu', 'e1', sid);
      }),
    );
    const c = (await ev('e1')).counts;
    // s-veli, s-ayse ve s-ali artık listede değil ama kayıtları listed; s-can listede yok.
    assert.deepEqual([c.late, c.absent, c.roster], [26, 0, 53]);
    const sums = await Promise.all(sids.map(sum));
    assert.deepEqual(sums.map((s) => s!.sessions.e1), sids.map((_, i) => (i % 2 ? 'present' : 'late')));
  });
});
