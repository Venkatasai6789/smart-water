#include "net.h"
#include "api.h"
#include "ota.h"
#include "control.h"
#include "config.h"
#include "cal.h"
#include "events.h"

#include <Arduino.h>
#include <WiFi.h>
#include <DNSServer.h>
#include <Preferences.h>
#include <ESPAsyncWebServer.h>
#include <ArduinoJson.h>
#include <math.h>
#include <string.h>

static const IPAddress AP_IP(192, 168, 4, 1);
static const IPAddress AP_NETMASK(255, 255, 255, 0);
static const byte DNS_PORT = 53;
static const int AP_CHANNEL = 1;
static const int AP_MAX_CLIENTS = 4;

static DNSServer dns;
static AsyncWebServer server(80);
static AsyncWebSocket ws("/ws");

static volatile bool s_stateDirty = false;
static unsigned long s_lastWsPushMs = 0;
static uint8_t s_lastWsCount = 0;
static uint32_t s_lastBroadcastEvtId = 0;
static Snapshot s_lastSnap;
static bool s_hasLastSnap = false;

void netNotifyStateChange() {
    s_stateDirty = true;
}

static void loadOrInitApPassword(char* outBuf, size_t outSize) {
    Preferences prefs;
    String pass = "";
    if (prefs.begin("swm_net", false)) {
        if (prefs.isKey("ap_pass")) {
            pass = prefs.getString("ap_pass", "");
        }
        if (pass.length() < 8 || pass.length() > 63) {
            pass = SWM_DEFAULT_AP_PASS;
            prefs.putString("ap_pass", pass);
        }
        prefs.end();
    } else {
        pass = SWM_DEFAULT_AP_PASS;
    }
    strncpy(outBuf, pass.c_str(), outSize - 1);
    outBuf[outSize - 1] = '\0';
}

static bool snapshotChanged(const Snapshot& a, const Snapshot& b) {
    if (a.dm != b.dm || a.gm != b.gm || a.dt != b.dt || a.ds != b.ds) return true;
    if (a.gp != b.gp || a.estop != b.estop) return true;
    if (a.clients != b.clients || a.timeSynced != b.timeSynced || a.lastEvt != b.lastEvt) return true;
    if (a.soil != b.soil || a.soilCalibrated != b.soilCalibrated) return true;
    if (lroundf(a.g) != lroundf(b.g) || lroundf(a.r) != lroundf(b.r) || lroundf(a.c) != lroundf(b.c)) return true;

    for (int i = 0; i < 3; i++) {
        if (a.full[i] != b.full[i] || a.calibrated[i] != b.calibrated[i]) return true;
        if (fabsf(a.emptyCm[i] - b.emptyCm[i]) > 0.05f || fabsf(a.fullCm[i] - b.fullCm[i]) > 0.05f) return true;
    }

    if (strcmp(a.gs, b.gs) != 0 || strcmp(a.rs, b.rs) != 0 || strcmp(a.cs, b.cs) != 0) return true;
    if (strcmp(a.soilSt, b.soilSt) != 0) return true;
    if (strcmp(a.alertCode, b.alertCode) != 0 || strcmp(a.alert, b.alert) != 0) return true;

    return false;
}

static void buildSerializedState(const Snapshot& snap, String& out) {
    JsonDocument doc;
    apiBuildStateJson(snap, doc);
    serializeJson(doc, out);
}

