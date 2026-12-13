# burda cihazı: donanım

Öğretmenin taşıdığı, pille çalışan, ekranlı yoklama cihazı. İlk 1–10 prototip hazır parçalarla elde toplanır. Bütün parçalar direnc.net'ten alınabilir. Seri üretimde (50+) ESP32-S3 modülü, şarj, saat ve düğmeler tek bir karta (PCB) alınır.

## Parçalar (direnc.net, fiyatlar 2026-12-13)

| Parça | Ne için | Not |
|---|---|---|
| **LILYGO T-Display-S3** (ESP32-S3R8, 16 MB flash, 8 MB PSRAM), 1.370,88 TL | Cihazın kendisi | 1,9" renkli ekran; LiPo şarjı (580 mA) ve pil soketi kartta; iki düğme ve yanda reset; USB-C. 26,3 × 62 mm. Kılıflı sürüm gerekmez: o kılıfa pil sığmaz. |
| **3.7V 1800 mAh Li-Polymer Pil, Devreli** (10,2 × 34 × 50 mm), 273,66 TL | Birkaç gün pille çalışma | Koruma devreli. Fişi yok: kartla gelen pil kablosu (JST 1,25 mm, 2 pin) lehimlenir; gelmediyse ayrıca alın. **Kutuplara bakın** (aşağıda). |
| **Raspberry Pi DS3231 RTC Modül**, 244,80 TL | Elektrik kesilince de saati korumak (K17) | Küçük modül. Siyah dişi soket sökülür ya da kesilir, kablolar doğrudan lehimlenir. Düğme pili takılı gelmediyse modülün pil tipine uygun pil alın. |
| Kutu (3D baskı) | Gövde ve kapak | `kutu-tdisplay-s3.scad`, `tdisplay-s3-govde.stl`, `tdisplay-s3-kapak.stl`. Dış ölçü 68,6 × 46,6 × 24,6 mm. |
| 2 × M2 × 6 vida (kendinden kılavuzlu) | Kartı gövdeye tutturmak | Anten ucundaki iki delikten. |
| 4 × M2 × 8 havşa başlı vida (kendinden kılavuzlu) | Kapak | |
| İnce kablo (AWG 26–28), çift taraflı köpük bant, 0,5 mm ince köpük şerit | DS3231 bağlantısı; pil ve modülü sabitlemek; ekranın çevresi | |

