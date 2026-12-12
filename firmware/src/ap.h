#pragma once
#include <Arduino.h>

// Yoklama ağı (SoftAP), bağlı telefonların zaman çizelgesi ve telefonu ağdan düşürme.
// MAC adresleri yalnızca RAM'de, etkinlik boyunca tutulur (PROJE.md §6).
namespace ap {

void begin();
void restart();  // ayar değişince ağı yeniden aç
void loop();     // zamanı gelen telefonları düşürür

// HTTP tarafından çağrılır. ip ağ bayt sırasında (esp_ip4_addr_t.addr).
void noteHello(uint32_t ip);
void noteCheckin(uint32_t ip);  // telefonu hatırla, kickMs sonra düşür

void resetEvent();  // kaydı olan telefonların listesini sil
void resetStats();

void printStatus(Print &out);
void printStats(Print &out);
String statsJson();

}  // namespace ap
