# Product

<!-- impeccable:product-schema 1 -->

## Platform

web

> Panel `web`. Öğrenci uygulaması ayrı bir yüzey: Flutter ile iOS + Android, iki işletim sisteminde tek tasarım dili.

## Stack

- Tasarım prototipi: tek sayfa statik HTML/CSS, `design/` altında (kullanıcının isteği).
- Web paneli: Vue 3 + Vite + Firebase önerildi. Kesin karar PROJE.md K6'da açık.
- Öğrenci uygulaması: Flutter, iOS ve Android (kullanıcı kararı, 2026-12-08).
- Cihaz: ESP32-S3 N16R8 firmware, Firebase (Auth, Firestore, Hosting). Ayrıntı: PROJE.md.

## Users

- **Öğretim elemanı** (Kütahya Dumlupınar Üniversitesi): kendi derslerinin yoklamasını alır. Paneli ders sırasında ve hemen sonrasında açar. Sorusu: şu an kaç kişi var, kim yok.
- **Yönetici** (bölüm/fakülte düzeyi — varsayım): dersleri, etkinlikleri, cihazları ve kullanıcıları yönetir. Etkinlik oluşturur ve cihaza atar.
- **Öğrenci**: derse girerken telefonundaki burda uygulamasıyla yoklama verir. Kendi devam durumunu görür.

## Product Purpose

Sınıftaki ESP32 cihazı (burda), ders saatinde kendi WiFi ağını açar. Öğrencinin telefonu bu ağa birkaç saniyeliğine bağlanır, yoklamasını bırakır ve ayrılır. Kayıt cihazda saklanır, cihaz internete çıktığında Firebase'e gider ve panel canlı gösterir.

Başarı ölçütü: elden ele dolaşan imza kâğıdının ve elle saymanın yerini almak. 200 kişilik amfide bile yoklama birkaç dakikada bitmeli.

## Positioning

Yoklamanın kanıtı sınıfta olmaktır: telefon, sınıftaki cihazın WiFi menzilinde olmak zorundadır. Ekrana yansıtılan bir QR kodunun fotoğrafı paylaşılarak sınıf dışından yoklama verilemez. Yoklama almak için internet de gerekmez.

## Operating Context

- Yoğunluk anı: ders başlamadan önceki ~10 dakika ve dersin ilk dakikaları. Amfide aynı anda yüzlerce öğrenci olabilir.
- Cihaz her zaman internete bağlı değil. Kayıtlar cihazda bekleyebilir. Panel ve uygulama, kaydın nerede olduğunu (telefonda, cihazda, bulutta) dürüstçe göstermeli.
- Etkinlik adı biçimi: "Nesnelerin İnterneti · 2026-12-08". Saat dilimi Europe/Istanbul. Sınıf kodları "B204" gibi.
- Panel çoğunlukla kürsüdeki dizüstünden açılır. Öğretmen ders sırasında telefonundan da bakabilir.
- Uygulama kapıda, ayakta, tek elle ve kalabalıkta kullanılır.

## Capabilities and Constraints

- Teknik tasarımın tamamı: `PROJE.md`.
- Cihazın ağına aynı anda ~8–10 telefon bağlanabilir. Bu yüzden telefon bağlanır, kaydı bırakır ve ağdan düşürülür. O derste tekrar bağlanamaz.
- Daha önce eşleşmiş telefon birkaç saniyede yoklama verir (hızlı yol).
- Panel rolleri: `admin`, `teacher`.
- Panelin açılış ekranı: bugünkü dersler ve açık olan dersin canlı yoklaması (kullanıcı kararı).
- KVKK: öğrenci no, ad soyad ve cihaz kimliği kişisel veri. Rıza alınır, cihaz tarafında ad maskelenir.
- Dil: Türkçe birincil. Öğrenci uygulamasında İngilizce de var (uluslararası öğrenciler).
- Açık kararlar: öğrencinin uygulamada kimliğini nasıl doğrulayacağı (ör. okul e-postası). PROJE.md'deki captive portal bölümünün Flutter kararına göre güncellenmesi.

## Brand Commitments

- Ad: **burda**, küçük harfle (konuşma dilindeki "burada").
- Kurum kimliği bağlayıcı değil. burda kendi görsel kimliğiyle tasarlanır (kullanıcı kararı).

## Evidence on Hand

- Gerçek öğrenci, ders, sınıf veya kullanım verisi yok. Tasarımdaki bütün isimler, numaralar ve sayılar sentetik ve öyle etiketlenmeli.
- Logo ya da hazır görsel yok.

## Product Principles

1. **Sınıfta olmak yeter.** Öğrenciden istenen adım en aza iner.
2. **Durum her zaman dürüst.** Kaydın nerede olduğu (telefonda, cihazda, bulutta) her an belli.
3. **Öğretmenin dikkati derste kalır.** Panel tek bakışta "kaç kişi var, kim yok" der.
4. **Kişisel veri en az düzeyde tutulur.**
