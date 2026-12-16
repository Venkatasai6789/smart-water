#include "api.h"
#include "config.h"
#include "timekeeper.h"
#include "cal.h"
#include "cal_api.h"
#include "events.h"
#include <math.h>
#include <string.h>
#include <stdlib.h>

#ifdef ARDUINO
#include "net.h"
#include <Arduino.h>

static portMUX_TYPE s_eventsMux = portMUX_INITIALIZER_UNLOCKED;
static const size_t MAX_JSON_BODY_BYTES = 1024;
#endif

static float round1(float v) {
    if (v < 0.0f) return -1.0f;
    return roundf(v * 10.0f) / 10.0f;
}

static int roundPct(float v) {
    if (v < 0.0f) return -1;
    return (int)lroundf(v);
}

void apiBuildStateJson(const Snapshot& snap, JsonDocument& doc) {
    doc["t"] = "state";
    doc["seq"] = snap.seq;
    doc["boot"] = snap.boot;

    doc["g"] = roundPct(snap.g);
    doc["r"] = roundPct(snap.r);
    doc["c"] = roundPct(snap.c);

    JsonArray lvArr = doc["lv"].to<JsonArray>();
    for (int i = 0; i < 3; i++) {
        if (snap.calibrated[i] && snap.lv[i] >= 0.0f) {
            lvArr.add(round1(snap.lv[i]));
        } else {
            lvArr.add(nullptr);
        }
    }

    JsonArray lowfArr = doc["lowf"].to<JsonArray>();
    lowfArr.add(snap.lowf[0]);
    lowfArr.add(snap.lowf[1]);
    lowfArr.add(snap.lowf[2]);

    doc["gs"] = snap.gs;
    doc["rs"] = snap.rs;
    doc["cs"] = snap.cs;

    doc["gd"] = round1(snap.gd);
    doc["rd"] = round1(snap.rd);
    doc["cd"] = round1(snap.cd);

    JsonArray fullArr = doc["full"].to<JsonArray>();
    fullArr.add(snap.full[0]);
    fullArr.add(snap.full[1]);
    fullArr.add(snap.full[2]);

    doc["soil"] = snap.soil;
    doc["soilRaw"] = snap.soilRaw;
    doc["soilSt"] = snap.soilSt;

    doc["dm"] = snap.dm;
    doc["gm"] = snap.gm;
    doc["dt"] = snap.dt;
    doc["ds"] = snap.ds;
    doc["gp"] = snap.gp;
    doc["estop"] = snap.estop;

    doc["alert"] = snap.alert;
    doc["alertCode"] = snap.alertCode;

    doc["dRun"] = snap.dRun;
    doc["gRun"] = snap.gRun;

    JsonObject useObj = doc["use"].to<JsonObject>();
    useObj["g"] = snap.useG;
    useObj["r"] = snap.useR;
    useObj["c"] = snap.useC;

    doc["up"] = snap.up;
    doc["clients"] = snap.clients;
    doc["timeSynced"] = snap.timeSynced;
    doc["lastEvt"] = snap.lastEvt;

    JsonObject calObj = doc["cal"].to<JsonObject>();
    JsonArray calEmpty = calObj["emptyCm"].to<JsonArray>();
    JsonArray calFull = calObj["fullCm"].to<JsonArray>();
    JsonArray calHeight = calObj["heightCm"].to<JsonArray>();
    JsonArray calOk = calObj["ok"].to<JsonArray>();
    JsonArray calAt = calObj["at"].to<JsonArray>();
    JsonArray calSpread = calObj["spreadCm"].to<JsonArray>();
    JsonArray calRes = calObj["resPct"].to<JsonArray>();

    for (int i = 0; i < 3; i++) {
        calEmpty.add(round1(snap.cal[i].emptyCm));
        calFull.add(round1(snap.cal[i].fullCm));
        calHeight.add(round1(snap.cal[i].heightCm));
        calOk.add(snap.cal[i].ok);
        calAt.add(snap.cal[i].at);
        calSpread.add(round1(snap.cal[i].spreadCm));
        calRes.add(round1(snap.cal[i].resPct));
    }

    JsonObject soilCalObj = doc["soilCal"].to<JsonObject>();
    soilCalObj["dry"] = snap.soilCal.dryRaw;
    soilCalObj["wet"] = snap.soilCal.wetRaw;
    soilCalObj["ok"] = snap.soilCal.ok;

    JsonObject cfgObj = doc["cfg"].to<JsonObject>();
    cfgObj["low"] = (int)lroundf(snap.cfgLow);
    cfgObj["rec"] = (int)lroundf(snap.cfgRec);
    cfgObj["full"] = (int)lroundf(snap.cfgFull);
    cfgObj["fullClear"] = (int)lroundf(snap.cfgFullClear);
    cfgObj["maxRun"] = snap.cfgMaxRun;
    cfgObj["soilDry"] = (int)lroundf(snap.cfgSoilDry);
    cfgObj["soilWet"] = (int)lroundf(snap.cfgSoilWet);

    JsonArray emptyArr = cfgObj["emptyCm"].to<JsonArray>();
    emptyArr.add(round1(snap.emptyCm[0]));
    emptyArr.add(round1(snap.emptyCm[1]));
    emptyArr.add(round1(snap.emptyCm[2]));

    JsonArray fullCmArr = cfgObj["fullCm"].to<JsonArray>();
    fullCmArr.add(round1(snap.fullCm[0]));
    fullCmArr.add(round1(snap.fullCm[1]));
    fullCmArr.add(round1(snap.fullCm[2]));

    JsonArray calArr = cfgObj["calibrated"].to<JsonArray>();
    calArr.add(snap.calibrated[0]);
    calArr.add(snap.calibrated[1]);
    calArr.add(snap.calibrated[2]);

    cfgObj["soilCalibrated"] = snap.soilCalibrated;

    doc["fw"] = snap.fw;
    doc["id"] = snap.id;
}

