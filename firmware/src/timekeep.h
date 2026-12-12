#pragma once
#include <Arduino.h>

// Cihaz saati (PROJE.md §3.2 clock). Makbuzun saati buradan gelir; saat bilinmiyorsa makbuz verilmez.
// Kaynaklar: "ntp" (okul ağı), "manual" (USB/seri, panelin kurulumda yazdığı saat).
// DS3231 desteği donanım gelince eklenecek ("rtc").
namespace timekeep {

bool valid();
int64_t nowMs();          // epoch ms, geçersizse 0
const char *source();     // "ntp" | "manual" | "none"
void setManual(int64_t epochSec);
void noteNtp();           // sta NTP'den saat aldığında çağırır
void print(Print &out);

}  // namespace timekeep
