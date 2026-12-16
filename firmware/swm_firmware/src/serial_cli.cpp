#include "serial_cli.h"
#include "cal.h"
#include "events.h"
#include "sensors.h"
#include "control.h"
#include "relays.h"
#include "config.h"

#ifdef ARDUINO
#include <Arduino.h>
#include <ArduinoJson.h>

static unsigned long s_lastPrintMs = 0;
static char s_rxBuf[128];
static size_t s_rxLen = 0;

void serialCliInit() {
    Serial.begin(115200);
    s_rxLen = 0;
}

static int parseTankMaskArg(const char* raw) {
    if (!raw) return -1;
    while (*raw == ' ' || *raw == '\t') raw++;
    size_t len = strlen(raw);
    while (len > 0 && (raw[len - 1] == ' ' || raw[len - 1] == '\t' ||
                       raw[len - 1] == '\r' || raw[len - 1] == '\n')) {
        len--;
    }
    if (len == 0) return 0;

    if (len == 3 &&
        (raw[0] == 'a' || raw[0] == 'A') &&
        (raw[1] == 'l' || raw[1] == 'L') &&
        (raw[2] == 'l' || raw[2] == 'L')) {
        return 7;
    }

    int mask = 0;
    size_t i = 0;
    while (i < len) {
        while (i < len && (raw[i] == ' ' || raw[i] == ',')) i++;
        if (i >= len) break;
        char c = raw[i];
        if (c < '0' || c > '2') return -1;
        i++;
        while (i < len && raw[i] == ' ') i++;
        if (i < len && raw[i] != ',') return -1;
        mask |= (1 << (c - '0'));
        if (i < len && raw[i] == ',') {
            i++;
            while (i < len && raw[i] == ' ') i++;
            if (i >= len) return -1; // trailing comma
        }
    }
    return (mask > 0) ? mask : -1;
}

static void printHelp() {
    Serial.println(F("--- SWM Serial Commands ---"));
    Serial.println(F("help                     - Show this help"));
    Serial.println(F("status                   - Print full snapshot JSON"));
    Serial.println(F("dist                     - Print current ultrasonic distances in cm"));
    Serial.println(F("cal show                 - Show calibration parameters"));
    Serial.println(F("tare <0|1|2|all|0,2>     - Tare tank(s) (sampling 21 pings)"));
    Serial.println(F("height <tank> <hCm>      - Set tank height"));
    Serial.println(F("set <tank> <empty> <full> - Manually set calibration"));
    Serial.println(F("cal reset <tank|all>     - Reset calibration for tank(s)"));
    Serial.println(F("events                   - Print recent event buffer"));
    Serial.println(F("notify test <code> [tank] - Inject synthetic event (r:\"TEST\")"));
    Serial.println(F("sim level <tank> <pct>|off - Override level for 60s (channels OFF)"));
    Serial.println(F("---------------------------"));
}