void apiBuildEventJsonObject(const Event& evt, JsonObject doc) {
    doc["t"] = "event";
    doc["id"] = evt.id;
    doc["boot"] = evt.boot;
    doc["ts"] = evt.ts;
    doc["up"] = evt.up;
    doc["code"] = evt.code;
    doc["tank"] = evt.tank;
    if (evt.to >= 0) doc["to"] = evt.to;
    if (evt.v >= 0) doc["v"] = evt.v;
    if (evt.r[0] != '\0') doc["r"] = evt.r;
}

void apiBuildEventJson(const Event& evt, JsonDocument& doc) {
    JsonObject obj = doc.to<JsonObject>();
    apiBuildEventJsonObject(evt, obj);
}

void apiBuildAckJson(uint32_t id, bool ok, const char* err, JsonDocument& doc) {
    doc["t"] = "ack";
    doc["id"] = id;
    doc["ok"] = ok;
    doc["err"] = (err != nullptr) ? err : "";
}

void apiBuildUsageJson(const Snapshot& snap, JsonDocument& doc) {
    JsonObject today = doc["today"].to<JsonObject>();
    today["g"] = snap.useG;
    today["r"] = snap.useR;
    today["c"] = snap.useC;
    doc["timeSynced"] = snap.timeSynced;
}

void apiBuildInfoJson(JsonDocument& doc) {
    doc["id"] = SWM_DEVICE_ID;
    doc["fw"] = SWM_FW_VERSION;
    doc["build"] = __DATE__ " " __TIME__;
    doc["ssid"] = SWM_AP_SSID;
    doc["ip"] = SWM_AP_IP_STR;
}

static void setErr(char err[24], const char* msg) {
    strncpy(err, msg, 23);
    err[23] = '\0';
}

