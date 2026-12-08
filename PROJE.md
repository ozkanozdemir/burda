# burda — ESP32 ile WiFi üzerinden yoklama

> Durum: **taslak / tasarım aşaması** · Son güncelleme: 2026-12-08

## 1. Özet

Sınıfa bir **ESP32-S3** cihazı konur. Ders saatinde cihaz kendi WiFi ağını açar. Öğrenci telefonuyla bu ağa bağlanır, açılan sayfaya öğrenci numarasını girer ve bağlantısı kesilir. Uygulama kurmak gerekmez. Kayıt önce cihazın flash belleğine yazılır, cihaz internete bağlandığı ilk anda **Firebase**'e gönderilir. Yetkili kullanıcılar **web panelinden** yoklamaları görür, etkinlik (ör. *Nesnelerin İnterneti · 2026-12-08*) oluşturur ve bunları cihazlara atar.

Temel ilke **çevrimdışı öncelikli** çalışmaktır. Yoklama alırken internet gerekmez. İnternet sadece eşitleme içindir.

## 2. Akış

```mermaid
sequenceDiagram
    participant P as Web panel
    participant F as Firebase
    participant E as ESP32 (burda)
    participant T as Öğrenci telefonu

    P->>F: Etkinlik oluştur, cihaza ata
    E->>F: (internet varken) etkinlikleri ve öğrenci listelerini indir
    Note over E: Etkinlik saati gelince WiFi ağı açılır
    T->>E: WiFi'ye bağlan (QR ile)
    E-->>T: Captive portal: yoklama sayfası
    T->>E: Öğrenci no
    E->>E: Doğrula, flash'a yaz
    E-->>T: "Kaydedildi", birkaç saniye sonra bağlantıyı kes
    Note over E: İnternet bağlantısı olduğunda
    E->>F: Bekleyen kayıtları gönder
    P->>F: Yoklamaları canlı görüntüle
```

## 3. Bileşenler

### 3.1 Donanım

| Parça | Not |
|---|---|
| ESP32-S3 N16R8 (DevKitC-1 veya benzeri) | 16 MB flash, 8 MB octal PSRAM. Octal PSRAM nedeniyle **GPIO35–37 kullanılamaz**, derlemede bellek tipi `qio_opi` seçilmeli. |
| DS3231 RTC modülü (I2C, pilli) — **önerilir** | Elektrik kesilip internet de yokken saatin kaybolmaması için. |
| 0.96" SSD1306 / 1.3" SH1106 OLED (I2C) — isteğe bağlı | WiFi QR kodu, aktif etkinlik, kayıt sayısı, eşitleme durumu. |
| Kart üstü RGB LED | En azından durum göstergesi (hazır / etkinlik açık / eşitleniyor / hata). Pin karta göre değişir (GPIO48 veya 38). |
| 5 V USB adaptör | Pil şart değil. Kayıtlar flash'ta olduğu için elektrik kesintisinde kayıp olmaz. |

**Bellek planı (16 MB):** `nvs` ~24 KB · `otadata` 8 KB · `app0` 4 MB · `app1` 4 MB (OTA için) · `littlefs` ~7.9 MB · `coredump` 64 KB. Kayıt başına ~150 bayt ile **50.000'den fazla kayıt** sığar.

### 3.2 Firmware (ESP32)

