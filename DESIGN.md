---
name: burda
description: Sınıftaki cihaza birkaç saniye bağlanarak yoklama; öğrenci uygulaması ve canlı web paneli.
colors:
  bg: "#EEF2F7"
  card: "#FFFFFF"
  ink: "#0F1729"
  ink-2: "#3A4557"
  muted: "#566173"
  line: "#E3E8F0"
  line-2: "#D3DBE6"
  ctl: "#7C8698"
  soft: "#F4F7FB"
  brand: "#2466F5"
  brand-d: "#1A4FDB"
  brand-s: "#E8F0FF"
  ok: "#22C55E"
  ok-ink: "#166534"
  ok-s: "#E4F7EC"
  warn: "#F59E0B"
  warn-ink: "#9A4A07"
  warn-s: "#FEF3DC"
  ok-fill: "#16A34A"
  warn-fill: "#D97706"
  bad: "#B91C1C"
  bad-s: "#FCEBEB"
  dark-muted: "#B4BFD0"
  dark-line: "#26324B"
  dark-ok: "#86EFAC"
typography:
  display:
    fontFamily: "Manrope, ui-sans-serif, system-ui, sans-serif"
    fontSize: "104px"
    fontWeight: 800
    lineHeight: 0.85
    letterSpacing: "-0.055em"
    fontFeature: "tnum"
  numeral-lg:
    fontFamily: "Manrope, ui-sans-serif, system-ui, sans-serif"
    fontSize: "64px"
    fontWeight: 800
    lineHeight: 0.95
    letterSpacing: "-0.05em"
    fontFeature: "tnum"
  numeral:
    fontFamily: "Manrope, ui-sans-serif, system-ui, sans-serif"
    fontSize: "44px"
    fontWeight: 800
    lineHeight: 1
    letterSpacing: "-0.045em"
    fontFeature: "tnum"
  headline:
    fontFamily: "Manrope, ui-sans-serif, system-ui, sans-serif"
    fontSize: "28px"
    fontWeight: 800
    lineHeight: 1.1
    letterSpacing: "-0.035em"
  headline-sm:
    fontFamily: "Manrope, ui-sans-serif, system-ui, sans-serif"
    fontSize: "22px"
    fontWeight: 800
    lineHeight: 1.2
    letterSpacing: "-0.025em"
  title:
    fontFamily: "Manrope, ui-sans-serif, system-ui, sans-serif"
    fontSize: "17px"
    fontWeight: 800
    lineHeight: 1.3
    letterSpacing: "-0.015em"
  body:
    fontFamily: "Manrope, ui-sans-serif, system-ui, sans-serif"
    fontSize: "16px"
    fontWeight: 400
    lineHeight: 1.5
  body-sm:
    fontFamily: "Manrope, ui-sans-serif, system-ui, sans-serif"
    fontSize: "14px"
    fontWeight: 600
    lineHeight: 1.5
  button:
    fontFamily: "Manrope, ui-sans-serif, system-ui, sans-serif"
    fontSize: "15.5px"
    fontWeight: 800
    letterSpacing: "-0.01em"
  label:
    fontFamily: "Manrope, ui-sans-serif, system-ui, sans-serif"
    fontSize: "12.5px"
    fontWeight: 700
    lineHeight: 1.4
  caption:
    fontFamily: "Manrope, ui-sans-serif, system-ui, sans-serif"
    fontSize: "13px"
    fontWeight: 600
    lineHeight: 1.5
  wordmark:
    fontFamily: "Caveat, cursive"
    fontSize: "40px"
    fontWeight: 700
    lineHeight: 1
    letterSpacing: "0"
  moment:
    fontFamily: "Caveat, cursive"
    fontSize: "72px"
    fontWeight: 700
    lineHeight: 0.9
rounded:
  pill: "999px"
  sheet: "38px"
  feature: "30px"
  card: "28px"
  card-app: "26px"
  tile: "24px"
  item: "20px"
  row: "18px"
  field: "16px"
  inner: "14px"
  cell: "9px"
  tag: "6px"
spacing:
  list: "8px"
  tile-gap: "10px"
  grid-sm: "12px"
  grid: "16px"
  gutter-app: "18px"
  card: "22px"
  panel: "28px"
  section: "56px"
components:
  button-blue:
    backgroundColor: "{colors.brand}"
    textColor: "{colors.card}"
    typography: "{typography.button}"
    rounded: "{rounded.pill}"
    height: "52px"
    padding: "0 22px"
  button-blue-hover:
    backgroundColor: "{colors.brand-d}"
  button-dark:
    backgroundColor: "{colors.ink}"
    textColor: "{colors.card}"
    typography: "{typography.button}"
    rounded: "{rounded.pill}"
    height: "52px"
    padding: "0 22px"
  button-dark-hover:
    backgroundColor: "#1E293F"
  button-ghost:
    backgroundColor: "{colors.card}"
    textColor: "{colors.ink}"
    typography: "{typography.button}"
    rounded: "{rounded.pill}"
    height: "52px"
    padding: "0 22px"
  button-sm:
    height: "40px"
    padding: "0 16px"
  button-disabled:
    backgroundColor: "{colors.line}"
    textColor: "{colors.muted}"
  button-hero-cta:
    backgroundColor: "{colors.card}"
    textColor: "{colors.brand-d}"
    rounded: "{rounded.pill}"
    height: "64px"
    padding: "7px 7px 7px 26px"
  input:
    backgroundColor: "{colors.soft}"
    textColor: "{colors.ink}"
    rounded: "{rounded.field}"
    height: "50px"
    padding: "6px 16px"
  input-focus:
    backgroundColor: "{colors.card}"
  chip:
    backgroundColor: "{colors.soft}"
    textColor: "{colors.ink-2}"
    typography: "{typography.label}"
    rounded: "{rounded.pill}"
    height: "28px"
    padding: "0 11px"
  chip-ok:
    backgroundColor: "{colors.ok-s}"
    textColor: "{colors.ok-ink}"
  chip-wait:
    textColor: "{colors.ink}"
  chip-bad:
    backgroundColor: "{colors.bad-s}"
    textColor: "{colors.bad}"
  chip-late:
    backgroundColor: "{colors.warn-s}"
    textColor: "{colors.warn-ink}"
  chip-blue:
    backgroundColor: "{colors.brand-s}"
    textColor: "{colors.brand-d}"
  card:
    backgroundColor: "{colors.card}"
    rounded: "{rounded.card}"
    padding: "22px"
  card-dark:
    backgroundColor: "{colors.ink}"
    textColor: "{colors.card}"
    rounded: "{rounded.feature}"
    padding: "26px 28px 24px"
  hero:
    backgroundColor: "{colors.brand}"
    textColor: "{colors.card}"
    rounded: "{rounded.feature}"
    padding: "18px 18px 16px"
  tile:
    backgroundColor: "{colors.card}"
    rounded: "{rounded.tile}"
    padding: "14px"
  stat-tile:
    backgroundColor: "{colors.card}"
    rounded: "{rounded.tile}"
    padding: "16px 18px"
  nav-pill:
    backgroundColor: "{colors.ink}"
    textColor: "#AEB9CB"
    rounded: "{rounded.pill}"
    height: "66px"
    padding: "0 9px"
  nav-pill-active:
    backgroundColor: "{colors.brand}"
    textColor: "{colors.card}"
    rounded: "{rounded.pill}"
    height: "48px"
    padding: "0 18px 0 15px"
  segmented:
    backgroundColor: "{colors.card}"
    rounded: "{rounded.pill}"
    padding: "4px"
  segmented-active:
    backgroundColor: "{colors.ink}"
    textColor: "{colors.card}"
    rounded: "{rounded.pill}"
    height: "38px"
    padding: "0 14px"
  side-nav-item:
    textColor: "{colors.ink-2}"
    rounded: "{rounded.inner}"
    height: "46px"
    padding: "0 12px"
  side-nav-item-active:
    backgroundColor: "{colors.brand-s}"
    textColor: "{colors.brand-d}"
  sheet:
    backgroundColor: "{colors.card}"
    rounded: "{rounded.sheet}"
    padding: "10px 22px 22px"
  toggle:
    backgroundColor: "{colors.ctl}"
    rounded: "{rounded.pill}"
    width: "46px"
    height: "28px"
  toggle-on:
    backgroundColor: "{colors.brand}"
  checkbox:
    backgroundColor: "{colors.card}"
    rounded: "8px"
    size: "24px"
  checkbox-on:
    backgroundColor: "{colors.brand}"
    textColor: "{colors.card}"
  course-code:
    backgroundColor: "{colors.brand-s}"
    textColor: "{colors.brand-d}"
    rounded: "15px"
    height: "46px"
  calendar-event:
    backgroundColor: "{colors.soft}"
    textColor: "{colors.ink-2}"
    rounded: "16px"
    padding: "9px 11px"
  calendar-event-live:
    backgroundColor: "{colors.brand}"
    textColor: "{colors.card}"
  notification:
    backgroundColor: "{colors.card}"
    rounded: "{rounded.item}"
    padding: "12px 14px 12px 12px"
  wordmark-mark:
    textColor: "{colors.bad}"
  option-row:
    backgroundColor: "{colors.card}"
    rounded: "{rounded.row}"
    padding: "11px 14px"
  login-card:
    backgroundColor: "{colors.card}"
    rounded: "{rounded.card}"
    padding: "30px 28px 26px"
  danger-pill:
    backgroundColor: "{colors.bad-s}"
    textColor: "{colors.bad}"
    rounded: "{rounded.pill}"
---

# Design System: burda

## Overview

**Creative North Star: "Dürüst Sayaç"**

burda'nın arayüzü bir sayaçtır ve sayacın tek işi doğruyu söylemektir: kaç kişi geldi, kim yok, kayıt şu an nerede. Zemin yumuşak bir buz mavisi. Üstünde büyük yarıçaplı beyaz kartlar, tek bir canlı marka mavisi ve iri, sıkı, tablo hizalı rakamlar duruyor. Yer yer koyu mürekkep bir kart dikkati tek bir sayıya toplar. Dil, kullanıcının sabitlediği referansların modern ürün dilidir: dokunsal, cömert boşluklu, gösterişsiz.

