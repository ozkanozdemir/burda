#pragma once
#include <Arduino.h>

// Telefon imzasının doğrulanması (ECDSA P-256 + SHA-256, mbedTLS).
namespace verify {

// pubKeyB64: 65 baytlık ham nokta (iOS, X9.63) ya da 91 baytlık SPKI DER (Android).
// sigB64: DER ECDSA imzası (iOS ecdsaSignatureMessageX962SHA256, Android SHA256withECDSA).
// micros: anahtar ayrıştırma + doğrulama süresi.
bool check(const char *pubKeyB64, const char *sigB64, const String &msg, uint32_t *micros);

// Anahtar üretir, imzalar, check() yolunu n kez ölçer.
void bench(Print &out, int n);

}  // namespace verify
