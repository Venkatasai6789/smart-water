#include <unity.h>
#include <ArduinoJson.h>
#include <string.h>
#include <math.h>

#include "config.h"
#include "control.h"
#include "relays.h"
#include "sensors.h"
#include "storage.h"
#include "timekeeper.h"
#include "lcd_ui.h"
#include "api.h"

static unsigned long g_simTimeMs = 1000;

static void advanceSimMs(unsigned long deltaMs) {
    g_simTimeMs += deltaMs;
    controlSetTimeMs(g_simTimeMs);
    timekeeperSetMockMillis((uint32_t)g_simTimeMs);
}

// Helper to run enough sensor ticks (spaced by ULTRASONIC_READ_GAP_MS) so all 3 tanks
// update and EMA smoothing settles when injected distances change.
static void settleSensors(int cycles = 18) {
    for (int i = 0; i < cycles; i++) {
        advanceSimMs(ULTRASONIC_READ_GAP_MS);
        sensorsTick();
    }
}

static void submitAndApply(const Cmd& cmd, bool expectedOk = true, const char* expectedErr = nullptr) {
    char err[24] = "";
    bool ok = controlSubmit(cmd, err);
    TEST_ASSERT_EQUAL_MESSAGE(expectedOk, ok, err);
    if (expectedErr != nullptr) {
        TEST_ASSERT_EQUAL_STRING(expectedErr, err);
    }
    if (ok) {
        controlApplyQueued();
    }
}

// Map desired tank % (0..100) to distance cm using test calibration (empty=20.0, full=2.5)
static constexpr float TEST_EMPTY_CM = 20.0f;
static constexpr float TEST_FULL_CM = 2.5f;

static float pctToDefaultDist(float pct) {
    return TEST_EMPTY_CM - (pct / 100.0f) * (TEST_EMPTY_CM - TEST_FULL_CM);
}

void setUp(void) {
    g_simTimeMs = 1000;
    timekeeperSetMockMillis((uint32_t)g_simTimeMs);
    controlSetTimeMs(g_simTimeMs);
    UsageCounters zeroUsage = {0, 0, 0, 0};
    storageSaveUsage(zeroUsage);

    controlInit();
    // Explicitly calibrate test fixture using Contract v1.1 limits (>= 2.5 cm blind zone)
    for (int t = 0; t < 3; t++) {
        storageSaveTankCalibration(t, TEST_EMPTY_CM, TEST_FULL_CM, true);
        calSet(t, TEST_EMPTY_CM, TEST_FULL_CM);
    }
    storageSaveSoilCalibration(DEFAULT_SOIL_DRY_RAW, DEFAULT_SOIL_WET_RAW, true);
    calSetSoil(DEFAULT_SOIL_DRY_RAW, DEFAULT_SOIL_WET_RAW);

    // Re-inject deterministic time after controlInit() -> sensorsInit() / relaysInit() / lcdUiInit()
    controlSetTimeMs(g_simTimeMs);
    timekeeperSetMockMillis((uint32_t)g_simTimeMs);
    feedHeartbeat();
}

void tearDown(void) {
    controlUseRealTime();
}

// ============================================================================
// TASK 1: Contract 2.3 - 2.7 Conformance Tests (Thresholds, Snapshot, api.cpp)
// ============================================================================

void test_contract_thresholds_match_spec(void) {
    TEST_ASSERT_FLOAT_WITHIN(0.01f, 10.0f, TANK_LOW_CUTOFF);
    TEST_ASSERT_FLOAT_WITHIN(0.01f, 20.0f, TANK_RECOVER_AT);
    TEST_ASSERT_FLOAT_WITHIN(0.01f, 90.0f, TANK_FULL_THRESHOLD);
    TEST_ASSERT_FLOAT_WITHIN(0.01f, 85.0f, TANK_FULL_CLEAR_THRESHOLD);
    TEST_ASSERT_FLOAT_WITHIN(0.01f, 35.0f, SOIL_DRY_THRESHOLD);
    TEST_ASSERT_FLOAT_WITHIN(0.01f, 55.0f, SOIL_WET_THRESHOLD);
    TEST_ASSERT_EQUAL_UINT32(600, MAX_GARDEN_RUN_SEC);
    TEST_ASSERT_EQUAL_UINT32(1800, GARDEN_COOLDOWN_SEC);
    TEST_ASSERT_EQUAL_UINT32(300, DAILY_SWITCH_GAP_MS);
    TEST_ASSERT_EQUAL_UINT32(500, POWER_STAGGER_MS);
    TEST_ASSERT_EQUAL_UINT32(30000, HEARTBEAT_TIMEOUT_MS);
    TEST_ASSERT_FLOAT_WITHIN(0.01f, 5.0f, MIN_CAL_SPAN_CM);
    TEST_ASSERT_TRUE(ALLOW_PARALLEL_PUMPS);
}

