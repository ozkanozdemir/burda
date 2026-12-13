// burda firmware — Faz 1: makbuz (PROJE.md K17). SoftAP + HTTP API, telefonu düşürme, okul ağı denemesi.
// Ayrıntı: ../README.md, ../../PROJE.md §3.2, §3.3, §9.

#include <Arduino.h>
#include <WiFi.h>

#include <vector>

#include "ap.h"
#include "api.h"
#include "power.h"
#include "screen.h"
#include "settings.h"
#include "sta.h"
#include "store.h"
#include "timekeep.h"
#include "token.h"

namespace {

const char *kHelp = R"(komutlar:
  status                      genel durum
  stats [reset]               ölçüm sayaçları (R1)
  time <unix-sn>              saati yaz (panelin kurulumda yaptığı; DS3231'e de yazılır)
  key                         anahtar sürümü ve parmak izi
  key new [onay]              yeni cihaz anahtarı üret (bir kez gösterilir; anahtar varsa onay ister)
  issued [n]                  son n makbuz kaydı
  issued clear                makbuz kaydını sil
  selftest                    sahte telefon için makbuz üret
  event <id>                  etkinliği değiştir (öğretmenin telefonu da yükler: POST /api/event)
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
  Serial.printf("burda %s  etkinlik %s  makbuz kaydı %lu\n", settings.deviceId.c_str(), settings.eventId.c_str(),
                (unsigned long)store::issuedCount());
  if (settings.eventEnd) {
    char a[8], b[8];
    time_t s0 = settings.eventStart / 1000, s1 = settings.eventEnd / 1000;
    strftime(a, sizeof(a), "%H:%M", localtime(&s0));
    strftime(b, sizeof(b), "%H:%M", localtime(&s1));
    Serial.printf("  oturum      %s–%s (telefondan yüklendi)\n", a, b);
  }
  ap::printStatus(Serial);
  sta::printStatus(Serial);
  timekeep::print(Serial);
  power::print(Serial);
  token::printInfo(Serial);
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
  else if (c == "time" && n == 2) {
    int64_t sec = atoll(a[1].c_str());
    if (sec < 1700000000) {
      Serial.println("geçersiz: unix saniye bekleniyor (ör. 1765540000)");
      return;
    }
    timekeep::setManual(sec);
    timekeep::print(Serial);
  } else if (c == "key" && n >= 2 && a[1] == "new") {
    // Anahtar varsa yenilemek cihazı yeniden kurulana kadar kullanılamaz yapar: kazara yazılmasın.
    if (token::hasKey() && !(n == 3 && a[2] == "onay")) {
      Serial.println("Mevcut anahtar silinir; cihaz panelden yeniden kurulana kadar makbuz ve yükleme reddedilir.");
      Serial.println("Onaylamak için: key new onay");
      return;
    }
    token::newKey(Serial);
  }
  else if (c == "key") token::printInfo(Serial);
  else if (c == "issued" && n == 2 && a[1] == "clear") {
    store::clearIssued();
    Serial.println("makbuz kaydı silindi");
  } else if (c == "issued") store::printIssued(Serial, n == 2 ? constrain(a[1].toInt(), 1, 100) : 10);
  else if (c == "selftest") api::selftest(Serial);
  else if (c == "event" && n == 2) {
    settings.eventId = a[1];
    settings.eventStart = settings.eventEnd = 0;  // saatleri bilinmiyor; telefonla yüklenince gelir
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
  else if (c == "reboot") ESP.restart();
  else Serial.println("bilinmeyen komut, 'help' yazın");
}

String lineBuf;

void readSerial() {
  while (Serial.available()) {
    char ch = Serial.read();
    if (ch == '\r') continue;
    if (ch == '\n') {
      power::touch();
      // Şifre taşıyan komutlar (ap, sta, eap) seri kayda şifresiz yansıtılır.
      String echo = lineBuf;
      int sp = echo.lastIndexOf(' ');
      if (sp > 0 && (echo.startsWith("ap ") || echo.startsWith("sta ") || echo.startsWith("eap ")) &&
          echo.indexOf(' ') != sp)
        echo = echo.substring(0, sp) + " ***";
      Serial.printf("> %s\n", echo.c_str());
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
#if ARDUINO_USB_CDC_ON_BOOT
  Serial.setTxTimeoutMs(0);  // yerel USB: bilgisayar bağlı değilken yazmak beklemesin
#endif
  for (uint32_t t = millis(); !Serial && millis() - t < 2000;) delay(10);
  setenv("TZ", "<+03>-3", 1);
  tzset();

  Serial.println("\nburda firmware — Faz 1 (makbuz)");
  settingsLoad();
  timekeep::begin();
  power::begin();
  screen::begin();
  token::begin();
  store::begin();
  ap::begin();
  sta::begin();
  api::begin();
  printStatus();
  Serial.println("'help' ile komutlar");
}

void loop() {
  ap::loop();
  sta::loop();
  timekeep::loop();
  power::loop();
  screen::loop();
  readSerial();
  delay(10);
}