İki yüzey aynı dünyayı paylaşır. Uygulama kapıda, ayakta, tek elle kullanılır: bir kahraman kart, tek bir "burda!" hapı, yüzen hap gezinme. Panel kürsüdeki dizüstünde tek bakışta okunur: beyaz kenar çubuğu, koyu canlı kart, öğretmenden beklenen işler, son gelenler. Yoğunluk uygulamada seyrek, panelde orta. Durumun kelimeleri (Burda, Yolda, Geç, Gelmedi, Mazeretli, Listede yok) iki yüzeyde de aynı renk ve dokuyla görünür.

**Kaynak.** Uygulama ekranlarının geçerli hâli Flutter uygulamasıdır (`app/lib/`, ortak parçalar `app/lib/ui/`); her ekran hâlinin çizimi `SHOTS=<klasör> fvm flutter test test/ekran` ile alınır. `design/index.html` içindeki telefon ekranları ilk tasarımdır, ayrıntıda uygulamadan geridedir. Panel ekranlarının geçerli hâli `panel/`'dir: renkler, kabuk ve ortak sınıflar `panel/src/design.css`'te, ortak parçalar `panel/src/components/`'te, ekrana özgü stiller ekranın kendi dosyasındadır. Yoklama kuralları ve sözleri `panel/src/attendance.js`'tedir ve uygulamadaki `app/lib/staff/data.dart` ile aynıdır; biri değişince öteki de değişir. `design/index.html`'deki panel ekranları da ilk tasarımdır.

**Alan dili.** Yoklama derse göre alınır. Her dersin bir kodu (BM305), bir adı (Nesnelerin İnterneti), bir öğretmeni, bir sınıfı ve kendi öğrenci listesi vardır. Liste şimdilik panelden elle girilir (yapıştırma ya da CSV), OBS aktarımı sonraki aşamadadır. İki dersin listesi aynı değildir: alttan alan, başka bölümden gelen ve Erasmus öğrencisi listede etiketle görünür. **Sınıf her yerde derslik demektir** (B204, A201, Amfi 1, Lab-3); öğrenci grubu anlamında kullanılmaz. Cihaz sınıfa kurulur, ders sınıfta işlenir. Arayüzde ders hep kodu ve adıyla birlikte yazılır, sınıf hep koduyla.

Hareket süs değil, tek bir orkestrasyondur: alttan yükselen yoklama sayfası, "Burda!" anı, panele düşen öğrenci, yuvarlanan rakam. Kullanıcının reddettiği iki yön bu sistemin dışındadır: kavramsal metafor kostümleri (tabela, imza kâğıdı, çini, donanım paneli taklidi) ve gri SaaS tablosu.

**Key Characteristics:**
- Buz mavisi zemin üstünde kenarsız beyaz kartlar, 24–30px yarıçap, ince ortam gölgesi.
- Tek marka mavisi eylem, seçim ve "şimdi" içindir; durum renkleri yalnızca yoklama durumunu taşır.
- Yolda olan kayıt (makbuz alındı, telefondan henüz gelmedi) her zaman amber çapraz çizgiyle görünür.
- Rakamlar iri, 800 ağırlıkta, negatif harf aralıklı ve tablo hizalı.
- Caveat el yazısı yalnızca "burda" adında ve "Burda!" anında. Ad her yerde kırmızı bir ünlemle biter: burda!
- Bütün ikon ve illüstrasyonlar satır içi SVG; raster görsel yok.
- Türkçe önce: büyük harf dönüşümü yok, tarih ve saat tr-TR biçiminde, öğrenci numarası maskeli.

## Colors

Soğuk, açık bir zemin; tek doygun mavi; trafik ışığı gibi okunan üç durum rengi. Her durum renginin bir yumuşak zemini (`-s`) ve açık zeminde okunur bir mürekkebi (`-ink`) var.