void test_contract_api_build_state_json(void) {
    Snapshot snap;
    memset(&snap, 0, sizeof(snap));

    snap.seq = 1042;
    snap.g = 78.0f;
    snap.r = 100.0f;
    snap.c = 37.0f;
    strcpy(snap.gs, "OK");
    strcpy(snap.rs, "OK");
    strcpy(snap.cs, "OK");
    snap.gd = 4.4f;
    snap.rd = 2.0f;
    snap.cd = 12.6f;
    snap.full[0] = false;
    snap.full[1] = true;
    snap.full[2] = false;
    snap.soil = 52;
    snap.soilRaw = 2410;
    strcpy(snap.soilSt, "OK");
    snap.dm = 1;
    snap.gm = 1;
    snap.dt = 0;
    snap.ds = 1;
    snap.gp = false;
    snap.estop = false;
    strcpy(snap.alert, "DAILY SUPPLY ACTIVE");
    strcpy(snap.alertCode, "DAILY_ACTIVE");
    snap.dRun = 124;
    snap.gRun = 0;
    snap.useG = 780;
    snap.useR = 240;
    snap.useC = 1080;
    snap.up = 8040;
    snap.clients = 1;
    snap.timeSynced = true;
    snap.lastEvt = 18;
    snap.cfgLow = 10.0f;
    snap.cfgRec = 20.0f;
    snap.cfgFull = 90.0f;
    snap.cfgFullClear = 85.0f;
    snap.cfgMaxRun = 600;
    snap.cfgSoilDry = 35.0f;
    snap.cfgSoilWet = 55.0f;
    for (int i = 0; i < 3; i++) {
        snap.emptyCm[i] = 20.0f;
        snap.fullCm[i] = 2.0f;
        snap.calibrated[i] = true;
    }
    snap.soilCalibrated = true;
    strcpy(snap.fw, "2.0.0");
    strcpy(snap.id, "SWM-ESP32-01");

    JsonDocument doc;
    apiBuildStateJson(snap, doc);

    TEST_ASSERT_TRUE(doc.is<JsonObject>());
    TEST_ASSERT_EQUAL_STRING("state", doc["t"].as<const char*>());
    TEST_ASSERT_TRUE(doc["seq"].is<uint32_t>());
    TEST_ASSERT_EQUAL_UINT32(1042, doc["seq"].as<uint32_t>());

    TEST_ASSERT_TRUE(doc["g"].is<int>());
    TEST_ASSERT_EQUAL_INT(78, doc["g"].as<int>());
    TEST_ASSERT_EQUAL_INT(100, doc["r"].as<int>());
    TEST_ASSERT_EQUAL_INT(37, doc["c"].as<int>());
    TEST_ASSERT_EQUAL_STRING("OK", doc["gs"].as<const char*>());
    TEST_ASSERT_EQUAL_STRING("OK", doc["rs"].as<const char*>());
    TEST_ASSERT_EQUAL_STRING("OK", doc["cs"].as<const char*>());
    TEST_ASSERT_FLOAT_WITHIN(0.05f, 4.4f, doc["gd"].as<float>());
    TEST_ASSERT_FLOAT_WITHIN(0.05f, 2.0f, doc["rd"].as<float>());
    TEST_ASSERT_FLOAT_WITHIN(0.05f, 12.6f, doc["cd"].as<float>());

    TEST_ASSERT_TRUE(doc["full"].is<JsonArray>());
    TEST_ASSERT_EQUAL_UINT(3, doc["full"].as<JsonArray>().size());
    TEST_ASSERT_FALSE(doc["full"][0].as<bool>());
    TEST_ASSERT_TRUE(doc["full"][1].as<bool>());
    TEST_ASSERT_FALSE(doc["full"][2].as<bool>());

    TEST_ASSERT_EQUAL_INT(52, doc["soil"].as<int>());
    TEST_ASSERT_EQUAL_INT(2410, doc["soilRaw"].as<int>());
    TEST_ASSERT_EQUAL_STRING("OK", doc["soilSt"].as<const char*>());

    TEST_ASSERT_EQUAL_UINT8(1, doc["dm"].as<uint8_t>());
    TEST_ASSERT_EQUAL_UINT8(1, doc["gm"].as<uint8_t>());
    TEST_ASSERT_EQUAL_INT(0, doc["dt"].as<int>());
    TEST_ASSERT_EQUAL_UINT8(1, doc["ds"].as<uint8_t>());
    TEST_ASSERT_TRUE(doc["gp"].is<bool>());
    TEST_ASSERT_FALSE(doc["gp"].as<bool>());
    TEST_ASSERT_TRUE(doc["estop"].is<bool>());
    TEST_ASSERT_FALSE(doc["estop"].as<bool>());
    TEST_ASSERT_EQUAL_STRING("DAILY SUPPLY ACTIVE", doc["alert"].as<const char*>());
    TEST_ASSERT_EQUAL_STRING("DAILY_ACTIVE", doc["alertCode"].as<const char*>());
    TEST_ASSERT_EQUAL_UINT32(124, doc["dRun"].as<uint32_t>());
    TEST_ASSERT_EQUAL_UINT32(0, doc["gRun"].as<uint32_t>());

    TEST_ASSERT_TRUE(doc["use"].is<JsonObject>());
    TEST_ASSERT_EQUAL_UINT32(780, doc["use"]["g"].as<uint32_t>());
    TEST_ASSERT_EQUAL_UINT32(240, doc["use"]["r"].as<uint32_t>());
    TEST_ASSERT_EQUAL_UINT32(1080, doc["use"]["c"].as<uint32_t>());

    TEST_ASSERT_EQUAL_UINT32(8040, doc["up"].as<uint32_t>());
    TEST_ASSERT_EQUAL_UINT8(1, doc["clients"].as<uint8_t>());
    TEST_ASSERT_TRUE(doc["timeSynced"].as<bool>());
    TEST_ASSERT_EQUAL_UINT32(18, doc["lastEvt"].as<uint32_t>());

    TEST_ASSERT_TRUE(doc["cfg"].is<JsonObject>());
    TEST_ASSERT_EQUAL_INT(10, doc["cfg"]["low"].as<int>());
    TEST_ASSERT_EQUAL_INT(20, doc["cfg"]["rec"].as<int>());
    TEST_ASSERT_EQUAL_INT(90, doc["cfg"]["full"].as<int>());
    TEST_ASSERT_EQUAL_INT(85, doc["cfg"]["fullClear"].as<int>());
    TEST_ASSERT_EQUAL_UINT32(600, doc["cfg"]["maxRun"].as<uint32_t>());
    TEST_ASSERT_EQUAL_INT(35, doc["cfg"]["soilDry"].as<int>());
    TEST_ASSERT_EQUAL_INT(55, doc["cfg"]["soilWet"].as<int>());
    TEST_ASSERT_EQUAL_UINT(3, doc["cfg"]["emptyCm"].as<JsonArray>().size());
    TEST_ASSERT_EQUAL_UINT(3, doc["cfg"]["fullCm"].as<JsonArray>().size());
    TEST_ASSERT_EQUAL_UINT(3, doc["cfg"]["calibrated"].as<JsonArray>().size());
    TEST_ASSERT_TRUE(doc["cfg"]["soilCalibrated"].as<bool>());

    TEST_ASSERT_EQUAL_STRING("2.0.0", doc["fw"].as<const char*>());
    TEST_ASSERT_EQUAL_STRING("SWM-ESP32-01", doc["id"].as<const char*>());

    // Fault serialization: negative levels serialize as -1
    snap.g = -1.0f;
    snap.gd = -1.0f;
    snap.soil = -1;
    JsonDocument faultDoc;
    apiBuildStateJson(snap, faultDoc);
    TEST_ASSERT_EQUAL_INT(-1, faultDoc["g"].as<int>());
    TEST_ASSERT_FLOAT_WITHIN(0.01f, -1.0f, faultDoc["gd"].as<float>());
    TEST_ASSERT_EQUAL_INT(-1, faultDoc["soil"].as<int>());
}

