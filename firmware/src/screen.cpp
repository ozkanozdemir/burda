#include "screen.h"

#ifdef BURDA_SCREEN

#include <Arduino_GFX_Library.h>
#include <WiFi.h>

#include "power.h"
#include "settings.h"
#include "store.h"
#include "timekeep.h"
#include "token.h"

namespace screen {
namespace {

// T-Display-S3 (LILYGO pin_config.h): DC 7, CS 6, WR 8, RD 9, D0–D7 39–42 ve 45–48, RES 5, arka ışık 38.
constexpr int kBacklight = 38;
constexpr uint32_t kOnMs = 30000;

Arduino_DataBus *bus = new Arduino_ESP32LCD8(7, 6, 8, 9, 39, 40, 41, 42, 45, 46, 47, 48);
Arduino_GFX *gfx = new Arduino_ST7789(bus, 5, 1 /* yatay */, true /* IPS */, 170, 320, 35, 0, 35, 0);

bool lit = false;
uint32_t litAt = 0;
uint8_t lastStations = 0;
uint32_t lastIssued = 0;
String drawn[5];  // satır başına son çizilen: aynıysa yeniden çizilmez (titreme olmasın)

// Yerleşik yazı tipinde ş, ğ, ı, İ yok: Türkçe harfler ASCII'ye sadeleşir.
String ascii(const char *s) {
  static const char *from[] = {"ç", "Ç", "ğ", "Ğ", "ı", "İ", "ö", "Ö", "ş", "Ş", "ü", "Ü"};
  static const char *to[] = {"c", "C", "g", "G", "i", "I", "o", "O", "s", "S", "u", "U"};
  String out = s;
  for (int i = 0; i < 12; i++) out.replace(from[i], to[i]);
  return out;
}

void line(int i, int y, uint8_t size, uint16_t color, const String &text) {
  if (drawn[i] == text + color) return;
  drawn[i] = text + color;
  gfx->fillRect(0, y, 320, 8 * size, RGB565_BLACK);
  gfx->setTextSize(size);
  gfx->setTextColor(color, RGB565_BLACK);
  gfx->setCursor(4, y);
  gfx->print(text);
}

String hm(int64_t ms) {
  time_t s = ms / 1000;
  char b[8];
  strftime(b, sizeof(b), "%H:%M", localtime(&s));
  return b;
}

void draw() {
  int pct = power::batteryPct();
  String bat = pct == -2 ? "USB" : pct >= 0 ? "%" + String(pct) : "";
  String top = settings.apSsid;
  while (top.length() + bat.length() < 26) top += ' ';
  line(0, 4, 2, pct >= 0 && pct <= 10 ? RGB565_RED : RGB565_WHITE, top + bat);

  int64_t now = timekeep::nowMs();
  if (!token::hasKey()) line(1, 34, 4, RGB565_RED, "ANAHTAR YOK");
  else if (!timekeep::valid()) line(1, 34, 4, RGB565_ORANGE, "SAAT YOK");
  else if (!settings.eventEnd) line(1, 34, 4, RGB565_YELLOW, "DERS YOK");
  else if (now > settings.eventEnd) line(1, 34, 4, RGB565_DARKGREY, "DERS BITTI");
  else line(1, 34, 4, RGB565_LIME, "HAZIR");

  line(2, 82, 2, RGB565_WHITE, settings.eventId.length() > 26 ? settings.eventId.substring(0, 26) : settings.eventId);
  line(3, 106, 2, RGB565_LIGHTGREY, settings.eventEnd ? hm(settings.eventStart) + "-" + hm(settings.eventEnd) : "");

  String clock = timekeep::valid() ? hm(now) : "--:--";
  String counts = String(store::issuedCount()) + " makbuz " + String(WiFi.softAPgetStationNum()) + " bagli";
  while (clock.length() + counts.length() < 26) clock += ' ';
  line(4, 146, 2, RGB565_WHITE, clock + counts);
}

}  // namespace

void begin() {
  pinMode(kBacklight, OUTPUT);
  digitalWrite(kBacklight, LOW);
  gfx->begin();
  gfx->fillScreen(RGB565_BLACK);
  wake();
}

void wake() {
  if (!lit) {
    gfx->displayOn();
    gfx->fillScreen(RGB565_BLACK);
    for (auto &d : drawn) d = "";
    digitalWrite(kBacklight, HIGH);
    lit = true;
  }
  litAt = millis();
}

void off() {
  digitalWrite(kBacklight, LOW);
  gfx->displayOff();
  lit = false;
}

void message(const char *title, const char *sub) {
  wake();
  gfx->fillScreen(RGB565_BLACK);
  for (auto &d : drawn) d = "";
  gfx->setTextColor(RGB565_WHITE, RGB565_BLACK);
  gfx->setTextSize(4);
  gfx->setCursor(4, 50);
  gfx->print(ascii(title));
  gfx->setTextSize(2);
  gfx->setCursor(4, 100);
  gfx->print(ascii(sub));
}

void loop() {
  uint8_t stations = WiFi.softAPgetStationNum();
  uint32_t issued = store::issuedCount();
  if (stations > lastStations || issued != lastIssued) wake();
  lastStations = stations;
  lastIssued = issued;
  if (!lit) return;
  if (millis() - litAt > kOnMs) {
    off();
    return;
  }
  static uint32_t lastDraw = 0;
  if (millis() - lastDraw < 500) return;
  lastDraw = millis();
  draw();
}

}  // namespace screen

#endif  // BURDA_SCREEN
