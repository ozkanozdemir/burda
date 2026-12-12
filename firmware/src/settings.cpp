#include "settings.h"
#include <Preferences.h>
#include <esp_mac.h>

Settings settings;
static Preferences prefs;

void settingsLoad() {
  uint8_t mac[6];
  esp_read_mac(mac, ESP_MAC_WIFI_SOFTAP);
  char id[16];
  snprintf(id, sizeof(id), "esp-%02x%02x%02x", mac[3], mac[4], mac[5]);

  prefs.begin("burda", true);
  settings.deviceId = prefs.getString("deviceId", id);
  settings.apSsid = prefs.getString("apSsid", "burda-TEST");
  settings.apPass = prefs.getString("apPass", "burda-faz0");
  settings.eventId = prefs.getString("eventId", "faz0-test");
  settings.eventStart = prefs.getLong64("evStart", 0);
  settings.eventEnd = prefs.getLong64("evEnd", 0);
  settings.ticketAt = prefs.getLong64("ticketAt", 0);
  settings.maxConn = prefs.getUChar("maxConn", 10);
  settings.kickMs = prefs.getUShort("kickMs", 3000);
  settings.idleMs = prefs.getUShort("idleMs", 10000);
  settings.offerRouter = prefs.getBool("router", false);
  settings.txDbm = prefs.getFloat("txDbm", 19.5f);
  settings.channel = prefs.getUChar("channel", 1);
  prefs.end();
}

void settingsSave() {
  prefs.begin("burda", false);
  prefs.putString("deviceId", settings.deviceId);
  prefs.putString("apSsid", settings.apSsid);
  prefs.putString("apPass", settings.apPass);
  prefs.putString("eventId", settings.eventId);
  prefs.putLong64("evStart", settings.eventStart);
  prefs.putLong64("evEnd", settings.eventEnd);
  prefs.putLong64("ticketAt", settings.ticketAt);
  prefs.putUChar("maxConn", settings.maxConn);
  prefs.putUShort("kickMs", settings.kickMs);
  prefs.putUShort("idleMs", settings.idleMs);
  prefs.putBool("router", settings.offerRouter);
  prefs.putFloat("txDbm", settings.txDbm);
  prefs.putUChar("channel", settings.channel);
  prefs.end();
}