bool apiParseCommandJson(const char* json, size_t len, uint32_t& outId, Cmd& outCmd, char err[24]) {
    outId = 0;
    memset(&outCmd, 0, sizeof(outCmd));
    err[0] = '\0';

    if (json == nullptr || len == 0) {
        setErr(err, "BAD_VALUE");
        return false;
    }

    JsonDocument doc;
    DeserializationError derr = deserializeJson(doc, json, len);
    if (derr || !doc.is<JsonObject>()) {
        setErr(err, "BAD_VALUE");
        return false;
    }

    if (doc["id"].is<uint32_t>()) {
        outId = doc["id"].as<uint32_t>();
    }

    if (!doc["cmd"].is<const char*>()) {
        setErr(err, "BAD_VALUE");
        return false;
    }
    const char* cmdStr = doc["cmd"].as<const char*>();
    if (cmdStr == nullptr) {
        setErr(err, "BAD_VALUE");
        return false;
    }

    if (strcmp(cmdStr, "hb") == 0) {
        outCmd.type = CMD_HB;
        outCmd.v = doc["v"].is<int>() ? doc["v"].as<int>() : 0;
        return true;
    }

    if (!doc["v"].is<int>()) {
        setErr(err, "BAD_VALUE");
        return false;
    }
    outCmd.v = doc["v"].as<int>();

    if (strcmp(cmdStr, "daily") == 0) {
        outCmd.type = CMD_DAILY;
    } else if (strcmp(cmdStr, "dailytank") == 0) {
        outCmd.type = CMD_DAILYTANK;
    } else if (strcmp(cmdStr, "garden") == 0) {
        outCmd.type = CMD_GARDEN;
    } else if (strcmp(cmdStr, "gardenpump") == 0) {
        outCmd.type = CMD_GARDENPUMP;
    } else if (strcmp(cmdStr, "estop") == 0) {
        outCmd.type = CMD_ESTOP;
    } else {
        setErr(err, "BAD_VALUE");
        return false;
    }

    return true;
}

bool apiParseTimeJson(const char* json, size_t len, uint32_t& outEpoch, int16_t& outTzMin, char err[24]) {
    outEpoch = 0;
    outTzMin = 0;
    err[0] = '\0';

    if (json == nullptr || len == 0) {
        setErr(err, "BAD_VALUE");
        return false;
    }

    JsonDocument doc;
    DeserializationError derr = deserializeJson(doc, json, len);
    if (derr || !doc.is<JsonObject>()) {
        setErr(err, "BAD_VALUE");
        return false;
    }

    if (!doc["epoch"].is<uint32_t>()) {
        setErr(err, "BAD_VALUE");
        return false;
    }
    uint32_t epoch = doc["epoch"].as<uint32_t>();
    if (epoch == 0) {
        setErr(err, "BAD_VALUE");
        return false;
    }

    int16_t tzMin = 0;
    if (!doc["tzMin"].isNull()) {
        if (!doc["tzMin"].is<int>()) {
            setErr(err, "BAD_VALUE");
            return false;
        }
        int tzVal = doc["tzMin"].as<int>();
        if (tzVal < -720 || tzVal > 840) {
            setErr(err, "BAD_VALUE");
            return false;
        }
        tzMin = (int16_t)tzVal;
    }

    outEpoch = epoch;
    outTzMin = tzMin;
    return true;
}

