#ifndef SWM_API_H
#define SWM_API_H

#include <ArduinoJson.h>
#include <stddef.h>
#include <stdint.h>
#include <stdbool.h>
#include "control.h"

#ifdef ARDUINO
#include <ESPAsyncWebServer.h>
#endif

// Network constants shared with info endpoint
#ifndef SWM_AP_SSID
#define SWM_AP_SSID "SmartWater_ESP32"
#endif
#ifndef SWM_AP_IP_STR
#define SWM_AP_IP_STR "192.168.4.1"
#endif

// Pure ArduinoJson serialization (host-testable + ESP32)
void apiBuildStateJson(const Snapshot& snap, JsonDocument& doc);
void apiBuildEventJson(const Event& evt, JsonDocument& doc);
void apiBuildEventJsonObject(const Event& evt, JsonObject doc);
void apiBuildAckJson(uint32_t id, bool ok, const char* err, JsonDocument& doc);
void apiBuildUsageJson(const Snapshot& snap, JsonDocument& doc);
void apiBuildInfoJson(JsonDocument& doc);

// Defensive JSON request parsers (host-testable + ESP32)
bool apiParseCommandJson(const char* json, size_t len, uint32_t& outId, Cmd& outCmd, char err[24]);
bool apiParseTimeJson(const char* json, size_t len, uint32_t& outEpoch, int16_t& outTzMin, char err[24]);
bool apiParseCalJson(const char* json, size_t len, Cmd& outCmd, char err[24]);

#ifdef ARDUINO
// Thread-safe event buffer copy wrapper (prevents concurrent static-buffer race)
size_t apiCopyEventsSince(uint32_t sinceId, uint32_t clientBoot, Event out[30]);

// Register all REST and captive-check endpoints on the AsyncWebServer
void apiSetup(AsyncWebServer& server);
#endif

#endif // SWM_API_H
