#pragma once
#include <Arduino.h>

// Yoklama ağı (SoftAP), bağlı telefonların zaman çizelgesi ve telefonu ağdan düşürme.
// Telefon kayıttan kickMs, kayıt bırakmazsa bağlandıktan idleMs sonra düşürülür (PROJE.md §6).
// MAC adresi yalnızca telefon bağlıyken RAM'de durur.
namespace ap {

void begin();
void restart();  // ayar değişince ağı yeniden aç
void loop();     // zamanı gelen telefonları düşürür

// HTTP tarafından çağrılır. ip ağ bayt sırasında (esp_ip4_addr_t.addr).
void noteHello(uint32_t ip);
void noteCheckin(uint32_t ip);  // kickMs sonra düşür
void resetStats();

void printStatus(Print &out);
void printStats(Print &out);
String statsJson();

}  // namespace ap
