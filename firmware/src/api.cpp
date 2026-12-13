#include "api.h"

#include <ArduinoJson.h>
#include <esp_http_server.h>
#include <esp_random.h>
#include <lwip/sockets.h>

#include "ap.h"
#include "settings.h"
#include "store.h"
#include "timekeep.h"
#include "token.h"

namespace api {
namespace {

// hello'da verilen nonce, telefonun imzaladığı saat ve saat kaynağıyla birlikte saklanır.
struct Nonce {
  char hex[33];
  uint32_t at;
  bool used;
  int64_t deviceTime;
  const char *timeSource;
  uint32_t ip;  // hello'yu isteyen telefon
};

constexpr int kNonces = 64;
// Bir telefonun aynı anda bekleyen nonce sayısı: tek telefon hello'yu tekrarlayıp halkayı doldurursa öteki telefonların
// nonce'ları silinir. Sınıra gelen telefonun yeni nonce'u kendi en eskisinin yerine yazılır.
constexpr int kNoncesPerIp = 4;
constexpr uint32_t kNonceTtlMs = 30000;
constexpr size_t kMaxBody = 1024;

Nonce nonces[kNonces];
int nonceNext = 0;
SemaphoreHandle_t mtx;
httpd_handle_t server = nullptr;

struct Lock {
  Lock() { xSemaphoreTake(mtx, portMAX_DELAY); }
  ~Lock() { xSemaphoreGive(mtx); }
};

// HTTP soketinin karşı ucundaki telefonun IPv4 adresi (ağ bayt sırası).
uint32_t clientIp(httpd_req_t *req) {
  struct sockaddr_storage addr;
  socklen_t len = sizeof(addr);
  if (getpeername(httpd_req_to_sockfd(req), (struct sockaddr *)&addr, &len) != 0) return 0;
  if (addr.ss_family == AF_INET) return ((struct sockaddr_in *)&addr)->sin_addr.s_addr;
  if (addr.ss_family == AF_INET6) return ((struct sockaddr_in6 *)&addr)->sin6_addr.un.u32_addr[3];
  return 0;
}

esp_err_t send(httpd_req_t *req, const char *status, JsonDocument &d) {
  String body;
  serializeJson(d, body);
  httpd_resp_set_status(req, status);
  httpd_resp_set_type(req, "application/json");
  httpd_resp_set_hdr(req, "Cache-Control", "no-store");
  return httpd_resp_send(req, body.c_str(), body.length());
}

esp_err_t fail(httpd_req_t *req, const char *status, const char *reason) {
  JsonDocument d;
  d["status"] = "error";
  d["reason"] = reason;
  Serial.printf("[api] reddedildi: %s\n", reason);
  return send(req, status, d);
}

// Cihaz makbuz verebilir mi? Değilse sebebi.
const char *notReady() {
  if (!token::hasKey()) return "key";
  if (!timekeep::valid()) return "clock";
  return nullptr;
}

const Nonce &newNonce(uint32_t ip) {
  uint8_t raw[16];
  esp_fill_random(raw, sizeof(raw));
  Lock l;
  // Bu telefonun bekleyen (süresi dolmamış, kullanılmamış) nonce'ları.
  Nonce *oldest = nullptr;
  int mine = 0;
  for (auto &x : nonces) {
    if (ip && x.at && x.ip == ip && !x.used && millis() - x.at <= kNonceTtlMs) {
      mine++;
      if (!oldest || (int32_t)(x.at - oldest->at) < 0) oldest = &x;
    }
  }
  Nonce *slot = mine >= kNoncesPerIp ? oldest : nullptr;
  if (!slot) {
    slot = &nonces[nonceNext];
    nonceNext = (nonceNext + 1) % kNonces;
  }
  Nonce &n = *slot;
  n.ip = ip;
  for (int i = 0; i < 16; i++) sprintf(n.hex + i * 2, "%02x", raw[i]);
  n.at = millis();
  n.used = false;
  n.deviceTime = timekeep::nowMs();
  n.timeSource = timekeep::source();
  return n;
}

// Tek kullanımlık, ~30 sn geçerli. Bulunursa hello anındaki saat ve kaynağı döner.
bool consumeNonce(const char *hex, int64_t *deviceTime, const char **timeSource) {
  if (!hex || strlen(hex) != 32) return false;
  Lock l;
  for (auto &n : nonces) {
    if (n.at && !n.used && strcmp(n.hex, hex) == 0) {
      if (millis() - n.at > kNonceTtlMs) return false;
      n.used = true;
      *deviceTime = n.deviceTime;
      *timeSource = n.timeSource;
      return true;
    }
  }
  return false;
}

bool isHex32(const char *s) {
  if (!s || strlen(s) != 32) return false;
  for (const char *p = s; *p; p++)
    if (!isdigit((unsigned char)*p) && !(*p >= 'a' && *p <= 'f')) return false;
  return true;
}

bool isBase64(const char *s, size_t minLen, size_t maxLen) {
  if (!s) return false;
  size_t n = strlen(s);
  if (n < minLen || n > maxLen || n % 4) return false;
  for (const char *p = s; *p; p++)
    if (!isalnum((unsigned char)*p) && *p != '+' && *p != '/' && *p != '=') return false;
  return true;
}

// Makbuzu üretir, kaydeder. Hata varsa sebebi döner.
const char *issue(const char *eventId, const char *nonce, const char *phoneKeyId, const char *phoneSig,
                  JsonDocument &out) {
  if (const char *r = notReady()) return r;
  if (!eventId || settings.eventId != eventId) return "event";
  if (!isHex32(phoneKeyId)) return "phoneKeyId";
  // DER ECDSA P-256 imzası 70–72 bayt: base64'te 96 karakter civarı.
  if (!isBase64(phoneSig, 8, 128)) return "phoneSig";
  int64_t deviceTime;
  const char *timeSource;
  if (!consumeNonce(nonce, &deviceTime, &timeSource)) return "nonce";

  String tag = token::tag(settings.deviceId, eventId, nonce, deviceTime, timeSource, phoneKeyId, phoneSig);
  out["v"] = 1;
  out["kv"] = token::keyVersion();
  out["deviceId"] = settings.deviceId;
  out["eventId"] = eventId;
  out["nonce"] = nonce;
  out["deviceTime"] = deviceTime;
  out["timeSource"] = timeSource;
  out["phoneKeyId"] = phoneKeyId;
  out["phoneSig"] = phoneSig;
  out["tag"] = tag;
  store::appendIssued(eventId, phoneKeyId, deviceTime);
  return nullptr;
}

esp_err_t onHello(httpd_req_t *req) {
  if (const char *r = notReady()) return fail(req, "503 Service Unavailable", r);
  uint32_t ip = clientIp(req);
  ap::noteHello(ip);
  const Nonce &n = newNonce(ip);
  JsonDocument d;
  d["deviceId"] = settings.deviceId;
  d["eventId"] = settings.eventId;
  d["nonce"] = n.hex;
  d["deviceTime"] = n.deviceTime;
  d["timeSource"] = n.timeSource;
  return send(req, "200 OK", d);
}

// İstek gövdesini JSON olarak okur. Okuyamazsa false döner; işleyici *ret'i döndürür (hata cevabı gönderildiyse
// ESP_OK, soket koptuysa ESP_FAIL: httpd soketi kapatır).
// Gövdeyi göndermeyen telefon tek httpd görevini kilitlemesin: zaman aşımı en çok kRecvTries kez beklenir.
constexpr int kRecvTries = 2;  // × recv_wait_timeout (3 sn)

bool readJson(httpd_req_t *req, JsonDocument &in, esp_err_t *ret) {
  *ret = ESP_OK;
  if (req->content_len == 0 || req->content_len > kMaxBody) {
    fail(req, "413 Payload Too Large", "body");
    return false;
  }
  char body[kMaxBody + 1];
  size_t got = 0;
  int timeouts = 0;
  while (got < req->content_len) {
    int r = httpd_req_recv(req, body + got, req->content_len - got);
    if (r == HTTPD_SOCK_ERR_TIMEOUT && ++timeouts < kRecvTries) continue;
    if (r == HTTPD_SOCK_ERR_TIMEOUT) {
      httpd_resp_send_err(req, HTTPD_408_REQ_TIMEOUT, nullptr);
      *ret = ESP_FAIL;
      return false;
    }
    if (r <= 0) {
      *ret = ESP_FAIL;
      return false;
    }
    got += r;
  }
  body[got] = 0;
  if (deserializeJson(in, body)) {
    fail(req, "400 Bad Request", "json");
    return false;
  }
  return true;
}

esp_err_t onToken(httpd_req_t *req) {
  uint32_t ip = clientIp(req);
  JsonDocument in;
  esp_err_t ret;
  if (!readJson(req, in, &ret)) return ret;

  uint32_t t0 = micros();
  JsonDocument d;
  const char *err = issue(in["eventId"], in["nonce"], in["phoneKeyId"], in["phoneSig"], d);
  if (err) {
    bool conflict = !strcmp(err, "event") || !strcmp(err, "nonce");
    bool unready = !strcmp(err, "key") || !strcmp(err, "clock");
    return fail(req, unready ? "503 Service Unavailable" : conflict ? "409 Conflict" : "400 Bad Request", err);
  }
  ap::noteToken(ip);
  Serial.printf("[api] makbuz #%lu telefon=%.8s… (%lu µs)\n", (unsigned long)store::issuedCount(),
                (const char *)d["phoneKeyId"], (unsigned long)(micros() - t0));
  return send(req, "200 OK", d);
}

constexpr int64_t kTicketMaxAgeMs = 15 * 60 * 1000;  // telefon bileti yüklemeden hemen önce alır
constexpr int64_t kTicketAgeCapMs = 2 * 60 * 1000;   // telefonun bildirdiği bilet yaşı en çok bu kadar sayılır

bool isId(const char *s) {
  if (!s) return false;
  size_t n = strlen(s);
  if (n < 1 || n > 100) return false;
  for (const char *p = s; *p; p++)
    if (!isalnum((unsigned char)*p) && *p != '_' && *p != '-') return false;
  return true;
}

// Öğretmenin telefonu oturumu kurar (backend eventTickets'in bileti). Hata varsa sebebi ve HTTP durumu.
const char *loadTicket(JsonDocument &in, const char **status) {
  *status = "400 Bad Request";
  if (in["v"] != 1) return "format:v";
  const char *deviceId = in["deviceId"];
  const char *eventId = in["eventId"];
  const char *tag = in["tag"];
  if (!isId(eventId)) return "format:eventId";
  if (!deviceId) return "format:deviceId";
  if (!in["kv"].is<int>() || !in["startAt"].is<int64_t>() || !in["endAt"].is<int64_t>() || !in["issuedAt"].is<int64_t>())
    return "format";
  if (!isBase64(tag, 44, 44)) return "format:tag";
  int kv = in["kv"];
  int64_t startAt = in["startAt"], endAt = in["endAt"], issuedAt = in["issuedAt"];
  if (endAt <= startAt) return "format:endAt";

  *status = "503 Service Unavailable";
  if (!token::hasKey()) return "key";

  *status = "409 Conflict";
  if (settings.deviceId != deviceId) return "device";  // başka cihazın bileti
  if (kv != token::keyVersion()) return "kv";          // anahtar yenilenmiş
  *status = "403 Forbidden";
  if (!token::ticketValid(kv, deviceId, eventId, startAt, endAt, issuedAt, tag)) return "tag";

  *status = "409 Conflict";
  // Daha yenisi yüklenmişse eski bilet geri oynatılamaz (ticketAt NVS'te, açılışlar arasında kalır).
  // Aynı bilet (cevabı kaybolan telefonun tekrarı) yeniden kabul edilir.
  if (issuedAt < settings.ticketAt || (issuedAt == settings.ticketAt && settings.eventId != eventId)) return "stale";

  // Bilet sunucunun imzaladığı anı taşır: RTC'siz cihaz açılışta saatsizdir, geride kalan saat de ileri alınır
  // (geri alınmaz). Son kabul edilenden eski bilet buraya gelemez.
  // ageMs: telefonun bileti aldıktan sonra geçen süre (imzanın dışında). Ağa katılmak ve iOS'un "Katıl" sorusu 10–60 sn
  // sürer; yalnızca issuedAt ile saat o kadar geride kalırdı. Yalnızca yeni bilette ve en çok kTicketAgeCapMs kabul edilir:
  // tekrar oynatılan bilet saati ileri itemez, yalan söyleyen telefon da en çok bu kadar itebilir.
  int64_t age = 0;
  if (in["ageMs"].is<int64_t>() && issuedAt > settings.ticketAt) {
    age = in["ageMs"].as<int64_t>();
    age = age < 0 ? 0 : age > kTicketAgeCapMs ? kTicketAgeCapMs : age;
  }
  timekeep::noteTicket(issuedAt + age);

  int64_t now = timekeep::nowMs();
  if (endAt <= now) return "ended";
  if (now - issuedAt > kTicketMaxAgeMs) return "stale";    // eski bilet (ya da cihaz saati ileride)

  bool changed = settings.eventId != eventId;
  settings.eventId = eventId;
  settings.eventStart = startAt;
  settings.eventEnd = endAt;
  settings.ticketAt = issuedAt;
  settingsSave();
  if (changed) resetEvent();
  return nullptr;
}

esp_err_t onEvent(httpd_req_t *req) {
  uint32_t ip = clientIp(req);
  JsonDocument in;
  esp_err_t ret;
  if (!readJson(req, in, &ret)) return ret;
  const char *status;
  if (const char *err = loadTicket(in, &status)) return fail(req, status, err);
  ap::noteToken(ip);  // iş bitti: telefon kickMs sonra düşer
  Serial.printf("[api] oturum yüklendi: %s\n", settings.eventId.c_str());
  JsonDocument d;
  d["status"] = "ok";
  d["deviceId"] = settings.deviceId;
  d["eventId"] = settings.eventId;
  d["startAt"] = settings.eventStart;
  d["endAt"] = settings.eventEnd;
  d["issuedAt"] = settings.ticketAt;
  d["proof"] = token::loadProof(settings.deviceId, settings.eventId, settings.ticketAt);
  return send(req, "200 OK", d);
}

esp_err_t onStats(httpd_req_t *req) {
  JsonDocument d;
  deserializeJson(d, ap::statsJson());
  d["issued"] = store::issuedCount();
  return send(req, "200 OK", d);
}

}  // namespace

void begin() {
  mtx = xSemaphoreCreateMutex();

  httpd_config_t cfg = HTTPD_DEFAULT_CONFIG();
  cfg.max_open_sockets = 10;     // lwIP 16 soket; httpd 3'ünü kendine ayırır, kalan eşitleme için
  cfg.lru_purge_enable = true;   // R2: soket dolunca en eskisi kapanır
  cfg.recv_wait_timeout = 3;
  cfg.send_wait_timeout = 3;
  cfg.stack_size = 8192;

  if (httpd_start(&server, &cfg) != ESP_OK) {
    Serial.println("[api] HTTP sunucusu başlatılamadı");
    return;
  }
  httpd_uri_t hello = {.uri = "/api/hello", .method = HTTP_GET, .handler = onHello, .user_ctx = nullptr};
  httpd_uri_t tok = {.uri = "/api/token", .method = HTTP_POST, .handler = onToken, .user_ctx = nullptr};
  httpd_uri_t stats = {.uri = "/api/stats", .method = HTTP_GET, .handler = onStats, .user_ctx = nullptr};
  httpd_uri_t event = {.uri = "/api/event", .method = HTTP_POST, .handler = onEvent, .user_ctx = nullptr};
  httpd_register_uri_handler(server, &hello);
  httpd_register_uri_handler(server, &event);
  httpd_register_uri_handler(server, &tok);
  httpd_register_uri_handler(server, &stats);
  Serial.println("[api] http://192.168.4.1/api/hello hazır");
}

void resetEvent() {
  Lock l;
  for (auto &n : nonces) n = {};
}

void selftest(Print &out) {
  if (const char *r = notReady()) {
    out.printf("[selftest] makbuz verilemez: %s\n", r);
    return;
  }
  const Nonce &n = newNonce(0);
  String nonce = n.hex;
  JsonDocument d;
  // Sahte telefon: anahtar kimliği sıfırlar, imza "selftest" metninin base64'ü.
  const char *err = issue(settings.eventId.c_str(), nonce.c_str(), "00000000000000000000000000000000",
                          "c2VsZnRlc3Q=", d);
  if (err) {
    out.printf("[selftest] hata: %s\n", err);
    return;
  }
  out.print("RECEIPT ");
  serializeJson(d, out);
  out.println();
}

}  // namespace api
