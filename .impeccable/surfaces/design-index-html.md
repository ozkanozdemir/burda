---
version: 1
slug: "design-index-html"
primary_target: "design/index.html"
related_targets: []
---

# Surface: design/index.html — burda arayüz tasarımı (tek sayfa)

## Scope
Tek sayfalık tasarım sunumu: öğrenci mobil uygulaması (Flutter, iOS + Android) ekranları ve öğretmen/yönetici web paneli ekranları, altta küçük bir bileşen sayfası. Mod: Operate (iki yüzey de görev odaklı). Tüm veri sentetik.

## Audience, job, constraints
- Öğrenci: kapıda tek elle, tek dokunuşla yoklama verir, kaydın nerede olduğunu görür (telefonda / cihazda / bulutta).
- Öğretim elemanı: kürsüde dizüstü, tek bakışta "kaç kişi var, kim yok".
- Yönetici: etkinlik oluşturur, cihazları izler.
- Kısıtlar: Türkçe birincil; KVKK (maskeli numara); cihazda bekleyen kayıt dürüstçe gösterilir.

## Direction contract
THESIS: Kullanıcının verdiği referansların modern ürün dili: yumuşak açık zemin, büyük yarıçaplı beyaz kartlar, tek canlı marka mavisi, iri rakamlar, yüzen hap gezinme, yer yer koyu kahraman kart. Reddettiği: kavramsal metafor kostümleri (tabela, form, çini, donanım) ve gri SaaS tablosu.
OWN-WORLD: Zemin #EEF2F7, uygulamada buz mavisinden beyaza geçiş; kart #FFFFFF r28; marka #2466F5 / koyu #1A4FDB / açık #E8F0FF; koyu kart #0F1729; burda yeşil #22C55E, cihazda amber #F59E0B çapraz çizgili, gelmedi kırmızı #B91C1C; Manrope; logo "burda" Caveat 700 (kullanıcı sabitledi).
STORY: Öğrenci tek dokunuşla yoklama verir, "Burda!" görür ve kaydın yolculuğunu izler. Öğretmen canlı kartta sayının büyüdüğünü, gelmeyenlerin eridiğini görür.
FIRST VIEWPORT: Panel: solda beyaz kenar çubuğu (Caveat logo), üstte selam ve arama; solda koyu canlı kart "B204 · 47/62" ve yığılmış durum çubuğu; sağda Burda / Cihazda (çizgili) / Gelmedi karoları; altta canlı akış ve gelmeyenler. Uygulama: avatar + selam, gün şeridi, mavi kahraman kartta "Yoklama ver", istatistik karoları, yüzen hap gezinme.
SIGNATURE INTERACTION: "Yoklama ver" alttan sayfa açar: bağlanıyor (dalga) → cihazda (çizgili amber) → "Burda!" (Caveat, tik çizimi). Panelde gelen öğrenci akışa düşer, sayaç ve çubuk büyür. Yay hareketi, tek orkestrasyon.
FORM: Kullanıcının sabitlediği referans dünyası (üç zar turundan sonra kullanıcı kendi referanslarını verdi; standart yol, referans çıtasıyla). Zar anahtarı e5deaf8a.
FINISH: unreviewed and undocumented is unfinished; this build ends with the finish review, the verdict, DESIGN.md, and every shipping raster carrying its provenance

## Unresolved
- Öğrencinin kimlik doğrulama yöntemi (okul e-postası varsayıldı).
- Flutter'da platforma özgü cam/Expressive kullanılmayacak; tek ortak tasarım dili.
