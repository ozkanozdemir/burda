# burda — ESP32 ile WiFi üzerinden yoklama

> Durum: **Faz 0 başladı** (firmware iskeleti: `firmware/`) · Son güncelleme: 2026-12-12 · Ürün kararları: `PRODUCT.md` · Arayüz: `design/index.html`, `DESIGN.md`

## 1. Özet

burda üniversiteler için bir yoklama sistemidir. Her üniversite ayrı bir **kurum** olarak açılır. Kurumun kendi bölümleri, dersleri, sınıfları, cihazları ve kullanıcıları olur. **Şimdilik bir ders projesi olarak kullanılacak** (2026-12-08). Mimari ileride satışa hazır kalır, KVKK ve ticari konular o zamana kalır (K11).

- **Sınıf** dersin yapıldığı odadır (derslik), ör. *B204*, *Amfi 1*. Kapasitesi ve cihazları vardır.
- **Ders** kodu ve adıyla tanımlanır, ör. *BM305 Nesnelerin İnterneti*. Öğretim elemanı, haftalık saati (*Salı 10:00–11:50*), sınıfı (*B204*) ve **kendi öğrenci listesi** (OBS'deki ders kaydı) vardır. Aynı bölümün aynı yılındaki öğrenciler bile farklı dersler alır, bu yüzden liste her ders için ayrıdır.
- **Etkinlik** dersin bir oturumudur: *Nesnelerin İnterneti · 2026-12-08*. Dersin haftalık programından üretilir, sınıfını dersten alır.

Her sınıfa bir **ESP32-S3** cihazı konur (kalabalık sınıfa iki). Yoklama penceresinde cihaz kendi WiFi ağını açar (`burda-B204`). Öğrenci telefonundaki **burda uygulamasında** (Flutter, iOS + Android) *Yoklama ver*'e dokunur. Telefon birkaç saniyeliğine cihazın ağına geçer, imzalı yoklamasını bırakır ve ayrılır. Kayıt önce cihazın flash belleğine yazılır, cihaz internete bağlandığı ilk anda **Firebase**'e gönderilir. Panel kullanıcıları **web panelinden** dersleri ve öğrenci listelerini yönetir, yoklamayı canlı izler.

Temel ilke **çevrimdışı öncelikli** çalışmaktır. Yoklama alırken ne cihazın ne de telefonun internete ihtiyacı vardır. İnternet sadece eşitleme içindir.

Yoklamanın kanıtı sınıfta olmaktır. Telefon cihazın WiFi menzilinde olmalı ve kendisine bağlı anahtarla imza atmalıdır. Başkası adına yoklama vermek için o kişinin telefonu gerekir.

## 2. Akış

```mermaid
sequenceDiagram
    participant P as Web panel
    participant F as Firebase
    participant E as ESP32 (burda)
    participant A as Öğrenci uygulaması

    A->>F: (bir kez) giriş ve telefon eşleştirme, kurum imzalı kimlik alınır
    P->>F: Ders, haftalık saat, sınıf ve öğrenci listesi (OBS ders kaydı)
    F->>F: Function dönemin etkinliklerini ve katılımcı listelerini üretir
    E->>F: (internet varken) etkinlikleri, listeleri ve iptal listesini indir
    A->>F: (internet varken) kendi etkinliklerini indir
    Note over E: Yoklama penceresi açılınca WiFi ağı açılır
    A->>E: burda-B204 ağına uygulama içinden bağlan
    E-->>A: Etkinlik ve tek kullanımlık nonce
    A->>E: Kurum imzalı kimlik ve nonce imzası
    E->>E: Doğrula, flash'a yaz
    E-->>A: "Alındı (10:02)". Uygulama ağdan ayrılır
    Note over E: İnternet bağlantısı olduğunda
    E->>F: Bekleyen kayıtları gönder
    P->>F: Yoklamayı canlı izle
    A->>F: (internet dönünce) kaydın panele ulaştığını gör
```

## 3. Bileşenler

### 3.1 Donanım

| Parça | Not |
|---|---|
| ESP32-S3 N16R8 (DevKitC-1 veya benzeri) | 16 MB flash, 8 MB octal PSRAM. Octal PSRAM nedeniyle **GPIO35–37 kullanılamaz**, derlemede bellek tipi `qio_opi` seçilmeli. |
| DS3231 RTC modülü (I2C, pilli) — **önerilir** | Elektrik kesilip internet de yokken saatin kaybolmaması için. |
| 0.96" SSD1306 / 1.3" SH1106 OLED (I2C) — isteğe bağlı | Sınıf kodu, açık etkinlik, kayıt sayısı, eşitleme durumu. QR gerekmez, ağa uygulama bağlanır. |
| Kart üstü RGB LED | En azından durum göstergesi (hazır / etkinlik açık / eşitleniyor / hata). Pin karta göre değişir (GPIO48 veya 38). |
| 5 V USB adaptör | Pil şart değil. Kayıtlar flash'ta olduğu için elektrik kesintisinde kayıp olmaz. USB aynı zamanda kurulum kanalıdır (§3.5 Cihazlar). |

**Bellek planı (16 MB):** `nvs` ~24 KB · `otadata` 8 KB · `app0` 4 MB · `app1` 4 MB (OTA için) · `littlefs` ~7.9 MB · `coredump` 64 KB. Kayıt başına ~250 bayt (imza kanıtı dahil) ile **30.000'den fazla kayıt** sığar.

### 3.2 Firmware (ESP32)

| Modül | Görev |
|---|---|
| `wifi` | AP+STA yönetimi. AP (yoklama ağı) **sadece etkinlik penceresinde** açık, WPA2 şifreli. STA okul ağına bağlanır. Etkinlik sırasında STA tarama veya yeniden bağlanma yapmaz (R9). |
| `api` | `192.168.4.1` üzerinde küçük bir HTTP sunucusu: `GET /api/hello`, `POST /api/checkin` (§3.3). **DNS yönlendirme ve captive portal yok.** iOS'un captive portal penceresi uygulamanın önüne çıkmasın diye. Kayıttan sonra istemciyi ağdan düşürür. |
| `verify` | Kurum imzalı öğrenci kimliğini ve telefonun nonce imzasını doğrular (ECDSA P-256, mbedTLS). İptal listesini uygular. Doğrulanmış kimlikleri önbellekte tutar. |
| `store` | LittleFS'te etkinlik başına yalnızca eklemeli (append-only) kayıt dosyası ve eşitleme imleci. Etkinlik ve katılımcı listesi önbelleği. NVS'te ayarlar ve sayaçlar. |
| `clock` | Saat kaynağı sırası: NTP → DS3231 → telefonun imzalı saati. Her kayıtta `timeSource` tutulur. |
| `sync` | Firebase Auth REST (giriş ve token yenileme), Firestore REST (kayıt yükleme, etkinlik, kurum anahtarı ve iptal listesi indirme, durum bildirimi). |
| `admin` | Kurulum USB üzerinden panelden yapılır: cihaz hesabı, sınıf, okul WiFi bilgileri, kurum açık anahtarı. PIN korumalı yerel sayfa (`/admin`): etkinliği elle başlat/bitir/uzat, canlı sayaç, durum. |
| `ota` | (Faz 5) HTTPS üzerinden firmware güncelleme. Panelden atanan sürüm etkinlik penceresi dışında kurulur (*Dersten sonra güncelle*). |

**Çatı önerisi:** PlatformIO + Arduino-ESP32 3.x (altında ESP-IDF 5.x var). Arduino'nun sunmadığı yerlerde IDF API'leri doğrudan çağrılır (istemciyi düşürme, istasyon listesi, soket ayarları). Firebase için hazır SDK yerine **doğrudan REST** (`HTTPClient` + `ArduinoJson`) kullanılır. Bağımlılık az olur, protokol tamamen bizim kontrolümüzde kalır. *(Kesin karar: §10)*

### 3.3 Öğrenci uygulaması (Flutter)

İlk taslaktaki captive portal (uygulamasız, açılan sayfaya öğrenci no yazma) bırakıldı. Üç gerekçe var. Öğrenci no yazmak kimlik kanıtı değildir, arkadaşının numarasını yazmak kolaydır. iOS'un captive portal penceresi kısıtlıdır ve davranışı sürümden sürüme değişir. Uygulama ise eşleşmiş telefonla tek dokunuşta yoklama verir ve öğrenciye kendi devamını gösterir.

**Ekranlar** (`design/index.html`): Karşılama (üniversite seçimi, Google ya da e-postayla devam) · E-postayla giriş (giriş ve hesap açma) · Aydınlatma (ne tutulur, ne tutulmaz, ne zaman silinir; okudum onayı) · Öğrenci numarası (ve bölüm) · Telefonu eşleştir · Bugün (açık ders, *Yoklama ver*) · Bağlanıyor · Burda! · Listede yok · Bağlanamadı · Öğretmene bildir (bağlanamadım, kaydım yanlış, mazeret için bölüme yönlendirme) · Bildirimler · Derslerim (kayıtlı olduğu dersler: kod, saat, sınıf) · Ders detayı (hafta hafta durum, düzeltmeler) · Devamım · Profil (bölüm, numara, telefonlar, dil, bildirimler) · Telefonlarım.

**Giriş ve telefon eşleştirme (her telefonda bir kez):**

1. Öğrenci üniversitesini seçer, **Google hesabıyla ya da e-posta ve şifreyle** giriş yapar (Firebase Auth, K12). Ardından KVKK aydınlatmasını görür; okuduğunu işaretlemeden devam edemez (§8).
2. İlk girişte öğrenci numarasını yazar. **Şimdilik doğrulama yok, numara doğrudan kabul edilir** (K1). Numara kurumda kayıtlıysa hesap o öğrenciye bağlanır. Kayıtlı değilse yeni öğrenci kaydı açılır ve yoklamaları *Listede yok* olarak düşer. Numara başka bir hesaba da bağlıysa yine kabul edilir. Panel öğrencinin yanında hesap ve telefon sayısını gösterir.
3. Uygulama telefonda bir P-256 anahtar çifti üretir (iOS Secure Enclave, Android Keystore). Gizli anahtar telefondan çıkmaz.
4. `issueCredential` Function'ı açık anahtarı öğrenciye bağlar ve **kurum imzalı kimlik** döner: `{ studentId, instId, phoneKeyId, phonePubKey, exp }` ve kurumun imzası.
5. **Bir öğrencinin birden fazla eşleşmiş telefonu olabilir** (K1). Her telefonun kendi anahtarı ve kimliği vardır. Bir telefonun anahtarı ise tek öğrenciye bağlıdır. *Telefonlarım* ekranında öğrenci bir telefonu kaldırır, o telefonun anahtarı iptal listesine girer.
6. Kimliğin süresi en geç dönem sonudur. Uygulama internet gördükçe yeniler.

Öğretim elemanı, son 14 günde yeni telefon eşleştiren öğrencinin adının yanında *Yeni telefon* işaretini görür.

**Cihaza bağlanma:**

- **Android 10+:** `WifiNetworkSpecifier` + `ConnectivityManager.requestNetwork`. Bu ağ sadece uygulamaya açılan yerel bir ağdır. Mobil veri varsayılan kalır. Uygulama isteği bırakınca telefon ağdan çıkar. Sistem bağlantı için onay penceresi gösterir.
- **iOS:** `NEHotspotConfiguration` (`joinOnce = true`, *Hotspot Configuration* yetkisi) ve yerel ağ izni (`NSLocalNetworkUsageDescription`). Ağ kalıcı kaydedilmez, uygulama arka plana geçince bırakılır. Sistem katılma onayı sorar.
- İzin pencerelerinin hangi sürümde ne sıklıkla çıktığı **Faz 0'da gerçek telefonlarda** doğrulanır. Uygulama izinleri karşılamada önceden ister. Kapalı bir izin *Bağlanamadı* ekranında adıyla gösterilir.
- **Cihaz bilgileri uygulamada kayıtlıdır** (K14). Her cihazın sınıfı, ağ adı ve WPA2 şifresi panelin Cihazlar sayfasından ayarlanır ve uygulamaya iner (`network/current`). QR ya da BLE gerekmez.
- Derse kayıtlı öğrencinin uygulaması hangi sınıfa bağlanacağını etkinlikten bilir. Listede olmayan öğrenci sınıfı listeden seçer.
- Flutter tarafında hazır bir eklenti ya da küçük bir platform kanalı (Kotlin/Swift) kullanılır. Bağlanma davranışı ürünün kalbi olduğu için platform kanalı önerilir.
- İki cihazlı sınıfta uygulama cihazlardan birini seçer. Cihaz dolu ya da bulunamazsa diğerini dener.

**Yoklama protokolü** (HTTP, `192.168.4.1`):

```
1. GET  /api/hello    → { deviceId, eventId, nonce, deviceTime }
                        // nonce: 16 bayt, tek kullanımlık, ~30 sn geçerli
2. POST /api/checkin  { credential, eventId, nonce, clientTime,
                        sig: telefon_imzası(deviceId | eventId | nonce | clientTime) }
3. Cihaz doğrular (§6), flash'a yazar
                      ← { status: "ok" | "already" | "unlisted", deviceTime, recordNo }
4. Uygulama ağı bırakır. Cihaz ~3 sn sonra istemciyi düşürür.
```

- `unlisted`: kayıt yine alınır, uygulama *Listede yok* ekranını gösterir.
- `already`: *"Zaten kayıtlısın (10:02)"*.
- Uygulama cihazın cevabını makbuz olarak saklar. Kaydın yolculuğu: **telefonda** (gönderildi, cevap yok) → **cihazda** (makbuz var) → **panelde** (uygulama internette kaydı Firestore'da gördü).
- Cihaz dolu (10 bağlantı) ya da bulunamazsa uygulama kısa, rastgele beklemelerle birkaç kez dener. Olmazsa *Bağlanamadı* ekranı sorunu adıyla söyler. *Öğretmene bildir* ekranında öğrenci ne olduğunu seçer (sınıftayım, bağlanamadım; kaydım yanlış görünüyor; mazeretim var) ve isteğe bağlı not yazar. İstek internet gelince panele düşer, öğretim elemanı yoklama listesinden düzeltir. Mazeret seçeneği belge almaz, öğrenciyi bölümüne yönlendirir.

**Diğer:** TR/EN dil. Uygulama kendi etkinliklerini ve kimliğini önbellekte tutar, ders saatinde internet gerekmez. Bildirimler (FCM): ders yaklaşıyor ve yoklama penceresi açıldı, kaydın panele geçti, yoklaman düzeltildi (önceki ve yeni durum, gerekçe), telafi ya da iptal, devamsızlık sınırına yaklaşıldı.

### 3.4 Firebase

- **Proje:** `burda-yoklama` (kuruldu 2026-12-08). Blaze planında. Firestore `(default)` veritabanı `europe-west3`'te, üretim modunda (kurallar her şeyi reddeder, kendi kurallarımız yüklenene dek). Auth'ta e-posta/şifre ve Google açık; Google onay ekranında görünen ad "burda" (§10 K10).
- **Tek proje, çok kurum.** Her kurumun verisi `institutions/{inst}` altındadır (§4). Ayrı proje isteyen kurum için aynı kod ayrı bir projeye kurulabilir.
- **Auth**
  - Panel kullanıcıları: Google hesabıyla ya da e-posta/şifreyle giriş.
  - Öğrenciler: Google hesabıyla ya da e-posta/şifreyle giriş (K12). Hesap, öğrencinin yazdığı numarayla `students/{studentId}` belgesine doğrulamasız bağlanır (K1).
  - Her cihaz için ayrı bir Auth hesabı (`<cihaz>@devices.burda`). Cihaz sadece kendi etkinliklerini okuyup kendi kayıtlarını yazabilir. Cihaz çalınırsa panelden hesabı devre dışı bırakılır.
  - Kurum ve rol bilgisi **custom claim** olarak tokene yazılır: `{ inst, roles[], admin?, depts?, sid? }`. Bir kişinin birden çok rolü olabilir (ör. öğretmen ve danışman). Kurallar bunu okur.
- **Firestore** (veri modeli: §4). Panel sorguları (etkinliğe, tarihe, öğrenciye göre) Realtime Database'e göre daha rahat. Bölge: `europe-west3` (Frankfurt).
- **Cloud Functions** (2. nesil):
  - `issueCredential`: telefon eşleştirme ve kurum imzalı kimlik. Kurumun imza anahtarı **Cloud KMS**'te durur, dışarı çıkmaz.
  - `setClaims`: kullanıcı, öğrenci, cihaz ya da admin eklenince kurum ve rol bilgisini tokene yazar.
  - `claimStudentNo`: uygulamada yazılan öğrenci numarasını hesaba bağlar, kayıt yoksa açar (K1).
  - `planEvents`: dersin haftalık programından ve sınıfından dönemin etkinliklerini üretir. Tatiller düşer. Ders programı ya da sınıfı değişince gelecek etkinlikleri günceller.
  - `buildRoster`: dersin öğrenci listesi değişince gelecek etkinliklerin katılımcı listesini yeniden üretir.
  - `summarize`: etkinlik kapanınca sayıları ve öğrenci devam özetlerini (`students/{sid}/courses/{courseId}`) yazar. Devam ve danışman ekranları binlerce kayıt okumaz.
  - `obsImport` (sonraki aşama, K15): OBS'den ders ve ders kaydı aktarımı: eklenen, bırakan ve donduran (pasif) öğrenciler.
- **Hosting:** web paneli.
- **Plan: Blaze** (K10, karar verildi). Spark (ücretsiz) planın günlük kotası 20 bin yazma ve 50 bin okumadır. Tek bir orta ölçekli üniversite bunu aşar. Örnek: 20.000 öğrenci × günde ortalama 3 ders ≈ **60.000 yoklama yazması**. ~100 cihazın durum bildirimi (ders saatinde 2 dakikada bir) ≈ 20.000 yazma daha. Uygulama ve panel okumaları da 50 bini kolayca geçer. Cloud Functions ve KMS de Blaze ister. Bu hacimde maliyetin düşük kalması beklenir, kesin hesap güncel fiyat listesiyle yapılır. Projeye bütçe uyarısı kurulur.

### 3.5 Web paneli

- **Yığın:** Vue 3 + Vite + Firebase JS SDK, Firebase Hosting üzerinde. *(Kesin karar: §10)*
- **Sayfalar** (arayüz: `design/index.html`):
  - **Giriş:** Google hesabıyla ya da e-posta ve şifreyle (K6). Hesabı kurum yöneticisi davetle açar, şifre davet bağlantısıyla belirlenir. Birden çok rol tek hesapta görünür. Öğrenciler panele girmez.
  - **Bugün** (açılış): bugünkü dersler ve açık dersin canlı yoklaması (`onSnapshot`). Gelen sayısı, cihazda bekleyen kayıtlar, son eşitleme. Akıştaki *Listede yok* kaydı **Derse ekle** ile tek dokunuşta dersin öğrenci listesine eklenir.
  - **Etkinlikler:** liste/takvim. Etkinlikler dersin haftalık programından dönem boyunca kendiliğinden oluşur (ör. *BM305, her Salı 10:00–11:50, B204, 14 hafta* → 14 etkinlik). Elle yapılanlar: telafi ya da ek oturum, tek oturum için sınıf veya saat değişikliği, iptal. *Oturumu düzenle* ekranı tek oturumu değiştirir, haftalık programa dokunmaz: saat ya da sınıf değişikliği, ya da nedenli iptal ve isteğe bağlı telafi; öğrencilere bildirim. Önizleme oturum sayısını, devamsızlık hakkını ve cihazların ne alacağını gösterir. Yoklaması alınmış oturum iptal edilmez, yoklama listesinden düzeltilir. Yoklama penceresi varsayılanı: 10 dk önce açılır, 15. dakikadan sonra gelen geç sayılır. Katılımcı seçilmez, dersin öğrenci listesinden gelir.
  - **Etkinlik detayı (yoklama listesi):** dersin bütün listesi ve her öğrencinin durumu: Burda, Geç, Gelmedi, Mazeretli, Listede yok (§4.1). Durumlara göre sayılı süzgeç. Gelmeyenler katılımcı listesinden hesaplanır. Elle düzeltme yan panelde yapılır: yeni durum, gerekçe, isteğe bağlı not; kim, ne zaman ve neden kaydedilir, kayıt silinmez (§4.1). *Öğretmene bildir* istekleri listenin üstünde kart olarak görünür: *Düzelt* öğrenciyi gerekçesiyle düzeltme paneline getirir, *Kapat* isteği kapatır. CSV/Excel dışa aktarma.
  - **Dersler:** kod ve ad (*BM305 Nesnelerin İnterneti*), öğretim elemanları, dönem, haftalık saatler, sınıf, **öğrenci listesi**. Ders bilgileri ve öğrenci listesi **şimdilik panelden elle girilir** (K15). Liste yapıştırılarak ya da CSV ile toplu eklenebilir, öğrenci tek tek de eklenebilir. OBS aktarımı sonraki aşamadır. Kayıt durumu: aktif, bıraktı, dondurdu. Alttan, Erasmus gibi işaretler ve öğrencinin bölümü listede görünür. Telefonu eşleşmiş öğrenci sayısı, ortalama devam. *Ders ekle*: kod, ad, bölüm, dönem, öğretmenler, haftalık saatler (gün, saat, sınıf; en çok dört), yoklama kuralları (kurumdan ya da derse özel). Önizleme oturum sayısını, tatile düşen günleri ve devamsızlık hakkını gösterir; o saatte dolu sınıfı ve cihazı olmayan sınıfı uyarır. Öğrenci listesi ders kaydedildikten sonra eklenir.
  - **Öğrenci:** öğrencinin bütün dersleri ve devamı, eşleşmiş telefonları ve bağlı hesapları. Danışman ve yöneticiler görür.
  - **Sınıflar:** kod (*B204*), bina, kapasite, cihazlar, haftalık doluluk (hangi ders ne zaman). **Cihaz önerisi:** bir cihaz ~80 kişiye kadar. Gereken cihaz = ⌈min(dersin aktif öğrenci sayısı, sınıf kapasitesi) / 80⌉. Örnekler: B204'te (70 kişilik) 62 öğrencili BM305 için 1 cihaz yeter. A201'de (120) 112 öğrencili BM303 ve Amfi 1'de (200) 142 öğrencili BM101 için 2 cihaz önerilir. Eksik cihaz Sınıflar ve Dersler sayfalarında uyarı olarak görünür.
  - **Devam:** ders bazında öğrenci × hafta çizelgesi. Oran mazeretliler hariç hesaplanır (§4.1). Filtre: tümü, sınıra yaklaşan. Alttan, Erasmus gibi işaretler satırda görünür. Dışa aktarma.
  - **Cihazlar** (kurum yöneticisi): durum (yayında, çevrimiçi, çevrimdışı, güncelleme var), bağlı telefon, bekleyen kayıt, son eşitleme, sinyal, saat, firmware. *Cihaz ekle*: USB ile bağla (Web Serial, Chrome/Edge), sınıfı seç, ağ adı kendiliğinden verilir (`burda-B204`, ikinci cihaz `burda-B204-2`). Cihazın sınıfı, ağ adı ve şifresi burada ayarlanır ve uygulamalara iner (K14). Güncelleme dersten sonra kurulur. *Cihaz ayrıntısı*: son görülme, bekleyen kayıt, sinyal, saat, günün olayları (çevrimdışı kalma, eşitleme), sıradaki etkinlikler, ne yapılmalı adımları ve kaybolan cihaz için *Devre dışı bırak*.
  - **Ayarlar:** kurum (giriş yöntemi, varsayılan yoklama penceresi ve geç sayılma süresi, devamsızlık sınırı, sınır uyarısı, öğretim elemanının geriye dönük düzeltme süresi, saklama süresi), bölümler, dönemler ve tatiller, kullanıcılar ve roller.
  - **Kurumlar** (yalnızca admin): kurum açma, kurum yöneticisi atama, bütün sistemin durumu.
- **Roller** (K16). Bir kişinin birden çok rolü olabilir, ör. öğretmen ve danışman.
  - `admin` (sistem yöneticisi): sistemin tamamı, bütün kurumlar. Kurum açar, kurum yöneticisi atar. Kuruma bağlı değildir.
  - `inst_admin` (kurum yöneticisi): kurumdaki her şey. Sınıflar, cihazlar, kullanıcılar, ayarlar.
  - `dept_admin` (bölüm yöneticisi): kendi bölümlerinin dersleri, öğrenci listeleri ve etkinlikleri. Süresi geçmiş düzeltmeler.
  - `instructor` (öğretmen, öğretim elemanı): kendi dersleri ve etkinlikleri. Derse öğrenci ekleme, telafi, elle düzeltme (etkinlikten sonra `editWindowDays` gün içinde; sonrası bölüm ya da kurum yöneticisinindir).
  - `advisor` (danışman): danışmanı olduğu öğrencilerin bütün derslerindeki devamını, telefonlarını ve hesaplarını görür. Yoklama düzeltmez. Öğrenciye danışman panelden atanır (`students/{sid}.advisorUid`).
  - `student` (uygulama): kayıtlı olduğu dersler, kendi etkinlikleri, kayıtları ve devam özeti.
  - `device`: kendi etkinlikleri ve kendi kayıtları.

## 4. Veri modeli (Firestore)

```
institutions/{inst}                     { name, shortName, emailDomains[], studentNoPattern,
                                          defaults: { openBeforeMin, lateAfterMin },
                                          absenceLimitPct, notifyNearLimit, retentionMonths,
                                          editWindowDays: 14 | null,   // null: sınırsız
                                          credKeys: [{ keyId, pubKey }] }   // cihaz indirir
admins/{uid}                            { name, email }   // sistem yöneticisi, claim: admin: true

institutions/{inst}/
  members/{uid}                         { name, email, departmentIds[],
                                          roles: ["inst_admin" | "dept_admin" | "instructor" | "advisor"] }
  departments/{deptId}                  { code: "BM", name: "Bilgisayar Mühendisliği" }
  terms/{termId}                        { name: "2026 Güz", startDate, endDate, holidays[] }
  rooms/{roomId}                        { code: "B204", building, capacity: 70, deviceIds[] }
                                          // arayüzde "sınıf"
  devices/{deviceUid}                   { name: "burda-B204", roomId, ssid, enabled,
                                          lastSeenAt, lastSyncAt, pending, connected,
                                          rssi, clockOk, fw, targetFw }
                                          // deviceUid = cihazın Auth uid'i
  network/current                       { term, aps: [{ deviceId, ssid, psk, roomId, roomCode }] }
                                          // panelden ayarlanır, uygulama indirir (K14)
  students/{studentId}                  { no, name, email, departmentId, status, advisorUid?,
                                          authUids[], createdBy: "panel" | "app",
                                          phones: [{ keyId, pubKey, label, pairedAt, credExp }] }
  students/{studentId}/courses/{courseId}
                                        { present, late, absent, excused, total }   // summarize yazar
  revocations/{keyId}                   { studentId, revokedAt, credExp }
  courses/{courseId}                    { code: "BM305", name: "Nesnelerin İnterneti",
                                          departmentId, termId, instructorUids[], roomId,
                                          schedule: [{ day: 2, start: "10:00", end: "11:50" }],
                                          obsCode, obsSyncedAt, activeCount, pairedCount }
  courses/{courseId}/enrollments/{studentId}
                                        { instId, studentId, no, name, departmentId,
                                          status: "active" | "dropped" | "frozen",
                                          kind: null | "alttan" | "erasmus" | "diger",
                                          source: "obs" | "manual", addedBy?, updatedAt }
  events/{eventId}                      { courseId, departmentId, instructorUids[], title,
                                          roomId, roomOverride, deviceIds[], startAt, endAt,
                                          kind: "regular" | "makeup", openBeforeMin, lateAfterMin,
                                          roster: [studentId], rosterAt,
                                          status: "planned" | "open" | "closed" | "cancelled",
                                          counts, createdBy, updatedAt }
  events/{eventId}/attendance/{studentId}
                                        { instId, studentId, deviceId, deviceTime, timeSource,
                                          clientTime, receivedAt, phoneKeyId, proof,
                                          listed, flags[], source: "device" | "manual",
                                          status: null | "present" | "late" | "excused" | "absent",
                                          reason?, note?, editedBy?, editedAt? }
  events/{eventId}/attendance/{studentId}/edits/{editId}
                                        { from, to, reason, note, by, at }   // düzeltme izi
  events/{eventId}/requests/{studentId} { reason, createdAt, status }   // "Öğretmene bildir"
```

- **Sınıf odadır.** Arayüzde "sınıf" *B204* gibi bir odadır (derslik), kodda `rooms`. Öğrenci grubu diye bir kavram yok. Cihaz sınıfa bağlıdır.
- **Ders.** `courses` bir dönemlik derstir: kod, ad, öğretim elemanları, haftalık saatler, sınıf. Öğrenci listesi dersin `enrollments` alt koleksiyonudur. Belge kimliği `studentId` olduğu için aynı öğrenci bir derste iki kez olamaz.
- **Ders kaydı (`enrollments`)** şimdilik panelden elle girilir (`source: "manual"`, K15). OBS aktarımı gelince oradan gelenler `source: "obs"` olur ve aktarım elle girilen kayıtlara dokunmaz. Dersi bırakan öğrenci `dropped`, kaydını donduran `frozen` olur. Kayıt silinmez, eski yoklamaları yerinde kalır. Alttan, Erasmus gibi işaretler (`kind`) ve öğrencinin bölümü kaydın üzerindedir. Ad ve numara panelde listeyi tek okumayla göstermek için kayda kopyalanır.
- **Etkinlik.** `planEvents` dersin haftalık programından dönemin etkinliklerini üretir. `title` ders adı ve tarihten üretilir: *Nesnelerin İnterneti · 2026-12-08*. Etkinlik sınıfı dersten alır. Tek oturumluk değişiklikte (ör. telafi) `roomId` değişir ve `roomOverride: true` olur. Cihazlar (`deviceIds`) etkinliğin sınıfından gelir. Saatler UTC tutulur, panelde Europe/Istanbul olarak gösterilir.
- **Katılımcı listesi (`roster`)** dersin `active` kayıtlarının opak `studentId` listesidir. Listeyi `buildRoster` üretir. Cihaz ad ve öğrenci numarası görmez. 200 kişilik liste ~5 KB'tır. Uygulama kendi etkinliklerini `roster array-contains <studentId>` sorgusuyla, kayıtlı olduğu dersleri `enrollments` collection group sorgusuyla bulur.
- **Derse ekle.** Panel *Listede yok* kaydındaki öğrenciyi dersin `enrollments` listesine ekler (`source: "manual"`) ve kayıtta `listed: true` yapar. Sonraki etkinliklerin listesi yeniden üretilir.
- **Kayıt kimliği `studentId`'dir.** Bir öğrencinin bir etkinlikte tek kaydı olur. İki cihazlı sınıfta ikinci cihazın yüklemesi "zaten var" cevabı alır ve başarı sayılır, kopya oluşmaz. Cihaz kendi içinde yerel sıra numarası tutar (eşitleme imleci için).
- **`proof`** `{ nonce, sig }` alanıdır. Telefonun imzası kayıtla buluta gider, sunucu sonradan doğrulayabilir (R11).
- **Öğrenci kaydı.** Öğrenci panelden (ders listesine eklenirken) ya da uygulamadan (numarasını yazınca) oluşur. Uygulama önce kurumda aynı `no` ile kayıt arar, bulursa hesabı ona bağlar (`authUids`), bulamazsa yeni kayıt açar (`createdBy: "app"`). Numara doğrulanmaz (K1).
- **Telefonlar.** `phones` öğrencinin eşleşmiş bütün telefonlarıdır. Telefon kaldırılınca anahtarı `revocations`'a girer.
- Ham MAC adresi ve eski `macHash` alanı tutulmaz. Telefonu anahtarı tanımlar.
- `departmentId` ve `instructorUids` etkinliğe de kopyalanır. Liste sorgularının kurallarda kanıtlanabilmesi için gerekir.
- Kayıt alınmış bir etkinliğe cihaz eklenebilir ama cihaz çıkarılamaz. Yoksa eski cihazın yüklemeleri kurala takılır.
- `network/current` WiFi şifrelerini taşır ve kurumun öğrencilerine açıktır. Amaç gizlilik değil, sınıf dışından rastgele bağlantıyı zorlaştırmaktır (K9).

### 4.1 Yoklama durumu ve düzeltme

| Durum | Ne zaman | Kayıt |
|---|---|---|
| **Burda** | Kayıt `startAt + lateAfterMin` içinde | Cihaz kaydı, `status: null` |
| **Geç** | Kayıt `startAt + lateAfterMin` sonrasında | Cihaz kaydı, `status: null` |
| **Gelmedi** | Listede var, kaydı yok | Belge yok; elle verilirse `status: "absent"` |
| **Mazeretli** | Öğretim elemanı mazeret kabul etti | `status: "excused"`, kayıt yoksa `source: "manual"` belge |
| **Listede yok** | Kayıt var, öğrenci listede değil (§6) | `listed: false`; *Derse ekle* ile Burda ya da Geç'e döner |

- **`status` boşsa** durum saatten hesaplanır. Elle düzeltme `status` alanını yazar ve saatin önüne geçer. Cihaz `status` yazmaz.
- **Devam oranı** = (Burda + Geç) / (işlenen oturum − Mazeretli). Geç devam sayılır. Mazeretli oturum hem paydan düşer hem devamsızlık hakkını kullanmaz.
- **Devamsızlık hakkı** = ⌊dersin dönemdeki oturum sayısı × `absenceLimitPct`⌋. Örnek: 14 haftalık, haftada bir oturumlu derste %30 → 4 hak. `notifyNearLimit` açıksa son hakta öğrenciye bildirim gider.
- **Düzeltme izi.** Kayıt silinmez. Her düzeltme `edits` alt koleksiyonuna değişmez bir satır yazar: önceki ve yeni durum, gerekçe, not, kim, ne zaman. Kayıttaki `reason`, `editedBy`, `editedAt` son düzeltmeyi gösterir. Panel listesindeki kaynak sütunu bunu okur: *Elle · telefonu yanında değildi*.
- **Gerekçeler** sabit bir listedir: Telefonu yanında değildi, Cihaz sorunu, Belgeli mazeret, Diğer. Not alanı serbesttir. Sağlık ayrıntısı yazılmaz, rapor sisteme yüklenmez (§8).
- **Süre.** Öğretim elemanı etkinliğin bitişinden sonra `editWindowDays` gün (varsayılan 14) içinde düzeltebilir. Sonrası bölüm ya da kurum yöneticisinindir. `null` sınır koymaz.
- **Öğrenci görür.** Her düzeltme öğrenciye bildirim olarak gider ve uygulamadaki Ders detayında görünür. Öğrenci yanlış gördüğü kaydı *Öğretmene bildir* ile sorar.

**Kural taslağı:**

```
function isAdmin()        { return request.auth.token.admin == true; }    // sistem yöneticisi
function mine(inst)       { return request.auth.token.inst == inst; }
function has(r)           { return r in request.auth.token.roles; }
function isDevice(inst)   { return mine(inst) && has("device"); }
function isStudent(inst)  { return mine(inst) && has("student"); }
function manages(inst, d) {             // yönetici; d: ders ya da etkinlik belgesinin verisi
  return isAdmin() || (mine(inst) && (has("inst_admin")
      || (has("dept_admin") && d.departmentId in request.auth.token.depts)));
}
function teaches(inst, d)   { return mine(inst) && has("instructor") && request.auth.uid in d.instructorUids; }
function canManage(inst, d) { return manages(inst, d) || teaches(inst, d); }

match /institutions/{inst}/students/{sid} {
  function st() { return get(/databases/$(database)/documents/institutions/$(inst)/students/$(sid)).data; }
  allow read: if isAdmin() || (mine(inst) && (has("inst_admin") || has("dept_admin")))
              || (isStudent(inst) && sid == request.auth.token.sid)
              || (mine(inst) && has("advisor") && resource.data.advisorUid == request.auth.uid);
  match /courses/{courseId} {           // devam özeti; danışman bütün derslerini görür
    allow read: if isAdmin() || (mine(inst) && has("inst_admin"))
                || (isStudent(inst) && sid == request.auth.token.sid)
                || (mine(inst) && has("advisor") && st().advisorUid == request.auth.uid);
  }
}

match /institutions/{inst}/courses/{courseId} {
  function course() { return get(/databases/$(database)/documents/institutions/$(inst)/courses/$(courseId)).data; }
  allow read:  if canManage(inst, resource.data)
               || (isStudent(inst) && exists(/databases/$(database)/documents/institutions/$(inst)/courses/$(courseId)/enrollments/$(request.auth.token.sid)));
  allow create, update: if canManage(inst, request.resource.data);

  match /enrollments/{sid} {
    allow read, write: if canManage(inst, course());   // Derse ekle. OBS aktarımı Functions'tan yazar.
  }
}

match /{path=**}/enrollments/{sid} {    // öğrencinin kendi ders kayıtları
  allow read: if has("student")
              && resource.data.instId == request.auth.token.inst
              && resource.data.studentId == request.auth.token.sid;
}

match /institutions/{inst}/events/{eventId} {
  function instData() { return get(/databases/$(database)/documents/institutions/$(inst)).data; }
  allow read:  if canManage(inst, resource.data)
               || (isDevice(inst)  && request.auth.uid in resource.data.deviceIds)
               || (isStudent(inst) && request.auth.token.sid in resource.data.roster);
  allow create, update: if canManage(inst, request.resource.data);

  match /attendance/{sid} {
    function ev() { return get(/databases/$(database)/documents/institutions/$(inst)/events/$(eventId)).data; }
    function inWindow() {                       // öğretmen için geriye dönük düzeltme süresi
      return manages(inst, ev()) || instData().editWindowDays == null
          || request.time < ev().endAt + duration.value(instData().editWindowDays, 'd');
    }
    allow read:   if canManage(inst, ev()) || (isStudent(inst) && sid == request.auth.token.sid);
    allow create: if (isDevice(inst) && request.resource.data.deviceId == request.auth.uid
                                     && request.auth.uid in ev().deviceIds
                                     && request.resource.data.status == null)
                  || (canManage(inst, ev()) && inWindow() && request.resource.data.source == "manual"
                      && request.resource.data.editedBy == request.auth.uid);
    allow update: if canManage(inst, ev()) && inWindow()   // elle düzeltme, Derse ekle
                  && request.resource.data.editedBy == request.auth.uid;
    allow delete: if false;                     // silinmez, gerekçeyle düzeltilir

    match /edits/{editId} {                     // düzeltme izi: yalnızca eklenir
      allow read:   if canManage(inst, ev());
      allow create: if canManage(inst, ev()) && inWindow() && request.resource.data.by == request.auth.uid;
      allow update, delete: if false;
    }
  }
}
// Öğrenci kendi yoklama kayıtlarını collection group sorgusuyla okur (instId ve studentId alanlarıyla).
// devices/{uid}: cihaz sadece kendi belgesinde durum alanlarını güncelleyebilir.
// students/{sid}: phones ve authUids alanlarını sadece Function'lar yazar (numara bağlama, issueCredential, telefon kaldırma).
// admins/{uid}: sadece admin okur ve yazar. admin claim'ini setClaims bu koleksiyondan verir.
```

## 5. Eşitleme protokolü (cihaz → Firebase)

Tetikleyiciler: açılışta, internet varken boşta her ~5 dakikada bir, **etkinlik açıkken yeni kayıt geldikçe (~5 sn içinde, toplu)** ve etkinlik kapanınca.

1. STA bağlantısı kurulur (kayıtlı ağlar sırayla denenir). **Etkinlik açıkken yeni bağlantı denenmez.**
2. NTP ile saat alınır, DS3231 güncellenir.
3. Auth: NVS'teki refresh token ile `securetoken.googleapis.com` üzerinden ID token alınır (1 saat geçerli). İlk kurulumda `accounts:signInWithPassword` kullanılır.
4. **Yükleme:** bekleyen kayıtlar 50'lik paketler halinde `documents:batchWrite` ile `events/{eventId}/attendance/{studentId}` yoluna gönderilir. Her yazmada `currentDocument.exists = false` ön koşulu ve `receivedAt` için sunucu zamanı (`REQUEST_TIME`) kullanılır. "Zaten var" cevabı başarı sayılır. İmleç sadece onaylanan kayıtlar kadar ilerler.
5. **İndirme:** `deviceIds` içinde bu cihazın olduğu ve önümüzdeki 14 gün içindeki etkinlikler (katılımcı listeleriyle), kurumun imza açık anahtarları ve iptal listesi indirilir, `/cache/` altına yazılır. İptal edilen ya da başka sınıfa taşınan etkinlikler bu sırada düşer.
6. **Durum bildirimi:** `devices/{uid}` belgesinde `lastSeenAt`, `lastSyncAt`, `pending`, `connected`, `rssi`, `clockOk` ve `fw` güncellenir. Ders saatinde 2 dakikada bir, boşta 5 dakikada bir.
7. Hata olursa üstel bekleme ile yeniden denenir. Yerel kayıtlar **onay gelmeden asla silinmez**.
8. `targetFw` farklıysa güncelleme etkinlik penceresi dışında indirilip kurulur (Faz 5).

## 6. Cihazdaki kurallar

- **Aktif etkinlik** `startAt − openBeforeMin` ile `endAt` arasındadır. AP bu pencerede açıktır. Admin sayfasından elle başlatılabilir, bitirilebilir veya uzatılabilir.
- **Doğrulama sırası:** nonce (tek kullanımlık, ~30 sn) → kurum imzası (indirilen açık anahtarla) → süre (`exp`) → kurum (`instId`) → iptal listesi → telefon imzası. Biri tutmazsa kayıt alınmaz, uygulamaya sebebi döner. Kurum imzası doğrulanan kimlik önbelleğe alınır.
- **Listede yok:** öğrenci etkinliğin katılımcı listesinde değilse (derse kayıtlı değil, dersi bırakmış ya da kaydını dondurmuş) kayıt **yine alınır**, `listed: false` ve `flags: ["unlisted"]` ile işaretlenir. Eski `allowUnknown` ayarı kalktı.
- **Tekrar:** aynı öğrenci aynı etkinlikte ikinci kez giriş yaparsa *"Zaten kayıtlısın (10:02)"* mesajı döner ve yeni kayıt oluşmaz.
- **Telefon başına tek öğrenci:** anahtar tek öğrenciye bağlıdır. Aynı telefonla başka öğrenci adına kayıt verilemez. Eski MAC tabanlı kontrol kalktı.
- **Geç kalma:** `startAt + lateAfterMin` sonrasındaki kayıtlar panelde "geç" olarak gösterilir. Cihaz bu bilgiyi ayrıca tutmaz. Elle düzeltilen kayıtta `status` saatin önüne geçer (§4.1).
- **Kapasite:** aynı anda en fazla ~10 telefon. Cevaptan ~3 sn sonra telefon düşürülür. O etkinlikte kaydı olan telefon yeniden bağlanırsa hemen düşürülür. Bunun için MAC adresi sadece RAM'de, etkinlik boyunca tutulur, diske yazılmaz.
- **Saat yoksa** (hiç senkronize olmamış ve RTC de yok): ilk gelen telefonun imzalı `clientTime` değeri saat olarak alınır (`timeSource: "phone"`). Bu da yoksa kayıt `bootId + uptimeMs` ile tutulur, saat sonradan öğrenilince düzeltilir.

## 7. Teknik değerlendirme: riskler ve önlemler

| # | Risk | Etki | Önlem |
|---|---|---|---|
| R1 | **Eşzamanlı bağlantı sınırı.** SoftAP'nin üst sınırı IDF'e göre 10–15 istemci, pratikte kararlı çalışan ~8–10. | Kalabalık derste kuyruk oluşur. | Kayıttan ~3 sn sonra telefon ağdan düşürülür. Eşleşmiş telefonda hedef akış ~2–5 sn. 10 eşzamanlı bağlantıyla kuramsal sınır dakikada 100'ün üstünde. Gerçek değer **Faz 0'da ölçülecek.** DHCP kira süresi 1 dakikaya indirildi: varsayılan 120 dk ve 100 adreslik havuz kalabalık derste tükenir. **İlk ölçüm (2026-12-12):** ESP32-S3'te (240 MHz, mbedTLS) ECDSA P-256 doğrulaması ~242 ms, imza ~122 ms. HTTP sunucusu istekleri tek görevde işlediği için 10 telefon aynı anda gelirse sonuncusu ~2,4 sn bekler. Kurum imzası önbelleğe alınmazsa süre ikiye katlanır. Cihaz sayısı sınıf kapasitesine ve dersin mevcuduna göre önerilir (§3.5). Uygulama dolu cihazda rastgele bekleyip yeniden dener. |
| R2 | **Telefonların arka plan trafiği.** Bağlanan telefonlar DNS ve HTTPS istekleri atabilir. | HTTP sunucusunun soketleri dolar. | Android'de ağ sadece uygulamaya açık olduğu için trafik azdır. 443 dinlenmez (anında RST), DNS cevaplanmaz. LRU ile soket boşaltma, kısa zaman aşımı, artırılmış lwIP soket sınırı. |
| R3 | **İşletim sistemi izinleri ve bağlanma davranışı.** Android'in onay penceresi, iOS'un katılma onayı ve yerel ağ izni sürüme ve üreticiye göre değişir. Sonraki sürümlerde API davranışı değişebilir. | Tek dokunuşluk akış uzar ya da bağlanılamaz. | Faz 0'da test matrisi: iOS ve Android'in güncel iki büyük sürümü, birkaç üretici. İzinler karşılamada önceden istenir. *Bağlanamadı* ekranı sorunu adıyla söyler. Bağlanma kodu platform kanalında tek yerde durur, her büyük sürümde matris tekrarlanır. **İlk uçtan uca deneme (2026-12-12, iPhone 17 Pro, release):** imzalı checkin alındı, toplam ~7,5 sn: ağa katılma 4,9 sn (sistemin katılma onayına dokunmak dahil), hello 2,3 sn, imza 24 ms, checkin 267 ms (cihazda doğrulama 243 ms). Ağ telefonda zaten kayıtlıyken katılma 1,1 sn, hello 53 ms sürmüştü. Hello'daki gecikmenin kaynağı (arayüzün hazır olması ya da yerel ağ izni) henüz ayrılmadı. |
| R4 | **Uygulaması ya da telefonu olmayan öğrenci** (telefon bozuk, şarj bitmiş, uygulama yüklü değil). | Yoklama veremez. | Öğretim elemanı panelden gerekçeyle ekler (`source: "manual"`). Web yedeği şimdilik yok (K13). |
| R5 | **Telefonun ağa kendiliğinden tekrar bağlanması**, örneğin koridordan geçerken. | Boşuna bağlantı yuvası dolar. | Uygulama ağı kalıcı kaydetmez (Android specifier, iOS `joinOnce`), telefon kendiliğinden bağlanmaz. AP sadece etkinlik penceresinde açık. O etkinlikte kaydı olan telefon anında düşürülür. |
| R6 | **Arkadaşı yerine yoklama vermek.** Şimdilik öğrenci numarası doğrulanmadan kabul edilir (K1). Başkasının numarasını kendi telefonuna yazan, onun yerine yoklama verebilir. | Güvenilirlik zedelenir. | Ders projesi için bilinçli bir kabul. Görünürlük: panel öğrencinin hesap ve telefon sayısını, *Yeni telefon* işaretini gösterir. Bir numaraya birden çok hesap bağlanırsa uyarı çıkar. Telefona bağlı anahtar, aynı telefonla iki öğrenci adına kayıt verilmesini önler. Numara doğrulaması sonra eklenir (kademeler aşağıda). |
| R7 | **Saat kaybı.** ESP32'de pilli saat yok. | Kayıt zamanları yanlış olur. | DS3231, telefon saati yedeği ve `bootId + uptime` ile sonradan düzeltme. |
| R8 | **Okul ağı.** Web girişli kampüs ağı ESP32 için kullanılamaz. eduroam (WPA2-Enterprise/PEAP) destekleniyor ama sertifika ve kimlik ayarı gerekiyor. | Cihaz hiç eşitleyemez. | **Faz 0'da gerçek ağda denenecek.** Gerekirse IoT ağı/VLAN istenir. Acil durumda öğretim elemanının telefon hotspot'u kullanılır. |
| R9 | **AP ile STA aynı kanalı paylaşır.** STA ağ taraması yaparken kanal değişir. | Etkinlik sırasında telefonlar kopar. | Etkinlik açıkken STA tarama ve yeniden bağlanma kapalı. Mevcut bağlantı varsa yükleme yine yapılabilir. |
| R10 | **Veri kaybı** (güç kesintisi, flash). | Yoklama kaybolur. | LittleFS güç kesintisine dayanıklıdır. Kayıtlar yalnızca eklenir. Firebase onayı gelmeden silinmez. |
| R11 | **Cihazın çalınması veya kimlik bilgilerinin sızması.** | Sahte kayıt yazılabilir. | Cihaz hesabı sadece kendi etkinliklerine yazabilir, panelden devre dışı bırakılır. Cihaz öğrenci adına imza üretemez: her kayıt telefonun imzasını taşır, sunucu bunu doğrular (Faz 5). Cihazda kişi listesi yok, sadece opak kimlikler var. Üretimde flash encryption açılır. |
| R12 | **Kurum imza anahtarının sızması.** | Sahte öğrenci kimliği üretilebilir. | Anahtar Cloud KMS'te durur, dışarı çıkmaz. `credKeys` birden çok anahtar taşır, anahtar döndürülebilir. |
| R13 | **Veri konumu ve KVKK** (ertelendi, K11). Firebase'in Türkiye bölgesi yok. Kamu üniversiteleri yurt içinde barındırma isteyebilir. | Ticari satış engellenebilir. Ders projesi için engel değil. | Satıştan önce hukuki görüş. Yurt içi şartı çıkarsa arka uç taşınır. Cihaz ve uygulama protokolü aynı kalır, iş arka uçtadır. |
| R14 | **Elle girilen listeler ve ders kaydı değişimi.** Listeler şimdilik elle girilir (K15). Ders kayıtları dönem başında (ekle-bırak haftası) sık değişir. | Listeler eskir, yazım hatası olur. | Listede olmayan öğrencinin kaydı yine alınır, *Derse ekle* açığı kapatır. Yapıştırma ve CSV ile toplu giriş. OBS aktarımı sonraki aşamada (kurum başına uyarlayıcı). |

**Sahte yoklamaya karşı kademeler:**
1. **v1:** WiFi menzili (TX gücü sınıfın büyüklüğüne göre düşürülür) + telefona bağlı anahtar ve kurum imzalı kimlik + tek kullanımlık nonce + öğrenci başına tek kayıt + listede olmayanların işaretlenmesi + hesap ve telefon sayısının panelde görünmesi. Öğrenci numarası doğrulanmaz (K1).
2. **v2:** Öğrenci numarası doğrulaması (okul e-postası alan adı ya da OBS). Öğrenci başına telefon sayısı sınırı (kurum ayarı). Anahtar kullanımında cihaz kilidi veya biyometri (Secure Enclave / Keystore erişim kuralı). Sunucuda imza doğrulama. Alışılmadık örüntülerin işaretlenmesi.
3. **v3:** OLED'de dönen kod.

## 8. Güvenlik ve KVKK

> **Şimdilik ders projesi** (K11). KVKK ayrıntıları ve veri konumu ticari kullanımdan önce ele alınacak. Aşağıdaki maddeler o zaman için not, güvenlik maddeleri bugün de geçerli.

- **Rol dağılımı:** üniversite veri sorumlusu, burda veri işleyendir. Her kurumla veri işleme sözleşmesi yapılır.
- **Kişisel veriler:** öğrenci no, ad soyad, okul e-postası, bölüm, ders kayıtları (alttan, Erasmus gibi işaretlerle), yoklama kayıtları ve düzeltme izleri, eşleşmiş telefonların açık anahtarları, bağlı hesaplar. Ham MAC tutulmaz, sadece etkinlik boyunca cihazın RAM'inde durur.
- Cihaz ad ve öğrenci numarası taşımaz, sadece opak `studentId` bilir. Çalınan cihazdan kişi listesi çıkmaz.
- Uygulamada girişten sonra ayrı bir *Aydınlatma* adımı vardır: ne tutulur, ne tutulmaz (konum, MAC adresi, rehber, fotoğraflar), ne zaman silinir ve veri sorumlusunun üniversite olduğu. Öğrenci okuduğunu işaretlemeden devam edemez; tam metne bağlantı verilir.
- **Mazeret ve sağlık verisi.** Sağlık verisi KVKK'da özel nitelikli kişisel veridir. burda tanı, rapor ya da belge saklamaz; mazeret gerekçesi yalnızca *Belgeli mazeret* der, belgenin kendisi üniversitenin kendi sürecinde kalır. Not alanının altında sağlık ayrıntısı yazılmaması uyarısı durur. Hukuki görüşte bu da sorulur (K11).
- **Veri konumu:** Firestore `europe-west3` (Frankfurt) bölgesindedir. Firebase'in Türkiye bölgesi yok (yazım tarihinde, doğrulanmalı). KVKK'nın 2024 değişikliğinden sonra yurt dışı aktarım yeterlilik kararı ya da standart sözleşme gibi güvencelere bağlı. Kamu üniversiteleri ayrıca yurt içinde barındırma isteyebilir. **Satıştan önce hukuki görüş alınır** (K11, R13).
- Saklama süresi kurum ayarıdır (ör. dönem sonu + 1 yıl). Panelden toplu silme yapılabilir.
- **Kurumlar birbirinden ayrıdır.** Her yol `institutions/{inst}` altındadır, kurallar tokendeki `inst` ile eşleşmeyi şart koşar. Kurallar emulator testleriyle doğrulanır, kurumlar arası erişim testi şarttır.
- **Gizli anahtarlar:** kurum imza anahtarı Cloud KMS'te, telefon anahtarı Secure Enclave / Keystore'da. Cihaz admin sayfası PIN ile korunur. WiFi şifreleri ve cihaz kimlik bilgileri NVS'te durur (üretimde şifreli NVS).
- Yerel ağda HTTPS yok. Kabul edilebilir, çünkü taşınan veri imzalı ve tek kullanımlık, kişisel veri olarak sadece opak kimlik var ve trafik sınıfın içinde kalıyor.

## 9. Repo yapısı ve yol haritası

```
burda/
├── PROJE.md · PRODUCT.md · DESIGN.md
├── design/              # arayüz taslağı (tek sayfa HTML)
├── firmware/            # ESP32-S3 (PlatformIO)
│   ├── platformio.ini
│   ├── partitions.csv
│   └── src/
├── app/                 # öğrenci uygulaması (Flutter, iOS + Android)
├── panel/               # Vue 3 + Vite web paneli
└── firebase/            # firebase.json, firestore.rules, firestore.indexes.json
    └── functions/       # Cloud Functions (TypeScript)
```

| Faz | Kapsam | Bitti sayılır |
|---|---|---|
| **0 — Riskli kısmı kanıtla** | SoftAP + HTTP API, istemciyi düşürme. **Asgari Flutter uygulaması:** Android ve iOS'ta uygulama içinden cihaza bağlanıp kayıt bırakma. ESP32-S3'te ECDSA P-256 doğrulama süresi. Okul ağına bağlanma denemesi. | İzin pencereleri, bağlanma süresi ve mobil verinin davranışı iOS ve Android'in güncel iki büyük sürümünde yazıldı. **10 veya daha fazla telefonla** eşzamanlılık ve telefon başına süre ölçüldü. R1, R2, R3 ve R8 için notlar yazıldı. |
| **1 — Çevrimdışı yoklama** | LittleFS kayıt, NVS ayarlar, saat (RTC/telefon), kimlik doğrulama ve §6 kuralları, admin sayfası, LED durumu. | İnternetsiz bir derste baştan sona yoklama alınıyor. Elektrik kesilip gelince kayıp yok. |
| **2 — Firebase** | `burda-yoklama` projesinde Firestore, Auth (Google, e-posta/şifre) ve Blaze. Çok kurumlu şema, roller ve custom claim'ler, kurallar ve emulator testleri. Functions: `issueCredential`, `setClaims`, `claimStudentNo`, `planEvents`, `buildRoster`, `summarize`. Cihazda REST istemcisi: giriş, yükleme, indirme, durum bildirimi. | Kayıtlar Firestore'da. Tekrar göndermede ve iki cihazlı sınıfta kopya oluşmuyor. Kurallar yetkisiz ve kurumlar arası erişimi reddediyor. |
| **3 — Web paneli** | Giriş ve roller (admin, kurum ve bölüm yöneticisi, öğretmen, danışman), kurumlar, dersler ve öğrenci listeleri (elle, yapıştırma, CSV), haftalık programdan etkinlik üretme, telafi ve sınıf değişikliği, sınıflar ve cihaz önerisi, cihaz bilgileri (ağ adı, şifre) ve atama, canlı liste, Derse ekle, elle düzeltme, devam çizelgesi, öğrenci ve danışman görünümü, dışa aktarma, cihaz kurulumu (Web Serial). | Öğretim elemanı dersini ve öğrenci listesini görüyor, dönemin etkinlikleri kendiliğinden oluşuyor, canlı yoklamayı izleyebiliyor. |
| **4 — Öğrenci uygulaması** | Google ya da e-posta ile giriş, öğrenci numarası, telefon eşleştirme (birden çok telefon), cihaz bilgilerini indirme, Bugün ve yoklama akışı (Bağlanıyor, Burda!, Listede yok, Bağlanamadı), Derslerim, Devamım, Profil, TR/EN, bildirimler. App Store ve Google Play yayını. | Eşleşmiş telefon internetsiz bir sınıfta ~2–5 sn'de yoklama veriyor. Kaydın yolculuğu (telefonda, cihazda, panelde) doğru görünüyor. |
| **5 — Sağlamlaştırma ve pilot** | OTA, OLED, amfi ölçeğinde yük testi, sunucuda imza doğrulama, kural güvenlik incelemesi, flash encryption. Bir derste pilot. | Bir ders bir dönem boyunca burda ile yoklama alıyor. |

**v1 kapsamı dışında:** öğrenci numarası doğrulaması (K1), OBS aktarımı (K15), KVKK metinleri ve sözleşmeler (K11), BLE, NFC veya yüz tanımayla yoklama, uygulamasız web yedeği (K13), kurum SSO'su (SAML/OIDC), cihazda plansız (etkinliksiz) oturum, OBS'ye yoklama geri yazma.

## 10. Açık kararlar

**Verilen kararlar (2026-12-08):**
- Şimdilik bir ders projesi olarak kullanılır. Yapı çok kurumludur, ileride üniversitelere satışa hazır kalır.
- Öğrenci tarafı Flutter uygulamasıdır, captive portal yok.
- Öğrenci grubu (*BM 3-A* gibi) diye bir kavram yok. Her dersin kodu, haftalık saati, sınıfı ve kendi öğrenci listesi vardır (şimdilik elle, ileride OBS ders kaydı). Öğrenci derse tek tek de eklenebilir.
- Arayüzde "sınıf" odadır (derslik). Etkinlik sınıfı dersten alır, tek oturum için değiştirilebilir.
- Listede olmayan öğrencinin kaydı alınır, işaretlenir, *Derse ekle* ile derse eklenebilir.
- Cihaz sayısı sınıf kapasitesine ve dersin mevcuduna göre önerilir, cihaz başına ~80 kişi.

Ayrıntı: `PRODUCT.md`.

| # | Soru | Karar / öneri |
|---|---|---|
| K1 | Öğrenci kimliği nasıl kanıtlanır? | **Karar verildi:** kimlik telefona bağlıdır (anahtar + kurum imzalı kimlik, §3.3). Bir öğrencinin birden fazla telefonu olabilir. Şimdilik öğrencinin yazdığı numara doğrulanmadan kabul edilir. |
| K2 | Öğrenci listeleri nereden gelir? Liste dışı öğrenci kabul edilecek mi? | **Karar verildi:** her dersin kendi listesi vardır. Şimdilik panelden elle girilir (K15), ileride OBS'deki ders kaydından gelir (eklenen, bırakan, donduran). Liste dışı öğrenci her zaman kabul edilir ve işaretlenir. |
| K3 | Okulda ESP32'nin bağlanacağı ağ türü ne: WPA2-Personal, eduroam, web girişli? | Faz 0'da denenecek. Belirleyici bilgi. |
| K4 | Cihazda ekran (OLED) ve DS3231 olacak mı? | DS3231 evet. OLED isteğe bağlı: QR artık gerekmiyor, sayaç ve durum için yararlı. |
| K5 | Firmware: Arduino (PlatformIO) mu, ESP-IDF mi? | Arduino-ESP32 3.x / PlatformIO, gerektiğinde IDF API'leri. |
| K6 | Panel: Vue 3 uygun mu? Panel girişi nasıl olacak? | Vue 3. Giriş öğrencilerle aynı: Google ya da e-posta/şifre (Firebase Auth). |
| K7 | Bir cihaz bir sınıfa mı sabit, yoksa öğretim elemanı cihazı yanında mı taşıyacak? | Sınıfa sabit (`burda-B204`). Kalabalık sınıfta ikinci cihaz (`burda-B204-2`). Telafi başka sınıfta yapılırsa o sınıfın cihazı kullanılır. |
| K8 | Ölçek: kaç sınıf ve cihaz, sınıf kapasiteleri, en kalabalık ders? | İlk kurumdan alınacak. Cihaz önerisi (§3.5) ve R1 ölçümü bu sayılarla yorumlanacak. |
| K9 | Yoklama ağı açık mı olsun, şifreli mi? | WPA2 şifreli. Şifre uygulamaya kurum verisiyle iner, QR gerekmez. Dönem başında değişir. |
| K10 | Firebase planı: Spark mı, Blaze mı? | **Karar verildi:** Blaze + bütçe uyarısı. Proje `burda-yoklama` kuruldu ve Blaze'de (2026-12-08). Firestore `europe-west3`'te oluşturuldu, Auth'ta Google ve e-posta/şifre açıldı. Kalan: bütçe uyarısı. |
| K11 | Veri nerede duracak? KVKK açısından yurt dışında barındırma mümkün mü? | **Ertelendi:** şimdilik ders projesi. Ticari kullanımdan önce hukuki görüş alınır (R13). |
| K12 | Öğrenci uygulamaya nasıl giriş yapar? | **Karar verildi:** Google ile ya da e-posta/şifreyle, Firebase Auth. Kurum SSO'su (SAML/OIDC) sonra. |
| K13 | Uygulaması olmayan öğrenci için web yedeği olacak mı? | v1'de yok. Öğretim elemanı panelden gerekçeyle ekler. Talep gelirse pilottan sonra. |
| K14 | Uygulama hangi cihaza bağlanacağını nasıl bilir? | **Karar verildi:** uygulama cihaza WiFi ile bağlanır. Cihazların sınıfı, ağ adı ve şifresi panelden ayarlanır ve uygulamada kayıtlıdır. BLE yok. Derse kayıtlı öğrenci sınıfı etkinlikten bilir, listede olmayan öğrenci sınıfı listeden seçer. |
| K15 | Ders bilgileri ve listeler OBS'den mi gelecek? | **Karar verildi:** şimdilik panelden elle girilir (yapıştırma ve CSV dahil). OBS aktarımı sonraki aşamada. |
| K16 | Hangi roller olacak? | **Karar verildi:** admin (sistemin tamamı), kurum yöneticisi, bölüm yöneticisi, öğretmen, danışman. Bir kişinin birden çok rolü olabilir. Danışman, öğrencilerinin bütün derslerindeki devamı, telefonlarını ve hesaplarını görür, yoklama düzeltmez. Öğrenciye danışman panelden atanır. |
