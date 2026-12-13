#pragma once
#include <Arduino.h>

// 192.168.4.1:80 üzerindeki makbuz API'si (PROJE.md §3.3, K17). DNS yönlendirme ve captive portal yok.
//   GET  /api/hello   → { deviceId, eventId, nonce, deviceTime, timeSource }
//   POST /api/token   { eventId, nonce, phoneKeyId, phoneSig } → makbuz
//   POST /api/event   { v, kv, deviceId, eventId, startAt, endAt, issuedAt, tag, ageMs? } → oturumu kurar,
//                     imzalı onay döner (proof; telefon backend'e deviceLoaded ile iletir)
//                     (öğretmenin "Cihaza yükle"si; bileti backend eventTickets imzalar)
//   GET  /api/stats   → ölçüm sayaçları
// Cihaz telefonun imzasını doğrulamaz; makbuzu backend (submitCheckin) doğrular.
namespace api {

void begin();
void resetEvent();         // nonce'ları sil
void selftest(Print &out);  // sahte bir telefon için hello + token, makbuzu yazar

}  // namespace api