static void executeCommand(char* cmdLine) {
    while (*cmdLine == ' ') cmdLine++;
    if (strlen(cmdLine) == 0) return;

    if (strcmp(cmdLine, "help") == 0) {
        printHelp();
    } else if (strcmp(cmdLine, "status") == 0) {
        Snapshot snap = controlSnapshot();
        Serial.printf("{\"boot\":%lu,\"g\":%.1f,\"r\":%.1f,\"c\":%.1f,\"dm\":%u,\"gm\":%u,\"ds\":%u,\"gp\":%s}\n",
            (unsigned long)snap.boot, snap.g, snap.r, snap.c, snap.dm, snap.gm, snap.ds, snap.gp ? "true" : "false");
    } else if (strcmp(cmdLine, "dist") == 0) {
        const char* names[3] = {"Ground", "Rain", "Recycle"};
        for (int t = 0; t < 3; t++) {
            float raw[10];
            float valid[10];
            int vn = 0;
            Serial.printf("  %s raw[10]: [", names[t]);
            for (int i = 0; i < 10; i++) {
                float s = sensorsReadRawPing(t);
                raw[i] = s;
                if (s > 0.0f) valid[vn++] = s;
                Serial.printf("%s%.2f", (i > 0 ? ", " : ""), raw[i]);
#ifdef ARDUINO
                if (i < 9) delay(15);
#endif
            }
            if (vn > 0) {
                for (int i = 0; i < vn - 1; i++) {
                    for (int j = 0; j < vn - i - 1; j++) {
                        if (valid[j] > valid[j + 1]) {
                            float tmp = valid[j];
                            valid[j] = valid[j + 1];
                            valid[j + 1] = tmp;
                        }
                    }
                }
                float minV = valid[0];
                float maxV = valid[vn - 1];
                float medV = (vn % 2 == 1) ? valid[vn / 2] : 0.5f * (valid[(vn / 2) - 1] + valid[vn / 2]);
                Serial.printf("] min=%.2f max=%.2f med=%.2f (%d/10 valid)\n",
                              minV, maxV, medV, vn);
            } else {
                Serial.println(F("] NO_ECHO (0/10 valid)"));
            }
        }
        Serial.printf("Distances: Ground=%.2f cm, Rain=%.2f cm, Recycle=%.2f cm, SoilRaw=%d\n",
            getRawDistanceCm(0), getRawDistanceCm(1), getRawDistanceCm(2), getSoilRaw());
    } else if (strcmp(cmdLine, "cal show") == 0) {
        const char* names[3] = {"Ground", "Rain", "Recycle"};
        for (int i = 0; i < 3; i++) {
            TankCalData td = calGetTank(i);
            Serial.printf("[%s] empty=%.2f cm, full=%.2f cm, ok=%s, spread=%.2f cm, res=%.1f%%\n",
                names[i], td.emptyCm, td.fullCm, td.ok ? "YES" : "NO", td.spreadCm, td.resPct);
        }
        SoilCalData sd = calGetSoil();
        Serial.printf("[Soil] dry=%d, wet=%d, ok=%s\n", sd.dryRaw, sd.wetRaw, sd.ok ? "YES" : "NO");
    } else if (strncmp(cmdLine, "tare", 4) == 0 && (cmdLine[4] == '\0' || cmdLine[4] == ' ')) {
        int mask = parseTankMaskArg(cmdLine + 4);
        if (mask == 0) mask = 7; // Default `tare` with no args targets all tanks
        if (mask < 0) {
            Serial.println(F("Usage: tare <0|1|2|all|0,2>"));
            return;
        }
        Serial.printf("Executing tare with mask %d (sampling 21 pings)...\n", mask);
        CalOpResult res = calTare((uint8_t)mask);
        if (res.ok) {
            Serial.println(F("Tare SUCCESS:"));
            for (int i = 0; i < res.count; i++) {
                Serial.printf("  Tank %d: empty=%.2f cm, spread=%.2f cm, samples=%d\n",
                    res.res[i].tank, res.res[i].emptyCm, res.res[i].spreadCm, res.res[i].samples);
            }
        } else {
            Serial.printf("Tare FAILED: %s\n", res.err);
        }
    } else if (strncmp(cmdLine, "height", 6) == 0) {
        int tank = 0;
        float h = 0.0f;
        if (sscanf(cmdLine + 6, "%d %f", &tank, &h) == 2) {
            CalOpResult res = calSetHeight(tank, h);
            Serial.printf("Set height tank %d h=%.2f cm: %s (%s)\n",
                tank, h, res.ok ? "SUCCESS" : "FAILED", res.err);
        } else {
            Serial.println(F("Usage: height <tank> <heightCm>"));
        }
    } else if (strncmp(cmdLine, "set", 3) == 0 && strncmp(cmdLine, "setSoil", 7) != 0) {
        int tank = 0;
        float empty = 0.0f, fullD = 0.0f;
        if (sscanf(cmdLine + 3, "%d %f %f", &tank, &empty, &fullD) == 3) {
            CalOpResult res = calSet(tank, empty, fullD);
            Serial.printf("Cal set tank %d empty=%.2f full=%.2f: %s (%s)\n",
                tank, empty, fullD, res.ok ? "SUCCESS" : "FAILED", res.err);
        } else {
            Serial.println(F("Usage: set <tank> <emptyCm> <fullCm>"));
        }
    } else if (strncmp(cmdLine, "cal reset", 9) == 0 && (cmdLine[9] == '\0' || cmdLine[9] == ' ')) {
        int mask = parseTankMaskArg(cmdLine + 9);
        if (mask <= 0) {
            Serial.println(F("Usage: cal reset <0|1|2|all|0,2>"));
            return;
        }
        CalOpResult res = calReset((uint8_t)mask);
        Serial.printf("Cal reset mask %d: %s\n", mask, res.ok ? "SUCCESS" : "FAILED");
    } else if (strcmp(cmdLine, "events") == 0) {
        EventRecord evts[30];
        size_t n = eventsCopySince(0, 0, evts);
        Serial.printf("Total events in buffer: %u\n", (unsigned int)n);
        for (size_t i = 0; i < n; i++) {
            Serial.printf("  [%lu] boot=%lu up=%lu code=%s tank=%d to=%d v=%d r=%s\n",
                (unsigned long)evts[i].id, (unsigned long)evts[i].boot, (unsigned long)evts[i].up,
                evts[i].code, evts[i].tank, evts[i].to, evts[i].v, evts[i].r);
        }
    } else if (strncmp(cmdLine, "notify test", 11) == 0) {
        char code[24] = "TEST_EVENT";
        int tank = -1;
        int to = -1;
        if (sscanf(cmdLine + 11, "%23s %d %d", code, &tank, &to) >= 1) {
            int16_t val = -1;
            if (strcmp(code, "TANK_FULL") == 0) val = 91;
            else if (strcmp(code, "TANK_LOW") == 0) val = 9;
            else if (strcmp(code, "SOIL_DRY") == 0) val = 28;
            else if (strcmp(code, "SOIL_WET") == 0) val = 60;
            if (strcmp(code, "DAILY_SWITCH") == 0 && to < 0 && tank >= 0) {
                to = (tank == 0) ? 1 : 0;
            }
            eventsInject(code, (int8_t)tank, (int8_t)to, val, "TEST");
            Serial.printf("Injected event: code=%s tank=%d to=%d v=%d r=TEST\n",
                          code, tank, to, (int)val);
        } else {
            eventsInject("TEST_EVENT", 0, -1, -1, "TEST");
            Serial.println(F("Injected default TEST_EVENT tank=0 r=TEST"));
        }
    } else if (strncmp(cmdLine, "sim level", 9) == 0) {
        int tank = 0;
        char arg[16] = "";
        if (sscanf(cmdLine + 9, "%d %15s", &tank, arg) == 2 && tank >= 0 && tank < 3) {
            if ((arg[0] == 'o' || arg[0] == 'O') &&
                (arg[1] == 'f' || arg[1] == 'F') &&
                (arg[2] == 'f' || arg[2] == 'F') &&
                arg[3] == '\0') {
                sensorsSimTankDistance(tank, -999.0f, 0);
                Serial.printf("Cleared simulated level for tank %d\n", tank);
                return;
            }
            Snapshot snap = controlSnapshot();
            if (snap.dm != CH_OFF || snap.gm != CH_OFF ||
                getActiveDaily() != -1 || isGardenPumpActive()) {
                Serial.println(F("ERROR: Cannot simulate level while channels are active!"));
                return;
            }
            char* endPtr = nullptr;
            float pct = strtof(arg, &endPtr);
            if (endPtr == arg || *endPtr != '\0' || pct < 0.0f || pct > 100.0f) {
                Serial.println(F("Usage: sim level <tank> <0..100|off>"));
                return;
            }
            TankCalData td = calGetTank(tank);
            if (td.ok && td.emptyCm > td.fullCm) {
                float dist = td.emptyCm - (pct / 100.0f) * (td.emptyCm - td.fullCm);
                sensorsSimTankDistance(tank, dist, 60000UL);
                Serial.printf("Simulated tank %d level %.1f%% for 60s (dist=%.2f cm)\n", tank, pct, dist);
            } else {
                Serial.println(F("ERROR: Tank not calibrated. Distance cannot be mapped."));
            }
        } else {
            Serial.println(F("Usage: sim level <tank> <0..100|off>"));
        }
    } else {
        Serial.printf("Unknown command: %s (type 'help' for commands)\n", cmdLine);
    }
}

