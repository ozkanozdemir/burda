#pragma once
#include <Arduino.h>

// Cihaz saati (PROJE.md §3.2 clock). Makbuzun saati buradan gelir; saat bilinmiyorsa makbuz verilmez.
// Kaynaklar: "rtc" (açılışta DS3231'den okunan, elektrik kesintisinde pille korunan saat), "ntp" (okul ağı),
// "manual" (USB/seri, panelin kurulumda yazdığı saat), "ticket" (öğretmenin yüklediği imzalı biletin issuedAt'i:
// DS3231'i olmayan ya da pili biten cihaz saatsiz başlar, ilk yüklemeyle saati olur).
// Saat NTP'den, elle ya da biletle kurulunca DS3231'e de yazılır; bir sonraki açılış "rtc" ile başlar.
namespace timekeep {

void begin();             // DS3231'i arar, saati varsa cihaz saatini ondan kurar
void loop();              // saat başı cihaz saatinin kaymasını DS3231'e göre düzeltir
bool valid();
int64_t nowMs();          // epoch ms, geçersizse 0
const char *source();     // "rtc" | "ntp" | "manual" | "ticket" | "none"
void setManual(int64_t epochSec);
// Sunucunun imzaladığı an: gerçek saat en az bu kadardır. Saat yoksa ya da geride kalmışsa ileri alır, geri almaz.
void noteTicket(int64_t issuedAtMs);
void noteNtp();           // sta NTP'den saat aldığında çağırır
void print(Print &out);

}  // namespace timekeep
