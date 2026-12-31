// registerPhone, provisionDevice ve unlinkStudentAccount'u Firestore emulator'üne karşı dener.
// Firebase Auth yerine bellek içi sahte kullanılır.   npm run test:emulator
import assert from 'node:assert/strict';
import { generateKeyPairSync, randomBytes } from 'node:crypto';
import { before, beforeEach, describe, it } from 'node:test';

import { initializeApp } from 'firebase-admin/app';
import { getFirestore, Timestamp, type Firestore } from 'firebase-admin/firestore';

import { provisionDeviceCore, syncDeviceNetwork, unlinkStudentAccountCore, type DeviceAuth } from '../admin.js';
import type { Caller } from '../checkin.js';
import { parsePhoneKey, registerPhoneCore, removePhoneCore } from '../phone.js';
import { phoneKeyId } from '../receipt.js';
import { claimStudentNoCore } from '../student.js';

const host = process.env.FIRESTORE_EMULATOR_HOST;
const PROJECT = 'demo-admin';
const D = 'institutions/dpu';

class FakeAuth implements DeviceAuth {
  users = new Map<string, { email?: string; password?: string; disabled?: boolean; claims?: Record<string, unknown> }>();
  revoked: string[] = [];
  async getUser(uid: string) {
    const u = this.users.get(uid);
    if (!u) throw Object.assign(new Error('yok'), { code: 'auth/user-not-found' });
    return { email: u.email, customClaims: u.claims };
  }
  async setCustomUserClaims(uid: string, c: object | null) {
    this.users.get(uid)!.claims = (c ?? undefined) as Record<string, unknown> | undefined;
  }
  async revokeRefreshTokens(uid: string) {
    this.revoked.push(uid);
  }
  async createUser(p: { uid: string; email: string; password: string }) {
    if (this.users.has(p.uid)) throw Object.assign(new Error('var'), { code: 'auth/uid-already-exists' });
    if ([...this.users.values()].some((u) => u.email === p.email)) throw Object.assign(new Error('var'), { code: 'auth/email-already-exists' });
    this.users.set(p.uid, { email: p.email, password: p.password });
  }
  async updateUser(uid: string, p: { password: string; disabled?: boolean }) {
    Object.assign(this.users.get(uid)!, p);
  }
}

const who = (uid: string, token: Record<string, unknown>): Caller => ({ uid, token });
const ali = who('u-ali', { inst: 'dpu', roles: ['student'], sid: 's-ali' });
const veli = who('u-veli', { inst: 'dpu', roles: ['student'], sid: 's-veli' });
const kurum = who('u-kurum', { inst: 'dpu', roles: ['inst_admin'] });

// Telefon anahtarı: iOS 65 baytlık nokta, Android 91 baytlık SPKI verir.
function phone() {
  const { publicKey } = generateKeyPairSync('ec', { namedCurve: 'prime256v1' });
  const spki = publicKey.export({ format: 'der', type: 'spki' });
  return { point: spki.subarray(26).toString('base64'), spki: spki.toString('base64') };
}

describe('telefon anahtarı biçimi', () => {
  it('nokta ve SPKI aynı anahtar kimliğini verir; eğri dışını reddeder', () => {
    const p = phone();
    assert.equal(phoneKeyId(parsePhoneKey(p.point)), phoneKeyId(parsePhoneKey(p.spki)));
    assert.throws(() => parsePhoneKey(Buffer.concat([Buffer.from([4]), Buffer.alloc(64)]).toString('base64')), { reason: 'format:pubKey' });
    assert.throws(() => parsePhoneKey('kısa'), { reason: 'format:pubKey' });
    assert.throws(() => parsePhoneKey(42), { reason: 'format:pubKey' });
  });
});

