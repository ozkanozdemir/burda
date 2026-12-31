# burda — ESP32 ile WiFi üzerinden yoklama

> Durum: **Faz 1 ve 2 sürüyor, Faz 3 başladı** (panel: `panel/`; giriş, Bugün, Etkinlikler, yoklama listesi ve düzeltme, Dersler, Liste ekle, Cihazlar, Ayarlar; Öğrenci, Devam ve Kurumlar sayfaları henüz yok) (makbuz: `firmware/`, `app/`; `submitCheckin`: `firebase/`, uygulamadan emulator'e uçtan uca) · Son güncelleme: 2026-12-12 · Ürün kararları: `PRODUCT.md` · Arayüz: `design/index.html`, `DESIGN.md`

## 1. Özet

burda üniversiteler için bir yoklama sistemidir. Her üniversite ayrı bir **kurum** olarak açılır. Kurumun kendi bölümleri, dersleri, sınıfları, cihazları ve kullanıcıları olur. **Şimdilik bir ders projesi olarak kullanılacak** (2026-12-08). Mimari ileride satışa hazır kalır, KVKK ve ticari konular o zamana kalır (K11).

- **Sınıf** dersin yapıldığı odadır (derslik), ör. *B204*, *Amfi 1*. Kapasitesi ve cihazları vardır.
- **Ders** kodu ve adıyla tanımlanır, ör. *BM305 Nesnelerin İnterneti*. Öğretim elemanı, haftalık saati (*Salı 10:00–11:50*), sınıfı (*B204*) ve **kendi öğrenci listesi** (OBS'deki ders kaydı) vardır. Aynı bölümün aynı yılındaki öğrenciler bile farklı dersler alır, bu yüzden liste her ders için ayrıdır.
- **Etkinlik** dersin bir oturumudur: *Nesnelerin İnterneti · 2026-12-08*. Dersin haftalık programından üretilir, sınıfını dersten alır.

Yoklama için **ESP32-S3** cihazları kullanılır. Cihaz sınıfa sabit değildir (K7): IT her cihaza bir numara verir, etiketinde ve WiFi ağının adında bu numara yazar (`burda-007`). Öğretmen dersten önce IT'den bir cihaz alır (kalabalık sınıf için iki), açar ve uygulamasından dersin bilgisini yanındaki cihaza yükler (*Cihaza yükle*). Cihaz kendi WiFi ağını açar. Öğrenci telefonundaki **burda uygulamasında** (Flutter, iOS + Android) *Yoklama ver*'e dokunur. Telefon birkaç saniyeliğine cihazın ağına geçer, cihazdan o derse ait **imzalı bir makbuz** alır ve ayrılır. Makbuz, telefonun o saatte cihazın WiFi menzilinde olduğunun kanıtıdır. Uygulama makbuzu, öğrencinin kimliğiyle internet üzerinden **Firebase**'e gönderir. Backend makbuzu doğrular ve yoklamayı yazar (K17). Panel kullanıcıları **web panelinden** dersleri ve öğrenci listelerini yönetir, yoklamayı canlı izler.

Temel ilke: **yoklama anında internet gerekmez.** Cihaz makbuzu internetsiz üretir. Makbuz telefonda bekler, telefon internet bulunca (çoğunlukla hemen, mobil veriyle) gönderir. Cihazın yoklama için internete hiç ihtiyacı yoktur. Anahtarını kurulumda USB'den alır, etkinliklerini internet varsa indirir, yoksa panelden USB'yle yüklenir.

Yoklamanın kanıtı sınıfta olmaktır. Telefon cihazın WiFi menzilinde olmalı ve cihazın verdiği tek kullanımlık nonce'u kendisine bağlı anahtarla imzalamalıdır. Makbuz bu imzayı taşıdığı için başka bir telefona aktarılınca işe yaramaz. Başkası adına yoklama vermek için o kişinin telefonu gerekir.

## 2. Akış

```mermaid
sequenceDiagram
    participant P as Web panel
    participant F as Firebase
    participant E as ESP32 (burda)
    participant A as Öğrenci uygulaması

    P->>E: (kurulumda, USB) numara ve ağ (burda-007), saat; cihaz anahtarını üretir
    E-->>P: cihaz anahtarı → Firebase'de saklanır (deviceSecrets)
    A->>F: (bir kez) giriş ve telefon eşleştirme: açık anahtar öğrenciye kaydedilir
    P->>F: Ders, haftalık saat, sınıf ve öğrenci listesi
    F->>F: Function dönemin etkinliklerini üretir
    participant O as Öğretmen (aynı uygulama)
    O->>F: Dersten önce: listeden cihaz seç, deviceTicket → imzalı bilet (oturuma yazmaz)
    O->>E: burda-007 ağına geç, POST /api/event (bilet). Cihaz imzayı doğrular, oturuma geçer, imzalı onay döner
    O->>F: deviceLoaded(onay) → backend onayı doğrular, cihazı oturuma ekler
    A->>F: today → dersin cihazı (burda-007) ve ağ şifresi
    A->>E: burda-007 ağına uygulama içinden bağlan
    E-->>A: Etkinlik, cihaz saati ve tek kullanımlık nonce
    A->>E: Telefon anahtarı kimliği ve nonce imzası
    E-->>A: Makbuz (HMAC, ders anahtarıyla). Uygulama ağdan ayrılır
    A->>F: (internet varken) makbuz + Firebase Auth → submitCheckin
    F->>F: Makbuzu, telefon imzasını, sınıfı ve saati doğrula, yoklamayı yaz
    F-->>A: "Burda" / "Zaten kayıtlısın" / "Listede yok"
    P->>F: Yoklamayı canlı izle
```

## 3. Bileşenler

### 3.1 Donanım

| Parça | Not |
|---|---|
| ESP32-S3 N16R8 (DevKitC-1 veya benzeri) | 16 MB flash, 8 MB octal PSRAM. Octal PSRAM nedeniyle **GPIO35–37 kullanılamaz**, derlemede bellek tipi `qio_opi` seçilmeli. |
| Ürün (prototip): ESP32-S3-DevKitC-1 + TP4056 USB-C şarj modülü + MT3608 5 V yükseltici + 1000 mAh LiPo + açma anahtarı + DS3231 + 3D baskı kutu | Ekransız. Şarj USB-C'den; cihaz uyumaz, anahtarla kapatılır; pille ~5 saat açık kalır (hesap). Kartın güç ışığı kapaktaki delikten görünür. Parçalar, bağlantı, kutu ve montaj: `hardware/README.md` (2026-12-18). Seri üretimde (50+) tek kart (PCB). |
| DS3231 RTC modülü (I2C, pilli) — **zorunlu** (K17) | Makbuzdaki saat cihazdan gelir, geç kalma ve "derste miydi" kararı buna dayanır. Cihaz internete hiç çıkmayabileceği için saatini pille korur. Bağlantı SDA GPIO8, SCL GPIO9 (`firmware/README.md`). Pil yoksa ya da bittiyse elektrik kesilince saat durur; DS3231 bunu bildirir, cihaz o saati kullanmaz ve saatini ilk yüklemeyle kurar. |
| 0.96" SSD1306 / 1.3" SH1106 OLED (I2C) — isteğe bağlı | Sınıf kodu, açık etkinlik, kayıt sayısı, eşitleme durumu. QR gerekmez, ağa uygulama bağlanır. |
| Kart üstü RGB LED | En azından durum göstergesi (hazır / etkinlik açık / eşitleniyor / hata). Pin karta göre değişir (GPIO48 veya 38). |
| 5 V USB adaptör | Pil şart değil. Kayıtlar flash'ta olduğu için elektrik kesintisinde kayıp olmaz. USB aynı zamanda kurulum kanalıdır (§3.5 Cihazlar). |

**Bellek planı (16 MB):** `nvs` ~20 KB · `otadata` 8 KB · `app0` 4 MB · `app1` 4 MB (OTA için) · `littlefs` ~7.9 MB · `coredump` 64 KB. Dönemin etkinlikleri ~50 KB, makbuz kaydı (§5) satır başına ~64 bayt. Alan bol.

### 3.2 Firmware (ESP32)

| Modül | Görev |
|---|---|
| `wifi` | AP+STA yönetimi. AP (yoklama ağı) **sadece etkinlik penceresinde** açık, WPA2 şifreli. STA isteğe bağlıdır, okul ağına bağlanır. Etkinlik sırasında STA tarama veya yeniden bağlanma yapmaz (R9). |
| `api` | `192.168.4.1` üzerinde küçük bir HTTP sunucusu: `GET /api/hello`, `POST /api/token` (§3.3). **DNS yönlendirme ve captive portal yok.** iOS'un captive portal penceresi uygulamanın önüne çıkmasın diye. Makbuzdan sonra istemciyi ağdan düşürür (§6). |
| `token` | Makbuz üretir: ders anahtarı `K_ders = HMAC-SHA256(K_cihaz, "event\|" + eventId)`, makbuz etiketi HMAC-SHA256 (§3.3). Telefonun imzasını **doğrulamaz**, makbuza koyar. Doğrulama backend'dedir. Makbuz başına iş 1 ms'nin altındadır. |
| `store` | LittleFS'te dönemin etkinlikleri ve verilen makbuzların yalnızca eklemeli kaydı (yedek, §5). NVS'te ayarlar ve cihaz anahtarı (`K_cihaz`). Öğrenci listesi, kimlik ya da numara cihaza inmez. |
| `clock` | Saat kaynağı sırası: NTP (internet varsa) → DS3231 → öğretmenin yüklediği imzalı biletin `issuedAt`'i (`ticket`: RTC'siz cihaz açılışta saatsizdir, ilk yüklemeyle saati olur; saat yalnızca ileri alınır). Kurulumda panel saati USB'den yazar. **Saat bilinmiyorsa makbuz verilmez**, LED hata gösterir. Her makbuzda `timeSource` tutulur. |
| `sync` | İsteğe bağlı, internet varsa: Firebase Auth REST (giriş, token yenileme), Firestore REST (etkinlik indirme, makbuz kaydı ve durum yükleme). Yoklamanın geçerliliği buna bağlı değildir. |
| `admin` | Kurulum USB üzerinden panelden yapılır: cihaz anahtarını üretme, sınıf, saat, etkinlikler, isteğe bağlı okul WiFi bilgileri. PIN korumalı yerel sayfa (`/admin`): etkinliği elle başlat/bitir/uzat, canlı sayaç, durum. |
| `ota` | (Faz 5) HTTPS üzerinden firmware güncelleme. Panelden atanan sürüm etkinlik penceresi dışında kurulur (*Dersten sonra güncelle*). |

**Çatı önerisi:** PlatformIO + Arduino-ESP32 3.x (altında ESP-IDF 5.x var). Arduino'nun sunmadığı yerlerde IDF API'leri doğrudan çağrılır (istemciyi düşürme, istasyon listesi, soket ayarları). Firebase için hazır SDK yerine **doğrudan REST** (`HTTPClient` + `ArduinoJson`) kullanılır. Bağımlılık az olur, protokol tamamen bizim kontrolümüzde kalır. *(Kesin karar: §10)*

### 3.3 Öğrenci uygulaması (Flutter)

İlk taslaktaki captive portal (uygulamasız, açılan sayfaya öğrenci no yazma) bırakıldı. Üç gerekçe var. Öğrenci no yazmak kimlik kanıtı değildir, arkadaşının numarasını yazmak kolaydır. iOS'un captive portal penceresi kısıtlıdır ve davranışı sürümden sürüme değişir. Uygulama ise eşleşmiş telefonla tek dokunuşta yoklama verir ve öğrenciye kendi devamını gösterir.

**Ekranlar** (`app/lib/`, kuralları `DESIGN.md`; ilk tasarım `design/index.html`): Karşılama (üniversite seçimi, Google ya da e-postayla devam) · E-postayla giriş (giriş ve hesap açma) · Aydınlatma (ne tutulur, ne tutulmaz, ne zaman silinir; okudum onayı) · Öğrenci numarası (ve bölüm) · Telefonu eşleştir · Bugün (açık ders, *burda!* düğmesi) · Bağlanıyor · Makbuzun alındı (panele gidene kadar) · Burda! (backend onaylayınca) · Listede yok · Bağlanamadı · Öğretmene bildir (bağlanamadım, kaydım yanlış, mazeret için bölüme yönlendirme) · Bildirimler · Derslerim (kayıtlı olduğu dersler: kod, saat, sınıf) · Ders detayı (hafta hafta durum, düzeltmeler) · Devamım · Profil (bölüm, numara, telefonlar, dil, bildirimler) · Telefonlarım.

**Bildirimler** ayrı bir koleksiyondan değil, öğrencinin zaten okuduğu veriden türetilir: yoklama kaydı panele geçti ya da listede değil, öğretmen düzeltti ya da elle işledi, telafi eklendi, ders iptal edildi ya da saati değişti (programdan düşenler hariç), devamsızlıkta son hak ya da sınır aşıldı, telefon eşleşti ya da kaldırıldı; liste açıkken bir saat içindeki ders hatırlatılır. Son 45 gün gösterilir; okunmamış, son açılıştan sonrakilerdir (telefonda saklanır). Bugün ekranındaki zil okunmamışta nokta taşır. Telefona bildirim (FCM) sonraki aşamada. *Telefonlarım* öğrenci belgesindeki telefonları gösterir; bu telefon başka yerden kaldırıldıysa uygulama eşleşmeyi düşürür ve yoklamadan önce yeniden eşleştirir.

**Giriş ve telefon eşleştirme (her telefonda bir kez):**

1. Öğrenci üniversitesini seçer, **Google hesabıyla ya da e-posta ve şifreyle** giriş yapar (Firebase Auth, K12). Ardından KVKK aydınlatmasını görür; okuduğunu işaretlemeden devam edemez (§8).
2. İlk girişte öğrenci numarasını yazar. **Şimdilik doğrulama yok, numara doğrudan kabul edilir** (K1). Numara kurumda kayıtlıysa hesap o öğrenciye bağlanır. Kayıtlı değilse yeni öğrenci kaydı açılır ve yoklamaları *Listede yok* olarak düşer. **Bir öğrencinin tek etkin hesabı olur** (K18): numara başka bir hesaba bağlıysa yeni hesap bağlanır, önceki hesap öğrenciden ayrılır ve oturumu kapatılır. Panel hesap değişimini (`accountChangedAt`) gösterir.
3. Uygulama telefonda bir P-256 anahtar çifti üretir (iOS Secure Enclave, Android Keystore). Gizli anahtar telefondan çıkmaz.
4. `registerPhone` Function'ı açık anahtarı öğrencinin `phones` listesine yazar. Anahtarın kimliği `phoneKeyId`, ham açık anahtarın (65 baytlık X9.63 noktası; Android'in 91 baytlık SPKI'sinin son 65 baytı) SHA-256 özetinin ilk 16 baytıdır (küçük harf hex). Kurum imzalı kimlik yoktur: cihaz kimlik doğrulamadığı için gerekmez, backend anahtarın kime ait olduğuna Firestore'dan bakar (K17).
5. **Bir öğrencinin tek etkin telefonu olur** (K18). Yeni telefon eşleşince öncekiler kaldırılır; eski telefondaki uygulama bunu ilk reddedilen makbuzda ya da öne geldiğinde fark eder ve oturumu kapatır. Bir telefonun anahtarı tek öğrenciye bağlıdır. *Telefonlarım* ekranında öğrenci telefonunu kaldırabilir. Kaldırılan telefonun makbuzlarını backend o andan sonra reddeder.

Öğretim elemanı, son 14 günde yeni telefon eşleştiren öğrencinin adının yanında *Yeni telefon* işaretini görür.

**Cihaza bağlanma:**

- **Android 10+:** `WifiNetworkSpecifier` + `ConnectivityManager.requestNetwork`. Bu ağ sadece uygulamaya açılan yerel bir ağdır. Mobil veri varsayılan kalır. Uygulama isteği bırakınca telefon ağdan çıkar. Sistem bağlantı için onay penceresi gösterir.
- **iOS:** `NEHotspotConfiguration` (`joinOnce = true`, *Hotspot Configuration* yetkisi) ve yerel ağ izni (`NSLocalNetworkUsageDescription`). Ağ kalıcı kaydedilmez, uygulama arka plana geçince bırakılır. Sistem katılma onayı sorar.
- İzin pencerelerinin hangi sürümde ne sıklıkla çıktığı **Faz 0'da gerçek telefonlarda** doğrulanır. Uygulama izinleri karşılamada önceden ister. Kapalı bir izin *Bağlanamadı* ekranında adıyla gösterilir.
- **Cihaz bilgileri uygulamaya backend'den gelir** (K14). Her cihazın numarası, ağ adı (`burda-007`) ve WPA2 şifresi `network/current`'ta durur; kurulumda `provisionDevice` yazar. QR ya da BLE gerekmez.
- Derse kayıtlı öğrencinin uygulaması hangi cihaza bağlanacağını `today`'den bilir: öğretmenin o derse yüklediği cihaz(lar). Listede olmayan öğrenci cihaz numarasını yazar (etikette, öğretmen de söyler).
- Flutter tarafında hazır bir eklenti ya da küçük bir platform kanalı (Kotlin/Swift) kullanılır. Bağlanma davranışı ürünün kalbi olduğu için platform kanalı önerilir.
- İki cihazlı sınıfta uygulama cihazlardan birini seçer. Cihaz dolu ya da bulunamazsa diğerini dener.

**Cihaza yükle (öğretmen, aynı uygulama):** Uygulama tektir; hesabın rolleri (claim'ler) hangi işlerin görüneceğini belirler. Öğretmen ya da yönetici *Bugünkü derslerim*'i görür, öğrenci *Yoklama ver*'i; ikisi birden olan ikisini de görür. Cihazın interneti yoktur; oturumu cihaza öğretmenin telefonu taşır:

1. Öğretmen dersinin altında *Cihaza yükle*'ye dokunur; kurumun `burda-###` cihazları veritabanından listelenir, yanındaki cihazı seçer. Ağ adı ve sabit şifresi veritabanındadır (`network/current`), öğretmen bir şey yazmaz. (iOS çevredeki WiFi ağlarını taramaya izin vermediği için liste veritabanından gelir.)
2. Telefon internetteyken `deviceTicket`'tan imzalı bir **bilet** alır; bu adım oturuma bir şey yazmaz: `tag = base64(HMAC-SHA256(K_cihaz, "evt1|kv|deviceId|eventId|startAt|endAt|issuedAt"))`. `evt1|` öneki makbuzun `event|` türetmesinden ayrıdır. Yalnızca dersin öğretmeni, bölüm ve kurum yöneticisi bilet alır. Cihaz tek oturum tutar: cihaz bitmemiş başka bir oturumu tutuyorsa (cihaz belgesindeki son yükleme, `devices/{id}.eventId`) bilet verilmez (`busy`), uygulama o dersi gösterip öğretmene sorar; onaylarsa (`force`) yeni ders öncekinin yerine geçer ve önceki dersin öğrencileri o cihazdan artık makbuz alamaz.
3. Telefon cihazın ağına geçer, bileti `POST /api/event` ile verir ve ayrılır. Cihaz etiketi kendi anahtarıyla doğrular; biletin bu cihaza ait olduğuna, dersin bitmediğine, biletin 15 dakikadan eski olmadığına ve daha yenisinin yüklenmediğine bakar (eski bilet geri oynatılamaz). Tutarsa oturumu kalıcı belleğe yazar, ona geçer ve kendi anahtarıyla imzalı bir **onay** döner: `proof = base64(HMAC-SHA256(K_cihaz, "ok1|kv|deviceId|eventId|issuedAt"))`. Öğrenciler ya da yakındaki biri cihaza oturum yükleyemez.
4. Telefon internete dönünce onayı `deviceLoaded`'a verir. Backend onayı cihazın anahtarıyla doğrular ve cihazı ancak o zaman oturuma ekler (`deviceIds`). Cihaz belgesine son yüklenen oturum yazılır; önceki oturum henüz açılmadıysa cihaz ondan çıkarılır (açıldıysa kalır, önceden alınmış makbuzlar geçerli kalsın). İnternet yoksa onay telefonda bekler (cihaz kabul eder etmez telefona yazılır), bağlanınca gönderilir. RTC'siz cihaz açılışta saatsizdir; ilk yüklemede saatini biletin `issuedAt`'inden kurar. Öğrencinin *burda!* düğmesi cihaz oturuma eklenince ve ders saati gelince açılır (uygulama oturumu anlık dinler); "yükledim" bilgisini öğretmenin telefonu uyduramaz.

**Yoklama protokolü** (K17):

```
Cihazda (HTTP, 192.168.4.1, internet gerekmez)
1. GET  /api/hello   → { deviceId, eventId, nonce, deviceTime, timeSource }
                       // nonce: 16 bayt, tek kullanımlık, ~30 sn geçerli
2. POST /api/token   { eventId, nonce, phoneKeyId,
                       phoneSig: telefon_imzası(deviceId|eventId|nonce|deviceTime) }
3. Cihaz nonce'u tüketir, makbuzu üretir
                     ← { v: 1, kv, deviceId, eventId, nonce, deviceTime, timeSource,
                         phoneKeyId, phoneSig, tag }
   tag = HMAC-SHA256(K_ders, "v1|kv|deviceId|eventId|nonce|deviceTime|timeSource|phoneKeyId|phoneSig")
   kv: cihaz anahtarının sürümü (Anahtarı yenile ile artar)
   K_ders = HMAC-SHA256(K_cihaz, "event|" + eventId)
4. Uygulama ağı bırakır, makbuzu saklar. Cihaz ~3 sn sonra istemciyi düşürür.

Backend'de (internet varken, Firebase Auth ile)
5. submitCheckin({ receipt })   ← { status: "ok" | "already" | "unlisted", recordedAt }
```

- **Anahtar cihazdan çıkmaz.** `K_cihaz` yalnızca cihazın NVS'inde ve backend'de (`deviceSecrets`) durur. Telefona verilen, o telefona bağlı bir makbuzdur. Herkese aynı anahtar verilseydi ilk gelen onu paylaşır, sınıf dışından yoklama verilirdi.
- **Makbuz telefona bağlıdır.** İçindeki `phoneSig`, cihazın nonce'unu ve saatini telefonun gizli anahtarıyla imzalar. Başka bir öğrencinin hesabından gönderilen makbuzu backend reddeder, çünkü imza o öğrencinin telefon anahtarlarından biriyle doğrulanmaz.
- **Cihaz imza doğrulamaz.** Faz 0'da ESP32-S3'te ECDSA doğrulaması ~242 ms sürdü (R1). Doğrulama backend'e taşındı, cihazın makbuz başına işi bir HMAC'tir.
- **Backend doğrulama sırası** (`submitCheckin`): makbuz biçimi ve sürümü → cihaz etkin mi, etkinliğin `deviceIds` listesinde mi → makbuzdaki `kv` sürümüyle `K_ders` türetilir, `tag` sabit zamanlı karşılaştırılır → `phoneKeyId` bu öğrencinin kaldırılmamış telefonlarından biri mi → `phoneSig` doğrulanır → `deviceTime` etkinlik penceresinde mi (`startAt − openBeforeMin` ile `endAt`), `timeSource` geçerli mi → makbuz 48 saatten eski değil mi → kayıt yazılır. Biri tutmazsa sebep uygulamaya döner (`details.reason`): `auth`, `role`, `format:<alan>`, `expired`, `clock` (cihaz saati 5 dk'dan fazla ileride), `device`, `event`, `key`, `tag`, `phone`, `sig`, `window`. Uygulama bunları Türkçeye çevirir.
- **Sonuç:** öğrenci listede yoksa kayıt yine yazılır, `unlisted` döner, uygulama *Listede yok* ekranını gösterir. Aynı öğrencinin ikinci makbuzu (ikinci deneme ya da iki cihazlı sınıf) `already` alır: *"Zaten kayıtlısın (10:02)"*.
- **Makbuz 48 saat geçerlidir** (`deviceTime`'dan itibaren). Uygulama bekleyen makbuzu, açıkken internet gelince kendiliğinden gönderir; kapalıyken göndermez, ekran bunu ve son gönderim saatini söyler. Kaydın yolculuğu: **telefonda** (makbuz alındı, gönderilmedi) → **panelde** (backend onayladı). Süresi dolmak üzere olan makbuz için uygulama uyarır.
- Cihaz dolu (10 bağlantı) ya da bulunamazsa uygulama kısa, rastgele beklemelerle birkaç kez dener. Olmazsa *Bağlanamadı* ekranı sorunu adıyla söyler. *Öğretmene bildir* ekranında öğrenci ne olduğunu seçer (sınıftayım, bağlanamadım; kaydım yanlış görünüyor; mazeretim var) ve isteğe bağlı not yazar. İstek internet gelince panele düşer, öğretim elemanı yoklama listesinden düzeltir. Mazeret seçeneği belge almaz, öğrenciyi bölümüne yönlendirir.

**Diğer:** TR/EN dil. Uygulama kendi etkinliklerini, cihaz bilgilerini ve bekleyen makbuzlarını önbellekte tutar, ders saatinde internet gerekmez. Bildirimler (FCM): ders yaklaşıyor ve yoklama penceresi açıldı, kaydın panele geçti, yoklaman düzeltildi (önceki ve yeni durum, gerekçe), telafi ya da iptal, devamsızlık sınırına yaklaşıldı.

### 3.4 Firebase

- **Proje:** `burda-yoklama` (kuruldu 2026-12-08). Blaze planında. Firestore `(default)` veritabanı `europe-west3`'te. **2026-12-12'de yayınlandı:** `firestore.rules`, 7 indeks ve 16 Function (2. nesil, `europe-west3`, Node 22). Son yayın 2026-12-31: kurallar, 9 bileşik indeks ile `summaryDue` alan indeksi, 21 Function ve panel. Artifact Registry'de 1 günden eski derleme imajları kendiliğinden silinir. Kalan: bütçe uyarısı, ilk sistem yöneticisinin (`admins/{uid}`) konsoldan eklenmesi, uygulamanın gerçek proje ayarları (`flutterfire configure`). Auth'ta e-posta/şifre ve Google açık; Google onay ekranında görünen ad "burda" (§10 K10). Android'de Google girişi, uygulamayı imzalayan anahtarın SHA-1'ini ister: 2026-12-13'te geliştirme makinesinin debug anahtarı Firebase'deki Android uygulamasına eklendi (release de şimdilik bu anahtarla imzalanıyor). Google Play'e çıkarken Play'in uygulama imzalama anahtarının SHA-1'i de eklenir ve `google-services.json` yeniden indirilir.
- **Tek proje, çok kurum.** Her kurumun verisi `institutions/{inst}` altındadır (§4). Ayrı proje isteyen kurum için aynı kod ayrı bir projeye kurulabilir.
- **Auth**
  - Panel kullanıcıları: Google hesabıyla ya da e-posta/şifreyle giriş.
  - Öğrenciler: Google hesabıyla ya da e-posta/şifreyle giriş (K12). Hesap, öğrencinin yazdığı numarayla `students/{studentId}` belgesine doğrulamasız bağlanır (K1).
  - Her cihaz için ayrı bir Auth hesabı (`<cihaz>@devices.burda`). Yalnızca internete çıkan cihaz kullanır: kendi etkinliklerini okur, kendi durumunu ve makbuz kaydını yazar. Yoklama yazamaz. Cihaz çalınırsa panelden devre dışı bırakılır, backend o andan sonraki makbuzlarını reddeder.
  - Kurum ve rol bilgisi **custom claim** olarak tokene yazılır: `{ inst, roles[], admin?, depts?, sid? }`. Bir kişinin birden çok rolü olabilir (ör. öğretmen ve danışman). Kurallar bunu okur.
- **Firestore** (veri modeli: §4). Panel sorguları (etkinliğe, tarihe, öğrenciye göre) Realtime Database'e göre daha rahat. Bölge: `europe-west3` (Frankfurt).
- **Cloud Functions** (2. nesil):
  - `registerPhone`: telefonun açık anahtarını (iOS 65 baytlık nokta ya da Android 91 baytlık SPKI; eğri üstünde olduğu doğrulanır) öğrencinin `phones` listesine yazar (§3.3). Öğrencinin önceki telefonlarını aynı anda kaldırır (K18). Anahtar başka öğrenciye bağlıysa reddeder (`taken`); bunun için kimlikler `phoneKeyIds`'te de tutulur. Kaldırılmış anahtar geri eklenmez (`removed`), uygulama yeni anahtar üretir. Öğrenciden ayrılmış hesabın (belirteci henüz geçerli olsa da) isteğini reddeder (`account`).
  - `removePhone`: telefonu kaldırır; anahtar silinmez, `removedAt` alır ve `submitCheckin` bu andan sonraki makbuzlarını reddeder (önce alınmışlar 48 saat içinde yine geçer). Öğrenci kendi telefonunu (`{ keyId }`), kurum ya da öğrencinin bölüm yöneticisi kaybolan telefonu (`{ inst, sid, keyId }`) kaldırır.
  - `submitCheckin`: uygulamanın gönderdiği makbuzu doğrular ve yoklamayı yazar (§3.3). Yoklamayı yalnızca bu Function ve panelden elle düzeltme yazar.
  - `provisionDevice` (kurum yöneticisi): cihazın `key new` ile ürettiği anahtarı ve sürümünü `deviceSecrets`'a yazar. İstekte IT numarası (`no`, 1–999) gelir; ağ adı ondan üretilir (`burda-007`), bir numara tek cihazda olur (`no-taken`). Ağ şifresi sabittir ve veritabanında durur (`network/current`): istekte `psk` verilirse o, yoksa kayıtlı şifre korunur (devre dışı cihazınki `deviceSecrets`'ta durur), hiç yoksa bir kez üretilir; yeniden kurulum şifreyi değiştirmez (panel USB ile `ap <ad> <şifre>` yazar). Cihaz sınıfa bağlanmaz. Cihazın Auth hesabını (`<cihaz>@devices.burda`, uid = cihaz kimliği) açar ve parolasını bir kez döner; panel USB ile cihaza yazar. Anahtar yenilemede sürüm büyümeli, geri gidemez (R11); tek istisna kartın bir baytlık sayacının dolmasıdır: kayıtlı sürüm 255 iken gelen 1, anahtar kayıtlıdan farklıysa kabul edilir. Devre dışı cihazı yeniden kurmak onu etkinleştirir.
  - `unlinkStudentAccount` (öğrencinin kendisi, kurum yöneticisi ya da öğrencinin bölüm yöneticisi): yanlış numara yazan hesabı öğrenciden ayırır. Öğrencinin kendini ayırması yeni bir açık yaratmaz: numara doğrulanmadığı için (K1) başka numarayı almak isteyen yeni hesapla zaten alabilir. Uygulama ayırmadan önce bu telefonu eski öğrenciden kaldırır ve anahtarını sıfırlar; claim'i düşer, belirteci iptal edilir, öğrenci `claimStudentNo` ile doğru numarayı yazar.
  - `setClaims`: `admins/{uid}`, `members/{uid}`, öğrencinin `authUids` alanı ya da cihazın `enabled` alanı değişince o hesabın claim'lerini bütün kaynaklarından baştan hesaplar ve yazar: `{ inst, roles[], admin?, depts?, sid? }`. Roller birleşir (ör. öğretmen + danışman + öğrenci). Bir rol, bölüm, kurum ya da öğrenci bağı kaybedilirse oturum belirteçleri iptal edilir; aksi halde kaldırılan kişi belirteci yenilenene kadar (≤1 sa) eski yetkisini kullanırdı. İki öğrenciye bağlı hesaba öğrenci rolü verilmez. Dört tetikleyici: `setClaimsAdmin`, `setClaimsMember`, `setClaimsStudent`, `setClaimsDevice`. İkisi claim'den sonra bir iş daha yapar, claim yazılamasa da: `setClaimsMember` öğretmenliği biten (kurumdan çıkan ya da öğretmen rolü alınan) kişiyi bütün derslerinin `instructorUids` listesinden çıkarır; `planEvents` bunu bitmemiş oturumlara taşır, geçmiş oturumlar olduğu gibi kalır. `setClaimsDevice` devre dışı bırakılan ya da silinen cihazın ağını `network/current`'tan çıkarır, uygulamalara inmez; şifresi `deviceSecrets`'ta durur, cihaz yeniden etkinleşince geri konur.
  - `claimStudentNo`: uygulamada yazılan öğrenci numarasını hesaba bağlar, kayıt yoksa açar (K1). İstek `{ inst, no, departmentId? }`; numara kurumun `studentNoPattern`'ine (yoksa 5–12 hane) uymalı. Kayıtlı numarada `authUids` yalnızca bu hesap olur; önceki hesaplar ayrılır, claim'leri düşer, belirteçleri iptal edilir (K18). Kayıt yoksa `n-<no>` kimlikli öğrenci açılır; aynı yeni numarayı aynı anda yazan iki hesaptan son bağlanan kalır. Bir öğrenciye bağlı hesap başka numaraya geçemez (`already-linked`). Yanlış numara yazan öğrenci hesabını uygulamadaki *Numarayı ayır* ile kendisi ayırır (`unlinkStudentAccount`); kurum ya da bölüm yöneticisi de panelden ayırabilir. Claim'leri hemen yazar, uygulama belirteci tazeler.
  - `planEvents`: dersin haftalık programından ve sınıfından dönemin etkinliklerini üretir. Tatiller düşer. Ders programı, sınıfı ya da dönemi (`planEventsTerm`) değişince **yalnızca gelecekteki ve planlanmış** oturumları günceller; geçmiş ve başlamış oturumlara, telafilere ve panelde elle düzenlenenlere (`edited`, `roomOverride`) dokunmaz. Kimlik `<courseId>-<YYYY-MM-DD>-<HHMM>`, yeniden planlama aynı belgeye yazar. Programdan çıkan oturum silinmez, `cancelReason: "schedule"` ile iptal olur; programa geri dönerse yeniden planlanır. Ders saati değişince elle iptal edilen ders iptal kalır, elle taşınan ya da düzenlenen ders tek kalır: o günün yeni saatine ikinci oturum açılmaz (`heldBack`; panelin önizlemesi aynı kuralı uygular). Ders başka güne alındıysa taşınan ya da telafisi duran ders o haftanın dersi sayılır; telafisiz iptal yalnızca kendi gününü kapatır, yeni günün dersi açılır. Bu sayım yalnızca saati haftalık programdan çıkmış oturumlar içindir: saati programda duran ama günü tatile, dönem dışına ya da arşive düşen oturum `dayOff: true` ile iptal olur, başka dersin yerini tutmaz ve günü geri gelince her zaman yeniden açılır. Böylece tatil, dönem ve arşiv değişikliği geri alınınca takvim önceki hâline döner. Öğretmenler, bölüm ve dersin kodu bitmemiş bütün oturumlara, yoklama kuralları (`openBeforeMin`, `lateAfterMin`) yoklaması açılmamış bütün oturumlara yazılır (telafiler ve elle taşınanlar dahil). Kurumun yoklama varsayılanı değişince (`planEventsInstitution`) kuralını kurumdan alan, dönemi bitmemiş dersler yeniden planlanır. Okuma ve yazma tek işlemdedir; dönem ve kurum değişikliğinde en çok 10 ders aynı anda planlanır, bir dersin hatası ötekileri durdurmaz. Saat dilimi sabit UTC+3 (Türkiye 2016'dan beri yaz saati uygulamıyor).
  - `buildRoster`: dersin öğrenci listesi değişince (kaydın `status`'u) gelecekteki oturumların katılımcı listesini yeniden üretir; geçmiş listeler değişmez. Dersin `activeCount`'unu ve listenin okunduğu anı (`rosterReadAt`) yazar: daha yeni okunmuş liste varsa geç biten çalışma yazmaz, değişikliği zaten içeren liste varsa kayıtları okumadan çıkar (400 kişilik liste 400 kez tetikler). Silinmiş dersi yeniden yaratmaz.
  - `today` (her kurum kullanıcısı): bugünün bitmemiş oturumları; öğretmene yükleyebildikleri (`teach`), öğrenciye listesinde olduğu oturumlar (`attend`), her birinde yüklenmiş cihazların ağ adı ve şifresiyle.
  - `deviceTicket` (dersin öğretmeni, bölüm ya da kurum yöneticisi): *Cihaza yükle*. İstek `{ inst, eventId, deviceNo, force? }`; bileti ve cihazın ağını döner, oturuma yazmaz. Cihaz bitmemiş başka oturumu tutuyorsa `busy` (details: o oturum) (§3.3).
  - `deviceLoaded` (aynı roller): yükleme onayı. İstek `{ inst, eventId, deviceId, issuedAt, proof }`; onay cihazın anahtarıyla tutarsa cihazı oturuma ekler. Ret: `proof`, `expired` (24 saatten eski bilet), `ended`, `role`. Ret sebepleri: `device-no` (numarada cihaz yok), `device` (devre dışı), `key` (kurulmamış), `ended`, `role`.
  - (`syncRoomDevices` 2026-12-12'de kaldırıldı: cihaz sınıfa bağlı değil, oturumun cihazı yüklemede belli olur.)
  - `closeEvents` (10 dk'da bir, zamanlanmış) ve `summarize`: bitişi geçmiş planlı ya da açık oturumları kapatır; oturumun sayılarını (`counts`) ve listedeki her öğrencinin devam özetini (`students/{sid}/courses/{courseId}`) yazar. Kapandıktan sonra gelen kayıt (makbuz 48 saat geçerli) ya da düzeltme `summarize` tetikleyicisiyle yalnızca o öğrenciyi ve sayıları günceller; açık oturumda özet hesaplanmaz (canlı ekran kendisi sayar). Özet, oturum başına durum haritası (`sessions`) tutar; toplamlar ondan türetilir, düzeltme diğer oturumları okumaz. Aynı anda gelen kayıtlar birbirini kilitlemez: sayılar kayıtların işlem dışındaki okunuşundan yazılır, oturumdaki `summarizedAt` o okumanın zamanıdır ve eski okuma yenisini ezmez; öğrencinin özeti, kaydı aynı işlemde yeniden okunarak yazılır. Kapanış oturumun durumunu ve bitişini işlemde yeniden denetler: o sırada iptal edilen ya da ileri alınan oturum kapanmaz. Kapanan oturum `summaryDue: true` taşır, bütün özetler yazılınca kalkar; özet hata ya da süre aşımıyla yarıda kalırsa oturum kapalı kalır, `closeEvents`'in sonraki çalışması tamamlar. Tek kaydın özeti düşerse `summarize` tetikleyicisi 24 saat boyunca yeniden çağrılır (`retry`). Devam ve danışman ekranları binlerce kayıt okumaz.
  - `obsImport` (sonraki aşama, K15): OBS'den ders ve ders kaydı aktarımı: eklenen, bırakan ve donduran (pasif) öğrenciler.
- **Hosting:** web paneli.
- **Plan: Blaze** (K10, karar verildi). Spark (ücretsiz) planın günlük kotası 20 bin yazma ve 50 bin okumadır. Tek bir orta ölçekli üniversite bunu aşar. Örnek: 20.000 öğrenci × günde ortalama 3 ders ≈ **60.000 yoklama yazması**. ~100 cihazın durum bildirimi (ders saatinde 2 dakikada bir) ≈ 20.000 yazma daha. Uygulama ve panel okumaları da 50 bini kolayca geçer. Cloud Functions de Blaze ister. K17'den sonra her yoklama bir Function çağrısıdır (20.000 × 3 ≈ 60.000 çağrı/gün), ücretsiz kotanın (2 milyon/ay) içinde kalır. Bu hacimde maliyetin düşük kalması beklenir, kesin hesap güncel fiyat listesiyle yapılır. Projeye bütçe uyarısı kurulur.

### 3.5 Web paneli

- **Yığın:** Vue 3 + Vite + Firebase JS SDK, Firebase Hosting üzerinde. *(Kesin karar: §10)*
- **Sayfalar** (arayüz: `DESIGN.md`; ilk tasarım `design/index.html`). Öğrenci, Devam ve Kurumlar henüz yapılmadı; yalnız danışman olan ya da kurumu olmayan hesap girince bunu söyleyen tek ekran görür. Cihazlar ve Ayarlar yalnız kurum yöneticisine açılır:
  - **Giriş:** Google hesabıyla ya da e-posta ve şifreyle (K6). Hesabı kurum yöneticisi davetle açar, şifre davet bağlantısıyla belirlenir. Birden çok rol tek hesapta görünür. Öğrenciler panele girmez.
  - **Bugün** (açılış): bugünkü dersler ve açık dersin canlı yoklaması (`onSnapshot`). Gelen sayısı ve cihaz internetteyse makbuz alıp henüz göndermeyen öğrenci sayısı. Akıştaki *Listede yok* kaydı **Derse ekle** ile tek dokunuşta dersin öğrenci listesine eklenir.
  - **Etkinlikler:** liste/takvim. Etkinlikler dersin haftalık programından dönem boyunca kendiliğinden oluşur (ör. *BM305, her Salı 10:00–11:50, B204, 14 hafta* → 14 etkinlik). Elle yapılanlar: telafi ya da ek oturum, tek oturum için sınıf veya saat değişikliği, iptal. *Oturumu düzenle* ekranı tek oturumu değiştirir, haftalık programa dokunmaz: saat ya da sınıf değişikliği, ya da nedenli iptal ve isteğe bağlı telafi; öğrenci değişikliği uygulamadaki Bildirimler ekranında görür. Önizleme oturum sayısını, devamsızlık hakkını ve o gün çakışan dersleri gösterir. Yoklaması alınmış oturum iptal edilmez, yoklama listesinden düzeltilir. Yoklama penceresi varsayılanı: 10 dk önce açılır, 15. dakikadan sonra gelen geç sayılır. Katılımcı seçilmez, dersin öğrenci listesinden gelir. Taşıma, iptal ve telafiyi `editEvent` Function'ı yazar (kurallar oturum yazmayı istemciye kapatır): yoklaması açılmış oturum taşınmaz, kaydı olan oturum iptal edilmez, dersin başka bir oturumuyla çakışan saat kabul edilmez; taşınan ya da iptal edilen oturumun cihaz listesi boşalır (öğretmen yeniden yükler). Telafi `<ders>-telafi-<tarih>-<saat>` kimliğiyle, dersin aktif listesiyle açılır; aynı saatte iptal edilmiş ya da başka saate taşınmış bir telafi varsa kimliğin sonuna `-2`, `-3` eklenir. Denetimler ve yazma tek işlemdedir: aynı saate aynı anda gelen iki istekten biri `overlap` alır. Öğrencilere bildirim gönderimi sonraki aşamada.
  - **Etkinlik detayı (yoklama listesi):** dersin bütün listesi ve her öğrencinin durumu: Burda, Geç, Gelmedi, Mazeretli, Listede yok (§4.1). Durumlara göre sayılı süzgeç. Gelmeyenler katılımcı listesinden hesaplanır. Elle düzeltme pencerede yapılır: yeni durum, gerekçe, isteğe bağlı not; kim, ne zaman ve neden kaydedilir, kayıt silinmez (§4.1). *Öğretmene bildir* istekleri *Senden beklenen* kartında görünür: *Düzelt* pencereyi isteğin önerdiği gerekçeyle açar, *Kapat* isteği kapatır (`closed`; kapanan istek yeniden açılamadığı için yazım, "Geri al" ekranda durduğu sürece bekler). Öğrencinin kaydı Gelmedi dışında bir duruma düzeltilince açık isteği aynı yazımda *Düzeltildi* (`fixed`) olarak kapanır. Açık istekler Bugün ekranında da görünür; uygulamadaki öğretmen ekranları aynı kartı gösterir. CSV/Excel dışa aktarma; 12 ve daha çok haneli numara Excel kısaltmasın diye `="…"` biçiminde yazılır, *Liste ekle* bu biçimi de okur.
  - **Dersler:** kod ve ad (*BM305 Nesnelerin İnterneti*), öğretim elemanları, dönem, haftalık saatler, sınıf, **öğrenci listesi**. Ders bilgileri ve öğrenci listesi **şimdilik panelden elle girilir** (K15). Liste yapıştırılarak ya da CSV ile toplu eklenebilir, öğrenci tek tek de eklenebilir. OBS aktarımı sonraki aşamadır. Kayıt durumu: aktif, bıraktı, dondurdu. Alttan, Erasmus gibi işaretler ve öğrencinin bölümü listede görünür. Telefonu eşleşmiş öğrenci sayısı, ortalama devam. *Ders ekle*: kod, ad, bölüm, dönem, öğretmenler, haftalık saatler (gün, saat, sınıf; en çok dört), yoklama kuralları (kurumdan ya da derse özel). Önizleme oturum sayısını, tatile düşen günleri ve devamsızlık hakkını gösterir; o saatte dolu sınıfı ve kapasiteyi aşan listeyi uyarır. Düzenlemede yalnız değişen alanlar yazılır; saat değişince yerindeki ders elle iptal edilmiş ya da düzenlenmiş olduğu için açılmayacak oturumlar kaydetmeden önce tarihiyle yazar. Ders kimliği koddan ve dönemden türer (`bm309-2027-bahar`). Öğrenci listesi ders kaydedildikten sonra eklenir: *Liste ekle* yapıştırılan ya da CSV ile gelen satırları (ders kodu, numara, ad, isteğe bağlı tür) önizler, onaylanınca kayıtları yazar; listede olmayan aktif öğrenci istenirse *Bıraktı* olur (varsayılan kapalı, alınmayan satır varken kilitli; kayıt silinmez). Öğrenci belgesi yoksa kayıt kimliği numaradan türetilir (`n-<numara>`); öğrenci uygulamada aynı numarayı bağlayınca claimStudentNo aynı belgeyi açar. Panelden öğrenci belgesi açılırsa da bu kimlik kullanılır.
  - **Öğrenci:** öğrencinin bütün dersleri ve devamı, eşleşmiş telefonları ve bağlı hesapları. Danışman ve yöneticiler görür.
  - **Sınıflar** (şimdilik Ayarlar'da: kod, bina, kapasite): kod (*B204*), bina, kapasite, haftalık doluluk (hangi ders ne zaman). **Cihaz önerisi:** bir cihaz ~80 kişiye kadar. Gereken cihaz = ⌈min(dersin aktif öğrenci sayısı, sınıf kapasitesi) / 80⌉. Örnekler: B204'te (70 kişilik) 62 öğrencili BM305 için 1 cihaz yeter. A201'de (120) 112 öğrencili BM303 ve Amfi 1'de (200) 142 öğrencili BM101 için 2 cihaz önerilir. Eksik cihaz Sınıflar ve Dersler sayfalarında uyarı olarak görünür.
  - **Devam:** ders bazında öğrenci × hafta çizelgesi. Oran mazeretliler hariç hesaplanır (§4.1). Filtre: tümü, sınıra yaklaşan. Alttan, Erasmus gibi işaretler satırda görünür. Dışa aktarma.
  - **Cihazlar** (kurum yöneticisi): cihaz internete çıkmadığı için bilinen tek şey son yüklemedir: durum (derste, derse hazır, boşta, hiç yüklenmedi, devre dışı), nerede olduğu, son yükleme ve kimin yüklediği. *Cihaz ekle*: USB ile bağla (Web Serial, Chrome/Edge), IT numarasını yaz; ağ adı ondan verilir (`burda-007`), etikete de bu yazılır. Cihaz sınıfa bağlanmaz (K7). Panel seri komutlarla çalışır: `status` (kimlik, anahtar sürümü), `key new [onay]` (kart anahtarını üretir; sürüm kayıtlıdan büyük olana dek), `provisionDevice` (anahtar, numara; ağ adı ve şifre döner), `ap <ağ> <şifre>`, `time <unix-sn>`, son `status` ile doğrulama. Panel anahtarı yalnızca aktarır, saklamaz. *Anahtarı yenile* aynı akıştır; devre dışı cihaz böyle yeniden açılır. Oturumu cihaza öğretmen dersten önce kendi telefonundan yükler (*Cihaza yükle*, §3.3). Ağ şifresi kurulumda üretilir ve uygulamalara iner (K14). *Cihaz ayrıntısı*: kurulum tarihi, anahtar sürümü, cihazın yüklendiği dersler ve kaybolan cihaz için *Devre dışı bırak* ile *Anahtarı yenile* (yenilenince öğrencilerin henüz göndermediği makbuzlar reddedilir; panel bunu söyler ve onay ister). İnternete bağlanan cihazda (§5) sinyal, saat ve sürüm sonraki aşamada.
  - **Ayarlar:** kurum (giriş yöntemi, varsayılan yoklama penceresi ve geç sayılma süresi, devamsızlık sınırı, sınır uyarısı, öğretim elemanının geriye dönük düzeltme süresi, saklama süresi), bölümler, dönemler ve tatiller, sınıflar, kullanıcılar ve roller. Kaydetmeden önce değişikliğin sonucu yazar: tarih ya da tatil değişince iptal olacak ve geri gelecek oturumlar, kişi çıkınca ya da öğretmen rolü alınınca çıkacağı ve öğretmensiz kalacak dersler. Kişi eklemeyi `inviteMember` Function'ı yapar: hesabı yoksa şifresiz açar, üyelik belgesini (`members/{uid}`) yazar. Var olan üyeyi değiştirmez (`member`), hesabı başka bir kurumda rolü olan kişiyi eklemez (`other-inst`). Hesap yeni açıldıysa ya da daha hiç kullanılmadıysa `created: true` döner ve panel şifre belirleme bağlantısı gönderir; kişi aynı e-postanın Google hesabıyla da girebilir. Hesap daha önce kullanılmış ama e-postası doğrulanmamışsa rol yazılmadan önce silinip boş açılır (R17). Rolleri panel doğrudan değiştirir, claim'leri setClaimsMember yazar.
  - **Kurumlar** (yalnızca admin): kurum açma, kurum yöneticisi atama, bütün sistemin durumu.
- **Roller** (K16). Bir kişinin birden çok rolü olabilir, ör. öğretmen ve danışman.
  - `admin` (sistem yöneticisi): sistemin tamamı, bütün kurumlar. Kurum açar, kurum yöneticisi atar. Kuruma bağlı değildir.
  - `inst_admin` (kurum yöneticisi): kurumdaki her şey. Sınıflar, cihazlar, kullanıcılar, ayarlar. Kendi yöneticiliğini kaldıramaz ve kendini çıkaramaz, bunu başka bir kurum yöneticisi yapar. Kişileri yazabilmek için üyelik belgesinde de o an yönetici olmak gerekir: iki yönetici aynı anda birbirini çıkarsa bile kurum yöneticisiz kalmaz.
  - `dept_admin` (bölüm yöneticisi): kendi bölümlerinin dersleri, öğrenci listeleri ve etkinlikleri. Süresi geçmiş düzeltmeler.
  - `instructor` (öğretmen, öğretim elemanı): kendi dersleri ve etkinlikleri. Derse öğrenci ekleme, telafi, elle düzeltme (etkinlikten sonra `editWindowDays` gün içinde; sonrası bölüm ya da kurum yöneticisinindir).
  - `advisor` (danışman): danışmanı olduğu öğrencilerin bütün derslerindeki devamını, telefonlarını ve hesaplarını görür. Yoklama düzeltmez. Öğrenciye danışman panelden atanır (`students/{sid}.advisorUid`).
  - `student` (uygulama): kayıtlı olduğu dersler, kendi etkinlikleri, kayıtları ve devam özeti. Yoklamasını `submitCheckin` ile verir.
  - `device`: kendi etkinliklerini okur, kendi durumunu ve makbuz kaydını yazar.

## 4. Veri modeli (Firestore)

```
institutions/{inst}                     { name, shortName, emailDomains[], studentNoPattern,
                                          defaults: { openBeforeMin, lateAfterMin },
                                          absenceLimitPct, notifyNearLimit, retentionMonths,
                                          editWindowDays: 14 | null }   // null: sınırsız
admins/{uid}                            { name, email }   // sistem yöneticisi, claim: admin: true

institutions/{inst}/
  members/{uid}                         { name, email, departmentIds[],
                                          roles: ["inst_admin" | "dept_admin" | "instructor" | "advisor"],
                                          invitedBy?, invitedAt? }   // inviteMember yazar
  departments/{deptId}                  { code: "BM", name: "Bilgisayar Mühendisliği" }
  terms/{termId}                        { name: "2026 Güz", startDate: "2026-09-21", endDate: "2027-01-08",
                                          holidays: ["2026-10-29" | { start, end }] }   // yerel takvim günleri
  rooms/{roomId}                        { code: "B204", building, capacity: 70 }
                                          // arayüzde "sınıf"
  devices/{deviceUid}                   { no: 7, name: "burda-007", ssid: "burda-007", enabled, disabledAt?,
                                          keyVersion, lastSeenAt, lastSyncAt, issued, connected,
                                          rssi, clockOk, fw, targetFw }
                                          // deviceUid = cihazın Auth uid'i = makbuzdaki deviceId
                                          // (provisionDevice Auth hesabını bu kimlikle açar)
  deviceSecrets/{deviceUid}             { key, version, psk, createdAt }
                                          // K_cihaz ve ağ şifresi. Kurallar her istemciyi reddeder, yalnızca Functions okur
  network/current                       { aps: [{ deviceId, no, ssid, psk }] }
                                          // yalnızca etkin cihazlar. provisionDevice ve setClaimsDevice yazar;
                                          // uygulama today/deviceTicket ile alır (K14)
  students/{studentId}                  { no, name, email, departmentId, status, advisorUid?,
                                          authUids[], createdBy: "panel" | "app",
                                          phones: [{ keyId, pubKey, label, pairedAt, removedAt? }],
                                          phoneKeyIds: [keyId] }   // sorgu için; kaldırılanlar da kalır
  students/{studentId}/courses/{courseId}
                                        { sessions: { eventId: "present" | "late" | "absent" | "excused" },
                                          present, late, absent, excused, held, planned,
                                          rate, limit, absencesLeft, termId, updatedAt }   // summarize yazar
  courses/{courseId}                    { code: "BM305", name: "Nesnelerin İnterneti",
                                          departmentId, termId, instructorUids[], roomId,
                                          schedule: [{ day: 2, start: "10:00", end: "11:50", roomId? }],
                                          // day: 1 = Pazartesi; roomId yoksa dersin sınıfı
                                          obsCode, obsSyncedAt, pairedCount,
                                          activeCount, rosterReadAt,   // buildRoster yazar
                                          createdBy }   // sonradan değişmez: aynı dersi aynı anda açan ikinci kişi ilkini ezemez
  courses/{courseId}/enrollments/{studentId}
                                        { instId, studentId, no, name, departmentId,
                                          status: "active" | "dropped" | "frozen",
                                          kind: null | "alttan" | "erasmus" | "diger",
                                          source: "obs" | "manual", addedBy?, updatedAt }
  events/{eventId}                      { courseId, code, departmentId, instructorUids[], title,
                                          // code: dersin kodu, ör. "TÜR 101"; eski oturumlarda yok, kimlikten türetilir
                                          roomId, roomOverride, deviceIds[], startAt, endAt,
                                          // deviceIds: öğretmenin yüklediği cihazlar (deviceTicket), plan boş açar
                                          devicesLoadedBy?, devicesLoadedAt?,
                                          kind: "regular" | "makeup", openBeforeMin, lateAfterMin,
                                          roster: [studentId], rosterAt, termId,
                                          status: "planned" | "open" | "closed" | "cancelled",
                                          cancelReason?, edited?,   // edited: panelde elle değişti, planEvents dokunmaz
                                          dayOff?,   // saati programda, günü tatil ya da dönem dışı diye iptal; günü gelince açılır
                                          makeupFor?, makeupId?, updatedBy?,   // telafi ↔ iptal edilen oturum (editEvent)
                                          counts: { present, late, absent, excused, unlisted, roster },
                                          // roster: durumu olan öğrenci (ders sürerken eklenen dahil); alınmamışsa liste uzunluğu
                                          summarizedAt?,   // sayıların dayandığı okumanın zamanı
                                          summaryDue?,   // özetler tamamlanmadı; closeEvents tamamlayıp siler
                                          untaken?,   // kapanışta: cihaz yüklenmemiş, kayıt yok → yoklama alınmamış
                                          closedAt?, createdBy, updatedAt }
                                          // İstemci yalnızca title ve note'u değiştirir; oturumu backend açar ve yürütür
  events/{eventId}/attendance/{studentId}
                                        { instId, studentId, deviceId, deviceTime, timeSource,
                                          receivedAt, phoneKeyId, receipt,
                                          listed, flags[], source: "app" | "manual",
                                          status: null | "present" | "late" | "excused" | "absent",
                                          reason?, note?, editedBy?, editedAt? }
  events/{eventId}/attendance/{studentId}/edits/{editId}
                                        { from, to, reason, note, by, at }   // düzeltme izi
  events/{eventId}/requests/{studentId} { reason: cannot-connect|wrong-record|excuse, note, createdAt,
                                          status: open|closed|fixed, closedBy, closedAt }   // "Öğretmene bildir"
  events/{eventId}/issued/{phoneKeyId}  { deviceId, deviceTime }   // cihazın makbuz kaydı (yedek, §5)
```

- **Sınıf odadır.** Arayüzde "sınıf" *B204* gibi bir odadır (derslik), kodda `rooms`. Öğrenci grubu diye bir kavram yok. Cihaz sınıfa bağlıdır.
- **Ders.** `courses` bir dönemlik derstir: kod, ad, öğretim elemanları, haftalık saatler, sınıf. Öğrenci listesi dersin `enrollments` alt koleksiyonudur. Belge kimliği `studentId` olduğu için aynı öğrenci bir derste iki kez olamaz.
- **Ders kaydı (`enrollments`)** şimdilik panelden elle girilir (`source: "manual"`, K15). OBS aktarımı gelince oradan gelenler `source: "obs"` olur ve aktarım elle girilen kayıtlara dokunmaz. Dersi bırakan öğrenci `dropped`, kaydını donduran `frozen` olur. Kayıt silinmez, eski yoklamaları yerinde kalır. Alttan, Erasmus gibi işaretler (`kind`) ve öğrencinin bölümü kaydın üzerindedir. Ad ve numara panelde listeyi tek okumayla göstermek için kayda kopyalanır.
- **Etkinlik.** `planEvents` dersin haftalık programından dönemin etkinliklerini üretir. `title` ders adı ve tarihten üretilir: *Nesnelerin İnterneti · 2026-12-08*. Etkinlik sınıfı dersten alır. Tek oturumluk değişiklikte (ör. telafi) `roomId` değişir ve `roomOverride: true` olur. Cihazlar (`deviceIds`) sınıftan gelmez; öğretmen dersten önce cihaza yükleyince eklenir, yeniden planlama onlara dokunmaz. Saatler UTC tutulur, panelde Europe/Istanbul olarak gösterilir.
- **Katılımcı listesi (`roster`)** dersin `active` kayıtlarının opak `studentId` listesidir. Listeyi `buildRoster` üretir. Liste cihaza inmez: öğrencinin listede olup olmadığına `submitCheckin` bakar. Uygulama kendi etkinliklerini `roster array-contains <studentId>` sorgusuyla, kayıtlı olduğu dersleri `enrollments` collection group sorgusuyla bulur.
- **Derse ekle.** Panel *Listede yok* kaydındaki öğrenciyi dersin `enrollments` listesine ekler (`source: "manual"`) ve kayıtta `listed: true` yapar. Sonraki etkinliklerin listesi yeniden üretilir.
- **Kayıt kimliği `studentId`'dir.** Bir öğrencinin bir etkinlikte tek kaydı olur. Aynı öğrencinin ikinci makbuzu (tekrar deneme ya da iki cihazlı sınıf) `already` alır, kopya oluşmaz.
- **`receipt`** makbuzun kendisidir (§3.3). Kayıtla birlikte saklanır; itiraz olursa makbuz yeniden doğrulanabilir.
- **Öğrenci kaydı.** Öğrenci panelden (ders listesine eklenirken) ya da uygulamadan (numarasını yazınca) oluşur. Uygulama önce kurumda aynı `no` ile kayıt arar, bulursa hesabı ona bağlar (`authUids`), bulamazsa yeni kayıt açar (`createdBy: "app"`). Numara doğrulanmaz (K1).
- **Telefonlar.** `phones` öğrencinin eşleşmiş bütün telefonlarıdır. Kaldırılan telefon silinmez, `removedAt` alır. `submitCheckin`, `deviceTime`'ı bu andan sonra olan makbuzu reddeder.
- Ham MAC adresi ve eski `macHash` alanı tutulmaz. Telefonu anahtarı tanımlar.
- `departmentId` ve `instructorUids` etkinliğe de kopyalanır. Liste sorgularının kurallarda kanıtlanabilmesi için gerekir.
- Kayıt alınmış bir etkinliğe cihaz eklenebilir ama cihaz çıkarılamaz. Yoksa o cihazdan henüz gönderilmemiş makbuzlar reddedilir.
- `network/current` WiFi şifrelerini taşır ve kurumun öğrencilerine açıktır. Amaç gizlilik değil, sınıf dışından rastgele bağlantıyı zorlaştırmaktır (K9).

### 4.1 Yoklama durumu ve düzeltme

| Durum | Ne zaman | Kayıt |
|---|---|---|
| **Burda** | Makbuzun `deviceTime`'ı `startAt + lateAfterMin` içinde | Makbuz kaydı, `status: null` |
| **Geç** | Makbuzun `deviceTime`'ı `startAt + lateAfterMin` sonrasında | Makbuz kaydı, `status: null` |
| **Gelmedi** | Listede var, kaydı yok. Hiç cihaza yüklenmemiş ve hiç kaydı olmayan oturumda yoklama alınmamış sayılır (`untaken: true`): kimse Gelmedi olmaz, oturum özete girmez; öğretmen elle kayıt girerse alınmış sayılır | Belge yok; elle verilirse `status: "absent"` |
| **Mazeretli** | Öğretim elemanı mazeret kabul etti | `status: "excused"`, kayıt yoksa `source: "manual"` belge |
| **Listede yok** | Kayıt var, öğrenci listede değil (§6) | `listed: false`; *Derse ekle* ile Burda ya da Geç'e döner |

- **`status` boşsa** durum saatten hesaplanır. Elle düzeltme `status` alanını yazar ve saatin önüne geçer. `submitCheckin` `status` yazmaz; tek istisna: öğretmen makbuz gelmeden *Gelmedi* yaptıysa (ör. öğrencinin telefonu internetsizdi) gelen geçerli makbuz kaydı günceller, `status`'u boşaltır, `receipt-after-absent` işareti koyar, öğretmenin gerekçesini ve notunu kayıttan siler (düzeltme izinde durur) ve ize `by: "system"` satırı yazar. Öğretmen isterse yeniden düzeltir. Başka elle durumlar (Mazeretli, Burda, Geç) makbuzla değişmez. Geç kalma gönderme anına değil makbuzdaki cihaz saatine göre hesaplanır.
- **Devam oranı** = (Burda + Geç) / (işlenen oturum − Mazeretli). Geç devam sayılır. Mazeretli oturum hem paydan düşer hem devamsızlık hakkını kullanmaz.
- **Devamsızlık hakkı** = ⌊dersin dönemdeki oturum sayısı × `absenceLimitPct`⌋. Örnek: 14 haftalık, haftada bir oturumlu derste %30 → 4 hak. `notifyNearLimit` açıksa son hakta öğrenciye bildirim gider.
- **Düzeltme izi.** Kayıt silinmez. Her düzeltme `edits` alt koleksiyonuna değişmez bir satır yazar: önceki ve yeni durum, gerekçe, not, kim, ne zaman. Kayıttaki `reason`, `editedBy`, `editedAt` son düzeltmeyi gösterir. Panel listesindeki kaynak sütunu bunu okur: *Elle · telefonu yanında değildi*. Kayıt yalnızca `source` `manual` ise ya da `reason` ile `status` birlikte doluysa *Elle* sayılır.
- **Gerekçeler** sabit bir listedir: Telefonu yanında değildi, Cihaz sorunu, Belgeli mazeret, Diğer. Not alanı serbesttir. Sağlık ayrıntısı yazılmaz, rapor sisteme yüklenmez (§8).
- **Süre.** Öğretim elemanı etkinliğin bitişinden sonra `editWindowDays` gün (varsayılan 14) içinde düzeltebilir. Sonrası bölüm ya da kurum yöneticisinindir. `null` sınır koymaz.
- **Öğrenci görür.** Her düzeltme öğrenciye bildirim olarak gider ve uygulamadaki Ders detayında görünür. Öğrenci yanlış gördüğü kaydı *Öğretmene bildir* ile sorar.

**Kurallar:** `firebase/firestore.rules`, testleri `firebase/functions/src/test/rules.test.ts` (Firestore emulator). Özet:

- Kimlik ve rol custom claim'lerden gelir: `{ inst, roles[], admin?, depts?, sid? }`. Bir kişi tek kuruma bağlıdır: başka kurumun belgesi kişiyi mevcut kurumundan koparmaz, mevcut kurumda rolü kalmayınca yenisine geçer. Bölüm yöneticisi yalnızca kendi bölümünün öğrencisini açar ve düzenler. Her yol `institutions/{inst}` altında; tokendeki `inst` eşleşmezse erişim yok. Sistem yöneticisi (`admin`) her kuruma erişir, kurum açar.
- **Öğretmen** kendi derslerini ve etkinliklerini yönetir. Güncellemede eski ve yeni veri birlikte kontrol edilir: başkasının dersine kendini ekleyemez. **Bölüm yöneticisi** `depts` içindeki bölümlerin derslerini ve etkinliklerini yönetir, düzeltme süresi geçmiş kayıtları da düzeltir.
- **Yoklama:** makbuzlu kaydı yalnızca `submitCheckin` yazar. Panel yalnızca `source: "manual"` kayıt açar (makbuz taşıyamaz) ve düzeltmede yalnızca `status`, `reason`, `note`, `editedBy`, `editedAt`, `listed`, `flags` değişir; makbuz, saat ve kaynak değişmez. Öğretmen etkinlikten sonra `editWindowDays` gün düzeltir. Kayıt silinmez, düzeltme izi (`edits`) yalnızca eklenir.
- **Öğrenci** kendi belgesini, listesinde olduğu etkinlikleri, kayıtlı olduğu dersleri, kendi yoklamasını ve devam özetini okur; yoklama yazamaz, telefonlarını değiştiremez; kendi adına *Öğretmene bildir* açar. Kurumun `network` belgesini (cihaz ağ adı ve şifresi) indirir.
- **Danışman** yalnızca `advisorUid`'i kendisi olan öğrencileri ve devam özetlerini görür, düzeltme yapamaz.
- **Cihaz** kendi belgesinde yalnızca durum alanlarını (`lastSeenAt`, `lastSyncAt`, `issued`, `connected`, `rssi`, `clockOk`, `fw`) günceller, kendi etkinliklerini okur, kendi etkinliğine makbuz kaydı (`issued`) yazar.
- **`deviceSecrets`** hiçbir istemciye açık değil. `phones`, `phoneKeyIds` ve `authUids` yalnızca Functions'tan yazılır.

## 5. Eşitleme (cihaz ↔ Firebase, isteğe bağlı)

K17'den sonra yoklama cihaz üzerinden buluta gitmez, telefon makbuzu kendisi gönderir. Cihazın internete çıkması **isteğe bağlıdır**: etkinlikleri tazelemek, panelin cihazı görmesi, makbuz kaydının yedeği ve güncelleme için. İnternet yoksa etkinlikler ve saat panelden USB ile yazılır; yoklama yine alınır.

Tetikleyiciler (internet varsa): açılışta, boşta her ~5 dakikada bir ve etkinlik kapanınca.

1. STA bağlantısı kurulur (kayıtlı ağlar sırayla denenir). **Etkinlik açıkken yeni bağlantı denenmez** (R9).
2. NTP ile saat alınır, DS3231 güncellenir.
3. Auth: NVS'teki refresh token ile `securetoken.googleapis.com` üzerinden ID token alınır (1 saat geçerli). İlk kurulumda `accounts:signInWithPassword` kullanılır.
4. **İndirme:** `deviceIds` içinde bu cihazın olduğu dönem etkinlikleri (yalnızca `eventId`, `startAt`, `endAt`, `openBeforeMin`, `status`) indirilir, LittleFS'e yazılır. İptal edilen ya da başka sınıfa taşınan etkinlikler bu sırada düşer. Öğrenci listesi ve kimlik inmez.
5. **Makbuz kaydı (yedek):** cihaz verdiği her makbuz için `{ eventId, phoneKeyId, deviceTime }` satırını LittleFS'e ekler. İnternet varken bunlar `events/{eventId}/issued/{phoneKeyId}` yoluna yüklenir. Panel bu kayıtla makbuz alıp göndermeyen öğrenciyi gösterir (R15). Yoklamanın geçerliliği bu kayda bağlı değildir.
6. **Durum bildirimi:** `devices/{uid}` belgesinde `lastSeenAt`, `lastSyncAt`, `issued`, `connected`, `rssi`, `clockOk` ve `fw` güncellenir.
7. Hata olursa üstel bekleme ile yeniden denenir. Yerel makbuz kaydı onay gelmeden silinmez.
8. `targetFw` farklıysa güncelleme etkinlik penceresi dışında indirilip kurulur (Faz 5).

## 6. Cihazdaki kurallar

- **Aktif etkinlik** `startAt − openBeforeMin` ile `endAt` arasındadır. AP bu pencerede açıktır. Admin sayfasından elle başlatılabilir, bitirilebilir veya uzatılabilir.
- **Makbuz verme:** nonce tek kullanımlıktır ve ~30 sn geçerlidir. Nonce tutmazsa makbuz verilmez, sebebi döner. Cihaz telefon imzasını, öğrenciyi ya da listeyi kontrol etmez; bunlar `submitCheckin`'in işidir (§3.3).
- **Saat yoksa makbuz verilmez.** DS3231 pilini kaybetmiş ve saat NTP ya da panelden yeniden yazılmamışsa cihaz AP'yi açmaz, LED hata gösterir. Telefonun saati kullanılmaz, çünkü makbuzun saati telefondan bağımsız olmalıdır.
- **Tekrar:** aynı telefon aynı etkinlikte yeniden makbuz isteyebilir (cevap kaybolmuş olabilir). Cihaz yine verir; ikinci makbuz backend'de `already` alır.
- **Telefon başına tek öğrenci:** anahtar tek öğrenciye bağlıdır. Aynı telefonla başka öğrenci adına makbuz kullanılamaz; backend imzayı o öğrencinin anahtarlarıyla doğrular.
- **Listede yok** ve **geç kalma** kararlarını backend verir (§3.3, §4.1). Cihaz bunları bilmez.
- **Kapasite:** aynı anda en fazla ~10 telefon. Makbuzdan ~3 sn sonra telefon düşürülür. Makbuz almayan telefon bağlandıktan ~10 sn sonra düşürülür. Böylece tekrar gelen telefon yeniden makbuz alabilir, boşta bekleyen telefon da yer kaplamaz. Art arda iki kez boşta düşürülen telefon (ağı Ayarlar'da kayıtlı, uygulamasız) 1 dakika boyunca bağlanır bağlanmaz düşürülür. hello gönderen telefonun sayacı sıfırlanır. MAC adresi telefon bağlıyken, art arda düşürülenler için de en çok 2 dakika RAM'de durur, diske yazılmaz. *(2026-12-12: önceki kural, kaydı olan telefonu bağlanır bağlanmaz düşürüyordu. Faz 0'da bu yüzden ikinci deneme "Zaten kayıtlısın" yerine zaman aşımı aldı.)*

## 7. Teknik değerlendirme: riskler ve önlemler

| # | Risk | Etki | Önlem |
|---|---|---|---|
| R1 | **Eşzamanlı bağlantı sınırı.** SoftAP'nin üst sınırı IDF'e göre 10–15 istemci, pratikte kararlı çalışan ~8–10. | Kalabalık derste kuyruk oluşur. | Makbuzdan ~3 sn sonra telefon ağdan düşürülür (uygulama ağı genellikle daha önce kendisi bırakır, R3). Eşleşmiş telefonda hedef akış ~2–5 sn. 10 eşzamanlı bağlantıyla kuramsal sınır dakikada 100'ün üstünde. Gerçek değer **Faz 0'da ölçülecek.** DHCP kira süresi 1 dakikaya indirildi: varsayılan 120 dk ve 100 adreslik havuz kalabalık derste tükenir. **İlk ölçüm (2026-12-12):** ESP32-S3'te (240 MHz, mbedTLS) ECDSA P-256 doğrulaması ~242 ms, imza ~122 ms. HTTP sunucusu istekleri tek görevde işlediği için 10 telefon aynı anda gelirse sonuncusu ~2,4 sn beklerdi. **K17 ile doğrulama backend'e taşındı:** cihazın makbuz başına işi bir HMAC (<1 ms). Darboğaz artık telefonun ağa katılma süresi (R3). Cihaz sayısı sınıf kapasitesine ve dersin mevcuduna göre önerilir (§3.5). Uygulama dolu cihazda rastgele bekleyip yeniden dener. |
| R2 | **Telefonların arka plan trafiği.** Bağlanan telefonlar DNS ve HTTPS istekleri atabilir. | HTTP sunucusunun soketleri dolar. | Android'de ağ sadece uygulamaya açık olduğu için trafik azdır. 443 dinlenmez (anında RST), DNS cevaplanmaz. LRU ile soket boşaltma, kısa zaman aşımı, artırılmış lwIP soket sınırı. |
| R3 | **İşletim sistemi izinleri ve bağlanma davranışı.** Android'in onay penceresi, iOS'un katılma onayı ve yerel ağ izni sürüme ve üreticiye göre değişir. Sonraki sürümlerde API davranışı değişebilir. | Tek dokunuşluk akış uzar ya da bağlanılamaz. | Faz 0'da test matrisi: iOS ve Android'in güncel iki büyük sürümü, birkaç üretici. İzinler karşılamada önceden istenir. *Bağlanamadı* ekranı sorunu adıyla söyler. Bağlanma kodu platform kanalında tek yerde durur, her büyük sürümde matris tekrarlanır. **İlk uçtan uca deneme (2026-12-12, iPhone 17 Pro, release):** imzalı checkin alındı, toplam ~7,5 sn: ağa katılma 4,9 sn (sistemin katılma onayına dokunmak dahil), hello 2,3 sn, imza 24 ms, checkin 267 ms (cihazda doğrulama 243 ms). Ağ telefonda zaten kayıtlıyken katılma 1,1 sn, hello 53 ms sürmüştü. İkinci ölçümde (yeni kuralla) toplam ~7,6 sn: katılma 4,7 sn, hello 2,6 sn (3 deneme), imza 18 ms, checkin 263 ms. İlk hello hatası `EADDRNOTAVAIL` (errno 49): katılma bittiğinde telefonun WiFi arayüzünün henüz IP adresi yok. Yani hello gecikmesi yerel ağ izninden değil, iOS'un katılmadan sonra arayüzü hazırlamasından (DHCP) geliyor. Aynı telefonla ikinci deneme "Zaten kayıtlısın" cevabını aldı (~7,1 sn: katılma 4,4 sn, hello 2,3 sn / 2 deneme, imza 20 ms, checkin 286 ms). Bu denemede ilk hello 2 sn'lik bağlantı zaman aşımına takıldı, yani gecikmenin bir kısmı uygulamanın uzun bekleme süresinden. Cihazın log'una göre telefon IP'yi bağlandıktan ~0,26 sn sonra alıyor (23 bağlantıda ortalama 0,16 sn), ilk hello ise ~2,7 sn'de geliyor. IP'den sonraki ~2,4 sn iOS'un içinde. Uygulama cevabı alınca ağı kendisi bırakıyor (cevaptan 36 ms sonra, sebep 8); cihazın 3 sn'lik düşürmesine gerek kalmıyor. |
| R4 | **Uygulaması ya da telefonu olmayan öğrenci** (telefon bozuk, şarj bitmiş, uygulama yüklü değil). | Yoklama veremez. | Öğretim elemanı panelden gerekçeyle ekler (`source: "manual"`). Web yedeği şimdilik yok (K13). |
| R5 | **Telefonun ağa kendiliğinden tekrar bağlanması**, örneğin koridordan geçerken. | Boşuna bağlantı yuvası dolar. | Uygulama ağı kalıcı kaydetmez (Android specifier, iOS `joinOnce`), telefon kendiliğinden bağlanmaz. AP sadece etkinlik penceresinde açık. Makbuz almayan telefon ~10 sn sonra düşürülür. **Faz 0 bulgusu (2026-12-12):** ağı Ayarlar'dan elle eklemiş bir iPhone, düşürüldükten hemen sonra yeniden bağlanıyor ve ~10 sn'de bir döngüye giriyor. Yer neredeyse sürekli dolu kalıyor. Önlem: art arda iki kez boşta düşürülen telefon 1 dakika boyunca hemen düşürülür (§6). |
| R6 | **Arkadaşı yerine yoklama vermek.** Şimdilik öğrenci numarası doğrulanmadan kabul edilir (K1). Başkasının numarasını kendi telefonuna yazan, onun yerine yoklama verebilir. | Güvenilirlik zedelenir. | Ders projesi için bilinçli bir kabul. Görünürlük: panel *Yeni telefon* işaretini ve hesap değişimini (`accountChangedAt`) gösterir. **K18 ile yeni bir risk:** numara doğrulanmadığı için başkasının numarasını yazan, onu oturumdan atıp yerine geçebilir (son bağlanan kazanır). Atılan öğrenci tekrar bağlanınca diğerini atar; bu çekişme panelde hesap değişimi olarak görünür ve öğretmen *Öğretmene bildir* ya da panel üzerinden fark eder. Asıl çözüm numara doğrulamasıdır (v2). Telefona bağlı anahtar, aynı telefonla iki öğrenci adına kayıt verilmesini önler. Numara doğrulaması sonra eklenir (kademeler aşağıda). |
| R7 | **Saat kaybı.** ESP32'de pilli saat yok. Cihaz internete hiç çıkmayabilir (K17). | Makbuzun saati yanlış olur, geç kalma ve etkinlik penceresi yanlış hesaplanır. | DS3231 zorunlu. Saat NTP'den (internet varsa) ya da kurulumda panelden yazılır. Saat bilinmiyorsa cihaz makbuz vermez (§6). Panel cihazın saat sapmasını durum bildiriminden ya da USB bağlantısında gösterir. |
| R8 | **Okul ağı.** Web girişli kampüs ağı ESP32 için kullanılamaz. eduroam (WPA2-Enterprise/PEAP) destekleniyor ama sertifika ve kimlik ayarı gerekiyor. | K17'den sonra yoklamayı etkilemez. Yalnızca etkinliklerin kendiliğinden tazelenmesi, cihaz durumu ve OTA etkilenir. | Faz 0'da gerçek ağda denenecek. İnternet yoksa etkinlikler ve saat panelden USB ile yazılır. Gerekirse IoT ağı/VLAN istenir. |
| R9 | **AP ile STA aynı kanalı paylaşır.** STA ağ taraması yaparken kanal değişir. | Etkinlik sırasında telefonlar kopar. | Etkinlik açıkken STA tarama ve yeniden bağlanma kapalı. Mevcut bağlantı varsa yükleme yine yapılabilir. |
| R10 | **Veri kaybı** (makbuzun gönderilmemesi, güç kesintisi). | Yoklama panele ulaşmaz. | Makbuz telefonda kalıcı saklanır, internet gelince kendiliğinden gönderilir (48 sa, §3.3). Cihaz makbuz kaydını LittleFS'te tutar (yedek, §5); LittleFS güç kesintisine dayanıklıdır. |
| R11 | **Cihazın çalınması ya da cihaz anahtarının okunması.** | Anahtarı ele geçiren, istediği zaman o cihaz adına makbuz üretebilir. | Makbuz telefon imzası taşıdığı için yalnızca kendi (ya da imzasını aldığı) telefonu için işe yarar, başkası adına kullanılamaz. Cihaz panelden devre dışı bırakılır: `disabledAt`'ten sonraki makbuzlar reddedilir. *Anahtarı yenile* `K_cihaz`'ı değiştirir (`keyVersion`). Cihazda öğrenci verisi yok. Üretimde flash encryption ve şifreli NVS. |
| R12 | **`deviceSecrets`'ın backend'den sızması.** | Her cihaz adına makbuz üretilebilir. | Koleksiyon kurallarla istemcilere tamamen kapalı, yalnızca Functions okur. Makbuz yine telefon imzası ister, sızıntı başkası adına yoklama verdirmez. Gerekirse bütün cihazların anahtarı yenilenir. |
| R13 | **Veri konumu ve KVKK** (ertelendi, K11). Firebase'in Türkiye bölgesi yok. Kamu üniversiteleri yurt içinde barındırma isteyebilir. | Ticari satış engellenebilir. Ders projesi için engel değil. | Satıştan önce hukuki görüş. Yurt içi şartı çıkarsa arka uç taşınır. Cihaz ve uygulama protokolü aynı kalır, iş arka uçtadır. |
| R14 | **Elle girilen listeler ve ders kaydı değişimi.** Listeler şimdilik elle girilir (K15). Ders kayıtları dönem başında (ekle-bırak haftası) sık değişir. | Listeler eskir, yazım hatası olur. | Listede olmayan öğrencinin kaydı yine alınır, *Derse ekle* açığı kapatır. Yapıştırma ve CSV ile toplu giriş. OBS aktarımı sonraki aşamada (kurum başına uyarlayıcı). |
| R15 | **Makbuzun hiç gönderilmemesi** (telefon bozuldu, uygulama silindi, 48 saat internet bulunamadı). | Öğrenci derste olduğu halde *Gelmedi* görünür. | Uygulama bekleyen makbuzu gösterir ve süresi dolmadan uyarır. Cihazın makbuz kaydı (internete çıkıyorsa) panelde *makbuz alındı, gönderilmedi* olarak görünür; öğretim elemanı elle düzeltir. |
| R16 | **Uzaktan aktarma.** Sınıftaki biri cihazın nonce'unu internet üzerinden evdeki arkadaşının telefonuna iletir, imzayı geri getirir. | Arkadaşı sınıfta değilken yoklama verir. | Değiştirilmiş bir uygulama ister ve nonce ~30 sn geçerli. K17'den önce de vardı. v2'de anahtar kullanımı cihaz kilidi veya biyometriye bağlanır; panel aynı cihazdan art arda gelen makbuzları işaretleyebilir. |
| R17 | **Başkasının e-postasıyla açılmış hesap.** Uygulamada herkes herhangi bir e-postayla hesap açabilir; adres sonra davet edilirse rol hesabı açana geçebilirdi. | Yetkisiz kişi öğretmen ya da yönetici olur. | `inviteMember` kullanılmış ama e-postası doğrulanmamış hesabı silip boş açar; yeni hesaba yalnızca e-postaya giden bağlantıyla girilir. Öğrenci bağı yeni hesaba geçer. Bedeli: kendi hesabını doğrulamadan açmış kişi yeni şifre belirler; çıkarılıp yeniden davet edilen böyle bir öğretmen eski oturumlarını göremez. Bu önlemden önce eklenmiş üyelerde e-postası doğrulanmamış hesap olup olmadığına bir kez bakılmalı. Kalan açık: e-postanın sahibi, istemediği bir "e-postanı doğrula" bağlantısına davetten önce basarsa hesap doğrulanmış sayılır. Davetten önce istenmiş e-posta değiştirme bağlantısının silinen hesapla birlikte düştüğü canlıda bir kez denenmeli; emulator'de düşmüyor. |

**Sahte yoklamaya karşı kademeler:**
1. **v1:** WiFi menzili (TX gücü sınıfın büyüklüğüne göre düşürülür) + cihazın HMAC'li makbuzu + telefona bağlı, backend'de kayıtlı anahtar + backend'de imza doğrulama + tek kullanımlık nonce + öğrenci başına tek kayıt + listede olmayanların işaretlenmesi + hesap ve telefon sayısının panelde görünmesi. Öğrenci numarası doğrulanmaz (K1).
2. **v2:** Öğrenci numarası doğrulaması (okul e-postası alan adı ya da OBS). Öğrenci başına telefon sayısı sınırı (kurum ayarı). Anahtar kullanımında cihaz kilidi veya biyometri (Secure Enclave / Keystore erişim kuralı). Alışılmadık örüntülerin işaretlenmesi (R16).
3. **v3:** OLED'de dönen kod.

## 8. Güvenlik ve KVKK

> **Şimdilik ders projesi** (K11). KVKK ayrıntıları ve veri konumu ticari kullanımdan önce ele alınacak. Aşağıdaki maddeler o zaman için not, güvenlik maddeleri bugün de geçerli.

- **Rol dağılımı:** üniversite veri sorumlusu, burda veri işleyendir. Her kurumla veri işleme sözleşmesi yapılır.
- **Kişisel veriler:** öğrenci no, ad soyad, okul e-postası, bölüm, ders kayıtları (alttan, Erasmus gibi işaretlerle), yoklama kayıtları ve düzeltme izleri, eşleşmiş telefonların açık anahtarları, bağlı hesaplar. Ham MAC tutulmaz, yalnızca telefon bağlıyken (art arda düşürülenler için en çok 2 dakika) cihazın RAM'inde durur.
- Cihaz hiçbir öğrenci verisi taşımaz: liste, ad, numara ve `studentId` cihaza inmez (K17). Makbuz kaydında yalnızca telefon anahtarının kimliği (`phoneKeyId`) vardır. Çalınan cihazdan kişi listesi çıkmaz.
- Uygulamada girişten sonra ayrı bir *Aydınlatma* adımı vardır: ne tutulur, ne tutulmaz (konum, MAC adresi, rehber, fotoğraflar), ne zaman silinir ve veri sorumlusunun üniversite olduğu. Öğrenci okuduğunu işaretlemeden devam edemez; tam metne bağlantı verilir.
- **Mazeret ve sağlık verisi.** Sağlık verisi KVKK'da özel nitelikli kişisel veridir. burda tanı, rapor ya da belge saklamaz; mazeret gerekçesi yalnızca *Belgeli mazeret* der, belgenin kendisi üniversitenin kendi sürecinde kalır. Not alanının altında sağlık ayrıntısı yazılmaması uyarısı durur. Hukuki görüşte bu da sorulur (K11).
- **Veri konumu:** Firestore `europe-west3` (Frankfurt) bölgesindedir. Firebase'in Türkiye bölgesi yok (yazım tarihinde, doğrulanmalı). KVKK'nın 2024 değişikliğinden sonra yurt dışı aktarım yeterlilik kararı ya da standart sözleşme gibi güvencelere bağlı. Kamu üniversiteleri ayrıca yurt içinde barındırma isteyebilir. **Satıştan önce hukuki görüş alınır** (K11, R13).
- Saklama süresi kurum ayarıdır (ör. dönem sonu + 1 yıl). Panelden toplu silme yapılabilir.
- **Kurumlar birbirinden ayrıdır.** Her yol `institutions/{inst}` altındadır, kurallar tokendeki `inst` ile eşleşmeyi şart koşar. Kurallar emulator testleriyle doğrulanır, kurumlar arası erişim testi şarttır.
- **Gizli anahtarlar:** cihaz anahtarı (`K_cihaz`) cihazın NVS'inde ve backend'de istemcilere kapalı `deviceSecrets`'ta, telefon anahtarı Secure Enclave / Keystore'da. Panel cihaz anahtarını kurulumda yalnızca aktarır, saklamaz. Cihaz admin sayfası PIN ile korunur. WiFi şifreleri ve cihaz kimlik bilgileri NVS'te durur (üretimde şifreli NVS).
- Yerel ağda HTTPS yok. Kabul edilebilir, çünkü makbuz HMAC'li ve telefona bağlı, nonce tek kullanımlık, kişisel veri olarak yalnızca telefon anahtarı kimliği var ve trafik sınıfın içinde kalıyor. Makbuz backend'e HTTPS ile gider.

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
| **0 — Riskli kısmı kanıtla** | SoftAP + HTTP API, istemciyi düşürme. **Asgari Flutter uygulaması:** Android ve iOS'ta uygulama içinden cihaza bağlanıp kayıt bırakma. ESP32-S3'te ECDSA P-256 doğrulama süresi (ölçüldü: ~242 ms, K17'ye yol açtı). Okul ağına bağlanma denemesi. | İzin pencereleri, bağlanma süresi ve mobil verinin davranışı iOS ve Android'in güncel iki büyük sürümünde yazıldı. **10 veya daha fazla telefonla** eşzamanlılık ve telefon başına süre ölçüldü. R1, R2, R3 ve R8 için notlar yazıldı. |
| **1 — Çevrimdışı makbuz** | DS3231 saat, cihaz anahtarı (NVS), ders anahtarı türetme ve makbuz (`/api/token`, §3.3), dönemin etkinlikleri ve makbuz kaydı (LittleFS), etkinlik penceresi, §6 kuralları, admin sayfası, LED durumu. Uygulamada makbuz alma ve saklama. | İnternetsiz bir derste baştan sona makbuz veriliyor. Elektrik kesilip gelince saat, etkinlikler ve makbuz kaydı kaybolmuyor. |
| **2 — Firebase** | `burda-yoklama` projesinde Firestore, Auth (Google, e-posta/şifre) ve Blaze. Çok kurumlu şema, roller ve custom claim'ler, kurallar ve emulator testleri. Functions: `registerPhone`, `submitCheckin`, `provisionDevice`, `setClaims`, `claimStudentNo`, `planEvents`, `buildRoster`, `summarize`. Cihazda isteğe bağlı REST istemcisi: giriş, etkinlik indirme, makbuz kaydı ve durum. | Makbuzla gelen yoklama Firestore'da. Sahte etiketli, başka öğrenciye ait, süresi geçmiş, yanlış sınıftan ve devre dışı cihazdan gelen makbuzlar reddediliyor (emulator testleriyle). Tekrar göndermede kopya oluşmuyor. Kurallar yetkisiz ve kurumlar arası erişimi reddediyor. |
| **3 — Web paneli** | Giriş ve roller (admin, kurum ve bölüm yöneticisi, öğretmen, danışman), kurumlar, dersler ve öğrenci listeleri (elle, yapıştırma, CSV), haftalık programdan etkinlik üretme, telafi ve sınıf değişikliği, sınıflar ve cihaz önerisi, cihaz bilgileri (ağ adı, şifre) ve atama, canlı liste, Derse ekle, elle düzeltme, devam çizelgesi, öğrenci ve danışman görünümü, dışa aktarma, cihaz kurulumu (Web Serial: anahtar, saat, etkinlikler). | Öğretim elemanı dersini ve öğrenci listesini görüyor, dönemin etkinlikleri kendiliğinden oluşuyor, canlı yoklamayı izleyebiliyor. |
| **4 — Öğrenci uygulaması** | Google ya da e-posta ile giriş, öğrenci numarası, telefon eşleştirme (birden çok telefon), cihaz bilgilerini indirme, Bugün ve yoklama akışı (Bağlanıyor, Burda!, Listede yok, Bağlanamadı), bekleyen makbuzları gönderme, Derslerim, Devamım, Profil, TR/EN, bildirimler. App Store ve Google Play yayını. | Eşleşmiş telefon internetsiz bir sınıfta ~2–5 sn'de makbuz alıyor. Kaydın yolculuğu (telefonda, panelde) doğru görünüyor. |
| **5 — Sağlamlaştırma ve pilot** | OTA, OLED, amfi ölçeğinde yük testi, anahtar yenileme, kural güvenlik incelemesi, flash encryption. Bir derste pilot. | Bir ders bir dönem boyunca burda ile yoklama alıyor. |

**v1 kapsamı dışında:** öğrenci numarası doğrulaması (K1), OBS aktarımı (K15), KVKK metinleri ve sözleşmeler (K11), BLE, NFC veya yüz tanımayla yoklama, uygulamasız web yedeği (K13), kurum SSO'su (SAML/OIDC), cihazda plansız (etkinliksiz) oturum, OBS'ye yoklama geri yazma.

## 10. Açık kararlar

**Verilen kararlar (2026-12-08):**
- Şimdilik bir ders projesi olarak kullanılır. Yapı çok kurumludur, ileride üniversitelere satışa hazır kalır.
- Öğrenci tarafı Flutter uygulamasıdır, captive portal yok.
- Öğrenci grubu (*BM 3-A* gibi) diye bir kavram yok. Her dersin kodu, haftalık saati, sınıfı ve kendi öğrenci listesi vardır (şimdilik elle, ileride OBS ders kaydı). Öğrenci derse tek tek de eklenebilir.
- Arayüzde "sınıf" odadır (derslik). Etkinlik sınıfı dersten alır, tek oturum için değiştirilebilir.
- Listede olmayan öğrencinin kaydı alınır, işaretlenir, *Derse ekle* ile derse eklenebilir.
- Cihaz sayısı sınıf kapasitesine ve dersin mevcuduna göre önerilir, cihaz başına ~80 kişi.

**Verilen kararlar (2026-12-12):**
- Cihaz yoklamayı kaydetmez, varlık makbuzu verir. Yoklamayı backend, uygulamanın gönderdiği makbuzu doğrulayarak yazar (K17).
- Bir öğrencinin hesabı aynı anda tek telefonda açık olur; başka hesaptan bağlanılırsa önceki hesapların oturumu kapatılır (K18).

Ayrıntı: `PRODUCT.md`.

| # | Soru | Karar / öneri |
|---|---|---|
| K1 | Öğrenci kimliği nasıl kanıtlanır? | **Karar verildi:** kimlik telefona bağlıdır: telefonun açık anahtarı backend'de öğrenciye kayıtlıdır, makbuz bu anahtarın imzasını taşır (§3.3, K17). Bir öğrencinin tek etkin telefonu ve hesabı olur (K18). Şimdilik öğrencinin yazdığı numara doğrulanmadan kabul edilir. |
| K2 | Öğrenci listeleri nereden gelir? Liste dışı öğrenci kabul edilecek mi? | **Karar verildi:** her dersin kendi listesi vardır. Şimdilik panelden elle girilir (K15), ileride OBS'deki ders kaydından gelir (eklenen, bırakan, donduran). Liste dışı öğrenci her zaman kabul edilir ve işaretlenir. |
| K3 | Okulda ESP32'nin bağlanacağı ağ türü ne: WPA2-Personal, eduroam, web girişli? | Faz 0'da denenecek. K17'den sonra belirleyici değil: internet yoksa cihaz USB ile güncellenir. |
| K4 | Cihazda ekran (OLED) ve DS3231 olacak mı? | **DS3231 zorunlu** (K17: makbuzun saati cihazdan gelir). OLED isteğe bağlı: sayaç ve durum için yararlı. |
| K5 | Firmware: Arduino (PlatformIO) mu, ESP-IDF mi? | Arduino-ESP32 3.x / PlatformIO, gerektiğinde IDF API'leri. |
| K6 | Panel: Vue 3 uygun mu? Panel girişi nasıl olacak? | Vue 3. Giriş öğrencilerle aynı: Google ya da e-posta/şifre (Firebase Auth). |
| K7 | Bir cihaz bir sınıfa mı sabit, yoksa öğretim elemanı cihazı yanında mı taşıyacak? | **Karar verildi (2026-12-12):** öğretmen taşır. IT cihazları numaralar (etiket ve ağ adı `burda-007`). Öğretmen dersten önce bir cihaz alır, açar ve uygulamadan dersi ona yükler (*Cihaza yükle*, `deviceTicket`); oturum ile cihaz o an eşleşir. Kalabalık sınıfta iki cihaz yüklenir. |
| K8 | Ölçek: kaç sınıf ve cihaz, sınıf kapasiteleri, en kalabalık ders? | İlk kurumdan alınacak. Cihaz önerisi (§3.5) ve R1 ölçümü bu sayılarla yorumlanacak. |
| K9 | Yoklama ağı açık mı olsun, şifreli mi? | WPA2 şifreli. Şifre cihaz başına sabittir ve uygulamaya kurum verisiyle iner (K14), QR gerekmez. |
| K10 | Firebase planı: Spark mı, Blaze mı? | **Karar verildi:** Blaze + bütçe uyarısı. Proje `burda-yoklama` kuruldu ve Blaze'de (2026-12-08). Firestore `europe-west3`'te oluşturuldu, Auth'ta Google ve e-posta/şifre açıldı. Kalan: bütçe uyarısı. |
| K11 | Veri nerede duracak? KVKK açısından yurt dışında barındırma mümkün mü? | **Ertelendi:** şimdilik ders projesi. Ticari kullanımdan önce hukuki görüş alınır (R13). |
| K12 | Öğrenci uygulamaya nasıl giriş yapar? | **Karar verildi:** Google ile ya da e-posta/şifreyle, Firebase Auth. Kurum SSO'su (SAML/OIDC) sonra. |
| K13 | Uygulaması olmayan öğrenci için web yedeği olacak mı? | v1'de yok. Öğretim elemanı panelden gerekçeyle ekler. Talep gelirse pilottan sonra. |
| K14 | Uygulama hangi cihaza bağlanacağını nasıl bilir? | **Karar verildi:** uygulama cihaza WiFi ile bağlanır, BLE yok. Cihazların numarası, ağ adı ve şifresi backend'de (`network/current`). Derse kayıtlı öğrenci, öğretmenin o derse yüklediği cihazı `today`'den bilir; listede olmayan öğrenci etiketteki numarayı yazar. |
| K15 | Ders bilgileri ve listeler OBS'den mi gelecek? | **Karar verildi:** şimdilik panelden elle girilir (yapıştırma ve CSV dahil). OBS aktarımı sonraki aşamada. |
| K16 | Hangi roller olacak? | **Karar verildi:** admin (sistemin tamamı), kurum yöneticisi, bölüm yöneticisi, öğretmen, danışman. Bir kişinin birden çok rolü olabilir. Danışman, öğrencilerinin bütün derslerindeki devamı, telefonlarını ve hesaplarını görür, yoklama düzeltmez. Öğrenciye danışman panelden atanır. |
| K17 | Yoklamayı kim yazar: cihaz mı, backend mi? | **Karar verildi (2026-12-12):** backend. Cihaz, telefona bağlı ve HMAC'li bir varlık makbuzu verir; ders anahtarı cihaz anahtarından türetilir (`K_ders = HMAC(K_cihaz, eventId)`), anahtar cihazdan çıkmaz. Uygulama makbuzu Firebase Auth ile `submitCheckin`'e gönderir, backend doğrular ve yazar. Makbuz 48 saat geçerli. DS3231 zorunlu. Gerekçe: cihazda ECDSA doğrulaması ~242 ms (R1), okul ağı riski (R8), cihazda öğrenci verisi tutmamak. Bedel: öğrencinin 48 saat içinde internete çıkması gerekir (R15). |
| K18 | Bir öğrencinin aynı anda kaç telefonu ve hesabı olabilir? | **Karar verildi (2026-12-12):** birer tane. Yeni telefon eşleşince (`registerPhone`) öncekiler kaldırılır; numara yeni hesaba bağlanınca (`claimStudentNo`) önceki hesaplar ayrılır, claim'leri düşer ve belirteçleri iptal edilir. Belirteç iptali bir saatlik ID belirtecini hemen geçersiz kılmadığı için `submitCheckin`, `registerPhone` ve `removePhone` çağıranın öğrencinin güncel hesabı olduğunu ayrıca kontrol eder (`account`). Eski telefondaki uygulama reddi görünce oturumu kapatır. Bedel: numara doğrulanmadığı için (K1) başkasının numarasını yazan onu atabilir (R6). |
