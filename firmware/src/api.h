#pragma once
#include <Arduino.h>

// 192.168.4.1:80 üzerindeki yoklama API'si (PROJE.md §3.3). DNS yönlendirme ve captive portal yok.
//   GET  /api/hello    → { deviceId, eventId, nonce, deviceTime, uptimeMs }
//   POST /api/checkin  → { status: ok | already | error, ... }
//   GET  /api/stats    → ölçüm sayaçları (Faz 0)
namespace api {

void begin();
void resetEvent();  // kayıtları ve nonce'ları sil
size_t recordCount();
void printRecords(Print &out);

}  // namespace api
