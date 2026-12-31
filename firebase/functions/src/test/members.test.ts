// inviteMember: kurum yöneticisi e-postayla kişi ekler; leaveCourses: öğretmenliği biten kişi derslerinden çıkar.
// Firebase Auth yerine bellek içi sahte kullanılır.
//   npm run test:emulator
import assert from 'node:assert/strict';
import { before, beforeEach, describe, it } from 'node:test';

import { initializeApp } from 'firebase-admin/app';
import { getFirestore, type Firestore } from 'firebase-admin/firestore';

import type { Caller } from '../checkin.js';
import { computeClaims } from '../claims.js';
import { inviteMemberCore, leaveCourses, type MemberAuth } from '../members.js';

const host = process.env.FIRESTORE_EMULATOR_HOST;
const PROJECT = 'demo-members';
const D = 'institutions/dpu';

type Account = Awaited<ReturnType<MemberAuth['getUserByEmail']>> & { displayName?: string };

class FakeAuth implements MemberAuth {
  users = new Map<string, Account>();
  deleted: string[] = [];
  afterDelete?: (email: string) => void;
  signedInAtBirth = false; // Auth emulator'ü son girişi hesap açılırken doldurur
  n = 0;
  async getUserByEmail(email: string) {
    const u = this.users.get(email);
    if (!u) throw Object.assign(new Error('yok'), { code: 'auth/user-not-found' });
    return u;
  }
  async createUser(p: { email: string; displayName?: string }) {
    if (this.users.has(p.email)) throw Object.assign(new Error('var'), { code: 'auth/email-already-exists' });
    // Şifresiz hesap: giriş yöntemi yok, hiç girilmemiş (Auth emulator'ünde de providerData boş).
    const u: Account = { uid: `u-${++this.n}`, emailVerified: false, displayName: p.displayName, providerData: [], metadata: { lastSignInTime: this.signedInAtBirth ? 'Thu, 31 Dec 2026 05:48:32 GMT' : null } };
    this.users.set(p.email, u);
    return u;
  }
  async deleteUser(uid: string) {
    const email = [...this.users].find(([, u]) => u.uid === uid)?.[0];
    if (!email) throw Object.assign(new Error('yok'), { code: 'auth/user-not-found' });
    this.users.delete(email);
    this.deleted.push(uid);
    this.afterDelete?.(email);
  }
  /** Uygulamadan bu e-postayla açılmış, girilmiş, e-postası doğrulanmamış hesap. */
  unproven(email: string, uid: string, o: Partial<Account> = {}) {
    this.users.set(email, { uid, emailVerified: false, providerData: [{ providerId: 'password' }], metadata: { lastSignInTime: 'Thu, 31 Dec 2026 05:48:32 GMT' }, ...o });
  }
  /** Kullanılan hesap: Google'la ya da şifreyle girilmiş, e-postası doğrulanmış. */
  used(email: string, uid: string, customClaims?: Record<string, unknown>) {
    this.users.set(email, { uid, emailVerified: true, customClaims, providerData: [{ providerId: 'google.com' }], metadata: { lastSignInTime: 'Thu, 31 Dec 2026 05:48:32 GMT' } });
  }
}

const kurum: Caller = { uid: 'u-kurum', token: { inst: 'dpu', roles: ['inst_admin'] } };
const hoca: Caller = { uid: 'u-hoca', token: { inst: 'dpu', roles: ['instructor'] } };

