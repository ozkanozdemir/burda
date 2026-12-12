# burda firmware

ESP32-S3 N16R8 · PlatformIO · Arduino-ESP32 3.3 (ESP-IDF 5.5). Şu anki kapsam **Faz 0**: riskli kısmı kanıtlamak (PROJE.md §9).

> **Tasarım değişti (PROJE.md K17, 2026-12-12).** Cihaz artık yoklamayı kaydetmeyecek, telefona HMAC'li bir makbuz verecek; yoklamayı backend yazacak. Aşağıdaki `/api/checkin` ve cihazda imza doğrulama Faz 0'ın ölçüm kodudur. Faz 1'de `/api/token` ile değişecek.

## Faz 0'da ne var

| Parça | Dosya | Ne yapar |
|---|---|---|
| Yoklama ağı | `src/ap.cpp` | WPA2 SoftAP (`burda-TEST`), en çok 10 telefon. Her telefonun zaman çizelgesini tutar: bağlandı → IP aldı → hello → checkin → ayrıldı. Kayıttan `kick` ms (3 sn) sonra, kayıt bırakmayan telefonu bağlandıktan `idle` ms (10 sn) sonra düşürür. Art arda iki kez boşta düşürülen telefon 1 dakika boyunca bağlanır bağlanmaz düşürülür (ağı Ayarlar'da kayıtlı telefon, R5). MAC yalnızca RAM'de durur. |
| HTTP API | `src/api.cpp` | `esp_http_server`, 192.168.4.1:80. DNS ve captive portal yok. Soket dolunca en eski bağlantı kapanır (R2). |
| İmza | `src/verify.cpp` | ECDSA P-256 doğrulaması (mbedTLS). `bench` süreyi ölçer. |
| Okul ağı | `src/sta.cpp` | WPA2-Personal ya da eduroam (PEAP) denemesi: bağlanma süresi, RSSI, NTP, internetin gerçekten açık olup olmadığı (R8, K3). |
| Ayarlar | `src/settings.cpp` | NVS'te ağ adı, şifre, etkinlik, kick ve idle süreleri, verici gücü. |

**Faz 0'da olmayanlar:** LittleFS'e kayıt (kayıtlar RAM'de, yeniden başlatınca silinir), saat kaynağı (RTC), etkinlik penceresi (AP hep açık), kurum imzalı kimlik, Firebase. Bunlar Faz 1 ve 2'nin işi.

## Kurulum

```bash
cd firmware
pio run -t upload
pio device monitor
```

Kartı **UART (COM) portundan** bağlayın. Yalnızca yerel USB portu kullanılacaksa `platformio.ini`'deki `build_flags`'e `-DARDUINO_USB_CDC_ON_BOOT=1` ekleyin.

Açılışta kart ECDSA ölçümünü yapar ve durumu yazar. Seri monitörde `help` komutları listeler.

## Protokol (Faz 0)

Asıl protokol PROJE.md §3.3'te. Faz 0'da kurum imzalı kimlik henüz yok, bu yüzden telefon `studentId` ile kendi açık anahtarını doğrudan gönderir.

```
GET /api/hello
← { "deviceId": "esp-a1b2c3", "eventId": "faz0-test", "nonce": "<32 hex>",
    "deviceTime": 1765530000000 | null, "uptimeMs": 12345 }

POST /api/checkin   (Content-Type: application/json)
{ "studentId": "20231234", "eventId": "faz0-test", "nonce": "<hello'dan>",
  "clientTime": 1765530001234,
  "pubKey": "<base64>",      // isteğe bağlı
  "sig":    "<base64>" }     // isteğe bağlı
← 200 { "status": "ok" | "already", "recordNo": 7, "recordedAt": … | null,
        "deviceTime": … | null, "signed": true, "verifyMs": 38.2 }
← 4xx { "status": "error", "reason": "json" | "studentId" | "event" | "nonce" | "sig" | "body" }

GET /api/stats → sayaçlar ve süreler (ms)
```

- **Nonce** tek kullanımlıktır, 30 sn geçerlidir. Her checkin için önce hello çağrılır.
- **İmzalanan metin:** `deviceId|eventId|nonce|clientTime` (UTF-8). `clientTime` milisaniye cinsinden tam sayıdır ve ondalık olarak yazılır. SHA-256 ile ECDSA P-256, imza DER biçiminde.
  - iOS: `SecKeyCreateSignature(.ecdsaSignatureMessageX962SHA256)`, açık anahtar `SecKeyCopyExternalRepresentation` (65 bayt).
  - Android: `Signature.getInstance("SHA256withECDSA")`, açık anahtar `publicKey.encoded` (91 bayt SPKI).
- `pubKey` ve `sig` gönderilmezse kayıt yine alınır (`signed: false`), böylece bağlantı testi kripto kısmını beklemez. Gönderilir ve tutmazsa kayıt alınmaz.
- Uygulama cevabı aldıktan sonra ağı bırakır. Bırakmazsa cihaz `kick` ms sonra düşürür. Aynı etkinlikte tekrar gelen telefon `already` cevabını alır.

## Faz 0 ölçümleri

| Risk | Nasıl ölçülür | Nereye bakılır |
|---|---|---|
| R1 eşzamanlılık | 10+ telefon aynı anda yoklama verir. Önce `stats reset`. | `stats`: en çok aynı anda bağlı, bağlan→checkin ve bağlan→ayrıl süreleri. Her telefon için `[ap] -` satırı. |
| R2 arka plan trafiği | Telefonlar bağlıyken soketler dolmuyor mu? | `[api]` satırlarında zaman aşımı, `stats`'ta hello ve checkin sayısının bağlanma sayısına oranı. |
| R3 izinler | Asgari Flutter uygulamasıyla iOS ve Android'in güncel iki sürümü. | Telefon tarafında not alınır. iOS için `router on` ve `router off` ayrı ayrı denenir. |
| R8 okul ağı | `sta "<ağ>" <şifre>` ya da `eap eduroam <kimlik> <kullanıcı> <şifre>` | `[sta]` satırları: bağlanma süresi, NTP, `204` ya da web girişli ağ. |
| ECDSA süresi | `bench 50` | Ortalama doğrulama süresi. Gerçek telefonla `verifyMs`. |

**Uyarılar**
- Okul ağına bağlanınca AP o ağın kanalına geçer ve bağlı telefonlar kopar (R9). `sta` denemesini yoklama testiyle aynı anda yapmayın.
- `eap` komutu sunucu sertifikasını doğrulamaz. Kendi asıl şifreniz yerine deneme hesabı kullanın. Okul ağı bilgileri kaydedilmez.
- DHCP kira süresi 1 dakikaya indirildi. Varsayılan (120 dk, 100 adreslik havuz) kalabalık bir derste tükenirdi.
