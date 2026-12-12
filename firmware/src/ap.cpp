#include "ap.h"

#include <WiFi.h>
#include <esp_netif.h>
#include <esp_wifi.h>
#include <dhcpserver/dhcpserver.h>

#include <array>
#include <vector>

#include "settings.h"

namespace ap {
namespace {

enum class Kick : uint8_t { None, AfterCheckin, Reconnect };

struct Station {
  bool active;
  uint8_t mac[6];
  uint16_t aid;
  uint32_t ip;  // 0: henüz IP almadı
  uint32_t tConn, tIp, tHello, tCheckin;  // millis, 0: olmadı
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
  uint32_t connects, ipAssigned, hellos, checkins, kickAfterCheckin, kickOnReconnect;
  uint8_t peak;
  Acc connToIp, connToCheckin, connToGone;
};

constexpr int kSlots = 16;
Station stations[kSlots];
std::vector<std::array<uint8_t, 6>> checkedIn;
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

bool isCheckedIn(const uint8_t *mac) {
  for (auto &m : checkedIn)
    if (memcmp(m.data(), mac, 6) == 0) return true;
  return false;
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
      bool again;
      uint8_t n;
      {
        Lock l;
        Station *s = byMac(c.mac);
        if (!s) s = freeSlot();
        again = isCheckedIn(c.mac);
        if (s) {
          *s = {};
          s->active = true;
          memcpy(s->mac, c.mac, 6);
          s->aid = c.aid;
          s->tConn = now;
          if (again) {
            s->kick = Kick::Reconnect;
            s->kickAt = now;
          }
        }
        st.connects++;
        n = activeCount();
        if (n > st.peak) st.peak = n;
      }
      Serial.printf("[ap] + %s aid=%u bağlı=%u%s\n", shortMac(c.mac).c_str(), c.aid, n,
                    again ? " (kaydı var, düşürülecek)" : "");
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
      bool found = false;
      {
        Lock l;
        if (Station *p = byMac(c.mac)) {
          s = *p;
          p->active = false;
          found = true;
          st.connToGone.add(now - s.tConn);
        }
      }
      if (!found) break;
      const char *why = s.kick == Kick::AfterCheckin ? "düşürüldü"
                        : s.kick == Kick::Reconnect  ? "tekrar geldi, düşürüldü"
                                                     : "kendi ayrıldı";
      Serial.printf("[ap] - %s ip:%ldms hello:%ldms checkin:%ldms toplam:%lums %s (sebep %u)\n",
                    shortMac(s.mac).c_str(), since(s.tConn, s.tIp), since(s.tConn, s.tHello),
                    since(s.tConn, s.tCheckin), (unsigned long)(now - s.tConn), why, c.reason);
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
      if (s.active && s.kick != Kick::None && !s.kickSent && (int32_t)(now - s.kickAt) >= 0) {
        s.kickSent = true;
        due[n++] = s.aid;
        if (s.kick == Kick::AfterCheckin) st.kickAfterCheckin++;
        else st.kickOnReconnect++;
      }
    }
  }
  for (int i = 0; i < n; i++) esp_wifi_deauth_sta(due[i]);
}

void noteHello(uint32_t ip) {
  Lock l;
  st.hellos++;
  if (Station *s = byIp(ip))
    if (!s->tHello) s->tHello = millis();
}

void noteCheckin(uint32_t ip) {
  Lock l;
  st.checkins++;
  Station *s = byIp(ip);
  if (!s) return;
  uint32_t now = millis();
  if (!s->tCheckin) {
    s->tCheckin = now;
    st.connToCheckin.add(now - s->tConn);
  }
  if (s->kick == Kick::None) {
    s->kick = Kick::AfterCheckin;
    s->kickAt = now + settings.kickMs;
  }
  if (!isCheckedIn(s->mac)) {
    std::array<uint8_t, 6> m;
    memcpy(m.data(), s->mac, 6);
    checkedIn.push_back(m);
  }
}

void resetEvent() {
  Lock l;
  checkedIn.clear();
}

void resetStats() {
  Lock l;
  st = Stats{};
  st.peak = activeCount();
}

void printStatus(Print &out) {
  size_t known;
  uint8_t n;
  {
    Lock l;
    known = checkedIn.size();
    n = activeCount();
  }
  out.printf("  ağ          %s (şifre %s)\n", settings.apSsid.c_str(), settings.apPass.c_str());
  out.printf("  IP / kanal  %s / %u\n", WiFi.softAPIP().toString().c_str(), (unsigned)WiFi.channel());
  out.printf("  bağlı       %u / %u\n", n, settings.maxConn);
  out.printf("  düşürme     %u ms sonra\n", settings.kickMs);
  out.printf("  verici      %.1f dBm, ağ geçidi %s\n", settings.txDbm, settings.offerRouter ? "var" : "yok");
  out.printf("  kaydı olan  %u telefon (RAM)\n", (unsigned)known);
}

void printStats(Print &out) {
  Stats s;
  {
    Lock l;
    s = st;
  }
  out.printf("  bağlanma %lu, IP %lu, hello %lu, checkin %lu, en çok aynı anda %u\n", (unsigned long)s.connects,
             (unsigned long)s.ipAssigned, (unsigned long)s.hellos, (unsigned long)s.checkins, s.peak);
  out.printf("  düşürülen: kayıttan sonra %lu, tekrar gelen %lu\n", (unsigned long)s.kickAfterCheckin,
             (unsigned long)s.kickOnReconnect);
  accLine(out, "bağlan→IP", s.connToIp);
  accLine(out, "bağlan→checkin", s.connToCheckin);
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
  char b[256];
  snprintf(b, sizeof(b),
           "{\"connected\":%u,\"peak\":%u,\"connects\":%lu,\"ipAssigned\":%lu,\"hellos\":%lu,\"checkins\":%lu,"
           "\"kickAfterCheckin\":%lu,\"kickOnReconnect\":%lu,",
           n, s.peak, (unsigned long)s.connects, (unsigned long)s.ipAssigned, (unsigned long)s.hellos,
           (unsigned long)s.checkins, (unsigned long)s.kickAfterCheckin, (unsigned long)s.kickOnReconnect);
  String out = b;
  accJson(out, "connToIp", s.connToIp);
  out += ',';
  accJson(out, "connToCheckin", s.connToCheckin);
  out += ',';
  accJson(out, "connToGone", s.connToGone);
  out += '}';
  return out;
}

}  // namespace ap
