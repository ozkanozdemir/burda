// DS3231 yazmaç dönüşümü, masaüstünde: c++ -std=c++17 -I src host_test/rtc_regs_test.cpp -o /tmp/rtc && /tmp/rtc
#include <cstdio>
#include <cstdlib>
#include <ctime>

#include "rtc_regs.h"

using namespace rtc_regs;

static int fails = 0;
#define CHECK(c)                                          \
  do {                                                    \
    if (!(c)) {                                           \
      std::printf("FAIL %s:%d  %s\n", __FILE__, __LINE__, #c); \
      if (++fails > 10) std::exit(1);                     \
    }                                                     \
  } while (0)

int main() {
  // Bilinen an: 2026-12-13 10:41:16 UTC, Pazar.
  uint8_t r[7];
  CHECK(encode(1797158476, r));
  const uint8_t want[7] = {0x16, 0x41, 0x10, 7, 0x13, 0x12, 0x26};
  for (int i = 0; i < 7; i++) CHECK(r[i] == want[i]);
  CHECK(decode(want) == 1797158476);

  // 2000–2099 boyunca gidiş-dönüş, alanlar gmtime ile aynı (artık yıllar, 29 Şubat, ay ve yıl sonları).
  for (int64_t t = kMin; t < kMax; t += 86400 * 3 + 3607) {
    CHECK(encode(t, r));
    CHECK(decode(r) == t);
    time_t tt = (time_t)t;
    struct tm g;
    gmtime_r(&tt, &g);
    CHECK(unbcd(r[0]) == (unsigned)g.tm_sec && unbcd(r[1]) == (unsigned)g.tm_min && unbcd(r[2]) == (unsigned)g.tm_hour);
    CHECK(unbcd(r[4]) == (unsigned)g.tm_mday && unbcd(r[5]) == (unsigned)g.tm_mon + 1 &&
          unbcd(r[6]) == (unsigned)(g.tm_year - 100));
    CHECK(r[3] == (g.tm_wday == 0 ? 7 : g.tm_wday));
  }
  const int64_t edges[] = {kMin, kMin + 59, 951782400 /* 2000-02-29 */, 4102444799, 1767225599 /* 2025-12-31 23:59:59 */};
  for (int64_t t : edges) {
    CHECK(encode(t, r));
    CHECK(decode(r) == t);
  }

  // Aralık dışı yazılmaz.
  CHECK(!encode(kMin - 1, r));
  CHECK(!encode(kMax, r));

  // 12 saat kipi: 12 AM = 00, 12 PM = 12, 1 PM = 13.
  uint8_t am12[7] = {0, 0, 0x40 | 0x12, 1, 0x01, 0x01, 0x26};
  uint8_t pm12[7] = {0, 0, 0x40 | 0x20 | 0x12, 1, 0x01, 0x01, 0x26};
  uint8_t pm1[7] = {0, 0, 0x40 | 0x20 | 0x01, 1, 0x01, 0x01, 0x26};
  const int64_t jan1 = 1767225600;  // 2026-01-01 00:00 UTC
  CHECK(decode(am12) == jan1);
  CHECK(decode(pm12) == jan1 + 12 * 3600);
  CHECK(decode(pm1) == jan1 + 13 * 3600);

  // Bozuk okumalar: ay 0, gün 0, saniye 60, 0xFF dolu yazmaçlar.
  uint8_t badMonth[7] = {0, 0, 0, 1, 0x01, 0x00, 0x26};
  uint8_t badDay[7] = {0, 0, 0, 1, 0x00, 0x01, 0x26};
  uint8_t badSec[7] = {0x60, 0, 0, 1, 0x01, 0x01, 0x26};
  uint8_t ff[7] = {0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF};
  CHECK(decode(badMonth) == -1);
  CHECK(decode(badDay) == -1);
  CHECK(decode(badSec) == -1);
  CHECK(decode(ff) == -1);

  std::printf(fails ? "%d hata\n" : "rtc_regs: tamam\n", fails);
  return fails ? 1 : 0;
}
