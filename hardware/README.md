# burda cihazı: donanım

Öğretmenin taşıdığı, pille çalışan yoklama cihazının prototipi: ESP32-S3-DevKitC-1, TP4056 şarj modülü, MT3608 yükseltici ve LiPo pil, 3D baskı bir kutuda. Firmware `env:burda`. Seri üretimde (50+) ESP32-S3 modülü, şarj, saat ve anahtar tek bir karta (PCB) alınır.

## Parçalar

| Parça | Ne için | Not |
|---|---|---|
| **ESP32-S3-DevKitC-1** (N16R8: 16 MB flash, 8 MB PSRAM) | Cihazın kendisi | İki USB-C (UART ve yerel USB), RGB ve güç ışığı. Pin başlıkları aşağı bakar. |
| **TP4056 USB-C şarj modülü**, koruma devreli | Pili şarj etmek | 1 A. Kırmızı ışık şarj sürerken, mavi ışık dolunca yanar. |
| **MT3608 yükseltici** (micro USB'li) | Pilin 3,7 V'unu karta 5 V olarak vermek | Trimpotla 5,0 V'a ayarlanır. |
| **3,7 V 1000 mAh LiPo**, koruma devreli | Pille çalışma | Kutu 52 × 34 × 5,6 mm'ye kadar pil alır. |
| **Mini sürgülü anahtar** SS12D00G3 (3 bacak) | Açma ve kapama | Firmware bu kurulumda uyumaz; anahtar olmazsa pil hep boşalır. |
| **Raspberry Pi DS3231 RTC modül** | Elektrik kesilince de saati korumak (K17) | PROJE.md'de zorunlu. Kutuda pilin üstünde yeri var. Takılmazsa cihaz saatini öğretmenin ilk yüklemesinden alır. |
| 4 × M2 × 8 havşa başlı vida (kendinden kılavuzlu) | Kapak | |
| İnce kablo (AWG 26), çift taraflı köpük bant, kapton bant | Bağlantılar; pili ve modülleri sabitlemek | Dupont kablolar kutuya sığmaz, kablolar lehimlenir. |

## Bağlantı

| Nereden | Nereye |
|---|---|
| Pil + / − | TP4056 B+ / B− |
| TP4056 OUT+ | anahtar → MT3608 IN+ |
| TP4056 OUT− | MT3608 IN− |
| MT3608 OUT+ (5,0 V'a ayarlı) | kart 5V (J1, USB ucundan 2. pin) |
| MT3608 OUT− | kart GND (J1, USB ucundaki pin) |

| DS3231 | Kart |
|---|---|
| VCC (+) | 3V3 |
| GND (−) | GND |
| SDA (D) | GPIO8 |
| SCL (C) | GPIO9 |

**Pil kutupları:** Kırmızı uç TP4056'nın B+ ucuna gider. Ters bağlanan pil modülü yakar.

## Kullanım

- **Açma ve kapama:** Ön duvardaki anahtar. Kartın güç ışığı kapaktaki delikten görünür.
- **Şarj:** Ön duvardaki alttaki USB-C (TP4056) ile, telefon şarj aletiyle. Boş pil yaklaşık 1,5 saatte dolar; anahtar kapalıyken de şarj olur. Şarj ışığı kutunun içinde kalır, dışarıdan görünmez.
- **Kurulum ve seri port:** Üstteki iki USB-C kartındır; UART (COM) portunu kullanın (`firmware/README.md`). Takmadan önce anahtarı kapatın: yükselticinin 5 V'u ile USB'nin 5 V'u birleşmesin.
- **Pil süresi (hesap, ölçülmedi):** Yoklama ağı açıkken kart ~110 mA çeker; yükselticinin kaybıyla pilden ~175 mA çekilir. 1000 mAh ile **yaklaşık 5 saat**. Cihaz kendini kapatmaz; dersten sonra anahtarı kapatın.

## Kutu

`kutu-devkitc-s3.scad` (OpenSCAD) iki parçadır: gövde ve kapak. Dış ölçü 79,7 × 66,3 × 22,5 mm.

```bash
openscad -D 'parca="govde"' -o devkitc-s3-govde.stl kutu-devkitc-s3.scad
openscad -D 'parca="kapak"' -o devkitc-s3-kapak.stl kutu-devkitc-s3.scad
openscad -D 'parca="kontrol"' kutu-devkitc-s3.scad    # parçaların kutu modelleriyle yerleşim
openscad -D 'parca="cakisma"' -o /tmp/c.stl kutu-devkitc-s3.scad   # boş çıkmalı
```

- **Yerleşim:**
  - Kart bir yanda, pinleri aşağıda. Pin plastiği iki rayın üstüne oturur, pinler rayların kanalına girer. Kartın montaj deliği olmadığı için kartı raylar, ön duvardaki USB penceresi ve kapağın modüle basan çıkıntısı tutar.
  - TP4056 kartın altında, iki rayın arasında durur. USB-C'si kartın iki USB-C'sinin altındadır. Üç USB-C de ön duvarda.
  - Pil öbür yanda tabanda, MT3608 köpük bantla pilin üstünde, DS3231 MT3608'in yanında. Anahtar ön duvarda, sığ bir cebin içinde; kazara itilmez, tırnakla itilir.
  - Anten ucunun yanı boş: pil ve modüller antene yaklaşmaz.
  - Kapakta kartın RGB ve güç ışıkları için iki delik var.
- **Ölçülerin kaynağı:** Kart Espressif'in çiziminden (62,74 × 25,4 mm). TP4056, MT3608 ve pil satıcı ölçülerinden, ışıkların ve USB-C'lerin yeri fotoğraftan. **Basmadan önce kumpasla ölçün:** dosyanın başındaki `İnce ayar` bölümünde kartın boyu, pin plastiği ve pin boyu, pilin üç ölçüsü ve MT3608'in trimpotla yüksekliği var. Pil `pil` değerinden büyükse sığmaz.
- **TP4056 ve MT3608'in pin başlıklarını sökün** ya da dibinden kesin. MT3608 pilin üstüne oturur; pin uçları pile batmasın diye altına köpük bant, pilin üstüne kapton bant yapıştırın.
- **Kartın BOOT ve RST düğmeleri** kapalı kutuda erişilemez. Gerekirse kapağı açın.
- **Malzeme:** PETG; PLA güneşte kalan arabada yumuşar. Katman 0,2 mm, %20 doluluk, destek gerekmez. Kapak üst yüzü tablaya gelecek şekilde basılır (STL öyle döndürülmüştür).
- **İlk baskı bir deneme baskısıdır.** Parçaları oturtup USB-C'lere, anahtara ve ışık deliklerine bakın. Kayıklık varsa `İnce ayar` değerlerini düzeltin.

**Montaj sırası**

1. MT3608'i USB ile besleyip trimpotla çıkışı 5,0 V'a ayarlayın. Sonra iki modülün de pin başlıklarını sökün.
2. Kabloları lehimleyin (tablolar yukarıda). Kartın 5V ve GND kablolarını kartı kutuya koymadan önce, J1'in USB ucundaki iki pine lehimleyin.
3. Anahtarı ön duvardaki çerçeveye kolu dışarı bakacak şekilde itin, sıcak silikonla sabitleyin.
4. TP4056'yı köpük bantla rayların arasına yapıştırın: USB-C'si alttaki pencereye girer, arka ucu dayanağa değer.
5. Pili bölmeye, MT3608'i ve DS3231'i pilin üstüne bantlayın.
6. Kartı yerleştirin: USB ucu önde, hafif eğik tutup USB-C'leri pencereye sokun, sonra anten ucunu indirin. Pinler rayların kanalına girer.
7. Anahtarı açıp ışığa ve `status` çıktısına bakın (`rtc` satırı DS3231'i gösterir), sonra kapağı 4 vidayla kapatın.

## Firmware

```bash
cd firmware
pio run -e burda -t upload
```

Kartı UART (COM) portundan bağlayın, anahtar kapalı olsun. Panelden USB ile kurulum (Cihazlar → Cihaz ekle) aynı porttan çalışır.

## Güvenlik

- Yalnızca koruma devreli LiPo kullanın. Şişmiş, ezilmiş ya da delinmiş pili kullanmayın.
- Pili kutuya sıkıştırmayın; pil bölmesi her yanda 0,5 mm paylıdır.
- Lehim yaparken pil bağlı olmasın.

## Eski tasarımlar

LILYGO T-Display-S3 ve T7-S3 kartlarıyla yapılan tasarımlar (kutular, ekran sürücüsü, firmware ortamları) 2026-12-18'de kaldırıldı. Git geçmişinde 3583655 commit'inde duruyorlar.
