// submitCheckinCore'u Firestore emulator'üne karşı dener. Emulator yoksa atlanır:
//   npm run test:emulator
import assert from 'node:assert/strict';
import { generateKeyPairSync, randomBytes, sign, type KeyObject } from 'node:crypto';
import { before, beforeEach, describe, it } from 'node:test';

import { initializeApp } from 'firebase-admin/app';
import { FieldValue, getFirestore, Timestamp, type Firestore } from 'firebase-admin/firestore';

import { submitCheckinCore, type Caller } from '../checkin.js';
import { expectedTag, phoneKeyId, signedText, type Receipt } from '../receipt.js';

const host = process.env.FIRESTORE_EMULATOR_HOST;
const PROJECT = 'demo-checkin'; // demo-burda geliştirme emulator'ünün verisi, testler silmesin
const INST = 'dpu';
const NOW = Date.UTC(2026, 11, 8, 7, 3); // 10:03 İstanbul
const DEVICE_KEY = randomBytes(32);

interface TestPhone {
  priv: KeyObject;
  point: Buffer;
  keyId: string;
}

function newPhone(): TestPhone {
  const { privateKey, publicKey } = generateKeyPairSync('ec', { namedCurve: 'prime256v1' });
  const j = publicKey.export({ format: 'jwk' });
  const point = Buffer.concat([Buffer.from([4]), Buffer.from(j.x!, 'base64url'), Buffer.from(j.y!, 'base64url')]);
  return { priv: privateKey, point, keyId: phoneKeyId(point) };
}

// Cihazın ve telefonun yaptığını taklit eder: telefon imzalar, cihaz etiketler.
function receipt(phone: TestPhone, over: Partial<Receipt> = {}, deviceKey = DEVICE_KEY): Receipt {
  const base = {
    v: 1 as const,
    kv: 1,
    deviceId: 'burda-B204',
    eventId: 'bm305-2026-12-08',
    nonce: randomBytes(16).toString('hex'),
    deviceTime: NOW - 60_000,
    timeSource: 'manual' as const,
    phoneKeyId: phone.keyId,
    ...over,
  };
  const phoneSig = over.phoneSig ?? sign('sha256', Buffer.from(signedText(base)), { key: phone.priv, dsaEncoding: 'der' }).toString('base64');
  const r = { ...base, phoneSig };
  return { ...r, tag: over.tag ?? expectedTag(deviceKey, r) };
}

const student = (sid: string): Caller => ({ uid: `u-${sid}`, token: { inst: INST, sid, roles: ['student'] } });