static void handleWsTextMessage(AsyncWebSocketClient* client, const char* data, size_t len) {
    uint32_t reqId = 0;
    Cmd cmd;
    char err[24] = "";

    JsonDocument incoming;
    DeserializationError dErr = deserializeJson(incoming, data, len);
    if (!dErr && incoming.is<JsonObject>()) {
        const char* cmdStr = incoming["cmd"];
        reqId = incoming["id"] | 0;

        if (cmdStr != nullptr && strcmp(cmdStr, "cal") == 0) {
            JsonObject v = incoming["v"];
            CalOpResult opRes;
            memset(&opRes, 0, sizeof(opRes));
            const char* op = v["op"];
            if (op != nullptr) {
                if (strcmp(op, "tare") == 0) {
                    uint8_t mask = v["mask"] | 0;
                    opRes = calTare(mask);
                } else if (strcmp(op, "setHeight") == 0) {
                    int tank = v["tank"] | -1;
                    float heightCm = v["heightCm"] | 0.0f;
                    opRes = calSetHeight(tank, heightCm);
                } else if (strcmp(op, "captureFull") == 0) {
                    uint8_t mask = v["mask"] | 0;
                    opRes = calCaptureFull(mask);
                } else if (strcmp(op, "set") == 0) {
                    int tank = v["tank"] | -1;
                    float emptyCm = v["emptyCm"] | (v["empty"] | 0.0f);
                    float fullCm = v["fullCm"] | (v["full"] | 0.0f);
                    opRes = calSet(tank, emptyCm, fullCm);
                } else if (strcmp(op, "reset") == 0) {
                    uint8_t mask = v["mask"] | 7;
                    opRes = calReset(mask);
                } else if (strcmp(op, "soilDry") == 0) {
                    opRes = calCaptureSoilDry();
                } else if (strcmp(op, "soilWet") == 0) {
                    opRes = calCaptureSoilWet();
                } else if (strcmp(op, "setSoil") == 0) {
                    int dry = v["dry"] | (v["soilDry"] | 0);
                    int wet = v["wet"] | (v["soilWet"] | 0);
                    opRes = calSetSoil(dry, wet);
                } else {
                    opRes.ok = false;
                    strncpy(opRes.err, "BAD_OP", sizeof(opRes.err) - 1);
                }
            } else {
                opRes.ok = false;
                strncpy(opRes.err, "BAD_VALUE", sizeof(opRes.err) - 1);
            }

            if (opRes.ok) netNotifyStateChange();

            JsonDocument ackDoc;
            ackDoc["t"] = "ack";
            ackDoc["id"] = reqId;
            ackDoc["ok"] = opRes.ok;
            ackDoc["err"] = opRes.ok ? "" : opRes.err;
            if (opRes.count > 0) {
                JsonArray arr = ackDoc["res"].to<JsonArray>();
                for (int i = 0; i < opRes.count; i++) {
                    JsonObject item = arr.add<JsonObject>();
                    item["tank"] = opRes.res[i].tank;
                    item["emptyCm"] = opRes.res[i].emptyCm;
                    item["fullCm"] = opRes.res[i].fullCm;
                    item["spreadCm"] = opRes.res[i].spreadCm;
                    item["samples"] = opRes.res[i].samples;
                    item["levelNow"] = opRes.res[i].levelNow;
                }
            }
            String ackStr;
            serializeJson(ackDoc, ackStr);
            if (client != nullptr && client->status() == WS_CONNECTED) {
                client->text(ackStr);
            }
            return;
        } else if (cmdStr != nullptr && strcmp(cmdStr, "notifytest") == 0) {
            JsonVariantConst vObj = incoming["v"];
            const char* code = vObj.is<JsonObjectConst>()
                ? (vObj["code"] | "TANK_FULL")
                : (incoming["code"] | "TANK_FULL");
            int tank = vObj.is<JsonObjectConst>()
                ? (vObj["tank"] | 0)
                : (incoming["tank"] | 0);
            int to = vObj.is<JsonObjectConst>()
                ? (vObj["to"] | -1)
                : (incoming["to"] | -1);
            int16_t val = vObj.is<JsonObjectConst>()
                ? (int16_t)(vObj["v"] | 91)
                : (int16_t)(incoming["val"] | 91);
            const char* r = vObj.is<JsonObjectConst>()
                ? (vObj["r"] | "TEST")
                : (incoming["r"] | "TEST");
            eventsInject(code, (int8_t)tank, (int8_t)to, val, r);
            JsonDocument ackDoc;
            ackDoc["t"] = "ack";
            ackDoc["id"] = reqId;
            ackDoc["ok"] = true;
            ackDoc["err"] = "";
            String ackStr;
            serializeJson(ackDoc, ackStr);
            if (client != nullptr && client->status() == WS_CONNECTED) {
                client->text(ackStr);
            }
            return;
        }
    }

    bool parsed = apiParseCommandJson(data, len, reqId, cmd, err);
    bool ok = false;
    if (parsed) {
        ok = controlSubmit(cmd, err);
        if (ok && cmd.type != CMD_HB) {
            netNotifyStateChange();
        }
    }

    JsonDocument ackDoc;
    apiBuildAckJson(reqId, ok, ok ? "" : err, ackDoc);
    String ackStr;
    serializeJson(ackDoc, ackStr);
    if (client != nullptr && client->status() == WS_CONNECTED) {
        client->text(ackStr);
    }
}

