#pragma once
#include <Arduino.h>

// Faz 0 ayarları. NVS'te durur, seri komutlarla değişir (bkz. main.cpp `help`).
struct Settings {
  String deviceId;     // varsayılan: MAC'in son 3 baytından "esp-a1b2c3"
  String apSsid;       // "burda-B204" biçimi
  String apPass;       // WPA2, en az 8 karakter
  String eventId;      // öğretmenin telefonu yükler (POST /api/event) ya da seri `event <id>`
  int64_t eventStart;  // yüklenen oturumun saatleri (epoch ms); seri komutla verilince 0
  int64_t eventEnd;
  int64_t ticketAt;    // son kabul edilen biletin imzalandığı an: daha eskisi geri yüklenemez
  uint8_t maxConn;     // SoftAP'nin aynı anda kabul ettiği telefon (1–15)
  uint16_t kickMs;     // cevaptan sonra telefonun düşürülme gecikmesi
  uint16_t idleMs;     // kayıt bırakmayan telefonun ağda kalabileceği süre
  bool offerRouter;    // DHCP ağ geçidi verir mi (iOS'un ağı nasıl gördüğünü dener)
  float txDbm;         // verici gücü, sınıfın büyüklüğüne göre düşürülür
  uint8_t channel;
};

extern Settings settings;

void settingsLoad();
void settingsSave();
