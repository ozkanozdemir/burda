// Makbuzun biçimi ve kriptografisi (PROJE.md §3.3, K17). Firestore'a dokunmaz; firmware/README.md ile aynı tanım.
//   K_ders = HMAC-SHA256(K_cihaz, "event|" + eventId)
//   tag    = base64(HMAC-SHA256(K_ders, "v1|kv|deviceId|eventId|nonce|deviceTime|timeSource|phoneKeyId|phoneSig"))
//   phoneSig: telefonun "deviceId|eventId|nonce|deviceTime" metnine ECDSA P-256 + SHA-256 imzası (DER, base64)
//   phoneKeyId: ham açık anahtarın (65 baytlık X9.63 noktası) SHA-256'sının ilk 16 baytı, hex

import { createHash, createHmac, createPublicKey, timingSafeEqual, verify } from 'node:crypto';

export type ErrorCode = 'unauthenticated' | 'permission-denied' | 'invalid-argument' | 'failed-precondition' | 'not-found';

/** Uygulamaya dönen sebep (`reason`) ve HTTPS hata kodu. */
export class CheckinError extends Error {
  constructor(
    readonly reason: string,
    readonly code: ErrorCode,
    /** Sebebe eşlik eden bilgi (ör. busy: cihazdaki öteki oturum); details'e reason'la birlikte konur. */
    readonly extra?: Record<string, unknown>,
  ) {
    super(reason);
  }
}

export interface Receipt {
  v: 1;
  kv: number;
  deviceId: string;
  eventId: string;
  nonce: string;
  deviceTime: number;
  timeSource: 'ntp' | 'manual' | 'rtc' | 'ticket';
  phoneKeyId: string;
  phoneSig: string;
  tag: string;
}

const HEX32 = /^[0-9a-f]{32}$/;
const ID = /^[A-Za-z0-9_-]{1,100}$/; // Firestore belge kimliği olarak güvenli
const B64 = /^[A-Za-z0-9+/]+={0,2}$/;
// ticket: RTC'siz cihaz saatini öğretmenin yüklediği imzalı biletin issuedAt'inden kurar (firmware/src/timekeep.cpp).
const TIME_SOURCES = new Set(['ntp', 'manual', 'rtc', 'ticket']);

/** Gelen nesneyi makbuz olarak doğrular. Fazla alan yok sayılır, eksik ya da bozuk alan reddedilir. */
export function parseReceipt(x: unknown): Receipt {
  const bad = (field: string) => new CheckinError(`format:${field}`, 'invalid-argument');
  if (typeof x !== 'object' || x === null) throw bad('receipt');
  const r = x as Record<string, unknown>;
  if (r.v !== 1) throw bad('v');
  if (!Number.isInteger(r.kv) || (r.kv as number) < 1 || (r.kv as number) > 255) throw bad('kv');
  if (typeof r.deviceId !== 'string' || !ID.test(r.deviceId)) throw bad('deviceId');
  if (typeof r.eventId !== 'string' || !ID.test(r.eventId)) throw bad('eventId');
  if (typeof r.nonce !== 'string' || !HEX32.test(r.nonce)) throw bad('nonce');
  if (!Number.isSafeInteger(r.deviceTime) || (r.deviceTime as number) < 1_700_000_000_000) throw bad('deviceTime');
  if (typeof r.timeSource !== 'string' || !TIME_SOURCES.has(r.timeSource)) throw bad('timeSource');
  if (typeof r.phoneKeyId !== 'string' || !HEX32.test(r.phoneKeyId)) throw bad('phoneKeyId');
  if (typeof r.phoneSig !== 'string' || r.phoneSig.length > 128 || !B64.test(r.phoneSig)) throw bad('phoneSig');
  if (typeof r.tag !== 'string' || r.tag.length !== 44 || !B64.test(r.tag)) throw bad('tag');
  return {
    v: 1,
    kv: r.kv as number,
    deviceId: r.deviceId,
    eventId: r.eventId,
    nonce: r.nonce,
    deviceTime: r.deviceTime as number,
    timeSource: r.timeSource as Receipt['timeSource'],
    phoneKeyId: r.phoneKeyId,
    phoneSig: r.phoneSig,
    tag: r.tag,
  };
}

export function eventKey(deviceKey: Buffer, eventId: string): Buffer {
  return createHmac('sha256', deviceKey).update(`event|${eventId}`).digest();
}

export function expectedTag(deviceKey: Buffer, r: Omit<Receipt, 'tag'>): string {
  const msg = ['v1', r.kv, r.deviceId, r.eventId, r.nonce, r.deviceTime, r.timeSource, r.phoneKeyId, r.phoneSig].join('|');
  return createHmac('sha256', eventKey(deviceKey, r.eventId)).update(msg).digest('base64');
}

/** Sabit zamanlı karşılaştırma. */
export function tagMatches(deviceKey: Buffer, r: Receipt): boolean {
  const a = Buffer.from(expectedTag(deviceKey, r), 'base64');
  const b = Buffer.from(r.tag, 'base64');
  return a.length === b.length && timingSafeEqual(a, b);
}

export function phoneKeyId(point: Buffer): string {
  return createHash('sha256').update(point).digest('hex').slice(0, 32);
}

/** Telefonun imzaladığı metin. */
export function signedText(r: Pick<Receipt, 'deviceId' | 'eventId' | 'nonce' | 'deviceTime'>): string {
  return `${r.deviceId}|${r.eventId}|${r.nonce}|${r.deviceTime}`;
}

// P-256 SubjectPublicKeyInfo başlığı; arkasından 65 baytlık nokta gelir.
const SPKI_P256 = Buffer.from('3059301306072a8648ce3d020106082a8648ce3d030107034200', 'hex');

export function phoneSigValid(point: Buffer, r: Receipt): boolean {
  if (point.length !== 65 || point[0] !== 0x04) return false;
  try {
    const key = createPublicKey({ key: Buffer.concat([SPKI_P256, point]), format: 'der', type: 'spki' });
    return verify('sha256', Buffer.from(signedText(r)), { key, dsaEncoding: 'der' }, Buffer.from(r.phoneSig, 'base64'));
  } catch {
    return false; // geçersiz nokta ya da bozuk imza
  }
}
