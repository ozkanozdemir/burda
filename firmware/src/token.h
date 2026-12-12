#pragma once
#include <Arduino.h>

// Cihaz anahtarı ve makbuz etiketi (PROJE.md §3.3, K17).
//   K_ders = HMAC-SHA256(K_cihaz, "event|" + eventId)
//   tag    = HMAC-SHA256(K_ders, "v1|kv|deviceId|eventId|nonce|deviceTime|timeSource|phoneKeyId|phoneSig")
// K_cihaz NVS'te durur, yalnızca `key new` anında bir kez seri porttan verilir (panel bunu provisionDevice'a iletir).
namespace token {

void begin();
bool hasKey();
uint8_t keyVersion();
void newKey(Print &out);   // üretir, kaydeder, base64'ünü bir kez yazar
void printInfo(Print &out);  // sürüm ve parmak izi, anahtarın kendisi değil

// Etiketi base64 olarak döner. Anahtar yoksa boş.
String tag(const String &deviceId, const String &eventId, const String &nonce, int64_t deviceTime,
           const char *timeSource, const String &phoneKeyId, const String &phoneSig);

// Öğretmenin "Cihaza yükle" bileti (backend eventTickets, firebase/functions/src/ticket.ts):
//   tag = base64(HMAC-SHA256(K_cihaz, "evt1|kv|deviceId|eventId|startAt|endAt|issuedAt"))
// Etiket bu cihazın güncel anahtarıyla tutuyorsa true (sabit zamanlı karşılaştırma).
bool ticketValid(uint8_t kv, const String &deviceId, const String &eventId, int64_t startAt, int64_t endAt,
                 int64_t issuedAt, const char *tagB64);

// Yükleme onayı: bilet kabul edilince telefona verilir, telefon backend'e (deviceLoaded) iletir; backend cihazı ancak
// bu onay tutarsa oturuma ekler. proof = base64(HMAC-SHA256(K_cihaz, "ok1|kv|deviceId|eventId|issuedAt")).
String loadProof(const String &deviceId, const String &eventId, int64_t issuedAt);

}  // namespace token
