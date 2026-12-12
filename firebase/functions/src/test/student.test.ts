// claimStudentNo'yu Firestore emulator'üne karşı dener; Firebase Auth yerine bellek içi sahte kullanılır.
//   npm run test:emulator
import assert from 'node:assert/strict';
import { before, beforeEach, describe, it } from 'node:test';

import { initializeApp } from 'firebase-admin/app';
import { getFirestore, type Firestore } from 'firebase-admin/firestore';

import type { Caller } from '../checkin.js';
import type { AuthLike } from '../claims.js';
import { claimStudentNoCore } from '../student.js';

const host = process.env.FIRESTORE_EMULATOR_HOST;
const PROJECT = 'demo-student';
const D = 'institutions/dpu';

class FakeAuth implements AuthLike {
  claims = new Map<string, Record<string, unknown> | undefined>();
  revoked: string[] = [];
  async getUser(uid: string) {
    return { customClaims: this.claims.get(uid) };
  }
  async setCustomUserClaims(uid: string, c: object | null) {
    this.claims.set(uid, (c ?? undefined) as Record<string, unknown> | undefined);
  }
  async revokeRefreshTokens(uid: string) {
    this.revoked.push(uid);
  }
}

const user = (uid: string, token: Record<string, unknown> = {}): Caller => ({ uid, token: { email: `${uid}@ornek.test`, ...token } });

