#include "lcd_ui.h"
#include "config.h"
#include <stdio.h>
#include <string.h>
#include <math.h>

#ifdef ARDUINO
#include <Arduino.h>
#include <Wire.h>
#include <LiquidCrystal_I2C.h>

static LiquidCrystal_I2C lcd(LCD_I2C_ADDR, LCD_COLS, LCD_ROWS);
#else
#include <chrono>
static inline unsigned long hostLcdMillis() {
    using namespace std::chrono;
    static auto start = steady_clock::now();
    return (unsigned long)duration_cast<milliseconds>(steady_clock::now() - start).count();
}
#define millis hostLcdMillis
#endif

static bool lcdInitialized = false;
static uint8_t currentScreen = 0;
static unsigned long lastRotateMs = 0;
static unsigned long lastDrawMs = 0;
static char prevRow0[17] = "";
static char prevRow1[17] = "";
static unsigned long injectedTimeMs = 0;
static bool hasInjectedTime = false;

static unsigned long lcdNowMs() {
    if (hasInjectedTime) {
        return injectedTimeMs;
    }
    return millis();
}

void lcdUiSetTimeMs(unsigned long nowMs) {
    hasInjectedTime = true;
    injectedTimeMs = nowMs;
}

void lcdUiUseRealTime() {
    hasInjectedTime = false;
}

uint8_t lcdUiCurrentScreen() {
    return currentScreen;
}

static void padRow16(char out[17], const char* text) {
    snprintf(out, 17, "%-16.16s", text ? text : "");
}

static void fmtLevel4(char out[5], float lvl, const char* status) {
    if (lvl < 0.0f || (status && strcmp(status, "FAULT") == 0)) {
        strcpy(out, "ERR ");
    } else {
        int pct = (int)roundf(lvl);
        if (pct < 0) pct = 0;
        if (pct > 100) pct = 100;
        snprintf(out, 5, "%3d%%", pct);
    }
}

static const char* modeLabel4(uint8_t m) {
    switch (m) {
        case CH_AUTO:   return "AUTO";
        case CH_MANUAL: return "MAN ";
        default:        return "OFF ";
    }
}

void lcdFormatPumpsLabel(uint8_t ds, bool gp, char out[5]) {
    const char* d = (ds == 1) ? "G" : (ds == 2) ? "R" : "";
    if (*d && gp)  snprintf(out, 5, "%s+C", d);
    else if (*d)   snprintf(out, 5, "%s", d);
    else if (gp)   snprintf(out, 5, "C");
    else           snprintf(out, 5, "---");
}

void lcdFormatScreen(uint8_t screenIdx, const Snapshot& snap, char row0[17], char row1[17]) {
    char buf0[32];
    char buf1[32];
    uint8_t idx = screenIdx % LCD_SCREEN_COUNT;

    if (idx == 0) {
        // Screen 1: tank levels and running pumps
        char g[5], r[5], c[5], pumps[5];
        fmtLevel4(g, snap.g, snap.gs);
        fmtLevel4(r, snap.r, snap.rs);
        fmtLevel4(c, snap.c, snap.cs);
        lcdFormatPumpsLabel(snap.ds, snap.gp, pumps);
        snprintf(buf0, sizeof(buf0), "G:%s R:%s", g, r);
        snprintf(buf1, sizeof(buf1), "C:%s ON:%s", c, pumps);
    } else if (idx == 1) {
        // Screen 2: daily and garden mode and source
        const char* dSrc = (snap.ds == 1) ? "GND" : (snap.ds == 2) ? "RAIN" : "----";
        const char* gSrc = snap.gp ? "ON" : "OFF";
        snprintf(buf0, sizeof(buf0), "DAILY %-4s %-4s", modeLabel4(snap.dm), dSrc);
        snprintf(buf1, sizeof(buf1), "GARDEN %-4s %-3s", modeLabel4(snap.gm), gSrc);
    } else if (idx == 2) {
        // Screen 3: soil and garden status
        if (snap.soil < 0 || !snap.soilCalibrated || strcmp(snap.soilSt, "FAULT") == 0) {
            snprintf(buf0, sizeof(buf0), "SOIL:ERROR");
        } else {
            snprintf(buf0, sizeof(buf0), "SOIL:%3d%% %-4s", snap.soil, snap.soilSt);
        }
        if (snap.gp) {
            snprintf(buf1, sizeof(buf1), "GARDEN:WATERING");
        } else if (strcmp(snap.alertCode, "GARDEN_TIMEOUT") == 0) {
            snprintf(buf1, sizeof(buf1), "GARDEN:COOLDOWN");
        } else {
            snprintf(buf1, sizeof(buf1), "GARDEN:IDLE");
        }
    } else {
        // Screen 4: SoftAP and connected clients
        snprintf(buf0, sizeof(buf0), "AP:%s", SWM_LCD_AP_LABEL);
        snprintf(buf1, sizeof(buf1), "CLIENTS:%u", (unsigned)snap.clients);
    }

    padRow16(row0, buf0);
    padRow16(row1, buf1);
}

