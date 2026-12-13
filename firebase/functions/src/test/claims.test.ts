// setClaims'in claim hesabını Firestore emulator'üne karşı dener; Firebase Auth yerine bellek içi sahte kullanılır.
//   npm run test:emulator
import assert from 'node:assert/strict';
import { before, beforeEach, describe, it } from 'node:test';

import { initializeApp } from 'firebase-admin/app';
import { getFirestore, type Firestore } from 'firebase-admin/firestore';

import { changedUids, computeClaims, refreshClaims, type AuthLike } from '../claims.js';

const host = process.env.FIRESTORE_EMULATOR_HOST;
const PROJECT = 'demo-claims';

class FakeAuth implements AuthLike {
  claims = new Map<string, Record<string, unknown> | undefined>();
  revoked: string[] = [];
  writes = 0;
  constructor(uids: string[]) {
    for (const u of uids) this.claims.set(u, undefined);
  }
  async getUser(uid: string) {
    if (!this.claims.has(uid)) throw new Error('auth/user-not-found');
    return { customClaims: this.claims.get(uid) };
  }
  async setCustomUserClaims(uid: string, c: object | null) {
    this.writes++;
    this.claims.set(uid, (c ?? undefined) as Record<string, unknown> | undefined);
  }
  async revokeRefreshTokens(uid: string) {
    this.revoked.push(uid);
  }
}

describe('changedUids', () => {
  it('yalnızca eklenen ve çıkarılan hesapları verir', () => {
    assert.deepEqual(changedUids(['a', 'b'], ['b', 'c']), ['a', 'c']);
    assert.deepEqual(changedUids(undefined, ['a']), ['a']);
    assert.deepEqual(changedUids(['a'], undefined), ['a']);
    assert.deepEqual(changedUids(['a'], ['a']), []);
  });
});

