#include "power.h"

#include <WiFi.h>
#include <esp_sleep.h>

#include "screen.h"
#include "settings.h"
#include "timekeep.h"
#include "token.h"

namespace power {
namespace {

constexpr uint32_t kIdleMs = 30UL * 60 * 1000;          // ders yokken bu kadar etkinlik olmazsa uyu
constexpr int64_t kBeforeMs = 30LL * 60 * 1000;         // dersten önce uyanık kalınan süre
constexpr int64_t kAfterMs = 10LL * 60 * 1000;          // dersten sonra
constexpr uint32_t kHoldMs = 2000;                      // düğmeyi bu kadar basılı tutmak kapatır
constexpr int kLowMv = 3500;                            // uyarı (~%5)
constexpr int kCutMv = 3300;                            // uyu (hücreyi aşırı deşarjdan koru)
constexpr int kUsbMv = 4350;                            // üstü: USB takılı, bölücü şarj gerilimini görür

uint32_t lastActive = 0;
int lastMv = 0;
uint8_t lowCount = 0;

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

bool buttonDown() {
#if defined(BURDA_BUTTON_A)
  bool down = digitalRead(BURDA_BUTTON_A) == LOW;
#if defined(BURDA_BUTTON_B)
  down = down || digitalRead(BURDA_BUTTON_B) == LOW;
#endif
  return down;
#else
  return false;
#endif
}

// Kısa basış ekranı açar; 2 sn basılı tutmak kapatır.
void buttons(uint32_t now) {
#if defined(BURDA_BUTTON_A)
  static uint32_t downAt = 0;
  static bool held = false;
  if (buttonDown()) {
    if (!downAt) {
      downAt = now;
      held = false;
      touch();
      screen::wake();
    } else if (!held && now - downAt >= kHoldMs) {
      held = true;
      off("düğmeyle kapatıldı");
    }
  } else {
    downAt = 0;
  }
#else
  (void)now;
#endif
}

// LED (T7-S3): hazırken 3 sn'de bir kısa yanar; değilse yarım saniyede bir; pil azsa çift yanar.
void led(uint32_t now) {
#ifdef BURDA_LED_PIN
  bool ready = timekeep::valid() && token::hasKey();
  bool low = lastMv > 1000 && lastMv < kLowMv;
  uint32_t period = ready ? 3000 : 500, t = now % period;
  bool on = t < 60 || (low && t >= 200 && t < 260);
  digitalWrite(BURDA_LED_PIN, on ? HIGH : LOW);
#else
  (void)now;
#endif
}

}  // namespace

void begin() {
#ifdef BURDA_POWER_EN_PIN
  pinMode(BURDA_POWER_EN_PIN, OUTPUT);
  digitalWrite(BURDA_POWER_EN_PIN, HIGH);
  delay(20);  // pil ölçümü ve ekran gücü otursun
#endif
#ifdef BURDA_LED_PIN
  pinMode(BURDA_LED_PIN, OUTPUT);
#endif
#ifdef BURDA_BUTTON_A
  pinMode(BURDA_BUTTON_A, INPUT);
#endif
#ifdef BURDA_BUTTON_B
  pinMode(BURDA_BUTTON_B, INPUT);
#endif
  lastMv = readMv();
  lastActive = millis();
}

void touch() { lastActive = millis(); }

void off(const char *why) {
#if defined(BURDA_BUTTON_A)
  Serial.printf("[güç] kapanıyor: %s. Açmak için düğmeye basın.\n", why);
#else
  Serial.printf("[güç] uyku: %s. Uyandırmak için güç düğmesini kapatıp açın.\n", why);
#endif
  screen::message("Kapanıyor", why);
  delay(1200);
  screen::off();
#ifdef BURDA_LED_PIN
  digitalWrite(BURDA_LED_PIN, LOW);
#endif
  WiFi.mode(WIFI_OFF);
#if defined(BURDA_BUTTON_A)
  // Basılı düğme bırakılmadan uyunursa hemen uyanır.
  for (uint32_t t = millis(); buttonDown() && millis() - t < 10000;) delay(10);
  delay(50);
  uint64_t mask = 1ULL << BURDA_BUTTON_A;
#ifdef BURDA_BUTTON_B
  mask |= 1ULL << BURDA_BUTTON_B;
#endif
  esp_sleep_enable_ext1_wakeup(mask, ESP_EXT1_WAKEUP_ANY_LOW);
#endif
#ifdef BURDA_POWER_EN_PIN
  digitalWrite(BURDA_POWER_EN_PIN, LOW);
#endif
  Serial.flush();
  esp_deep_sleep_start();
}

void loop() {
  uint32_t now = millis();
  buttons(now);
  led(now);
  static uint32_t lastCheck = 0;
  if (now - lastCheck < 10000) return;
  lastCheck = now;
  lastMv = readMv();
  if (WiFi.softAPgetStationNum() > 0) touch();
#ifdef BURDA_AUTO_SLEEP
  // 2,5 V altı ölçüm pil yok ya da uç bağlı değil demek; tek ölçüme güvenilmez (30 sn sürmeli).
  lowCount = (lastMv > 2500 && lastMv < kCutMv) ? lowCount + 1 : 0;
  if (lowCount >= 3) off("pil bitti, şarj edin");
  if (idleLeftMs() == 0) off("ders yok, 30 dk kimse bağlanmadı");
#endif
}

int batteryMv() { return lastMv; }

int batteryPct() {
  if (lastMv <= 1000) return -1;
  if (lastMv >= kUsbMv) return -2;
  // Yük altında LiPo (≈100 mA); yaklaşık.
  static const int mv[] = {3300, 3500, 3600, 3700, 3750, 3800, 3900, 4000, 4100, 4180};
  static const int pct[] = {0, 5, 12, 30, 40, 50, 65, 80, 92, 100};
  if (lastMv <= mv[0]) return 0;
  for (int i = 1; i < 10; i++)
    if (lastMv < mv[i]) return pct[i - 1] + (pct[i] - pct[i - 1]) * (lastMv - mv[i - 1]) / (mv[i] - mv[i - 1]);
  return 100;
}

uint32_t idleLeftMs() {
#ifdef BURDA_AUTO_SLEEP
  if (inEventWindow()) return UINT32_MAX;
  uint32_t idle = millis() - lastActive;
  return idle >= kIdleMs ? 0 : kIdleMs - idle;
#else
  return UINT32_MAX;
#endif
}

void print(Print &out) {
#ifdef BURDA_BAT_PIN
  int pct = batteryPct();
  if (pct == -1) out.println("  pil         ölçülemedi (pil takılı mı?)");
  else if (pct == -2) out.println("  pil         USB'den besleniyor (şarj olurken pil ölçülemez)");
  else out.printf("  pil         %.2f V, yaklaşık %%%d\n", lastMv / 1000.0, pct);
#endif
#ifdef BURDA_AUTO_SLEEP
  uint32_t left = idleLeftMs();
  if (left == UINT32_MAX) out.println("  uyku        ders penceresinde, uyunmaz");
  else out.printf("  uyku        %lu dk sonra (telefon bağlanır, düğmeye ya da komut gelirse ertelenir)\n",
                  (unsigned long)(left / 60000));
#endif
  (void)out;
}

}  // namespace power
