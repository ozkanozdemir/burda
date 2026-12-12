# burda öğrenci uygulaması

Flutter, iOS ve Android. Şu anki kapsam **Faz 1: makbuz alma** (PROJE.md §3.3, K17). Uygulama sınıftaki cihaza bağlanır, telefona bağlı bir makbuz alır ve telefonda saklar. Makbuzu backend'e (`submitCheckin`) gönderme Faz 2'de. Asıl ekranlar Faz 4'te gelecek (`design/index.html`).

## Ne yapar

Tek ekran var: *Yoklama ver* düğmesi. Cihazın ağ adı ve şifresi *Cihaz* bölümünde. Öğrenci numarası cihaza gönderilmez.

1. **ağ:** Telefon cihazın ağına uygulama içinden bağlanır. Sistem onay penceresi çıkar.
2. **hello:** `GET /api/hello` ile nonce, cihaz saati ve etkinlik alınır. iOS katılmadan sonra IP'yi ~2 sn'de verdiği için istek 10 sn boyunca 500 ms zaman aşımıyla yeniden denenir.
3. **imza:** `deviceId|eventId|nonce|deviceTime` metni telefonun anahtarıyla imzalanır.
4. **makbuz:** `POST /api/token` ile makbuz alınır ve telefonda saklanır (en çok 50).
5. Ağ bırakılır.

Ekranda her adımın süresi, hello deneme sayısı ve cihazın ret sebebi (anahtar yok, saat yok, süre doldu…) görünür. *Telefonda bekleyen makbuz* satırındaki kopyala düğmesi makbuzları telefonun açık anahtarıyla birlikte JSON olarak verir; backend doğrulamasını elle denemek için.

| | Android | iOS |
|---|---|---|
| Bağlanma | `WifiNetworkSpecifier` + `requestNetwork`; süreç ağa bağlanır (`bindProcessToNetwork`) | `NEHotspotConfiguration`, `joinOnce = true` |
| Anahtar | Android Keystore, P-256, SPKI (91 bayt) | Secure Enclave, P-256, X9.63 (65 bayt). Simülatörde Secure Enclave yok, yazılım anahtarı kullanılır. |
| Kod | `android/app/src/main/kotlin/app/burda/burda/MainActivity.kt` | `ios/Runner/AppDelegate.swift` |

`phoneKeyId`, ham açık anahtarın (65 baytlık nokta; Android'de SPKI'nin son 65 baytı) SHA-256 özetinin ilk 16 baytıdır. Dart tarafı `lib/device.dart` (protokol ve makbuz saklama) ve `lib/main.dart` (ekran).

## Gereksinimler

- Android 10 (API 29) ve üstü.
- iOS 15 ve üstü (Podfile de 15'e çekilir). *Hotspot Configuration* yetkisi gerekir (`ios/Runner/Runner.entitlements`). Geliştirici ekibi `S4L8X2T3YX`.
- Cihazın anahtarı ve saati olmalı (`firmware/README.md`, `key new` ve `time`).

## Çalıştırma

```bash
fvm flutter run --release
```

Debug derlemesi iOS'ta yalnızca Flutter aracından başlatılabilir. Telefonda tek başına açmak için `--release` kullanın.

## Faz 0 ölçümlerinden notlar (R3)

- iPhone 17 Pro: ağa katılma ~4,5 sn (onaya dokunmak dahil), hello ~2,3 sn (IP gecikmesi), imza ~20 ms.
- Uygulama cevaptan ~36 ms sonra ağı kendisi bırakıyor.
- Ağ Ayarlar'da kayıtlıysa iPhone düşürülünce hemen geri geliyor; cihaz bunu 1 dakika engelliyor (R5).
