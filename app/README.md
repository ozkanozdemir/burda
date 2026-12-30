# burda öğrenci uygulaması

Flutter, iOS ve Android. Tek uygulama: hesabın rolü hangi ekranların görüneceğini belirler. Öğrenci sınıftaki cihaza bağlanıp telefona bağlı bir makbuz alır, makbuz telefonda saklanır ve `submitCheckin`'e gönderilir (PROJE.md §3.3, K17); derslerini, devamını ve bildirimlerini görür. Öğretmen dersi cihaza yükler, yoklamayı canlı izler ve düzeltir.

Varsayılan backend gerçek proje (`burda-yoklama`; ayarlar `lib/firebase_options.dart`, `flutterfire configure` ile kaydedilen iOS ve Android uygulamaları). Mac'teki emulator (`demo-burda`) karşılamada ada uzun basınca ya da *Profil > Deneme araçları > Sunucu* ile seçilir; seçim uygulama yeniden açılınca geçerli olur.

## Kod

| Klasör | İçinde |
|---|---|
| `lib/ui/` | Tasarım dili (`DESIGN.md`): renk ve yazı (`theme`), ortak parçalar (`widgets`), alt sayfa ve bildirim (`sheet`), çizgili zemin (`stripes`), dokunma ve titreşim (`feel`), hata sözleri (`reasons`) |
| `lib/screens/` | Karşılama ve ilk açılış, sekmeler (`home`), öğrencinin Bugün'ü, yoklama anı (`checkin`), Profil |
| `lib/student/` | Dersler, Devamım, bildirimler, telefonlar, Öğretmene bildir |
| `lib/staff/` | Öğretmenin Bugün'ü, cihaza yükleme, yoklama listesi ve düzeltme, dersler |
| `lib/device.dart`, `lib/session.dart`, `lib/backend.dart` | Cihaz protokolü ve makbuzlar, oturum, Firebase |

Yazı tipleri (Manrope, Caveat) `assets/fonts/` içindedir, internetten inmez.

## Testler ve ekran çizimleri

```bash
fvm flutter test
```

Ekran testleri (`test/ekran/`) her ekranı sahte veriyle (`test/fake.dart`) 390×844'te ve 360×640, 1,3 kat yazıda çizer; taşma olursa düşer. Çizimleri PNG olarak almak için:

```bash
SHOTS=/tmp/burda fvm flutter test test/ekran
```

## Makbuz nasıl alınır

Adımların süresi, hello deneme sayısı ve cihazın ret sebebi *Profil > Deneme araçları > Geliştirici ekranı*'nda görünür. Öğrenci numarası cihaza gönderilmez.

1. **ağ:** Telefon cihazın ağına uygulama içinden bağlanır. Sistem onay penceresi çıkar.
2. **hello:** `GET /api/hello` ile nonce, cihaz saati ve etkinlik alınır. iOS katılmadan sonra IP'yi ~2 sn'de verdiği için istek 10 sn boyunca 500 ms zaman aşımıyla yeniden denenir.
3. **imza:** `deviceId|eventId|nonce|deviceTime` metni telefonun anahtarıyla imzalanır.
4. **makbuz:** `POST /api/token` ile makbuz alınır ve telefonda saklanır (en çok 50).
5. Ağ bırakılır.
0. **hesap:** Google ya da e-postayla girilir. Hesap bir öğrenciye bağlı değilse öğrenci numarası istenir (`claimStudentNo`); ardından bu telefon eşleştirilir (`registerPhone`). Öğrencinin tek etkin hesabı ve telefonu olur (K18): başka hesap ya da telefon bağlanınca bu telefondaki oturum kapanır. *Bu telefonu kaldır* anahtarı da siler; yeniden eşleştirmede yeni anahtar üretilir. *Numarayı ayır* yanlış yazılan numarayı bu hesaptan ayırır (telefon eski öğrenciden kaldırılır, anahtar sıfırlanır), ardından doğru numara yazılır.
6. **gönder:** Giriş yapılmışsa makbuz `submitCheckin`'e gider. Sonuç *Burda!*, *Listede yoksun* ya da *Zaten kayıtlısın*. Ağ yoksa makbuz telefonda kalır ve kendiliğinden yeniden gönderilir: makbuzdan sonra 1, 2, 3, 5 ve 8 sn, ardından 10 sn'de bir ve uygulama öne geldiğinde. Ağ yokken ilk hatada durur. Uygulama kapalıyken gönderilmez. Kesin reddedilen makbuz gönderilmez olur ve nedeni Bugün'de yazar.

Geliştirici ekranındaki *Telefonda bekleyen makbuz* satırındaki kopyala düğmesi makbuzları telefonun açık anahtarıyla birlikte JSON olarak verir; backend doğrulamasını elle denemek için.

| | Android | iOS |
|---|---|---|
| Bağlanma | `WifiNetworkSpecifier` + `requestNetwork`; süreç ağa bağlanır (`bindProcessToNetwork`) | `NEHotspotConfiguration`, `joinOnce = true` |
| Anahtar | Android Keystore, P-256, SPKI (91 bayt) | Secure Enclave, P-256, X9.63 (65 bayt). Simülatörde Secure Enclave yok, yazılım anahtarı kullanılır. |
| Kod | `android/app/src/main/kotlin/app/burda/burda/MainActivity.kt` | `ios/Runner/AppDelegate.swift` |

`phoneKeyId`, ham açık anahtarın (65 baytlık nokta; Android'de SPKI'nin son 65 baytı) SHA-256 özetinin ilk 16 baytıdır. Dart tarafı `lib/device.dart` (cihaz protokolü ve makbuz saklama), `lib/backend.dart` (Firebase emulator, giriş, `submitCheckin`; callable protokolü doğrudan HTTP ile çağrılır, çünkü iOS'taki `cloud_functions` istemcisi giriş belirtecini düz HTTP ile telefon dışındaki bir adrese göndermiyor) ve `lib/main.dart` (açılış).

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
3. Karşılamada *burda!* adına uzun bas, *Emulator (Mac)*'i seç, Mac'in adresini yaz, kaydet ve uygulamayı yeniden aç. Test hesabıyla gir, numara olarak 2026000 yaz, telefonu eşleştir.
4. Bugün'de *burda!* düğmesine bas.

## Çalıştırma

```bash
fvm flutter run --release
```

iOS simülatörü için derlerken Xcode 27'nin `lipo` aracı iki mimariyi birden denetleyemiyor (Flutter 3.44.2, "does not contain architectures"). Tek mimariyle derlenir:

```bash
FLUTTER_XCODE_ARCHS=arm64 fvm flutter build ios --simulator --debug
```

Debug derlemesi iOS'ta yalnızca Flutter aracından başlatılabilir. Telefonda tek başına açmak için `--release` kullanın.

## Faz 0 ölçümlerinden notlar (R3)

- iPhone 17 Pro: ağa katılma ~4,5 sn (onaya dokunmak dahil), hello ~2,3 sn (IP gecikmesi), imza ~20 ms.
- Uygulama cevaptan ~36 ms sonra ağı kendisi bırakıyor.
- Ağ Ayarlar'da kayıtlıysa iPhone düşürülünce hemen geri geliyor; cihaz bunu 1 dakika engelliyor (R5).