describe('setClaims (emulator)', { skip: !host && 'FIRESTORE_EMULATOR_HOST yok' }, () => {
  let db: Firestore;
  const D = 'institutions/dpu';

  before(() => {
    initializeApp({ projectId: PROJECT });
    db = getFirestore();
  });

  beforeEach(async () => {
    await fetch(`http://${host}/emulator/v1/projects/${PROJECT}/databases/(default)/documents`, { method: 'DELETE' });
    await Promise.all([
      db.doc(`${D}/members/u-murat`).set({ roles: ['instructor', 'advisor'], departmentIds: ['bm'] }),
      db.doc(`${D}/members/u-bolum`).set({ roles: ['dept_admin', 'bilinmeyen'], departmentIds: ['bm', 'ee'] }),
      db.doc(`${D}/students/s-ali`).set({ no: '1', authUids: ['u-ali'] }),
      db.doc(`${D}/devices/burda-B204`).set({ enabled: true }),
    ]);
  });

  it('öğretmen ve danışman rollerini birleştirir; bölüm yalnızca bölüm yöneticisine', async () => {
    assert.deepEqual(await computeClaims(db, 'u-murat', 'dpu'), { inst: 'dpu', roles: ['advisor', 'instructor'] });
  });

  it('bölüm yöneticisine bölümlerini verir, bilinmeyen rolü atar', async () => {
    assert.deepEqual(await computeClaims(db, 'u-bolum', 'dpu'), { inst: 'dpu', roles: ['dept_admin'], depts: ['bm', 'ee'] });
  });

  it('öğrenci hesabına öğrenci kimliğini verir', async () => {
    assert.deepEqual(await computeClaims(db, 'u-ali', 'dpu'), { inst: 'dpu', roles: ['student'], sid: 's-ali' });
  });

  it('aynı kişi hem öğretmen hem öğrenciyse ikisini birleştirir', async () => {
    await db.doc(`${D}/students/s-murat`).set({ authUids: ['u-murat'] });
    assert.deepEqual(await computeClaims(db, 'u-murat', 'dpu'), { inst: 'dpu', roles: ['advisor', 'instructor', 'student'], sid: 's-murat' });
  });

  it('iki öğrenciye bağlı hesaba öğrenci rolü vermez', async () => {
    await db.doc(`${D}/students/s-veli`).set({ authUids: ['u-ali'] });
    assert.deepEqual(await computeClaims(db, 'u-ali', 'dpu'), {});
  });

  it('cihaza rol verir, devre dışı cihazdan alır', async () => {
    assert.deepEqual(await computeClaims(db, 'burda-B204', 'dpu'), { inst: 'dpu', roles: ['device'] });
    await db.doc(`${D}/devices/burda-B204`).update({ enabled: false });
    assert.deepEqual(await computeClaims(db, 'burda-B204', 'dpu'), {});
  });

  it('sistem yöneticisi kurumdan bağımsızdır', async () => {
    await db.doc('admins/u-admin').set({ name: 'Admin' });
    assert.deepEqual(await computeClaims(db, 'u-admin', undefined), { admin: true });
    assert.deepEqual(await computeClaims(db, 'u-murat', 'baska'), {});
  });

  it('claim değişmediyse yazmaz, değiştiyse yazar', async () => {
    const auth = new FakeAuth(['u-murat']);
    assert.equal(await refreshClaims(db, auth, 'u-murat', 'dpu'), 'updated');
    assert.equal(await refreshClaims(db, auth, 'u-murat', 'dpu'), 'unchanged');
    assert.equal(auth.writes, 1);
    assert.deepEqual(auth.revoked, []);
  });

  it('rol kaybedilince oturum belirteçlerini iptal eder', async () => {
    const auth = new FakeAuth(['u-murat', 'u-bolum', 'u-ali', 'burda-B204']);
    for (const [u, inst] of [['u-murat', 'dpu'], ['u-bolum', 'dpu'], ['u-ali', 'dpu'], ['burda-B204', 'dpu']]) {
      await refreshClaims(db, auth, u, inst);
    }

    await db.doc(`${D}/members/u-murat`).update({ roles: ['instructor'] }); // danışmanlıktan çıktı
    assert.equal(await refreshClaims(db, auth, 'u-murat', 'dpu'), 'revoked');
    assert.deepEqual(auth.claims.get('u-murat'), { inst: 'dpu', roles: ['instructor'] });

    await db.doc(`${D}/members/u-bolum`).update({ departmentIds: ['bm'] }); // bir bölümü alındı
    assert.equal(await refreshClaims(db, auth, 'u-bolum', 'dpu'), 'revoked');

    await db.doc(`${D}/students/s-ali`).update({ authUids: [] }); // hesap öğrenciden ayrıldı
    assert.equal(await refreshClaims(db, auth, 'u-ali', 'dpu'), 'revoked');
    assert.equal(auth.claims.get('u-ali'), undefined);

    await db.doc(`${D}/devices/burda-B204`).update({ enabled: false }); // cihaz devre dışı
    assert.equal(await refreshClaims(db, auth, 'burda-B204', 'dpu'), 'revoked');
    assert.deepEqual(auth.revoked, ['u-murat', 'u-bolum', 'u-ali', 'burda-B204']);
  });

  it('rol eklenince iptal etmez', async () => {
    const auth = new FakeAuth(['u-murat']);
    await refreshClaims(db, auth, 'u-murat', 'dpu');
    await db.doc(`${D}/members/u-murat`).update({ roles: ['instructor', 'advisor', 'dept_admin'] });
    assert.equal(await refreshClaims(db, auth, 'u-murat', 'dpu'), 'updated');
    assert.deepEqual(auth.claims.get('u-murat'), { inst: 'dpu', roles: ['advisor', 'dept_admin', 'instructor'], depts: ['bm'] });
    assert.deepEqual(auth.revoked, []);
  });

  it('yönetici kaydı silinince kurum claim\'i korunur, yönetici yetkisi iptal edilir', async () => {
    const auth = new FakeAuth(['u-murat']);
    await db.doc('admins/u-murat').set({ name: 'Murat' });
    await refreshClaims(db, auth, 'u-murat', 'dpu');
    assert.equal(auth.claims.get('u-murat')?.admin, true);
    await db.doc('admins/u-murat').delete();
    // admin tetikleyicisi kurumu bilmez; mevcut claim'deki kurumdan hesaplar.
    assert.equal(await refreshClaims(db, auth, 'u-murat'), 'revoked');
    assert.deepEqual(auth.claims.get('u-murat'), { inst: 'dpu', roles: ['advisor', 'instructor'] });
  });

  it('başka kurumun üyeliği kişiyi mevcut kurumundan koparmaz; mevcut kurumda rolü kalmayınca geçer', async () => {
    const auth = new FakeAuth(['u-murat']);
    await refreshClaims(db, auth, 'u-murat', 'dpu');
    await db.doc('institutions/baska/members/u-murat').set({ roles: ['inst_admin'] });
    assert.equal(await refreshClaims(db, auth, 'u-murat', 'baska'), 'unchanged');
    assert.equal(auth.claims.get('u-murat')?.inst, 'dpu');
    await db.doc(`${D}/members/u-murat`).delete();
    assert.equal(await refreshClaims(db, auth, 'u-murat', 'baska'), 'revoked');
    assert.deepEqual(auth.claims.get('u-murat'), { inst: 'baska', roles: ['inst_admin'] });
  });

  it('hesabı olmayan kullanıcıda hata vermez', async () => {
    assert.equal(await refreshClaims(db, new FakeAuth([]), 'burda-B204', 'dpu'), 'no-user');
  });
});
