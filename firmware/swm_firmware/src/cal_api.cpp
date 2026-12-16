#include "cal_api.h"
#include "cal.h"
#include "sensors.h"
#include "net.h"
#include "config.h"

#ifdef ARDUINO
#include <Arduino.h>
#include <ESPAsyncWebServer.h>
#include <ArduinoJson.h>

static void sendJson(AsyncWebServerRequest* req, int status, const JsonDocument& doc) {
    String out;
    serializeJson(doc, out);
    AsyncWebServerResponse* resp = req->beginResponse(status, "application/json", out);
    resp->addHeader("Access-Control-Allow-Origin", "*");
    resp->addHeader("Access-Control-Allow-Methods", "GET, POST, OPTIONS");
    resp->addHeader("Access-Control-Allow-Headers", "Content-Type");
    req->send(resp);
}

static const size_t MAX_CAL_BODY_BYTES = 1024;

static void collectCalBody(AsyncWebServerRequest *request, uint8_t *data, size_t len, size_t index, size_t total) {
    if (total == 0 || total > MAX_CAL_BODY_BYTES) {
        return;
    }
    if (index == 0) {
        if (request->_tempObject != nullptr) {
            free(request->_tempObject);
            request->_tempObject = nullptr;
        }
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

void registerCalApi(AsyncWebServer& server) {
    // GET /api/cal
    server.on("/api/cal", HTTP_GET, [](AsyncWebServerRequest* request) {
        JsonDocument doc;
        JsonObject calObj = doc["cal"].to<JsonObject>();
        JsonArray emptyArr = calObj["emptyCm"].to<JsonArray>();
        JsonArray fullArr = calObj["fullCm"].to<JsonArray>();
        JsonArray heightArr = calObj["heightCm"].to<JsonArray>();
        JsonArray okArr = calObj["ok"].to<JsonArray>();
        JsonArray atArr = calObj["at"].to<JsonArray>();
        JsonArray spreadArr = calObj["spreadCm"].to<JsonArray>();
        JsonArray resArr = calObj["resPct"].to<JsonArray>();

        for (int i = 0; i < 3; i++) {
            TankCalData td = calGetTank(i);
            emptyArr.add(td.emptyCm);
            fullArr.add(td.fullCm);
            heightArr.add(td.heightCm);
            okArr.add(td.ok);
            atArr.add(td.at);
            spreadArr.add(td.spreadCm);
            resArr.add(td.resPct);
        }

        JsonObject soilObj = doc["soilCal"].to<JsonObject>();
        SoilCalData sd = calGetSoil();
        soilObj["dry"] = sd.dryRaw;
        soilObj["wet"] = sd.wetRaw;
        soilObj["ok"] = sd.ok;

        sendJson(request, 200, doc);
    });

    // POST /api/cal
    server.on("/api/cal", HTTP_POST, [](AsyncWebServerRequest* request) {
        const char *body = (const char *)request->_tempObject;
        size_t bodyLen = (body != nullptr) ? strlen(body) : 0;

        JsonDocument reqDoc;
        DeserializationError err = deserializeJson(reqDoc, body, bodyLen);
        if (err || !reqDoc.is<JsonObject>()) {
            Serial.printf("[CAL_API] BAD_JSON cl=%u len=%u err=%s te=%s\n",
                          (unsigned)request->contentLength(),
                          (unsigned)bodyLen,
                          err ? err.c_str() : "not-object",
                          request->header("Transfer-Encoding").c_str());
            JsonDocument res;
            res["ok"] = false;
            res["err"] = "BAD_JSON";
            sendJson(request, 400, res);
            return;
        }

        CalOpResult opRes;
        memset(&opRes, 0, sizeof(opRes));

        const char* op = reqDoc["op"];
        if (op != nullptr) {
            if (strcmp(op, "tare") == 0) {
                uint8_t mask = reqDoc["mask"] | 0;
                opRes = calTare(mask);
            } else if (strcmp(op, "setHeight") == 0) {
                int tank = reqDoc["tank"] | -1;
                float heightCm = reqDoc["heightCm"] | 0.0f;
                opRes = calSetHeight(tank, heightCm);
            } else if (strcmp(op, "captureFull") == 0) {
                uint8_t mask = reqDoc["mask"] | 0;
                opRes = calCaptureFull(mask);
            } else if (strcmp(op, "set") == 0) {
                int tank = reqDoc["tank"] | -1;
                float emptyCm = reqDoc["emptyCm"] | (reqDoc["empty"] | 0.0f);
                float fullCm = reqDoc["fullCm"] | (reqDoc["full"] | 0.0f);
                opRes = calSet(tank, emptyCm, fullCm);
            } else if (strcmp(op, "reset") == 0) {
                uint8_t mask = reqDoc["mask"] | 7;
                opRes = calReset(mask);
            } else if (strcmp(op, "soilDry") == 0) {
                opRes = calCaptureSoilDry();
            } else if (strcmp(op, "soilWet") == 0) {
                opRes = calCaptureSoilWet();
            } else if (strcmp(op, "setSoil") == 0) {
                int dry = reqDoc["dry"] | (reqDoc["soilDry"] | 0);
                int wet = reqDoc["wet"] | (reqDoc["soilWet"] | 0);
                opRes = calSetSoil(dry, wet);
            } else {
                opRes.ok = false;
                strncpy(opRes.err, "BAD_OP", sizeof(opRes.err) - 1);
            }
        } else {
            // Legacy payloads without "op"
            const char* capture = reqDoc["capture"];
            if (capture != nullptr) {
                int tank = reqDoc["tank"] | -1;
                if (strcmp(capture, "empty") == 0 && tank >= 0 && tank <= 2) {
                    opRes = calTare((uint8_t)(1 << tank));
                } else if (strcmp(capture, "full") == 0 && tank >= 0 && tank <= 2) {
                    opRes = calCaptureFull((uint8_t)(1 << tank));
                } else if (strcmp(capture, "soilDry") == 0) {
                    opRes = calCaptureSoilDry();
                } else if (strcmp(capture, "soilWet") == 0) {
                    opRes = calCaptureSoilWet();
                } else {
                    opRes.ok = false;
                    strncpy(opRes.err, "BAD_VALUE", sizeof(opRes.err) - 1);
                }
            } else if (!reqDoc["tank"].isNull() && (!reqDoc["empty"].isNull() || !reqDoc["emptyCm"].isNull()) &&
                (!reqDoc["full"].isNull() || !reqDoc["fullCm"].isNull())) {
                int tank = reqDoc["tank"] | -1;
                float emptyCm = reqDoc["emptyCm"] | (reqDoc["empty"] | 0.0f);
                float fullCm = reqDoc["fullCm"] | (reqDoc["full"] | 0.0f);
                opRes = calSet(tank, emptyCm, fullCm);
            } else if (!reqDoc["soilDry"].isNull() || !reqDoc["soilWet"].isNull()) {
                int dry = reqDoc["soilDry"] | DEFAULT_SOIL_DRY_RAW;
                int wet = reqDoc["soilWet"] | DEFAULT_SOIL_WET_RAW;
                opRes = calSetSoil(dry, wet);
            } else {
                opRes.ok = false;
                strncpy(opRes.err, "BAD_VALUE", sizeof(opRes.err) - 1);
            }
        }

        if (opRes.ok) {
            netNotifyStateChange();
        }

        JsonDocument resDoc;
        resDoc["ok"] = opRes.ok;
        resDoc["err"] = opRes.ok ? "" : opRes.err;
        if (opRes.count > 0) {
            JsonArray arr = resDoc["res"].to<JsonArray>();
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

        int statusCode = opRes.ok ? 200 : ((strcmp(opRes.err, "BUSY_CAL") == 0) ? 409 : 400);
        sendJson(request, statusCode, resDoc);
    }, nullptr, collectCalBody);
}
#endif