bool apiParseCalJson(const char* json, size_t len, Cmd& outCmd, char err[24]) {
    memset(&outCmd, 0, sizeof(outCmd));
    err[0] = '\0';

    if (json == nullptr || len == 0) {
        setErr(err, "BAD_VALUE");
        return false;
    }

    JsonDocument doc;
    DeserializationError derr = deserializeJson(doc, json, len);
    if (derr || !doc.is<JsonObject>()) {
        setErr(err, "BAD_VALUE");
        return false;
    }

    // Variant 1: capture current live reading
    if (!doc["capture"].isNull()) {
        if (!doc["capture"].is<const char*>()) {
            setErr(err, "BAD_VALUE");
            return false;
        }
        const char* cap = doc["capture"].as<const char*>();
        if (cap == nullptr) {
            setErr(err, "BAD_VALUE");
            return false;
        }

        if (strcmp(cap, "empty") == 0 || strcmp(cap, "full") == 0) {
            if (!doc["tank"].is<int>()) {
                setErr(err, "BAD_VALUE");
                return false;
            }
            int tank = doc["tank"].as<int>();
            if (tank < 0 || tank > 2) {
                setErr(err, "BAD_VALUE");
                return false;
            }
            outCmd.type = CMD_CAL_CAPTURE;
            outCmd.tank = tank;
            strncpy(outCmd.captureMode, cap, sizeof(outCmd.captureMode) - 1);
            outCmd.captureMode[sizeof(outCmd.captureMode) - 1] = '\0';
            return true;
        }

        if (strcmp(cap, "soilDry") == 0 || strcmp(cap, "soilWet") == 0) {
            outCmd.type = CMD_CAL_CAPTURE;
            outCmd.tank = 0;
            strncpy(outCmd.captureMode, cap, sizeof(outCmd.captureMode) - 1);
            outCmd.captureMode[sizeof(outCmd.captureMode) - 1] = '\0';
            return true;
        }

        setErr(err, "BAD_VALUE");
        return false;
    }

    // Variant 2: explicit soil calibration
    if (!doc["soilDry"].isNull() || !doc["soilWet"].isNull()) {
        if (!doc["soilDry"].is<int>() || !doc["soilWet"].is<int>()) {
            setErr(err, "BAD_VALUE");
            return false;
        }
        int dryRaw = doc["soilDry"].as<int>();
        int wetRaw = doc["soilWet"].as<int>();
        if (dryRaw <= SOIL_ADC_RAIL_LOW || dryRaw >= SOIL_ADC_RAIL_HIGH ||
            wetRaw <= SOIL_ADC_RAIL_LOW || wetRaw >= SOIL_ADC_RAIL_HIGH ||
            dryRaw == wetRaw) {
            setErr(err, "BAD_VALUE");
            return false;
        }
        outCmd.type = CMD_CAL_SOIL;
        outCmd.dryRaw = dryRaw;
        outCmd.wetRaw = wetRaw;
        return true;
    }

    // Variant 3: explicit tank calibration
    if (doc["tank"].is<int>() && doc["empty"].is<float>() && doc["full"].is<float>()) {
        int tank = doc["tank"].as<int>();
        float emptyCm = doc["empty"].as<float>();
        float fullCm = doc["full"].as<float>();
        if (tank < 0 || tank > 2 || !isfinite(emptyCm) || !isfinite(fullCm) ||
            fullCm < 0.0f || (emptyCm - fullCm) < MIN_CAL_SPAN_CM) {
            setErr(err, "BAD_VALUE");
            return false;
        }
        outCmd.type = CMD_CAL_TANK;
        outCmd.tank = tank;
        outCmd.emptyCm = emptyCm;
        outCmd.fullCm = fullCm;
        return true;
    }

    setErr(err, "BAD_VALUE");
    return false;
}

#ifdef ARDUINO

size_t apiCopyEventsSince(uint32_t sinceId, uint32_t clientBoot, Event out[30]) {
    return eventsCopySince(sinceId, clientBoot, out);
}

static void sendJsonDoc(AsyncWebServerRequest *request, int statusCode, const JsonDocument& doc) {
    String body;
    serializeJson(doc, body);
    request->send(statusCode, "application/json", body);
}

static void collectJsonBody(AsyncWebServerRequest *request, uint8_t *data, size_t len, size_t index, size_t total) {
    if (total == 0 || total > MAX_JSON_BODY_BYTES) {
        return;
    }
    if (index == 0) {
        char *buf = (char *)malloc(total + 1);
        if (buf == nullptr) {
            return;
        }
        buf[total] = '\0';
        request->_tempObject = buf;
    }
    if (request->_tempObject != nullptr && index + len <= total) {
        memcpy(((char *)request->_tempObject) + index, data, len);
    }
}

