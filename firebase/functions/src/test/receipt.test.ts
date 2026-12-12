import assert from 'node:assert/strict';
import { generateKeyPairSync, sign } from 'node:crypto';
import { describe, it } from 'node:test';

import { eventKey, expectedTag, parseReceipt, phoneKeyId, phoneSigValid, signedText, tagMatches, type Receipt } from '../receipt.js';

// Python'daki bağımsız doğrulayıcıyla (firmware'in gerçek makbuzlarına karşı tutan) üretilmiş vektör.
const VECTOR_KEY = Buffer.from(Array.from({ length: 32 }, (_, i) => i));
const VECTOR: Receipt = {
  v: 1,
  kv: 3,
  deviceId: 'esp-a1b2c3',
  eventId: 'bm305-2026-12-08',
  nonce: '00112233445566778899aabbccddeeff',
  deviceTime: 1797083043036,
  timeSource: 'manual',
  phoneKeyId: '80c632a6a03d6f0a396f7701916746b8',
  phoneSig: 'MEYCIQCBQx60puwrmnRA5CTiIQCuYnP7CIb3TPOhvpQSK5/uKwIhAKRfwCpimEXpDrKpQfrN4j3hNx7/Jow6F2YjwbEsvW46',
  tag: 'COZmQkFC2V8HKecTlOQ6rJNf9s8wvIQSmDVAP/YoD7A=',
};

// 2026-12-12'de iPhone 17 Pro'nun Secure Enclave'iyle alınan gerçek makbuzun açık kısmı (anahtar ve imza gizli değil).
const IPHONE_POINT = Buffer.from('BFBy/XWApjyepvJM99gqSla2GwE2qH5N/NdLeCBjUlpFwuQfS3cVQJI2J8u4Z14thiwbLjAkMByp//ROvOE5lt4=', 'base64');
const IPHONE_RECEIPT: Receipt = {
  ...VECTOR,
  kv: 1,
  deviceId: 'esp-f640d4',
  eventId: 'faz0-test',
  nonce: 'd706fd8749b1c9e166224a650f8784ea',
  deviceTime: 1797083043036,
};

describe('makbuz etiketi', () => {
  it('firmware ile aynı ders anahtarını türetir', () => {
    assert.equal(eventKey(VECTOR_KEY, VECTOR.eventId).toString('hex'), '72af1326055f5d24a7342bd805f150711245a89176cc454ed6cc8ea455e41499');
  });

  it('firmware ile aynı etiketi üretir', () => {
    assert.equal(expectedTag(VECTOR_KEY, VECTOR), VECTOR.tag);
    assert.ok(tagMatches(VECTOR_KEY, VECTOR));
  });

  it('herhangi bir alan değişince etiket tutmaz', () => {
    const changes: Partial<Receipt>[] = [
      { kv: 4 },
      { deviceId: 'esp-ffffff' },
      { eventId: 'bm305-2026-12-15' },
      { nonce: 'ffffffffffffffffffffffffffffffff' },
      { deviceTime: VECTOR.deviceTime + 1 },
      { timeSource: 'ntp' },
      { phoneKeyId: '00000000000000000000000000000000' },
      { phoneSig: 'YmFza2E=' },
    ];
    for (const c of changes) assert.equal(tagMatches(VECTOR_KEY, { ...VECTOR, ...c }), false, JSON.stringify(c));
    assert.equal(tagMatches(Buffer.alloc(32), VECTOR), false);
  });
});

describe('telefon imzası', () => {
  it('iPhone anahtarının kimliğini uygulamayla aynı hesaplar', () => {
    assert.equal(phoneKeyId(IPHONE_POINT), '80c632a6a03d6f0a396f7701916746b8');
  });

  it("gerçek bir Secure Enclave imzasını doğrular", () => {
    assert.ok(phoneSigValid(IPHONE_POINT, IPHONE_RECEIPT));
    assert.equal(phoneSigValid(IPHONE_POINT, { ...IPHONE_RECEIPT, deviceTime: IPHONE_RECEIPT.deviceTime + 1 }), false);
    assert.equal(phoneSigValid(IPHONE_POINT, { ...IPHONE_RECEIPT, nonce: '0'.repeat(32) }), false);
  });

  it('Node ile üretilen anahtarla imzalar ve doğrular, başka anahtarı reddeder', () => {
    const a = generateKeyPairSync('ec', { namedCurve: 'prime256v1' });
    const b = generateKeyPairSync('ec', { namedCurve: 'prime256v1' });
    const point = (k: typeof a) => {
      const j = k.publicKey.export({ format: 'jwk' });
      return Buffer.concat([Buffer.from([4]), Buffer.from(j.x!, 'base64url'), Buffer.from(j.y!, 'base64url')]);
    };
    const sig = sign('sha256', Buffer.from(signedText(VECTOR)), { key: a.privateKey, dsaEncoding: 'der' }).toString('base64');
    assert.ok(phoneSigValid(point(a), { ...VECTOR, phoneSig: sig }));
    assert.equal(phoneSigValid(point(b), { ...VECTOR, phoneSig: sig }), false);
    assert.equal(phoneSigValid(Buffer.alloc(65), { ...VECTOR, phoneSig: sig }), false);
  });
});

describe('makbuz biçimi', () => {
  it('geçerli makbuzu kabul eder', () => {
    assert.deepEqual(parseReceipt({ ...VECTOR, extra: 1 }), VECTOR);
  });

  it('bozuk alanları sebebiyle reddeder', () => {
    const cases: [string, unknown][] = [
      ['receipt', null],
      ['v', { ...VECTOR, v: 2 }],
      ['kv', { ...VECTOR, kv: 0 }],
      ['deviceId', { ...VECTOR, deviceId: 'a/b' }],
      ['eventId', { ...VECTOR, eventId: '' }],
      ['nonce', { ...VECTOR, nonce: 'XYZ' }],
      ['deviceTime', { ...VECTOR, deviceTime: 12 }],
      ['timeSource', { ...VECTOR, timeSource: 'phone' }],
      ['phoneKeyId', { ...VECTOR, phoneKeyId: 'ABC' }],
      ['phoneSig', { ...VECTOR, phoneSig: 'x'.repeat(200) }],
      ['tag', { ...VECTOR, tag: 'kısa' }],
    ];
    for (const [field, input] of cases) {
      assert.throws(() => parseReceipt(input), { reason: `format:${field}` }, field);
    }
  });
});
