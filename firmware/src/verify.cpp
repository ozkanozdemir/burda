#include "verify.h"

#include <esp_random.h>
#include <esp_timer.h>
#include <mbedtls/base64.h>
#include <mbedtls/ecp.h>
#include <mbedtls/pk.h>
#include <mbedtls/sha256.h>

namespace verify {
namespace {

// P-256 SubjectPublicKeyInfo başlığı; arkasından 65 baytlık ham nokta gelir.
const uint8_t kSpkiPrefix[26] = {0x30, 0x59, 0x30, 0x13, 0x06, 0x07, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x02, 0x01,
                                 0x06, 0x08, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x03, 0x01, 0x07, 0x03, 0x42, 0x00};
constexpr size_t kSpkiLen = sizeof(kSpkiPrefix) + 65;

int rng(void *, unsigned char *buf, size_t len) {
  esp_fill_random(buf, len);
  return 0;
}

String b64(const uint8_t *p, size_t n) {
  char out[256];
  size_t len = 0;
  mbedtls_base64_encode((unsigned char *)out, sizeof(out) - 1, &len, p, n);
  out[len] = 0;
  return out;
}

}  // namespace

bool check(const char *pubKeyB64, const char *sigB64, const String &msg, uint32_t *micros) {
  uint8_t key[128], spki[kSpkiLen], sig[96], hash[32];
  size_t keyLen = 0, sigLen = 0;
  *micros = 0;
  if (mbedtls_base64_decode(key, sizeof(key), &keyLen, (const uint8_t *)pubKeyB64, strlen(pubKeyB64))) return false;
  if (mbedtls_base64_decode(sig, sizeof(sig), &sigLen, (const uint8_t *)sigB64, strlen(sigB64))) return false;

  if (keyLen == 65 && key[0] == 0x04) {
    memcpy(spki, kSpkiPrefix, sizeof(kSpkiPrefix));
    memcpy(spki + sizeof(kSpkiPrefix), key, 65);
  } else if (keyLen == kSpkiLen && memcmp(key, kSpkiPrefix, sizeof(kSpkiPrefix)) == 0) {
    memcpy(spki, key, kSpkiLen);
  } else {
    return false;  // P-256 değil
  }

  mbedtls_sha256((const uint8_t *)msg.c_str(), msg.length(), hash, 0);

  int64_t t0 = esp_timer_get_time();
  mbedtls_pk_context pk;
  mbedtls_pk_init(&pk);
  int rc = mbedtls_pk_parse_public_key(&pk, spki, kSpkiLen);
  if (rc == 0) rc = mbedtls_pk_verify(&pk, MBEDTLS_MD_SHA256, hash, sizeof(hash), sig, sigLen);
  mbedtls_pk_free(&pk);
  *micros = (uint32_t)(esp_timer_get_time() - t0);
  return rc == 0;
}

void bench(Print &out, int n) {
  mbedtls_pk_context pk;
  mbedtls_pk_init(&pk);
  if (mbedtls_pk_setup(&pk, mbedtls_pk_info_from_type(MBEDTLS_PK_ECKEY)) ||
      mbedtls_ecp_gen_key(MBEDTLS_ECP_DP_SECP256R1, mbedtls_pk_ec(pk), rng, nullptr)) {
    out.println("[bench] anahtar üretilemedi");
    mbedtls_pk_free(&pk);
    return;
  }

  uint8_t der[128];
  int derLen = mbedtls_pk_write_pubkey_der(&pk, der, sizeof(der));  // tamponun sonuna yazar
  String pub = b64(der + sizeof(der) - derLen, derLen);

  String msg = "esp-bench|faz0-test|00112233445566778899aabbccddeeff|1765530000000";
  uint8_t hash[32], sig[MBEDTLS_PK_SIGNATURE_MAX_SIZE];
  size_t sigLen = 0;
  mbedtls_sha256((const uint8_t *)msg.c_str(), msg.length(), hash, 0);
  int64_t t0 = esp_timer_get_time();
  int rc = mbedtls_pk_sign(&pk, MBEDTLS_MD_SHA256, hash, sizeof(hash), sig, sizeof(sig), &sigLen, rng, nullptr);
  uint32_t signUs = (uint32_t)(esp_timer_get_time() - t0);
  mbedtls_pk_free(&pk);
  if (rc) {
    out.println("[bench] imzalanamadı");
    return;
  }
  String s = b64(sig, sigLen);

  uint32_t us, mn = UINT32_MAX, mx = 0;
  uint64_t sum = 0;
  int ok = 0;
  for (int i = 0; i < n; i++) {
    ok += check(pub.c_str(), s.c_str(), msg, &us);
    sum += us;
    mn = min(mn, us);
    mx = max(mx, us);
  }
  bool tampered = check(pub.c_str(), s.c_str(), msg + "x", &us);

  out.printf("[bench] ECDSA P-256 @ %lu MHz: imza %.1f ms, doğrulama (n=%d) en az %.1f / ort %.1f / en çok %.1f ms\n",
             (unsigned long)getCpuFrequencyMhz(), signUs / 1000.0, n, mn / 1000.0, sum / 1000.0 / n, mx / 1000.0);
  out.printf("[bench] geçerli imza %d/%d kabul, bozuk mesaj %s\n", ok, n, tampered ? "KABUL EDİLDİ (hata!)" : "reddedildi");
}

}  // namespace verify