void test_contract_api_build_event_ack_usage_info(void) {
    Event evt = {19, 1, 1742031210, 0, "TANK_FULL", 1, -1, 91, ""};
    JsonDocument evtDoc;
    apiBuildEventJson(evt, evtDoc);
    TEST_ASSERT_EQUAL_STRING("event", evtDoc["t"].as<const char*>());
    TEST_ASSERT_EQUAL_UINT32(19, evtDoc["id"].as<uint32_t>());
    TEST_ASSERT_EQUAL_UINT32(1742031210, evtDoc["ts"].as<uint32_t>());
    TEST_ASSERT_EQUAL_STRING("TANK_FULL", evtDoc["code"].as<const char*>());
    TEST_ASSERT_EQUAL_INT(1, evtDoc["tank"].as<int>());
    TEST_ASSERT_EQUAL_INT(91, evtDoc["v"].as<int>());

    JsonDocument ackOkDoc;
    apiBuildAckJson(42, true, nullptr, ackOkDoc);
    TEST_ASSERT_EQUAL_STRING("ack", ackOkDoc["t"].as<const char*>());
    TEST_ASSERT_EQUAL_UINT32(42, ackOkDoc["id"].as<uint32_t>());
    TEST_ASSERT_TRUE(ackOkDoc["ok"].as<bool>());
    TEST_ASSERT_EQUAL_STRING("", ackOkDoc["err"].as<const char*>());

    JsonDocument ackErrDoc;
    apiBuildAckJson(43, false, "RECYCLE_GARDEN_ONLY", ackErrDoc);
    TEST_ASSERT_EQUAL_STRING("ack", ackErrDoc["t"].as<const char*>());
    TEST_ASSERT_EQUAL_UINT32(43, ackErrDoc["id"].as<uint32_t>());
    TEST_ASSERT_FALSE(ackErrDoc["ok"].as<bool>());
    TEST_ASSERT_EQUAL_STRING("RECYCLE_GARDEN_ONLY", ackErrDoc["err"].as<const char*>());

    Snapshot snap;
    memset(&snap, 0, sizeof(snap));
    snap.useG = 780;
    snap.useR = 240;
    snap.useC = 1080;
    snap.timeSynced = true;
    JsonDocument usageDoc;
    apiBuildUsageJson(snap, usageDoc);
    TEST_ASSERT_EQUAL_UINT32(780, usageDoc["today"]["g"].as<uint32_t>());
    TEST_ASSERT_EQUAL_UINT32(240, usageDoc["today"]["r"].as<uint32_t>());
    TEST_ASSERT_EQUAL_UINT32(1080, usageDoc["today"]["c"].as<uint32_t>());
    TEST_ASSERT_TRUE(usageDoc["timeSynced"].as<bool>());

    JsonDocument infoDoc;
    apiBuildInfoJson(infoDoc);
    TEST_ASSERT_EQUAL_STRING(SWM_DEVICE_ID, infoDoc["id"].as<const char*>());
    TEST_ASSERT_EQUAL_STRING(SWM_FW_VERSION, infoDoc["fw"].as<const char*>());
    TEST_ASSERT_EQUAL_STRING(SWM_AP_SSID, infoDoc["ssid"].as<const char*>());
    TEST_ASSERT_EQUAL_STRING(SWM_AP_IP_STR, infoDoc["ip"].as<const char*>());
    TEST_ASSERT_TRUE(infoDoc["build"].is<const char*>());
}

void test_contract_api_defensive_parsers(void) {
    uint32_t id = 0;
    Cmd cmd;
    char err[24] = "";

    // Valid commands
    const char* validCmd = "{\"id\":42,\"cmd\":\"dailytank\",\"v\":3}";
    TEST_ASSERT_TRUE(apiParseCommandJson(validCmd, strlen(validCmd), id, cmd, err));
    TEST_ASSERT_EQUAL_UINT32(42, id);
    TEST_ASSERT_EQUAL_UINT8(CMD_DAILYTANK, cmd.type);
    TEST_ASSERT_EQUAL_INT(3, cmd.v);

    const char* hbCmd = "{\"t\":\"cmd\",\"id\":7,\"cmd\":\"hb\"}";
    TEST_ASSERT_TRUE(apiParseCommandJson(hbCmd, strlen(hbCmd), id, cmd, err));
    TEST_ASSERT_EQUAL_UINT8(CMD_HB, cmd.type);
    TEST_ASSERT_EQUAL_UINT32(7, id);

    // Malformed / unknown command / missing v
    TEST_ASSERT_FALSE(apiParseCommandJson(nullptr, 0, id, cmd, err));
    TEST_ASSERT_EQUAL_STRING("BAD_VALUE", err);
    const char* badJson = "{not-json";
    TEST_ASSERT_FALSE(apiParseCommandJson(badJson, strlen(badJson), id, cmd, err));
    TEST_ASSERT_EQUAL_STRING("BAD_VALUE", err);
    const char* unknownCmd = "{\"id\":1,\"cmd\":\"reboot\",\"v\":1}";
    TEST_ASSERT_FALSE(apiParseCommandJson(unknownCmd, strlen(unknownCmd), id, cmd, err));
    TEST_ASSERT_EQUAL_STRING("BAD_VALUE", err);
    const char* strVal = "{\"id\":1,\"cmd\":\"daily\",\"v\":\"auto\"}";
    TEST_ASSERT_FALSE(apiParseCommandJson(strVal, strlen(strVal), id, cmd, err));
    TEST_ASSERT_EQUAL_STRING("BAD_VALUE", err);

    // Time parser
    uint32_t epoch = 0;
    int16_t tzMin = 0;
    const char* validTime = "{\"epoch\":1742031210,\"tzMin\":330}";
    TEST_ASSERT_TRUE(apiParseTimeJson(validTime, strlen(validTime), epoch, tzMin, err));
    TEST_ASSERT_EQUAL_UINT32(1742031210, epoch);
    TEST_ASSERT_EQUAL_INT16(330, tzMin);

    const char* badTz = "{\"epoch\":1742031210,\"tzMin\":999}";
    TEST_ASSERT_FALSE(apiParseTimeJson(badTz, strlen(badTz), epoch, tzMin, err));
    TEST_ASSERT_EQUAL_STRING("BAD_VALUE", err);
    const char* zeroEpoch = "{\"epoch\":0,\"tzMin\":0}";
    TEST_ASSERT_FALSE(apiParseTimeJson(zeroEpoch, strlen(zeroEpoch), epoch, tzMin, err));
    TEST_ASSERT_EQUAL_STRING("BAD_VALUE", err);

    // Calibration parser: tank, soil, capture, and invalid spans/rails
    const char* validCal = "{\"tank\":0,\"empty\":25.0,\"full\":3.0}";
    TEST_ASSERT_TRUE(apiParseCalJson(validCal, strlen(validCal), cmd, err));
    TEST_ASSERT_EQUAL_UINT8(CMD_CAL_TANK, cmd.type);
    TEST_ASSERT_EQUAL_INT(0, cmd.tank);
    TEST_ASSERT_FLOAT_WITHIN(0.01f, 25.0f, cmd.emptyCm);
    TEST_ASSERT_FLOAT_WITHIN(0.01f, 3.0f, cmd.fullCm);

    const char* tooSmallSpan = "{\"tank\":0,\"empty\":10.0,\"full\":7.0}";
    TEST_ASSERT_FALSE(apiParseCalJson(tooSmallSpan, strlen(tooSmallSpan), cmd, err));
    TEST_ASSERT_EQUAL_STRING("BAD_VALUE", err);

    const char* badSoilRail = "{\"soilDry\":4095,\"soilWet\":1200}";
    TEST_ASSERT_FALSE(apiParseCalJson(badSoilRail, strlen(badSoilRail), cmd, err));
    TEST_ASSERT_EQUAL_STRING("BAD_VALUE", err);

    const char* capEmpty = "{\"tank\":1,\"capture\":\"empty\"}";
    TEST_ASSERT_TRUE(apiParseCalJson(capEmpty, strlen(capEmpty), cmd, err));
    TEST_ASSERT_EQUAL_UINT8(CMD_CAL_CAPTURE, cmd.type);
    TEST_ASSERT_EQUAL_INT(1, cmd.tank);
    TEST_ASSERT_EQUAL_STRING("empty", cmd.captureMode);
}