### Primary
- **Marka Mavisi** (`brand`, #2466F5): birincil düğme, uygulamadaki kahraman kart, etkin gezinme hapı, seçili cihaz ve hafta günü, odak halkası, imleç. Beyaz yazıyla 4.89:1.
- **Derin Mavi** (`brand-d`, #1A4FDB): marka mavisinin üzerine gelme hâli, buz mavisi zemindeki yazı (mavi çip, etkin kenar çubuğu öğesi, ders saati rozeti), bağlantılar, kahraman CTA yazısı.
- **Buz Mavisi Yüzey** (`brand-s`, #E8F0FF): seçili ve etkin öğenin zemini, ders ve sınıf kodu kutusu, avatar tonu, panel akışına yeni düşen satırın kısa parlaması.

### Status
Durum renkleri ikinci bir vurgu değildir; yalnızca yoklama ve cihaz durumunu taşır.
- **Burda Yeşili** (`ok`, #22C55E): geldi. Dolgu olarak kullanılır (tik dairesi, yolculuk düğümü, yığılmış çubuk, matris hücresi, hafta çubuğu). Üstündeki ikon ve yazı her zaman `ink`.
- **Koyu Yaprak** (`ok-ink`, #166534): yeşil durumun yazısı (beyazda 7.13:1, nane zeminde 6.39:1), Burda sayısı, "Eşleşti" etiketi.
- **Nane Zemin** (`ok-s`, #E4F7EC): Burda çipi, "Bu telefon eşleşti" kartı, tik dairesinin halesi, "Eklendi" düğmesi.
- **Cihaz Amberi** (`warn`, #F59E0B): koyu kartta düz hâliyle Geç; çizgili hâliyle Yolda.
- **Koyu Dolgu Yeşili ve Amberi** (`ok-fill` #16A34A, `warn-fill` #D97706): beyaz zemindeki durum işaretleri (devam matrisi hücresi, hafta noktaları, ilerleme çubuğu). Beyazda 3.30:1 ve 3.19:1.
- **Kehribar Mürekkep** (`warn-ink`, #9A4A07): amber zemin ve çizgi üstündeki yazı (krem zeminde 5.68:1, koyu çizgi bandında 4.57:1), Yolda sayısı, "Bekliyor" eşleşme etiketi.
- **Krem Amber** (`warn-s`, #FEF3DC): Geç çipi, panel akışındaki ve yoklama listesindeki "Listede yok" satırı, onay bekleyen kontrol satırı.
- **Mazeretli** durum rengi taşımaz: nötr çip (`soft` / `ink-2`). Devam oranına katılmaz, Gelmedi sayılmaz.
- **Gelmedi Kırmızısı** (`bad`, #B91C1C): gelmedi, çevrimdışı, sınırda, bildirim noktası, kenar çubuğu sayaç rozeti, çıkış satırı, "Devre dışı bırak" hapı. Hem yazı hem dolgu (beyazla 6.47:1). Durum dışındaki tek kullanımı adın ünlemidir (bkz. Kırmızı Ünlem Kuralı).
- **Gül Zemin** (`bad-s`, #FCEBEB): Gelmedi çipi, hata ikonunun dairesi, başarısız kontrol satırı.

### Neutral
- **Buz Zemin** (`bg`, #EEF2F7): sayfa zemini.
- **Kart Beyazı** (`card`, #FFFFFF): kartlar, karolar, yuvarlak ikon düğmeleri, alt sayfa, kenar çubuğu.
- **Gece Mürekkebi** (`ink`, #0F1729): ana yazı; koyu kartlar (canlı kart, devam kartı, önizleme), gezinme hapı, koyu düğme, seçili segment, cihaz çerçevesi.
- **Arduvaz** (`ink-2`, #3A4557): ikincil yazı, açıklamalar, pasif kenar çubuğu öğesi.
- **Sis** (`muted`, #566173): meta satırları, etiketler, pasif sekme. Uygulama ekranının en koyu zemininde (gradyanın üstü, #D9E6FF) bile 4.98:1.
- **Çizgi** (`line`, #E3E8F0): kart içi 1px ayırıcı, alan kenarının içe halkası, devre dışı düğme zemini.
- **Koyu Çizgi** (`line-2`, #D3DBE6): hayalet düğme halkası, sayfa tutamağı, boş yolculuk hattı, gelecek hafta hücresi, iptal edilen takvim etkinliğinin halkası.
- **Kontrol Grisi** (`ctl`, #7C8698): etkileşimli kontrolün sınırı. Kapalı anahtarın yatağı, boş onay kutusunun halkası, sihirbazdaki bekleyen adım dairesi. Beyazda 3.67:1, grafik eşiğinin üstünde. `line-2` dekoratif ayırıcıdır, kontrol sınırı olarak kullanılmaz.
- **Yumuşak Yüzey** (`soft`, #F4F7FB): alan zemini, adım ve kontrol satırları, kurum şeridi, kenar çubuğu kullanıcı kutusu, hover zemini.
- **Koyu Yüzeyde Sis** (`dark-muted`), **Koyu Ayırıcı** (`dark-line`), **Koyu Yüzeyde Yeşil** (`dark-ok`): koyu kartların içindeki meta yazı, ayırıcı ve çubuk yatağı, canlı ve çevrimiçi işaretleri. Derlemede `:root` değişkeni değil, tekrar eden sabit değerlerdir.

### Named Rules
**Çizgili Bekleme Kuralı.** Yolda olan kayıt her zaman amber çapraz çizgidir: geniş yüzeyde `--stripe` (açık, 18px bant), küçük işarette `--stripe-hot` (doygun, 12px bant). Çizgi "kayıt alındı, henüz panele varmadı" demektir; düz amber yalnızca Geç'tir. Etkinlik önizlemesindeki cihaz önerisi düz `warn-s` zemindedir, çizgi değildir. Devamım'daki kırmızı çizgili sınır kartı ayrı bir işarettir (kullanıcının referansındaki kırmızı çizgili kart): kırmızı çizgi "devamsızlık sınırı" demektir, amber çizgiyle karıştırılmaz.

**Beyazda Koyu Dolgu Kuralı.** Beyaz zemindeki durum işaretleri `ok-fill` / `warn-fill` kullanır, grafik kontrastı en az 3:1 olur. Parlak `ok` / `warn` koyu kartta, çipte ve çizgide kalır.

**Tek Mavi Kuralı.** Marka mavisi eylem, seçim ve "şimdi" demektir (Canlı, Yayında, Sırada, Bugün). Hiçbir yoklama sonucu mavi değildir.

**Kırmızı Ünlem Kuralı.** "burda" adı her göründüğü yerde (üst çubuk, kenar çubuğu, uygulama karşılaması, panel girişi, giriş başlığı) `bad` renginde bir ünlemle biter: burda!. Ünlem metne yazılmaz, `.logo::after` ile eklenir; sayfa başlığı ve düz metin "burda" kalır. Ünlem adın parçasıdır, süs değildir: kırmızı bunun dışında yalnızca durum taşır. Uygulamada kahraman karttaki "burda!" düğmesi adın kendisidir, ünlemi kırmızıdır; "Burda!" anındaki ünlem bir cümlenin noktalamasıdır, mürekkep rengindedir.

**Simge.** Uygulama simgesi adın ilk harfi ve ünlemidir: Caveat "b!", mürekkep harf ve `bad` ünlem, beyazdan buz mavisine (#FFFFFF → #D3E2FF) inen zeminde. İşaret simgenin %60'ını kaplar. Android'de uyarlanır simge (`mipmap-anydpi-v26`) ve tek renkli tema sürümü aynı işareti kullanır; açılış ekranında işaret zeminsiz durur.

**Dolgu Üstüne Mürekkep Kuralı.** Yeşil ve amber dolguların üstündeki ikon ve yazı `ink` olur, beyaz olmaz (beyaz yeşilde 2.28:1). Açık durum zeminlerinde yazı `ok-ink` / `warn-ink` / `bad` ile yazılır; metin kontrastı her yerde en az 4.5:1.

## Typography

**Display Font:** Manrope 800 (ui-sans-serif, system-ui, sans-serif yedekli)
**Body Font:** Manrope 400–700
**Label/Mono Font:** ayrı bir yazı yok; etiketler Manrope 700, rakamlar `tabular-nums`
**Script:** Caveat 700 (cursive yedekli), yalnızca ad ve "Burda!" anı için

**Character:** Tek bir yuvarlak hatlı grotesk, hiyerarşiyi ağırlıkla kurar: başlıklar ve rakamlar 800 ağırlıkta, negatif harf aralığıyla sıkı; gövde sakin ve okunaklı. Caveat el yazısı sistemin tek insani mührüdür ve iki yerde kalır.

### Hierarchy
- **Display** (800, 104px, 0.85, -0.055em): canlı karttaki geldi sayısı. Panel çerçevesi 760px'in altına inince 80px. Yanında "/ 62" 40px (#7E8BA3) ve "geldi" 20px/700.
- **Numeral-lg** (800, 64px, 0.95, -0.05em): koyu karttaki tek büyük değer (Devamım'da %88). Etkinlik önizlemesinde 56px.
- **Numeral** (800, 44px, 1, -0.045em): durum karolarındaki sayı. Ara basamaklar: uygulama karosu 34px, özet satırı 30px, sınıf bilgisi 24px.
- **Headline** (800, 28px, 1.1, -0.035em): panel sayfa başlığı ("Günaydın, Murat"). Uygulama karşılamada 30px, kahraman kartta 25px, canlı kart başlığında 24px.
- **Headline-sm** (800, 22px, -0.025em): alt sayfa başlığı ("Cihaza bağlanıyor"), ders ve sınıf ayrıntı başlığı.
- **Title** (800, 17px, -0.015em): kart başlığı, uygulama selamı, cihaz adı.
- **Body** (400, 16px, 1.5): paragraflar; açıklama satırları 52–54ch ile sınırlı.
- **Body-sm** (600, 14px): meta satırları (sınıf, öğretmen, tarih). Liste öğesi adları 14.5px/700.
- **Button** (800, 15.5px, -0.01em): düğmeler; küçük düğme 14px.
- **Label** (700, 12.5px): çip, karo etiketi, grup etiketi, tablo başlığı. Büyük harf yok, harf aralığı açılmaz.
- **Caption** (600, 13px): yardım satırı, not, eşitleme bilgisi (`muted`).
- **Wordmark** (Caveat 700, 40px, 1, 0): kenar çubuğu, üst çubuk ve panel girişi; uygulama karşılamada 44px. Her zaman küçük harfle "burda", sonunda kırmızı ünlem.
- **Moment** (Caveat 700, 72px, 0.9): yalnızca "Burda!" başarı anı. Uygulamada 128px, 700px'ten kısa ekranda 96px.

**Uygulamanın ölçeği** (`T`, `app/lib/ui/theme.dart`) aynı ailenin telefon basamaklarıdır; ekranlar bu adları kullanır: display 64 (koyu ya da mavi karttaki tek büyük değer: saat, geri sayım, geldi sayısı), numeral 34, h1 28 (sekme başlığı), h2 22 (ayrıntı ve alt sayfa başlığı), title 17, item 15/700, body 15/500, meta 13/600, label 12.5/700. Büyük yazı ayarında ekran taşmaz, kayar; el yazısı ve avatar harfleri büyümez.

### Named Rules
**İki Yerde Caveat Kuralı.** Caveat yalnızca "burda" adı (kahraman karttaki "burda!" düğmesi dahil) ve "Burda!" anı içindir. Başlık, düğme, sayı, etiket ya da süs olarak kullanılmaz.

**Tablo Hizalı Rakam Kuralı.** Değişen ya da alt alta hizalanan her rakam (saat, sayı, oran, maskeli numara, dBm, süre) `.num` (`font-variant-numeric: tabular-nums`) taşır. Canlı sayaç büyürken genişliği oynamaz.

**Türkçe Büyük Harf Kuralı.** `text-transform: uppercase` kullanılmaz; Türkçe İ/ı yanlış dönüşür. Vurgu ağırlıkla yapılır. Kodda büyük harf gerekiyorsa `toLocaleUpperCase('tr-TR')` (avatar baş harfleri böyle üretilir).

## Layout

**Uygulama.** Tek sütun. Yan boşluk 18px, bölümler arası 16px, liste kartları arası 8px, iki karo yan yana (1fr 1fr, 10px aralık). Altta 104px boşluk yüzen gezinmeye ayrılır; içerik hapın altına beyaza solarak girer. Hafta şeridi yedi eşit sütun. Uygulama yalnızca dik ve açık temada çalışır, ekran kenardan kenara çizilir. Ana işlem başparmak menzilindedir: Bugün'de kahraman kartın içinde, öteki ekranlarda sayfanın altında sabit. Geri ve kapat düğmesi sol üstte 44px beyaz dairedir. Her ekran 360×640'ta ve 1,3 kat yazıda da çizilip denetlenir.

**Panel.** Zemin uygulamadakiyle aynı buz mavisi geçiştir (`--page`: üstte #D9E6FF, 620px'te #F4F7FC). 240px kenar çubuğu (12px içeride yüzen beyaz kart) ve en çok 1360px ana alan: 28px iç boşluk, bölümler arası 18px, ızgaralar 16–18px. Her sayfa aynı başlıkla başlar (`PageHead`): gerekiyorsa geri bağlantısı, 30px/800 ad, 14.5px alt satır, sağda düğmeler. Form ekranları solda form, sağda yapışkan koyu önizleme (1.6fr / 1fr). 1440×900'de ekranın ana işi ilk bakışta görünür.

**Duyarlılık (panel).** Üç kırılım, görüntü genişliğine göre:
- 1180px ve altı: kenar çubuğu 80px'lik ikon şeridine iner (adlar ikonun altında 11px), kurum adı gizlenir.
- 1020px ve altı: form ve ayrıntı ızgaraları tek sütun olur, önizleme yapışkanlığını bırakır.
- 760px ve altı: üstte ad, kurum ve hesap dairesi; altta uygulamadakiyle aynı yüzen `ink` hap. Kartlar 18px iç boşluk ve 26px yarıçap; pencereler alttan açılan sayfa olur; dokunma hedefleri en az 44px.

**Tablolar.** Kişi, ders ve oturum listeleri tablo değil satır listesidir (`.rows`: en az 60px satır, 1px ayırıcı, avatar ya da kod kutusu, ad ve altında künye, sağda durum). Gerçekten sütunlu veri dar çerçevede `.tscroll` içinde yatay kaydırılır; sayfa hiçbir genişlikte yana taşmaz. Sütun sayısı az tutulur: numara adın altına, öğretmen dersin altına, son giriş kişinin altına küçük satır olarak yazılır.

**Sunum sayfası.** Uygulama ekranları dört grupta (İlk açılış, Yoklama anı, Dersler ve devam, Hesap), panel ekranları altı grupta (Giriş, Ders günü, Planlama, Dersler ve öğrenciler, Kurum, Sistem) sunulur. En fazla 1240px, 32px yan boşluk (640px altında 16px), bölümler 56/72px. Telefon çerçevesi 344×740; panel çerçevesi tam genişlik.

## Elevation & Depth

Melez bir sistem: ton katmanları (buz zemin, beyaz kart, yumuşak yüzey satırı) ve tek bir ortam gölgesi. Kenar çizgisi yerine içe gölge halkası kullanılır. Mavi ya da mürekkep dolgulu yüzen öğeler altlarına daha koyu ve sıkı, negatif yayılımlı bir gölge toplar. Cihaz çerçeveleri en derin gölgeyi alır.

### Shadow Vocabulary
- **Ortam** (`box-shadow: 0 1px 2px rgba(15,23,41,.05), 0 14px 34px -14px rgba(15,23,41,.16)`, `--shadow`): her beyaz kart, karo, yuvarlak ikon düğmesi, segment kabı, arama, bildirim, uygulama giriş alanı, bitmiş takvim etkinliği.
- **Çerçeve** (`box-shadow: 0 2px 6px rgba(15,23,41,.06), 0 40px 80px -36px rgba(15,23,41,.38)`, `--shadow-lg`): telefon ve panel çerçevesi.
- **Dolgu kaldırma** (`box-shadow: 0 18px 32px -18px rgba(15,23,41,.55)` kahraman kart; `0 16px 30px -14px rgba(15,23,41,.6)` gezinme hapı; `0 14px 26px -16px rgba(15,23,41,.55)` etkin ders karosu): yalnızca dolgulu yüzen öğeler.
- **Alt sayfa** (`box-shadow: 0 -10px 40px -20px rgba(15,23,41,.4)`): yukarı doğru, sayfanın üst kenarı.
- **Hale** (`box-shadow: 0 0 0 12px var(--ok-s), 0 16px 26px -12px rgba(15,23,41,.35)`): "Burda!" tik dairesi.
- **Halka** (`box-shadow: inset 0 0 0 1.5px var(--line)` alan ve seçim kartı; `inset 0 0 0 1.5px var(--line-2)` hayalet düğme; `inset 0 0 0 2px var(--brand)` odak ve seçili): kenar çizgisinin yerine.

### Named Rules
**Kenarsız Kart Kuralı.** Kartın dış kenarı yoktur; ayrım gölge ve ton farkıyla yapılır. Çizgi yalnızca kart içinde 1px ayırıcı ya da içe halka olarak bulunur. Kesikli kenar yalnızca boş yer tutucu "Cihaz ekle" kartındadır.

**Koyu Dolgu Gölgesi Kuralı.** Mavi ya da mürekkep dolgulu yüzen öğe ortam gölgesi almaz; altına toplanan koyu, negatif yayılımlı gölge alır.

## Shapes

Her şey ya hap ya da büyük yuvarlak dikdörtgendir; keskin köşe yoktur. Yarıçap kapsayıcıdan içeriğe doğru küçülür: alt sayfa 38px, öne çıkan dolgulu kart 30px, panel kartı 28px, uygulama kartı 26px, karo 24px, liste öğesi ve bildirim 20px, adım ve seçim satırı 18px, alan ve takvim etkinliği 16px, ders kodu kutusu 15px, iç kutu 14px, matris hücresi 9px, onay kutusu 8px, etiket 6px. Düğme, çip, segment, gezinme, arama, adımlayıcı ve anahtar hap biçimlidir. Avatar (44 / 38 / 32px), yuvarlak ikon düğmesi (44px), yolculuk düğümü (40px) ve tik dairesi (96px) tam dairedir.

Kahraman kart ve canlı kartın sağ üst köşesinden taşan yarı saydam büyük bir halka sistemin tek dekoratif biçimidir. Çapraz çizgi her yerde 135°. İkonlar 24px ızgarada, 1.9 çizgi kalınlığında, yuvarlak uçlu satır içi SVG sembolleridir; küçük boy 16px. Cihaz illüstrasyonu tek bir SVG semboldür: yumuşak yastık gövde, buz mavisi yüz, mavi LED.

### Named Rules
**Eş Merkezli Köşe Kuralı.** İç yarıçap, dış yarıçaptan aradaki boşluk çıkarılarak bulunur: telefon 56px ve 10px çerçeve, ekran 46px; panel çerçevesi 42px ve 10px, pencere 32px (dar ekranda 32px ve 6px, pencere 26px); ekran 46px ve 8px boşluk, alt sayfa 38px.

## Components

### Buttons
Dokunsal ve kendinden emin: hap biçimli, kalın yazılı, basınca hafifçe çöken düğmeler.
- **Shape:** hap (999px), 52px yükseklik; küçük boy 40px.
- **Mavi (birincil):** `brand` zemin, beyaz yazı, 15.5px/800. Üzerine gelince `brand-d`. Ekrandaki tek ana eylem içindir (Tekrar dene, Google ile devam et, Etkinliği oluştur).
- **Koyu:** `ink` zemin, beyaz yazı; üzerine gelince #1E293F. Kapatma ve onay (Tamam), panelde "Derse ekle".
- **Hayalet:** beyaz zemin, `ink` yazı, `line-2` içe halka; üzerine gelince halka `ink` olur. İkincil eylem (Vazgeç, Öğretmene bildir, CSV indir, Liste ekle, E-postayla devam et).
- **Devre dışı:** `line` zemin, `muted` yazı (5.09:1), gölge yok.
- **Durumlar:** basınca `scale(.98)`; geçiş 0.2s `--ease`. Odak 2px `brand` dış çizgi, 3px açıklık.
- **Kahraman CTA:** kahraman kartın içinde kartı enine dolduran beyaz hap (64px). Yazısı adın kendisidir: Caveat "burda" ve kırmızı ünlem; sağda 46px mavi daire içinde ok. Ekran okuyucu "Yoklama ver" der. Yoklama alınınca kahraman kartın yerini koyu "alındı" kartı alır.
- **Kırmızı:** `bad` zemin, beyaz yazı; yalnızca onay sayfasında geri dönüşü olmayan ya da pahalı eylem (Çıkış yap, Telefonu kaldır).
- **Meşgul:** düğme yerinde kalır, solda dönen halka ve süren işin adı ("Eşleştiriliyor"); ikinci dokunuş sayılmaz.
- **Dokunma (uygulama):** basınca hafif küçülme ve kısa titreşim. Titreşim anlam taşır: makbuz alındı, kayıt panelde, uyarı, hata ayrı ayrı hissedilir (`feel.dart`). Hedef en az 44×44.
- **Yuvarlak ikon düğmesi:** 44px beyaz daire, ortam gölgesi; bildirim varsa sağ üstte beyaz halkalı kırmızı nokta.

### Chips
- **Style:** 28px hap, 12.5px/700, 11px yan boşluk; başta 7px `currentColor` nokta.
- **Durum:** ok (`ok-s` / `ok-ink`: Burda, Bitti, Çevrimiçi), wait (`--stripe` zemin, `ink` yazı, noktasız: Yolda; uygulamada `warn-ink` yazı ve telefon ikonu), bad (`bad-s` / `bad`: Gelmedi, Çevrimdışı, Sınırda), late (`warn-s` / `warn-ink`: Geç, Güncelleme var), blue (`brand-s` / `brand-d`: Sırada, Canlı, Yayında, Bugün, ders etiketi), nötr (`soft` / `ink-2`: Mazeretli, Henüz yok, Kayıt yok, İptal edildi, Listede yok, Cihazsız, Son gelenler, Yeni kayıt).
- **Canlı:** nokta 1.6s nabız atar; yalnızca canlı yüzeylerde (bugünkü canlı ders karosu). Cihaz listesi ve bileşen sayfasında nabız durdurulur.
- **Koyu ya da mavi zeminde:** koyu kartta yeşil %16 saydam zemin ve `dark-ok` yazı; mavi karoda mürekkep %25 saydam zemin, beyaz yazı, #4ADE80 nokta.
- **Etiket:** 11.5px/700, 6px yarıçap, `brand-s` zemin, `brand-d` yazı; öğrenci adının yanında listeye nasıl girdiği ("Alttan", "EE", "Erasmus"), takvimde tek seferlik etkinlik ("Telafi · tek sefer").
- **Ders kodu kutusu:** 46px, 15px yarıçap, `brand-s` zemin, `brand-d` 800 yazı ("BM305"); sınıf kodu için 68px geniş varyant ("Ofis 312"). Seçili satırda `brand` zemin, beyaz yazı.

### Cards / Containers
- **Corner Style:** panel kartı 28px, uygulama kartı 26px, karo 24px, öne çıkan dolgulu kart 30px.
- **Background:** `card` beyaz; koyu varyant `ink`; kahraman kart 160° mavi gradyan (`brand` → `brand-d`).
- **Shadow Strategy:** beyaz kartta ortam gölgesi, dolgulu kartta koyu dolgu gölgesi (bkz. Elevation & Depth).
- **Border:** yok.
- **Internal Padding:** panel kartı 22px (dar ekranda 18px), canlı kart 26/28/24px, uygulama kartı 16px, karo 14px.
- **Koyu kart:** canlı kart, Devamım kartı, etkinlik önizlemesi; uygulamada alınmış yoklama, öğretmenin canlı ve yükleme kartı, profildeki kimlik kartı. Bir ekranda en çok bir koyu kart bulunur. Meta yazı `dark-muted`, ayırıcı `dark-line`, canlı işaretler `dark-ok`; kırmızı çubuk koyu zeminde #F87171.
- **Bilgi şeridi:** 14px yarıçap, `--stripe` zemin, `ink` yazı, 13px/600–700, başta 16px ikon. "3 öğrenci makbuzunu aldı, telefonundan henüz göndermedi", "Makbuzun telefonda, internet gelince gönderilir."
- **Sunum çerçeveleri:** telefon (56px yarıçap, 10px `ink` çerçeve, kamera noktası, çerçeve gölgesi) ve panel çerçevesi (42px). Tasarım sunumunun parçasıdır; Flutter uygulaması ve web paneli bu çerçeveleri çizmez.

### Inputs / Fields
- **Style:** `soft` zemin, 16px yarıçap, en az 50px, 6/16px boşluk, `inset 0 0 0 1.5px var(--line)` halka, 15px/600; solda `muted` ikon.
- **Focus:** halka `inset 0 0 0 2px var(--brand)` olur, zemin beyaza döner; imleç `brand`.
- **Etiket ve yardım:** etiket 13.5px/800, 7px üstte; yardım satırı 13px/600 `muted`, 6px altta.
- **Arama:** 48px beyaz hap, ortam gölgesi (beyaz kartın içinde `soft` zemin, gölgesiz); odakta 2px marka halkası; Escape doluyken temizler, boşken içinde durduğu pencereyi kapatır. Yer tutucu #667083 (beyazda 4.99:1, `soft` zeminde 4.64:1).
- **Seçim kartı:** `soft` zemin ve içe halka; sağ üstte 22px boş tik dairesi. Seçilince beyaz zemin, 2px marka halkası, mavi dolgu tik. Çoklu seçimde son seçili kart kapatılamaz.
- **Seçim çipi:** 42px hap, `soft` zemin; seçilince `brand-s` zemin, `brand-d` yazı, 2px marka halkası (düzeltme sebebi, iptal nedeni, hafta günü).
- **Diğer:** adımlayıcı (soft hap içinde 36px beyaz daireler; sınırda ilgili düğme devre dışı).
- **Anahtar:** 46×28px hap; kapalıyken `ctl` yatak, açıkken `brand`. 22px beyaz topuz 0.35s `--spring` ile kayar. `role="switch"` ve `aria-checked`.
- **Onay kutusu:** 24px, 8px yarıçap; boşken beyaz zemin ve 1.5px `ctl` içe halka, işaretliyken `brand` zemin ve beyaz tik. `role="checkbox"`. İşareti kaldırılan satır `soft` zemine geçer.
- **Uygulama giriş alanı** (`AppField`): alanın tamamı dokunulur; üstte 13px/700 `ink-2` etiket; 54px beyaz kutu, 18px yarıçap, ortam gölgesi, solda `muted` ikon, 15px/700 değer. Etkin kutu 2px marka halkası ve yanıp sönen `brand` imleç. Öğrenci numarası kutusu 62px, 26px/800 tablo hizalı rakam. Şifre noktaları geniş aralıklı, sağda `brand-d` "Göster".
- **Seçenek listesi:** uygulamada tek seçimlik liste. Satır beyaz, 18px yarıçap, ortam gölgesi; solda 22px daire (`ctl` halka). Seçilince satıra 2px marka halkası, daire 7px kalınlıkta marka halkasıyla dolar. Başlık 14.5px/800, altında 12.5px `muted` açıklama. Öğretmene bildir ekranında.
- **Error / Disabled:** uygulamada hatalı alan 2px `bad` halka alır, nedeni hemen altında `bad` yazıyla durur ve yazmaya devam edince silinir; alana bağlı olmayan hata (internet yok, sunucu reddi) düğmenin üstünde kalıcı `bad-s` satırda yazar (`FailRow`: 18px yarıçap, solda 26px `bad` dairede çarpı). Eksik alan varken düğme kapalıdır, ne eksik olduğu altında yazar. Panelde de aynıdır (`Field`): kutu 2px `bad` halka, altında uyarı ikonlu 13px/700 `bad` cümle; alana bağlı olmayan ret `.box.bad` satırında, düğmenin yanında yazar. Kaydedilmemiş değişiklikle sayfadan çıkılırken sorulur. Seçili değişiklik yokken uygulama düğmesi devre dışı kalır ve "Değişiklik seçilmedi" yazar. Sınıf kapasitesi ya da cihaz sayısı yetmezse uyarı önizlemede düz `warn-s` şeritte görünür.

### Navigation
- **Uygulama, yüzen hap:** 66px `ink` hap, ekran kenarlarından 18px içeride, koyu dolgu gölgesi. Pasif öğe 48px daire, ikon #AEB9CB, yalnızca `aria-label`. Etkin öğe `brand` hap, ikon ve 14.5px/700 etiket. Etiket yalnızca etkin öğede görünür. Mavi gösterge tektir ve sekmeler arasında 0.32s'de kayar; hücrenin tamamı dokunulur. Etkin sekmeye yeniden dokunmak ekranı başa sarar, Android geri tuşu önce Bugün'e döner. Öğrencide dört sekme (Bugün, Dersler, Devamım, Profil), öğretmende üç (Bugün, Dersler, Profil).
- **Panel, kenar çubuğu:** 28px yarıçaplı beyaz kart. Üstte 40px Caveat "burda", altında okul ikonu ve 12.5px kurum adı. Öğe 48px, 16px yarıçap, 15px/700 `ink-2`; üzerine gelince `soft`; etkin öğe `brand` dolgu ve beyaz yazı (uygulamanın hapıyla aynı işaret). Altta hesap düğmesi (`soft`, 20px; avatar, ad, roller): basınca adres, roller, kurum ve "Çıkış yap" penceresi açılır; çıkış onay ister. Öğeler: Bugün, Etkinlikler, Dersler; kurum yöneticisinde ayrıca Cihazlar ve Ayarlar. Yetkisi olmayan biri bu sayfaların adresini yazarsa Bugün'e döner. Oturum sayfasında, nereden gelindiyse o öğe seçili kalır. Bir kişinin birden çok rolü olabilir; roller ortalı noktayla yazılır ("Öğretmen · Danışman"). İnternet kesilince ana alanın üstünde koyu şerit ekrandaki bilgilerin hangi saate ait olduğunu söyler; Bugün ile yoklama listesi arasında o sırada da gidip gelinir.
- **Adım noktaları:** ilk açılışta 22×6px çubuklar, geçilen adım `brand`, kalan `line-2`; `role="img"` ve "4 adımın 2'ncisi" (e-posta, aydınlatma, numara, telefon). Telefon ilk kez eşleşmiyorsa noktalar çıkmaz.
- **Segmentli kontrol:** beyaz hap kap, 4px iç boşluk, ortam gölgesi; düğmeler 38px, 14px/700 `muted`. Seçili düğmenin altına `ink` bir gösterge (`.thumb`) 0.55s `--spring` ile kayar ve yazı beyaza döner. Form içinde `soft` zeminli, gölgesiz düz varyant. Uygulamanın gün şeridi aynı kayan göstergeyi 20px yarıçapla kullanır.

### Bottom Sheet
Uygulamada kısa işlerin ve yoklama akışının sahnesi. Beyaz, 38px yarıçap, ekranın kenarlarından 8px içeride yüzer; 42×5px tutamak; arkada `rgba(15,23,41,.45)` perde. Uygulamada tek yapı vardır (`SheetFrame`): başlık satırı (22px/800, gerekirse solda avatar, sağda 44px kapat), kayan gövde, altta kaymayan düğmeler. Yükseklik içerikten gelir; içerik sığmazsa gövde kayar, kenarları beyaza solar, düğmeler hep görünür. İş sürerken sayfa dışına dokununca kapanmaz.
- **Bağlanıyor:** mavi sahnede cihaz ve telefon, aralarında akan noktalar; altında iki adım ("burda-007 ağına bağlan", "Makbuzu al"). Bekleyen adım boş halka, süren adım `brand-s` zeminde dönen marka halkası, biten adım yeşil dolgu, `ink` tik ve sağda ölçülen süre. Metin işletim sisteminin düğmesini adıyla söyler (iOS "Katıl", Android "Bağlan"). "Vazgeç" ağ isteğini bırakır.
- **Olmadı:** aynı sahne gri zeminde; aradaki işaret sorunu gösterir (kırmızı çarpı: ağa geçilemedi; amber uyarı: cihaz makbuz vermedi). Her neden ayrı başlık taşır: izin verilmedi, cihaz bulunamadı, cevap vermedi, makbuz vermedi. Ana düğme o sorunu çözecek eylemdir: Tekrar dene ya da, denemek işe yaramayacaksa, Öğretmene bildir.
- **Eşleşme gerekiyorsa** sayfa "Bu telefonu eşleştir" ile açılır, kaldırılacak eski telefonu adıyla söyler; eşleşince bağlanma kendiliğinden başlar.
- **Cihaza yükle (öğretmen):** cihaz seçimi, üç adım (Ağa bağlan, Dersi yükle, Kaydet) ve sonuç aynı sayfada. Sonuç üç türlüdür: hazır, yüklendi ama internet bekliyor (çizgili), olmadı ve nedeni.
- **Onay:** başlık soru olur ("Çıkış yapılsın mı?"), altında sonucu anlatan tek cümle, kırmızı ya da mavi ana düğme ve hayalet "Vazgeç". Material uyarı penceresi kullanılmaz.
- **Kısa bildirim:** altta beyaz 20px kart, solda yeşil tik ya da bulut-yok ikonu, gerekiyorsa "Geri al". Hangi ekrandan gelirse gelsin gezinme hapının üstünde durur; süresi cümlenin uzunluğuna göredir (2,8–8 sn).
- **Panelde pencere** (`Modal`): tarayıcının kendi `<dialog>`'u; geniş ekranda ortada 480px beyaz kart (30px), 760px altında alttan açılan sayfa (34px). Başlık, kayan gövde, altta kaymayan düğmeler. Onay (`ask`) ve kısa bildirim (`toast`) uygulamadakiyle aynı sözle ve kuralla çalışır; `alert` ve `confirm` kullanılmaz. Pencere açıkken hata pencerenin içinde yazar.
- **Erişilebilirlik:** başlık ekran okuyucuya başlık olarak, süren işte değiştikçe kendiliğinden okunur. Web'de `role="dialog"`, açılınca odak sayfaya, kapanınca tetikleyiciye döner; Escape kapatır.

### Burda! anı ve kayıt yolculuğu
Sistemin imzası. Sonuç sayfası ekranın üstüne kadar uzar. Kayıt panele varınca nane hale üstünde Caveat "Burda!" 0.62s'de büyüyerek gelir; altında koyu kart: 64px saat, dersin adı, kodu, sınıfı ve tarihi, geç kalındıysa amber "Geç sayıldın" çipi.

Kayıt yolculuğu koyu kartın içinde üç düğümdür: Cihaz → Telefon → Panel. Cihaz makbuzu verir, telefon saklar ve gönderir, backend panele yazar (PROJE.md K17). Düğüm 44px daire; tamamlanan yeşil, bekleyen `--stripe-hot`, henüz ulaşılmayan koyu ve `dark-muted`. Bekleyen hat çizgilidir. Altındaki tek satır nerede olduğunu söyler: "Öğretmenine gönderiliyor", "Henüz gönderilemedi, deneniyor", "Öğretmenin seni listede görüyor".

**Makbuz telefonda.** Makbuz gelir gelmez aynı ekran "Makbuzun alındı" başlığıyla açılır: çizgili amber dairede telefon, Cihaz yeşil, Telefon çizgili, Panel boş. "Burda!" yazısı ancak backend onaylayınca çıkar. İnternet yoksa ne yapılacağı ve son tarih yazar ("Son gönderim: Cuma, 1 Ocak 13:05"); uygulama kapalıyken gönderilmediği açıkça söylenir. Öğretmenin Gelmedi yaptığı kayıtta "Zaten burdasın" denmez.

### Uygulama: öğrencinin Bugün'ü
Ekran tek soruya cevap verir: şu an ne yapmalıyım? En üstte her zaman tek büyük kart durur.
- **Yoklama açık:** mavi kahraman kart. Ders adı 28px, kod ve sınıf, 64px geri sayım ("6 dk, geç sayılmana kaldı"), sağda halkalarıyla cihaz ve adı, altta "burda!" düğmesi. Halkalar yalnızca bu hâlde atar.
- **Bekliyor:** aynı kart; öğretmen dersi cihaza yüklemediyse "Yoklama henüz açılmadı" ve düğmenin yerinde koyu saydam "Öğretmen bekleniyor" şeridi; saati gelmediyse şeritte açılış saati. İnternet yoksa ve cihaz bilinmiyorsa düğme "Sınıftaki cihazı seç" olur.
- **Alındı:** koyu kart. Durum dairesi ve kelimesi (Burda, Geç, Mazeretli, Gelmedi, Makbuzun telefonda, Kaydın gönderildi), 64px kayıt saati, altında kaydın yerini söyleyen cümle. "Kaydın gönderildi" sunucunun aldığı ama yoklama kaydı henüz telefona inmemiş makbuzdur; ders satırında çipi nötr "Gönderildi"dir. Öğretmenin elle işlediği kayıtta büyük saat yazılmaz, kimin ne zaman işaretlediği yazar.
- **Gün bitti / ders yok:** beyaz kart; "2 / 3 derste burdaydın" ve sıradaki ders.
- Karttaki dersin dışında kalan bekleyen makbuzlar çizgili notta toplanır: kaç tane oldukları, ne yapılacağı ve son gönderim anı.
- Reddedilen makbuz ve gönderilen istek kahraman kartın altında ayrı kart olur; görülünce kapanır.
- Makbuzsuz elle "Gelmedi" son söz değildir: telefonda ya da sunucuda makbuz varsa ekran makbuzu söyler, çünkü sunucu o kaydı makbuzla günceller.

### Uygulama: öğretmen
- **Bugün:** yatay ders şeridi (seçili ders mavi), altında koyu canlı kart: 64px geldi sayısı, dört parçalı çubuk ve lejant (Burda, Geç, Yolda, Henüz yok), beyaz "Yoklama listesi" düğmesi. Ders yüklenmemişse kartın yerini "Cihaza yüklenmedi" kartı ve mavi "Cihaza yükle" alır. Sonra sırayla: Senden beklenen (listede olmayanlar ve öğrenci istekleri), kaydı olmayanlar, son gelenler, cihaz.
- **Yoklama listesi:** özet, yapışkan arama ve sayılı süzgeç hapları (sıfır olan gizli). Üst satır kayınca geri düğmesi aramanın soluna gelir. Devam oranı ancak ders bitip yolda makbuz kalmayınca yazılır. Altında istekler, listede olmayanlar ve Türkçe sıralı liste durur. Satıra dokununca düzeltme sayfası açılır: 2×2 durum karosu, zorunlu sebep çipleri, isteğe bağlı not. Kaydedilen satır kısa süre `brand-s` olur; internet yoksa satırda "Telefonda, internet gelince gidecek" yazar.
- **Kayıt yokken söz:** ders sürerken "Henüz yok", bitince "Gelmedi", yoldaki makbuz varken ya da yoklama alınmadıysa "Kayıt yok". Cihaza yüklenmemiş derste tek elle kayıt yoklamayı alınmış sayar. Kanıt olmadan Gelmedi denmez.
- **Dersler ve ders:** sıradaki derse göre sıralı kartlar; ders ekranında ortalama devam, Haftalar ve Öğrenciler.

### Yükleniyor, hata, boş
Uygulama ve panel aynı kurala uyar (panelde `Skel` ve `StateCard`). Veri gelmeden sayı ya da "yok" yazılmaz. Yüklenirken gerçek düzenin yerini tutan kemik kartlar (`Skeleton`) durur; hatada `bad-s` dairede ikon, neyin yüklenemediği, neden ve mavi "Tekrar dene" (`StateCard.error`); boşta ne zaman dolacağını söyleyen tek cümle. Geri düğmesi her hâlde görünür. Teknik hata metni ekrana çıkmaz.

### Canlı kart
Panelin açılış ekranında (Bugün) sol sütundaki koyu kart (`ink`, 30px). Üstte "Canlı" hapı ve sağda geç sayılmanın başladığı saat; ders adı 24px/800, altında kod · sınıf · saat · cihaz (yöneticide öğretmen de).
- **Sayaç** (`CountBar`): 104px/800 geldi sayısı, "/ toplam geldi". Sayı değişince yeni rakam 0.6s `--ease` ile aşağıdan gelir.
- **Yığılmış çubuk:** 16px hap, yatağı `dark-line`. Dilimler sırayla Burda (yeşil), Geç (amber), Mazeretli (gri), Yolda (`--stripe-hot`), ders bitince Gelmedi (kırmızı); aralarında 2px. Tek kişilik dilim de görünsün diye her dilim en az 7px'tir. `role="img"` ve tam sayıları veren `aria-label`.
- **Lejant:** her dilimin 20px/800 sayısı ve altında adı. Aynı sayılar ekranda ikinci kez karo olarak yazılmaz.
- **Tek düğme:** beyaz "Yoklama listesi".
- **Hâller:** her hâlin kendi kartı vardır. Yüklenmemiş derste sayaç yerine üç adımlı yükleme tarifi ve "Elle yoklama al"; başlamamış derste büyük başlama saati; iptal, bitmiş, yoklaması alınmamış derste durum başlığı ve tek düğme; dersi olmayan ya da biten günde sıradaki ders. Düzeltme penceresi açıkken ders biterse kart o derste kalır, pencere kapanınca sıradaki derse geçer.
- **Ders şeridi:** birden çok ders varsa kartın üstünde yatay karolar (22px yarıçap: saat, durum, ad, sınıf ve sonuç); seçili karo `brand` dolgu. Taşınca uçlar solar ve ok düğmesi çıkar.

### Akış ve gelmeyenler
Koyu kartın yanında ve altında üç beyaz kart; geniş ekranda kürsüden kaydırmadan görünür.
- **Senden beklenen:** açık istekler ve listede olmayanlar (`RequestsCard`; Bugün'de ve yoklama listesinde aynı). İstekte ad, seçenek, altında maskeli numara ve saat, sonra not; mavi "Düzelt" ve hayalet "Kapat". Kapat hemen listeden düşer, bildirimde "Geri al" durdukça sunucuya yazılmaz; klavyeyle kapatılınca odak "Geri al"a, geri alınınca kart başlığına geçer. Listede olmayanda koyu "Derse ekle"; ikiden çok kişide "5 kişiyi derse ekle" düğmesi de çıkar ve onay ister.
- **Kaydı olmayanlar:** başlık sayıyı söyler ("7 kişinin kaydı yok"), yolda olan varsa üstte çizgili şerit ("2 kişi yolda: makbuzunu aldı, kaydı telefonundan gelecek"). Ad ızgarası; ada basınca düzeltme penceresi açılır.
- **Son gelenler:** yalnız Burda ve Geç, en yenisi üstte, saniyeli saat; elle işlenende "Elle · gerekçe". Yeni satır 0.5s'de yukarıdan girer ve sönen bir `brand-s` parlaması alır.

### Devam matrisi
Panelin Devam sayfası henüz yapılmadı; tasarımı: 26px hücreler, 9px yarıçap: Burda yeşil, Geç düz amber, Gelmedi kırmızı, Bugün `brand-s` zeminde 2px marka halkası, gelecek hafta boş `line-2` halka. Her hücre `role="img"` ile hafta, tarih ve durumu söyler. Ad sütunu yapışkan; satır üzerine gelince `soft`. Son sütunda 800 ağırlıklı yüzde ve gerekiyorsa "Sınırda" çipi. Üstte segmentli süzgeç (Tümü, Sınırda, Alttan alan).

### Yoklama listesi ve düzeltme
Bir oturumun bütün listesi. Başlıkta ders adı, durum çipi, kod · sınıf · gün · saat ve "CSV indir". Altında özet kartı (64px sayaç, çubuk, yolda, elle işlenen, cihaz; ders bitip yolda makbuz kalmayınca devam oranı). Oran kesinleşmeden yazılmaz; alınmamış derste sayaç yerine "Yoklama alınmadı" durur.
- **Liste:** tablo değil satır: avatar, ad ve etiketi, altında maskeli numara · saat · "Elle · gerekçe", sağda durum çipi ve "Düzelt". Dar kartta satırın tamamı düğmedir, yatay kaydırma yoktur. Üstünde yapışkan arama ve sayılı süzgeç hapları (sıfır olan gizli); süzgeç adreste durur (`?durum=`), Enter tek kalan öğrenciyi açar.
- **Düzeltme penceresi** (`FixDialog`, Panelde pencere): şu anki kayıt ve varsa öğrencinin isteği, 2×2 durum karosu (60px, 32px renkli daire), zorunlu gerekçe çipleri, isteğe bağlı not. Eksik olan düğmenin altında yazar. Yalnız istekten açılınca durum ve gerekçe önerilir; önerilen gerekçe istenen durumla kalır (Burda istendiyse Geç'te de), başka durum seçilince boşalır. "Yoklama alınmadı" uyarısı yalnız biten derste çıkar. Kaydedilen satır `brand-s` parlar; odak satıra, satır listeden düştüyse yerini alan öğrenciye, istekten açıldıysa "Senden beklenen" kartının başlığına geçer.
- Sağ sütunda "Senden beklenen"; 1000px altında listenin üstüne çıkar.
- Dersin öğrenci listesi bu hesaba kapalıysa (ders başka öğretmene geçmiş olabilir) listenin üstünde `warn-s` kutu, kaydı olmayanların adının neden görünmediğini söyler.

### Haftalık takvim
Saat sütunu ve yedi gün tek beyaz kartta; bugünün sayısı `brand` hapta, sütunu açık mavi, tatil ve dönem dışı gün `soft` zeminde ve adıyla. Şu an, saatini taşıyan mavi hap ve ince çizgidir. Saat yüksekliği pencereye göre 56–96px.
- **Kutu:** 14px yarıçap; ad 13.5px/800, altında sınıf · saat, en altta sonuç. Bitti (`#EDF2F8`, "48 / 60" ve ince çubuk), alınmadı (aynı zemin, "Yoklama alınmadı"), canlı (`brand` dolgu, beyaz yazı), yüklenmedi (`warn-s`), sırada (`brand-s` / `brand-d`), iptal (beyaz, `line-2` içe halka, üstü çizili ad, neden). Lejant yoktur, her kutu hâlini yazıyla söyler. Kısa ya da dar kutuda ad yerine ders kodu kalır.
- **Çakışan oturumlar** yan yana şeride bölünür (geniş ekranda en çok üç, 1180px altında iki); fazlası "+N" kutusudur ve o günün listesini açar.
- **Liste** gün kartlarıdır. Telefonda varsayılan görünüm yedi günlük şerit ve seçili günün listesidir. Hafta, görünüm ve gün adreste durur; oturumdan geri dönünce aynı yer açılır. Sol ve sağ ok haftayı değiştirir; odak bir dersteyse "Önceki hafta" ya da "Sonraki hafta" düğmesine geçer.

### Etkinlik oluştur
Telafi ya da ek oturum, tek sefer; haftalık dersler programdan kendiliğinden oluşur. Ders seçilince sınıf ve saat dersten gelir; elle değiştirilen alan ders değişince kalır. Tarih ve saatin altında seçilen günün doluluk çizgisi: satırlarda öğretmenin (yöneticide sınıfın da) dersleri, üstlerinde seçilen saati gösteren marka çerçevesi; çakışınca çerçeve amber olur. Öğretmen başkasının dersini göremediği için "sınıf boş" denmez, bölümden doğrulaması istenir. Koyu önizleme: yeni oturumun günü ve saati, dönemdeki oturum sayısının ve devamsızlık hakkının değişimi ("16 → 17"), öğrencilerin neyi nerede göreceği. Engelleyen sorun alanın altında `bad`, engellemeyen uyarı düz `warn-s` şeritte.

### Dersler ve sınıflar
Solda 340px ders kartları (58px kod kutusu, ad, sınıf ve öğrenci sayısı, haftalık saat, sıradaki oturum; seçili kartta 2.5px marka halkası), sağda ayrıntı. 1020px altında liste ve ayrıntı ayrı sayfadır. Ders çoksa arama, birden çok dönem varsa dönem seçimi çıkar.
- **Koyu kart:** ad, kod · sınıf · saat, öğretmenler, 76px ortalama devam ve her sütunu bir oturum olan grafik (yeşil oran, boş halka alınmamış, ince çizgi iptal). Sütuna gelince ya da ok tuşuyla gezince günü ve sayısı üstte yazar; basınca o oturum açılır.
- **Süren ders** kartın altında mavi şerittir ve yoklama listesine gider.
- **Oturumlar:** önce sıradakiler, sonra yeniden eskiye geçmiş (ilk 8, "Tümünü göster"; basınca odak ilk açılan satıra geçer). Alınmamış oturum ortalamaya girmez.
- **Öğrenciler:** ad ve numara araması, durum (aktif, bıraktı, dondurdu) ve tür etiketi; durum penceresinden değişir, "Bıraktı" geri alınabilir.
- **Sınıflar** (Ayarlar): binaya göre gruplanmış karolar (kod, kapasite). Cihaz sınıfa bağlı değildir, sınıfta cihaz gösterilmez.

### Liste ekle
Öğrenci listeleri şimdilik elle girilir: yapıştırma ya da CSV. Dört adım (Kaynak, Sütunlar, Önizleme, Uygula): geçilen adım `brand-s` dairede tik, etkin adım `brand` daire ve `brand-s` zemin, bekleyen adım `soft` daire. Geçilen adıma basınca geri dönülür.
- **Sütunlar** kendiliğinden tanınır, yanlışsa sütunun başındaki listeden düzeltilir. Tanınan hiçbir ad ya da numara tahminle doldurulmaz; alınmayan satır nedeni ve yeriyle listelenir. Tür ve Durum ayrı sütunlardır. Durum sütununda dersi bırakmış ya da dondurmuş görünen öğrenci eklenmez, alınmayan satır da sayılmaz: ayrı bir kutuda durumuyla yazılır, derste kayıtlıysa "Listede olmayanları çıkar" onu da gösterir. Yoklama listesinden indirilen CSV olduğu gibi okunur.
- **Önizleme:** koyu kartta 46px sayılar (basınca listeyi süzer), altında onay kutulu değişiklikler. Listede olmayanları çıkarmak tek anahtardır ve kapalı başlar; açılınca çıkacaklar değişikliklere eklenir ve tek tek kaldırılabilir. Alınmayan satır varken kilitlidir, sınıfın büyük bölümü çıkacaksa ayrıca sorulur. Tek derse eklenen listede bütün satırlar başka bir ders koduyla gelmişse (BM305.1 gibi) kutuda "Hepsi BM305, kodu kullanma" düğmesi çıkar; şube eki kendiliğinden atılmaz.
- Ana düğme ne olacağını sayıyla söyler ("1 ekle, 24 çıkar"). Yazım yarıda kesilirse kaçının yazıldığı ve nasıl sürdürüleceği yazar.

### Telefonlar
Bir öğrencinin tek etkin telefonu olur (PROJE.md K18); yeni telefon eşleşince eskisi kaldırılır. Uygulamadaki *Telefonlarım* başlıkta durumu söyler ("Yoklamayı bu telefon veriyor", "Yoklamayı başka telefonun veriyor", "Bu telefon eşleşmedi", "2 telefonun yoklama verebiliyor"). Etkin telefon beyaz kartta: 52px yeşil daire, ad 22px, `ok` "Etkin" çipi, eşleşme ve son yoklama tarihi, hayalet "Bu telefonu kaldır" (onay ister). Altında "Önceki telefonların" ve telefon değişince ya da kaybolunca ne yapılacağı. Panelin öğrenci sayfası (henüz yapılmadı) aynı listeyi düz satırlarla gösterir (36px `soft` daire, 1px ayırıcı) ve altında bu numaraya bağlı hesap sayısını, numaranın doğrulanmadığını yazar. Telefon değiştirme sayısına sınır yoktur.

### Cihaz ağı ve Kurumlar
Cihazlar sayfasının üstünde *Cihaz ağı* kartı: 46px `brand-s` dairede wifi ikonu, başlık ve açıklama, üç değer (ağ adı, maskeli şifre, uygulamalara inen ağ sayısı). Admin'in *Kurumlar* sayfası (henüz yapılmadı): kurum tablosu (ad ve altında kısa kod, bölüm, sınıf; kurum yöneticisi ve son giriş ya da davet; cihaz; öğrenci; Etkin `ok`, Demo `blue`, Kurulumda `late` çipi) ve koyu "Kurum aç" önizlemesi (adımlar ve kurum verilerinin ayrı tutulduğu notu).

### Bildirim listesi
Gün başlıklarıyla ("Bugün", "Dün", "23 Aralık") beyaz kartlar. Solda 40px daire: kaydın panele geçmesi yeşil dolgu ve `ink` tik, sınır uyarısı `bad-s` / `bad`, düzeltme ve telafi `soft`. Panele geçen kayıtlar günde tek satırda toplanır ("3 kaydın panelde"); önemliler tek tek durur ve dokununca ilgili derse gider. Okunmamış bildirimin dairesinde mavi nokta vardır. İlk açılışta yalnızca kötü haber yeni sayılır.

### Ayarlar
Solda 224px alt menü (etkin öğe beyaz hap; 960px altında kayan haplar), sağda seçili bölüm. Bütün satır düğmedir; ekleme ve düzenleme pencerede yapılır, hata alanın altında yazar. Alana bağlı olmayan hata düğmelerin üstünde durur. Sunucu 6 saniye cevap vermezse aynı yerde beklendiği yazar ve pencere kapatılabilir; sonuç bildirimle gelir.
- **Yoklama kuralları:** ad, kuralın sonucunu söyleyen cümle ve sağda adımlayıcı ya da anahtar. Saatlerin altında örnek ders ("Saat 10:00'da başlayan derste": 09:50 açılır, 10:15'ten sonra Geç). Değişince altta koyu yapışkan çubuk çıkar: Kaydet ve Vazgeç; yalnız değişen alan yazılır, sunucu cevap vermezse bağlantı gelince kaydedileceği çubukta yazar.
- **Kullanıcılar:** arama, role göre sayılı süzgeç; satırda avatar, ad, e-posta · bölüm ve rol çipleri. Kişi penceresinde roller, bölümler ve "Kurumdan çıkar"; öğretmensiz kalacak dersler adıyla yazılır. Zaten kurumda olan kişi yeniden davet edilemez. Altta dört rolün ne gördüğü.
- **Dönemler ve tatiller:** dönem kartında "15. hafta, toplam 16", ilerleme çubuğu, ders sayısı ve tatil hapları. Tarih ya da tatil değişmeden önce kaç oturumun iptal olacağı ya da geri geleceği yazar ve onay istenir.
- Kaydedilmemiş değişiklik varken çıkılırsa sorulur; cevabı beklenen kayıtta yalnız sekme kapanırken sorulur. OBS bağlantısı "Yakında" etiketiyle pasif durur.

### Aydınlatma ve onay
İlk açılışın ikinci adımı. Tek beyaz kartta beş kısa madde: ne tutulur ve ne için (kimlik, dersler ve yoklamalar, telefonun kimliği), ne tutulmaz (konum, rehber, fotoğraf), ne zaman silinir. Altta sabit onay satırı "Yukarıdakileri okudum"; işaretlenmeden "Devam" kapalıdır ve nedeni yazar. Tam metin hazır olana kadar ona bağlantı konmaz. Aynı özet Profil'deki Gizlilik sayfasında durur.

### İlk açılış
Karşılama: telefon ve cihaz sahnesi, ad, tek cümlelik söz, kurum, mavi "Google ile devam et" ve hayalet "E-postayla devam et". Sahne kalan yere göre küçülür, düğmeler her boyda görünür. Sunucu seçimi yalnızca deneme sunucusunda ya da bağlantı yokken görünür (ada uzun basınca da açılır). Numara tek büyük alandır ve bağlanmadan önce "Bu numara senin mi?" diye 34px ile gösterilir. Eşleştirme ekranı telefonu öğrencinin adıyla çizer; yoklamayı başka telefon veriyorsa "Bu telefona geçilsin mi?" diye sorar. Her adımda "Başka hesapla gir" durur ve onay ister.

### Öğretmene bildir
Uygulamada bağlanma sorunundan, Bugün'den ve ders ayrıntısındaki haftadan açılan tam ekran: ders başlık kartı, seçenek listesi (Sınıftayım, bağlanamadım; Kaydım yanlış görünüyor; Mazeretim var), isteğe bağlı not, çevrimdışı notu ve mavi "Gönder". Gönderilen şeyin adı her yerde "istek"tir. İnternet yoksa istek telefonda bekler ve öyle yazar; daha önce gönderildiyse form yerine isteğin durumu görünür (telefonda, gönderildi, düzeltildi, kapandı). burda mazeret belgesi almaz; seçenek öğrenciyi bölümüne yönlendirir. Panelde istekler "Senden beklenen" kartındadır (bkz. Akış ve gelmeyenler). "Düzelt" pencereyi isteğin önerdiği durum ve gerekçeyle açar; kaydedilince istek "Düzeltildi" olarak kapanır.

### Panel girişi
Kenar çubuğu olmayan sahne. Solda ad, mavi halkalar içinde cihaz ve "Burda!" ekranlı telefon, altında tek cümlelik söz; sağda en çok 440px beyaz kart (34px): "Panele giriş" başlığı, mavi "Google ile giriş yap", çizgili ayırıcı, e-posta ve şifre (sağda göster), "Şifremi unuttum", hayalet giriş düğmesi. 1020px altında yalnız kart kalır, ad kartın içine girer. Şifre bağlantısı isteğinde hesabın olup olmadığı söylenmez. Oturum başka yerde kapandıysa kart bunu yazar ve girince kalınan sayfa açılır. Panel yetkisi olmayan hesap (öğrenci) ne yapacağını okur. Başka sekmede girilince bu sekme de kaldığı sayfaya döner. Yarım formla çıkış yapılırken silinecek değişiklikler çıkış sorusunda söylenir.

### Ders ekle
Kartlar: Ders (kod, ad, bölüm, dönem; altında dönem tarihleri), Öğretmenler (44px `soft` hap ve aramalı seçim penceresi), Haftalık saat (gün, başlangıç, bitiş, sınıf, sil; en az bir, en çok dört; dar kartta her saat kendi kutusunda iki kat), Yoklama kuralları (kurumunki ya da bu derse özel). Öğrenci listesi ders kaydedilince eklenir. Koyu önizleme: 84px oturum sayısı, ilk ve son ders, tatile düşen günler, devamsızlık hakkı; düzenlemede değişikliğin takvime etkisi. Çakışma ve kapasite uyarısı önizlemede `dark-line` kutuda amber ikonla. Eksik alanlar düğmenin üstünde adıyla sayılır, doldukça liste kısalır. Aynı kodla açılmış dersin üstüne yazılmaz. Düzenlerken ders başka yerde değişirse dokunulmamış alanlar yenilenir; iki tarafta da değişen alan `warn-s` kutuda adıyla yazar ve kaydedince buradaki geçerli olur. Yalnız değişen alan yazılır. Saat değişince, yerindeki ders elle iptal edilmiş ya da düzenlenmiş olduğu için açılmayacak oturumları önizleme tarihiyle söyler ve sayıya katmaz. Kayıt 6 saniyede bitmezse bağlantının yavaş olduğu ve sekmenin kapatılmaması gerektiği yazar; başka sayfaya geçilebilir, sonuç bildirimle gelir.

### Oturumu düzenle
Tek oturumu değiştirir, dersin haftalık saatine dokunmaz. Düz segmentli seçim: "Saat ya da sınıf" ya da "İptal". İptalde neden çipleri ve isteğe bağlı telafi (kapalı başlar; `soft` kutuda tarih, saat, sınıf). Günün doluluk çizgisi ve uyarılar Etkinlik oluştur ile aynıdır. Koyu önizlemede eski ve yeni gün alt alta, ne değiştiği ve cihazın yeniden yüklenmesi gerektiği yazar. Ana düğme seçimi söyler: Değişikliği kaydet, Oturumu iptal et, İptal et, telafi ekle. Yoklaması açılmış, alınmış ya da iptal edilmiş oturumda form yerine nedeni ve yoklama listesine giden düğme durur. Oturum başka yerde değişirse dokunulmamış alanlar ve eski yer yenilenir, bildirim bunu söyler.

### Cihaz ekle ve cihaz ayrıntısı
Cihaz internete çıkmaz; panel yalnız son yüklemeyi bilir. Bu yüzden "çevrimiçi", sinyal ya da son görülme yazılmaz.
- **Cihazlar:** kart ızgarası; 52px numara ("burda-007"), cihaz çizimi, durum çipi (Derste, Derse hazır, Boşta, Hiç yüklenmedi, Devre dışı), nerede olduğu ve son yükleme. Derste olan kart mavi dolgudur, üstündeki bütün yazılar beyazdır; devre dışı olanın çizimi solar. Üstte Cihaz ağı kartı, sonda kesik olmayan içe halkalı "Cihaz ekle" kutusu.
- **Cihaz ekle:** üç adım aynı sayfada açılır: Kartı USB ile bağla (Web Serial; Chrome ya da Edge), Numarasını ver, Karta yaz. Yazma işleri tek tek görünür (dönen halka, yeşil dolgu ve `ink` tik, kırmızı). Yarıda kalırsa hangi işin tamamlandığı ve kartın bu hâliyle yoklama alıp alamayacağı yazar, Yeniden dene kaldığı yerden sürer. Koyu önizlemede 58px numara. Sonuç sayfası cihazı ve sıradaki işleri (etiketle, derse yükle) gösterir.
- **Cihaz ayrıntısı:** koyu kartta durum cümlesi, çizim ve değerler (kurulum, anahtar sürümü, ders sayısı); altında cihazın dersleri. "Anahtarı yenile" ve "Devre dışı bırak" sonuçlarını söyler ve onay ister: yenilenince, öğrencilerin henüz göndermediği makbuzlar reddedilir. İnternet yokken devre dışı bırakma başlamaz. Sunucu onaylayana kadar cihaz kapanmış görünmez: düğme "Kapatılıyor"da kalır, 6 saniye cevap gelmezse nedeni altında yazar.

### Avatar
Ad soyadın baş harfleri, `tr-TR` büyük harfiyle. Ton, adın karmasıyla altı çiftten seçilir: `brand-s` / `brand-d`, `ok-s` / `ok-ink`, `warn-s` / `warn-ink`, `bad-s` / `bad`, #EEE9FF / #5B3CC4, #E0F4F7 / #0E6A80. Son iki çift yalnızca avatar tonudur, başka yerde kullanılmaz. Boylar 60 / 44 / 38 / 32 / 30px.

## Do's and Don'ts

### Do:
- **Yolda olan her kaydı amber çizgiyle göster:** geniş yüzeyde `--stripe`, küçük işarette `--stripe-hot`. Geç için düz `warn` kullan.
- **Durum kelimelerini aynen kullan:** Burda, Yolda, Geç, Gelmedi, Mazeretli, Listede yok. Çip, karo, lejant, matris ve uygulamada aynı kelime, aynı renk, aynı doku.
- **Kaydın yerini dürüstçe söyle:** Cihaz → Telefon → Panel yolculuğu, makbuzun telefonda kalan süresi, "N öğrenci yolda" şeridi.
- **Değişen ve hizalanan her rakama `.num` ver** (`font-variant-numeric: tabular-nums`).
- **Yeşil ve amber dolgunun üstüne `ink` koy;** açık durum zemininde `ok-ink` (#166534), `warn-ink` (#9A4A07) ya da `bad` yaz. Metin kontrastı en az 4.5:1.
- **Öğrenci numarasını maskele:** `2023•••045` (ilk dört hane, üç nokta, son üç hane). Akışta, listede, öneride ve profilde aynı biçim.
- **Hareketi tek orkestrasyon tut:** telefon akışı, canlı panel varışları, rakam yuvarlanması. Girişte `--spring`, yerleşmede `--ease`.
- **Sonsuz animasyonu (nabız, çizgi kayması, radar, dönen adım) yalnızca etkileşimli ve canlı yüzeyde çalıştır;** statik kopyalarda durdur.
- **`prefers-reduced-motion`'ı destekle:** süreler neredeyse sıfır, döngü bir kez, radar gizli, akış zamanlaması dörtte bir.
- **İç yarıçapı dış yarıçap eksi boşluk olarak hesapla** (Eş Merkezli Köşe Kuralı).
- **Kartları kenarsız ve ortam gölgeli kur;** sınır gerekiyorsa içe halka kullan.
- **İkon ve illüstrasyonu satır içi SVG olarak çiz:** 24px ızgara, 1.9 çizgi, yuvarlak uç.
- **Durum hücrelerini yalnız renge bırakma:** her hücre ve çubuk `aria-label` ile durumu söylesin.
- **Dersi kodu ve adıyla yaz** ("BM305 · Nesnelerin İnterneti"), sınıfı koduyla ("B204"). Sınıf yalnızca derslik demektir.
- **Öğrenci listesini derse bağla:** sayılar ("62 kayıtlı öğrenci") dersin listesinden gelir (şimdilik elle girilir); listeye başka yoldan giren öğrenci etiketle görünür.
- **Bilmediğini söyleme:** veri gelmeden sayı, kanıt olmadan Gelmedi, onay gelmeden "Burda!" yazma.
- **Elle yapılan her değişikliğin izini göster:** kaynak satırında "Elle · gerekçe", öğrenciye bildirim.
- **Tasarımdaki bütün ad, numara ve sayıları sentetik tut** ve sayfada "Tüm veriler sentetik" diye belirt.

### Don't:
- **`text-transform: uppercase` kullanma;** büyük harf gerekiyorsa `toLocaleUpperCase('tr-TR')`.
- **Caveat'ı "burda" adı ve "Burda!" anı dışında kullanma.**
- **Adın kırmızı ünlemini başka bir şeye taşıma;** kırmızı süs, vurgu ya da marka rengi değildir.
- **Marka mavisini bir yoklama sonucu için kullanma;** mavi eylem, seçim ve "şimdi" demektir.
- **Yolda olan kaydı düz renk, gri ya da Gelmedi gibi gösterme;** Gelmedi sayısına katma.
- **Yeşil (#22C55E) ya da amber (#F59E0B) dolgunun üstüne beyaz yazı koyma.**
- **Kavramsal metafor kostümü (tabela, imza kâğıdı, çini, donanım paneli taklidi) ya da gri SaaS tablosu kurma.**
- **Raster görsel, fotoğraf ya da ikon fontu ekleme.**
- **Kartın dış kenarına çizgi çekme.**
- **Dinlenen ekrana süs için hareket koyma.**
- **Tam öğrenci numarasını hiçbir listede gösterme.**
- **"Sınıf" kelimesini öğrenci grubu ("BM 3-A") anlamında kullanma;** öğrenciler derse kayıtlıdır, sınıfa değil.
- **Kontrol sınırını `line-2` ile çizme;** onay kutusu ve kapalı anahtar `ctl` kullanır.
