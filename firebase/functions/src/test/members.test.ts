// inviteMember: kurum yöneticisi e-postayla kişi ekler. Firebase Auth yerine bellek içi sahte kullanılır.
//   npm run test:emulator
import assert from 'node:assert/strict';
import { before, beforeEach, describe, it } from 'node:test';

import { initializeApp } from 'firebase-admin/app';
import { getFirestore, type Firestore } from 'firebase-admin/firestore';

import type { Caller } from '../checkin.js';
import { inviteMemberCore, type MemberAuth } from '../members.js';

const host = process.env.FIRESTORE_EMULATOR_HOST;
const PROJECT = 'demo-members';
const D = 'institutions/dpu';

class FakeAuth implements MemberAuth {
  users = new Map<string, { uid: string; displayName?: string }>();
  n = 0;
  async getUserByEmail(email: string) {
    const u = this.users.get(email);
    if (!u) throw Object.assign(new Error('yok'), { code: 'auth/user-not-found' });
    return u;
  }
  async createUser(p: { email: string; displayName?: string }) {
    const u = { uid: `u-${++this.n}`, displayName: p.displayName };
    this.users.set(p.email, u);
    return u;
  }
}

const kurum: Caller = { uid: 'u-kurum', token: { inst: 'dpu', roles: ['inst_admin'] } };
const hoca: Caller = { uid: 'u-hoca', token: { inst: 'dpu', roles: ['instructor'] } };

describe('inviteMember (emulator)', { skip: !host && 'FIRESTORE_EMULATOR_HOST yok' }, () => {
  let db: Firestore;
  let auth: FakeAuth;
  const call = (c: Caller | undefined, data: Record<string, unknown>) => inviteMemberCore(db, auth, c, { inst: 'dpu', ...data });
  const rejects = (p: Promise<unknown>, reason: string) => assert.rejects(p, { reason });

  before(() => {
    initializeApp({ projectId: PROJECT });
    db = getFirestore();
  });

  beforeEach(async () => {
    await fetch(`http://${host}/emulator/v1/projects/${PROJECT}/databases/(default)/documents`, { method: 'DELETE' });
    auth = new FakeAuth();
    await Promise.all([db.doc(D).set({ name: 'DPÜ' }), db.doc(`${D}/departments/bm`).set({ code: 'BM', name: 'Bilgisayar' })]);
  });

  it('hesabı olmayanı şifresiz açar ve üye yapar; olanı yeniden açmaz, rollerini günceller', async () => {
    const r = await call(kurum, { email: ' Selin.Aktas@DPU.edu.tr ', name: 'Dr. Selin Aktaş', roles: ['instructor', 'advisor'], departmentIds: ['bm'] });
    assert.deepEqual(r, { uid: 'u-1', created: true });
    const m = (await db.doc(`${D}/members/u-1`).get()).data()!;
    assert.deepEqual([m.name, m.email, m.roles, m.departmentIds, m.invitedBy], ['Dr. Selin Aktaş', 'selin.aktas@dpu.edu.tr', ['instructor', 'advisor'], ['bm'], 'u-kurum']);
    const again = await call(kurum, { email: 'selin.aktas@dpu.edu.tr', roles: ['dept_admin'], departmentIds: ['bm'] });
    assert.deepEqual(again, { uid: 'u-1', created: false });
    const m2 = (await db.doc(`${D}/members/u-1`).get()).data()!;
    assert.deepEqual([m2.name, m2.roles], ['Dr. Selin Aktaş', ['dept_admin']]);
  });

  it('kurum yöneticisi olmayanı ve bozuk istekleri reddeder', async () => {
    await rejects(call(hoca, { email: 'a@b.co', roles: ['instructor'] }), 'role');
    await rejects(call(undefined, { email: 'a@b.co', roles: ['instructor'] }), 'auth');
    await rejects(call({ uid: 'x', token: { inst: 'baska', roles: ['inst_admin'] } }, { email: 'a@b.co', roles: ['instructor'] }), 'role');
    await rejects(call(kurum, { email: 'eposta-degil', roles: ['instructor'] }), 'format:email');
    await rejects(call(kurum, { email: 'a@b.co', roles: [] }), 'format:roles');
    await rejects(call(kurum, { email: 'a@b.co', roles: ['admin'] }), 'format:roles');
    await rejects(call(kurum, { email: 'a@b.co', roles: ['student'] }), 'format:roles');
    await rejects(call(kurum, { email: 'a@b.co', roles: ['dept_admin'] }), 'depts');
    await rejects(call(kurum, { email: 'a@b.co', roles: ['dept_admin'], departmentIds: ['yok'] }), 'dept');
    await rejects(call(kurum, { email: 'esp-1@devices.burda', roles: ['instructor'] }), 'device');
    assert.equal(auth.users.size, 0); // reddedilen istek hesap açmaz
    assert.equal((await db.collection(`${D}/members`).get()).size, 0);
  });
});