// ============================================================================
// TASK 2: Logic v2 Scenarios (L1 - L20, L23) on Firmware Control/Sensors/Relays
// ============================================================================

void test_l19_boot_state_relays_off(void) {
    Snapshot snap = controlSnapshot();
    TEST_ASSERT_EQUAL_UINT8(CH_OFF, snap.dm);
    TEST_ASSERT_EQUAL_UINT8(CH_OFF, snap.gm);
    TEST_ASSERT_EQUAL_INT(0, snap.ds);
    TEST_ASSERT_FALSE(snap.gp);
    TEST_ASSERT_FALSE(snap.estop);
    TEST_ASSERT_EQUAL_INT(-1, getActiveDaily());
    TEST_ASSERT_FALSE(isGardenPumpActive());
    TEST_ASSERT_FALSE(isRelayOn(TANK_GROUND));
    TEST_ASSERT_FALSE(isRelayOn(TANK_RAIN));
    TEST_ASSERT_FALSE(isRelayOn(TANK_RECYCLE));
}

void test_l1_daily_and_garden_parallel_staggered(void) {
    // L1: Daily AUTO, Garden AUTO, Ground 80%, Rain 100%, soil dry (30%), Recycle 50%
    sensorsInjectTankDistance(TANK_GROUND, pctToDefaultDist(80.0f));
    sensorsInjectTankDistance(TANK_RAIN, pctToDefaultDist(100.0f));
    sensorsInjectTankDistance(TANK_RECYCLE, pctToDefaultDist(50.0f));
    sensorsInjectSoilRaw(2750); // ~26% -> DRY (<=35)
    settleSensors(9);

    submitAndApply(Cmd{CMD_DAILY, CH_AUTO, 0, 0, 0, 0, 0, ""});
    submitAndApply(Cmd{CMD_GARDEN, CH_AUTO, 0, 0, 0, 0, 0, ""});

    // First tick: Ground starts immediately; Recycle waits for 500 ms power stagger
    advanceSimMs(100);
    controlTick();
    TEST_ASSERT_EQUAL_INT(TANK_GROUND, getActiveDaily());
    TEST_ASSERT_FALSE(isGardenPumpActive());
    TEST_ASSERT_TRUE(isRelayOn(TANK_GROUND));
    TEST_ASSERT_FALSE(isRelayOn(TANK_RECYCLE));

    // Before 500 ms gap elapsed: still staggered
    advanceSimMs(300);
    controlTick();
    TEST_ASSERT_EQUAL_INT(TANK_GROUND, getActiveDaily());
    TEST_ASSERT_FALSE(isGardenPumpActive());

    // After 500 ms total gap: both Ground and Recycle ON together
    advanceSimMs(250);
    controlTick();
    Snapshot snap = controlSnapshot();
    TEST_ASSERT_EQUAL_INT(1, snap.ds);
    TEST_ASSERT_TRUE(snap.gp);
    TEST_ASSERT_TRUE(isRelayOn(TANK_GROUND));
    TEST_ASSERT_TRUE(isRelayOn(TANK_RECYCLE));
    TEST_ASSERT_EQUAL_STRING("BOTH_ACTIVE", snap.alertCode);
}

void test_l2_garden_stops_at_wet_daily_stays_on(void) {
    sensorsInjectTankDistance(TANK_GROUND, pctToDefaultDist(80.0f));
    sensorsInjectTankDistance(TANK_RAIN, pctToDefaultDist(100.0f));
    sensorsInjectTankDistance(TANK_RECYCLE, pctToDefaultDist(50.0f));
    sensorsInjectSoilRaw(2750); // DRY
    settleSensors(9);

    submitAndApply(Cmd{CMD_DAILY, CH_AUTO, 0, 0, 0, 0, 0, ""});
    submitAndApply(Cmd{CMD_GARDEN, CH_AUTO, 0, 0, 0, 0, 0, ""});
    advanceSimMs(100);
    controlTick();
    advanceSimMs(600);
    controlTick();
    TEST_ASSERT_EQUAL_INT(TANK_GROUND, getActiveDaily());
    TEST_ASSERT_TRUE(isGardenPumpActive());

    // L2: Soil reaches >= 55% (wet threshold)
    sensorsInjectSoilRaw(1900); // ~73% -> WET (>=55)
    advanceSimMs(200);
    controlTick();
    TEST_ASSERT_FALSE(isGardenPumpActive());
    TEST_ASSERT_FALSE(isRelayOn(TANK_RECYCLE));
    TEST_ASSERT_EQUAL_INT(TANK_GROUND, getActiveDaily());
    TEST_ASSERT_TRUE(isRelayOn(TANK_GROUND));
}

