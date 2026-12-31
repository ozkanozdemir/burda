// submitCheckin'in işi (PROJE.md §3.3, K17): makbuzu doğrular, yoklamayı yazar.
// Firestore'u parametre olarak alır; emulator testleri bu fonksiyonu doğrudan çağırır.

import { FieldValue, Timestamp, type Firestore } from 'firebase-admin/firestore';

import { CheckinError, parseReceipt, phoneKeyId, phoneSigValid, tagMatches } from './receipt.js';

export const RECEIPT_TTL_MS = 48 * 3600 * 1000; // makbuz 48 saat geçerli
export const CLOCK_SKEW_MS = 5 * 60 * 1000; // cihaz saati sunucudan en çok bu kadar ileride olabilir
export const DEFAULT_OPEN_BEFORE_MIN = 10;

export interface Caller {
  uid: string;
  token: Record<string, unknown>;
}

export interface CheckinResult {
  status: 'ok' | 'unlisted' | 'already';
  recordedAt: number; // makbuzdaki cihaz saati (ms); "already" ise ilk kaydınki
}

interface Phone {
  keyId: string;
  pubKey: string; // 65 baytlık nokta, base64
  removedAt?: Timestamp;
}

const ms = (t: unknown): number | undefined => (t instanceof Timestamp ? t.toMillis() : undefined);

