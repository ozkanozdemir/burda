#include "rtc.h"

#include <Wire.h>

#include "rtc_regs.h"

namespace rtc {
namespace {

constexpr uint8_t kAddr = 0x68;
constexpr int kSda = BURDA_I2C_SDA, kScl = BURDA_I2C_SCL;
constexpr uint8_t kRegTime = 0x00, kRegControl = 0x0E, kRegStatus = 0x0F, kRegTemp = 0x11;
constexpr uint8_t kOsf = 0x80;

bool found = false;

bool readRegs(uint8_t reg, uint8_t *buf, uint8_t n) {
  Wire.beginTransmission(kAddr);
  Wire.write(reg);
  if (Wire.endTransmission(false) != 0) return false;
  if (Wire.requestFrom(kAddr, n) != n) return false;
  for (uint8_t i = 0; i < n; i++) buf[i] = Wire.read();
  return true;
}

bool writeRegs(uint8_t reg, const uint8_t *buf, uint8_t n) {
  Wire.beginTransmission(kAddr);
  Wire.write(reg);
  Wire.write(buf, n);
  return Wire.endTransmission() == 0;
}

}  // namespace

bool begin() {
  Wire.begin(kSda, kScl, 100000);
  Wire.beginTransmission(kAddr);
  found = Wire.endTransmission() == 0;
  if (found) {
    // Kontrol: osilatör pilde de çalışsın (EOSC=0), kare dalga ve alarm kesmesi kapalı (INTCN=1). Varsayılanla aynı;
    // başka bir araç değiştirdiyse geri alınır.
    const uint8_t ctl = 0x1C;
    writeRegs(kRegControl, &ctl, 1);
  }
  return found;
}

bool present() { return found; }

bool stopped() {
  uint8_t st;
  return found && readRegs(kRegStatus, &st, 1) && (st & kOsf);
}

bool read(int64_t *epochSec) {
  uint8_t st, r[7];
  if (!found || !readRegs(kRegStatus, &st, 1) || (st & kOsf) || !readRegs(kRegTime, r, 7)) return false;
  int64_t t = rtc_regs::decode(r);
  if (t < 0) return false;
  *epochSec = t;
  return true;
}

bool write(int64_t epochSec) {
  uint8_t r[7];
  if (!found || !rtc_regs::encode(epochSec, r) || !writeRegs(kRegTime, r, 7)) return false;
  // Durum: OSF silinir; 32 kHz çıkışı kapatılır (kullanılmıyor, pilden akım çeker).
  const uint8_t st = 0x00;
  return writeRegs(kRegStatus, &st, 1);
}

float tempC() {
  uint8_t t[2];
  if (!found || !readRegs(kRegTemp, t, 2)) return NAN;
  return (int8_t)t[0] + (t[1] >> 6) * 0.25f;
}

}  // namespace rtc