describe('inviteMember ve leaveCourses (emulator)', { skip: !host && 'FIRESTORE_EMULATOR_HOST yok' }, () => {
  let db: Firestore;
  let auth: FakeAuth;
  const call = (c: Caller | undefined, data: Record<string, unknown>) => inviteMemberCore(db, auth, c, { inst: 'dpu', ...data });
  const member = (uid: string, inst = 'dpu') => db.doc(`institutions/${inst}/members/${uid}`);
  const rejects = (p: Promise<unknown>, reason: string) => assert.rejects(p, { reason });

  before(() => {
    initializeApp({ projectId: PROJECT });
    db = getFirestore();
  });

  beforeEach(async () => {
    await fetch(`http://${host}/emulator/v1/projects/${PROJECT}/databases/(default)/documents`, { method: 'DELETE' });
    auth = new FakeAuth();
    await Promise.all([db.doc(D).set({ name: 'DPÜ' }), db.doc(`${D}/departments/bm`).set({ code: 'BM', name: 'Bilgisayar' }), member('u-kurum').set({ name: 'Ayşe Demir', email: 'ayse@dpu.edu.tr', roles: ['inst_admin'], departmentIds: [] })]);
  });

  it('hesabı olmayanı şifresiz açar ve üye yapar', async () => {
    const r = await call(kurum, { email: ' Selin.Aktas@DPU.edu.tr ', name: 'Dr. Selin Aktaş', roles: ['instructor', 'advisor'], departmentIds: ['bm'] });
    assert.deepEqual(r, { uid: 'u-1', created: true });
    const m = (await member('u-1').get()).data()!;
    assert.deepEqual([m.name, m.email, m.roles, m.departmentIds, m.invitedBy], ['Dr. Selin Aktaş', 'selin.aktas@dpu.edu.tr', ['instructor', 'advisor'], ['bm'], 'u-kurum']);
  });

  it('e-postası doğrulanmamış hesabı silip boş açar: rol hesabı açana geçmez, e-postanın sahibine bağlantı gider', async () => {
    auth.unproven('selin@dpu.edu.tr', 'u-sahte');
    assert.deepEqual(await call(kurum, { email: 'selin@dpu.edu.tr', roles: ['inst_admin'] }), { uid: 'u-1', created: true });
    assert.deepEqual([auth.deleted, (await member('u-sahte').get()).exists, (await member('u-1').get()).data()!.roles], [['u-sahte'], false, ['inst_admin']]);
    // Şifresi silinmiş, giriş yöntemi görünmeyen ama oturumu açık olabilecek hesap da öyle.
    auth.unproven('can@dpu.edu.tr', 'u-can', { providerData: [] });
    assert.deepEqual(await call(kurum, { email: 'can@dpu.edu.tr', roles: ['instructor'] }), { uid: 'u-2', created: true });
  });

  it('kendi açtığı hesabı kullanılmış sanmaz', async () => {
    auth.signedInAtBirth = true;
    auth.unproven('selin@dpu.edu.tr', 'u-sahte');
    assert.equal((await call(kurum, { email: 'selin@dpu.edu.tr', roles: ['instructor'] })).uid, 'u-1');
    assert.equal((await call(kurum, { email: 'yeni@dpu.edu.tr', roles: ['instructor'] })).uid, 'u-2');
    assert.deepEqual(auth.deleted, ['u-sahte']);
  });

  it('hesabı yeniden açılan öğrencinin bağı yeni hesaba geçer; başkasınınkine dokunmaz', async () => {
    const student = (id: string) => db.doc(`${D}/students/${id}`);
    await Promise.all([student('s-selin').set({ no: '1', authUids: ['u-eski'] }), student('s-ali').set({ no: '2', authUids: ['u-ali'] })]);
    auth.unproven('selin@dpu.edu.tr', 'u-eski');
    await call(kurum, { email: 'selin@dpu.edu.tr', roles: ['instructor'] });
    assert.deepEqual([(await student('s-selin').get()).data()!.authUids, (await student('s-ali').get()).data()!.authUids], [['u-eski', 'u-1'], ['u-ali']]);
    const claims = await computeClaims(db, 'u-1', 'dpu');
    assert.deepEqual([claims.roles, claims.sid], [['instructor', 'student'], 's-selin']);
  });

  it('silinen hesabı araya giren yeniden açarsa o da silinir; durmadan açıyorsa davet yapılmaz', async () => {
    auth.unproven('selin@dpu.edu.tr', 'u-sahte');
    auth.afterDelete = (email) => auth.deleted.length < 3 && auth.unproven(email, `u-sahte-${auth.deleted.length}`);
    assert.deepEqual(await call(kurum, { email: 'selin@dpu.edu.tr', roles: ['instructor'] }), { uid: 'u-1', created: true });
    assert.deepEqual(auth.deleted, ['u-sahte', 'u-sahte-1', 'u-sahte-2']);
    auth.unproven('can@dpu.edu.tr', 'u-can');
    auth.afterDelete = (email) => auth.unproven(email, `u-can-${auth.deleted.length}`);
    await assert.rejects(call(kurum, { email: 'can@dpu.edu.tr', roles: ['instructor'] }), /yeniden açılıyor/);
    assert.equal((await db.collection(`${D}/members`).get()).size, 2); // çağıran ve Selin
  });

  it('doğrulanmamış hesaba aynı anda iki davet: biri ekler, öteki "member" alır', async () => {
    auth.unproven('selin@dpu.edu.tr', 'u-sahte');
    const r = await Promise.allSettled([1, 2].map(() => call(kurum, { email: 'selin@dpu.edu.tr', roles: ['instructor'] })));
    assert.deepEqual(r.map((x) => (x.status === 'fulfilled' ? x.value.uid : x.reason.reason)).sort(), ['member', 'u-1']);
    assert.equal(auth.users.get('selin@dpu.edu.tr')!.uid, 'u-1');
  });

  it('doğrulanmış hesaba, var olan üyeye, başka kurumdakine ve sistem yöneticisine dokunmaz', async () => {
    auth.used('ali@dpu.edu.tr', 'u-ali');
    assert.deepEqual(await call(kurum, { email: 'ali@dpu.edu.tr', roles: ['instructor'] }), { uid: 'u-ali', created: false });
    auth.unproven('uye@dpu.edu.tr', 'u-uye');
    await member('u-uye').set({ name: 'Üye', email: 'uye@dpu.edu.tr', roles: ['instructor'], departmentIds: [] });
    await rejects(call(kurum, { email: 'uye@dpu.edu.tr', roles: ['instructor'] }), 'member');
    auth.unproven('dis@dpu.edu.tr', 'u-dis', { customClaims: { inst: 'baska', roles: ['instructor'] } });
    await member('u-dis', 'baska').set({ name: 'Dış', email: 'dis@dpu.edu.tr', roles: ['instructor'], departmentIds: [] });
    await rejects(call(kurum, { email: 'dis@dpu.edu.tr', roles: ['instructor'] }), 'other-inst');
    auth.unproven('sistem@dpu.edu.tr', 'u-sistem', { customClaims: { admin: true } });
    assert.equal((await call(kurum, { email: 'sistem@dpu.edu.tr', roles: ['inst_admin'] })).uid, 'u-sistem');
    assert.deepEqual(auth.deleted, []);
  });

  it('var olan üyeyi reddeder, belgesine dokunmaz; çağıran kendini davet ederse yöneticiliği durur', async () => {
    await call(kurum, { email: 'selin.aktas@dpu.edu.tr', name: 'Dr. Selin Aktaş', roles: ['instructor', 'advisor'] });
    auth.used('ayse@dpu.edu.tr', 'u-kurum', { inst: 'dpu', roles: ['inst_admin'] });
    const read = () => Promise.all(['u-1', 'u-kurum'].map(async (u) => (await member(u).get()).data()));
    const old = await read();
    await rejects(call(kurum, { email: 'selin.aktas@dpu.edu.tr', roles: ['dept_admin'], departmentIds: ['bm'] }), 'member');
    await rejects(call(kurum, { email: 'ayse@dpu.edu.tr', roles: ['instructor'] }), 'member');
    assert.deepEqual(await read(), old);
  });

  it('başka kurumda rolü olanı reddeder; orada rolü kalmamış olanı ve bu kurumun öğrencisini ekler', async () => {
    const other = db.doc('institutions/baska');
    await Promise.all([
      member('u-hoca2', 'baska').set({ roles: ['instructor'] }),
      other.collection('students').doc('s-1').set({ authUids: ['u-ogr'] }),
      db.doc(`${D}/students/s-2`).set({ authUids: ['u-bizim'] }),
    ]);
    auth.used('hoca@x.edu', 'u-hoca2', { inst: 'baska', roles: ['instructor'] });
    auth.used('ogr@x.edu', 'u-ogr', { inst: 'baska', roles: ['student'], sid: 's-1' });
    auth.used('eski@x.edu', 'u-eski', { inst: 'baska', roles: ['instructor'] }); // üyeliği silinmiş, claim'i henüz duruyor
    auth.used('bizim@x.edu', 'u-bizim', { inst: 'dpu', roles: ['student'], sid: 's-2' });
    await rejects(call(kurum, { email: 'hoca@x.edu', roles: ['instructor'] }), 'other-inst');
    await rejects(call(kurum, { email: 'ogr@x.edu', roles: ['instructor'] }), 'other-inst');
    assert.equal((await db.collection(`${D}/members`).get()).size, 1); // yalnız çağıran
    assert.deepEqual(await call(kurum, { email: 'eski@x.edu', roles: ['instructor'] }), { uid: 'u-eski', created: false });
    assert.deepEqual(await call(kurum, { email: 'bizim@x.edu', roles: ['advisor'] }), { uid: 'u-bizim', created: false });
  });

  it('aynı adrese aynı anda gelen davetlerden biri ekler ve bağlantı ister, ötekiler "zaten kurumda" der', async () => {
    for (let i = 0; i < 10; i++) {
      const r = await Promise.allSettled([1, 2, 3].map(() => call(kurum, { email: `yaris${i}@dpu.edu.tr`, roles: ['instructor'] })));
      const ok = r.filter((x) => x.status === 'fulfilled').map((x) => x.value);
      assert.deepEqual(ok, [{ uid: `u-${i + 1}`, created: true }]);
      assert.deepEqual(r.flatMap((x) => (x.status === 'rejected' ? [x.reason.reason] : [])), ['member', 'member']);
    }
  });

  it('yarıda kalmış davetin açtığı hesap yeniden davet edilince yine bağlantı ister; kullanılan hesap istemez', async () => {
    await auth.createUser({ email: 'yarim@dpu.edu.tr' });
    auth.used('google@dpu.edu.tr', 'u-google');
    assert.deepEqual(await call(kurum, { email: 'yarim@dpu.edu.tr', roles: ['instructor'] }), { uid: 'u-1', created: true });
    assert.deepEqual(await call(kurum, { email: 'google@dpu.edu.tr', roles: ['instructor'] }), { uid: 'u-google', created: false });
  });

  it('çıkarılan ya da yöneticiliği alınan kişi, belirteci sürse de kimseyi (kendini de) ekleyemez', async () => {
    auth.used('ayse@dpu.edu.tr', 'u-kurum', { inst: 'dpu', roles: ['inst_admin'] });
    await member('u-kurum').update({ roles: ['instructor'] });
    await rejects(call(kurum, { email: 'yeni@dpu.edu.tr', roles: ['inst_admin'] }), 'role');
    await member('u-kurum').delete();
    await rejects(call(kurum, { email: 'ayse@dpu.edu.tr', roles: ['inst_admin'] }), 'role');
    assert.equal(auth.users.size, 1); // reddedilen istek hesap açmaz
    const admin: Caller = { uid: 'u-admin', token: { admin: true } }; // sistem yöneticisi kurumun üyesi değildir
    assert.equal((await call(admin, { email: 'yeni@dpu.edu.tr', roles: ['inst_admin'] })).created, true);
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
    assert.equal((await db.collection(`${D}/members`).get()).size, 1); // yalnız çağıran
  });

  describe('leaveCourses', () => {
    const teacher = { roles: ['instructor', 'advisor'] };
    const advisor = { roles: ['advisor'] };
    const teachers = async () => Object.fromEntries((await db.collection(`${D}/courses`).get()).docs.map((d) => [d.id, d.data().instructorUids]));
    const all = { bm305: ['u-hoca', 'u-selin'], bm303: ['u-hoca'], bm101: ['u-selin'] };
    beforeEach(() => Promise.all(Object.entries(all).map(([id, instructorUids]) => db.doc(`${D}/courses/${id}`).set({ code: id, instructorUids }))));

    it('silinen ya da öğretmenliği alınan kişiyi bütün derslerinden çıkarır, ötekilere dokunmaz', async () => {
      assert.equal(await leaveCourses(db, 'dpu', 'u-hoca', teacher, undefined), 2);
      assert.deepEqual(await teachers(), { bm305: ['u-selin'], bm303: [], bm101: ['u-selin'] });
      await member('u-selin').set(advisor);
      assert.equal(await leaveCourses(db, 'dpu', 'u-selin', teacher, advisor), 2);
      assert.deepEqual(await teachers(), { bm305: [], bm303: [], bm101: [] });
      assert.equal((await db.doc(`${D}/courses/bm305`).get()).data()!.code, 'bm305');
    });

    it('kurumdan çıkan, öğretmenliği daha önce alınmış olsa da derslerinde kalmaz', async () => {
      assert.equal(await leaveCourses(db, 'dpu', 'u-hoca', advisor, undefined), 2);
      assert.deepEqual(await teachers(), { bm305: ['u-selin'], bm303: [], bm101: ['u-selin'] });
    });

    it('öğretmenliği sürene, önceden de öğretmen olmayana ve bu arada yeniden öğretmen yapılana dokunmaz', async () => {
      assert.equal(await leaveCourses(db, 'dpu', 'u-hoca', teacher, { roles: ['instructor'] }), 0);
      assert.equal(await leaveCourses(db, 'dpu', 'u-hoca', undefined, teacher), 0);
      assert.equal(await leaveCourses(db, 'dpu', 'u-hoca', advisor, { roles: ['advisor', 'dept_admin'] }), 0);
      await member('u-hoca').set(teacher); // olay geç geldi
      assert.equal(await leaveCourses(db, 'dpu', 'u-hoca', teacher, undefined), 0);
      assert.deepEqual(await teachers(), all);
    });
  });
});