void test_l3_to_l5_daily_auto_hysteresis(void) {
    // Pure + integrated hysteresis check
    sensorsInjectTankDistance(TANK_GROUND, pctToDefaultDist(80.0f));
    sensorsInjectTankDistance(TANK_RAIN, pctToDefaultDist(100.0f));
    sensorsInjectTankDistance(TANK_RECYCLE, pctToDefaultDist(50.0f));
    sensorsInjectSoilRaw(2410); // ~45% OK (no garden demand)
    settleSensors(9);

    submitAndApply(Cmd{CMD_DAILY, CH_AUTO, 0, 0, 0, 0, 0, ""});
    submitAndApply(Cmd{CMD_GARDEN, CH_AUTO, 0, 0, 0, 0, 0, ""});
    advanceSimMs(100);
    controlTick();
    TEST_ASSERT_EQUAL_INT(TANK_GROUND, getActiveDaily());

    // L3: Ground drops below 10% (e.g. 5%) -> break-before-make switch to Rain
    sensorsInjectTankDistance(TANK_GROUND, pctToDefaultDist(5.0f));
    for (int i = 0; i < 30; i++) {
        advanceSimMs(150);
        controlTick();
    }
    advanceSimMs(400);
    controlTick();
    TEST_ASSERT_EQUAL_INT(TANK_RAIN, getActiveDaily());
    TEST_ASSERT_FALSE(isRelayOn(TANK_GROUND));
    TEST_ASSERT_TRUE(isRelayOn(TANK_RAIN));

    // L4: Ground rises to 15% (< 20% recover threshold) -> stays on Rain
    sensorsInjectTankDistance(TANK_GROUND, pctToDefaultDist(15.0f));
    for (int i = 0; i < 30; i++) {
        advanceSimMs(150);
        controlTick();
    }
    TEST_ASSERT_EQUAL_INT(TANK_RAIN, getActiveDaily());

    // L5: Ground rises above 20% (e.g. 26%) -> returns to Ground after 300ms gap
    sensorsInjectTankDistance(TANK_GROUND, pctToDefaultDist(26.0f));
    for (int i = 0; i < 30; i++) {
        advanceSimMs(150);
        controlTick();
    }
    advanceSimMs(400);
    controlTick();
    TEST_ASSERT_EQUAL_INT(TANK_GROUND, getActiveDaily());
    TEST_ASSERT_TRUE(isRelayOn(TANK_GROUND));
    TEST_ASSERT_FALSE(isRelayOn(TANK_RAIN));
}

void test_l6_l7_channel_independence(void) {
    sensorsInjectTankDistance(TANK_GROUND, pctToDefaultDist(70.0f));
    sensorsInjectTankDistance(TANK_RAIN, pctToDefaultDist(70.0f));
    sensorsInjectTankDistance(TANK_RECYCLE, pctToDefaultDist(60.0f));
    sensorsInjectSoilRaw(2750); // DRY
    settleSensors(9);

    // L6: Daily AUTO running; set Garden MANUAL & toggle Recycle ON -> Daily stays AUTO & running
    submitAndApply(Cmd{CMD_DAILY, CH_AUTO, 0, 0, 0, 0, 0, ""});
    advanceSimMs(100);
    controlTick();
    TEST_ASSERT_EQUAL_INT(TANK_GROUND, getActiveDaily());

    submitAndApply(Cmd{CMD_GARDEN, CH_MANUAL, 0, 0, 0, 0, 0, ""});
    submitAndApply(Cmd{CMD_GARDENPUMP, 1, 0, 0, 0, 0, 0, ""});
    advanceSimMs(600);
    controlTick();
    Snapshot snap = controlSnapshot();
    TEST_ASSERT_EQUAL_UINT8(CH_AUTO, snap.dm);
    TEST_ASSERT_EQUAL_UINT8(CH_MANUAL, snap.gm);
    TEST_ASSERT_EQUAL_UINT8(1, snap.ds);
    TEST_ASSERT_TRUE(snap.gp);

    // Turn Garden pump OFF & Garden OFF -> Daily still AUTO & Ground running
    submitAndApply(Cmd{CMD_GARDENPUMP, 0, 0, 0, 0, 0, 0, ""});
    submitAndApply(Cmd{CMD_GARDEN, CH_OFF, 0, 0, 0, 0, 0, ""});
    advanceSimMs(100);
    controlTick();
    snap = controlSnapshot();
    TEST_ASSERT_EQUAL_UINT8(CH_AUTO, snap.dm);
    TEST_ASSERT_EQUAL_UINT8(1, snap.ds);
    TEST_ASSERT_FALSE(snap.gp);

    // L7: Garden AUTO watering; Daily changed to MANUAL -> Garden keeps watering
    submitAndApply(Cmd{CMD_GARDEN, CH_AUTO, 0, 0, 0, 0, 0, ""});
    advanceSimMs(600);
    controlTick();
    TEST_ASSERT_TRUE(isGardenPumpActive());

    submitAndApply(Cmd{CMD_DAILY, CH_MANUAL, 0, 0, 0, 0, 0, ""});
    advanceSimMs(200);
    controlTick();
    snap = controlSnapshot();
    TEST_ASSERT_EQUAL_UINT8(CH_MANUAL, snap.dm);
    TEST_ASSERT_EQUAL_UINT8(CH_AUTO, snap.gm);
    TEST_ASSERT_TRUE(snap.gp);
}

void test_l8_daily_manual_break_before_make_300ms(void) {
    sensorsInjectTankDistance(TANK_GROUND, pctToDefaultDist(70.0f));
    sensorsInjectTankDistance(TANK_RAIN, pctToDefaultDist(80.0f));
    sensorsInjectTankDistance(TANK_RECYCLE, pctToDefaultDist(60.0f));
    settleSensors(9);

    submitAndApply(Cmd{CMD_DAILY, CH_MANUAL, 0, 0, 0, 0, 0, ""});
    submitAndApply(Cmd{CMD_DAILYTANK, 1, 0, 0, 0, 0, 0, ""});
    submitAndApply(Cmd{CMD_GARDEN, CH_MANUAL, 0, 0, 0, 0, 0, ""});
    submitAndApply(Cmd{CMD_GARDENPUMP, 1, 0, 0, 0, 0, 0, ""});

    advanceSimMs(100);
    controlTick();
    advanceSimMs(600);
    controlTick();
    TEST_ASSERT_EQUAL_INT(TANK_GROUND, getActiveDaily());
    TEST_ASSERT_TRUE(isGardenPumpActive());

    // Switch Daily target to Rain (2): Ground turns OFF immediately, 300ms gap before Rain ON
    submitAndApply(Cmd{CMD_DAILYTANK, 2, 0, 0, 0, 0, 0, ""});
    advanceSimMs(100);
    controlTick();
    TEST_ASSERT_EQUAL_INT(-1, getActiveDaily());
    TEST_ASSERT_FALSE(isRelayOn(TANK_GROUND));
    TEST_ASSERT_FALSE(isRelayOn(TANK_RAIN));
    TEST_ASSERT_TRUE(isGardenPumpActive()); // Recycle unaffected

    advanceSimMs(150); // total 150 ms < 300 ms since Ground turned OFF
    controlTick();
    TEST_ASSERT_EQUAL_INT(-1, getActiveDaily());

    advanceSimMs(160); // total 310 ms >= 300 ms
    controlTick();
    TEST_ASSERT_EQUAL_INT(TANK_RAIN, getActiveDaily());
    TEST_ASSERT_TRUE(isRelayOn(TANK_RAIN));
    TEST_ASSERT_TRUE(isGardenPumpActive());
}