describe('submitCheckin (emulator)', { skip: !host && 'FIRESTORE_EMULATOR_HOST yok' }, () => {
  let db: Firestore;
  const ali = newPhone();
  const ayse = newPhone();
  const call = (caller: Caller | undefined, r: unknown, now = NOW) => submitCheckinCore(db, caller, { receipt: r }, now);
  const rejects = (p: Promise<unknown>, reason: string) => assert.rejects(p, { reason });

  before(() => {
    initializeApp({ projectId: PROJECT });
    db = getFirestore();
  });

  beforeEach(async () => {
    await fetch(`http://${host}/emulator/v1/projects/${PROJECT}/databases/(default)/documents`, { method: 'DELETE' });
    const inst = db.doc(`institutions/${INST}`);
    await Promise.all([
      inst.collection('devices').doc('burda-B204').set({ name: 'burda-B204', roomId: 'B204', enabled: true, keyVersion: 1 }),
      inst.collection('devices').doc('burda-A201').set({ name: 'burda-A201', roomId: 'A201', enabled: true, keyVersion: 1 }),
      inst.collection('deviceSecrets').doc('burda-B204').set({ key: DEVICE_KEY.toString('base64'), version: 1 }),
      inst.collection('deviceSecrets').doc('burda-A201').set({ key: DEVICE_KEY.toString('base64'), version: 1 }),
      inst.collection('events').doc('bm305-2026-12-08').set({
        courseId: 'bm305',
        roomId: 'B204',
        deviceIds: ['burda-B204'],
        startAt: Timestamp.fromMillis(Date.UTC(2026, 11, 8, 7, 0)),
        endAt: Timestamp.fromMillis(Date.UTC(2026, 11, 8, 8, 50)),
        openBeforeMin: 10,
        status: 'open',
        roster: ['s-ali'],
      }),
      inst.collection('students').doc('s-ali').set({ no: '2023001', authUids: ['u-s-ali'], phones: [{ keyId: ali.keyId, pubKey: ali.point.toString('base64') }] }),
      inst.collection('students').doc('s-ayse').set({ no: '2023002', authUids: ['u-s-ayse'], phones: [{ keyId: ayse.keyId, pubKey: ayse.point.toString('base64') }] }),
    ]);
  });

  it('listedeki öğrenciyi yazar, ikinci makbuzda "already" döner', async () => {
    const r = receipt(ali);
    assert.deepEqual(await call(student('s-ali'), r), { status: 'ok', recordedAt: r.deviceTime });
    const doc = (await db.doc(`institutions/${INST}/events/bm305-2026-12-08/attendance/s-ali`).get()).data()!;
    assert.equal(doc.source, 'app');
    assert.equal(doc.listed, true);
    assert.equal(doc.status, null);
    assert.equal(doc.phoneKeyId, ali.keyId);
    assert.equal((doc.deviceTime as Timestamp).toMillis(), r.deviceTime);
    assert.ok(doc.receivedAt instanceof Timestamp);
    assert.deepEqual(doc.receipt, r);
    assert.deepEqual([doc.no, doc.name], ['2023001', null]); // panel için kopya (ad bu testte yok)

    const again = receipt(ali, { deviceTime: NOW });
    assert.deepEqual(await call(student('s-ali'), again), { status: 'already', recordedAt: r.deviceTime });
  });

  it('listede olmayanı "unlisted" olarak yazar', async () => {
    assert.equal((await call(student('s-ayse'), receipt(ayse))).status, 'unlisted');
    const doc = (await db.doc(`institutions/${INST}/events/bm305-2026-12-08/attendance/s-ayse`).get()).data()!;
    assert.deepEqual(doc.flags, ['unlisted']);
  });

  it('öğrencinin güncel hesabı olmayan hesabı reddeder (K18)', async () => {
    // Numara yeni hesaba geçti; eski hesabın belirteci henüz süresi dolmamış claim'ler taşıyor.
    await db.doc(`institutions/${INST}/students/s-ali`).update({ authUids: ['u-yeni'] });
    await rejects(call(student('s-ali'), receipt(ali)), 'account');
    assert.equal((await call({ uid: 'u-yeni', token: { inst: INST, sid: 's-ali', roles: ['student'] } }, receipt(ali))).status, 'ok');
  });

  it('başka öğrencinin makbuzunu reddeder', async () => {
    await rejects(call(student('s-ayse'), receipt(ali)), 'phone');
  });

  it('imzası tutmayan makbuzu reddeder', async () => {
    const forged = receipt(ali, { phoneSig: sign('sha256', Buffer.from('baska'), { key: ali.priv, dsaEncoding: 'der' }).toString('base64') });
    await rejects(call(student('s-ali'), forged), 'sig');
  });

  it('etiketi tutmayan makbuzu reddeder', async () => {
    await rejects(call(student('s-ali'), receipt(ali, {}, randomBytes(32))), 'tag');
    const r = receipt(ali);
    await rejects(call(student('s-ali'), { ...r, deviceTime: r.deviceTime + 1000 }), 'tag');
  });

  it('kaldırılan telefonun sonraki makbuzunu reddeder', async () => {
    await db.doc(`institutions/${INST}/students/s-ali`).update({
      phones: [{ keyId: ali.keyId, pubKey: ali.point.toString('base64'), removedAt: Timestamp.fromMillis(NOW - 120_000) }],
    });
    await rejects(call(student('s-ali'), receipt(ali)), 'phone');
  });

  it('yenilenmiş anahtardan önceki makbuzu reddeder', async () => {
    await db.doc(`institutions/${INST}/deviceSecrets/burda-B204`).update({ version: 2, key: randomBytes(32).toString('base64') });
    await rejects(call(student('s-ali'), receipt(ali)), 'key');
  });

  it('devre dışı cihazın sonraki makbuzunu reddeder, öncekini kabul eder', async () => {
    await db.doc(`institutions/${INST}/devices/burda-B204`).update({ enabled: false, disabledAt: Timestamp.fromMillis(NOW - 30_000) });
    await rejects(call(student('s-ali'), receipt(ali, { deviceTime: NOW - 10_000 })), 'device');
    assert.equal((await call(student('s-ali'), receipt(ali, { deviceTime: NOW - 60_000 }))).status, 'ok');
    // Ne zaman bırakıldığı bilinmeyen devre dışı cihaz hiçbir makbuzu geçirmez.
    await db.doc(`institutions/${INST}/devices/burda-B204`).update({ disabledAt: FieldValue.delete() });
    await rejects(call(student('s-ayse'), receipt(ayse, { deviceTime: NOW - 60_000 })), 'device');
  });

  it('öğretmen makbuzdan önce "Gelmedi" yaptıysa makbuz kaydı günceller ve izine yazar', async () => {
    const att = db.doc(`institutions/${INST}/events/bm305-2026-12-08/attendance/s-ali`);
    await att.set({
      instId: INST, studentId: 's-ali', source: 'manual', status: 'absent', listed: true, flags: [],
      reason: 'Derste yoktu', note: 'sınıfta görmedim', editedBy: 'u-hoca', editedAt: Timestamp.fromMillis(NOW - 1000),
    });
    const r = receipt(ali);
    assert.deepEqual(await call(student('s-ali'), r), { status: 'ok', recordedAt: r.deviceTime });
    const doc = (await att.get()).data()!;
    assert.deepEqual([doc.status, doc.source, doc.flags, doc.receipt], [null, 'app', ['receipt-after-absent'], r]);
    // Öğretmenin gerekçesi artık geçerli değil: kayıtta kalırsa ekranlar makbuzlu kaydı "Elle" gösterir (iz edits'te).
    assert.deepEqual(['reason', 'note', 'editedBy', 'editedAt'].filter((k) => k in doc), []);
    const edits = (await att.collection('edits').get()).docs.map((d) => d.data());
    assert.deepEqual(edits.map((e) => [e.from, e.to, e.by]), [['absent', null, 'system']]);
    // Elle verilmiş başka bir durum (ör. Mazeretli) makbuzla değişmez.
    await att.set({ instId: INST, studentId: 's-ali', source: 'manual', status: 'excused', listed: true });
    assert.equal((await call(student('s-ali'), receipt(ali))).status, 'already');
  });

  it('etkinliğin cihazı olmayan cihazdan gelen makbuzu reddeder', async () => {
    await rejects(call(student('s-ali'), receipt(ali, { deviceId: 'burda-A201' })), 'device');
  });

  it('pencere dışını, iptali ve süresi geçeni reddeder', async () => {
    await rejects(call(student('s-ali'), receipt(ali, { deviceTime: Date.UTC(2026, 11, 8, 6, 49) })), 'window');
    await rejects(call(student('s-ali'), receipt(ali, { deviceTime: Date.UTC(2026, 11, 8, 8, 51) }), Date.UTC(2026, 11, 8, 9, 0)), 'window');
    await rejects(call(student('s-ali'), receipt(ali), NOW + 49 * 3600_000), 'expired');
    await rejects(call(student('s-ali'), receipt(ali, { deviceTime: NOW + 10 * 60_000 })), 'clock');
    await db.doc(`institutions/${INST}/events/bm305-2026-12-08`).update({ status: 'cancelled' });
    await rejects(call(student('s-ali'), receipt(ali)), 'event');
  });

  it('pencerenin açılışındaki (10 dk önce) makbuzu kabul eder', async () => {
    assert.equal((await call(student('s-ali'), receipt(ali, { deviceTime: Date.UTC(2026, 11, 8, 6, 50) }))).status, 'ok');
  });

  it('girişsiz, öğrenci olmayan ve bozuk istekleri reddeder', async () => {
    await rejects(call(undefined, receipt(ali)), 'auth');
    await rejects(call({ uid: 'x', token: { inst: INST, sid: 's-ali', roles: ['instructor'] } }, receipt(ali)), 'role');
    await rejects(call(student('s-ali'), { ...receipt(ali), nonce: 'kısa' }), 'format:nonce');
  });

  it('başka kurumun öğrencisi bu kurumun makbuzunu kullanamaz', async () => {
    await rejects(call({ uid: 'x', token: { inst: 'baska', sid: 's-ali', roles: ['student'] } }, receipt(ali)), 'device');
  });
});