void apiSetup(AsyncWebServer& server) {
    // Android captive-portal / connectivity checks (Contract 2.1)
    server.on("/generate_204", HTTP_GET, [](AsyncWebServerRequest *request) {
        request->send(204);
    });
    server.on("/gen_204", HTTP_GET, [](AsyncWebServerRequest *request) {
        request->send(204);
    });

    // CORS preflight
    server.on("/api/*", HTTP_OPTIONS, [](AsyncWebServerRequest *request) {
        request->send(204);
    });

    // GET /api/state (Contract 2.4)
    server.on("/api/state", HTTP_GET, [](AsyncWebServerRequest *request) {
        Snapshot snap = controlSnapshot();
        JsonDocument doc;
        apiBuildStateJson(snap, doc);
        sendJsonDoc(request, 200, doc);
    });

    // POST /api/cmd (Contract 2.5)
    server.on("/api/cmd", HTTP_POST, [](AsyncWebServerRequest *request) {
        const char *body = (const char *)request->_tempObject;
        size_t bodyLen = (body != nullptr) ? strlen(body) : 0;

        uint32_t reqId = 0;
        if (body != nullptr && bodyLen > 0) {
            JsonDocument incoming;
            if (!deserializeJson(incoming, body, bodyLen)) {
                reqId = incoming["id"] | 0U;
                const char* cmdStr = incoming["cmd"] | "";
                if (strcmp(cmdStr, "notifytest") == 0) {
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
                    JsonDocument ack;
                    apiBuildAckJson(reqId, true, "", ack);
                    sendJsonDoc(request, 200, ack);
                    return;
                }
            }
        }

        Cmd cmd;
        char err[24] = "";

        if (!apiParseCommandJson(body, bodyLen, reqId, cmd, err)) {
            JsonDocument ack;
            apiBuildAckJson(reqId, false, err, ack);
            sendJsonDoc(request, 400, ack);
            return;
        }

        bool ok = controlSubmit(cmd, err);
        if (ok && cmd.type != CMD_HB) {
            netNotifyStateChange();
        }

        JsonDocument ack;
        apiBuildAckJson(reqId, ok, ok ? "" : err, ack);
        sendJsonDoc(request, 200, ack);
    }, nullptr, collectJsonBody);

    // GET /api/events?since=ID&boot=BOOT (Contract v1.1)
    server.on("/api/events", HTTP_GET, [](AsyncWebServerRequest *request) {
        uint32_t sinceId = 0;
        uint32_t clientBoot = 0;
        if (request->hasParam("since")) {
            String val = request->getParam("since")->value();
            long parsed = val.toInt();
            if (parsed > 0) {
                sinceId = (uint32_t)parsed;
            }
        }
        if (request->hasParam("boot")) {
            String val = request->getParam("boot")->value();
            long parsed = val.toInt();
            if (parsed > 0) {
                clientBoot = (uint32_t)parsed;
            }
        }

        Event evts[30];
        size_t n = apiCopyEventsSince(sinceId, clientBoot, evts);

        JsonDocument doc;
        JsonArray arr = doc["events"].to<JsonArray>();
        for (size_t i = 0; i < n; i++) {
            JsonObject obj = arr.add<JsonObject>();
            apiBuildEventJsonObject(evts[i], obj);
        }
        sendJsonDoc(request, 200, doc);
    });

    // GET /api/usage (Contract 2.7)
    server.on("/api/usage", HTTP_GET, [](AsyncWebServerRequest *request) {
        Snapshot snap = controlSnapshot();
        JsonDocument doc;
        apiBuildUsageJson(snap, doc);
        sendJsonDoc(request, 200, doc);
    });

    // POST /api/time (Contract 2.7)
    server.on("/api/time", HTTP_POST, [](AsyncWebServerRequest *request) {
        const char *body = (const char *)request->_tempObject;
        size_t bodyLen = (body != nullptr) ? strlen(body) : 0;

        uint32_t epoch = 0;
        int16_t tzMin = 0;
        char err[24] = "";

        if (!apiParseTimeJson(body, bodyLen, epoch, tzMin, err)) {
            JsonDocument res;
            res["ok"] = false;
            res["err"] = err;
            sendJsonDoc(request, 400, res);
            return;
        }

        timekeeperSet(epoch, tzMin);
        netNotifyStateChange();

        JsonDocument res;
        res["ok"] = true;
        res["epoch"] = timeNowEpoch();
        res["tzMin"] = timeGetTzMin();
        res["timeSynced"] = timeSynced();
        sendJsonDoc(request, 200, res);
    }, nullptr, collectJsonBody);

    // GET /api/info (Contract 2.7)
    server.on("/api/info", HTTP_GET, [](AsyncWebServerRequest *request) {
        JsonDocument doc;
        apiBuildInfoJson(doc);
        sendJsonDoc(request, 200, doc);
    });

    // Calibration API (Contract v1.1 GET/POST /api/cal)
    registerCalApi(server);

    server.onNotFound([](AsyncWebServerRequest *request) {
        request->send(404, "application/json", "{\"ok\":false,\"err\":\"NOT_FOUND\"}");
    });
}

#endif // ARDUINO
