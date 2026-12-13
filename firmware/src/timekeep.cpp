#include "timekeep.h"

#include <sys/time.h>

#include "rtc.h"

namespace timekeep {
namespace {

const char *src = "none";
bool rtcSynced = false;  // DS3231'deki saat cihaz saatiyle aynı kaynaktan (okundu ya da yazıldı)

void setClock(int64_t ms, const char *from) {
  struct timeval tv = {(time_t)(ms / 1000), (suseconds_t)((ms % 1000) * 1000)};
  settimeofday(&tv, nullptr);
  src = from;
  // DS3231 saniye çözünürlüklü: en yakın saniyeye yuvarlanır (en çok ±0,5 sn).
  rtcSynced = rtc::write((ms + 500) / 1000);
}

}  // namespace

void begin() {
  if (!rtc::begin()) return;
  int64_t s;
  if (rtc::read(&s) && s > 1700000000) {
    struct timeval tv = {(time_t)s, 0};
    settimeofday(&tv, nullptr);
    src = "rtc";
    rtcSynced = true;
  }
}

void loop() {
  // ESP32'nin kristali günde birkaç saniye kayabilir, DS3231 (sıcaklık dengeli) yılda yaklaşık bir dakika. Cihaz
  // haftalarca açık kalabildiği için saat başı DS3231'e bakılır; 2 sn'den az fark saniye yuvarlamasıdır, dokunulmaz.
  static uint32_t last = 0;
  if (millis() - last < 3600000UL) return;
  last = millis();
  int64_t s;
  if (!rtcSynced || !valid() || !rtc::read(&s)) return;
  int64_t diff = s - (int64_t)time(nullptr);
  if (diff >= 2 || diff <= -2) {
    struct timeval tv = {(time_t)s, 0};
    settimeofday(&tv, nullptr);
    Serial.printf("[saat] DS3231'e göre %+lld sn düzeltildi\n", (long long)diff);
  }
}

bool valid() {
  struct timeval tv;
  gettimeofday(&tv, nullptr);
  return strcmp(src, "none") != 0 && tv.tv_sec > 1700000000;
}

int64_t nowMs() {
  if (!valid()) return 0;
  struct timeval tv;
  gettimeofday(&tv, nullptr);
  return (int64_t)tv.tv_sec * 1000 + tv.tv_usec / 1000;
}

const char *source() { return valid() ? src : "none"; }

void setManual(int64_t epochSec) { setClock(epochSec * 1000, "manual"); }

void noteNtp() {
  // SNTP cihaz saatini kurmuştur; aynı an yeniden yazılır ve DS3231'e geçer.
  struct timeval tv;
  gettimeofday(&tv, nullptr);
  setClock((int64_t)tv.tv_sec * 1000 + tv.tv_usec / 1000, "ntp");
}

void noteTicket(int64_t issuedAtMs) {
  if (valid() && nowMs() >= issuedAtMs) return;
  setClock(issuedAtMs, "ticket");
}

void print(Print &out) {
  if (!valid()) {
    out.println("  saat        bilinmiyor (makbuz verilmez; 'time <unix-sn>' ile yazın)");
  } else {
    time_t now = time(nullptr);
    struct tm t;
    localtime_r(&now, &t);
    out.printf("  saat        %04d-%02d-%02d %02d:%02d:%02d (%s)\n", t.tm_year + 1900, t.tm_mon + 1, t.tm_mday,
               t.tm_hour, t.tm_min, t.tm_sec, src);
  }
  int64_t s = 0;
  if (!rtc::present()) {
    out.printf("  rtc         DS3231 yok (SDA GPIO%d, SCL GPIO%d); saat yeniden başlatınca kaybolur\n", BURDA_I2C_SDA, BURDA_I2C_SCL);
  } else if (rtc::stopped()) {
    out.println("  rtc         DS3231 saati durmuş (pil bitti ya da hiç kurulmadı); saat yazılınca düzelir");
  } else if (!rtc::read(&s)) {
    out.println("  rtc         DS3231 okunamadı");
  } else if (s <= 1700000000 || !valid()) {
    out.println("  rtc         DS3231 saati eski; saat yazılınca düzelir");
  } else {
    out.printf("  rtc         DS3231, fark %+lld sn, %.2f °C\n", (long long)(s - (int64_t)time(nullptr)), rtc::tempC());
  }
}

}  // namespace timekeep