void test_l9_daily_manual_recycle_rejected(void) {
    sensorsInjectTankDistance(TANK_GROUND, pctToDefaultDist(70.0f));
    sensorsInjectTankDistance(TANK_RAIN, pctToDefaultDist(80.0f));
    sensorsInjectTankDistance(TANK_RECYCLE, pctToDefaultDist(60.0f));
    settleSensors(9);

    submitAndApply(Cmd{CMD_DAILY, CH_MANUAL, 0, 0, 0, 0, 0, ""});
    submitAndApply(Cmd{CMD_DAILYTANK, 1, 0, 0, 0, 0, 0, ""});
    advanceSimMs(100);
    controlTick();
    TEST_ASSERT_EQUAL_INT(TANK_GROUND, getActiveDaily());

    // Attempt to select Recycle (v=3) on Daily channel
    submitAndApply(Cmd{CMD_DAILYTANK, 3, 0, 0, 0, 0, 0, ""}, false, "RECYCLE_GARDEN_ONLY");
    advanceSimMs(100);
    controlTick();

    Snapshot snap = controlSnapshot();
    TEST_ASSERT_EQUAL_INT(1, snap.ds);
    TEST_ASSERT_EQUAL_STRING("RECYCLE_GARDEN_ONLY", snap.alertCode);
    TEST_ASSERT_TRUE(isRelayOn(TANK_GROUND));
    TEST_ASSERT_FALSE(isRelayOn(TANK_RECYCLE));
}

void test_l10_daily_manual_low_stops_no_swap(void) {
    sensorsInjectTankDistance(TANK_GROUND, pctToDefaultDist(70.0f));
    sensorsInjectTankDistance(TANK_RAIN, pctToDefaultDist(80.0f));
    settleSensors(9);

    submitAndApply(Cmd{CMD_DAILY, CH_MANUAL, 0, 0, 0, 0, 0, ""});
    submitAndApply(Cmd{CMD_DAILYTANK, 1, 0, 0, 0, 0, 0, ""});
    advanceSimMs(100);
    controlTick();
    TEST_ASSERT_EQUAL_INT(TANK_GROUND, getActiveDaily());

    // Ground drops below 10% -> must stop, alert TANK_LOW, NO swap to Rain even though Rain is 80%
    sensorsInjectTankDistance(TANK_GROUND, pctToDefaultDist(5.0f));
    for (int i = 0; i < 30; i++) {
        advanceSimMs(150);
        controlTick();
    }
    Snapshot snap = controlSnapshot();
    TEST_ASSERT_EQUAL_INT(0, snap.ds);
    TEST_ASSERT_FALSE(isRelayOn(TANK_GROUND));
    TEST_ASSERT_FALSE(isRelayOn(TANK_RAIN));
    TEST_ASSERT_EQUAL_STRING("TANK_LOW", snap.alertCode);
}

void test_l11_garden_auto_recycle_low_daily_unaffected(void) {
    sensorsInjectTankDistance(TANK_GROUND, pctToDefaultDist(70.0f));
    sensorsInjectTankDistance(TANK_RAIN, pctToDefaultDist(80.0f));
    sensorsInjectTankDistance(TANK_RECYCLE, pctToDefaultDist(5.0f)); // < 10%
    sensorsInjectSoilRaw(2750); // DRY
    settleSensors(9);

    submitAndApply(Cmd{CMD_DAILY, CH_AUTO, 0, 0, 0, 0, 0, ""});
    submitAndApply(Cmd{CMD_GARDEN, CH_AUTO, 0, 0, 0, 0, 0, ""});
    advanceSimMs(600);
    controlTick();

    Snapshot snap = controlSnapshot();
    TEST_ASSERT_EQUAL_INT(1, snap.ds); // Daily unaffected
    TEST_ASSERT_FALSE(snap.gp);        // Recycle off, no fallback to Ground/Rain
    TEST_ASSERT_EQUAL_STRING("RECYCLE_LOW", snap.alertCode);
}

void test_l12_l13_garden_timeout_and_wet_unlock(void) {
    sensorsInjectTankDistance(TANK_GROUND, pctToDefaultDist(70.0f));
    sensorsInjectTankDistance(TANK_RECYCLE, pctToDefaultDist(60.0f));
    sensorsInjectSoilRaw(2750); // DRY
    settleSensors(9);

    submitAndApply(Cmd{CMD_DAILY, CH_AUTO, 0, 0, 0, 0, 0, ""});
    submitAndApply(Cmd{CMD_GARDEN, CH_MANUAL, 0, 0, 0, 0, 0, ""});
    submitAndApply(Cmd{CMD_GARDENPUMP, 1, 0, 0, 0, 0, 0, ""});
    advanceSimMs(100);
    controlTick();
    advanceSimMs(600);
    controlTick();
    TEST_ASSERT_TRUE(isGardenPumpActive());

    // Advance past MAX_GARDEN_RUN_SEC (600 s) with heartbeat kept alive
    advanceSimMs((MAX_GARDEN_RUN_SEC * 1000UL) + 500UL);
    feedHeartbeat();
    controlTick();

    Snapshot snap = controlSnapshot();
    TEST_ASSERT_FALSE(snap.gp);
    TEST_ASSERT_EQUAL_INT(1, snap.ds); // Daily unaffected
    TEST_ASSERT_EQUAL_STRING("GARDEN_TIMEOUT", snap.alertCode);

    // Check GARDEN_TIMEOUT event emitted
    size_t n = 0;
    Event* evts = eventsSince(0, n);
    bool foundTimeout = false;
    for (size_t i = 0; i < n; i++) {
        if (strcmp(evts[i].code, "GARDEN_TIMEOUT") == 0) {
            foundTimeout = true;
        }
    }
    TEST_ASSERT_TRUE(foundTimeout);

    // L13: Pure evalGardenDesired check for lock cleared when soil >= 55% in AUTO
    GardenEvalState gState = {true, true, 0, g_simTimeMs};
    bool outManual = false;
    bool outTimedOut = false;
    bool want = evalGardenDesired(false, CH_AUTO, false, true, 55, g_simTimeMs + 1000,
                                  gState, outManual, outTimedOut);
    TEST_ASSERT_FALSE(want);
    TEST_ASSERT_FALSE(gState.locked);
}

