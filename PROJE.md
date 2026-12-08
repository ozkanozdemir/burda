# burda — ESP32 ile WiFi üzerinden yoklama

> Durum: **taslak / tasarım aşaması** · Son güncelleme: 2026-12-08 · Ürün kararları: `PRODUCT.md` · Arayüz: `design/index.html`, `DESIGN.md`

## 1. Özet

burda üniversitelere satılan bir yoklama sistemidir. Her üniversite ayrı bir **kurum** olarak açılır. Kurumun kendi bölümleri, dersleri, sınıfları, cihazları ve kullanıcıları olur.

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

ESP32-S3'te BLE 5 de vardır. Yakındaki cihazı bildirmek için kullanılabilir (K14).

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
| `ble` | (İsteğe bağlı, K14) Etkinlik penceresinde sınıf kodunu yayınlar. Bağlantı kabul etmez. |
| `ota` | (Faz 5) HTTPS üzerinden firmware güncelleme. Panelden atanan sürüm etkinlik penceresi dışında kurulur (*Dersten sonra güncelle*). |

**Çatı önerisi:** PlatformIO + Arduino-ESP32 3.x (altında ESP-IDF 5.x var). Arduino'nun sunmadığı yerlerde IDF API'leri doğrudan çağrılır (istemciyi düşürme, istasyon listesi, soket ayarları). Firebase için hazır SDK yerine **doğrudan REST** (`HTTPClient` + `ArduinoJson`) kullanılır. Bağımlılık az olur, protokol tamamen bizim kontrolümüzde kalır. *(Kesin karar: §10)*

### 3.3 Öğrenci uygulaması (Flutter)

İlk taslaktaki captive portal (uygulamasız, açılan sayfaya öğrenci no yazma) bırakıldı. Üç gerekçe var. Öğrenci no yazmak kimlik kanıtı değildir, arkadaşının numarasını yazmak kolaydır. iOS'un captive portal penceresi kısıtlıdır ve davranışı sürümden sürüme değişir. Uygulama ise eşleşmiş telefonla tek dokunuşta yoklama verir ve öğrenciye kendi devamını gösterir.

**Ekranlar** (`design/index.html`): Karşılama (üniversite seçimi, giriş, KVKK onayı) · Giriş kodu (K12) · Telefonu eşleştir · Bugün (açık ders, *Yoklama ver*) · Bağlanıyor · Burda! · Listede yok · Bağlanamadı · Bildirimler · Derslerim (kayıtlı olduğu dersler: kod, saat, sınıf) · Ders detayı (hafta hafta durum, düzeltmeler) · Devamım · Profil (bölüm, numara, telefon eşleşmesi, dil, bildirimler) · Telefonu değiştir.

**Telefon eşleştirme (bir kez):**

1. Öğrenci üniversitesini seçer ve giriş yapar. Giriş yöntemi açık (K12).
2. Uygulama telefonda bir P-256 anahtar çifti üretir (iOS Secure Enclave, Android Keystore). Gizli anahtar telefondan çıkmaz.
3. `issueCredential` Function'ı açık anahtarı öğrenciye bağlar ve **kurum imzalı kimlik** döner: `{ studentId, instId, phoneKeyId, phonePubKey, exp }` ve kurumun imzası.
4. Bir öğrencinin aynı anda tek eşleşmiş telefonu olur. *Telefonu değiştir* eski anahtarı iptal listesine ekler, eski telefonun oturumunu kapatır, yenisini eşleştirir.
5. Kimliğin süresi en geç dönem sonudur (K1). Uygulama internet gördükçe yeniler.

**Telefon değişikliği sınırı:** Öğrenci telefonunu bir dönemde en fazla `phoneChangesPerTerm` kez değiştirebilir (kurum ayarı, varsayılan 2). İlk eşleştirme sayılmaz; kaybolan, bozulan ya da yenilenen telefon sayılır. Telefon değiştirmek, başkası adına yoklama vermenin tek yolu olan hesap paylaşmayı pahalı kılar (R6).

- `issueCredential` sayacı (`students/{sid}.phoneChanges`) kontrol eder. Hak bitmişse eşleştirmeyi reddeder; uygulama öğrenciye bölümüne başvurmasını söyler.
- Hak biten öğrenci için bölüm ya da kurum yöneticisi (danışman rolü kurulursa öğrencinin danışmanı da, K16) panelde *Eşleşmeyi sıfırla* der. Gerekçe kaydedilir, öğrenciye tek bir ek eşleştirme izni verilir (`extra`), o eşleştirme sayaca eklenmez.
- Değişiklik gizli kalmaz. Öğrenci *Telefonu değiştir* ekranında kalan hakkını görür. Öğretim elemanı, eşleştirme tarihi (`phone.pairedAt`) son 14 gün içindeyse öğrencinin adının yanında *Yeni telefon* işaretini görür.

