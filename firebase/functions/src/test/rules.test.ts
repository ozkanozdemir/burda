// firestore.rules'u Firestore emulator'üne karşı rol rol dener. Emulator yoksa atlanır:
//   npm run test:emulator
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { after, before, beforeEach, describe, it } from 'node:test';

import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
  type RulesTestEnvironment,
} from '@firebase/rules-unit-testing';
import {
  collection,
  collectionGroup,
  deleteDoc,
  deleteField,
  doc,
  getDoc,
  getDocs,
  query,
  setDoc,
  Timestamp,
  updateDoc,
  where,
  writeBatch,
  type Firestore,
} from 'firebase/firestore';

const host = process.env.FIRESTORE_EMULATOR_HOST;
const D = 'institutions/dpu';
const HOUR = 3600_000;

// Kullanıcılar ve custom claim'leri (setClaims'in yazacağı biçimde).
const USERS: Record<string, Record<string, unknown>> = {
  admin: { admin: true },
  kurum: { inst: 'dpu', roles: ['inst_admin'] },
  bolumBM: { inst: 'dpu', roles: ['dept_admin'], depts: ['bm'] },
  bolumEE: { inst: 'dpu', roles: ['dept_admin'], depts: ['ee'] },
  murat: { inst: 'dpu', roles: ['instructor'] },
  kemal: { inst: 'dpu', roles: ['instructor'] },
  danisman: { inst: 'dpu', roles: ['advisor'] },
  ali: { inst: 'dpu', roles: ['student'], sid: 's-ali' },
  veli: { inst: 'dpu', roles: ['student'], sid: 's-veli' },
  b204: { inst: 'dpu', roles: ['device'] },
  a201: { inst: 'dpu', roles: ['device'] },
  disKurum: { inst: 'baska', roles: ['inst_admin'] },
  disOgrenci: { inst: 'baska', roles: ['student'], sid: 's-ali' },
};
const UID: Record<string, string> = { murat: 'u-murat', kemal: 'u-kemal', danisman: 'u-danisman', b204: 'burda-B204', a201: 'burda-A201' };

