#pragma once
#include <Arduino.h>

// Pil, durum ışığı ve uyku (hardware/README.md). Pilli kartta (LILYGO T7-S3, env:t7s3) derleme bayraklarıyla açılır:
//   BURDA_BAT_PIN    pil gerilimini 100k/100k bölücüyle ölçen ADC ucu (T7-S3: GPIO2)
//   BURDA_LED_PIN    durum ışığı (T7-S3: GPIO17, yeşil)
//   BURDA_AUTO_SLEEP ders yokken ve kimse bağlanmazken cihaz kendini uyutur
// Bayraksız kartta (DevKitC, USB'den beslenir) hepsi boş geçer.
//
// Uyku derin uykudur ve uyandıran bir şey kurulmaz: güç düğmesini kapatıp açmak ya da reset uyandırır. Kurulu dersin
// penceresinde (başlamadan 30 dk önceden bitişten 10 dk sonraya) uyunmaz; dışında 30 dk telefon bağlanmazsa ve seri
// komut gelmezse uyunur. Pil 3,3 V'un altına inerse de uyunur (kartta aşırı deşarj koruması yok, hücreyi korur).
namespace power {

void begin();
void loop();
void touch();       // seri komut gibi etkinlikler uykuyu erteler
int batteryMv();    // ölçülmüyorsa 0
int batteryPct();   // yaklaşık, ölçülmüyorsa -1
void print(Print &out);

}  // namespace power
