// today, deviceTicket ve deviceLoaded'ı Firestore emulator'üne karşı dener.   npm run test:emulator
import assert from 'node:assert/strict';
import { createHmac, randomBytes } from 'node:crypto';
import { before, beforeEach, describe, it } from 'node:test';

import { initializeApp } from 'firebase-admin/app';
import { getFirestore, Timestamp, type Firestore } from 'firebase-admin/firestore';

import type { Caller } from '../checkin.js';
import { deviceLoadedCore, deviceTicketCore, loadProof, ticketTag, todayCore } from '../ticket.js';

const host = process.env.FIRESTORE_EMULATOR_HOST;
const PROJECT = 'demo-ticket';
const INST = 'dpu';
const D = `institutions/${INST}`;
const NOW = Date.UTC(2026, 11, 8, 6, 45); // 09:45 İstanbul
const KEY = randomBytes(32);
const at = (h: number, m = 0) => Timestamp.fromMillis(Date.UTC(2026, 11, 8, h - 3, m));

const who = (uid: string, token: Record<string, unknown>): Caller => ({ uid, token });
const hoca = who('u-hoca', { inst: INST, roles: ['instructor'] });
const baska = who('u-baska', { inst: INST, roles: ['instructor'] });
const bolum = who('u-bolum', { inst: INST, roles: ['dept_admin'], depts: ['bm'] });
const kurum = who('u-kurum', { inst: INST, roles: ['inst_admin'] });
const ali = who('u-ali', { inst: INST, roles: ['student'], sid: 's-ali' });
const veli = who('u-veli', { inst: INST, roles: ['student'], sid: 's-veli' });
const danisman = who('u-dan', { inst: INST, roles: ['advisor'] });

describe('bilet etiketi', () => {
  it('firmware ile aynı metni imzalar', () => {
    const t = { kv: 2, deviceId: 'esp-a1b2c3', eventId: 'bm305-2026-12-08', startAt: 1, endAt: 2, issuedAt: 3 };
    const want = createHmac('sha256', KEY).update('evt1|2|esp-a1b2c3|bm305-2026-12-08|1|2|3').digest('base64');
    assert.equal(ticketTag(KEY, t), want);
  });
});

