# burda cihazı: donanım

Öğretmenin taşıdığı, pille çalışan yoklama cihazı. İlk 1–10 prototip hazır parçalarla elde toplanır. Seri üretimde (50+) ESP32-S3 modülü, şarj, saat ve düğmeler tek bir karta (PCB) alınır.

## Parçalar

| Parça | Ne için | Not |
|---|---|---|
| **LILYGO T7-S3** (ESP32-S3-WROOM-1-N16R8) | Cihazın kendisi | Geliştirme kartıyla aynı yonga (16 MB flash, 8 MB PSRAM), firmware aynı. Kartta LiPo şarjı (TP4054, 500 mA), güç düğmesi, reset ve BOOT düğmesi, USB-C var. 31,2 × 39 mm. Pin başlıkları lehimlenmez (kutuya sığmaz). |
| **LiPo pil 3,7 V ~2500 mAh, 104050** (10 × 40 × 50 mm) | Birkaç gün pille çalışma | **Koruma devreli (PCM) olmalı.** Kartta aşırı deşarj koruması yok. Fiş: 2 pinli **JST 1,25 mm** (GH/MX1.25). Pil çoğu zaman PH 2,0 mm fişle gelir; o zaman fiş değiştirilir. **Kutuplara bakın** (aşağıda). |
| **DS3231 saat modülü, pilli** | Elektrik kesilince de saati korumak (K17) | En çok 28 × 18 × 8 mm olmalı: kartın altına sığsın. Örnek: Adafruit DS3231 #5188 (25,4 × 17,8 × 7,8 mm, CR1220 pil ayrıca alınır) ya da Raspberry Pi için yapılan mini DS3231 (dişi soketi sökülüp kablolar doğrudan lehimlenir). ZS-042 (38 × 22 × 14 mm) bu kutuya sığmaz. Pil yuvası olmayan modülde elektrik kesilince saat durur; cihaz bunu anlar ve saatini ilk yüklemeyle kurar. |
| Kutu (3D baskı) | Gövde ve kapak | `kutu.scad` dosyası. Dış ölçü 87,6 × 54,6 × 17,8 mm. |
| 2 × M2 × 6 vida (kendinden kılavuzlu) | Kartı gövdeye tutturmak | Anten tarafındaki iki delikten. |
| 4 × M2 × 10 havşa başlı vida (kendinden kılavuzlu) | Kapak | |
| İnce kablo (AWG 26–28), çift taraflı köpük bant | DS3231 bağlantısı, pil ve modülü sabitlemek | |

## Bağlantı

Kart ile DS3231 arasında 4 kablo var. Kablolar kartın sol başlık deliklerine doğrudan lehimlenir (pin başlığı takılmaz, kutuya sığmaz).

| DS3231 | T7-S3 (sol başlık) |
|---|---|
| VCC | 3V3 (iç sıra) |
| GND | GND (dış sıra, en üstte) |
| SDA | 8 (iç sıra) |
| SCL | 9 (dış sıra) |

Kartın arkasındaki STEMMA QT / Qwiic soketi kullanılmaz; firmware saati GPIO8/9'dan okur. Şemada soketin uç sırası (VCC ve GND) standart Qwiic sırasından farklı görünüyor; doğrulanmadan hazır kabloyla takılırsa modül yanabilir.

**Pil kutupları:** Fişi takmadan önce kartın arkasındaki pil soketinin yanındaki **+** işaretiyle pil kablosunun kırmızı ucunun aynı tarafta olduğuna bakın. Pil satıcıları fişi farklı kutupla bağlayabiliyor. Kartta ters kutup koruması var, yine de takmadan bakın.

## Kullanım

- **Açma ve kapama:** Ön yüzdeki düğme (kartın kendi güç düğmesi). Kol solda kapalı, sağda açık. Kapalıyken ESP32 tamamen kapanır, USB-C takılıysa pil yine şarj olur.
- **Şarj:** USB-C ile, telefon şarj aletiyle. 500 mA'de 2500 mAh yaklaşık 5–6 saatte dolar. Kartın mavi şarj ışığı alt yüzdedir, kutu beyaz ya da doğal renkte basılırsa içeriden görünür.
- **Işıklar** (kapaktaki pencere):
  - Kırmızı: güç. Kart beslendiği sürece yanar, uykuda da yanar.
  - Yeşil:
    - 3 saniyede bir kısa yanıyorsa cihaz hazırdır (saati ve anahtarı var).
    - Saniyede iki kez yanıyorsa makbuz veremez (saat ya da anahtar yok).
    - Çift yanıyorsa pil azalmıştır.
    - Hiç yanmıyorsa cihaz uyuyordur.