**Cihaza bağlanma:**

- **Android 10+:** `WifiNetworkSpecifier` + `ConnectivityManager.requestNetwork`. Bu ağ sadece uygulamaya açılan yerel bir ağdır. Mobil veri varsayılan kalır. Uygulama isteği bırakınca telefon ağdan çıkar. Sistem bağlantı için onay penceresi gösterir.
- **iOS:** `NEHotspotConfiguration` (`joinOnce = true`, *Hotspot Configuration* yetkisi) ve yerel ağ izni (`NSLocalNetworkUsageDescription`). Ağ kalıcı kaydedilmez, uygulama arka plana geçince bırakılır. Sistem katılma onayı sorar.
- İzin pencerelerinin hangi sürümde ne sıklıkla çıktığı **Faz 0'da gerçek telefonlarda** doğrulanır. Uygulama izinleri karşılamada önceden ister. Kapalı bir izin *Bağlanamadı* ekranında adıyla gösterilir.
- Ağ WPA2 ile şifrelidir. Şifre uygulamaya kurum verisiyle iner, QR gerekmez (K9).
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
- Cihaz dolu (10 bağlantı) ya da bulunamazsa uygulama kısa, rastgele beklemelerle birkaç kez dener. Olmazsa *Bağlanamadı* ekranı sorunu adıyla söyler. *Öğretmene bildir* isteği internet gelince panele düşer, öğretim elemanı elle ekler.

**Diğer:** TR/EN dil. Uygulama kendi etkinliklerini ve kimliğini önbellekte tutar, ders saatinde internet gerekmez. Bildirimler (FCM): ders yaklaşıyor ve yoklama penceresi açıldı, kaydın panele geçti, yoklaman düzeltildi (önceki ve yeni durum, gerekçe), telafi ya da iptal, devamsızlık sınırına yaklaşıldı.

### 3.4 Firebase

- **Tek proje, çok kurum.** Her kurumun verisi `institutions/{inst}` altındadır (§4). Ayrı proje isteyen kurum için aynı kod ayrı bir projeye kurulabilir.
- **Auth**
  - Panel kullanıcıları: kurumun kullandığı hesapla (Google Workspace veya Microsoft) ya da e-posta/şifreyle giriş.
  - Öğrenciler: yöntem açık (K12). Öğrenci hesabı `students/{studentId}` belgesine bağlanır.
  - Her cihaz için ayrı bir Auth hesabı (`<cihaz>@devices.burda`). Cihaz sadece kendi etkinliklerini okuyup kendi kayıtlarını yazabilir. Cihaz çalınırsa panelden hesabı devre dışı bırakılır.
  - Kurum ve rol bilgisi **custom claim** olarak tokene yazılır: `{ inst, role, depts?, sid? }`. Kurallar bunu okur.
- **Firestore** (veri modeli: §4). Panel sorguları (etkinliğe, tarihe, öğrenciye göre) Realtime Database'e göre daha rahat. Bölge: `europe-west` (K11).
- **Cloud Functions** (2. nesil):
  - `issueCredential`: telefon eşleştirme ve kurum imzalı kimlik. Kurumun imza anahtarı **Cloud KMS**'te durur, dışarı çıkmaz.
  - `setClaims`: kullanıcı, öğrenci veya cihaz eklenince kurum ve rol bilgisini tokene yazar.
  - `planEvents`: dersin haftalık programından ve sınıfından dönemin etkinliklerini üretir. Tatiller düşer. Ders programı ya da sınıfı değişince gelecek etkinlikleri günceller.
  - `buildRoster`: dersin öğrenci listesi değişince gelecek etkinliklerin katılımcı listesini yeniden üretir.
  - `obsImport`: OBS'den ders ve ders kaydı aktarımı: eklenen, bırakan ve donduran (pasif) öğrenciler. Zamanlanmış (ör. her gün 06:00) ve CSV yükleme.
  - `summarize`: etkinlik kapanınca sayıları ve öğrenci devam özetlerini yazar. Devam ekranı binlerce kayıt okumaz.
