#include "api.h"

#include <ArduinoJson.h>
#include <esp_http_server.h>
#include <esp_random.h>
#include <lwip/sockets.h>
#include <sys/time.h>

#include <vector>

#include "ap.h"
#include "settings.h"
#include "verify.h"

namespace api {
namespace {

struct Nonce {
  char hex[33];
  uint32_t at;
  bool used;
};

// Faz 0: kayıtlar yalnızca RAM'de. LittleFS'e yazmak Faz 1'in işi.
struct Record {
  String studentId;
  uint32_t no;
  int64_t deviceTimeMs;  // saat bilinmiyorsa 0
  uint32_t uptimeMs;
  bool signedOk;
};

constexpr int kNonces = 64;
constexpr uint32_t kNonceTtlMs = 30000;
constexpr size_t kMaxBody = 2048;

Nonce nonces[kNonces];
int nonceNext = 0;
std::vector<Record> records;
SemaphoreHandle_t mtx;
httpd_handle_t server = nullptr;

struct Lock {
  Lock() { xSemaphoreTake(mtx, portMAX_DELAY); }
  ~Lock() { xSemaphoreGive(mtx); }
};

int64_t nowEpochMs() {
  struct timeval tv;
  gettimeofday(&tv, nullptr);
  if (tv.tv_sec < 1700000000) return 0;  // saat hiç ayarlanmadı
  return (int64_t)tv.tv_sec * 1000 + tv.tv_usec / 1000;
}

void putDeviceTime(JsonDocument &d) {
  int64_t t = nowEpochMs();
  if (t) d["deviceTime"] = t;
  else d["deviceTime"] = nullptr;
}

// HTTP soketinin karşı ucundaki telefonun IPv4 adresi (ağ bayt sırası).
uint32_t clientIp(httpd_req_t *req) {
  struct sockaddr_storage addr;
  socklen_t len = sizeof(addr);
  if (getpeername(httpd_req_to_sockfd(req), (struct sockaddr *)&addr, &len) != 0) return 0;
  if (addr.ss_family == AF_INET) return ((struct sockaddr_in *)&addr)->sin_addr.s_addr;
  if (addr.ss_family == AF_INET6) return ((struct sockaddr_in6 *)&addr)->sin6_addr.un.u32_addr[3];
  return 0;
}

esp_err_t send(httpd_req_t *req, const char *status, const String &body) {
  httpd_resp_set_status(req, status);
  httpd_resp_set_type(req, "application/json");
  httpd_resp_set_hdr(req, "Cache-Control", "no-store");
  return httpd_resp_send(req, body.c_str(), body.length());
}

esp_err_t send(httpd_req_t *req, const char *status, JsonDocument &d) {
  String body;
  serializeJson(d, body);
  return send(req, status, body);
}

esp_err_t fail(httpd_req_t *req, const char *status, const char *reason) {
  JsonDocument d;
  d["status"] = "error";
  d["reason"] = reason;
  putDeviceTime(d);
  Serial.printf("[api] checkin reddedildi: %s\n", reason);
  return send(req, status, d);
}

String newNonce() {
  uint8_t raw[16];
  esp_fill_random(raw, sizeof(raw));
  Lock l;
  Nonce &n = nonces[nonceNext];
  nonceNext = (nonceNext + 1) % kNonces;
  for (int i = 0; i < 16; i++) sprintf(n.hex + i * 2, "%02x", raw[i]);
  n.at = millis();
  n.used = false;
  return n.hex;
}

// Tek kullanımlık, ~30 sn geçerli.
bool consumeNonce(const char *hex) {
  if (!hex || strlen(hex) != 32) return false;
  Lock l;
  for (auto &n : nonces) {
    if (n.at && !n.used && strcmp(n.hex, hex) == 0) {
      if (millis() - n.at > kNonceTtlMs) return false;
      n.used = true;
      return true;
    }
  }
  return false;
}

esp_err_t onHello(httpd_req_t *req) {
  ap::noteHello(clientIp(req));
  JsonDocument d;
  d["deviceId"] = settings.deviceId;
  d["eventId"] = settings.eventId;
  d["nonce"] = newNonce();
  putDeviceTime(d);
  d["uptimeMs"] = millis();
  return send(req, "200 OK", d);
}

esp_err_t onCheckin(httpd_req_t *req) {
  uint32_t ip = clientIp(req);
  if (req->content_len == 0 || req->content_len > kMaxBody) return fail(req, "413 Payload Too Large", "body");

  char body[kMaxBody + 1];
  size_t got = 0;
  while (got < req->content_len) {
    int r = httpd_req_recv(req, body + got, req->content_len - got);
    if (r == HTTPD_SOCK_ERR_TIMEOUT) continue;
    if (r <= 0) return ESP_FAIL;
    got += r;
  }
  body[got] = 0;

  JsonDocument in;
  if (deserializeJson(in, body)) return fail(req, "400 Bad Request", "json");

  const char *studentId = in["studentId"];
  const char *eventId = in["eventId"];
  const char *nonce = in["nonce"];
  const char *pubKey = in["pubKey"];
  const char *sig = in["sig"];
  int64_t clientTime = in["clientTime"] | (int64_t)0;

  if (!studentId || !*studentId || strlen(studentId) > 32) return fail(req, "400 Bad Request", "studentId");
  if (!eventId || settings.eventId != eventId) return fail(req, "409 Conflict", "event");
  if (!consumeNonce(nonce)) return fail(req, "409 Conflict", "nonce");

  // Faz 0: imzasız istek de kabul edilir ki bağlantı testi kripto kısmını beklemesin.
  // İmza varsa doğrulanır; yanlışsa kayıt alınmaz.
  bool signedOk = false;
  uint32_t verifyUs = 0;
  if (pubKey && sig) {
    char msg[160];
    snprintf(msg, sizeof(msg), "%s|%s|%s|%lld", settings.deviceId.c_str(), eventId, nonce, (long long)clientTime);
    if (!verify::check(pubKey, sig, msg, &verifyUs)) return fail(req, "401 Unauthorized", "sig");
    signedOk = true;
  }

  bool already = false;
  Record rec;
  {
    Lock l;
    for (auto &r : records) {
      if (r.studentId == studentId) {
        already = true;
        rec = r;
        break;
      }
    }
    if (!already) {
      rec = {studentId, (uint32_t)records.size() + 1, nowEpochMs(), millis(), signedOk};
      records.push_back(rec);
    }
  }
  ap::noteCheckin(ip);

  JsonDocument d;
  d["status"] = already ? "already" : "ok";
  putDeviceTime(d);
  d["recordNo"] = rec.no;
  if (rec.deviceTimeMs) d["recordedAt"] = rec.deviceTimeMs;
  else d["recordedAt"] = nullptr;
  d["signed"] = rec.signedOk;
  if (signedOk) d["verifyMs"] = verifyUs / 1000.0;

  Serial.printf("[api] checkin #%lu %s öğrenci=%s imza=%s (%.1f ms)\n", (unsigned long)rec.no,
                already ? "zaten var" : "alındı", studentId, signedOk ? "geçerli" : "yok", verifyUs / 1000.0);
  return send(req, "200 OK", d);
}

esp_err_t onStats(httpd_req_t *req) {
  String s = ap::statsJson();
  s.remove(s.length() - 1);
  s += ",\"records\":" + String(recordCount()) + "}";
  return send(req, "200 OK", s);
}

}  // namespace

void begin() {
  mtx = xSemaphoreCreateMutex();
  records.reserve(256);

  httpd_config_t cfg = HTTPD_DEFAULT_CONFIG();
  cfg.max_open_sockets = 10;  // lwIP 16 soket; httpd 3'ünü kendine ayırır, kalan eşitleme için
  cfg.lru_purge_enable = true;  // R2: soket dolunca en eskisi kapanır
  cfg.recv_wait_timeout = 3;
  cfg.send_wait_timeout = 3;
  cfg.stack_size = 12288;  // ECDSA doğrulaması bu görevde çalışır

  if (httpd_start(&server, &cfg) != ESP_OK) {
    Serial.println("[api] HTTP sunucusu başlatılamadı");
    return;
  }
  httpd_uri_t hello = {.uri = "/api/hello", .method = HTTP_GET, .handler = onHello, .user_ctx = nullptr};
  httpd_uri_t checkin = {.uri = "/api/checkin", .method = HTTP_POST, .handler = onCheckin, .user_ctx = nullptr};
  httpd_uri_t stats = {.uri = "/api/stats", .method = HTTP_GET, .handler = onStats, .user_ctx = nullptr};
  httpd_register_uri_handler(server, &hello);
  httpd_register_uri_handler(server, &checkin);
  httpd_register_uri_handler(server, &stats);
  Serial.println("[api] http://192.168.4.1/api/hello hazır");
}

void resetEvent() {
  Lock l;
  records.clear();
  for (auto &n : nonces) n = {};
}

size_t recordCount() {
  Lock l;
  return records.size();
}

void printRecords(Print &out) {
  Lock l;
  if (records.empty()) out.println("  kayıt yok");
  for (auto &r : records)
    out.printf("  #%lu %-12s +%lus imza=%s\n", (unsigned long)r.no, r.studentId.c_str(),
               (unsigned long)(r.uptimeMs / 1000), r.signedOk ? "var" : "yok");
}

}  // namespace api
