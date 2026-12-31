# burda Firebase

Proje `burda-yoklama` (Blaze, Firestore `europe-west3`). Şu anki kapsam: **`submitCheckin`** (PROJE.md §3.3, K17).

## Ne var

| Dosya | Ne yapar |
|---|---|
| `functions/src/receipt.ts` | Makbuzun biçimi, etiketi (HMAC-SHA256), telefon anahtarı kimliği ve ECDSA imzası. Firestore'a dokunmaz. |
| `functions/src/checkin.ts` | `submitCheckinCore`: makbuzu sırayla doğrular, yoklamayı tek kayıt olarak yazar (`ok`, `unlisted`, `already`). Öğrencinin numarası ve adı kayda kopyalanır: öğretmen `students`'ı okuyamaz, panel *Listede yok* satırını ve *Derse ekle*'yi bununla gösterir. |
| `functions/src/index.ts` | Callable Function'lar (`submitCheckin`, `claimStudentNo`, `registerPhone`, `removePhone`, `provisionDevice`, `unlinkStudentAccount`, `today`, `deviceTicket`, `deviceLoaded`, `editEvent`, `inviteMember`) (`europe-west3`), ret sebebi `HttpsError.details.reason`. `setClaims*` Firestore tetikleyicileri. |
| `functions/src/phone.ts` | `registerPhone`: telefon anahtarını öğrenciye kaydeder; başka öğrencinin ya da kaldırılmış anahtarı reddeder. `removePhone`: telefonu kaldırır (`removedAt`). |
| `functions/src/admin.ts` | `provisionDevice` (cihaz anahtarı, IT numarası ve ağ adı `burda-007`, ağ şifresi, Auth hesabı, parola), `syncDeviceNetwork` (devre dışı cihazın ağı uygulamalara inmez) ve `unlinkStudentAccount` (yanlış numara). |
| `functions/src/ticket.ts` | `today` (bugünün dersleri ve yüklenmiş cihazların ağı), `deviceTicket` (öğretmenin *Cihaza yükle*'si: cihaz anahtarıyla imzalı bilet, oturuma yazmaz; cihaz başka bitmemiş oturumu tutuyorsa `busy`) ve `deviceLoaded` (cihazın imzalı yükleme onayını doğrular, cihazı oturuma ve oturumu cihaz belgesine yazar). |
| `functions/src/student.ts` | `claimStudentNo`: öğrenci numarasını hesaba bağlar, yoksa öğrenci açar; claim'leri hemen yazar. |
| `functions/src/plan.ts` | `planEvents`, `planEventsTerm`, `planEventsInstitution`, `buildRoster`: haftalık programdan dönemin oturumlarını ve katılımcı listelerini üretir (cihazsız; cihazı öğretmen yükler); yalnızca gelecekteki, elle düzenlenmemiş oturumların saatine dokunur, elle iptal edilen ya da taşınan dersin yerine ikinci oturum açmaz; tatil, dönem ya da arşiv yüzünden düşeni günü geri gelince yeniden açar (`heldBack`, `dayOff`; panelde `panel/src/plan.js` aynı kuraldır, biri değişirse öteki de değişir). |
| `functions/src/schedule.ts` | `editEvent`: tek oturumu taşır, iptal eder, telafi ya da ek oturum açar. |
| `functions/src/members.ts` | `inviteMember`: panel kullanıcısı davet eder; kullanılmış ama e-postası doğrulanmamış hesabı silip boş açar. `leaveCourses`: öğretmenliği biten kişiyi derslerinden çıkarır. |
| `functions/src/summarize.ts` | `closeEvents` (zamanlanmış) ve `summarize`: oturumları kapatır, sayıları ve öğrencilerin devam özetlerini yazar; kapanıştan sonra gelen kayıt ya da düzeltme yalnızca o öğrenciyi günceller. Yarıda kalan özeti (`summaryDue`) sonraki çalışma tamamlar. |
| `firestore.indexes.json` | Oturum sorguları (ders, sınıf ve öğrenci + başlangıç), öğrencinin kendi kayıtları ve yarıda kalan özetler için indeksler. |
| `functions/src/claims.ts` | Custom claim'lerin hesabı: `admins`, `members`, öğrencinin `authUids`'i ve cihazın `enabled`'ı. Rol kaybında belirteçleri iptal eder. |
| `firestore.rules` | Rol ve kurum kuralları (PROJE.md §4). `deviceSecrets` hiçbir istemciye açık değil; makbuzlu yoklamayı yalnızca `submitCheckin` yazar. |

Doğrulama sırası ve ret sebepleri PROJE.md §3.3'te. Okunan belgeler: `institutions/{inst}/devices/{deviceId}`, `deviceSecrets/{deviceId}` (`key` base64, `version`), `events/{eventId}`, `students/{sid}` (`phones[].keyId`, `pubKey` 65 bayt base64, `removedAt`). Yazılan: `events/{eventId}/attendance/{sid}`. Çağıranın tokeninde `inst`, `sid` ve `roles: ["student"]` olmalı (custom claim'ler; `setClaims` yazar).

