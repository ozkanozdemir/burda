#pragma once
#include <Arduino.h>

// Cihaz saati (PROJE.md §3.2 clock). Makbuzun saati buradan gelir; saat bilinmiyorsa makbuz verilmez.
// Kaynaklar: "ntp" (okul ağı), "manual" (USB/seri, panelin kurulumda yazdığı saat), "ticket" (öğretmenin yüklediği
// imzalı biletin issuedAt'i: RTC'siz cihaz her açılışta saatsiz başlar, ilk yüklemeyle saati olur).
// DS3231 desteği donanım gelince eklenecek ("rtc").
namespace timekeep {

bool valid();
int64_t nowMs();          // epoch ms, geçersizse 0
const char *source();     // "ntp" | "manual" | "ticket" | "none"
void setManual(int64_t epochSec);
// Sunucunun imzaladığı an: gerçek saat en az bu kadardır. Saat yoksa ya da geride kalmışsa ileri alır, geri almaz.
void noteTicket(int64_t issuedAtMs);
void noteNtp();           // sta NTP'den saat aldığında çağırır
void print(Print &out);

}  // namespace timekeep
