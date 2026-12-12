# Product

<!-- impeccable:product-schema 1 -->

## Platform

web

> Panel `web`. Öğrenci uygulaması ayrı bir yüzey: Flutter ile iOS + Android, iki işletim sisteminde tek tasarım dili.

## Stack

- Tasarım prototipi: tek sayfa statik HTML/CSS, `design/` altında (kullanıcının isteği).
- Web paneli: Vue 3 + Vite + Firebase önerildi. Kesin karar PROJE.md K6'da açık.
- Öğrenci uygulaması: Flutter, iOS ve Android (kullanıcı kararı, 2026-12-08).
- Cihaz: ESP32-S3 N16R8 firmware, Firebase (Auth, Firestore, Functions, Hosting). Firebase projesi `burda-yoklama`, Blaze planı (kullanıcı kararı, 2026-12-08). Ayrıntı: PROJE.md.

## Users

- **Öğretmen (öğretim elemanı)** (Kütahya Dumlupınar Üniversitesi): kendi derslerinin yoklamasını alır. Dersinin öğrenci listesini görür, derse tek tek öğrenci ekleyebilir, telafi oturumu açabilir. Paneli ders sırasında ve hemen sonrasında açar. Sorusu: şu an kaç kişi var, kim yok.
- **Danışman:** danışmanı olduğu öğrencilerin bütün derslerindeki devamını, telefonlarını ve hesaplarını görür. Yoklama düzeltmez. Aynı kişi hem öğretmen hem danışman olabilir.
- **Kurum yöneticisi** (üniversite düzeyi): kurumu, bölümleri, sınıfları (derslikleri) ve cihazları yönetir. Cihazların ağ bilgilerini ayarlar. Dersleri ve öğrenci listelerini şimdilik elle girer, ileride OBS'den (öğrenci bilgi sistemi) aktarır.
- **Bölüm yöneticisi** (varsayım): bölümün derslerini, öğrenci listelerini ve etkinliklerini yönetir. Derse saat ve sınıf atar, öğrenci ekler.
- **Admin:** sistemin tamamını yönetir, kurum açar, kurum yöneticisi atar.
- **Öğrenci**: Google ya da e-postayla giriş yapar, öğrenci numarasını bir kez yazar. Derse girerken telefonundaki burda uygulamasıyla yoklama verir. Birden fazla telefonu eşleştirebilir. Kendi devam durumunu görür.

## Product Purpose

Sınıftaki ESP32 cihazı (burda), ders saatinde kendi WiFi ağını açar. Öğrencinin telefonu bu ağa birkaç saniyeliğine bağlanır, cihazdan o derse ait, telefona bağlı bir makbuz alır ve ayrılır. Uygulama makbuzu internet üzerinden gönderir, backend doğrulayıp yoklamayı yazar ve panel canlı gösterir (PROJE.md K17, 2026-12-12).

Başarı ölçütü: elden ele dolaşan imza kâğıdının ve elle saymanın yerini almak. 200 kişilik amfide bile yoklama birkaç dakikada bitmeli.

burda öncelikle üniversitelere satılmak üzere tasarlanır (kullanıcı kararı, 2026-12-08). **Şimdilik bir ders projesi olarak kullanılacak**; KVKK ve ticari konular sonraya kaldı (kullanıcı kararı, 2026-12-08). Her üniversite ayrı bir kurum olarak açılır. Kurumun kendi bölümleri, dersleri, sınıfları (derslikleri), cihazları ve kullanıcıları olur.

## Domain Model

- **Kurum:** müşteri üniversite. Panelde kurum adı görünür, kimlik burda'nındır.
- **Sınıf:** dersin yapıldığı oda, ör. "B204", "Amfi 1". Kapasitesi ve cihazları vardır, cihaz sınıfa bağlıdır. Arayüzde oda için "sınıf" denir, "derslik" eş anlamlıdır. Öğrenci grubu ("BM 3-A" gibi) diye bir kavram yok (kullanıcı kararı, 2026-12-08).
- **Ders:** kodu ve adıyla görünür, ör. "BM305 Nesnelerin İnterneti". Öğretim elemanı, dönemi, haftalık saati ve sınıfı vardır.
- **Dersin öğrencileri:** her dersin kendi listesi vardır. Şimdilik panelden elle girilir, ileride OBS'deki ders kaydından gelecek (eklenen, bırakan, donduran). Aynı bölümün aynı yılındaki öğrenciler bile farklı dersler alır. Öğrenci derse tek tek de eklenebilir. Alttan, Erasmus gibi işaretler ve öğrencinin bölümü ders kaydının üzerindedir.
- **Etkinlik:** dersin bir oturumu: "Nesnelerin İnterneti · 2026-12-08". Dersin haftalık programından üretilir, sınıfını dersten alır. Tek oturum için (ör. telafi) sınıfı değişebilir. Katılımcıları dersin öğrenci listesidir.
- **Listede olmayan öğrenci:** yoklama verirse kayıt tutulur ve "listede yok" olarak işaretlenir. Öğretim elemanı onu "Derse ekle" ile dersin listesine ekleyebilir.