- **Hosting:** web paneli.
- **Plan: Blaze** (K10). Spark (ücretsiz) planın günlük kotası 20 bin yazma ve 50 bin okumadır. Tek bir orta ölçekli üniversite bunu aşar. Örnek: 20.000 öğrenci × günde ortalama 3 ders ≈ **60.000 yoklama yazması**. ~100 cihazın durum bildirimi (ders saatinde 2 dakikada bir) ≈ 20.000 yazma daha. Uygulama ve panel okumaları da 50 bini kolayca geçer. Cloud Functions ve KMS de Blaze ister. Bu hacimde maliyetin düşük kalması beklenir, kesin hesap güncel fiyat listesiyle yapılır. Projeye bütçe uyarısı kurulur.

### 3.5 Web paneli

- **Yığın:** Vue 3 + Vite + Firebase JS SDK, Firebase Hosting üzerinde. *(Kesin karar: §10)*
- **Sayfalar** (arayüz: `design/index.html`):
  - **Bugün** (açılış): bugünkü dersler ve açık dersin canlı yoklaması (`onSnapshot`). Gelen sayısı, cihazda bekleyen kayıtlar, son eşitleme. Akıştaki *Listede yok* kaydı **Derse ekle** ile tek dokunuşta dersin öğrenci listesine eklenir.
  - **Etkinlikler:** liste/takvim. Etkinlikler dersin haftalık programından dönem boyunca kendiliğinden oluşur (ör. *BM305, her Salı 10:00–11:50, B204, 14 hafta* → 14 etkinlik). Elle yapılanlar: telafi ya da ek oturum, tek oturum için sınıf veya saat değişikliği, iptal. Yoklama penceresi varsayılanı: 10 dk önce açılır, 15. dakikadan sonra gelen geç sayılır. Katılımcı seçilmez, dersin öğrenci listesinden gelir.
  - **Etkinlik detayı (yoklama listesi):** dersin bütün listesi ve her öğrencinin durumu: Burda, Geç, Gelmedi, Mazeretli, Listede yok (§4.1). Durumlara göre sayılı süzgeç. Gelmeyenler katılımcı listesinden hesaplanır. Elle düzeltme yan panelde yapılır: yeni durum, gerekçe, isteğe bağlı not; kim, ne zaman ve neden kaydedilir, kayıt silinmez (§4.1). *Öğretmene bildir* istekleri burada görünür. CSV/Excel dışa aktarma.
  - **Dersler:** kod ve ad (*BM305 Nesnelerin İnterneti*), öğretim elemanları, dönem, haftalık saatler, sınıf, **öğrenci listesi**. Liste OBS'deki ders kaydından gelir (CSV yedek), öğrenci tek tek de eklenebilir. Kayıt durumu: aktif, bıraktı, dondurdu. Alttan, Erasmus gibi işaretler ve öğrencinin bölümü listede görünür. Telefonu eşleşmiş öğrenci sayısı, ortalama devam.
  - **Sınıflar:** kod (*B204*), bina, kapasite, cihazlar, haftalık doluluk (hangi ders ne zaman). **Cihaz önerisi:** bir cihaz ~80 kişiye kadar. Gereken cihaz = ⌈min(dersin aktif öğrenci sayısı, sınıf kapasitesi) / 80⌉. Örnekler: B204'te (70 kişilik) 62 öğrencili BM305 için 1 cihaz yeter. A201'de (120) 112 öğrencili BM303 ve Amfi 1'de (200) 142 öğrencili BM101 için 2 cihaz önerilir. Eksik cihaz Sınıflar ve Dersler sayfalarında uyarı olarak görünür.
  - **Devam:** ders bazında öğrenci × hafta çizelgesi. Oran mazeretliler hariç hesaplanır (§4.1). Filtre: tümü, sınıra yaklaşan. Alttan, Erasmus gibi işaretler satırda görünür. Dışa aktarma.
  - **Cihazlar** (kurum yöneticisi): durum (yayında, çevrimiçi, çevrimdışı, güncelleme var), bağlı telefon, bekleyen kayıt, son eşitleme, sinyal, saat, firmware. *Cihaz ekle*: USB ile bağla (Web Serial, Chrome/Edge), sınıfı seç, ağ adı kendiliğinden verilir (`burda-B204`, ikinci cihaz `burda-B204-2`). Güncelleme dersten sonra kurulur.
  - **Ayarlar:** kurum (giriş yöntemi, varsayılan yoklama penceresi ve geç sayılma süresi, devamsızlık sınırı, sınır uyarısı, öğretim elemanının geriye dönük düzeltme süresi, dönemlik telefon değişikliği hakkı, saklama süresi), bölümler, dönemler ve tatiller, kullanıcılar ve roller.
