# burda öğrenci uygulaması

Flutter, iOS ve Android. Şu anki kapsam **Faz 2: makbuz alma ve gönderme** (PROJE.md §3.3, K17). Uygulama sınıftaki cihaza bağlanır, telefona bağlı bir makbuz alır, telefonda saklar ve `submitCheckin`'e gönderir. Varsayılan backend gerçek proje (`burda-yoklama`; ayarlar `lib/firebase_options.dart`, `flutterfire configure` ile kaydedilen iOS ve Android uygulamaları). *Sunucu ve giriş* bölümündeki anahtarla Mac'teki emulator (`demo-burda`) seçilebilir; seçim uygulama açıkken bir kez yapılır. Asıl ekranlar Faz 4'te gelecek (`design/index.html`).

## Ne yapar

Tek ekran var: *Yoklama ver* düğmesi. Cihazın ağ adı ve şifresi *Cihaz* bölümünde. Öğrenci numarası cihaza gönderilmez.

1. **ağ:** Telefon cihazın ağına uygulama içinden bağlanır. Sistem onay penceresi çıkar.
2. **hello:** `GET /api/hello` ile nonce, cihaz saati ve etkinlik alınır. iOS katılmadan sonra IP'yi ~2 sn'de verdiği için istek 10 sn boyunca 500 ms zaman aşımıyla yeniden denenir.
3. **imza:** `deviceId|eventId|nonce|deviceTime` metni telefonun anahtarıyla imzalanır.
4. **makbuz:** `POST /api/token` ile makbuz alınır ve telefonda saklanır (en çok 50).
5. Ağ bırakılır.
0. **hesap:** *Sunucu ve giriş* bölümünde e-postayla hesap açılır ya da giriş yapılır. Hesap bir öğrenciye bağlı değilse öğrenci numarası istenir (`claimStudentNo`); ardından bu telefon eşleştirilir (`registerPhone`). Öğrencinin tek etkin hesabı ve telefonu olur (K18): başka hesap ya da telefon bağlanınca bu telefondaki oturum kapanır. *Bu telefonu kaldır* anahtarı da siler; yeniden eşleştirmede yeni anahtar üretilir. *Numarayı ayır* yanlış yazılan numarayı bu hesaptan ayırır (telefon eski öğrenciden kaldırılır, anahtar sıfırlanır), ardından doğru numara yazılır.
6. **gönder:** Giriş yapılmışsa makbuz `submitCheckin`'e gider. Sonuç *Burda!*, *Listede yoksun* ya da *Zaten kayıtlısın*. Ağ yoksa makbuz telefonda kalır ve kendiliğinden yeniden gönderilir: makbuzdan sonra 1, 2, 3, 5 ve 8 sn, ardından 10 sn'de bir ve uygulama öne geldiğinde. Ağ yokken ilk hatada durur. *Gönder* düğmesi elle dener. Kesin reddedilen makbuz silinir.

Ekranda her adımın süresi, hello deneme sayısı ve cihazın ret sebebi (anahtar yok, saat yok, süre doldu…) görünür. *Telefonda bekleyen makbuz* satırındaki kopyala düğmesi makbuzları telefonun açık anahtarıyla birlikte JSON olarak verir; backend doğrulamasını elle denemek için.

| | Android | iOS |
|---|---|---|
| Bağlanma | `WifiNetworkSpecifier` + `requestNetwork`; süreç ağa bağlanır (`bindProcessToNetwork`) | `NEHotspotConfiguration`, `joinOnce = true` |
| Anahtar | Android Keystore, P-256, SPKI (91 bayt) | Secure Enclave, P-256, X9.63 (65 bayt). Simülatörde Secure Enclave yok, yazılım anahtarı kullanılır. |
| Kod | `android/app/src/main/kotlin/app/burda/burda/MainActivity.kt` | `ios/Runner/AppDelegate.swift` |

`phoneKeyId`, ham açık anahtarın (65 baytlık nokta; Android'de SPKI'nin son 65 baytı) SHA-256 özetinin ilk 16 baytıdır. Dart tarafı `lib/device.dart` (cihaz protokolü ve makbuz saklama), `lib/backend.dart` (Firebase emulator, giriş, `submitCheckin`; callable protokolü doğrudan HTTP ile çağrılır, çünkü iOS'taki `cloud_functions` istemcisi giriş belirtecini düz HTTP ile telefon dışındaki bir adrese göndermiyor) ve `lib/main.dart` (ekran).

## Gereksinimler

- Android 10 (API 29) ve üstü.
- iOS 15 ve üstü (Podfile de 15'e çekilir). *Hotspot Configuration* yetkisi gerekir (`ios/Runner/Runner.entitlements`). Geliştirici ekibi `S4L8X2T3YX`.
- Cihazın anahtarı ve saati olmalı (`firmware/README.md`, `key new` ve `time`).

## Emulator'le uçtan uca deneme

1. Mac'te emulator'ü başlat (telefon aynı WiFi'den erişir, `firebase.json` `0.0.0.0`'a açar):
   ```bash
   cd firebase && npm --prefix functions run build && firebase emulators:start --only auth,firestore,functions --project demo-burda
   ```
2. Test verisini yükle: cihazın `key new` çıktısıyla (`firebase/functions/scripts/seed-emulator.mjs`). Test hesabı öğrenciye bağlı gelmez; panelde 2026000 numaralı bir öğrenci vardır. Etkinlik 4 saat açık kalır.
3. Uygulamada *Sunucu ve giriş* bölümünde *Emulator (Mac)*'i aç, Mac'in adresini yaz, *Giriş yap* (test hesabı alanlara dolar), numara olarak 2026000 yaz, *Numarayı bağla*.
4. *Yoklama ver*.

## Çalıştırma

```bash
fvm flutter run --release
```

Debug derlemesi iOS'ta yalnızca Flutter aracından başlatılabilir. Telefonda tek başına açmak için `--release` kullanın.

## Faz 0 ölçümlerinden notlar (R3)

- iPhone 17 Pro: ağa katılma ~4,5 sn (onaya dokunmak dahil), hello ~2,3 sn (IP gecikmesi), imza ~20 ms.
- Uygulama cevaptan ~36 ms sonra ağı kendisi bırakıyor.
- Ağ Ayarlar'da kayıtlıysa iPhone düşürülünce hemen geri geliyor; cihaz bunu 1 dakika engelliyor (R5).