describe('today ve deviceTicket (emulator)', { skip: !host && 'FIRESTORE_EMULATOR_HOST yok' }, () => {
  let db: Firestore;
  const rejects = (p: Promise<unknown>, reason: string) => assert.rejects(p, { reason });
  const today = (c: Caller | undefined, now = NOW) => todayCore(db, c, { inst: INST }, now);
  const ticket = (c: Caller | undefined, eventId: string, deviceNo: unknown = 7, now = NOW) => deviceTicketCore(db, c, { inst: INST, eventId, deviceNo }, now);
  const ids = (l: { id: string }[]) => l.map((e) => e.id);

  before(() => {
    initializeApp({ projectId: PROJECT });
    db = getFirestore();
  });

  beforeEach(async () => {
    await fetch(`http://${host}/emulator/v1/projects/${PROJECT}/databases/(default)/documents`, { method: 'DELETE' });
    const ev = (id: string, o: Record<string, unknown>) =>
      db.doc(`${D}/events/${id}`).set({ courseId: 'bm305', departmentId: 'bm', instructorUids: ['u-hoca'], roomId: 'B204', deviceIds: [], roster: ['s-ali'], openBeforeMin: 10, status: 'planned', ...o });
    await Promise.all([
      db.doc(`${D}/devices/esp-7`).set({ no: 7, ssid: 'burda-007', enabled: true }),
      db.doc(`${D}/devices/esp-8`).set({ no: 8, ssid: 'burda-008', enabled: true }),
      db.doc(`${D}/devices/esp-9`).set({ no: 9, ssid: 'burda-009', enabled: false }),
      db.doc(`${D}/deviceSecrets/esp-7`).set({ key: KEY.toString('base64'), version: 3 }),
      db.doc(`${D}/deviceSecrets/esp-9`).set({ key: KEY.toString('base64'), version: 1 }),
      db.doc(`${D}/network/current`).set({ aps: [{ deviceId: 'esp-7', no: 7, ssid: 'burda-007', psk: 'sifre-007' }] }),
      ev('sabah', { title: 'Nesnelerin İnterneti · 2026-12-08', code: 'BM 305', startAt: at(10), endAt: at(11, 50) }),
      ev('erken', { startAt: at(8), endAt: at(9, 30) }), // bitti
      ev('iptal', { startAt: at(13), endAt: at(14), status: 'cancelled' }),
      ev('baskasi', { startAt: at(15), endAt: at(16), instructorUids: ['u-baska'], departmentId: 'ee', roster: ['s-veli'] }),
      ev('yarin', { startAt: Timestamp.fromMillis(Date.UTC(2026, 11, 9, 7)), endAt: Timestamp.fromMillis(Date.UTC(2026, 11, 9, 8)) }),
    ]);
  });

  it('today: öğretmene yükleyebileceği, öğrenciye listesinde olduğu bugünkü bitmemiş dersleri verir', async () => {
    assert.deepEqual(await today(hoca).then((r) => [ids(r.teach), ids(r.attend)]), [['sabah'], []]);
    assert.deepEqual(await today(baska).then((r) => ids(r.teach)), ['baskasi']);
    assert.deepEqual(await today(bolum).then((r) => ids(r.teach)), ['sabah']);
    assert.deepEqual(await today(kurum).then((r) => ids(r.teach)), ['sabah', 'baskasi']);
    assert.deepEqual(await today(ali).then((r) => [ids(r.teach), ids(r.attend)]), [[], ['sabah']]);
    assert.deepEqual(await today(veli).then((r) => ids(r.attend)), ['baskasi']);
    const [e] = (await today(hoca)).teach;
    assert.deepEqual([e.title, e.openAt, e.devices], ['Nesnelerin İnterneti · 2026-12-08', at(9, 50).toMillis(), []]); // henüz cihaz yok
    assert.equal(e.code, 'BM 305');
    assert.equal((await today(baska)).teach[0].code, null); // eski oturumda alan yok
    await rejects(today(danisman), 'role');
    await rejects(today(undefined), 'auth');
  });

  it('today: deviceNo ile cihazın ağını verir (listede olmayan öğrenci için)', async () => {
    const r = await todayCore(db, veli, { inst: INST, deviceNo: 7 }, NOW);
    assert.deepEqual(r.device, { deviceId: 'esp-7', no: 7, ssid: 'burda-007', psk: 'sifre-007' });
    assert.equal((await todayCore(db, veli, { inst: INST, deviceNo: 42 }, NOW)).device, null);
    assert.equal((await todayCore(db, veli, { inst: INST, deviceNo: 9 }, NOW)).device, null); // devre dışı
    assert.equal((await today(veli)).device, undefined);
    await rejects(todayCore(db, veli, { inst: INST, deviceNo: 'yedi' }, NOW), 'format:deviceNo');
  });

  const loaded = (c: Caller | undefined, eventId: string, over: Record<string, unknown> = {}, now = NOW + 60_000) => {
    const p = { deviceId: 'esp-7', eventId, issuedAt: NOW };
    return deviceLoadedCore(db, c, { inst: INST, ...p, proof: loadProof(KEY, { kv: 3, ...p }), ...over }, now);
  };

  it('deviceTicket bilet verir ama oturuma yazmaz; cihaz onayıyla (deviceLoaded) eklenir, öğrenci ağı öğrenir', async () => {
    const r = await ticket(hoca, 'sabah', 7);
    assert.deepEqual(r.device, { deviceId: 'esp-7', no: 7, ssid: 'burda-007', psk: 'sifre-007' });
    assert.deepEqual(
      { ...r.ticket, tag: undefined },
      { v: 1, kv: 3, deviceId: 'esp-7', eventId: 'sabah', startAt: at(10).toMillis(), endAt: at(11, 50).toMillis(), issuedAt: NOW, tag: undefined },
    );
    assert.equal(r.ticket.tag, ticketTag(KEY, r.ticket));
    assert.deepEqual((await db.doc(`${D}/events/sabah`).get()).data()!.deviceIds, []); // bilet oturuma yazmaz
    assert.deepEqual((await today(ali)).attend[0].devices, []); // öğrencinin düğmesi hâlâ kapalı

    // Cihaz bileti kabul etti, onayı döndü; telefon internete dönünce onayı verir.
    assert.deepEqual(await loaded(hoca, 'sabah'), { deviceIds: ['esp-7'] });
    const ev = (await db.doc(`${D}/events/sabah`).get()).data()!;
    assert.deepEqual([ev.deviceIds, ev.devicesLoadedBy], [['esp-7'], 'u-hoca']);
    assert.deepEqual((await today(ali)).attend[0].devices, [{ deviceId: 'esp-7', no: 7, ssid: 'burda-007', psk: 'sifre-007' }]);
    assert.deepEqual(await loaded(hoca, 'sabah'), { deviceIds: ['esp-7'] }); // iki kez eklemez
    // Silinen cihaz uygulamaya gitmez.
    await db.doc(`${D}/devices/esp-7`).delete(); // ağ listesinde kalmış olsa da
    assert.deepEqual((await today(ali)).attend[0].devices, []);
    await db.doc(`${D}/network/current`).set({ aps: [] });
    assert.deepEqual((await today(ali)).attend[0].devices, []);
  });

  it('deviceLoaded: sahte ya da başka oturumun onayını, eskisini, yetkisizi reddeder', async () => {
    await rejects(loaded(hoca, 'sabah', { proof: Buffer.alloc(32).toString('base64') }), 'proof');
    await rejects(loaded(hoca, 'sabah', { eventId: 'baskasi' }), 'role'); // başkasının dersi
    await rejects(loaded(kurum, 'sabah', { eventId: 'baskasi' }), 'proof'); // onay başka oturumun
    await rejects(loaded(hoca, 'sabah', {}, at(11, 51).toMillis()), 'ended');
    await rejects(loaded(hoca, 'sabah', { issuedAt: NOW - 25 * 3600_000 }), 'expired');
    await rejects(loaded(hoca, 'erken'), 'ended');
    await rejects(loaded(ali, 'sabah'), 'role');
    await rejects(loaded(undefined, 'sabah'), 'auth');
    assert.deepEqual((await db.doc(`${D}/events/sabah`).get()).data()!.deviceIds, []);
  });

  it('deviceTicket: cihaz bitmemiş başka oturumu tutuyorsa onay ister; açılmamış oturumdan cihazı çıkarır', async () => {
    const base = { courseId: 'bm303', departmentId: 'bm', instructorUids: ['u-hoca'], roster: ['s-veli'], openBeforeMin: 10, status: 'planned' };
    await Promise.all([
      db.doc(`${D}/events/suren`).set({ ...base, title: 'Ağlar', startAt: at(9, 30), endAt: at(10, 30), deviceIds: [] }), // açık
      db.doc(`${D}/events/sonra`).set({ ...base, startAt: at(14), endAt: at(15), deviceIds: [] }), // henüz açılmadı
    ]);
    const busy = (eventId: string, title: string | null, start: Timestamp, end: Timestamp, open: boolean) =>
      (e: { reason?: string; extra?: Record<string, unknown> }) => {
        assert.equal(e.reason, 'busy');
        assert.deepEqual(e.extra, { eventId, title, startAt: start.toMillis(), endAt: end.toMillis(), open });
        return true;
      };
    const dev = async (id: string) => (await db.doc(`${D}/events/${id}`).get()).data()!.deviceIds;
    const loadAt = (eventId: string, issuedAt: number) => {
      const p = { deviceId: 'esp-7', eventId, issuedAt };
      return deviceLoadedCore(db, hoca, { inst: INST, ...p, proof: loadProof(KEY, { kv: 3, ...p }) }, NOW + 60_000);
    };

    await loadAt('sonra', NOW - 120_000); // öğleden sonranın dersi sabah yüklenmiş
    await assert.rejects(ticket(hoca, 'suren', 7), busy('sonra', null, at(14), at(15), false));
    await deviceTicketCore(db, hoca, { inst: INST, eventId: 'suren', deviceNo: 7, force: true }, NOW);
    await loadAt('suren', NOW - 60_000);
    assert.deepEqual([await dev('suren'), await dev('sonra')], [['esp-7'], []]); // açılmamış oturumdan çıktı

    await assert.rejects(ticket(hoca, 'sabah', 7), busy('suren', 'Ağlar', at(9, 30), at(10, 30), true));
    await loaded(hoca, 'sabah'); // onaylandı, yüklendi
    assert.deepEqual([await dev('sabah'), await dev('suren')], [['esp-7'], ['esp-7']]); // açılmış oturumda kalır
    assert.ok(await ticket(hoca, 'sabah', 7)); // kendi oturumunu yeniden yüklemek onay istemez
    await loadAt('suren', NOW - 60_000); // geç gelen eski onay cihazın oturumunu geri almaz
    assert.equal((await db.doc(`${D}/devices/esp-7`).get()).data()!.eventId, 'sabah');
    assert.ok(await ticket(hoca, 'sonra', 7, at(11, 51).toMillis())); // cihazdaki ders bitince onay istemez

    // Programdan düşen oturum cihazını korur (geri açılabilir); cihaz başka derse yüklenince ondan da çıkar.
    await db.doc(`${D}/events/sabah`).update({ status: 'cancelled', cancelReason: 'schedule', openBeforeMin: 120 }); // yoklaması açılmışken
    assert.ok(await ticket(hoca, 'sonra', 7)); // iptal ders için onay istemez
    await loadAt('sonra', NOW + 30_000);
    assert.deepEqual([await dev('sonra'), await dev('sabah')], [['esp-7'], []]);
  });

  it('deviceTicket: yanlış numarayı, anahtarsız ve devre dışı cihazı, başkasının dersini, biteni reddeder', async () => {
    await rejects(ticket(hoca, 'sabah', 42), 'device-no');
    await rejects(ticket(hoca, 'sabah', 8), 'key'); // kurulmamış (anahtarı yok)
    await rejects(ticket(hoca, 'sabah', 9), 'device'); // devre dışı
    await rejects(ticket(hoca, 'sabah', 0), 'format:deviceNo');
    await rejects(ticket(hoca, 'sabah', '7'), 'format:deviceNo');
    await rejects(ticket(baska, 'sabah'), 'role');
    await rejects(ticket(hoca, 'erken'), 'ended');
    await rejects(ticket(hoca, 'iptal'), 'ended');
    await rejects(ticket(hoca, 'yok'), 'event');
    await rejects(ticket(ali, 'sabah'), 'role');
    await rejects(ticket(undefined, 'sabah'), 'auth');
    assert.deepEqual((await db.doc(`${D}/events/sabah`).get()).data()!.deviceIds, []); // reddedilen istek cihaz eklemez
  });
});
