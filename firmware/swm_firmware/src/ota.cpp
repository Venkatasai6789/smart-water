#include "ota.h"
#include "control.h"
#include "config.h"
#include <Preferences.h>
#include <Update.h>
#include <WiFi.h>

static const char* OTA_USER = "admin";
#ifndef SWM_DEFAULT_OTA_PASS
#define SWM_DEFAULT_OTA_PASS "SmartWater123"
#endif

static char s_otaPass[64] = SWM_DEFAULT_OTA_PASS;
static volatile bool s_rebootPending = false;
static unsigned long s_rebootAtMs = 0;

static void loadOtaPassword() {
    Preferences prefs;
    if (prefs.begin("swm_net", true)) {
        String p = prefs.getString("ota_pass", "");
        prefs.end();
        if (p.length() >= 8 && p.length() < sizeof(s_otaPass)) {
            strncpy(s_otaPass, p.c_str(), sizeof(s_otaPass) - 1);
            s_otaPass[sizeof(s_otaPass) - 1] = '\0';
            return;
        }
    }
    strncpy(s_otaPass, SWM_DEFAULT_OTA_PASS, sizeof(s_otaPass) - 1);
    s_otaPass[sizeof(s_otaPass) - 1] = '\0';
}

static bool isOtaSafe(const Snapshot& snap, const char*& errCode) {
    if (snap.ds != 0 || snap.gp) {
        errCode = "PUMPS_RUNNING";
        return false;
    }
    if ((snap.dm != 0 || snap.gm != 0) && !snap.estop) {
        errCode = "NOT_SAFE";
        return false;
    }
    errCode = "";
    return true;
}

void otaSetup(AsyncWebServer& server) {
    loadOtaPassword();

    server.on("/update", HTTP_GET, [](AsyncWebServerRequest *request) {
        if (!request->authenticate(OTA_USER, s_otaPass)) {
            return request->requestAuthentication();
        }
        Snapshot snap = controlSnapshot();
        const char* errCode = "";
        bool safe = isOtaSafe(snap, errCode);

        String html = F(
            "<!DOCTYPE html><html><head><meta name='viewport' content='width=device-width,initial-scale=1'>"
            "<title>SmartWater OTA</title>"
            "<style>body{font-family:sans-serif;max-width:420px;margin:32px auto;padding:0 16px}"
            ".warn{color:#b00020;font-weight:bold}.ok{color:#1b5e20}"
            "input,button{width:100%;margin-top:12px;padding:10px;font-size:16px}</style></head><body>"
            "<h2>SmartWater Firmware Update</h2><p>Version: " SWM_FW_VERSION " (" SWM_DEVICE_ID ")</p>"
        );
        if (!safe) {
            html += "<p class='warn'>Blocked: ";
            html += errCode;
            html += " (turn Daily &amp; Garden OFF or engage E-Stop first)</p>";
        } else {
            html += F("<p class='ok'>Device is safe for OTA upload.</p>");
        }
        html += F(
            "<form method='POST' action='/update' enctype='multipart/form-data'>"
            "<input type='file' name='firmware' accept='.bin' required>"
            "<button type='submit'>Upload Firmware (.bin)</button></form></body></html>"
        );
        request->send(200, "text/html", html);
    });

    server.on("/update", HTTP_POST, [](AsyncWebServerRequest *request) {
        if (!request->authenticate(OTA_USER, s_otaPass)) {
            return request->requestAuthentication();
        }

        Snapshot snap = controlSnapshot();
        const char* errCode = "";
        if (!isOtaSafe(snap, errCode)) {
            char json[64];
            snprintf(json, sizeof(json), "{\"ok\":false,\"err\":\"%s\"}", errCode);
            request->send(409, "application/json", json);
            return;
        }

        if (!Update.isFinished() || Update.hasError()) {
            AsyncWebServerResponse *response = request->beginResponse(
                500, "application/json", "{\"ok\":false,\"err\":\"OTA_FAILED\"}"
            );
            response->addHeader("Connection", "close");
            request->send(response);
            return;
        }

        AsyncWebServerResponse *response = request->beginResponse(
            200, "application/json", "{\"ok\":true,\"msg\":\"Update complete, rebooting\"}"
        );
        response->addHeader("Connection", "close");
        request->send(response);
        s_rebootAtMs = millis() + 500UL;
        s_rebootPending = true;
    }, [](AsyncWebServerRequest *request, String filename, size_t index, uint8_t *data, size_t len, bool final) {
        if (!request->authenticate(OTA_USER, s_otaPass)) {
            return;
        }

        Snapshot snap = controlSnapshot();
        const char* errCode = "";
        if (!isOtaSafe(snap, errCode)) {
            if (Update.isRunning()) {
                Update.abort();
            }
            return;
        }

        if (index == 0) {
            Serial.printf("[OTA] Update started: %s\n", filename.c_str());
            if (!Update.begin(UPDATE_SIZE_UNKNOWN, U_FLASH)) {
                Update.printError(Serial);
            }
        }

        if (!Update.hasError() && len > 0) {
            if (Update.write(data, len) != len) {
                Update.printError(Serial);
            }
        }

        if (final) {
            if (!Update.hasError() && Update.end(true)) {
                Serial.printf("[OTA] Update success: %lu bytes\n", (unsigned long)(index + len));
            } else {
                Update.printError(Serial);
            }
        }
    });
}

void otaLoop() {
    if (s_rebootPending && (long)(millis() - s_rebootAtMs) >= 0) {
        s_rebootPending = false;
        Serial.println("[OTA] Rebooting...");
        Serial.flush();
        ESP.restart();
    }
}
