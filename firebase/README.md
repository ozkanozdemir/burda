# burda Firebase

Proje `burda-yoklama` (Blaze, Firestore `europe-west3`). Şu anki kapsam: **`submitCheckin`** (PROJE.md §3.3, K17).

## Ne var

| Dosya | Ne yapar |
|---|---|
| `functions/src/receipt.ts` | Makbuzun biçimi, etiketi (HMAC-SHA256), telefon anahtarı kimliği ve ECDSA imzası. Firestore'a dokunmaz. |
| `functions/src/checkin.ts` | `submitCheckinCore`: makbuzu sırayla doğrular, yoklamayı tek kayıt olarak yazar (`ok`, `unlisted`, `already`). |
| `functions/src/index.ts` | `submitCheckin` callable Function (`europe-west3`). Ret sebebi `HttpsError.details.reason`. |
| `firestore.rules` | Şimdilik her istemciyi reddeder. Asıl kurallar PROJE.md §4'te, sıradaki iş. |

Doğrulama sırası ve ret sebepleri PROJE.md §3.3'te. Okunan belgeler: `institutions/{inst}/devices/{deviceId}`, `deviceSecrets/{deviceId}` (`key` base64, `version`), `events/{eventId}`, `students/{sid}` (`phones[].keyId`, `pubKey` 65 bayt base64, `removedAt`). Yazılan: `events/{eventId}/attendance/{sid}`. Çağıranın tokeninde `inst`, `sid` ve `roles: ["student"]` olmalı (custom claim'ler; `setClaims` sonra).

## Test

```bash
cd firebase/functions
npm install
npm test                # birim testleri: firmware'le aynı etiket, gerçek iPhone imzası, biçim
npm run test:emulator   # + Firestore emulator'üne karşı 13 senaryo
```

Etiket testi, firmware'e karşı doğrulanmış Python uygulamasıyla üretilen sabit bir vektör kullanır. İmza testi 2026-12-12'de iPhone 17 Pro'dan alınan gerçek makbuzun açık anahtarını ve imzasını kullanır.

`npm install` iki paketin (`protobufjs`, `@firebase/util`) kurulum betiğini engelleyebilir; ikisi de gerekmez.

## Uygulamayla uçtan uca (emulator)

`firebase.json` emulator'leri `0.0.0.0`'a açar; aynı WiFi'deki telefon Mac'in adresinden bağlanır. Proje kimliği `demo-burda` olduğu için gerçek projeye hiçbir şey gitmez. `scripts/seed-emulator.mjs` test öğrencisini (custom claim'leriyle), cihazı, anahtarını ve 4 saatlik bir etkinliği yazar; emulator adresleri yoksa çalışmaz. Adımlar: `app/README.md`.

`firebase-functions` 6'da tutuluyor: 7, kurulu Firebase CLI 14.4'ün emulator'ünde yüklenemiyor ("functions.config() has been removed").

## Yayın

Henüz yayınlanmadı. Yayın `firebase deploy --only functions` ile yapılır ve gerçek projeyi değiştirir.