## Positioning

Yoklamanın kanıtı sınıfta olmaktır: telefon, sınıftaki cihazın WiFi menzilinde olmak zorundadır. Ekrana yansıtılan bir QR kodunun fotoğrafı paylaşılarak sınıf dışından yoklama verilemez: makbuz telefona bağlıdır, başkasına aktarılınca işe yaramaz. Yoklama anında internet gerekmez; makbuz telefonda bekler, internet gelince gönderilir.

## Operating Context

- Yoğunluk anı: ders başlamadan önceki ~10 dakika ve dersin ilk dakikaları. Amfide aynı anda yüzlerce öğrenci olabilir.
- Cihazın internete çıkması gerekmez. Makbuz telefonda bekleyebilir (en çok 48 saat). Uygulama ve panel, kaydın nerede olduğunu (telefonda, panelde) dürüstçe göstermeli.
- Etkinlik adı biçimi: "Nesnelerin İnterneti · 2026-12-08". Saat dilimi Europe/Istanbul. Sınıf (derslik) kodları "B204" gibi, ders kodları "BM305" gibi.
- Panel çoğunlukla kürsüdeki dizüstünden açılır. Öğretmen ders sırasında telefonundan da bakabilir.
- Uygulama kapıda, ayakta, tek elle ve kalabalıkta kullanılır.

## Capabilities and Constraints

- Teknik tasarımın tamamı: `PROJE.md`.
- Cihazın ağına aynı anda ~8–10 telefon bağlanabilir. Bu yüzden telefon bağlanır, makbuzunu alır ve ayrılır. Makbuz almadan bekleyen telefon ağdan düşürülür.
- Daha önce eşleşmiş telefon birkaç saniyede yoklama verir (hızlı yol).
- Panel rolleri: admin (sistemin tamamı), kurum yöneticisi, bölüm yöneticisi, öğretmen, danışman. Teknik karşılıkları `admin`, `inst_admin`, `dept_admin`, `instructor`, `advisor`. Bir kişinin birden çok rolü olabilir (PROJE.md §3.5, §4).
- Öğrenci kimliği telefona bağlıdır, bir öğrencinin birden fazla telefonu olabilir. Şimdilik öğrencinin yazdığı numara doğrulanmadan kabul edilir (PROJE.md K1).
- Uygulama cihaza WiFi ile bağlanır. Cihazların sınıfı, ağ adı ve şifresi panelden ayarlanır, uygulamada kayıtlıdır (PROJE.md K14).
- Bir cihaz ~80 kişiye kadar önerilir. Gereken cihaz sayısı sınıfın kapasitesinden ve dersin öğrenci sayısından hesaplanır (ör. Amfi 1'de 142 öğrencili BM101 için 2 cihaz). Ayrıntı: PROJE.md §3.5.
- Panelin açılış ekranı: bugünkü dersler ve açık olan dersin canlı yoklaması (kullanıcı kararı).
- KVKK: şimdilik ders projesi olduğu için ertelendi (PROJE.md K11). Yine de sınıftaki cihaz hiçbir öğrenci verisi görmez: liste, ad ve numara cihaza inmez.
- Dil: Türkçe birincil. Öğrenci uygulamasında İngilizce de var (uluslararası öğrenciler).
- Uygulamanın cihaza bağlanması ve yoklama protokolü: PROJE.md §3.3. Captive portal yok.
- Kararlar ve kalan açık konular: PROJE.md §10. Onay bekleyen öneriler: okul ağı türü (K3), OLED (K4), firmware çatısı (K5), panel çatısı (K6), cihazın sınıfa sabit olması (K7), ölçek (K8), ağ şifresi (K9), uygulamasız web yedeği (K13).

## Brand Commitments

- Ad: **burda**, küçük harfle (konuşma dilindeki "burada").
- Kurum kimliği bağlayıcı değil. burda kendi görsel kimliğiyle tasarlanır (kullanıcı kararı).

## Evidence on Hand

- Gerçek öğrenci, ders, sınıf veya kullanım verisi yok. Tasarımdaki bütün isimler, numaralar ve sayılar sentetik ve öyle etiketlenmeli.
- Logo ya da hazır görsel yok.

## Product Principles

1. **Derste olmak yeter.** Öğrenciden istenen adım en aza iner.
2. **Durum her zaman dürüst.** Kaydın nerede olduğu (telefonda, panelde) her an belli.
3. **Öğretmenin dikkati derste kalır.** Panel tek bakışta "kaç kişi var, kim yok" der.
4. **Kişisel veri en az düzeyde tutulur.**
