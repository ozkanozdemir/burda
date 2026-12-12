# burda öğrenci uygulaması

Flutter, iOS ve Android. Şu anki kapsam **Faz 0**: uygulamanın içinden sınıftaki cihaza bağlanıp imzalı yoklama bırakmak ve bunun süresini ölçmek (PROJE.md §9). Asıl ekranlar Faz 4'te gelecek (`design/index.html`).

## Ne yapar

Tek ekran var: öğrenci numarası ve *Yoklama ver* düğmesi. Cihazın ağ adı, şifresi ve *İmzalı gönder* ayarı *Cihaz* bölümünde.

1. **Ağ:** Telefon cihazın ağına uygulama içinden bağlanır. Sistem onay penceresi çıkar.
2. **hello:** `GET /api/hello` ile nonce alınır. İlk istekte iOS yerel ağ iznini sorar, bu yüzden istek 10 sn boyunca yeniden denenir.
3. **imza:** `deviceId|eventId|nonce|clientTime` metni telefonun anahtarıyla imzalanır.
4. **checkin:** `POST /api/checkin` ile kayıt bırakılır.
5. Ağ bırakılır.

Her adımın süresi ekranda görünür. Cihazdaki doğrulama süresi de gösterilir. Kopyala düğmesi bütün denemeleri metin olarak panoya alır, ölçümleri not etmek için.

| | Android | iOS |
|---|---|---|
| Bağlanma | `WifiNetworkSpecifier` + `requestNetwork`; süreç ağa bağlanır (`bindProcessToNetwork`) | `NEHotspotConfiguration`, `joinOnce = true` |
| Anahtar | Android Keystore, P-256, SPKI (91 bayt) | Secure Enclave, P-256, X9.63 (65 bayt). Simülatörde Secure Enclave yok, yazılım anahtarı kullanılır. |
| Kod | `android/app/src/main/kotlin/app/burda/burda/MainActivity.kt` | `ios/Runner/AppDelegate.swift` |

Dart tarafı `lib/device.dart` (protokol) ve `lib/main.dart` (ekran).

## Gereksinimler

- Android 10 (API 29) ve üstü.
- iOS 15 ve üstü. *Hotspot Configuration* yetkisi gerekir (`ios/Runner/Runner.entitlements`). Geliştirici ekibi `S4L8X2T3YX`.

## Çalıştırma

```bash
fvm flutter run --release
```

Debug derlemesi iOS'ta yalnızca Flutter aracından başlatılabilir. Telefonda tek başına açmak için `--release` kullanın.

## Faz 0'da not edilecekler (R3)

- Onay pencereleri: ilk seferde ve sonraki denemelerde çıkıyor mu?
- Ağa bağlanma süresi, ilk ve sonraki denemelerde.
- iOS'ta yerel ağ izni hello'yu ne kadar geciktiriyor?
- Yoklama sırasında mobil veri çalışmaya devam ediyor mu?
- Cihazda `router on` ve `router off` iOS'un davranışını değiştiriyor mu?