static void onWsEvent(AsyncWebSocket* srv, AsyncWebSocketClient* client,
                      AwsEventType type, void* arg, uint8_t* data, size_t len) {
    (void)srv;
    switch (type) {
        case WS_EVT_CONNECT: {
            Serial.printf("[WS] Client #%lu connected from %s\n",
                          (unsigned long)client->id(), client->remoteIP().toString().c_str());
            uint8_t count = (uint8_t)ws.count();
            s_lastWsCount = count;
            controlSetClientCount(count);
            netNotifyStateChange();

            Snapshot snap = controlSnapshot();
            String stateStr;
            buildSerializedState(snap, stateStr);
            client->text(stateStr);
            break;
        }
        case WS_EVT_DISCONNECT: {
            Serial.printf("[WS] Client #%lu disconnected\n", (unsigned long)client->id());
            uint8_t count = (uint8_t)ws.count();
            s_lastWsCount = count;
            controlSetClientCount(count);
            netNotifyStateChange();
            break;
        }
        case WS_EVT_DATA: {
            AwsFrameInfo* info = (AwsFrameInfo*)arg;
            if (info->opcode != WS_TEXT) {
                break;
            }
            if (info->final && info->index == 0 && info->len == len) {
                handleWsTextMessage(client, (const char*)data, len);
            } else {
                // Reassemble multi-frame text message up to 1024 bytes
                if (info->len > 1024) {
                    break;
                }
                if (info->index == 0) {
                    if (client->_tempObject != nullptr) {
                        free(client->_tempObject);
                        client->_tempObject = nullptr;
                    }
                    char* buf = (char*)malloc(info->len + 1);
                    if (buf != nullptr) {
                        buf[info->len] = '\0';
                        client->_tempObject = buf;
                    }
                }
                if (client->_tempObject != nullptr && info->index + len <= info->len) {
                    memcpy(((char*)client->_tempObject) + info->index, data, len);
                }
                if ((info->index + len) == info->len && info->final) {
                    if (client->_tempObject != nullptr) {
                        handleWsTextMessage(client, (const char*)client->_tempObject, info->len);
                        free(client->_tempObject);
                        client->_tempObject = nullptr;
                    }
                }
            }
            break;
        }
        case WS_EVT_ERROR:
            Serial.printf("[WS] Client #%lu error(%u)\n", (unsigned long)client->id(), *((uint16_t*)arg));
            break;
        case WS_EVT_PING:
        case WS_EVT_PONG:
            break;
    }
}

static void onWiFiEvent(WiFiEvent_t event, WiFiEventInfo_t info) {
    if (event == ARDUINO_EVENT_WIFI_AP_STACONNECTED) {
        const uint8_t* mac = info.wifi_ap_staconnected.mac;
        Serial.printf("[AP] Station connected: %02X:%02X:%02X:%02X:%02X:%02X (total=%u)\n",
                      mac[0], mac[1], mac[2], mac[3], mac[4], mac[5],
                      (unsigned)WiFi.softAPgetStationNum());
    } else if (event == ARDUINO_EVENT_WIFI_AP_STADISCONNECTED) {
        const uint8_t* mac = info.wifi_ap_stadisconnected.mac;
        Serial.printf("[AP] Station disconnected: %02X:%02X:%02X:%02X:%02X:%02X (total=%u)\n",
                      mac[0], mac[1], mac[2], mac[3], mac[4], mac[5],
                      (unsigned)WiFi.softAPgetStationNum());
    }
}

