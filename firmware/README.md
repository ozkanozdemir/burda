# burda firmware

ESP32-S3 N16R8 · PlatformIO · Arduino-ESP32 3.3 (ESP-IDF 5.5). Şu anki kapsam **Faz 1 başlangıcı: makbuz protokolü** (PROJE.md §3.3, K17). Cihaz yoklamayı kaydetmez; telefona o derse ait, telefona bağlı, HMAC'li bir makbuz verir. Yoklamayı backend yazar.

## Ne var

| Parça | Dosya | Ne yapar |
|---|---|---|
| Yoklama ağı | `src/ap.cpp` | WPA2 SoftAP (`burda-TEST`), en çok 10 telefon. Her telefonun zaman çizelgesini tutar: bağlandı → IP aldı → hello → makbuz → ayrıldı. Makbuzdan `kick` ms (3 sn), makbuz almazsa bağlandıktan `idle` ms (10 sn) sonra düşürür. Art arda iki kez boşta düşürülen telefon 1 dakika boyunca bağlanır bağlanmaz düşürülür (ağı Ayarlar'da kayıtlı telefon, R5). MAC yalnızca RAM'de durur. |
| HTTP API | `src/api.cpp` | `esp_http_server`, 192.168.4.1:80. `/api/hello`, `/api/token`, `/api/event`, `/api/stats`. DNS ve captive portal yok. Soket dolunca en eski bağlantı kapanır (R2). |
| Makbuz | `src/token.cpp` | Cihaz anahtarı (`K_cihaz`, 32 bayt, NVS), ders anahtarı türetme ve makbuz etiketi (HMAC-SHA256). |
| Saat | `src/timekeep.cpp` | Saat kaynağı: `ntp` (okul ağı), `manual` (seri/USB) ya da `ticket` (öğretmenin yüklediği imzalı bilet). Saat yoksa makbuz verilmez. Yeniden başlatınca saat kaybolur, ilk yüklemeyle geri gelir; DS3231 gelince `rtc` eklenecek. |
| Makbuz kaydı | `src/store.cpp` | LittleFS'te verilen makbuzların yalnızca eklemeli kaydı: `eventId`, `phoneKeyId`, `deviceTime`. Öğrenci verisi yok (PROJE.md §5, yedek). |
| Okul ağı | `src/sta.cpp` | WPA2-Personal ya da eduroam (PEAP) denemesi: bağlanma süresi, RSSI, NTP, internetin gerçekten açık olup olmadığı (R8, K3). |
| Ayarlar | `src/settings.cpp` | NVS'te ağ adı, şifre, etkinlik, kick ve idle süreleri, verici gücü. |

**Henüz yok:** DS3231, dönemin etkinlikleri ve etkinlik penceresi (etkinlik şimdilik `event` komutuyla elle verilir, AP hep açık), admin sayfası, LED durumu, Firebase'e bağlanma. Bunlar Faz 1'in devamı ve Faz 2.

## Kurulum

```bash
cd firmware
pio run -t upload
pio device monitor
```

Kartı **UART (COM) portundan** bağlayın. Yalnızca yerel USB portu kullanılacaksa `platformio.ini`'deki `build_flags`'e `-DARDUINO_USB_CDC_ON_BOOT=1` ekleyin.

Makbuz verebilmesi için kartın anahtarı ve saati olmalı. Panelin kurulumda yapacağı iki adım şimdilik seri komutla yapılır:

```
key new            # anahtar üretir, NVS'e yazar, base64'ünü bir kez gösterir
time 1765540000    # unix saniye; Mac'te: date +%s
```

`key new` anahtarı yalnızca o an gösterir. Anahtar varken yeniden üretmek cihazı panelden yeniden kurulana kadar kullanılamaz yapar; bu yüzden `key new onay` ister (`kv` bir artar). Seri kayıtta ağ şifresi gösterilmez, şifre taşıyan komutlar (`ap`, `sta`, `eap`) şifresiz yansıtılır. `selftest` sahte bir telefon için makbuz üretir. `help` bütün komutları listeler.

## Protokol

```
GET /api/hello
← 200 { "deviceId": "esp-a1b2c3", "eventId": "faz0-test", "nonce": "<32 hex>",
        "deviceTime": 1765540000123, "timeSource": "manual" | "ntp" }
← 503 { "status": "error", "reason": "key" | "clock" }

POST /api/token   (Content-Type: application/json, Content-Length zorunlu)
{ "eventId": "faz0-test", "nonce": "<hello'dan>",
  "phoneKeyId": "<32 hex>", "phoneSig": "<base64 DER>" }
← 200 { "v": 1, "kv": 1, "deviceId", "eventId", "nonce", "deviceTime", "timeSource",
        "phoneKeyId", "phoneSig", "tag": "<base64>" }
← 4xx/503 { "status": "error",
            "reason": "json" | "body" | "event" | "nonce" | "phoneKeyId" | "phoneSig" | "key" | "clock" }

POST /api/event   (öğretmenin "Cihaza yükle"si; bileti backend deviceTicket imzalar)
{ "v": 1, "kv": 1, "deviceId": "esp-a1b2c3", "eventId": "bm305-2026-12-15-1000",
  "startAt": 1797310800000, "endAt": 1797317400000, "issuedAt": 1797309000000, "tag": "<base64>" }
← 200 { "status": "ok", "deviceId", "eventId", "startAt", "endAt", "issuedAt", "proof": "<base64>" }
← 4xx/503 { "status": "error", "reason": "json" | "body" | "format…" | "key" | "clock"
            | "device" | "kv" | "tag" | "ended" | "stale" }

GET /api/stats → sayaçlar ve süreler (ms), "issued": makbuz kaydı sayısı
```

- **Bilet** (`POST /api/event`): `tag = base64(HMAC-SHA256(K_cihaz, "evt1|kv|deviceId|eventId|startAt|endAt|issuedAt"))`, saatler epoch ms. Cihaz `deviceId`'nin kendisi, `kv`'nin güncel sürüm olduğuna (`device`, `kv`), etikete (`tag`, sabit zamanlı), dersin bitmediğine (`ended`), son kabul edilen biletten yeni olduğuna (`stale`; aynı bilet yeniden kabul edilir) ve biletin 15 dakikadan eski olmadığına (`stale`) bakar. Cihazın RTC'si yok, her açılışta saatsiz başlar: bilet doğrulanınca saat biletin `issuedAt`'ine kurulur (`timeSource: "ticket"`); saat geride kalmışsa ileri alınır, geri alınmaz. Böylece öğretmenin ilk yüklemesiyle cihaz makbuz verebilir hâle gelir. Kabul edilince oturum, saatleri ve biletin zamanı NVS'e yazılır; oturum değiştiyse nonce'lar silinir. Cevaptaki `proof = base64(HMAC-SHA256(K_cihaz, "ok1|kv|deviceId|eventId|issuedAt"))` yükleme onayıdır: telefon backend'e (`deviceLoaded`) iletir, backend cihazı ancak bu onay tutarsa oturuma ekler. Seri `event <id>` hâlâ çalışır (saatleri bilinmez).

- **Nonce** tek kullanımlıktır, 30 sn geçerlidir. Halkada 64 nonce durur; bir telefonun aynı anda en çok 4 bekleyen nonce'u olur, fazlası kendi en eskisinin yerine yazılır (tek telefon öteki telefonların nonce'larını silemez). Makbuz kaydı (`/issued.tsv`) 256 KB'ı geçince `/issued.old.tsv` olur, yenisi açılır. Cihaz hello anındaki saati ve kaynağını nonce'la birlikte saklar; makbuzdaki `deviceTime` budur.
- **phoneKeyId:** ham açık anahtarın (65 baytlık X9.63 noktası; Android'in 91 baytlık SPKI'sinin son 65 baytı) SHA-256 özetinin ilk 16 baytı, küçük harf hex. Cihaz yalnızca biçimi kontrol eder.
- **phoneSig:** telefonun `deviceId|eventId|nonce|deviceTime` metnini (UTF-8, `deviceTime` ondalık ms) kendi anahtarıyla imzalaması. ECDSA P-256 + SHA-256, DER, base64.
  - iOS: `SecKeyCreateSignature(.ecdsaSignatureMessageX962SHA256)`.
  - Android: `Signature.getInstance("SHA256withECDSA")`.
  - Cihaz imzayı **doğrulamaz**, yalnızca biçimini kontrol edip makbuza koyar.
