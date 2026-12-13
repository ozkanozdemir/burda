#include "ap.h"

#include <WiFi.h>
#include <esp_netif.h>
#include <esp_wifi.h>
#include <dhcpserver/dhcpserver.h>

#include <vector>

#include "settings.h"

namespace ap {
namespace {

// Her telefonun bir düşürülme zamanı vardır: bağlanınca idleMs, kayıt bırakınca kickMs sonrası.
// Engellenen telefon bağlanır bağlanmaz düşürülür.
enum class Kick : uint8_t { Idle, AfterToken, Blocked };

// Ağı Ayarlar'da kayıtlı bir telefon düşürülünce hemen geri gelir ve bir yeri sürekli tutar (R5).
// Art arda kIdleStreak kez boşta düşürülen telefon kBlockMs boyunca hemen düşürülür.
// hello gönderen telefonun sayacı sıfırlanır: uygulamayla gelen öğrenci engellenmez.
constexpr uint8_t kIdleStreak = 2;
constexpr uint32_t kBlockMs = 60000;
constexpr uint32_t kRepeatForgetMs = 120000;

struct Repeat {
  bool used;
  uint8_t mac[6];
  uint8_t streak;
  uint32_t lastAt;
  uint32_t blockUntil;
};

struct Station {
  bool active;
  uint8_t mac[6];
  uint16_t aid;
  uint32_t ip;  // 0: henüz IP almadı
  uint32_t tConn, tIp, tHello, tToken;  // millis, 0: olmadı
  uint32_t kickAt;
  Kick kick;
  bool kickSent;
};

// Faz 0'ın asıl çıktısı: bu sayılar R1'i (eşzamanlı bağlantı) ölçer.
struct Acc {
  uint32_t n = 0, min = UINT32_MAX, max = 0;
  uint64_t sum = 0;
  void add(uint32_t v) {
    n++;
    sum += v;
    if (v < min) min = v;
    if (v > max) max = v;
  }
};

struct Stats {
  uint32_t connects, ipAssigned, hellos, tokens, kickAfterToken, kickIdle, kickBlocked;
  uint8_t peak;
  Acc connToIp, connToToken, connToGone;
};

constexpr int kSlots = 16;
Station stations[kSlots];
Repeat repeats[kSlots];  // MAC yalnızca burada ve en çok kRepeatForgetMs kadar kalır
Stats st;
SemaphoreHandle_t mtx;

struct Lock {
  Lock() { xSemaphoreTake(mtx, portMAX_DELAY); }
  ~Lock() { xSemaphoreGive(mtx); }
};

Station *byMac(const uint8_t *mac) {
  for (auto &s : stations)
    if (s.active && memcmp(s.mac, mac, 6) == 0) return &s;
  return nullptr;
}

Station *byIp(uint32_t ip) {
  for (auto &s : stations)
    if (s.active && s.ip == ip) return &s;
  return nullptr;
}

Station *freeSlot() {
  for (auto &s : stations)
    if (!s.active) return &s;
  return nullptr;
}

Repeat *repeatFor(const uint8_t *mac, uint32_t now, bool create) {
  Repeat *free = nullptr;
  for (auto &r : repeats) {
    if (r.used && (int32_t)(now - r.blockUntil) >= 0 && now - r.lastAt > kRepeatForgetMs) r.used = false;
    if (r.used && memcmp(r.mac, mac, 6) == 0) return &r;
    if (!r.used && !free) free = &r;
  }
  if (!create || !free) return nullptr;
  *free = {};
  free->used = true;
  memcpy(free->mac, mac, 6);
  free->blockUntil = now;
  return free;
}

bool isBlocked(const uint8_t *mac, uint32_t now) {
  Repeat *r = repeatFor(mac, now, false);
  return r && (int32_t)(r->blockUntil - now) > 0;
}

uint8_t activeCount() {
  uint8_t n = 0;
  for (auto &s : stations) n += s.active;
  return n;
}

// Seri günlükte MAC'in yalnızca son üç baytı görünür.
String shortMac(const uint8_t *m) {
  char b[12];
  snprintf(b, sizeof(b), "%02x:%02x:%02x", m[3], m[4], m[5]);
  return b;
}

long since(uint32_t from, uint32_t to) { return (from && to) ? (long)(to - from) : -1; }

void onEvent(arduino_event_id_t e, arduino_event_info_t info) {
  uint32_t now = millis();
  switch (e) {
    case ARDUINO_EVENT_WIFI_AP_STACONNECTED: {
      auto &c = info.wifi_ap_staconnected;
      uint8_t n;
      bool blocked;
      {
        Lock l;
        blocked = isBlocked(c.mac, now);
        Station *s = byMac(c.mac);
        if (!s) s = freeSlot();
        if (s) {
          *s = {};
          s->active = true;
          memcpy(s->mac, c.mac, 6);
          s->aid = c.aid;
          s->tConn = now;
          // Kayıt bırakmayan telefon yer kaplamasın (R2, R5). Kaydı olan telefon da
          // bu sürede "already" cevabını alabilir.
          s->kick = blocked ? Kick::Blocked : Kick::Idle;
          s->kickAt = blocked ? now : now + settings.idleMs;
        }
        st.connects++;
        n = activeCount();
        if (n > st.peak) st.peak = n;
      }
      Serial.printf("[ap] + %s aid=%u bağlı=%u%s\n", shortMac(c.mac).c_str(), c.aid, n,
                    blocked ? " (engelli, düşürülecek)" : "");
      break;
    }
    case ARDUINO_EVENT_WIFI_AP_STAIPASSIGNED: {
      auto &c = info.wifi_ap_staipassigned;
      Lock l;
      if (Station *s = byMac(c.mac)) {
        s->ip = c.ip.addr;
        s->tIp = now;
        st.ipAssigned++;
        st.connToIp.add(now - s->tConn);
      }
      break;
    }
    case ARDUINO_EVENT_WIFI_AP_STADISCONNECTED: {
      auto &c = info.wifi_ap_stadisconnected;
      Station s{};
      bool found = false, nowBlocked = false;
      {
        Lock l;
        if (Station *p = byMac(c.mac)) {
          s = *p;
          p->active = false;
          found = true;
          st.connToGone.add(now - s.tConn);
          if (s.kickSent && s.kick == Kick::Idle) {
            if (Repeat *r = repeatFor(c.mac, now, true)) {
              r->lastAt = now;
              if (++r->streak >= kIdleStreak) {
                r->blockUntil = now + kBlockMs;
                nowBlocked = true;
              }
            }
          }
        }
      }
      if (!found) break;
      const char *why = !s.kickSent                   ? "kendi ayrıldı"
                        : s.kick == Kick::AfterToken ? "kayıttan sonra düşürüldü"
                        : s.kick == Kick::Blocked      ? "engelli, düşürüldü"
                                                       : "boşta kaldı, düşürüldü";
      Serial.printf("[ap] - %s ip:%ldms hello:%ldms makbuz:%ldms toplam:%lums %s (sebep %u)\n",
                    shortMac(s.mac).c_str(), since(s.tConn, s.tIp), since(s.tConn, s.tHello),
                    since(s.tConn, s.tToken), (unsigned long)(now - s.tConn), why, c.reason);
      if (nowBlocked)
        Serial.printf("[ap] %s art arda boşta kaldı, %lu sn engellendi\n", shortMac(s.mac).c_str(),
                      (unsigned long)(kBlockMs / 1000));
      break;
    }
    default:
      break;
  }
}

void configureDhcp() {
  esp_netif_t *n = esp_netif_get_handle_from_ifkey("WIFI_AP_DEF");
  if (!n) return;
  esp_netif_dhcps_stop(n);
  // Ağ geçidi verilmezse telefon bu ağı "yalnızca yerel" görür, mobil veri ana bağlantı kalır.
  dhcps_offer_t offer = settings.offerRouter ? OFFER_ROUTER : 0;
  esp_netif_dhcps_option(n, ESP_NETIF_OP_SET, ESP_NETIF_ROUTER_SOLICITATION_ADDRESS, &offer, sizeof(offer));
  // Kira 1 birim (CONFIG_LWIP_DHCPS_LEASE_UNIT = 60 sn). Varsayılan 120 dk'da 100'lük havuz
  // kalabalık bir derste tükenir; telefon zaten birkaç saniye kalıyor.
  uint32_t lease = 1;
  esp_netif_dhcps_option(n, ESP_NETIF_OP_SET, ESP_NETIF_IP_ADDRESS_LEASE_TIME, &lease, sizeof(lease));
  esp_netif_dhcps_start(n);
}

void startAp() {
  if (!WiFi.softAP(settings.apSsid.c_str(), settings.apPass.c_str(), settings.channel, 0, settings.maxConn)) {
    Serial.println("[ap] SoftAP açılamadı (şifre en az 8 karakter mi?)");
    return;
  }
  float dbm = constrain(settings.txDbm, 2.0f, 21.0f);
  esp_wifi_set_max_tx_power((int8_t)(dbm * 4));
  configureDhcp();
  Serial.printf("[ap] %s açık, kanal %u, en çok %u telefon, %.1f dBm, ağ geçidi %s\n", settings.apSsid.c_str(),
                (unsigned)WiFi.channel(), settings.maxConn, dbm, settings.offerRouter ? "var" : "yok");
}

void accLine(Print &out, const char *name, const Acc &a) {
  if (!a.n) {
    out.printf("  %-16s -\n", name);
    return;
  }
  out.printf("  %-16s n=%lu  en az %lu  ort %lu  en çok %lu ms\n", name, (unsigned long)a.n,
             (unsigned long)a.min, (unsigned long)(a.sum / a.n), (unsigned long)a.max);
}

void accJson(String &s, const char *name, const Acc &a) {
  char b[128];
  snprintf(b, sizeof(b), "\"%s\":{\"n\":%lu,\"min\":%lu,\"avg\":%lu,\"max\":%lu}", name, (unsigned long)a.n,
           (unsigned long)(a.n ? a.min : 0), (unsigned long)(a.n ? a.sum / a.n : 0), (unsigned long)a.max);
  s += b;
}

}  // namespace

void begin() {
  mtx = xSemaphoreCreateMutex();
  WiFi.persistent(false);
  WiFi.onEvent(onEvent);
  WiFi.mode(WIFI_AP_STA);
  WiFi.setSleep(false);
  startAp();
}

void restart() { startAp(); }

void loop() {
  uint16_t due[kSlots];
  int n = 0;
  uint32_t now = millis();
  {
    Lock l;
    for (auto &s : stations) {
      if (s.active && !s.kickSent && (int32_t)(now - s.kickAt) >= 0) {
        s.kickSent = true;
        due[n++] = s.aid;
        if (s.kick == Kick::AfterToken) st.kickAfterToken++;
        else if (s.kick == Kick::Blocked) st.kickBlocked++;
        else st.kickIdle++;
      }
    }
  }
  for (int i = 0; i < n; i++) esp_wifi_deauth_sta(due[i]);
}

void noteHello(uint32_t ip) {
  Lock l;
  st.hellos++;
  if (Station *s = byIp(ip)) {
    if (!s->tHello) s->tHello = millis();
    if (Repeat *r = repeatFor(s->mac, millis(), false)) r->used = false;
  }
}

void noteToken(uint32_t ip) {
  Lock l;
  st.tokens++;
  Station *s = byIp(ip);
  if (!s) return;
  uint32_t now = millis();
  if (!s->tToken) {
    s->tToken = now;
    st.connToToken.add(now - s->tConn);
  }
  if (s->kick != Kick::AfterToken) {
    s->kick = Kick::AfterToken;
    s->kickAt = now + settings.kickMs;
  }
}

void resetStats() {
  Lock l;
  st = Stats{};
  st.peak = activeCount();
}

void printStatus(Print &out) {
  uint8_t n;
  {
    Lock l;
    n = activeCount();
  }
  // Şifre seri kayda yazılmaz (kayıtlar paylaşılabilir); veritabanında durur (network/current).
  out.printf("  ağ          %s (şifre %u karakter)\n", settings.apSsid.c_str(), (unsigned)settings.apPass.length());
  out.printf("  IP / kanal  %s / %u\n", WiFi.softAPIP().toString().c_str(), (unsigned)WiFi.channel());
  out.printf("  bağlı       %u / %u\n", n, settings.maxConn);
  out.printf("  düşürme     kayıttan %u ms, boşta %u ms sonra\n", settings.kickMs, settings.idleMs);
  out.printf("  verici      %.1f dBm, ağ geçidi %s\n", settings.txDbm, settings.offerRouter ? "var" : "yok");
}

void printStats(Print &out) {
  Stats s;
  {
    Lock l;
    s = st;
  }
  out.printf("  bağlanma %lu, IP %lu, hello %lu, makbuz %lu, en çok aynı anda %u\n", (unsigned long)s.connects,
             (unsigned long)s.ipAssigned, (unsigned long)s.hellos, (unsigned long)s.tokens, s.peak);
  out.printf("  düşürülen: kayıttan sonra %lu, boşta kalan %lu, engelli %lu\n", (unsigned long)s.kickAfterToken,
             (unsigned long)s.kickIdle, (unsigned long)s.kickBlocked);
  accLine(out, "bağlan→IP", s.connToIp);
  accLine(out, "bağlan→makbuz", s.connToToken);
  accLine(out, "bağlan→ayrıl", s.connToGone);
}

String statsJson() {
  Stats s;
  uint8_t n;
  {
    Lock l;
    s = st;
    n = activeCount();
  }
  char b[320];
  snprintf(b, sizeof(b),
           "{\"connected\":%u,\"peak\":%u,\"connects\":%lu,\"ipAssigned\":%lu,\"hellos\":%lu,\"tokens\":%lu,"
           "\"kickAfterToken\":%lu,\"kickIdle\":%lu,\"kickBlocked\":%lu,",
           n, s.peak, (unsigned long)s.connects, (unsigned long)s.ipAssigned, (unsigned long)s.hellos,
           (unsigned long)s.tokens, (unsigned long)s.kickAfterToken, (unsigned long)s.kickIdle,
           (unsigned long)s.kickBlocked);
  String out = b;
  accJson(out, "connToIp", s.connToIp);
  out += ',';
  accJson(out, "connToToken", s.connToToken);
  out += ',';
  accJson(out, "connToGone", s.connToGone);
  out += '}';
  return out;
}

}  // namespace ap
