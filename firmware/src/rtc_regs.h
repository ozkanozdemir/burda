#pragma once
#include <stdint.h>

// DS3231 saat yazmaçları (0x00–0x06): saniye, dakika, saat, haftanın günü, gün, ay, yıl; BCD. Saat UTC tutulur,
// yıl 2000–2099. Arduino'ya bağlı değil: masaüstünde sınanır (host_test/rtc_regs_test.cpp).
namespace rtc_regs {

inline uint8_t bcd(unsigned v) { return (uint8_t)(((v / 10) << 4) | (v % 10)); }
inline unsigned unbcd(uint8_t v) { return (v >> 4) * 10 + (v & 0x0F); }

// 1970-01-01'den bu yana gün ↔ Gregoryen tarih (H. Hinnant, days_from_civil / civil_from_days).
inline int64_t daysFromCivil(int y, unsigned m, unsigned d) {
  y -= m <= 2;
  const int era = (y >= 0 ? y : y - 399) / 400;
  const unsigned yoe = (unsigned)(y - era * 400);
  const unsigned doy = (153 * (m > 2 ? m - 3 : m + 9) + 2) / 5 + d - 1;
  const unsigned doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
  return (int64_t)era * 146097 + (int64_t)doe - 719468;
}

inline void civilFromDays(int64_t z, int *y, unsigned *m, unsigned *d) {
  z += 719468;
  const int64_t era = (z >= 0 ? z : z - 146096) / 146097;
  const unsigned doe = (unsigned)(z - era * 146097);
  const unsigned yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365;
  const unsigned doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
  const unsigned mp = (5 * doy + 2) / 153;
  *d = doy - (153 * mp + 2) / 5 + 1;
  *m = mp < 10 ? mp + 3 : mp - 9;
  *y = (int)(yoe + era * 400) + (*m <= 2);
}

constexpr int64_t kMin = 946684800;   // 2000-01-01 UTC
constexpr int64_t kMax = 4102444800;  // 2100-01-01 UTC

// Epoch saniye → 7 yazmaç (24 saat kipi). Aralık dışıysa false.
inline bool encode(int64_t t, uint8_t r[7]) {
  if (t < kMin || t >= kMax) return false;
  const int64_t days = t / 86400;
  const unsigned sod = (unsigned)(t % 86400);
  int y;
  unsigned m, d;
  civilFromDays(days, &y, &m, &d);
  r[0] = bcd(sod % 60);
  r[1] = bcd(sod / 60 % 60);
  r[2] = bcd(sod / 3600);
  r[3] = (uint8_t)((days + 3) % 7 + 1);  // 1 = Pazartesi (1970-01-01 Perşembe); DS3231 yalnızca sayar
  r[4] = bcd(d);
  r[5] = bcd(m);
  r[6] = bcd((unsigned)(y - 2000));
  return true;
}

// 7 yazmaç → epoch saniye. Alanlar geçersizse (bozuk okuma, hiç kurulmamış modül) -1.
inline int64_t decode(const uint8_t r[7]) {
  const unsigned s = unbcd(r[0] & 0x7F), mi = unbcd(r[1] & 0x7F);
  unsigned h;
  if (r[2] & 0x40) h = unbcd(r[2] & 0x1F) % 12 + ((r[2] & 0x20) ? 12 : 0);  // 12 saat kipi (başka araç yazdıysa)
  else h = unbcd(r[2] & 0x3F);
  const unsigned d = unbcd(r[4] & 0x3F), m = unbcd(r[5] & 0x1F), y = unbcd(r[6]);
  if (s > 59 || mi > 59 || h > 23 || d < 1 || d > 31 || m < 1 || m > 12 || y > 99) return -1;
  return daysFromCivil(2000 + (int)y, m, d) * 86400 + h * 3600 + mi * 60 + s;
}

}  // namespace rtc_regs