export async function submitCheckinCore(
  db: Firestore,
  caller: Caller | undefined,
  data: unknown,
  now = Date.now(),
): Promise<CheckinResult> {
  if (!caller) throw new CheckinError('auth', 'unauthenticated');
  const { inst, sid, roles } = caller.token;
  if (typeof inst !== 'string' || typeof sid !== 'string' || !Array.isArray(roles) || !roles.includes('student')) {
    throw new CheckinError('role', 'permission-denied');
  }

  const r = parseReceipt((data as { receipt?: unknown } | null)?.receipt);
  if (now - r.deviceTime > RECEIPT_TTL_MS) throw new CheckinError('expired', 'failed-precondition');
  if (r.deviceTime - now > CLOCK_SKEW_MS) throw new CheckinError('clock', 'failed-precondition');

  const instRef = db.doc(`institutions/${inst}`);
  const eventRef = instRef.collection('events').doc(r.eventId);
  const [deviceSnap, secretSnap, eventSnap, studentSnap] = await Promise.all([
    instRef.collection('devices').doc(r.deviceId).get(),
    instRef.collection('deviceSecrets').doc(r.deviceId).get(),
    eventRef.get(),
    instRef.collection('students').doc(sid).get(),
  ]);

  // Cihaz: devre dışı bırakılmadan önce verilmiş makbuz geçerlidir (telefonda bekleyen makbuzlar kaybolmasın).
  // Devre dışı ama ne zaman bırakıldığı bilinmiyorsa hiçbir makbuzu geçmez.
  const device = deviceSnap.data();
  if (!device) throw new CheckinError('device', 'failed-precondition');
  const disabledAt = ms(device.disabledAt);
  if (device.enabled === false && disabledAt === undefined) throw new CheckinError('device', 'failed-precondition');
  if (disabledAt !== undefined && r.deviceTime >= disabledAt) throw new CheckinError('device', 'failed-precondition');

  // Etkinlik: var, iptal edilmemiş, bu cihaz etkinliğin cihazlarından.
  const event = eventSnap.data();
  if (!event || event.status === 'cancelled') throw new CheckinError('event', 'failed-precondition');
  if (!Array.isArray(event.deviceIds) || !event.deviceIds.includes(r.deviceId)) {
    throw new CheckinError('device', 'failed-precondition');
  }

  // Etiket: cihazın güncel anahtar sürümüyle. Yenilenmiş anahtardan önceki makbuz reddedilir (R11).
  const secret = secretSnap.data();
  if (!secret || secret.version !== r.kv) throw new CheckinError('key', 'permission-denied');
  const key = Buffer.from(String(secret.key), 'base64');
  if (key.length !== 32 || !tagMatches(key, r)) throw new CheckinError('tag', 'permission-denied');

  // Hesap: öğrencinin güncel hesabı (K18). Yeni hesaba bağlanınca eski hesabın belirteci en çok bir saat
  // daha geçerli kalır; burada hemen reddedilir.
  const authUids = studentSnap.data()?.authUids;
  if (!Array.isArray(authUids) || !authUids.includes(caller.uid)) throw new CheckinError('account', 'permission-denied');

  // Telefon: bu öğrencinin, makbuz anında kaldırılmamış telefonu ve imzası tutuyor.
  const phones = (studentSnap.data()?.phones ?? []) as Phone[];
  const phone = phones.find((p) => p.keyId === r.phoneKeyId);
  const removedAt = ms(phone?.removedAt);
  if (!phone || (removedAt !== undefined && r.deviceTime >= removedAt)) throw new CheckinError('phone', 'permission-denied');
  const point = Buffer.from(phone.pubKey, 'base64');
  if (phoneKeyId(point) !== r.phoneKeyId || !phoneSigValid(point, r)) throw new CheckinError('sig', 'permission-denied');

  // Saat: etkinlik penceresinde (açılıştan bitişe).
  const startAt = ms(event.startAt);
  const endAt = ms(event.endAt);
  if (startAt === undefined || endAt === undefined) throw new CheckinError('event', 'failed-precondition');
  const openBefore = (typeof event.openBeforeMin === 'number' ? event.openBeforeMin : DEFAULT_OPEN_BEFORE_MIN) * 60_000;
  if (r.deviceTime < startAt - openBefore || r.deviceTime > endAt) throw new CheckinError('window', 'failed-precondition');

  const listed = Array.isArray(event.roster) && event.roster.includes(sid);
  const attRef = eventRef.collection('attendance').doc(sid);

  const fromReceipt = {
    deviceId: r.deviceId,
    deviceTime: Timestamp.fromMillis(r.deviceTime),
    timeSource: r.timeSource,
    receivedAt: FieldValue.serverTimestamp(),
    phoneKeyId: r.phoneKeyId,
    receipt: r,
  };

  // Öğrenci başına tek kayıt; ikinci makbuz (tekrar ya da iki cihazlı sınıf) "already" alır.
  return db.runTransaction(async (tx) => {
    const existing = await tx.get(attRef);
    if (existing.exists) {
      const x = existing.data()!;
      // Öğretmen makbuz gelmeden "Gelmedi" yaptıysa (ör. öğrencinin telefonu internetsizdi): makbuz öğrencinin
      // cihazın yanında olduğunu gösterir, kayıt makbuzla güncellenir, durum saatten hesaplanır. Düzeltme izine yazılır,
      // öğretmen listede görür ve isterse yeniden düzeltir.
      if (x.status === 'absent' && !x.receipt) {
        // Gerekçesi ve notu kayıttan silinir (izde duruyor): kalırsa ekranlar makbuzlu kaydı elle düzeltilmiş sanır.
        const gone = FieldValue.delete();
        tx.update(attRef, {
          ...fromReceipt,
          source: 'app',
          status: null,
          reason: gone,
          note: gone,
          editedBy: gone,
          editedAt: gone,
          flags: FieldValue.arrayUnion('receipt-after-absent'),
        });
        tx.create(attRef.collection('edits').doc(), { from: 'absent', to: null, reason: 'Makbuz geldi', by: 'system', at: FieldValue.serverTimestamp() });
        const wasListed = x.listed === true || listed;
        return { status: wasListed ? 'ok' : 'unlisted', recordedAt: r.deviceTime };
      }
      return { status: 'already', recordedAt: ms(x.deviceTime) ?? r.deviceTime };
    }
    tx.create(attRef, {
      instId: inst,
      studentId: sid,
      ...fromReceipt,
      listed,
      flags: listed ? [] : ['unlisted'],
      source: 'app',
      status: null,
      // Panel listede olmayan öğrenciyi adıyla gösterir ve Derse ekle'de kayda kopyalar;
      // öğretmen students belgesini okuyamaz (kurallar).
      no: studentSnap.data()?.no ?? null,
      name: studentSnap.data()?.name ?? null,
    });
    return { status: listed ? 'ok' : 'unlisted', recordedAt: r.deviceTime };
  });
}