void serialCliTick() {
    unsigned long now = millis();

    // Broadcast 2-second telemetry line
    if (now - s_lastPrintMs >= 2000) {
        s_lastPrintMs = now;
        Serial.printf("SWM {\"d\":[%.2f,%.2f,%.2f],\"lv\":[%.1f,%.1f,%.1f],\"soilRaw\":%d,\"ds\":%d,\"gp\":%s,\"boot\":%lu}\n",
            getRawDistanceCm(0), getRawDistanceCm(1), getRawDistanceCm(2),
            getTankFloatLevel(0), getTankFloatLevel(1), getTankFloatLevel(2),
            getSoilRaw(),
            getActiveDaily() >= 0 ? (getActiveDaily() + 1) : 0,
            isGardenPumpActive() ? "true" : "false",
            (unsigned long)eventsGetBoot());
    }

    // Read incoming characters
    while (Serial.available() > 0) {
        char c = (char)Serial.read();
        if (c == '\r' || c == '\n') {
            if (s_rxLen > 0) {
                s_rxBuf[s_rxLen] = '\0';
                executeCommand(s_rxBuf);
                s_rxLen = 0;
            }
        } else if (s_rxLen < sizeof(s_rxBuf) - 1) {
            s_rxBuf[s_rxLen++] = c;
        }
    }
}

#else
void serialCliInit() {}
void serialCliTick() {}
#endif