describe('Firestore kuralları (emulator)', { skip: !host && 'FIRESTORE_EMULATOR_HOST yok' }, () => {
  let env: RulesTestEnvironment;
  const db = (who: keyof typeof USERS | null): Firestore =>
    who === null
      ? (env.unauthenticatedContext().firestore() as unknown as Firestore)
      : (env.authenticatedContext(UID[who] ?? `u-${who}`, USERS[who]).firestore() as unknown as Firestore);
  const now = Date.now();

  before(async () => {
    const [h, p] = host!.split(':');
    env = await initializeTestEnvironment({
      projectId: 'demo-rules',
      firestore: { host: h, port: Number(p), rules: readFileSync(resolve(__dirname, '../../../firestore.rules'), 'utf8') },
    });
  });

  after(() => env?.cleanup());

  beforeEach(async () => {
    await env.clearFirestore();
    await env.withSecurityRulesDisabled(async (ctx) => {
      const f = ctx.firestore() as unknown as Firestore;
      const event = (endAt: number) => ({
        courseId: 'bm305',
        departmentId: 'bm',
        instructorUids: ['u-murat'],
        deviceIds: ['burda-B204'],
        roster: ['s-ali'],
        startAt: Timestamp.fromMillis(endAt - 2 * HOUR),
        endAt: Timestamp.fromMillis(endAt),
        status: 'closed',
      });
      const att = { instId: 'dpu', studentId: 's-ali', deviceId: 'burda-B204', source: 'app', receipt: { tag: 'x' }, deviceTime: Timestamp.fromMillis(now - HOUR), listed: true, status: null };
      await Promise.all([
        setDoc(doc(f, D), { name: 'DPÜ', editWindowDays: 14 }),
        setDoc(doc(f, 'institutions/baska'), { name: 'Başka' }),
        setDoc(doc(f, `${D}/devices/burda-B204`), { name: 'burda-B204', roomId: 'B204', enabled: true }),
        setDoc(doc(f, `${D}/devices/burda-A201`), { name: 'burda-A201', roomId: 'A201', enabled: true }),
        setDoc(doc(f, `${D}/deviceSecrets/burda-B204`), { key: 'gizli', version: 1 }),
        setDoc(doc(f, `${D}/network/current`), { aps: [{ ssid: 'burda-B204', psk: 'sifre' }] }),
        setDoc(doc(f, `${D}/students/s-ali`), { no: '1', advisorUid: 'u-danisman', phones: [{ keyId: 'k' }] }),
        setDoc(doc(f, `${D}/students/s-veli`), { no: '2' }),
        setDoc(doc(f, `${D}/students/s-ali/courses/bm305`), { present: 1 }),
        setDoc(doc(f, `${D}/courses/bm305`), { code: 'BM305', departmentId: 'bm', instructorUids: ['u-murat'] }),
        setDoc(doc(f, `${D}/courses/bm303`), { code: 'BM303', departmentId: 'bm', instructorUids: ['u-kemal'] }),
        setDoc(doc(f, `${D}/courses/bm305/enrollments/s-ali`), { instId: 'dpu', studentId: 's-ali', status: 'active' }),
        setDoc(doc(f, `${D}/events/yeni`), event(now)),
        setDoc(doc(f, `${D}/events/eski`), event(now - 30 * 24 * HOUR)),
        setDoc(doc(f, `${D}/events/yeni/attendance/s-ali`), att),
        setDoc(doc(f, `${D}/events/eski/attendance/s-ali`), att),
        setDoc(doc(f, `${D}/events/yeni/issued/k`), { deviceId: 'burda-B204' }),
      ]);
    });
  });

  it('girişsiz kullanıcı hiçbir şeyi okuyamaz', async () => {
    for (const p of [D, `${D}/events/yeni`, `${D}/network/current`, `${D}/students/s-ali`]) {
      await assertFails(getDoc(doc(db(null), p)));
    }
  });

  it('başka kurumun kullanıcısı bu kurumu göremez', async () => {
    const x = db('disKurum');
    for (const p of [D, `${D}/events/yeni`, `${D}/students/s-ali`, `${D}/devices/burda-B204`, `${D}/events/yeni/attendance/s-ali`]) {
      await assertFails(getDoc(doc(x, p)));
    }
    await assertFails(getDoc(doc(db('disOgrenci'), `${D}/events/yeni/attendance/s-ali`)));
    await assertFails(getDocs(query(collectionGroup(db('disOgrenci'), 'attendance'), where('instId', '==', 'dpu'), where('studentId', '==', 's-ali'))));
  });

  it('cihaz anahtarlarına kimse erişemez', async () => {
    for (const who of ['admin', 'kurum', 'b204', 'murat'] as const) {
      await assertFails(getDoc(doc(db(who), `${D}/deviceSecrets/burda-B204`)));
    }
    await assertFails(setDoc(doc(db('kurum'), `${D}/deviceSecrets/burda-B204`), { key: 'yeni', version: 2 }));
  });

  describe('öğrenci', () => {
    it('kendi kayıtlarını görür, başkasınınkini görmez', async () => {
      const ali = db('ali');
      await assertSucceeds(getDoc(doc(ali, `${D}/students/s-ali`)));
      await assertFails(getDoc(doc(ali, `${D}/students/s-veli`)));
      await assertSucceeds(getDoc(doc(ali, `${D}/events/yeni/attendance/s-ali`)));
      await assertFails(getDoc(doc(db('veli'), `${D}/events/yeni/attendance/s-ali`)));
      await assertSucceeds(getDocs(query(collectionGroup(ali, 'attendance'), where('instId', '==', 'dpu'), where('studentId', '==', 's-ali'))));
      await assertSucceeds(getDoc(doc(ali, `${D}/students/s-ali/courses/bm305`)));
    });

    it('listesinde olduğu etkinliği ve dersi görür', async () => {
      await assertSucceeds(getDoc(doc(db('ali'), `${D}/events/yeni`)));
      await assertFails(getDoc(doc(db('veli'), `${D}/events/yeni`)));
      await assertSucceeds(getDocs(query(collection(db('ali'), `${D}/events`), where('roster', 'array-contains', 's-ali'))));
      await assertSucceeds(getDoc(doc(db('ali'), `${D}/courses/bm305`)));
      await assertFails(getDoc(doc(db('ali'), `${D}/courses/bm303`)));
    });

    it('cihaz ağ bilgisini indirir, cihazları ve makbuz kaydını göremez', async () => {
      await assertSucceeds(getDoc(doc(db('ali'), `${D}/network/current`)));
      await assertFails(getDoc(doc(db('ali'), `${D}/devices/burda-B204`)));
      await assertFails(getDoc(doc(db('ali'), `${D}/events/yeni/issued/k`)));
    });

    it('yoklama yazamaz, telefonlarını değiştiremez', async () => {
      await assertFails(setDoc(doc(db('veli'), `${D}/events/yeni/attendance/s-veli`), { instId: 'dpu', studentId: 's-veli', source: 'app', editedBy: 'u-veli' }));
      await assertFails(setDoc(doc(db('veli'), `${D}/events/yeni/attendance/s-veli`), { instId: 'dpu', studentId: 's-veli', source: 'manual', editedBy: 'u-veli' }));
      await assertFails(updateDoc(doc(db('ali'), `${D}/events/yeni/attendance/s-ali`), { status: 'present', editedBy: 'u-ali' }));
      await assertFails(updateDoc(doc(db('ali'), `${D}/students/s-ali`), { phones: [] }));
    });

    it('kendi adına "Öğretmene bildir" açar', async () => {
      await assertSucceeds(setDoc(doc(db('ali'), `${D}/events/yeni/requests/s-ali`), { reason: 'cannot-connect', note: 'Ön sıradaydım', status: 'open' }));
      await assertFails(setDoc(doc(db('ali'), `${D}/events/yeni/requests/s-veli`), { reason: 'cannot-connect', status: 'open' }));
      await assertFails(setDoc(doc(db('veli'), `${D}/events/yeni/requests/s-veli`), { reason: 'cannot-connect', status: 'closed' }));
      await assertFails(setDoc(doc(db('veli'), `${D}/events/yeni/requests/s-veli`), { reason: 'baska', status: 'open' }));
      await assertFails(setDoc(doc(db('veli'), `${D}/events/yeni/requests/s-veli`), { reason: 'excuse', note: 'x'.repeat(501), status: 'open' }));
      // İkinci istek (üzerine yazma) ve kendi isteğini kapatma olmaz.
      await assertFails(setDoc(doc(db('ali'), `${D}/events/yeni/requests/s-ali`), { reason: 'excuse', status: 'open' }));
      await assertFails(updateDoc(doc(db('ali'), `${D}/events/yeni/requests/s-ali`), { status: 'closed', closedBy: 'u-ali' }));
    });
  });

  describe('öğretmen', () => {
    it('kendi dersini yönetir, başkasınınkine dokunamaz', async () => {
      const m = db('murat');
      await assertSucceeds(getDoc(doc(m, `${D}/courses/bm305`)));
      await assertSucceeds(updateDoc(doc(m, `${D}/courses/bm305`), { name: 'Nesnelerin İnterneti' }));
      await assertFails(getDoc(doc(m, `${D}/courses/bm303`)));
      // Başkasının dersine kendini ekleyemez.
      await assertFails(updateDoc(doc(m, `${D}/courses/bm303`), { instructorUids: ['u-kemal', 'u-murat'] }));
      await assertSucceeds(setDoc(doc(m, `${D}/courses/bm305/enrollments/s-veli`), { instId: 'dpu', studentId: 's-veli', status: 'active' }));
      await assertFails(setDoc(doc(m, `${D}/courses/bm305/enrollments/s-veli`), { instId: 'baska', studentId: 's-veli' }));
      await assertFails(deleteDoc(doc(m, `${D}/courses/bm305/enrollments/s-ali`)));
    });

    it('oturumun cihaz listesini, öğrenci listesini, saatlerini ve durumunu yazamaz; oturum açamaz', async () => {
      const m = db('murat');
      const p = `${D}/events/yeni`;
      await assertSucceeds(updateDoc(doc(m, p), { title: 'Nesnelerin İnterneti', note: 'Lab' }));
      await assertFails(updateDoc(doc(m, p), { deviceIds: ['burda-A201'] }));
      await assertFails(updateDoc(doc(m, p), { roster: ['s-ali', 's-veli'] }));
      await assertFails(updateDoc(doc(m, p), { endAt: Timestamp.fromMillis(now + 9 * HOUR) }));
      await assertFails(updateDoc(doc(m, p), { status: 'open' }));
      await assertFails(updateDoc(doc(db('kurum'), p), { deviceIds: [] }));
      await assertFails(
        setDoc(doc(m, `${D}/events/sahte`), {
          courseId: 'bm305', departmentId: 'bm', instructorUids: ['u-murat'], deviceIds: ['burda-B204'], roster: ['s-ali'],
          startAt: Timestamp.fromMillis(now), endAt: Timestamp.fromMillis(now + HOUR), status: 'planned',
        }),
      );
    });

    it('yoklamayı gerekçeyle düzeltir; makbuzu, saati ve kaynağı değiştiremez', async () => {
      const m = db('murat');
      const p = `${D}/events/yeni/attendance/s-ali`;
      await assertSucceeds(getDoc(doc(m, p)));
      await assertSucceeds(updateDoc(doc(m, p), { status: 'excused', reason: 'belgeli', editedBy: 'u-murat' }));
      await assertFails(updateDoc(doc(m, p), { status: 'present', editedBy: 'u-kemal' }));
      await assertFails(updateDoc(doc(m, p), { receipt: { tag: 'sahte' }, editedBy: 'u-murat' }));
      await assertFails(updateDoc(doc(m, p), { deviceTime: Timestamp.now(), editedBy: 'u-murat' }));
      await assertFails(updateDoc(doc(m, p), { source: 'manual', editedBy: 'u-murat' }));
      await assertFails(deleteDoc(doc(m, p)));
      await assertFails(updateDoc(doc(db('kemal'), p), { status: 'absent', editedBy: 'u-kemal' }));
    });

    it('"Öğretmene bildir" isteğini görür ve kapatır; isteği değiştiremez', async () => {
      const p = `${D}/events/yeni/requests/s-ali`;
      await env.withSecurityRulesDisabled(async (ctx) => {
        await setDoc(doc(ctx.firestore() as unknown as Firestore, p), { reason: 'cannot-connect', note: null, status: 'open' });
      });
      const m = db('murat');
      await assertSucceeds(getDoc(doc(m, p)));
      await assertFails(getDoc(doc(db('kemal'), p)));
      await assertFails(updateDoc(doc(m, p), { status: 'closed', closedBy: 'u-kemal' }));
      await assertFails(updateDoc(doc(m, p), { status: 'gone', closedBy: 'u-murat' }));
      await assertFails(updateDoc(doc(m, p), { reason: 'excuse', status: 'closed', closedBy: 'u-murat' }));
      await assertFails(updateDoc(doc(db('kemal'), p), { status: 'closed', closedBy: 'u-kemal' }));
      await assertSucceeds(updateDoc(doc(m, p), { status: 'fixed', closedBy: 'u-murat', closedAt: Timestamp.now() }));
      await assertFails(updateDoc(doc(m, p), { status: 'closed', closedBy: 'u-murat' })); // kapanmış istek yeniden kapanmaz
      await assertFails(deleteDoc(doc(m, p)));
    });

    it('elle kayıt açar ama makbuzlu kayıt taklit edemez', async () => {
      const m = db('murat');
      const p = `${D}/events/yeni/attendance/s-veli`;
      await assertSucceeds(setDoc(doc(m, p), { instId: 'dpu', studentId: 's-veli', source: 'manual', status: 'present', reason: 'telefonu yok', editedBy: 'u-murat' }));
      await assertFails(setDoc(doc(m, `${D}/events/yeni/attendance/s-x`), { instId: 'dpu', studentId: 's-x', source: 'app', editedBy: 'u-murat' }));
      await assertFails(setDoc(doc(m, `${D}/events/yeni/attendance/s-y`), { instId: 'dpu', studentId: 's-y', source: 'manual', receipt: { tag: 'x' }, editedBy: 'u-murat' }));
    });

    it('kurumda süre yazılı değilse 14 gün geçerlidir; null sınır koymaz', async () => {
      const p = `${D}/events/eski/attendance/s-ali`;
      const fix = (c: string) => updateDoc(doc(db(c), p), { status: 'excused', reason: 'x', editedBy: `u-${c}` });
      await env.withSecurityRulesDisabled(async (ctx) => {
        await setDoc(doc(ctx.firestore() as unknown as Firestore, D), { name: 'DPÜ' });
      });
      await assertFails(fix('murat')); // 30 gün önce: 14 günü geçti
      await env.withSecurityRulesDisabled(async (ctx) => {
        await setDoc(doc(ctx.firestore() as unknown as Firestore, D), { name: 'DPÜ', editWindowDays: null });
      });
      await assertSucceeds(fix('murat'));
    });

    it('düzeltme süresi geçince düzeltemez; bölüm yöneticisi düzeltir', async () => {
      const p = `${D}/events/eski/attendance/s-ali`;
      await assertFails(updateDoc(doc(db('murat'), p), { status: 'excused', editedBy: 'u-murat' }));
      await assertSucceeds(updateDoc(doc(db('bolumBM'), p), { status: 'excused', editedBy: 'u-bolumBM' }));
      await assertFails(updateDoc(doc(db('bolumEE'), p), { status: 'excused', editedBy: 'u-bolumEE' }));
    });

    it('öğrenci belgesini ve cihaz anahtarını göremez', async () => {
      await assertFails(getDoc(doc(db('murat'), `${D}/students/s-ali`)));
      await assertSucceeds(getDoc(doc(db('murat'), `${D}/events/yeni/issued/k`)));
    });
  });

  it('danışman yalnızca kendi öğrencisini ve devam özetini görür', async () => {
    const d = db('danisman');
    await assertSucceeds(getDoc(doc(d, `${D}/students/s-ali`)));
    await assertSucceeds(getDoc(doc(d, `${D}/students/s-ali/courses/bm305`)));
    await assertFails(getDoc(doc(d, `${D}/students/s-veli`)));
    await assertFails(updateDoc(doc(d, `${D}/events/yeni/attendance/s-ali`), { status: 'absent', editedBy: 'u-danisman' }));
  });

  describe('cihaz', () => {
    it('yalnızca kendi durum alanlarını günceller', async () => {
      await assertSucceeds(updateDoc(doc(db('b204'), `${D}/devices/burda-B204`), { lastSeenAt: Timestamp.now(), issued: 12 }));
      await assertFails(updateDoc(doc(db('b204'), `${D}/devices/burda-B204`), { roomId: 'A201' }));
      await assertFails(updateDoc(doc(db('b204'), `${D}/devices/burda-B204`), { enabled: true, disabledAt: null }));
      await assertFails(updateDoc(doc(db('b204'), `${D}/devices/burda-A201`), { lastSeenAt: Timestamp.now() }));
    });

    it('kendi etkinliğini okur, makbuz kaydı yazar, yoklama yazamaz', async () => {
      await assertSucceeds(getDoc(doc(db('b204'), `${D}/events/yeni`)));
      await assertFails(getDoc(doc(db('a201'), `${D}/events/yeni`)));
      await assertSucceeds(setDoc(doc(db('b204'), `${D}/events/yeni/issued/k2`), { deviceId: 'burda-B204', deviceTime: Timestamp.now() }));
      await assertFails(setDoc(doc(db('a201'), `${D}/events/yeni/issued/k3`), { deviceId: 'burda-A201' }));
      await assertFails(setDoc(doc(db('b204'), `${D}/events/yeni/issued/k4`), { deviceId: 'burda-A201' }));
      await assertFails(setDoc(doc(db('b204'), `${D}/events/yeni/attendance/s-veli`), { instId: 'dpu', studentId: 's-veli', source: 'manual', editedBy: 'burda-B204' }));
    });
  });

  describe('yöneticiler', () => {
    it('kurum yöneticisi cihaz ve öğrenci açar, telefonlara dokunamaz', async () => {
      const k = db('kurum');
      await assertSucceeds(setDoc(doc(k, `${D}/devices/burda-C1`), { name: 'burda-C1', enabled: true }));
      await assertSucceeds(getDoc(doc(k, `${D}/devices/burda-B204`)));
      await assertSucceeds(setDoc(doc(k, `${D}/students/s-yeni`), { no: '3' }));
      await assertFails(setDoc(doc(k, `${D}/students/s-yeni2`), { no: '4', phones: [{ keyId: 'k' }] }));
      await assertFails(updateDoc(doc(k, `${D}/students/s-ali`), { phones: [] }));
      await assertFails(updateDoc(doc(k, `${D}/students/s-ali`), { authUids: ['u-baskasi'] }));
      await assertFails(updateDoc(doc(k, `${D}/students/s-ali`), { phoneKeyIds: ['sahte'] }));
      await assertSucceeds(updateDoc(doc(k, `${D}/students/s-ali`), { advisorUid: 'u-baska-hoca' }));
    });

    it('bölüm yöneticisi yalnızca kendi bölümünün öğrencisini açar ve düzenler', async () => {
      await env.withSecurityRulesDisabled(async (ctx) => {
        const f = ctx.firestore() as unknown as Firestore;
        await setDoc(doc(f, `${D}/students/s-bm`), { no: '10', departmentId: 'bm' });
        await setDoc(doc(f, `${D}/students/s-ee`), { no: '11', departmentId: 'ee' });
      });
      const b = db('bolumBM');
      await assertSucceeds(updateDoc(doc(b, `${D}/students/s-bm`), { advisorUid: 'u-danisman' }));
      await assertFails(updateDoc(doc(b, `${D}/students/s-ee`), { advisorUid: 'u-danisman' }));
      await assertFails(updateDoc(doc(b, `${D}/students/s-bm`), { departmentId: 'ee' })); // başka bölüme taşıyamaz
      await assertSucceeds(setDoc(doc(b, `${D}/students/s-bm2`), { no: '12', departmentId: 'bm' }));
      await assertFails(setDoc(doc(b, `${D}/students/s-ee2`), { no: '13', departmentId: 'ee' }));
      await assertSucceeds(updateDoc(doc(db('kurum'), `${D}/students/s-ee`), { departmentId: 'bm' }));
    });

    it('aynı kimlikle açılan ikinci ders öncekini ezmez; dersin düzenlenmesi geçer', async () => {
      const p = `${D}/courses/bm309-2027-bahar`;
      const yeni = (who: string) => ({ code: 'BM309', departmentId: 'bm', instructorUids: ['u-murat'], createdBy: `u-${who}`, updatedAt: Timestamp.now() });
      // Gerçekten aynı anda: panel ikisinde de "ders yok" görmüş, ikisi de yazıyor.
      for (let i = 0; i < 10; i++) {
        const who = ['murat', 'kurum', 'bolumBM'];
        const r = await Promise.allSettled(who.map((w) => setDoc(doc(db(w), `${p}${i}`), yeni(w))));
        const won = who.filter((_, k) => r[k].status === 'fulfilled');
        assert.equal(won.length, 1);
        assert.equal((await getDoc(doc(db('kurum'), `${p}${i}`))).data()!.createdBy, `u-${won[0]}`);
      }
      await assertSucceeds(setDoc(doc(db('murat'), p), yeni('murat')));
      await assertFails(setDoc(doc(db('kurum'), p), yeni('kurum')));
      await assertFails(updateDoc(doc(db('murat'), p), { createdBy: 'u-kemal' }));
      await assertFails(updateDoc(doc(db('kurum'), p), { createdBy: deleteField() }));
      await assertSucceeds(updateDoc(doc(db('kurum'), p), { name: 'Mobil', instructorUids: ['u-kemal'], updatedAt: Timestamp.now() }));
      // createdBy'ı olmayan eski ders: düzenlenir ama üstüne ders açılamaz.
      await assertSucceeds(updateDoc(doc(db('murat'), `${D}/courses/bm305`), { schedule: [], updatedAt: Timestamp.now() }));
      await assertFails(setDoc(doc(db('murat'), `${D}/courses/bm305`), yeni('murat')));
    });

    it('kurumu yalnızca sistem yöneticisi açar', async () => {
      await assertSucceeds(setDoc(doc(db('admin'), 'institutions/yeni'), { name: 'Yeni' }));
      await assertFails(setDoc(doc(db('kurum'), 'institutions/yeni2'), { name: 'Yeni' }));
      await assertFails(deleteDoc(doc(db('admin'), D)));
    });
  });

  describe('kişiler (members)', () => {
    const uye = (uid: string) => `${D}/members/${uid}`;
    /** Belirtecinde kurum yöneticisi yazan kullanıcı; üyelik belgesi ayrıdır. */
    const yonetici = (uid: string) => env.authenticatedContext(uid, { inst: 'dpu', roles: ['inst_admin', 'instructor'] }).firestore() as unknown as Firestore;
    const yoneticiler = async (...uids: string[]) => {
      await env.withSecurityRulesDisabled(async (ctx) => {
        const f = ctx.firestore() as unknown as Firestore;
        await Promise.all(uids.map((u) => setDoc(doc(f, uye(u)), { name: u, email: `${u}@dpu.test`, roles: ['inst_admin', 'instructor'], departmentIds: [] })));
      });
    };
    const kalan = async () => {
      const s = await getDocs(collection(db('admin'), `${D}/members`));
      return s.docs.filter((d) => (d.data().roles ?? []).includes('inst_admin')).length;
    };

    beforeEach(async () => {
      await yoneticiler('u-y1', 'u-y2');
      await env.withSecurityRulesDisabled((ctx) => setDoc(doc(ctx.firestore() as unknown as Firestore, uye('u-murat')), { name: 'Murat', roles: ['instructor'], departmentIds: ['bm'] }));
    });

    it('yönetici başkasını düzenler, yönetici yapar, yöneticiliğini alır, çıkarır', async () => {
      const y = yonetici('u-y1');
      await assertSucceeds(updateDoc(doc(y, uye('u-murat')), { name: 'Dr. Murat', updatedAt: Timestamp.now() }));
      await assertSucceeds(updateDoc(doc(y, uye('u-murat')), { roles: ['inst_admin', 'instructor'], updatedAt: Timestamp.now() }));
      await assertSucceeds(updateDoc(doc(y, uye('u-murat')), { roles: ['instructor'], departmentIds: [], updatedAt: Timestamp.now() }));
      await assertSucceeds(deleteDoc(doc(y, uye('u-murat'))));
      await assertSucceeds(updateDoc(doc(y, uye('u-y2')), { roles: ['advisor'] }));
    });

    it('kendi adını ve öteki rollerini değiştirir; kendi yöneticiliğini kaldıramaz, kendini çıkaramaz', async () => {
      const y = yonetici('u-y1');
      await assertSucceeds(updateDoc(doc(y, uye('u-y1')), { name: 'Yeni ad', updatedAt: Timestamp.now() }));
      await assertSucceeds(updateDoc(doc(y, uye('u-y1')), { roles: ['inst_admin', 'dept_admin'], departmentIds: ['bm'] }));
      await assertFails(updateDoc(doc(y, uye('u-y1')), { roles: ['instructor'] }));
      await assertFails(updateDoc(doc(y, uye('u-y1')), { roles: [] }));
      await assertFails(updateDoc(doc(y, uye('u-y1')), { roles: deleteField() }));
      await assertFails(updateDoc(doc(y, uye('u-y1')), { roles: { inst_admin: true } })); // claims.ts yalnız listeyi rol sayar
      await assertFails(setDoc(doc(y, uye('u-y1')), { name: 'Rolsüz' }));
      await assertFails(deleteDoc(doc(y, uye('u-y1'))));
      const b = writeBatch(y); // tek yazımda öteki yöneticiyi alıp kendini de bırakamaz
      b.update(doc(y, uye('u-y2')), { roles: ['instructor'] });
      b.delete(doc(y, uye('u-y1')));
      await assertFails(b.commit());
    });

    it('çıkarılan ya da yöneticiliği alınan kişi, belirteci sürse de yazamaz', async () => {
      const y = yonetici('u-y2');
      await assertSucceeds(updateDoc(doc(yonetici('u-y1'), uye('u-y2')), { roles: ['instructor'] }));
      await assertFails(deleteDoc(doc(y, uye('u-y1'))));
      await assertFails(updateDoc(doc(y, uye('u-y2')), { roles: ['inst_admin'] }));
      await assertSucceeds(deleteDoc(doc(yonetici('u-y1'), uye('u-y2'))));
      await assertFails(updateDoc(doc(y, uye('u-murat')), { name: 'x' }));
      await assertFails(setDoc(doc(y, uye('u-y2')), { name: 'Geri', roles: ['inst_admin'] }));
    });

    it('aynı anda birbirini çıkaran ya da rolünü alan yöneticilerden en az biri kalır', async () => {
      const [y1, y2, y3] = ['u-y1', 'u-y2', 'u-y3'].map(yonetici);
      const cikar = (y: Firestore, uid: string) => deleteDoc(doc(y, uye(uid)));
      const rolAl = (y: Firestore, uid: string) => updateDoc(doc(y, uye(uid)), { roles: ['instructor'] });
      // Kural öteki yöneticinin de yazdığı belgeyi okur; emulator'de ikisi kilitlenip ikisi birden de reddedilebilir (~2 sn).
      for (const [a, b] of [[cikar, cikar], [rolAl, cikar], [rolAl, rolAl]]) {
        await yoneticiler('u-y1', 'u-y2');
        const r = await Promise.allSettled([a(y1, 'u-y2'), b(y2, 'u-y1')]);
        const ok = r.filter((x) => x.status === 'fulfilled').length;
        assert.ok(ok <= 1);
        assert.equal(await kalan(), 2 - ok);
      }
      await yoneticiler('u-y1', 'u-y2', 'u-y3');
      await Promise.allSettled([cikar(y1, 'u-y2'), rolAl(y2, 'u-y3'), cikar(y3, 'u-y1')]);
      assert.ok((await kalan()) >= 1);
    });

    it('toplu yazım kuralın belge okuma sınırına takılmaz', async () => {
      const y = yonetici('u-y1');
      const b = writeBatch(y);
      for (let i = 0; i < 40; i++) b.set(doc(y, uye(`u-toplu${i}`)), { name: `${i}`, roles: ['instructor'], departmentIds: [] });
      await assertSucceeds(b.commit());
    });

    it('sistem yöneticisi hepsini yapar; öteki roller ve başka kurum yazamaz', async () => {
      const a = db('admin');
      await assertSucceeds(setDoc(doc(a, uye('u-admin')), { name: 'Yönetici', roles: ['inst_admin'] }));
      await assertSucceeds(updateDoc(doc(a, uye('u-admin')), { roles: ['instructor'] }));
      await assertSucceeds(deleteDoc(doc(a, uye('u-admin'))));
      for (const who of ['murat', 'bolumBM', 'danisman', 'ali', 'b204', 'disKurum'] as const) {
        await assertFails(updateDoc(doc(db(who), uye('u-murat')), { name: 'x' }));
        await assertFails(deleteDoc(doc(db(who), uye('u-y1'))));
      }
      await assertSucceeds(getDocs(collection(db('murat'), `${D}/members`))); // okuma değişmedi
      await assertFails(getDocs(collection(db('ali'), `${D}/members`)));
    });
  });
});