Toplam yaklaşık 1.890 TL (direnc.net'te 1.500 TL üstü kargo ücretsiz).

## Bağlantı

Kart ile DS3231 arasında 4 kablo var. Kablolar kartın başlık deliklerine doğrudan lehimlenir (pin başlığı takılmaz).

| DS3231 | T-Display-S3 |
|---|---|
| VCC (+) | 3V3 |
| GND (−) | GND |
| SDA (D) | 18 (IIC SDA) |
| SCL (C) | 17 (IIC SCL) |

Ekran GPIO8/9'u kullandığı için saat bu kartta 18/17'dedir; firmware bunu `env:tdisplays3` ile bilir.

**Pil kutupları:** Kabloyu pile lehimlemeden önce kartın arkasındaki pil soketinin yanındaki **+** işaretine bakın; kırmızı uç + olmalı. Ters bağlanan pil kartı yakabilir.

## Kullanım

- **Açma ve kapama:** Ekranın altındaki iki düğmeden herhangi biri. Kısa basış ekranı açar. 2 saniye basılı tutmak cihazı kapatır: ekran söner, ağ kapanır, kart ~0,1 mA çeker. Kapalıyken düğmeye basınca açılır. Yeşil ışık: cihaz açık.
- **Ekran:** Pil için 30 saniye sonra söner. Düğmeye basınca, telefon bağlanınca ya da makbuz verilince yanar. Ekranda şunlar görünür:
  - üstte ağın adı ve pil yüzdesi (USB takılıyken "USB"),
  - durum: HAZIR, SAAT YOK, ANAHTAR YOK, DERS YOK ya da DERS BITTI,
  - kurulu dersin kimliği ve saatleri,
  - saat, makbuz ve bağlı telefon sayısı.
- **Şarj:** USB-C ile, telefon şarj aletiyle; 1800 mAh yaklaşık 3,5 saatte dolar. Kırmızı ışık şarj sürerken yanar. Cihaz kapalıyken de şarj olur.
- **Uyku:** Kurulu dersin 30 dk öncesinden bitişinden 10 dk sonrasına kadar uyumaz. Bu pencerenin dışında 30 dakika hiçbir telefon bağlanmaz ve düğmeye basılmazsa kendini kapatır. Pil 3,3 V'un altında kalırsa da kapanır. Açmak için düğmeye basın.
- **Reset:** Sağ yandaki küçük delikten ataşla. Kazara basılmasın diye düğme duvardan ~4 mm içeridedir. Normal kullanımda gerekmez.

## Pil süresi (hesap, ölçülecek)

| Durum | Akım | 1800 mAh ile |
|---|---|---|
| Yoklama ağı açık, ekran sönük | ~110 mA | ~14 saat açık kalma |
| Ekran yanarken | +~40 mA | |
| Kapalı (derin uyku) | ~0,1 mA | bir yıldan fazla |

Öğretmen cihazı derste açarsa ve cihaz dersten sonra kapanırsa, günde 4 ders saatiyle **yaklaşık 3 gün** gider. Unutulup açık kalırsa 30 dakika sonra kapanır.

## Kutu

`kutu-tdisplay-s3.scad` (OpenSCAD) iki parçadır: gövde ve kapak.

```bash
openscad -D 'parca="govde"' -o tdisplay-s3-govde.stl kutu-tdisplay-s3.scad
openscad -D 'parca="kapak"' -o tdisplay-s3-kapak.stl kutu-tdisplay-s3.scad
openscad -D 'parca="kontrol"' kutu-tdisplay-s3.scad   # kartın gerçek modeliyle yerleşim
```

- **Yerleşim:**
  - Pil tabanda, kartın altında. Anten ucunun altında pil yok, çünkü metal pil anteni zayıflatır.
  - Kart üstte, ekran kapaktaki pencereden görünür.
  - DS3231 kartın yanında, pilin üstünde durur.
- **Ölçülerin kaynağı:** LILYGO'nun 3B modeli (`ref/t-display-s3.stl`, MIT lisanslı) ve LILYGO'nun kendi kutusu. Ekran penceresi ve düğme yerleri oradan alındı.
- **Düğmeler:** Kapaktaki iki esnek dil, altlarındaki iticiyle kartın düğmelerine basar.
- **USB ucundaki duvar:** Dışta USB-C fişinin kalıbına 3 mm'lik cep var, fiş tam girsin diye. İçte pil fişine cep var: kartın pil soketi kart kenarına bakıyorsa fiş buraya taşar. İki cep USB'nin altında birleşir ve dışarıdan ~1 mm'lik ince bir yarık görünür.
- **Ekranın çevresi:** Kapak ekran camının 0,2 mm üstünde durur. Pencerenin çevresine, kapağın altına 0,5 mm ince köpük şerit yapıştırın: kart sallanmasın, cam çizilmesin.
- **Malzeme:** PETG önerilir; PLA güneşte kalan arabada yumuşar. Katman 0,2 mm, %20 doluluk, destek gerekmez.
- **İlk baskı bir deneme baskısıdır.** Kartı oturtup USB-C'ye, düğmelere, reset deliğine ve ekran penceresine bakın. Kayıklık varsa dosyanın başındaki `İnce ayar` değerlerini düzeltin.

**Montaj sırası**

1. Pil kablosunu pile lehimleyin, kutuplara bakın (kırmızı +).
2. DS3231'in soketini sökün. 4 kabloyu önce modüle, sonra kartın 3V3, GND, 18 ve 17 deliklerine lehimleyin (tablo yukarıda).
3. Pili gövdenin tabanına bantlayın, fişini kartın arkasındaki sokete takın.
4. Kartı yerleştirin: USB-C uçtaki deliğe girer, kartın USB ucu çıkıntıya oturur. Anten ucundan iki M2 × 6 vidayla tutturun.
5. DS3231'i kartın yanına, pilin üstüne bantlayın.
6. Düğmeye basıp ekrana ve `status` çıktısına bakın (aşağıda), sonra kapağı 4 vidayla kapatın.

## Firmware

T-Display-S3'ün USB-C'si yongaya doğrudan bağlıdır. Firmware bu kart için ayrı derlenir:

```bash
cd firmware
pio run -e tdisplays3 -t upload
```

Kart ilk yüklemede görünmezse: BOOT düğmesini basılı tutup USB-C'yi takın, sonra yükleyin. Panelden USB ile kurulum (Cihazlar → Cihaz ekle) aynı çalışır; cihaz açık olmalı.

`status` çıktısında şu satırlara bakın:

- `rtc`: DS3231 görülüyor mu, saati tutuyor mu.
- `pil`: gerilim ve yaklaşık yüzde. USB takılıyken pil ölçülemez.
- `uyku`: ne zaman kapanacağı.

## Güvenlik

- Yalnızca koruma devreli LiPo kullanın. Şişmiş, ezilmiş ya da delinmiş pili kullanmayın.
- Pili kutuya sıkıştırmayın; bölme 0,4 mm paylıdır.
- Lehim yaparken pil kartta takılı olmasın.

## Alternatif: LILYGO T7-S3 (yurt dışından)

Ekransız, daha ucuz kart: LILYGO'nun sitesinden (lilygo.cc) yaklaşık 8 dolar.

- Kartta gerçek bir güç düğmesi (kaydırmalı) ve LiPo şarjı var.
- Pil 2500 mAh 104050 olur, birkaç gün gider.
- Saat modülü GPIO8/9'a bağlanır.
- Firmware `env:t7s3`. Kutu `kutu-t7s3.scad` (`t7s3-govde.stl`, `t7s3-kapak.stl`), 87,6 × 54,6 × 17,8 mm.
- Kartın yeşil ışığı (GPIO17) durumu gösterir: hazırken 3 sn'de bir, değilse saniyede iki kez, pil azsa çift yanar.