## Test

```bash
cd firebase/functions
npm install
npm test                # birim testleri: firmware'le aynı etiket, gerçek iPhone imzası, biçim
npm run test:emulator   # + Firestore emulator'ünde submitCheckin, kurallar, setClaims, claimStudentNo, telefon, cihaz kurulumu, hesap ayırma, davet, planlama, telafi ve özet (toplam 227 test)
```

Etiket testi, firmware'e karşı doğrulanmış Python uygulamasıyla üretilen sabit bir vektör kullanır. İmza testi 2026-12-12'de iPhone 17 Pro'dan alınan gerçek makbuzun açık anahtarını ve imzasını kullanır.

`npm install` iki paketin (`protobufjs`, `@firebase/util`) kurulum betiğini engelleyebilir; ikisi de gerekmez.

## Uygulamayla uçtan uca (emulator)

`firebase.json` emulator'leri `0.0.0.0`'a açar; aynı WiFi'deki telefon Mac'in adresinden bağlanır. Proje kimliği `demo-burda` olduğu için gerçek projeye hiçbir şey gitmez. `scripts/seed-panel.mjs` panel ve *Cihaza yükle* için öğretmen hesabı (`ogretmen@burda.test` / `123456`) ve yoklamalar yazar (`panel/README.md`). `scripts/seed-emulator.mjs` test öğrencisini (custom claim'leriyle), cihazı, anahtarını ve 4 saatlik bir etkinliği yazar; emulator adresleri yoksa çalışmaz. Adımlar: `app/README.md`.

`firebase-functions` 6'da tutuluyor: 7, kurulu Firebase CLI 14.4'ün emulator'ünde yüklenemiyor ("functions.config() has been removed").

## Yayın

Son yayın 2026-12-31, `burda-yoklama`: kurallar, indeksler ve 21 Function (ilk yayın 2026-12-12).

```bash
firebase deploy --only firestore:rules,firestore:indexes,functions --project burda-yoklama
```

`summarize` hatada yeniden çağrılır (`retry`). Yeniden deneme bir işlevde ilk kez açılırken komut onay ister: terminalde elle çalıştırıp onaylayın. `--force` kullanmayın, işlev silme onayını da atlar. Yeni indeks eklendiyse önce `--only firestore:indexes` ile yayınlayın; durumu Firebase konsolunda "Enabled" olunca kalanını gönderin.

İlk 2. nesil yayında Eventarc'ın servis hesabı izinleri birkaç dakikada yayılır; tetikleyiciler ilk denemede `Permission denied while using the Eventarc Service Agent` ile düşerse birkaç dakika sonra yeniden yayınlayın. Artifact Registry temizleme politikası kurulu: `europe-west3`'teki 1 günden eski derleme imajları silinir (`firebase functions:artifacts:setpolicy --location europe-west3 --days 1`).
