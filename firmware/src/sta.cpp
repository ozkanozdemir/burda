#include "sta.h"

#include <esp_sntp.h>

#include <HTTPClient.h>
#include <WiFi.h>

#include "timekeep.h"

namespace sta {
namespace {

enum class State { Off, Connecting, Testing, Done };
State state = State::Off;
uint32_t tStart = 0;
String ssid;

void onEvent(arduino_event_id_t e, arduino_event_info_t info) {
  if (e == ARDUINO_EVENT_WIFI_STA_DISCONNECTED && state != State::Off) {
    uint8_t r = info.wifi_sta_disconnected.reason;
    Serial.printf("[sta] bağlantı yok: %s (%u)\n", WiFi.STA.disconnectReasonName((wifi_err_reason_t)r), r);
  }
}

// Bağlandıktan sonra: NTP ile saat, sonra internetin gerçekten açık olup olmadığı.
// generate_204 → 204 ise internet açık; başka bir cevap web girişli (captive) ağ demek.
void runTest() {
  Serial.printf("[sta] bağlandı: %s  IP %s  RSSI %d dBm  kanal %u  (%lu ms)\n", ssid.c_str(),
                WiFi.localIP().toString().c_str(), WiFi.RSSI(), (unsigned)WiFi.channel(), (unsigned long)(millis() - tStart));
  Serial.println("[sta] AP de bu kanala geçti (R9)");

  // getLocalTime saat zaten geçerliyse (elle ya da biletle kurulmuş) NTP cevap vermeden de true döner; kaynak "ntp"
  // ancak SNTP gerçekten eşitlenince yazılır.
  sntp_set_sync_status(SNTP_SYNC_STATUS_RESET);
  configTzTime("<+03>-3", "pool.ntp.org", "time.google.com");
  uint32_t t0 = millis();
  while (sntp_get_sync_status() != SNTP_SYNC_STATUS_COMPLETED && millis() - t0 < 8000) delay(100);
  struct tm t;
  if (sntp_get_sync_status() == SNTP_SYNC_STATUS_COMPLETED && getLocalTime(&t, 0)) {
    timekeep::noteNtp();
    Serial.printf("[sta] NTP tamam: %04d-%02d-%02d %02d:%02d:%02d\n", t.tm_year + 1900, t.tm_mon + 1, t.tm_mday,
                  t.tm_hour, t.tm_min, t.tm_sec);
  } else {
    Serial.println("[sta] NTP cevap vermedi (UDP 123 kapalı olabilir)");
  }

  HTTPClient http;
  http.setTimeout(6000);
  http.begin("http://connectivitycheck.gstatic.com/generate_204");
  int code = http.GET();
  http.end();
  if (code == 204) Serial.println("[sta] internet açık (204). Bu ağ eşitleme için kullanılabilir.");
  else if (code > 0) Serial.printf("[sta] HTTP %d: web girişli ağ olabilir, ESP32 için uygun değil (R8)\n", code);
  else Serial.printf("[sta] HTTP isteği başarısız: %s\n", HTTPClient::errorToString(code).c_str());
}

}  // namespace

void begin() {
  WiFi.onEvent(onEvent);
  WiFi.setAutoReconnect(false);
}

void connectPsk(const String &s, const String &pass) {
  ssid = s;
  WiFi.disconnect();
  WiFi.begin(s.c_str(), pass.length() ? pass.c_str() : nullptr);
  state = State::Connecting;
  tStart = millis();
  Serial.printf("[sta] %s ağına bağlanılıyor (WPA2-Personal)...\n", s.c_str());
}

void connectEap(const String &s, const String &identity, const String &user, const String &pass) {
  ssid = s;
  WiFi.disconnect();
  // CA sertifikası verilmiyor: sunucu doğrulanmaz. Yalnızca deneme hesabıyla kullanın.
  WiFi.begin(s.c_str(), WPA2_AUTH_PEAP, identity.c_str(), user.c_str(), pass.c_str());
  state = State::Connecting;
  tStart = millis();
  Serial.printf("[sta] %s ağına bağlanılıyor (WPA2-Enterprise, PEAP)...\n", s.c_str());
}

void off() {
  WiFi.disconnect();
  state = State::Off;
  Serial.println("[sta] kapatıldı");
}

void loop() {
  if (state == State::Connecting) {
    if (WiFi.status() == WL_CONNECTED) {
      state = State::Testing;
      runTest();
      state = State::Done;
    } else if (millis() - tStart > 30000) {
      Serial.println("[sta] 30 sn içinde bağlanamadı, vazgeçildi");
      off();
    }
  }
}

void printStatus(Print &out) {
  if (state == State::Off) {
    out.println("  okul ağı    kapalı");
    return;
  }
  if (WiFi.status() == WL_CONNECTED)
    out.printf("  okul ağı    %s, %s, %d dBm\n", ssid.c_str(), WiFi.localIP().toString().c_str(), WiFi.RSSI());
  else out.printf("  okul ağı    %s, bağlı değil\n", ssid.c_str());
}

}  // namespace sta