describe('yönetim Function\'ları (emulator)', { skip: !host && 'FIRESTORE_EMULATOR_HOST yok' }, () => {
  let db: Firestore;
  let auth: FakeAuth;
  const rejects = (p: Promise<unknown>, reason: string) => assert.rejects(p, { reason });

  before(() => {
    initializeApp({ projectId: PROJECT });
    db = getFirestore();
  });

  beforeEach(async () => {
    auth = new FakeAuth();
    for (const u of ['u-ali', 'u-veli', 'u-kurum']) auth.users.set(u, {});
    await fetch(`http://${host}/emulator/v1/projects/${PROJECT}/databases/(default)/documents`, { method: 'DELETE' });
    await Promise.all([
      db.doc(D).set({ name: 'DPÜ' }),
      db.doc(`${D}/rooms/B204`).set({ code: 'B204', capacity: 70 }),
      db.doc(`${D}/students/s-ali`).set({ no: '202300001', departmentId: 'bm', authUids: ['u-ali'], phones: [] }),
      db.doc(`${D}/students/s-veli`).set({ no: '202300002', departmentId: 'ee', authUids: ['u-veli'], phones: [] }),
    ]);
  });

  describe('registerPhone', () => {
    it('iPhone ve Android anahtarını kaydeder', async () => {
      const a = phone();
      const b = phone();
      const r1 = await registerPhoneCore(db, ali, { pubKey: a.point, label: '  iPhone 17 Pro  ' });
      assert.equal(r1.status, 'registered');
      assert.equal(r1.keyId, phoneKeyId(Buffer.from(a.point, 'base64')));
      // İkinci telefon birincinin yerine geçer (K18).
      const r2 = await registerPhoneCore(db, ali, { pubKey: b.spki });
      assert.deepEqual([r2.status, r2.replaced], ['registered', 1]);
      const s = (await db.doc(`${D}/students/s-ali`).get()).data()!;
      assert.deepEqual(s.phoneKeyIds, [r1.keyId, r2.keyId]);
      assert.equal(s.phones[0].label, 'iPhone 17 Pro');
      assert.ok(s.phones[0].removedAt instanceof Timestamp);
      assert.equal(s.phones[1].removedAt, undefined);
      assert.equal(s.phones[1].pubKey, b.point); // SPKI'den nokta olarak saklanır
      assert.ok(s.phones[0].pairedAt instanceof Timestamp);
      // Eski telefon geri dönemez, yeni anahtar üretmesi gerekir.
      await rejects(registerPhoneCore(db, ali, { pubKey: a.point }), 'removed');
    });

    it('aynı anahtarı ikinci kez kaydetmek sorun değil', async () => {
      const a = phone();
      await registerPhoneCore(db, ali, { pubKey: a.point });
      assert.deepEqual(await registerPhoneCore(db, ali, { pubKey: a.point }), {
        status: 'already',
        keyId: phoneKeyId(Buffer.from(a.point, 'base64')),
        replaced: 0,
      });
    });

    it('başka öğrencinin telefonunu kaydetmez', async () => {
      const a = phone();
      await registerPhoneCore(db, ali, { pubKey: a.point });
      await rejects(registerPhoneCore(db, veli, { pubKey: a.spki }), 'taken');
    });

    it('kaldırılan anahtarı geri kaydetmez', async () => {
      const a = phone();
      const { keyId } = await registerPhoneCore(db, ali, { pubKey: a.point });
      await db.doc(`${D}/students/s-ali`).update({
        phones: [{ keyId, pubKey: a.point, removedAt: Timestamp.now() }],
      });
      await rejects(registerPhoneCore(db, ali, { pubKey: a.point }), 'removed');
      await rejects(registerPhoneCore(db, veli, { pubKey: a.point }), 'taken');
    });

    it('öğrenciden ayrılmış hesap telefon ekleyemez, kaldıramaz (K18)', async () => {
      const { keyId } = await registerPhoneCore(db, ali, { pubKey: phone().point });
      await db.doc(`${D}/students/s-ali`).update({ authUids: ['u-yeni'] }); // numara yeni hesaba geçti
      await rejects(registerPhoneCore(db, ali, { pubKey: phone().point }), 'account');
      await rejects(removePhoneCore(db, ali, { keyId }), 'account');
    });

    it('öğrenci olmayanı ve girişsizi reddeder', async () => {
      await rejects(registerPhoneCore(db, kurum, { pubKey: phone().point }), 'role');
      await rejects(registerPhoneCore(db, undefined, { pubKey: phone().point }), 'auth');
      await rejects(registerPhoneCore(db, who('u-x', { inst: 'dpu', roles: ['student'], sid: 's-yok' }), { pubKey: phone().point }), 'student');
    });
  });

  describe('removePhone', () => {
    it('öğrenci kendi telefonunu kaldırır; anahtar geri eklenemez ve başkasına geçmez', async () => {
      const a = phone();
      const { keyId } = await registerPhoneCore(db, ali, { pubKey: a.point });
      assert.deepEqual(await removePhoneCore(db, ali, { keyId }), { status: 'removed', phones: 0 });
      const s = (await db.doc(`${D}/students/s-ali`).get()).data()!;
      assert.ok(s.phones[0].removedAt instanceof Timestamp);
      assert.equal(s.phoneKeyIds.length, 1); // kaldırılan kimlik listede kalır
      assert.deepEqual(await removePhoneCore(db, ali, { keyId }), { status: 'already', phones: 0 });
      await rejects(registerPhoneCore(db, ali, { pubKey: a.point }), 'removed');
      await rejects(registerPhoneCore(db, veli, { pubKey: a.point }), 'taken');
    });

    it('başkasının telefonunu kaldıramaz', async () => {
      const { keyId } = await registerPhoneCore(db, ali, { pubKey: phone().point });
      await rejects(removePhoneCore(db, veli, { keyId }), 'phone'); // kendi listesinde yok
      await rejects(removePhoneCore(db, veli, { inst: 'dpu', sid: 's-ali', keyId }), 'role');
      await rejects(removePhoneCore(db, who('u-hoca', { inst: 'dpu', roles: ['instructor'] }), { inst: 'dpu', sid: 's-ali', keyId }), 'role');
      await rejects(removePhoneCore(db, undefined, { keyId }), 'auth');
      await rejects(removePhoneCore(db, ali, { keyId: 'kısa' }), 'format:keyId');
    });

    it('kurum ve öğrencinin bölüm yöneticisi kaybolan telefonu kaldırır', async () => {
      const { keyId } = await registerPhoneCore(db, ali, { pubKey: phone().point });
      const ee = who('u-ee', { inst: 'dpu', roles: ['dept_admin'], depts: ['ee'] });
      await rejects(removePhoneCore(db, ee, { inst: 'dpu', sid: 's-ali', keyId }), 'role');
      const bm = who('u-bm', { inst: 'dpu', roles: ['dept_admin'], depts: ['bm'] });
      assert.equal((await removePhoneCore(db, bm, { inst: 'dpu', sid: 's-ali', keyId })).status, 'removed');
      const k2 = (await registerPhoneCore(db, ali, { pubKey: phone().point })).keyId;
      assert.equal((await removePhoneCore(db, kurum, { inst: 'dpu', sid: 's-ali', keyId: k2 })).status, 'removed');
      await rejects(removePhoneCore(db, who('u-dis', { inst: 'baska', roles: ['inst_admin'] }), { inst: 'dpu', sid: 's-ali', keyId: k2 }), 'role');
    });
  });

  describe('provisionDevice', () => {
    const key = (b = randomBytes(32)) => b.toString('base64');
    const req = (over: Record<string, unknown> = {}) => ({ inst: 'dpu', deviceId: 'burda-B204', key: key(), kv: 1, no: 7, ...over });

    it('cihazı kurar: Auth hesabı, anahtar, numara, ağ ve claim', async () => {
      const k = key();
      const r = await provisionDeviceCore(db, auth, kurum, req({ key: k }));
      assert.equal(r.status, 'created');
      assert.equal(r.email, 'burda-b204@devices.burda');
      assert.ok(r.password.length >= 30);
      assert.equal(auth.users.get('burda-B204')?.password, r.password);
      assert.deepEqual((await db.doc(`${D}/deviceSecrets/burda-B204`).get()).data()?.key, k);
      const dev = (await db.doc(`${D}/devices/burda-B204`).get()).data()!;
      assert.deepEqual([dev.enabled, dev.keyVersion, dev.no, dev.name, dev.ssid, dev.roomId], [true, 1, 7, 'burda-007', 'burda-007', undefined]);
      assert.deepEqual([r.no, r.ssid], [7, 'burda-007']);
      assert.ok(r.psk.length >= 12);
      assert.deepEqual((await db.doc(`${D}/network/current`).get()).data()?.aps, [{ deviceId: 'burda-B204', no: 7, ssid: 'burda-007', psk: r.psk }]);
      assert.deepEqual(auth.users.get('burda-B204')?.claims, { inst: 'dpu', roles: ['device'] });
    });

    it('anahtarı yeniler; sürüm geri gidemez', async () => {
      const first = await provisionDeviceCore(db, auth, kurum, req());
      const k2 = key();
      const r = await provisionDeviceCore(db, auth, kurum, req({ key: k2, kv: 2 }));
      assert.equal(r.status, 'rekeyed');
      assert.notEqual(r.password, first.password);
      assert.deepEqual((await db.doc(`${D}/deviceSecrets/burda-B204`).get()).data(), {
        key: k2,
        version: 2,
        psk: first.psk,
        createdAt: (await db.doc(`${D}/deviceSecrets/burda-B204`).get()).data()?.createdAt,
      });
      await rejects(provisionDeviceCore(db, auth, kurum, req({ kv: 2 })), 'kv');
      await rejects(provisionDeviceCore(db, auth, kurum, req({ kv: 1 })), 'kv');
    });

    it('kartın sürümü 255ten sonra 1e döner; eski anahtarla dönülmez', async () => {
      const last = key();
      await provisionDeviceCore(db, auth, kurum, req({ kv: 254 }));
      await rejects(provisionDeviceCore(db, auth, kurum, req({ kv: 1 })), 'kv'); // sayaç daha dolmadı
      await provisionDeviceCore(db, auth, kurum, req({ kv: 255, key: last }));
      await rejects(provisionDeviceCore(db, auth, kurum, req({ kv: 1, key: last })), 'kv');
      await rejects(provisionDeviceCore(db, auth, kurum, req({ kv: 2 })), 'kv');
      assert.equal((await provisionDeviceCore(db, auth, kurum, req({ kv: 1 }))).kv, 1);
      assert.equal((await db.doc(`${D}/devices/burda-B204`).get()).data()?.keyVersion, 1);
      await rejects(provisionDeviceCore(db, auth, kurum, req({ kv: 1 })), 'kv');
      assert.equal((await provisionDeviceCore(db, auth, kurum, req({ kv: 2 }))).kv, 2);
    });

    it('devre dışı cihazı yeniden kurunca etkinleştirir', async () => {
      await provisionDeviceCore(db, auth, kurum, req());
      await db.doc(`${D}/devices/burda-B204`).update({ enabled: false, disabledAt: Timestamp.now() });
      await provisionDeviceCore(db, auth, kurum, req({ kv: 2 }));
      const dev = (await db.doc(`${D}/devices/burda-B204`).get()).data()!;
      assert.equal(dev.enabled, true);
      assert.equal(dev.disabledAt, undefined);
      assert.equal(auth.users.get('burda-B204')?.disabled, false);
    });

    it('devre dışı cihazın ağı uygulamalara inmez; yeniden etkinleşince ve yeniden kurulunca aynı şifreyle döner', async () => {
      const aps = async () => (await db.doc(`${D}/network/current`).get()).data()?.aps;
      const dev = db.doc(`${D}/devices/burda-B204`);
      const a = await provisionDeviceCore(db, auth, kurum, req());
      const b = await provisionDeviceCore(db, auth, kurum, req({ deviceId: 'esp-8', no: 8 }));
      const [apA, apB] = [{ deviceId: 'burda-B204', no: 7, ssid: 'burda-007', psk: a.psk }, { deviceId: 'esp-8', no: 8, ssid: 'burda-008', psk: b.psk }];
      await syncDeviceNetwork(db, 'dpu', 'burda-B204'); // etkin ve listede: değişmez
      assert.deepEqual(await aps(), [apA, apB]);

      await dev.update({ enabled: false, disabledAt: Timestamp.now() });
      for (let i = 0; i < 2; i++) await syncDeviceNetwork(db, 'dpu', 'burda-B204'); // tetikleyici iki kez gelebilir
      assert.deepEqual(await aps(), [apB]);
      assert.equal((await db.doc(`${D}/deviceSecrets/burda-B204`).get()).data()?.psk, a.psk);

      await dev.update({ enabled: true });
      for (let i = 0; i < 2; i++) await syncDeviceNetwork(db, 'dpu', 'burda-B204');
      assert.deepEqual(await aps(), [apB, apA]);

      await dev.update({ enabled: false });
      await syncDeviceNetwork(db, 'dpu', 'burda-B204');
      const c = await provisionDeviceCore(db, auth, kurum, req({ kv: 2, no: 9 }));
      assert.equal(c.psk, a.psk); // yeniden kurulum şifreyi değiştirmez
      assert.deepEqual(await aps(), [apB, { ...apA, no: 9, ssid: 'burda-009' }]);
    });

    it('silinen cihazın ağı listeden çıkar; şifresi, anahtar kaydı olmayan eski cihazda da saklanır', async () => {
      const ap = { deviceId: 'esp-eski', no: 3, ssid: 'burda-003', psk: 'eski-sifre' };
      await db.doc(`${D}/network/current`).set({ aps: [ap] });
      await syncDeviceNetwork(db, 'dpu', 'esp-eski');
      assert.deepEqual((await db.doc(`${D}/network/current`).get()).data(), { aps: [] });
      assert.equal((await provisionDeviceCore(db, auth, kurum, req({ deviceId: 'esp-eski', no: 3 }))).psk, 'eski-sifre');
      // Hiç kurulmamış cihaz: ağ listesi de anahtar kaydı da oluşmaz.
      await db.doc(`${D}/devices/esp-bos`).set({ enabled: true, no: 4 });
      await syncDeviceNetwork(db, 'dpu', 'esp-bos');
      assert.equal((await db.doc(`${D}/deviceSecrets/esp-bos`).get()).exists, false);
      assert.equal((await db.doc(`${D}/network/current`).get()).data()?.aps.length, 1);
    });

    it('yetkisizi ve bozuk isteği reddeder', async () => {
      await rejects(provisionDeviceCore(db, auth, who('u-hoca', { inst: 'dpu', roles: ['instructor'] }), req()), 'role');
      await rejects(provisionDeviceCore(db, auth, who('u-dis', { inst: 'baska', roles: ['inst_admin'] }), req()), 'role');
      await rejects(provisionDeviceCore(db, auth, undefined, req()), 'auth');
      await rejects(provisionDeviceCore(db, auth, kurum, req({ key: key(randomBytes(16)) })), 'format:key');
      await rejects(provisionDeviceCore(db, auth, kurum, req({ deviceId: 'a/b' })), 'format:deviceId');
      await rejects(provisionDeviceCore(db, auth, kurum, req({ kv: 0 })), 'format:kv');
      await rejects(provisionDeviceCore(db, auth, kurum, req({ no: 0 })), 'format:no');
      await rejects(provisionDeviceCore(db, auth, kurum, req({ no: 1000 })), 'format:no');
      assert.equal(auth.users.has('burda-B204'), false); // reddedilen istek hesap açmaz
    });

    it('bir numara tek cihazda; ağ şifresi sabit kalır, istenirse verilir', async () => {
      const a = await provisionDeviceCore(db, auth, kurum, req());
      await rejects(provisionDeviceCore(db, auth, kurum, req({ deviceId: 'esp-baska' })), 'no-taken');
      const b = await provisionDeviceCore(db, auth, kurum, req({ kv: 2, no: 12 })); // numarası değişti
      assert.equal(b.psk, a.psk); // yeniden kurulum şifreyi değiştirmez
      const c = await provisionDeviceCore(db, auth, kurum, req({ kv: 3, no: 12, psk: 'burda-sabit-1' }));
      assert.equal(c.psk, 'burda-sabit-1');
      await rejects(provisionDeviceCore(db, auth, kurum, req({ kv: 4, no: 12, psk: 'kısa' })), 'format:psk');
      assert.deepEqual((await db.doc(`${D}/network/current`).get()).data()?.aps, [{ deviceId: 'burda-B204', no: 12, ssid: 'burda-012', psk: 'burda-sabit-1' }]);
      assert.equal((await provisionDeviceCore(db, auth, kurum, req({ deviceId: 'esp-baska' }))).ssid, 'burda-007'); // 7 boşaldı
    });

    it('sistem yöneticisi her kurumda kurabilir', async () => {
      assert.equal((await provisionDeviceCore(db, auth, who('u-admin', { admin: true }), req())).status, 'created');
    });

    it('cihaz olmayan hesabın ve başka kurumun cihazının parolasını sıfırlamaz', async () => {
      auth.users.set('u-kisi', { email: 'kisi@ornek.com', password: 'eski' });
      await rejects(provisionDeviceCore(db, auth, kurum, req({ deviceId: 'u-kisi' })), 'account');
      assert.equal(auth.users.get('u-kisi')?.password, 'eski');
      auth.users.set('esp-dis', { email: 'esp-dis@devices.burda', password: 'eski', claims: { inst: 'baska', roles: ['device'] } });
      await rejects(provisionDeviceCore(db, auth, kurum, req({ deviceId: 'esp-dis' })), 'inst');
      assert.equal(auth.users.get('esp-dis')?.password, 'eski');
      // Kimliği yalnızca büyük-küçük harfle ayrılan cihazın e-postası aynıdır.
      await rejects(provisionDeviceCore(db, auth, kurum, req({ deviceId: 'ESP-dis' })), 'account');
      assert.equal(auth.users.has('ESP-dis'), false);
    });
  });

  describe('unlinkStudentAccount', () => {
    it('hesabı ayırır, claim\'i düşürür; öğrenci doğru numarayı yazabilir', async () => {
      auth.users.get('u-ali')!.claims = { inst: 'dpu', roles: ['student'], sid: 's-ali' };
      assert.deepEqual(await unlinkStudentAccountCore(db, auth, kurum, { inst: 'dpu', sid: 's-ali', uid: 'u-ali' }), {
        status: 'unlinked',
        remainingAccounts: 0,
      });
      assert.deepEqual((await db.doc(`${D}/students/s-ali`).get()).data()?.authUids, []);
      assert.equal(auth.users.get('u-ali')?.claims, undefined);
      assert.deepEqual(auth.revoked, ['u-ali']);
      // Belirteci tazelenmiş, claim'siz hesap doğru numarayı yazar.
      const r = await claimStudentNoCore(db, auth, who('u-ali', {}), { inst: 'dpu', no: '202300099' });
      assert.equal(r.status, 'created');
    });

    it('öğrenci kendi hesabını ayırıp başka numaraya geçebilir', async () => {
      auth.users.get('u-veli')!.claims = { inst: 'dpu', roles: ['student'], sid: 's-veli' };
      assert.equal((await unlinkStudentAccountCore(db, auth, veli, { inst: 'dpu', sid: 's-veli', uid: 'u-veli' })).status, 'unlinked');
      assert.equal(auth.users.get('u-veli')?.claims, undefined);
      const r = await claimStudentNoCore(db, auth, who('u-veli', {}), { inst: 'dpu', no: '202300077' });
      assert.equal(r.status, 'created');
    });

    it('bağlı değilse bir şey yapmaz', async () => {
      assert.equal((await unlinkStudentAccountCore(db, auth, kurum, { inst: 'dpu', sid: 's-ali', uid: 'u-veli' })).status, 'not-linked');
    });

    it('öğrencinin bölüm yöneticisi ayırabilir, başkası ayıramaz', async () => {
      const bm = who('u-bm', { inst: 'dpu', roles: ['dept_admin'], depts: ['bm'] });
      await rejects(unlinkStudentAccountCore(db, auth, bm, { inst: 'dpu', sid: 's-veli', uid: 'u-veli' }), 'role');
      assert.equal((await unlinkStudentAccountCore(db, auth, bm, { inst: 'dpu', sid: 's-ali', uid: 'u-ali' })).status, 'unlinked');
      await rejects(unlinkStudentAccountCore(db, auth, who('u-hoca', { inst: 'dpu', roles: ['instructor'] }), { inst: 'dpu', sid: 's-veli', uid: 'u-veli' }), 'role');
      await rejects(unlinkStudentAccountCore(db, auth, ali, { inst: 'dpu', sid: 's-veli', uid: 'u-veli' }), 'role');
      await rejects(unlinkStudentAccountCore(db, auth, veli, { inst: 'dpu', sid: 's-ali', uid: 'u-ali' }), 'role');
      await rejects(unlinkStudentAccountCore(db, auth, kurum, { inst: 'dpu', sid: 's-yok', uid: 'u-ali' }), 'student');
    });
  });
});
