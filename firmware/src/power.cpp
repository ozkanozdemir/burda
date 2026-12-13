#include "power.h"

#include <WiFi.h>
#include <esp_sleep.h>

#include "settings.h"
#include "timekeep.h"
#include "token.h"

namespace power {
namespace {

constexpr uint32_t kIdleMs = 30UL * 60 * 1000;          // ders yokken bu kadar etkinlik olmazsa uyu
constexpr int64_t kBeforeMs = 30LL * 60 * 1000;         // dersten önce uyanık kalınan süre
constexpr int64_t kAfterMs = 10LL * 60 * 1000;          // dersten sonra
constexpr int kLowMv = 3500;                            // ışık uyarır (~%5)
constexpr int kCutMv = 3300;                            // uyu (hücreyi aşırı deşarjdan koru)

uint32_t lastActive = 0;
int lastMv = 0;

int readMv() {
#ifdef BURDA_BAT_PIN
  uint32_t sum = 0;
  for (int i = 0; i < 8; i++) sum += analogReadMilliVolts(BURDA_BAT_PIN);
  return (int)(sum / 8) * 2;  // 100k/100k bölücü
#else
  return 0;
#endif
}

bool inEventWindow() {
  if (!timekeep::valid() || !settings.eventEnd) return false;
  int64_t now = timekeep::nowMs();
  return now >= settings.eventStart - kBeforeMs && now <= settings.eventEnd + kAfterMs;
}

[[maybe_unused]] void sleepNow(const char *why) {
  Serial.printf("[güç] uyku: %s. Uyandırmak için güç düğmesini kapatıp açın.\n", why);
  Serial.flush();
#ifdef BURDA_LED_PIN
  digitalWrite(BURDA_LED_PIN, LOW);
#endif
  WiFi.mode(WIFI_OFF);
  esp_deep_sleep_start();  // uyandıran kaynak yok: güç ya da reset
}

// Hazırken (saat ve anahtar var) 3 sn'de bir kısa yanar; değilse yarım saniyede bir; pil azsa çift yanar.
void led(uint32_t now) {
#ifdef BURDA_LED_PIN
  bool ready = timekeep::valid() && token::hasKey();
  bool low = lastMv && lastMv < kLowMv;
  uint32_t period = ready ? 3000 : 500, t = now % period;
  bool on = t < 60 || (low && t >= 200 && t < 260);
  digitalWrite(BURDA_LED_PIN, on ? HIGH : LOW);
#endif
}

}  // namespace

void begin() {
#ifdef BURDA_LED_PIN
  pinMode(BURDA_LED_PIN, OUTPUT);
#endif
  lastMv = readMv();
  lastActive = millis();
}

void touch() { lastActive = millis(); }

void loop() {
  uint32_t now = millis();
  led(now);
  static uint32_t lastCheck = 0;
  if (now - lastCheck < 10000) return;
  lastCheck = now;
  lastMv = readMv();
  if (WiFi.softAPgetStationNum() > 0) touch();
#ifdef BURDA_AUTO_SLEEP
  // 1 V altı ölçüm pil yok demek (yalnız USB'den besleniyor ya da uç bağlı değil).
  if (lastMv > 1000 && lastMv < kCutMv) sleepNow("pil bitti, şarj edin");
  if (!inEventWindow() && now - lastActive > kIdleMs) sleepNow("ders yok, 30 dk kimse bağlanmadı");
#endif
}

int batteryMv() { return lastMv; }

int batteryPct() {
  if (lastMv <= 1000) return -1;
  // Yük altında LiPo (≈100 mA); yaklaşık.
  static const int mv[] = {3300, 3500, 3600, 3700, 3750, 3800, 3900, 4000, 4100, 4180};
  static const int pct[] = {0, 5, 12, 30, 40, 50, 65, 80, 92, 100};
  if (lastMv <= mv[0]) return 0;
  for (int i = 1; i < 10; i++)
    if (lastMv < mv[i]) return pct[i - 1] + (pct[i] - pct[i - 1]) * (lastMv - mv[i - 1]) / (mv[i] - mv[i - 1]);
  return 100;
}

void print(Print &out) {
#ifdef BURDA_BAT_PIN
  if (batteryPct() < 0) out.println("  pil         ölçülemedi (pil takılı mı?)");
  else out.printf("  pil         %.2f V, yaklaşık %%%d\n", lastMv / 1000.0, batteryPct());
#ifdef BURDA_AUTO_SLEEP
  if (inEventWindow()) out.println("  uyku        ders penceresinde, uyunmaz");
  else
    out.printf("  uyku        %lu dk sonra (telefon bağlanır ya da komut gelirse ertelenir)\n",
               (unsigned long)((kIdleMs - min(kIdleMs, millis() - lastActive)) / 60000));
#endif
#endif
  (void)out;
}

}  // namespace power