- **Uyku:** Ders yokken (kurulu dersin 30 dk öncesinden bitişinden 10 dk sonrasına kadar dışında) 30 dakika hiçbir telefon bağlanmazsa cihaz kendini uyutur. Pil 3,3 V'un altına inerse de uyur. Uyandırmak için düğmeyi kapatıp açın.
- **Reset:** Sol yandaki küçük delikten ataşla. Kazara basılmasın diye düğme duvardan ~4 mm içeridedir. Normal kullanımda gerekmez; açıp kapamak yeter.

## Pil süresi (hesap, ölçülecek)

| Durum | Akım | 2500 mAh ile |
|---|---|---|
| Yoklama ağı açık | ~110 mA | ~18 saat açık kalma |
| Uykuda | ~0,7 mA (çoğu kırmızı güç ışığı) | aylar |

Öğretmen cihazı derste açarsa ve cihaz dersten sonra uyursa günde 4 ders saatiyle **3–4 gün** gider. Unutulup açık kalırsa 30 dakika sonra uyur. Kırmızı güç ışığının direnci (R22) sökülürse uyku akımı ~0,1 mA'e iner.

## Kutu

`kutu.scad` (OpenSCAD) iki parçadır: gövde ve kapak.

```bash
openscad -D 'parca="govde"' -o govde.stl kutu.scad
openscad -D 'parca="kapak"' -o kapak.stl kutu.scad
```

- **Yerleşim:**
  - Kart solda; USB-C ve güç düğmesi ön duvarda, anten arka tarafta.
  - DS3231 kartın altında, tabana köpük bantla yapışır.
  - Pil sağda, kartın yanında. Metal pil anteni zayıflatır, bu yüzden kartın altına konmaz.
  - Pilin kablosu aradaki perdenin önündeki oluktan kartın altındaki sokete gider.
- **Malzeme:** PETG önerilir. PLA güneşte kalan arabada yumuşar. Katman 0,2 mm, %20 doluluk, destek gerekmez (gövde dibi, kapak üst yüzü tablaya gelir).
- **İlk baskı bir deneme baskısıdır.** Kart ölçüleri üreticinin çiziminden alındı. Kartı oturtup USB-C deliğine, düğme koluna, reset deliğine ve ışık penceresine bakın. Kayıklık varsa dosyanın başındaki `İnce ayar` değerlerini düzeltin.

**Montaj sırası**

1. DS3231'e 4 kabloyu lehimleyin, modülün pilini takın.
2. Kabloları kartın 3V3, GND, 8 ve 9 deliklerine lehimleyin.
3. DS3231'i gövdenin tabanına, kartın altına gelecek yere bantlayın (anten tarafından uzak, ön yarıya).
4. Pili sağ bölmeye bantlayın, kablosunu oluktan geçirin, fişini kartın arkasındaki sokete takın (kutuplara bakın).
5. Kartı yerine oturtun: USB-C ön duvardaki deliğe girer, güç düğmesinin kolu yarığa oturur. Arkadan iki M2 × 6 vidayla tutturun.
6. Düğmeyi açıp `status` ile bakın (aşağıda), sonra kapağı 4 vidayla kapatın.

## Firmware

T7-S3'ün USB-C'si yongaya doğrudan bağlıdır (ayrı USB-seri yongası yok). Firmware bu kart için ayrı derlenir:

```bash
cd firmware
pio run -e t7s3 -t upload
```

Kart ilk yüklemede görünmezse: BOOT düğmesini basılı tutup USB-C'yi takın, sonra yükleyin. Panelden USB ile kurulum (Cihazlar → Cihaz ekle) aynı çalışır. Kurulum için güç düğmesi açık olmalı.

`status` çıktısında şu satırlara bakın:

- `rtc`: DS3231 görülüyor mu, saati tutuyor mu.
- `pil`: gerilim ve yaklaşık yüzde.
- `uyku`: ne zaman uyuyacağı.

## Güvenlik

- Yalnızca koruma devreli LiPo kullanın. Şişmiş, ezilmiş ya da delinmiş pili kullanmayın.
- Pili kutuya sıkıştırmayın. Bölme 0,5 mm paylı, kapaktaki kaburgalar pili yalnızca yerinde tutar.
- Lehim yaparken pil fişi takılı olmasın.