| Modül | Görev |
|---|---|
| `wifi` | AP+STA yönetimi. AP (yoklama ağı) **sadece etkinlik penceresinde** açık. STA okul ağına bağlanır. Etkinlik sırasında STA tarama veya yeniden bağlanma yapmaz (aşağıdaki risklere bakın). |
| `portal` | DNS sunucusu (her şey → `192.168.4.1`), HTTP sunucusu, captive portal tespit uçları, LittleFS'ten gzip'li statik sayfa, `POST /api/checkin`. |
| `store` | LittleFS'te etkinlik başına yalnızca eklemeli (append-only) kayıt dosyası ve eşitleme imleci. NVS'te ayarlar ve sayaçlar. |
| `clock` | Saat kaynağı sırası: NTP → DS3231 → telefonun saati. Her kayıtta `timeSource` tutulur. |
| `sync` | Firebase Auth REST (giriş ve token yenileme), Firestore REST (kayıt yükleme, etkinlik indirme, heartbeat). |
| `admin` | PIN korumalı cihaz sayfası (`/admin`): okul WiFi bilgileri, etkinliği elle başlat/bitir/uzat, canlı sayaç, durum. |
| `ota` | (Faz 4) HTTPS üzerinden firmware güncelleme. |

**Çatı önerisi:** PlatformIO + Arduino-ESP32 3.x (altında ESP-IDF 5.x var). Arduino'nun sunmadığı yerlerde IDF API'leri doğrudan çağrılır (istemciyi düşürme, istasyon listesi, soket ayarları). Firebase için hazır SDK yerine **doğrudan REST** (`HTTPClient` + `ArduinoJson`) kullanılır. Bağımlılık az olur, protokol tamamen bizim kontrolümüzde kalır. *(Kesin karar: §10)*

### 3.3 Yoklama sayfası (captive portal)

- Tek HTML dosyası, CSS/JS gömülü, gzip'li ve **20 KB'tan küçük**. Dış kaynak (CDN, font) yok.
- **JavaScript olmadan da çalışır** (düz form POST). iOS'in captive portal penceresi kısıtlı bir tarayıcıdır.
- Alanlar: öğrenci no. Liste varsa maskeli ad ile onay gösterilir: *"Ah\*\*\* Yı\*\*\* — siz misiniz?"*. Altında kısa KVKK bilgilendirmesi.
- JS çalışıyorsa telefonun saati (`clientTime`) gizli alanla gönderilir. Saat yedeği olarak kullanılır (§6).
- Sonuç ekranı: *"Burda! Kaydın alındı (09:03). Bağlantın birkaç saniye içinde kesilecek."* ~3 sn sonra cihaz telefonu ağdan düşürür.
- TR/EN dil seçeneği.