bool lcdFormatAlert(const Snapshot& snap, char row0[17], char row1[17]) {
    char buf0[32];
    char buf1[32];

    if (snap.estop) {
        padRow16(row0, "!! E-STOP !!");
        padRow16(row1, "CLEAR IN APP");
        return true;
    }

    if (snap.full[1]) {
        int lvl = (snap.r < 0.0f) ? 100 : (int)roundf(snap.r);
        snprintf(buf1, sizeof(buf1), "LEVEL:%3d%%", lvl);
        padRow16(row0, "RAIN TANK FULL");
        padRow16(row1, buf1);
        return true;
    }

    if (snap.full[0]) {
        int lvl = (snap.g < 0.0f) ? 100 : (int)roundf(snap.g);
        snprintf(buf1, sizeof(buf1), "LEVEL:%3d%%", lvl);
        padRow16(row0, "GROUND TANK FULL");
        padRow16(row1, buf1);
        return true;
    }

    if (snap.full[2]) {
        int lvl = (snap.c < 0.0f) ? 100 : (int)roundf(snap.c);
        snprintf(buf1, sizeof(buf1), "LEVEL:%3d%%", lvl);
        padRow16(row0, "RECYCLE FULL");
        padRow16(row1, buf1);
        return true;
    }

    if (strcmp(snap.alertCode, "GARDEN_TIMEOUT") == 0) {
        padRow16(row0, "GARDEN TIMEOUT");
        padRow16(row1, "COOLING DOWN");
        return true;
    }

    if (strcmp(snap.alertCode, "RECYCLE_LOW") == 0) {
        padRow16(row0, "RECYCLE LOW");
        padRow16(row1, "GARDEN WAITING");
        return true;
    }

    if (strcmp(snap.alertCode, "GARDEN_WAITS") == 0) {
        padRow16(row0, "GARDEN WAITS");
        padRow16(row1, "DAILY RUNNING");
        return true;
    }

    if (strcmp(snap.alertCode, "DAILY_NOT_MANUAL") == 0) {
        padRow16(row0, "DAILY NOT MANUAL");
        padRow16(row1, "SET MANUAL FIRST");
        return true;
    }

    if (strcmp(snap.alertCode, "RECYCLE_GARDEN_ONLY") == 0) {
        padRow16(row0, "RECYCLE = GARDEN");
        padRow16(row1, "ONLY");
        return true;
    }

    if (strcmp(snap.alertCode, "DAILY_LOW") == 0) {
        char g[5], r[5];
        fmtLevel4(g, snap.g, snap.gs);
        fmtLevel4(r, snap.r, snap.rs);
        snprintf(buf1, sizeof(buf1), "G:%s R:%s", g, r);
        padRow16(row0, "DAILY WATER LOW");
        padRow16(row1, buf1);
        return true;
    }

    if (strcmp(snap.alertCode, "TANK_LOW") == 0) {
        padRow16(row0, "SELECTED TANK");
        padRow16(row1, "IS LOW");
        return true;
    }

    if (strcmp(snap.alertCode, "SENSOR_FAULT") == 0) {
        if (strcmp(snap.soilSt, "FAULT") == 0 && snap.gm == CH_AUTO) {
            padRow16(row0, "SOIL SENSOR ERR");
            padRow16(row1, "GARDEN PAUSED");
            return true;
        }
        if (strcmp(snap.gs, "FAULT") == 0 && strcmp(snap.rs, "FAULT") == 0 && snap.dm == CH_AUTO) {
            padRow16(row0, "DAILY SENSOR ERR");
            padRow16(row1, "CHECK SENSORS");
            return true;
        }
        char tChar = 'G';
        if (strcmp(snap.gs, "FAULT") == 0) tChar = 'G';
        else if (strcmp(snap.rs, "FAULT") == 0) tChar = 'R';
        else if (strcmp(snap.cs, "FAULT") == 0) tChar = 'C';
        snprintf(buf0, sizeof(buf0), "SENSOR FAULT");
        snprintf(buf1, sizeof(buf1), "CHECK TANK: %c", tChar);
        padRow16(row0, buf0);
        padRow16(row1, buf1);
        return true;
    }

    if (strcmp(snap.alertCode, "LINK_LOST_MANUAL") == 0) {
        padRow16(row0, "LINK LOST");
        padRow16(row1, "MANUAL STOPPED");
        return true;
    }

    (void)buf0;
    return false;
}

static void lcdWriteRows(const char row0[17], const char row1[17]) {
    if (strcmp(row0, prevRow0) == 0 && strcmp(row1, prevRow1) == 0) {
        return;
    }
    strcpy(prevRow0, row0);
    strcpy(prevRow1, row1);

#ifdef ARDUINO
    lcd.setCursor(0, 0);
    lcd.print(row0);
    lcd.setCursor(0, 1);
    lcd.print(row1);
#endif
}

void lcdUiInit() {
    if (lcdInitialized) return;
    lcdInitialized = true;
    currentScreen = 0;
    lastRotateMs = lcdNowMs();
    lastDrawMs = 0;
    prevRow0[0] = '\0';
    prevRow1[0] = '\0';

#ifdef ARDUINO
    Wire.begin(PIN_LCD_SDA, PIN_LCD_SCL);
    lcd.init();
    lcd.backlight();
    char r0[17], r1[17];
    padRow16(r0, "SMART WATER");
    padRow16(r1, "STARTING...");
    lcdWriteRows(r0, r1);
#endif
}

void lcdUiUpdate(const Snapshot& snap) {
    if (!lcdInitialized) {
        lcdUiInit();
    }

    unsigned long now = lcdNowMs();
    char row0[17];
    char row1[17];

    if (lcdFormatAlert(snap, row0, row1)) {
        lastRotateMs = now;
        lcdWriteRows(row0, row1);
        return;
    }

    if (now - lastRotateMs >= LCD_ROTATE_INTERVAL_MS) {
        lastRotateMs = now;
        currentScreen = (currentScreen + 1) % LCD_SCREEN_COUNT;
    }

    if (lastDrawMs == 0 || (now - lastDrawMs >= CONTROL_TICK_MS) || prevRow0[0] == '\0') {
        lastDrawMs = now;
        lcdFormatScreen(currentScreen, snap, row0, row1);
        lcdWriteRows(row0, row1);
    }
}
