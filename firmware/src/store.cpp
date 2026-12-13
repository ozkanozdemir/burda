#include "store.h"

#include <LittleFS.h>

#include <vector>

namespace store {
namespace {
constexpr const char *kIssued = "/issued.tsv";
bool ok = false;
uint32_t count = 0;
SemaphoreHandle_t mtx;

struct Lock {
  Lock() { xSemaphoreTake(mtx, portMAX_DELAY); }
  ~Lock() { xSemaphoreGive(mtx); }
};
}  // namespace

void begin() {
  mtx = xSemaphoreCreateMutex();
  ok = LittleFS.begin(true, "/littlefs", 10, "littlefs");
  if (!ok) {
    Serial.println("[store] LittleFS açılamadı, makbuz kaydı tutulmayacak");
    return;
  }
  File f = LittleFS.open(kIssued, "r");
  if (f) {
    while (f.available())
      if (f.read() == '\n') count++;
    f.close();
  }
  Serial.printf("[store] LittleFS hazır, %lu makbuz kaydı, %lu KB boş\n", (unsigned long)count,
                (unsigned long)((LittleFS.totalBytes() - LittleFS.usedBytes()) / 1024));
}

// Kayıt dönüşümlü: dosya kMaxBytes'ı geçince bir öncekinin (issued.old.tsv) yerine geçer, yenisi açılır.
// ~60 bayt/satır: dosya başına ~4000 makbuz, iki dosya en az birkaç haftalık yedek tutar ve LittleFS dolmaz.
constexpr const char *kIssuedOld = "/issued.old.tsv";
constexpr size_t kMaxBytes = 256 * 1024;

void appendIssued(const String &eventId, const String &phoneKeyId, int64_t deviceTime) {
  if (!ok) return;
  Lock l;
  File f = LittleFS.open(kIssued, "a");
  if (!f) return;
  if (f.size() > kMaxBytes) {
    f.close();
    LittleFS.remove(kIssuedOld);
    LittleFS.rename(kIssued, kIssuedOld);
    count = 0;
    f = LittleFS.open(kIssued, "a");
    if (!f) return;
  }
  f.printf("%s\t%s\t%lld\n", eventId.c_str(), phoneKeyId.c_str(), (long long)deviceTime);
  f.close();
  count++;
}

uint32_t issuedCount() { return count; }

void printIssued(Print &out, int last) {
  if (!ok) return;
  Lock l;
  File f = LittleFS.open(kIssued, "r");
  if (!f || count == 0) {
    out.println("  makbuz kaydı yok");
    return;
  }
  std::vector<String> tail;
  while (f.available()) {
    tail.push_back(f.readStringUntil('\n'));
    if ((int)tail.size() > last) tail.erase(tail.begin());
  }
  f.close();
  out.printf("  toplam %lu, son %u:\n", (unsigned long)count, (unsigned)tail.size());
  for (auto &s : tail) out.printf("  %s\n", s.c_str());
}

void clearIssued() {
  if (!ok) return;
  Lock l;
  LittleFS.remove(kIssued);
  LittleFS.remove(kIssuedOld);
  count = 0;
}

}  // namespace store
