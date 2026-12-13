#pragma once
#include <Arduino.h>

// Pil, açma kapama ve uyku (hardware/README.md). Pilli kartlarda derleme bayraklarıyla açılır:
//   BURDA_BAT_PIN       pil gerilimini 100k/100k bölücüyle ölçen ADC ucu (T-Display-S3: GPIO4, T7-S3: GPIO2)
//   BURDA_POWER_EN_PIN  çevre birimlerinin (ekran, pil ölçümü) gücü; açılışta HIGH, uykuda LOW (T-Display-S3: GPIO15)
//   BURDA_BUTTON_A/B    açma kapama düğmeleri (T-Display-S3: GPIO14 ve GPIO0, kartta yukarı çekili): kısa basış ekranı
//                       açar, 2 sn basılı tutmak cihazı kapatır (derin uyku), uykudayken basış açar
//   BURDA_LED_PIN       durum ışığı (T7-S3: GPIO17)
//   BURDA_AUTO_SLEEP    ders yokken ve kimse bağlanmazken cihaz kendini uyutur
// Bayraksız kartta (DevKitC, USB'den beslenir) hepsi boş geçer.
//
// Kurulu dersin penceresinde (başlamadan 30 dk önceden bitişten 10 dk sonraya) uyunmaz; dışında 30 dk telefon
// bağlanmazsa, düğmeye basılmazsa ve seri komut gelmezse uyunur. Pil 3,3 V'un altında kalırsa da uyunur (kartlarda
// aşırı deşarj koruması yok, hücreyi korur). Düğmesiz kartta (T7-S3) uykudan güç düğmesi kapatılıp açılarak çıkılır.
namespace power {

void begin();
void loop();
void touch();       // seri komut, düğme gibi etkinlikler uykuyu erteler
void off(const char *why);  // derin uyku
int batteryMv();    // ölçülmüyorsa 0
int batteryPct();   // yaklaşık; ölçülmüyorsa -1, USB'den besleniyorsa (pil okunamaz) -2
uint32_t idleLeftMs();      // uykuya kalan süre; ders penceresindeyse ya da uyku yoksa UINT32_MAX
void print(Print &out);

}  // namespace power
