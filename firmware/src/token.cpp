#include "token.h"

#include <Preferences.h>
#include <esp_random.h>
#include <mbedtls/base64.h>
#include <mbedtls/md.h>
#include <mbedtls/sha256.h>

namespace token {
namespace {

uint8_t key[32];
uint8_t version = 0;  // 0: anahtar yok

void hmac(const uint8_t *k, size_t klen, const String &msg, uint8_t out[32]) {
  mbedtls_md_hmac(mbedtls_md_info_from_type(MBEDTLS_MD_SHA256), k, klen, (const uint8_t *)msg.c_str(), msg.length(),
                  out);
}

String b64(const uint8_t *p, size_t n) {
  char buf[96];
  size_t len = 0;
  mbedtls_base64_encode((unsigned char *)buf, sizeof(buf) - 1, &len, p, n);
  buf[len] = 0;
  return buf;
}

}  // namespace

void begin() {
  Preferences p;
  p.begin("burda-key", true);
  version = p.getUChar("kv", 0);
  if (version && p.getBytes("k", key, sizeof(key)) != sizeof(key)) version = 0;
  p.end();
}

bool hasKey() { return version != 0; }
uint8_t keyVersion() { return version; }

void newKey(Print &out) {
  esp_fill_random(key, sizeof(key));
  version = version == 255 ? 1 : version + 1;
  Preferences p;
  p.begin("burda-key", false);
  p.putBytes("k", key, sizeof(key));
  p.putUChar("kv", version);
  p.end();
  out.printf("KEY kv=%u %s\n", version, b64(key, sizeof(key)).c_str());
  out.println("Bu anahtar bir daha gösterilmez. Panel kurulumda provisionDevice'a iletir.");
}

void printInfo(Print &out) {
  if (!hasKey()) {
    out.println("  anahtar     yok (makbuz verilmez; 'key new' ile üretin)");
    return;
  }
  uint8_t h[32];
  mbedtls_sha256(key, sizeof(key), h, 0);
  out.printf("  anahtar     kv=%u, parmak izi %02x%02x%02x%02x\n", version, h[0], h[1], h[2], h[3]);
}

String tag(const String &deviceId, const String &eventId, const String &nonce, int64_t deviceTime,
           const char *timeSource, const String &phoneKeyId, const String &phoneSig) {
  if (!hasKey()) return "";
  uint8_t kEvent[32], t[32];
  hmac(key, sizeof(key), "event|" + eventId, kEvent);
  char head[24];
  snprintf(head, sizeof(head), "v1|%u|", version);
  String msg = String(head) + deviceId + "|" + eventId + "|" + nonce + "|" + String((long long)deviceTime) + "|" +
               timeSource + "|" + phoneKeyId + "|" + phoneSig;
  hmac(kEvent, sizeof(kEvent), msg, t);
  return b64(t, sizeof(t));
}

}  // namespace token