- **Roller:**
  - `inst_admin` (kurum yöneticisi): kurumdaki her şey. Sınıflar, cihazlar, kullanıcılar, ayarlar.
  - `dept_admin` (bölüm yöneticisi): kendi bölümlerinin dersleri, öğrenci listeleri ve etkinlikleri. Süresi geçmiş düzeltmeler, telefon eşleşmesini sıfırlama.
  - `instructor` (öğretim elemanı): kendi dersleri ve etkinlikleri. Derse öğrenci ekleme, telafi, elle düzeltme (etkinlikten sonra `editWindowDays` gün içinde; sonrası bölüm ya da kurum yöneticisinindir).
  - `student` (uygulama): kayıtlı olduğu dersler, kendi etkinlikleri, kayıtları ve devam özeti.
  - `device`: kendi etkinlikleri ve kendi kayıtları.

## 4. Veri modeli (Firestore)

```
institutions/{inst}                     { name, shortName, emailDomains[], studentNoPattern,
                                          defaults: { openBeforeMin, lateAfterMin },
                                          absenceLimitPct, notifyNearLimit, retentionMonths,
                                          editWindowDays: 14 | null,   // null: sınırsız
                                          phoneChangesPerTerm: 2,
                                          credKeys: [{ keyId, pubKey }] }   // cihaz indirir

institutions/{inst}/
  members/{uid}                         { name, email, departmentIds[],
                                          role: "inst_admin" | "dept_admin" | "instructor" }
  departments/{deptId}                  { code: "BM", name: "Bilgisayar Mühendisliği" }
  terms/{termId}                        { name: "2026 Güz", startDate, endDate, holidays[] }
  rooms/{roomId}                        { code: "B204", building, capacity: 70, deviceIds[] }
                                          // arayüzde "sınıf"
  devices/{deviceUid}                   { name: "burda-B204", roomId, ssid, enabled,
                                          lastSeenAt, lastSyncAt, pending, connected,
                                          rssi, clockOk, fw, targetFw }
                                          // deviceUid = cihazın Auth uid'i
  network/current                       { term, aps: [{ ssid, psk, roomCode }] }   // öğrenciler okur
  students/{studentId}                  { no, name, email, departmentId, status, authUid,
                                          phone: { keyId, pubKey, pairedAt, credExp } | null,
                                          phoneChanges: { termId, used, extra } }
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
- **Ders kaydı (`enrollments`)** OBS'den gelir (`source: "obs"`). Dersi bırakan öğrenci `dropped`, kaydını donduran `frozen` olur. Kayıt silinmez, eski yoklamaları yerinde kalır. Öğrenci tek tek de eklenebilir (`source: "manual"`), OBS aktarımı bu kayıtlara dokunmaz. Alttan, Erasmus gibi işaretler (`kind`) ve öğrencinin bölümü kaydın üzerindedir. Ad ve numara panelde listeyi tek okumayla göstermek için kayda kopyalanır.
- **Etkinlik.** `planEvents` dersin haftalık programından dönemin etkinliklerini üretir. `title` ders adı ve tarihten üretilir: *Nesnelerin İnterneti · 2026-12-08*. Etkinlik sınıfı dersten alır. Tek oturumluk değişiklikte (ör. telafi) `roomId` değişir ve `roomOverride: true` olur. Cihazlar (`deviceIds`) etkinliğin sınıfından gelir. Saatler UTC tutulur, panelde Europe/Istanbul olarak gösterilir.
- **Katılımcı listesi (`roster`)** dersin `active` kayıtlarının opak `studentId` listesidir. Listeyi `buildRoster` üretir. Cihaz ad ve öğrenci numarası görmez. 200 kişilik liste ~5 KB'tır. Uygulama kendi etkinliklerini `roster array-contains <studentId>` sorgusuyla, kayıtlı olduğu dersleri `enrollments` collection group sorgusuyla bulur.
- **Derse ekle.** Panel *Listede yok* kaydındaki öğrenciyi dersin `enrollments` listesine ekler (`source: "manual"`) ve kayıtta `listed: true` yapar. Sonraki etkinliklerin listesi yeniden üretilir.
- **Kayıt kimliği `studentId`'dir.** Bir öğrencinin bir etkinlikte tek kaydı olur. İki cihazlı sınıfta ikinci cihazın yüklemesi "zaten var" cevabı alır ve başarı sayılır, kopya oluşmaz. Cihaz kendi içinde yerel sıra numarası tutar (eşitleme imleci için).
- **`proof`** `{ nonce, sig }` alanıdır. Telefonun imzası kayıtla buluta gider, sunucu sonradan doğrulayabilir (R11).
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
function inInst(inst)    { return request.auth.token.inst == inst; }
function role()          { return request.auth.token.role; }
function isDevice(inst)  { return inInst(inst) && role() == "device"; }
function isStudent(inst) { return inInst(inst) && role() == "student"; }
function canManage(inst, d) {           // d: ders ya da etkinlik belgesinin verisi
  return inInst(inst) && (role() == "inst_admin"
      || (role() == "dept_admin" && d.departmentId in request.auth.token.depts)
      || (role() == "instructor" && request.auth.uid in d.instructorUids));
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
  allow read: if role() == "student"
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
    function inWindow() {                       // öğretim elemanı için geriye dönük düzeltme süresi
      return role() != "instructor" || instData().editWindowDays == null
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
// students/{sid}: öğrenci kendi belgesini okur. phone ve phoneChanges alanlarını sadece issueCredential yazar;
//   yöneticinin "Eşleşmeyi sıfırla" işlemi de bir Function üzerinden yapılır (phone: null, extra + 1).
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
| R1 | **Eşzamanlı bağlantı sınırı.** SoftAP'nin üst sınırı IDF'e göre 10–15 istemci, pratikte kararlı çalışan ~8–10. | Kalabalık derste kuyruk oluşur. | Kayıttan ~3 sn sonra telefon ağdan düşürülür. Eşleşmiş telefonda hedef akış ~2–5 sn. 10 eşzamanlı bağlantıyla kuramsal sınır dakikada 100'ün üstünde. Gerçek değer **Faz 0'da ölçülecek.** Cihaz sayısı sınıf kapasitesine ve dersin mevcuduna göre önerilir (§3.5). Uygulama dolu cihazda rastgele bekleyip yeniden dener. |
| R2 | **Telefonların arka plan trafiği.** Bağlanan telefonlar DNS ve HTTPS istekleri atabilir. | HTTP sunucusunun soketleri dolar. | Android'de ağ sadece uygulamaya açık olduğu için trafik azdır. 443 dinlenmez (anında RST), DNS cevaplanmaz. LRU ile soket boşaltma, kısa zaman aşımı, artırılmış lwIP soket sınırı. |
| R3 | **İşletim sistemi izinleri ve bağlanma davranışı.** Android'in onay penceresi, iOS'un katılma onayı ve yerel ağ izni sürüme ve üreticiye göre değişir. Sonraki sürümlerde API davranışı değişebilir. | Tek dokunuşluk akış uzar ya da bağlanılamaz. | Faz 0'da test matrisi: iOS ve Android'in güncel iki büyük sürümü, birkaç üretici. İzinler karşılamada önceden istenir. *Bağlanamadı* ekranı sorunu adıyla söyler. Bağlanma kodu platform kanalında tek yerde durur, her büyük sürümde matris tekrarlanır. |
| R4 | **Uygulaması ya da telefonu olmayan öğrenci** (telefon bozuk, şarj bitmiş, uygulama yüklü değil). | Yoklama veremez. | Öğretim elemanı panelden gerekçeyle ekler (`source: "manual"`). Web yedeği şimdilik yok (K13). |
| R5 | **Telefonun ağa kendiliğinden tekrar bağlanması**, örneğin koridordan geçerken. | Boşuna bağlantı yuvası dolar. | Uygulama ağı kalıcı kaydetmez (Android specifier, iOS `joinOnce`), telefon kendiliğinden bağlanmaz. AP sadece etkinlik penceresinde açık. O etkinlikte kaydı olan telefon anında düşürülür. |
| R6 | **Arkadaşı yerine yoklama vermek.** | Güvenilirlik zedelenir. | Telefona bağlı anahtar ve kurum imzalı kimlik: başkası adına yoklama için onun telefonu gerekir. Hesabı başka telefona taşımak dönemde sınırlıdır (varsayılan 2) ve öğretim elemanına görünür (§3.3). Kalan açık: arkadaşının telefonunu derse getirmek. Kademeli önlemler aşağıda. |
| R7 | **Saat kaybı.** ESP32'de pilli saat yok. | Kayıt zamanları yanlış olur. | DS3231, telefon saati yedeği ve `bootId + uptime` ile sonradan düzeltme. |
| R8 | **Okul ağı.** Web girişli kampüs ağı ESP32 için kullanılamaz. eduroam (WPA2-Enterprise/PEAP) destekleniyor ama sertifika ve kimlik ayarı gerekiyor. | Cihaz hiç eşitleyemez. | **Faz 0'da gerçek ağda denenecek.** Gerekirse IoT ağı/VLAN istenir. Acil durumda öğretim elemanının telefon hotspot'u kullanılır. |
| R9 | **AP ile STA aynı kanalı paylaşır.** STA ağ taraması yaparken kanal değişir. | Etkinlik sırasında telefonlar kopar. | Etkinlik açıkken STA tarama ve yeniden bağlanma kapalı. Mevcut bağlantı varsa yükleme yine yapılabilir. |
| R10 | **Veri kaybı** (güç kesintisi, flash). | Yoklama kaybolur. | LittleFS güç kesintisine dayanıklıdır. Kayıtlar yalnızca eklenir. Firebase onayı gelmeden silinmez. |
| R11 | **Cihazın çalınması veya kimlik bilgilerinin sızması.** | Sahte kayıt yazılabilir. | Cihaz hesabı sadece kendi etkinliklerine yazabilir, panelden devre dışı bırakılır. Cihaz öğrenci adına imza üretemez: her kayıt telefonun imzasını taşır, sunucu bunu doğrular (Faz 5). Cihazda kişi listesi yok, sadece opak kimlikler var. Üretimde flash encryption açılır. |
| R12 | **Kurum imza anahtarının sızması.** | Sahte öğrenci kimliği üretilebilir. | Anahtar Cloud KMS'te durur, dışarı çıkmaz. `credKeys` birden çok anahtar taşır, anahtar döndürülebilir. |
| R13 | **Veri konumu ve KVKK.** Firebase'in Türkiye bölgesi yok. Kamu üniversiteleri yurt içinde barındırma isteyebilir. | Satış engellenir. | Satıştan önce hukuki görüş (K11). Yurt içi şartı çıkarsa arka uç taşınır. Cihaz ve uygulama protokolü aynı kalır, iş arka uçtadır. |
| R14 | **OBS farklılıkları ve ders kaydı değişimi.** Her üniversitenin OBS'si ve dışa aktarma biçimi farklı. Ders kayıtları dönem başında (ekle-bırak haftası) sık değişir. | Kurulum her kurumda uzar. Dönem başında listeler eskir. | Kurum başına aktarım uyarlayıcısı, her zaman CSV yedeği, günlük eşitleme. Listede olmayan öğrencinin kaydı yine alınır, *Derse ekle* açığı kapatır. İlk kurumda gerçek dosyayla denenir. |

**Sahte yoklamaya karşı kademeler:**
1. **v1:** WiFi menzili (TX gücü sınıfın büyüklüğüne göre düşürülür) + telefona bağlı anahtar ve kurum imzalı kimlik + tek kullanımlık nonce + öğrenci başına tek kayıt + listede olmayanların işaretlenmesi + dönemlik telefon değişikliği sınırı.
2. **v2:** Anahtar kullanımında cihaz kilidi veya biyometri (Secure Enclave / Keystore erişim kuralı). Sunucuda imza doğrulama. Alışılmadık örüntülerin işaretlenmesi.
3. **v3:** OLED'de dönen kod ya da BLE sinyal gücü eşiği.

## 8. Güvenlik ve KVKK

- **Rol dağılımı:** üniversite veri sorumlusu, burda veri işleyendir. Her kurumla veri işleme sözleşmesi yapılır.
- **Kişisel veriler:** öğrenci no, ad soyad, okul e-postası, bölüm, ders kayıtları (alttan, Erasmus gibi işaretlerle), yoklama kayıtları ve düzeltme izleri, telefonun açık anahtarı ve değişiklik sayısı. Ham MAC tutulmaz, sadece etkinlik boyunca cihazın RAM'inde durur.
- Cihaz ad ve öğrenci numarası taşımaz, sadece opak `studentId` bilir. Çalınan cihazdan kişi listesi çıkmaz.
- Uygulamada karşılama ekranında aydınlatma metni ve onay gösterilir, tam metne bağlantı verilir.
- **Mazeret ve sağlık verisi.** Sağlık verisi KVKK'da özel nitelikli kişisel veridir. burda tanı, rapor ya da belge saklamaz; mazeret gerekçesi yalnızca *Belgeli mazeret* der, belgenin kendisi üniversitenin kendi sürecinde kalır. Not alanının altında sağlık ayrıntısı yazılmaması uyarısı durur. Hukuki görüşte bu da sorulur (K11).
- **Veri konumu:** Firestore `europe-west` bölgesindedir. Firebase'in Türkiye bölgesi yok (yazım tarihinde, doğrulanmalı). KVKK'nın 2024 değişikliğinden sonra yurt dışı aktarım yeterlilik kararı ya da standart sözleşme gibi güvencelere bağlı. Kamu üniversiteleri ayrıca yurt içinde barındırma isteyebilir. **Satıştan önce hukuki görüş alınır** (K11, R13).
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
| **0 — Riskli kısmı kanıtla** | SoftAP + HTTP API, istemciyi düşürme. **Asgari Flutter uygulaması:** Android ve iOS'ta uygulama içinden cihaza bağlanıp kayıt bırakma. ESP32-S3'te ECDSA P-256 doğrulama süresi. Okul ağına bağlanma denemesi. K14'te BLE seçilirse BLE yayınının WiFi'ye etkisi. | İzin pencereleri, bağlanma süresi ve mobil verinin davranışı iOS ve Android'in güncel iki büyük sürümünde yazıldı. **10 veya daha fazla telefonla** eşzamanlılık ve telefon başına süre ölçüldü. R1, R2, R3 ve R8 için notlar yazıldı. |
| **1 — Çevrimdışı yoklama** | LittleFS kayıt, NVS ayarlar, saat (RTC/telefon), kimlik doğrulama ve §6 kuralları, admin sayfası, LED durumu. | İnternetsiz bir derste baştan sona yoklama alınıyor. Elektrik kesilip gelince kayıp yok. |
| **2 — Firebase** | Çok kurumlu şema, custom claim'ler, kurallar ve emulator testleri. Functions: `issueCredential`, `setClaims`, `planEvents`, `buildRoster`. Cihazda REST istemcisi: giriş, yükleme, indirme, durum bildirimi. | Kayıtlar Firestore'da. Tekrar göndermede ve iki cihazlı sınıfta kopya oluşmuyor. Kurallar yetkisiz ve kurumlar arası erişimi reddediyor. |
| **3 — Web paneli** | Giriş ve roller, dersler ve öğrenci listeleri (önce CSV), haftalık programdan etkinlik üretme, telafi ve sınıf değişikliği, sınıflar ve cihaz önerisi, cihaz atama, canlı liste, Derse ekle, elle düzeltme, devam çizelgesi, dışa aktarma, cihaz kurulumu (Web Serial). | Öğretim elemanı dersini ve öğrenci listesini görüyor, dönemin etkinlikleri kendiliğinden oluşuyor, canlı yoklamayı izleyebiliyor. |
| **4 — Öğrenci uygulaması** | Giriş, telefon eşleştirme, Bugün ve yoklama akışı (Bağlanıyor, Burda!, Listede yok, Bağlanamadı), Derslerim, Devamım, Profil, TR/EN, bildirimler. App Store ve Google Play yayını. | Eşleşmiş telefon internetsiz bir sınıfta ~2–5 sn'de yoklama veriyor. Kaydın yolculuğu (telefonda, cihazda, panelde) doğru görünüyor. |
| **5 — Sağlamlaştırma ve pilot** | OTA, OLED, KVKK metinleri ve sözleşmeler, OBS ders kaydı aktarımı, amfi ölçeğinde yük testi, sunucuda imza doğrulama, kural güvenlik incelemesi, flash encryption. İlk kurumda bir bölümle pilot. | Bir bölüm bir dönem boyunca sahada kullanıyor. |

**v1 kapsamı dışında:** BLE, NFC veya yüz tanımayla yoklama, uygulamasız web yedeği (K13), kurum SSO'su (SAML/OIDC, K12), cihazda plansız (etkinliksiz) oturum, OBS'ye yoklama geri yazma.

## 10. Açık kararlar

**Verilen kararlar (2026-12-08):**
- burda önce üniversitelere satılır, yapı çok kurumludur.
- Öğrenci tarafı Flutter uygulamasıdır, captive portal yok.
- Öğrenci grubu (*BM 3-A* gibi) diye bir kavram yok. Her dersin kodu, haftalık saati, sınıfı ve kendi öğrenci listesi (OBS ders kaydı) vardır. Öğrenci derse tek tek de eklenebilir.
- Arayüzde "sınıf" odadır (derslik). Etkinlik sınıfı dersten alır, tek oturum için değiştirilebilir.
- Listede olmayan öğrencinin kaydı alınır, işaretlenir, *Derse ekle* ile derse eklenebilir.
- Cihaz sayısı sınıf kapasitesine ve dersin mevcuduna göre önerilir, cihaz başına ~80 kişi.

Ayrıntı: `PRODUCT.md`.

| # | Soru | Öneri |
|---|---|---|
| K1 | Öğrenci kimliği nasıl kanıtlanır? | Telefona bağlı anahtar + kurum imzalı kimlik (§3.3). Kimliğin süresi en geç dönem sonu. **Onay bekliyor.** |
| K2 | Öğrenci listeleri nereden gelir? Liste dışı öğrenci kabul edilecek mi? | **Karar verildi:** her dersin listesi OBS'deki ders kaydından gelir (eklenen, bırakan, donduran), CSV yedek. Liste dışı öğrenci her zaman kabul edilir ve işaretlenir. |
| K3 | Okulda ESP32'nin bağlanacağı ağ türü ne: WPA2-Personal, eduroam, web girişli? | Faz 0'da denenecek. Belirleyici bilgi. |
| K4 | Cihazda ekran (OLED) ve DS3231 olacak mı? | DS3231 evet. OLED isteğe bağlı: QR artık gerekmiyor, sayaç ve durum için yararlı. |
| K5 | Firmware: Arduino (PlatformIO) mu, ESP-IDF mi? | Arduino-ESP32 3.x / PlatformIO, gerektiğinde IDF API'leri. |
| K6 | Panel: Vue 3 uygun mu? Panel girişi nasıl olacak? | Vue 3. Kurum Google Workspace ya da Microsoft 365 kullanıyorsa o hesapla giriş, değilse e-posta/şifre. |
| K7 | Bir cihaz bir sınıfa mı sabit, yoksa öğretim elemanı cihazı yanında mı taşıyacak? | Sınıfa sabit (`burda-B204`). Kalabalık sınıfta ikinci cihaz (`burda-B204-2`). Telafi başka sınıfta yapılırsa o sınıfın cihazı kullanılır. |
| K8 | Ölçek: kaç sınıf ve cihaz, sınıf kapasiteleri, en kalabalık ders? | İlk kurumdan alınacak. Cihaz önerisi (§3.5) ve R1 ölçümü bu sayılarla yorumlanacak. |
| K9 | Yoklama ağı açık mı olsun, şifreli mi? | WPA2 şifreli. Şifre uygulamaya kurum verisiyle iner, QR gerekmez. Dönem başında değişir. |
| K10 | Firebase planı: Spark mı, Blaze mı? | Blaze + bütçe uyarısı. Spark kotası tek üniversiteye yetmez (§3.4). Functions ve KMS de Blaze ister. |
| K11 | Veri nerede duracak? KVKK açısından yurt dışında barındırma mümkün mü? | Satıştan önce hukuki görüş. Kamu üniversitesi yurt içi barındırma şart koşarsa arka uç taşınır (R13). |
| K12 | Öğrenci uygulamaya nasıl giriş yapar? | v1: okul e-postasına giriş bağlantısı (alan adı kurumla eşleşmeli). Kurum SSO'su (SAML/OIDC) sonra gelir, Firebase'de Identity Platform'a geçiş gerektirir. |
| K13 | Uygulaması olmayan öğrenci için web yedeği olacak mı? | v1'de yok. Öğretim elemanı panelden gerekçeyle ekler. Talep gelirse pilottan sonra. |
| K14 | Uygulama yakındaki cihazı nasıl bilir? iOS uygulamaları WiFi taraması yapamaz. | Derse kayıtlı öğrenci etkinliğin sınıfını zaten bilir. Listede olmayan öğrenci için (tasarımdaki *Yakında bir burda cihazı*) cihazın BLE yayını önerilir. BLE, WiFi ile aynı radyoyu paylaştığı için Faz 0'da ölçülmeden eklenmez. Yedek yol: öğrenci sınıfı listeden seçer. |
| K15 | Dersin haftalık saati ve sınıfı OBS'den gelebiliyor mu? | Geliyorsa ders kaydıyla birlikte aktarılır. Gelmiyorsa panelde ders başına bir kez girilir, etkinlikler ondan üretilir. İlk kurumda bakılacak. |
| K16 | Danışman rolü olacak mı? Tasarımdaki *Öğrenci* sayfası, öğretim elemanının danışmanı olduğu öğrencinin bütün derslerini, devamını ve telefon eşleşmesini gösteriyor. Şu anki rollerde öğretim elemanı yalnızca kendi derslerini görür. | Öneri: `students/{sid}.advisorUid` alanı ve okuma kuralı. Danışman öğrencinin bütün derslerindeki devamı görür, eşleşmeyi sıfırlayabilir, yoklama düzeltemez. OBS danışman bilgisini veriyorsa oradan gelir. |