- **Etiket:**
  ```
  K_ders = HMAC-SHA256(K_cihaz, "event|" + eventId)
  tag    = base64(HMAC-SHA256(K_ders, "v1|kv|deviceId|eventId|nonce|deviceTime|timeSource|phoneKeyId|phoneSig"))
  ```
  Alanlar makbuzdaki metin haliyle, `|` ile birleşir. `kv` anahtar sürümü, `deviceTime` ondalık ms.
- Aynı telefon aynı etkinlikte yeniden makbuz isteyebilir; cihaz yine verir, ikinci makbuz backend'de `already` alır.
- Uygulama makbuzu aldıktan sonra ağı bırakır. Bırakmazsa cihaz `kick` ms sonra düşürür.

## Ölçümler

| Risk | Nasıl ölçülür | Nereye bakılır |
|---|---|---|
| R1 eşzamanlılık | 10+ telefon aynı anda yoklama verir. Önce `stats reset`. | `stats`: en çok aynı anda bağlı, bağlan→makbuz ve bağlan→ayrıl süreleri. Her telefon için `[ap] -` satırı. |
| R2 arka plan trafiği | Telefonlar bağlıyken soketler dolmuyor mu? | `[api]` satırlarında zaman aşımı, `stats`'ta hello ve makbuz sayısının bağlanma sayısına oranı. |
| R3 izinler | Asgari Flutter uygulamasıyla iOS ve Android'in güncel iki sürümü. | Telefon tarafında not alınır. iOS için `router on` ve `router off` ayrı ayrı denenir. |
| R8 okul ağı | `sta "<ağ>" <şifre>` ya da `eap eduroam <kimlik> <kullanıcı> <şifre>` | `[sta]` satırları: bağlanma süresi, NTP, `204` ya da web girişli ağ. |

**Uyarılar**
- Okul ağına bağlanınca AP o ağın kanalına geçer ve bağlı telefonlar kopar (R9). `sta` denemesini yoklama testiyle aynı anda yapmayın.
- `eap` komutu sunucu sertifikasını doğrulamaz. Kendi asıl şifreniz yerine deneme hesabı kullanın. Okul ağı bilgileri kaydedilmez.
- DHCP kira süresi 1 dakikaya indirildi. Varsayılan (120 dk, 100 adreslik havuz) kalabalık bir derste tükenirdi.
- Saat yeniden başlatınca kaybolur; her açılıştan sonra `time` gerekir (DS3231 gelene kadar).
