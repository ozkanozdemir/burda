#pragma once
#include <Arduino.h>

// Okul ağına bağlanma denemesi (R8, K3). Bilgiler kaydedilmez, her açılışta yeniden verilir.
// Uyarı: STA bağlanınca AP onun kanalına geçer, bağlı telefonlar kopar (R9). Ders dışında deneyin.
namespace sta {

void begin();
void connectPsk(const String &ssid, const String &pass);
void connectEap(const String &ssid, const String &identity, const String &user, const String &pass);
void off();
void loop();  // bağlanınca bir kez saat ve internet testi yapar
void printStatus(Print &out);

}  // namespace sta