void test_l14_l15_estop_latch_and_release(void) {
    sensorsInjectTankDistance(TANK_GROUND, pctToDefaultDist(70.0f));
    sensorsInjectTankDistance(TANK_RECYCLE, pctToDefaultDist(60.0f));
    sensorsInjectSoilRaw(2750); // DRY
    settleSensors(9);

    submitAndApply(Cmd{CMD_DAILY, CH_AUTO, 0, 0, 0, 0, 0, ""});
    submitAndApply(Cmd{CMD_GARDEN, CH_AUTO, 0, 0, 0, 0, 0, ""});
    advanceSimMs(100);
    controlTick();
    advanceSimMs(600);
    controlTick();
    TEST_ASSERT_EQUAL_INT(TANK_GROUND, getActiveDaily());
    TEST_ASSERT_TRUE(isGardenPumpActive());

    // L14: E-stop latched while both run -> relays off, both channels off, alert ESTOP
    submitAndApply(Cmd{CMD_ESTOP, 1, 0, 0, 0, 0, 0, ""});
    advanceSimMs(100);
    controlTick();
    Snapshot snap = controlSnapshot();
    TEST_ASSERT_TRUE(snap.estop);
    TEST_ASSERT_EQUAL_UINT8(CH_OFF, snap.dm);
    TEST_ASSERT_EQUAL_UINT8(CH_OFF, snap.gm);
    TEST_ASSERT_EQUAL_INT(0, snap.ds);
    TEST_ASSERT_FALSE(snap.gp);
    TEST_ASSERT_FALSE(isRelayOn(TANK_GROUND));
    TEST_ASSERT_FALSE(isRelayOn(TANK_RECYCLE));
    TEST_ASSERT_EQUAL_STRING("ESTOP", snap.alertCode);

    // Commands rejected while E-stop latched
    submitAndApply(Cmd{CMD_DAILY, CH_AUTO, 0, 0, 0, 0, 0, ""}, false, "ESTOP_ACTIVE");

    // Survives heartbeat timeout (simulated WiFi drop) still latched
    advanceSimMs(HEARTBEAT_TIMEOUT_MS + 1000UL);
    controlTick();
    snap = controlSnapshot();
    TEST_ASSERT_TRUE(snap.estop);
    TEST_ASSERT_EQUAL_UINT8(CH_OFF, snap.dm);
    TEST_ASSERT_EQUAL_UINT8(CH_OFF, snap.gm);

    // L15: Release E-stop -> both channels remain OFF
    submitAndApply(Cmd{CMD_ESTOP, 0, 0, 0, 0, 0, 0, ""});
    advanceSimMs(100);
    controlTick();
    snap = controlSnapshot();
    TEST_ASSERT_FALSE(snap.estop);
    TEST_ASSERT_EQUAL_UINT8(CH_OFF, snap.dm);
    TEST_ASSERT_EQUAL_UINT8(CH_OFF, snap.gm);
    TEST_ASSERT_EQUAL_INT(0, snap.ds);
    TEST_ASSERT_FALSE(snap.gp);
}

void test_l16_l17_heartbeat_loss_auto_vs_manual(void) {
    sensorsInjectTankDistance(TANK_GROUND, pctToDefaultDist(70.0f));
    sensorsInjectTankDistance(TANK_RECYCLE, pctToDefaultDist(60.0f));
    sensorsInjectSoilRaw(2750); // DRY
    settleSensors(9);

    // L16: Both AUTO running -> heartbeat lost > 30s -> both keep running
    submitAndApply(Cmd{CMD_DAILY, CH_AUTO, 0, 0, 0, 0, 0, ""});
    submitAndApply(Cmd{CMD_GARDEN, CH_AUTO, 0, 0, 0, 0, 0, ""});
    advanceSimMs(100);
    controlTick();
    advanceSimMs(600);
    controlTick();
    TEST_ASSERT_EQUAL_INT(TANK_GROUND, getActiveDaily());
    TEST_ASSERT_TRUE(isGardenPumpActive());

    advanceSimMs(HEARTBEAT_TIMEOUT_MS + 1000UL);
    controlTick();
    TEST_ASSERT_EQUAL_INT(TANK_GROUND, getActiveDaily());
    TEST_ASSERT_TRUE(isGardenPumpActive());

    // L17: Garden switched to MANUAL pump ON -> heartbeat lost > 30s -> Manual goes OFF + LINK_LOST_MANUAL
    feedHeartbeat();
    submitAndApply(Cmd{CMD_GARDEN, CH_MANUAL, 0, 0, 0, 0, 0, ""});
    submitAndApply(Cmd{CMD_GARDENPUMP, 1, 0, 0, 0, 0, 0, ""});
    advanceSimMs(600);
    controlTick();
    TEST_ASSERT_TRUE(isGardenPumpActive());

    advanceSimMs(HEARTBEAT_TIMEOUT_MS + 1000UL);
    controlTick();
    Snapshot snap = controlSnapshot();
    TEST_ASSERT_EQUAL_UINT8(CH_AUTO, snap.dm);
    TEST_ASSERT_EQUAL_INT(1, snap.ds); // Daily AUTO keeps running
    TEST_ASSERT_EQUAL_UINT8(CH_OFF, snap.gm);
    TEST_ASSERT_FALSE(snap.gp);        // Garden MANUAL switched OFF
    TEST_ASSERT_EQUAL_STRING("LINK_LOST_MANUAL", snap.alertCode);
}

void test_l20_soil_fault_debounce_daily_unaffected(void) {
    sensorsInjectTankDistance(TANK_GROUND, pctToDefaultDist(70.0f));
    sensorsInjectTankDistance(TANK_RAIN, pctToDefaultDist(80.0f));
    sensorsInjectTankDistance(TANK_RECYCLE, pctToDefaultDist(60.0f));
    sensorsInjectSoilRaw(4095); // Rail fault
    settleSensors(9);

    submitAndApply(Cmd{CMD_DAILY, CH_AUTO, 0, 0, 0, 0, 0, ""});
    submitAndApply(Cmd{CMD_GARDEN, CH_AUTO, 0, 0, 0, 0, 0, ""});
    advanceSimMs(500);
    controlTick();

    Snapshot snap = controlSnapshot();
    TEST_ASSERT_EQUAL_INT(1, snap.ds);
    TEST_ASSERT_FALSE(snap.gp);
    TEST_ASSERT_EQUAL_INT(-1, snap.soil);
    TEST_ASSERT_EQUAL_STRING("FAULT", snap.soilSt);
    TEST_ASSERT_EQUAL_STRING("SENSOR_FAULT", snap.alertCode);

    // Verify SENSOR_FAULT event is debounced for 10s
    size_t n = 0;
    eventsSince(0, n);
    TEST_ASSERT_EQUAL_UINT(0, n);

    advanceSimMs(SENSOR_FAULT_DEBOUNCE_MS + 500UL);
    feedHeartbeat();
    controlTick();
    Event* evts = eventsSince(0, n);
    TEST_ASSERT_TRUE(n >= 1);
    TEST_ASSERT_EQUAL_STRING("SENSOR_FAULT", evts[0].code);
    TEST_ASSERT_EQUAL_INT(3, evts[0].tank);
}

