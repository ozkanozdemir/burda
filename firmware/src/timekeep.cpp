#include "timekeep.h"

#include <sys/time.h>

namespace timekeep {
namespace {
const char *src = "none";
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

void setManual(int64_t epochSec) {
  struct timeval tv = {(time_t)epochSec, 0};
  settimeofday(&tv, nullptr);
  src = "manual";
}

void noteNtp() { src = "ntp"; }

void noteTicket(int64_t issuedAtMs) {
  if (valid() && nowMs() >= issuedAtMs) return;
  struct timeval tv = {(time_t)(issuedAtMs / 1000), (suseconds_t)((issuedAtMs % 1000) * 1000)};
  settimeofday(&tv, nullptr);
  src = "ticket";
}

void print(Print &out) {
  if (!valid()) {
    out.println("  saat        bilinmiyor (makbuz verilmez; 'time <unix-sn>' ile yazın)");
    return;
  }
  time_t now = time(nullptr);
  struct tm t;
  localtime_r(&now, &t);
  out.printf("  saat        %04d-%02d-%02d %02d:%02d:%02d (%s)\n", t.tm_year + 1900, t.tm_mon + 1, t.tm_mday, t.tm_hour,
             t.tm_min, t.tm_sec, src);
}

}  // namespace timekeep
