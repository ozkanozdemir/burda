// burda firmware — Faz 0: SoftAP + HTTP API, telefonu düşürme, ECDSA süresi, okul ağı denemesi.
// Ayrıntı: ../README.md, ../../PROJE.md §9.

#include <Arduino.h>
#include <WiFi.h>

#include <vector>

#include "ap.h"
#include "api.h"
#include "settings.h"
#include "sta.h"
#include "verify.h"

namespace {

const char *kHelp = R"(komutlar:
  status                      genel durum
  stats [reset]               ölçüm sayaçları (R1)
  records                     alınan kayıtlar
  event <id>                  yeni etkinlik: kayıtları siler
  ap <ssid> <şifre>           yoklama ağının adı ve şifresi
  maxconn <1-15>              aynı anda bağlanabilecek telefon
  kick <ms>                   cevaptan sonra düşürme gecikmesi
  idle <ms>                   kayıt bırakmayan telefonun düşürülme süresi
  txpower <dBm>               verici gücü (2-21)
  channel <1-13>              AP kanalı
  router on|off               DHCP ağ geçidi versin mi
  sta <ssid> [şifre]          okul ağını dene (WPA2-Personal)
  eap <ssid> <kimlik> <kullanıcı> <şifre>   okul ağını dene (eduroam, PEAP)
  sta off                     okul ağından çık
  bench [n]                   ECDSA P-256 süresi
  reboot
boşluk içeren değerleri tırnakla yazın: ap "burda B204" sifre1234)";

std::vector<String> split(const String &line) {
  std::vector<String> out;
  String cur;
  bool quoted = false, any = false;
  for (char c : line) {
    if (c == '"') {
      quoted = !quoted;
      any = true;
    } else if (c == ' ' && !quoted) {
      if (any) out.push_back(cur);
      cur = "";
      any = false;
    } else {
      cur += c;
      any = true;
    }
  }
  if (any) out.push_back(cur);
  return out;
}

void printStatus() {
  Serial.printf("burda %s  etkinlik %s  kayıt %u\n", settings.deviceId.c_str(), settings.eventId.c_str(),
                (unsigned)api::recordCount());
  ap::printStatus(Serial);
  sta::printStatus(Serial);
  time_t now = time(nullptr);
  if (now > 1700000000) {
    struct tm t;
    localtime_r(&now, &t);
    Serial.printf("  saat        %04d-%02d-%02d %02d:%02d:%02d\n", t.tm_year + 1900, t.tm_mon + 1, t.tm_mday,
                  t.tm_hour, t.tm_min, t.tm_sec);
  } else {
    Serial.println("  saat        bilinmiyor");
  }
  Serial.printf("  bellek      heap %lu KB, PSRAM %lu KB boş\n", (unsigned long)(ESP.getFreeHeap() / 1024),
                (unsigned long)(ESP.getFreePsram() / 1024));
}

void handle(const String &line) {
  auto a = split(line);
  if (a.empty()) return;
  const String &c = a[0];
  size_t n = a.size();

  if (c == "help" || c == "?") Serial.println(kHelp);
  else if (c == "status") printStatus();
  else if (c == "stats" && n == 2 && a[1] == "reset") {
    ap::resetStats();
    Serial.println("sayaçlar sıfırlandı");
  } else if (c == "stats") ap::printStats(Serial);
  else if (c == "records") api::printRecords(Serial);
  else if (c == "event" && n == 2) {
    settings.eventId = a[1];
    settingsSave();
    api::resetEvent();
    Serial.printf("yeni etkinlik: %s\n", settings.eventId.c_str());
  } else if (c == "ap" && n == 3) {
    if (a[2].length() < 8) {
      Serial.println("şifre en az 8 karakter olmalı");
      return;
    }
    settings.apSsid = a[1];
    settings.apPass = a[2];
    settingsSave();
    ap::restart();
  } else if (c == "maxconn" && n == 2) {
    settings.maxConn = constrain(a[1].toInt(), 1, 15);
    settingsSave();
    ap::restart();
  } else if (c == "kick" && n == 2) {
    settings.kickMs = constrain(a[1].toInt(), 0, 60000);
    settingsSave();
    Serial.printf("düşürme %u ms sonra\n", settings.kickMs);
  } else if (c == "idle" && n == 2) {
    settings.idleMs = constrain(a[1].toInt(), 1000, 60000);
    settingsSave();
    Serial.printf("boşta kalan telefon %u ms sonra düşürülür\n", settings.idleMs);
  } else if (c == "txpower" && n == 2) {
    settings.txDbm = constrain(a[1].toFloat(), 2.0f, 21.0f);
    settingsSave();
    ap::restart();
  } else if (c == "channel" && n == 2) {
    settings.channel = constrain(a[1].toInt(), 1, 13);
    settingsSave();
    ap::restart();
  } else if (c == "router" && n == 2 && (a[1] == "on" || a[1] == "off")) {
    settings.offerRouter = a[1] == "on";
    settingsSave();
    ap::restart();
  } else if (c == "sta" && n == 2 && a[1] == "off") sta::off();
  else if (c == "sta" && (n == 2 || n == 3)) sta::connectPsk(a[1], n == 3 ? a[2] : "");
  else if (c == "eap" && n == 5) sta::connectEap(a[1], a[2], a[3], a[4]);
  else if (c == "bench") verify::bench(Serial, n == 2 ? constrain(a[1].toInt(), 1, 200) : 20);
  else if (c == "reboot") ESP.restart();
  else Serial.println("bilinmeyen komut, 'help' yazın");
}

String lineBuf;

void readSerial() {
  while (Serial.available()) {
    char ch = Serial.read();
    if (ch == '\r') continue;
    if (ch == '\n') {
      Serial.printf("> %s\n", lineBuf.c_str());
      handle(lineBuf);
      lineBuf = "";
    } else if (lineBuf.length() < 200) {
      lineBuf += ch;
    }
  }
}

}  // namespace

void setup() {
  Serial.begin(115200);
  for (uint32_t t = millis(); !Serial && millis() - t < 2000;) delay(10);
  setenv("TZ", "<+03>-3", 1);
  tzset();

  Serial.println("\nburda firmware — Faz 0");
  settingsLoad();
  ap::begin();
  sta::begin();
  api::begin();
  verify::bench(Serial, 5);
  printStatus();
  Serial.println("'help' ile komutlar");
}

void loop() {
  ap::loop();
  sta::loop();
  readSerial();
  delay(10);
}