void test_l23_lcd_formatting_exact_16_chars(void) {
    Snapshot snap;
    memset(&snap, 0, sizeof(snap));
    snap.g = 78.0f;
    snap.r = 100.0f;
    snap.c = 37.0f;
    strcpy(snap.gs, "OK");
    strcpy(snap.rs, "OK");
    strcpy(snap.cs, "OK");
    snap.dm = CH_AUTO;
    snap.gm = CH_MANUAL;
    snap.ds = 1;
    snap.gp = true;
    snap.soil = 35;
    snap.soilCalibrated = true;
    strcpy(snap.soilSt, "DRY");
    snap.clients = 2;

    char r0[17], r1[17];
    for (uint8_t s = 0; s < LCD_SCREEN_COUNT; s++) {
        lcdFormatScreen(s, snap, r0, r1);
        TEST_ASSERT_EQUAL_UINT(16, strlen(r0));
        TEST_ASSERT_EQUAL_UINT(16, strlen(r1));
    }

    // Pump label variants
    char p[5];
    lcdFormatPumpsLabel(0, false, p); TEST_ASSERT_EQUAL_STRING("---", p);
    lcdFormatPumpsLabel(1, false, p); TEST_ASSERT_EQUAL_STRING("G", p);
    lcdFormatPumpsLabel(2, false, p); TEST_ASSERT_EQUAL_STRING("R", p);
    lcdFormatPumpsLabel(0, true, p);  TEST_ASSERT_EQUAL_STRING("C", p);
    lcdFormatPumpsLabel(1, true, p);  TEST_ASSERT_EQUAL_STRING("G+C", p);
    lcdFormatPumpsLabel(2, true, p);  TEST_ASSERT_EQUAL_STRING("R+C", p);

    // Screen 1 pump label G+C and Screen 2 mode/source check
    lcdFormatScreen(0, snap, r0, r1);
    TEST_ASSERT_NOT_NULL(strstr(r1, "ON:G+C"));

    lcdFormatScreen(1, snap, r0, r1);
    TEST_ASSERT_NOT_NULL(strstr(r0, "DAILY AUTO GND"));
    TEST_ASSERT_NOT_NULL(strstr(r1, "GARDEN MAN  ON"));

    // Alert screens exact 16 chars
    strcpy(snap.alertCode, "RECYCLE_LOW");
    TEST_ASSERT_TRUE(lcdFormatAlert(snap, r0, r1));
    TEST_ASSERT_EQUAL_UINT(16, strlen(r0));
    TEST_ASSERT_EQUAL_UINT(16, strlen(r1));
    TEST_ASSERT_NOT_NULL(strstr(r0, "RECYCLE LOW"));

    snap.full[1] = true;
    TEST_ASSERT_TRUE(lcdFormatAlert(snap, r0, r1));
    TEST_ASSERT_EQUAL_UINT(16, strlen(r0));
    TEST_ASSERT_EQUAL_UINT(16, strlen(r1));
    TEST_ASSERT_NOT_NULL(strstr(r0, "RAIN TANK FULL"));
}

void test_sensor_full_latch_and_storage_and_timekeeper(void) {
    // Full latch turns ON at >= 90%, stays ON at 87%, clears below 85%, re-arms once per fill
    bool latched = false;
    latched = computeFullLatch(89.9f, latched); TEST_ASSERT_FALSE(latched);
    latched = computeFullLatch(90.0f, latched); TEST_ASSERT_TRUE(latched);
    latched = computeFullLatch(87.0f, latched); TEST_ASSERT_TRUE(latched);
    latched = computeFullLatch(84.9f, latched); TEST_ASSERT_FALSE(latched);

    // Median-3 ultrasonic & Avg-10 soil rail rejection
    float us[3] = {10.0f, 35.0f, 12.0f};
    TEST_ASSERT_FLOAT_WITHIN(0.01f, 12.0f, filterUltrasonicMedian3(us, 3));
    int soilArr[10] = {2000, 2000, 0, 4095, 2000, 2000, 2000, 2000, 2000, 2000};
    TEST_ASSERT_EQUAL_INT(2000, filterSoilAverage10(soilArr, 10));

    // Calibration persistence via controlSubmit + controlApplyQueued (channels OFF)
    submitAndApply(Cmd{CMD_CAL_TANK, 0, 1, 30.0f, 4.0f, 0, 0, ""});
    TankCal loadedCal[3];
    SoilCal loadedSoil;
    storageLoadCalibration(loadedCal, loadedSoil);
    TEST_ASSERT_FLOAT_WITHIN(0.01f, 30.0f, loadedCal[1].emptyCm);
    TEST_ASSERT_FLOAT_WITHIN(0.01f, 4.0f, loadedCal[1].fullCm);
    TEST_ASSERT_TRUE(loadedCal[1].calibrated);

    // BUSY_CAL rejection when a channel is active
    submitAndApply(Cmd{CMD_DAILY, CH_AUTO, 0, 0, 0, 0, 0, ""});
    submitAndApply(Cmd{CMD_CAL_TANK, 0, 1, 25.0f, 3.0f, 0, 0, ""}, false, "BUSY_CAL");

    // Timekeeper rollover check
    timekeeperSet(1742083195UL, 0); // 5 seconds before midnight UTC
    TEST_ASSERT_TRUE(timeSynced());
    TEST_ASSERT_FALSE(timekeeperCheckMidnightRollover());
    timekeeperSetMockMillis((uint32_t)(g_simTimeMs + 6000UL));
    TEST_ASSERT_TRUE(timekeeperCheckMidnightRollover());
}

int main(void) {
    UNITY_BEGIN();
    RUN_TEST(test_contract_thresholds_match_spec);
    RUN_TEST(test_contract_api_build_state_json);
    RUN_TEST(test_contract_api_build_event_ack_usage_info);
    RUN_TEST(test_contract_api_defensive_parsers);
    RUN_TEST(test_l19_boot_state_relays_off);
    RUN_TEST(test_l1_daily_and_garden_parallel_staggered);
    RUN_TEST(test_l2_garden_stops_at_wet_daily_stays_on);
    RUN_TEST(test_l3_to_l5_daily_auto_hysteresis);
    RUN_TEST(test_l6_l7_channel_independence);
    RUN_TEST(test_l8_daily_manual_break_before_make_300ms);
    RUN_TEST(test_l9_daily_manual_recycle_rejected);
    RUN_TEST(test_l10_daily_manual_low_stops_no_swap);
    RUN_TEST(test_l11_garden_auto_recycle_low_daily_unaffected);
    RUN_TEST(test_l12_l13_garden_timeout_and_wet_unlock);
    RUN_TEST(test_l14_l15_estop_latch_and_release);
    RUN_TEST(test_l16_l17_heartbeat_loss_auto_vs_manual);
    RUN_TEST(test_l20_soil_fault_debounce_daily_unaffected);
    RUN_TEST(test_l23_lcd_formatting_exact_16_chars);
    RUN_TEST(test_sensor_full_latch_and_storage_and_timekeeper);
    return UNITY_END();
}