**Captive portal ayrıntıları:**
- DNS: tüm A sorguları → `192.168.4.1`, AAAA → boş cevap.
- Tespit uçları 302 ile portala yönlendirilir: `/generate_204`, `/gen_204` (Android), `/hotspot-detect.html` (Apple), `/connecttest.txt`, `/ncsi.txt` (Windows). Bilinmeyen her istek de portala gider.
- **443 portu dinlenmez.** Telefonların HTTPS denemeleri anında RST alır, soket boşa tutulmaz.
- DHCP option 114 (RFC 8910, captive portal URI) destekleniyorsa açılır. Yeni Android/iOS sürümleri portalı daha güvenilir gösterir. *(IDF desteği Faz 0'da doğrulanacak)*

### 3.4 Firebase

- **Auth**
  - Panel kullanıcıları: e-posta/şifre veya okul alan adıyla Google girişi.
  - Her cihaz için ayrı bir Auth hesabı (`<cihaz>@devices.burda`). Cihaz sadece kendi etkinliklerini okuyup kendi kayıtlarını yazabilir. Cihaz çalınırsa panelden hesabı devre dışı bırakılır.
- **Firestore** (veri modeli: §4). Panel sorguları (etkinliğe, tarihe, öğrenciye göre) Realtime Database'e göre daha rahat.
- **Hosting:** web paneli.
- **Plan:** Bu ölçekte Spark (ücretsiz) plan yeterli. Günlük kota 50 bin okuma ve 20 bin yazma. **Cloud Functions kullanılmıyor**, çünkü Blaze planı ve kart gerektiriyor. Kurallar (`firestore.rules`) yeterli.

### 3.5 Web paneli

- **Yığın:** Vue 3 + Vite + Firebase JS SDK, Firebase Hosting üzerinde. *(Kesin karar: §10)*
- **Sayfalar:**
  - **Etkinlikler:** liste/takvim. Oluşturma: ders + tarih + saat + cihaz. **Tekrarlayan oluşturma** da var: *"her Salı 09:00–11:50, 14 hafta"* N tane etkinlik üretir.
  - **Etkinlik detayı:** canlı yoklama listesi (`onSnapshot`). Gelmeyenler listeden hesaplanır. Elle ekleme/düzeltme gerekçeyle yapılır ve kim yaptığı kaydedilir. CSV/Excel dışa aktarma.
  - **Dersler ve öğrenci listeleri:** CSV içe aktarma.
  - **Cihazlar:** son görülme, bekleyen kayıt sayısı, firmware sürümü, konum.
  - **Kullanıcılar** (sadece admin): roller.
- **Roller:** `admin` her şeyi görür. `teacher` sadece kendi derslerini ve etkinliklerini görür.

## 4. Veri modeli (Firestore)

```
users/{uid}                         { name, email, role: "admin" | "teacher" }

devices/{deviceUid}                 { name, location, ssid, lastSeenAt, fw, pending, enabled }
                                      // deviceUid = cihazın Auth uid'i

courses/{courseId}                  { code, name, teacherUids[] }
courses/{courseId}/students/{no}    { name, ... }

events/{eventId}                    { courseId, title, startAt, endAt, deviceId,
                                      openBeforeMin, lateAfterMin, allowUnknown,
                                      roster: [{ no, masked }],   // cihaz için anlık kopya
                                      status, createdBy, updatedAt }

events/{eventId}/attendance/{recordId}
                                    { studentNo, deviceId, deviceTime, timeSource,
                                      clientTime, receivedAt, macHash, flags[],
                                      source: "device" | "manual", editedBy?, reason? }
```

- **`title`** ders adı ve tarihten üretilir: *Nesnelerin İnterneti · 2026-12-08*. Saatler UTC tutulur, panelde Europe/Istanbul olarak gösterilir.
- **`roster`** öğrenci listesinin etkinliğe gömülü, **ad soyadı maskelenmiş** kopyasıdır. Cihaz tam isimleri hiç görmez. Böylece kurallar da tek bir okumayla yetinir.
- **`recordId`** cihazda üretilir: `<deviceId>-<sıra>` (sıra sayacı NVS'te). Aynı kayıt iki kez gönderilse de tek belge olur.
- **`macHash`** = SHA-256(tuz + MAC). Ham MAC adresi hiçbir yere yazılmaz.
- Kayıt alınmış bir etkinliğin cihazı panelden değiştirilemez. Yoksa eski cihazın yüklemeleri kurala takılır.

**Kural taslağı:**

```
match /events/{eventId} {
  allow read:  if isStaff() || (isDevice() && resource.data.deviceId == request.auth.uid);
  allow write: if isStaff();

  match /attendance/{recordId} {
    allow read:           if isStaff();
    allow create:         if isDevice()
                          && request.resource.data.deviceId == request.auth.uid
                          && get(/databases/$(database)/documents/events/$(eventId)).data.deviceId == request.auth.uid;
    allow update, delete: if isStaff();
  }
}
// devices/{uid}: cihaz sadece kendi belgesinde lastSeenAt, fw, pending alanlarını güncelleyebilir.
```

## 5. Eşitleme protokolü (cihaz → Firebase)

Tetikleyiciler: açılışta, internet varken her ~5 dakikada bir ve etkinlik kapanınca.

1. STA bağlantısı kurulur (kayıtlı ağlar sırayla denenir). **Etkinlik açıkken yeni bağlantı denenmez.**
2. NTP ile saat alınır, DS3231 güncellenir.
3. Auth: NVS'teki refresh token ile `securetoken.googleapis.com` üzerinden ID token alınır (1 saat geçerli). İlk kurulumda `accounts:signInWithPassword` kullanılır.
4. **Yükleme:** bekleyen kayıtlar 50'lik paketler halinde `documents:batchWrite` ile gönderilir. Her yazmada `currentDocument.exists = false` ön koşulu ve `receivedAt` için sunucu zamanı (`REQUEST_TIME`) kullanılır. "Zaten var" cevabı başarı sayılır. İmleç sadece onaylanan kayıtlar kadar ilerler.
5. **İndirme:** `deviceId == ben` olan ve önümüzdeki 14 gün içindeki etkinlikler (öğrenci listeleriyle birlikte) indirilir ve `/cache/events.json` dosyasına yazılır. İptal edilen etkinlikler bu sırada düşer.
6. **Heartbeat:** `devices/{uid}` belgesinde `lastSeenAt`, `fw` ve `pending` güncellenir.
7. Hata olursa üstel bekleme ile yeniden denenir. Yerel kayıtlar **onay gelmeden asla silinmez**.

## 6. Cihazdaki kurallar

- **Aktif etkinlik** `startAt − openBeforeMin` ile `endAt` arasındadır. Admin sayfasından elle başlatılabilir, bitirilebilir veya uzatılabilir.
- **Doğrulama:** öğrenci no biçimi kontrol edilir ve öğrenci listesinde aranır. Listede yoksa reddedilir, ya da `allowUnknown` açıksa `flags: ["unknown"]` ile kabul edilir.
- **Tekrar:** aynı öğrenci aynı etkinlikte ikinci kez giriş yaparsa *"Zaten kayıtlısın (09:02)"* mesajı gösterilir ve yeni kayıt oluşmaz.
- **Cihaz başına tek kayıt:** aynı telefon (macHash) o etkinlikte farklı bir numarayla giriş yapamaz.
- **Geç kalma:** `startAt + lateAfterMin` sonrasındaki kayıtlar panelde "geç" olarak gösterilir. Cihaz bu bilgiyi ayrıca tutmaz.
- **Saat yoksa** (hiç senkronize olmamış ve RTC de yok): ilk gelen telefonun `clientTime` değeri saat olarak alınır (`timeSource: "phone"`). Bu da yoksa kayıt `bootId + uptimeMs` ile tutulur, saat sonradan öğrenilince düzeltilir.

## 7. Teknik değerlendirme: riskler ve önlemler

| # | Risk | Etki | Önlem |
|---|---|---|---|
| R1 | **Eşzamanlı bağlantı sınırı.** SoftAP'nin üst sınırı IDF'e göre 10–15 istemci, pratikte kararlı çalışan ~8–10. | Kalabalık sınıfta kuyruk oluşur. | Kayıttan ~3 sn sonra telefon ağdan düşürülür, QR ile hızlı bağlanılır. Öğrenci başına ~15–20 sn ve 10 eşzamanlı bağlantıyla tahmini **~30–40 öğrenci/dk**. **Faz 0'da gerçek telefonlarla ölçülecek.** |
| R2 | **Telefonların arka plan trafiği.** Bağlanan her telefonda onlarca uygulama DNS ve HTTPS isteği atar. | HTTP sunucusunun soketleri dolar, portal açılmaz. | 443 dinlenmez (anında RST). LRU ile soket boşaltma, kısa zaman aşımı, artırılmış lwIP soket sınırı. |
| R3 | **Android internetsiz WiFi'yi varsayılan ağ yapmayabilir.** Mobil veri açıkken tarayıcıya elle yazılan `192.168.4.1` mobil veriden gider. | Sayfa açılmaz. | Akış captive portal bildirimi üzerinden yürür (sistem o pencereyi WiFi'ye bağlar). DHCP option 114 açılır. Son çare: "mobil veriyi kapat" ipucu. |
| R4 | **iOS captive portal penceresinin kısıtları:** kalıcı depolama yok, pencere kapanınca bağlantı da gider. | Çok adımlı akış bozulur. | Sayfa tek adımlıdır ve JS'siz çalışır. Bağlantının kopması zaten istenen davranış. |
| R5 | **Telefon ağı hatırlar ve tekrar bağlanır**, örneğin koridordan geçerken. | Boşuna bağlantı yuvası doluyor. | AP sadece etkinlik penceresinde açık. O etkinlikte kaydı olan bir telefon bağlanınca anında düşürülür. |
| R6 | **Arkadaşı yerine yoklama vermek.** | Güvenilirlik zedelenir. | Kademeli önlem (aşağıda). MAC adresleri telefonlarda rastgeleleştirildiği için "cihaz başına tek kayıt" %100 değildir, 2–3 kayda kadar delinebilir. |
| R7 | **Saat kaybı.** ESP32'de pilli saat yok. | Kayıt zamanları yanlış olur. | DS3231, telefon saati yedeği ve `bootId + uptime` ile sonradan düzeltme. |
| R8 | **Okul ağı.** Web girişli kampüs ağı ESP32 için kullanılamaz. eduroam (WPA2-Enterprise/PEAP) destekleniyor ama sertifika ve kimlik ayarı gerekiyor. | Cihaz hiç eşitleyemez. | **Faz 0'da gerçek ağda denenecek.** Gerekirse IoT ağı/VLAN istenir. Acil durumda öğretmenin telefon hotspot'u kullanılır. |
| R9 | **AP ile STA aynı kanalı paylaşır.** STA ağ taraması yaparken kanal değişir. | Etkinlik sırasında telefonlar kopar. | Etkinlik açıkken STA tarama ve yeniden bağlanma kapalı. Mevcut bağlantı varsa yükleme yine yapılabilir. |
| R10 | **Veri kaybı** (güç kesintisi, flash). | Yoklama kaybolur. | LittleFS güç kesintisine dayanıklıdır. Kayıtlar yalnızca eklenir. Firebase onayı gelmeden silinmez. |
| R11 | **Cihazın çalınması veya kimlik bilgilerinin sızması.** | Sahte kayıt yazılabilir. | Cihaz hesabı sadece kendi etkinliklerine yazabilir. Panelden devre dışı bırakılır. Üretimde flash encryption açılır (Faz 4). |

**Sahte yoklamaya karşı kademeler:**
1. **v1:** WiFi menzili (TX gücü sınıfa göre düşürülür) + öğrenci listesi doğrulaması + cihaz başına tek kayıt + şüpheli kayıtların işaretlenmesi.
2. **v2:** OLED'de etkinliğe özel WiFi şifresi/QR. Sınıfta olmayan göremez.
3. **v3:** Öğrenci PIN'i ya da öğrenci hesabına bağlı mobil uygulama.

## 8. Güvenlik ve KVKK

- **Kişisel veriler:** öğrenci no, ad soyad, cihaz kimliği. MAC sadece tuzlu hash olarak tutulur. Cihaz tam isim taşımaz, sadece maskeli adı bilir.
- Portalda kısa aydınlatma metni gösterilir, tam metne bağlantı verilir.
- Saklama süresi bir politikaya bağlanır (ör. dönem sonu + 1 yıl). Panelden toplu silme yapılabilir.
- Erişim rol bazlıdır, kurallar emulator testleriyle doğrulanır.
- Cihaz admin sayfası PIN ile korunur. WiFi şifreleri ve cihaz kimlik bilgileri NVS'te durur (üretimde şifreli NVS).
- Yerel ağda HTTPS yok. Kabul edilebilir, çünkü taşınan tek veri öğrenci no ve trafik sınıf içinde kalıyor.

## 9. Repo yapısı ve yol haritası

```
burda/
├── PROJE.md
├── firmware/            # ESP32-S3 (PlatformIO)
│   ├── platformio.ini
│   ├── partitions.csv
│   ├── src/
│   └── portal/          # yoklama sayfası kaynağı → derlemede gzip'lenip LittleFS'e
├── panel/               # Vue 3 + Vite web paneli
└── firebase/            # firebase.json, firestore.rules, firestore.indexes.json
```

| Faz | Kapsam | Bitti sayılır |
|---|---|---|
| **0 — Riskli kısmı kanıtla** | SoftAP + DNS + captive portal, form POST'u seri porta yazdırma, istemciyi düşürme, okul ağına bağlanma denemesi. | iOS ve Android'de portal kendiliğinden açılıyor. **10 veya daha fazla telefonla** eşzamanlılık ölçüldü. R1, R2, R3 ve R8 için notlar yazıldı. |
| **1 — Çevrimdışı yoklama** | LittleFS kayıt, NVS ayarlar, saat (RTC/telefon), §6 kuralları, admin sayfası, LED durumu. | İnternetsiz bir derste baştan sona yoklama alınıyor. Elektrik kesilip gelince kayıp yok. |
| **2 — Firebase** | Proje, Auth, şema, kurallar ve emulator testleri. Cihazda REST istemcisi: giriş, yükleme, indirme, heartbeat. | Kayıtlar Firestore'da, tekrar göndermede kopya oluşmuyor. Kurallar yetkisiz yazmayı reddediyor. |
| **3 — Web paneli** | Giriş/roller, ders + CSV öğrenci listesi, tekrarlı etkinlik, cihaz atama, canlı liste, elle düzeltme, CSV dışa aktarma, cihaz durumu. | Öğretmen dersini oluşturup canlı yoklamayı izleyebiliyor. |
| **4 — Sağlamlaştırma** | OTA, OLED + QR, KVKK metinleri, sınıf ölçeğinde yük testi, kural güvenlik incelemesi, flash encryption. | Bir dönem sahada kullanılabilir durumda. |

**v1 kapsamı dışında:** native mobil uygulama (captive portal yeterli), BLE/NFC/yüz tanıma, birden fazla kurum desteği, cihazda plansız (etkinliksiz) oturum.

## 10. Açık kararlar

| # | Soru | Öneri |
|---|---|---|
| K1 | Öğrenci kimliği: öğrenci no + liste doğrulaması yeterli mi, yoksa ek kontrol (PIN, dönen kod) mu? | v1'de no + liste + cihaz başına tek kayıt. |
| K2 | Öğrenci listeleri ders bazında CSV ile mi yüklenecek? Liste dışı öğrenci kabul edilecek mi? | CSV ile yüklenir. Liste dışı öğrenci kabul edilir ama işaretlenir (etkinlik ayarı). |
| K3 | Okulda ESP32'nin bağlanacağı ağ türü ne: WPA2-Personal, eduroam, web girişli? | Faz 0'da denenecek. Belirleyici bilgi. |
| K4 | Cihazda ekran (OLED + QR) ve DS3231 olacak mı? | DS3231 evet. OLED v1'de isteğe bağlı, QR duvara basılı da olabilir. |
| K5 | Firmware: Arduino (PlatformIO) mu, ESP-IDF mi? | Arduino-ESP32 3.x / PlatformIO, gerektiğinde IDF API'leri. |
| K6 | Panel: Vue 3 uygun mu? Giriş e-posta/şifre ile mi, okul alan adıyla Google ile mi? | Vue 3. Okul Google Workspace kullanıyorsa Google girişi. |
| K7 | Bir cihaz bir sınıfa mı sabit, yoksa öğretmen cihazı yanında mı taşıyacak? | Sınıfa sabit (SSID: `burda-B204`). |
| K8 | Ölçek: kaç cihaz, derste en fazla kaç öğrenci? | R1 ölçümü bu sayıya göre yorumlanacak. |
| K9 | Yoklama ağı açık mı olsun, şifreli mi (şifre QR'da)? | Şifreli + QR. Sınıfta olmayanın rastgele bağlanmasını zorlaştırır. |