void netInit() {
    char apPass[64];
    loadOrInitApPassword(apPass, sizeof(apPass));

    WiFi.onEvent(onWiFiEvent);
    WiFi.mode(WIFI_AP);
    WiFi.softAPConfig(AP_IP, AP_IP, AP_NETMASK);
    bool apOk = WiFi.softAP(SWM_AP_SSID, apPass, AP_CHANNEL, 0, AP_MAX_CLIENTS);

    dns.setErrorReplyCode(DNSReplyCode::NoError);
    dns.start(DNS_PORT, "*", AP_IP);

    DefaultHeaders::Instance().addHeader("Access-Control-Allow-Origin", "*");
    DefaultHeaders::Instance().addHeader("Access-Control-Allow-Methods", "GET, POST, OPTIONS");
    DefaultHeaders::Instance().addHeader("Access-Control-Allow-Headers", "Content-Type, Authorization");

    ws.onEvent(onWsEvent);
    server.addHandler(&ws);
    apiSetup(server);
    otaSetup(server);
    server.begin();

    s_lastWsPushMs = millis();
    s_lastBroadcastEvtId = lastEventId();

    Serial.println("==========================================");
    Serial.printf("[BOOT] SmartWater Firmware v%s (%s)\n", SWM_FW_VERSION, SWM_DEVICE_ID);
    Serial.printf("[BOOT] SoftAP %s: SSID=%s, IP=%s, ch=%d, max=%d\n",
                  apOk ? "started" : "FAILED",
                  SWM_AP_SSID,
                  WiFi.softAPIP().toString().c_str(),
                  AP_CHANNEL,
                  AP_MAX_CLIENTS);
    Serial.printf("[BOOT] Free heap: %u bytes\n", (unsigned)ESP.getFreeHeap());
    Serial.println("==========================================");
}

void netLoop() {
    dns.processNextRequest();
    ws.cleanupClients();
    otaLoop();

    uint8_t curClients = (uint8_t)ws.count();
    if (curClients != s_lastWsCount) {
        s_lastWsCount = curClients;
        controlSetClientCount(curClients);
        s_stateDirty = true;
    }

    // Push any newly emitted events immediately over WebSocket
    uint32_t latestEvt = lastEventId();
    if (latestEvt > s_lastBroadcastEvtId) {
        if (curClients > 0) {
            Event evts[30];
            size_t n = apiCopyEventsSince(s_lastBroadcastEvtId, 0, evts);
            for (size_t i = 0; i < n; i++) {
                JsonDocument evDoc;
                apiBuildEventJson(evts[i], evDoc);
                String evStr;
                serializeJson(evDoc, evStr);
                ws.textAll(evStr);
            }
        }
        s_lastBroadcastEvtId = latestEvt;
    }

    // Push state JSON every 1 s and immediately on any change
    unsigned long now = millis();
    bool periodicDue = (now - s_lastWsPushMs >= 1000UL);
    bool dirty = s_stateDirty;

    if (periodicDue || dirty) {
        s_stateDirty = false;
        Snapshot snap = controlSnapshot();
        bool changed = !s_hasLastSnap || snapshotChanged(snap, s_lastSnap);

        if (periodicDue || changed) {
            s_lastSnap = snap;
            s_hasLastSnap = true;
            s_lastWsPushMs = now;

            if (curClients > 0) {
                String stateStr;
                buildSerializedState(snap, stateStr);
                ws.textAll(stateStr);
            }
        }
    }
}