describe('claimStudentNo (emulator)', { skip: !host && 'FIRESTORE_EMULATOR_HOST yok' }, () => {
  let db: Firestore;
  let auth: FakeAuth;
  const claim = (caller: Caller | undefined, data: unknown) => claimStudentNoCore(db, auth, caller, data);
  const rejects = (p: Promise<unknown>, reason: string) => assert.rejects(p, { reason });

  before(() => {
    initializeApp({ projectId: PROJECT });
    db = getFirestore();
  });

  beforeEach(async () => {
    auth = new FakeAuth();
    await fetch(`http://${host}/emulator/v1/projects/${PROJECT}/databases/(default)/documents`, { method: 'DELETE' });
    await Promise.all([
      db.doc(D).set({ name: 'DPÜ', studentNoPattern: '20[0-9]{7}' }),
      db.doc('institutions/baska').set({ name: 'Başka' }),
      db.doc(`${D}/departments/bm`).set({ code: 'BM' }),
      // Panelden ders listesine eklenmiş, henüz hesabı olmayan öğrenci.
      db.doc(`${D}/students/s-ali`).set({ no: '202300001', name: 'Ali', createdBy: 'panel', phones: [] }),
    ]);
  });

  it('paneldeki öğrenciye bağlar ve claim yazar', async () => {
    assert.deepEqual(await claim(user('u-ali'), { inst: 'dpu', no: '202300001' }), { status: 'linked', sid: 's-ali', signedOut: 0 });
    assert.deepEqual((await db.doc(`${D}/students/s-ali`).get()).data()?.authUids, ['u-ali']);
    assert.deepEqual(auth.claims.get('u-ali'), { inst: 'dpu', roles: ['student'], sid: 's-ali' });
  });

  it('kayıtlı değilse yeni öğrenci açar', async () => {
    const r = await claim(user('u-yeni'), { inst: 'dpu', no: ' 202399999 ', departmentId: 'bm' });
    assert.deepEqual(r, { status: 'created', sid: 'n-202399999', signedOut: 0 });
    const s = (await db.doc(`${D}/students/n-202399999`).get()).data()!;
    assert.equal(s.no, '202399999');
    assert.equal(s.createdBy, 'app');
    assert.equal(s.departmentId, 'bm');
    assert.equal(s.email, 'u-yeni@ornek.test');
    assert.deepEqual(s.authUids, ['u-yeni']);
    assert.deepEqual(s.phones, []);
    assert.equal(auth.claims.get('u-yeni')?.sid, 'n-202399999');
  });

  it('aynı numarayı tekrar yazmak sorun değil', async () => {
    await claim(user('u-ali'), { inst: 'dpu', no: '202300001' });
    assert.deepEqual(await claim(user('u-ali'), { inst: 'dpu', no: '202300001' }), { status: 'already', sid: 's-ali', signedOut: 0 });
  });

  it('bağlı hesap başka numaraya geçemez', async () => {
    await claim(user('u-ali'), { inst: 'dpu', no: '202300001' });
    await rejects(claim(user('u-ali'), { inst: 'dpu', no: '202300002' }), 'already-linked');
  });

  it('numara yeni hesaba bağlanınca önceki hesap ayrılır ve oturumu kapanır (K18)', async () => {
    await claim(user('u-ali'), { inst: 'dpu', no: '202300001' });
    assert.equal(auth.claims.get('u-ali')?.sid, 's-ali');
    assert.deepEqual(await claim(user('u-ali-2'), { inst: 'dpu', no: '202300001' }), { status: 'linked', sid: 's-ali', signedOut: 1 });
    const s = (await db.doc(`${D}/students/s-ali`).get()).data()!;
    assert.deepEqual(s.authUids, ['u-ali-2']);
    assert.ok(s.accountChangedAt); // panel hesap değişimini gösterir
    assert.equal(auth.claims.get('u-ali'), undefined);
    assert.deepEqual(auth.revoked, ['u-ali']);
    assert.equal(auth.claims.get('u-ali-2')?.sid, 's-ali');
    // Eski hesap geri dönerse yeni hesabı atar: son bağlanan kazanır.
    assert.equal((await claim(user('u-ali'), { inst: 'dpu', no: '202300001' })).signedOut, 1);
  });

  it('eski veride birden çok hesap varsa tekrar yazan tek kalır', async () => {
    await db.doc(`${D}/students/s-ali`).update({ authUids: ['u-ali', 'u-eski'] });
    assert.deepEqual(await claim(user('u-ali'), { inst: 'dpu', no: '202300001' }), { status: 'already', sid: 's-ali', signedOut: 1 });
    assert.deepEqual((await db.doc(`${D}/students/s-ali`).get()).data()?.authUids, ['u-ali']);
  });

  it('aynı yeni numarayı aynı anda yazan iki hesap tek öğrenci açar', async () => {
    const rs = await Promise.all([
      claim(user('u-a'), { inst: 'dpu', no: '202355555' }),
      claim(user('u-b'), { inst: 'dpu', no: '202355555' }),
    ]);
    assert.deepEqual(rs.map((r) => r.sid), ['n-202355555', 'n-202355555']);
    assert.deepEqual(rs.map((r) => r.status).sort(), ['created', 'linked']);
    const all = await db.collection(`${D}/students`).where('no', '==', '202355555').get();
    assert.equal(all.size, 1);
    assert.equal(all.docs[0].data().authUids.length, 1); // son bağlanan kalır
  });

  it('kurumun numara biçimine uymayanı ve bozuk istekleri reddeder', async () => {
    await rejects(claim(user('u-x'), { inst: 'dpu', no: '12345' }), 'format:no');
    await rejects(claim(user('u-x'), { inst: 'dpu', no: '' }), 'format:no');
    await rejects(claim(user('u-x'), { inst: 'dpu/x', no: '202300001' }), 'format:inst');
    await rejects(claim(user('u-x'), { inst: 'dpu', no: '202300003', departmentId: 'yok' }), 'department');
    await rejects(claim(undefined, { inst: 'dpu', no: '202300001' }), 'auth');
  });

  it('kurum ayarı yoksa 5–12 haneli sayıyı kabul eder', async () => {
    assert.equal((await claim(user('u-b'), { inst: 'baska', no: '12345' })).status, 'created');
    await rejects(claim(user('u-c'), { inst: 'baska', no: '12a45' }), 'format:no');
  });

  it('olmayan kurumu ve başka kuruma bağlı hesabı reddeder', async () => {
    await rejects(claim(user('u-x'), { inst: 'yok', no: '202300001' }), 'inst');
    await rejects(claim(user('u-hoca', { inst: 'baska', roles: ['instructor'] }), { inst: 'dpu', no: '202300001' }), 'inst');
  });

  it('aynı numaralı iki öğrenci varsa bağlamaz', async () => {
    await db.doc(`${D}/students/s-ikiz`).set({ no: '202300001' });
    await rejects(claim(user('u-x'), { inst: 'dpu', no: '202300001' }), 'duplicate');
  });

  it('kurumun öğretmeni aynı kurumda öğrenci de olabilir', async () => {
    await db.doc(`${D}/members/u-hoca`).set({ roles: ['instructor'] });
    const r = await claim(user('u-hoca', { inst: 'dpu', roles: ['instructor'] }), { inst: 'dpu', no: '202377777' });
    assert.equal(r.status, 'created');
    assert.deepEqual(auth.claims.get('u-hoca'), { inst: 'dpu', roles: ['instructor', 'student'], sid: 'n-202377777' });
  });
});
