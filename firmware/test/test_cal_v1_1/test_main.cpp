#include <unity.h>
#include <ArduinoJson.h>
#include <string.h>
#include <math.h>

#include "config.h"
#include "cal.h"
#include "sensors.h"
#include "events.h"
#include "control.h"
#include "relays.h"
#include "storage.h"
#include "timekeeper.h"
#include "api.h"

static unsigned long g_simTimeMs = 1000;

static void advanceSimMs(unsigned long deltaMs) {
    g_simTimeMs += deltaMs;
    controlSetTimeMs(g_simTimeMs);
    timekeeperSetMockMillis((uint32_t)g_simTimeMs);
}

static void settleSensors(int cycles = 20) {
    for (int i = 0; i < cycles; i++) {
        advanceSimMs(ULTRASONIC_READ_GAP_MS);
        sensorsTick();
    }
}

void setUp(void) {
    g_simTimeMs = 1000;
    timekeeperSetMockMillis((uint32_t)g_simTimeMs);
    controlSetTimeMs(g_simTimeMs);
    UsageCounters zeroUsage = {0, 0, 0, 0};
    storageSaveUsage(zeroUsage);
    controlInit();
    controlSetTimeMs(g_simTimeMs);
    timekeeperSetMockMillis((uint32_t)g_simTimeMs);
    feedHeartbeat();
}

void tearDown(void) {
    controlUseRealTime();
}

void test_boot_uncalibrated_never_falls_back_to_20_2(void) {
    // At fresh boot with nothing in NVS, all tanks are UNCAL and unusable
    for (int t = 0; t < 3; t++) {
        TEST_ASSERT_FALSE(calIsTankOk(t));
        TEST_ASSERT_EQUAL_STRING("UNCAL", getTankStatusStr(t));
        TEST_ASSERT_FLOAT_WITHIN(0.01f, -1.0f, getTankLevel(t));
        TEST_ASSERT_EQUAL_INT(-1, getTankDisplayLevel(t));
        TEST_ASSERT_FALSE(isTankUsable(t));
    }

    // State JSON reports null/fault display level (-1) and ok=false
    Snapshot snap = controlSnapshot();
    JsonDocument doc;
    apiBuildStateJson(snap, doc);
    TEST_ASSERT_EQUAL_INT(-1, doc["g"].as<int>());
    TEST_ASSERT_EQUAL_STRING("UNCAL", doc["gs"].as<const char*>());
    TEST_ASSERT_FALSE(doc["cal"]["ok"][0].as<bool>());
}

void test_cal_median_and_spread80_math(void) {
    // Odd count median & middle 80% spread check
    float arr[21];
    for (int i = 0; i < 21; i++) arr[i] = 15.0f;
    // Put extreme outliers at edges (outer 10% each side = index 0, 1, 19, 20)
    arr[0] = 10.0f;
    arr[1] = 10.5f;
    arr[19] = 20.0f;
    arr[20] = 25.0f;
    // Inner 80% has min=15.0, max=15.0 -> spread should be ~0.0, median=15.0
    TEST_ASSERT_FLOAT_WITHIN(0.01f, 15.0f, calComputeMedian(arr, 21));
    TEST_ASSERT_FLOAT_WITHIN(0.05f, 0.0f, calComputeSpread80(arr, 21));

    // Sorted array with inner 80% spanning 14.6 to 15.4 -> spread 0.8 cm > 0.6 cm
    arr[2] = 14.6f;
    arr[3] = 14.7f;
    arr[17] = 15.3f;
    arr[18] = 15.4f;
    float spread = calComputeSpread80(arr, 21);
    TEST_ASSERT_TRUE(spread > 0.6f);
}

void test_cal_tare_setHeight_and_validation_errors(void) {
    // 1. Reject bad mask
    CalOpResult badMask = calTare(0);
    TEST_ASSERT_FALSE(badMask.ok);
    TEST_ASSERT_EQUAL_STRING("BAD_MASK", badMask.err);

    // 2. Reject out of range (< 2.5 cm) and NO_ECHO (< 0 cm)
    sensorsInjectTankDistance(TANK_GROUND, 1.8f);
    CalOpResult oor = calTare(1);
    TEST_ASSERT_FALSE(oor.ok);
    TEST_ASSERT_EQUAL_STRING("OUT_OF_RANGE", oor.err);

    sensorsInjectTankDistance(TANK_GROUND, -1.0f);
    CalOpResult noEcho = calTare(1);
    TEST_ASSERT_FALSE(noEcho.ok);
    TEST_ASSERT_EQUAL_STRING("NO_ECHO", noEcho.err);

    // 3. Reject setHeight before tare (NOT_TARED)
    CalOpResult notTared = calSetHeight(TANK_GROUND, 12.0f);
    TEST_ASSERT_FALSE(notTared.ok);
    TEST_ASSERT_EQUAL_STRING("NOT_TARED", notTared.err);

    // 4. Valid tare on Ground (18.5 cm) ONLY (selective mask = 1)
    sensorsInjectTankDistance(TANK_GROUND, 18.5f);
    CalOpResult tareOk = calTare(1);
    TEST_ASSERT_TRUE(tareOk.ok);
    TEST_ASSERT_EQUAL_INT(1, tareOk.count);
    TEST_ASSERT_EQUAL_INT(0, tareOk.res[0].tank);
    TEST_ASSERT_FLOAT_WITHIN(0.05f, 18.5f, tareOk.res[0].emptyCm);

    // Other tanks remain untouched / uncalibrated!
    TEST_ASSERT_FALSE(calIsTankOk(TANK_RAIN));
    TEST_ASSERT_FALSE(calIsTankOk(TANK_RECYCLE));

    // 5. Reject height < 3.0 cm -> HEIGHT_TOO_SMALL
    CalOpResult smallH = calSetHeight(TANK_GROUND, 2.5f);
    TEST_ASSERT_FALSE(smallH.ok);
    TEST_ASSERT_EQUAL_STRING("HEIGHT_TOO_SMALL", smallH.err);

    // 6. Reject height leaving full < 2.5 cm -> FULL_TOO_CLOSE
    CalOpResult tooClose = calSetHeight(TANK_GROUND, 17.0f); // 18.5 - 17.0 = 1.5 < 2.5
    TEST_ASSERT_FALSE(tooClose.ok);
    TEST_ASSERT_EQUAL_STRING("FULL_TOO_CLOSE", tooClose.err);

    // 7. Valid setHeight = 15.0 cm -> fullCm = 3.5 cm, ok = true
    CalOpResult hOk = calSetHeight(TANK_GROUND, 15.0f);
    TEST_ASSERT_TRUE(hOk.ok);
    TEST_ASSERT_TRUE(calIsTankOk(TANK_GROUND));
    TankCalData cal = calGetTank(TANK_GROUND);
    TEST_ASSERT_FLOAT_WITHIN(0.01f, 3.5f, cal.fullCm);
    TEST_ASSERT_FLOAT_WITHIN(0.01f, 15.0f, cal.heightCm);
}

void test_zero_snap_display_vs_raw_float_for_events(void) {
    // Calibrate Ground: empty = 20.0 cm, full = 10.0 cm (height = 10.0 cm)
    CalOpResult res = calSet(TANK_GROUND, 20.0f, 10.0f);
    TEST_ASSERT_TRUE(res.ok);

    // Water at 2.5% -> raw height 0.25 cm -> dist = 19.75 cm
    sensorsInjectTankDistance(TANK_GROUND, 19.75f);
    settleSensors();
    float raw = getTankFloatLevel(TANK_GROUND);
    int disp = getTankDisplayLevel(TANK_GROUND);
    TEST_ASSERT_FLOAT_WITHIN(0.5f, 2.5f, raw);
    TEST_ASSERT_EQUAL_INT(0, disp); // <= 3% snaps display to 0

    // Water at 97.5% -> dist = 10.25 cm (run 60 ticks so 3 tanks converge past spike guard + EMA)
    sensorsInjectTankDistance(TANK_GROUND, 10.25f);
    settleSensors(60);
    raw = getTankFloatLevel(TANK_GROUND);
    disp = getTankDisplayLevel(TANK_GROUND);
    TEST_ASSERT_FLOAT_WITHIN(0.5f, 97.5f, raw);
    TEST_ASSERT_EQUAL_INT(100, disp); // >= 97% snaps display to 100
}

void test_events_boot_counter_and_reboot_recovery_copy(void) {
    eventsEmit("TANK_FULL", 0, -1, 92, "");
    eventsEmit("TANK_LOW", 1, -1, 9, "");

    uint32_t currentBoot = eventsGetBoot();
    TEST_ASSERT_TRUE(currentBoot >= 1);
    TEST_ASSERT_EQUAL_UINT32(2, eventsGetLastId());

    EventRecord out[30];
    // Same boot asking since id=1 returns only id=2
    size_t nSame = eventsCopySince(1, currentBoot, out);
    TEST_ASSERT_EQUAL_UINT(1, nSame);
    TEST_ASSERT_EQUAL_UINT32(2, out[0].id);

    // Mismatched clientBoot (e.g. after reboot!) returns ALL events even if since=99
    size_t nReboot = eventsCopySince(99, currentBoot + 5, out);
    TEST_ASSERT_EQUAL_UINT(2, nReboot);
    TEST_ASSERT_EQUAL_UINT32(1, out[0].id);
    TEST_ASSERT_EQUAL_UINT32(2, out[1].id);
}

void test_busy_cal_rejected_while_pump_running(void) {
    for (int t = 0; t < 3; t++) {
        calSet(t, 20.0f, 3.0f);
        sensorsInjectTankDistance(t, 8.0f);
    }
    sensorsInjectSoilRaw(2500);
    settleSensors();

    char err[24] = "";
    Cmd dailyAuto = {CMD_DAILY, CH_AUTO, 0, 0, 0, 0, 0, ""};
    TEST_ASSERT_TRUE(controlSubmit(dailyAuto, err));
    controlApplyQueued();
    advanceSimMs(500);
    controlTick();
    TEST_ASSERT_TRUE(getActiveDaily() >= 0 || isGardenPumpActive());

    // Tare must be rejected with BUSY_CAL while pump is active
    CalOpResult busy = calTare(1);
    TEST_ASSERT_FALSE(busy.ok);
    TEST_ASSERT_EQUAL_STRING("BUSY_CAL", busy.err);

    // Stop pump -> tare allowed
    Cmd dailyOff = {CMD_DAILY, CH_OFF, 0, 0, 0, 0, 0, ""};
    TEST_ASSERT_TRUE(controlSubmit(dailyOff, err));
    controlApplyQueued();
    advanceSimMs(500);
    controlTick();
    TEST_ASSERT_FALSE(getActiveDaily() >= 0 || isGardenPumpActive());

    CalOpResult ok = calTare(1);
    TEST_ASSERT_TRUE(ok.ok);
}

void test_daily_switch_auto_only_and_manual_no_event(void) {
    // Calibrate Ground & Rain (empty=20, full=10 -> height=10)
    calSet(TANK_GROUND, 20.0f, 10.0f);
    calSet(TANK_RAIN, 20.0f, 10.0f);
    calSet(TANK_RECYCLE, 20.0f, 10.0f);

    // Both start at 50% (dist=15.0)
    sensorsInjectTankDistance(TANK_GROUND, 15.0f);
    sensorsInjectTankDistance(TANK_RAIN, 15.0f);
    sensorsInjectTankDistance(TANK_RECYCLE, 15.0f);
    sensorsInjectSoilRaw(2500);
    settleSensors();

    char err[24] = "";
    Cmd dailyAuto = {CMD_DAILY, CH_AUTO, 0, 0, 0, 0, 0, ""};
    TEST_ASSERT_TRUE(controlSubmit(dailyAuto, err));
    controlApplyQueued();
    advanceSimMs(500);
    controlTick();
    TEST_ASSERT_EQUAL_INT(TANK_GROUND, getActiveDaily());

    uint32_t evtBefore = eventsGetLastId();

    // Ground drops to 5% (dist=19.5 cm) -> settles and triggers DAILY_SWITCH Ground -> Rain (LOW)
    sensorsInjectTankDistance(TANK_GROUND, 19.5f);
    settleSensors(24);
    advanceSimMs(400);
    controlTick();
    advanceSimMs(400);
    controlTick();

    TEST_ASSERT_EQUAL_INT(TANK_RAIN, getActiveDaily());

    EventRecord evts[30];
    size_t n = eventsCopySince(evtBefore, eventsGetBoot(), evts);
    bool foundSwitch = false;
    for (size_t i = 0; i < n; i++) {
        if (strcmp(evts[i].code, "DAILY_SWITCH") == 0) {
            foundSwitch = true;
            TEST_ASSERT_EQUAL_INT(TANK_GROUND, evts[i].tank);
            TEST_ASSERT_EQUAL_INT(TANK_RAIN, evts[i].to);
            TEST_ASSERT_EQUAL_STRING("LOW", evts[i].r);
        }
    }
    TEST_ASSERT_TRUE(foundSwitch);

    // Manual change by user must NOT emit DAILY_SWITCH
    sensorsInjectTankDistance(TANK_GROUND, 15.0f); // 50%
    settleSensors(24);
    advanceSimMs(500);
    controlTick();

    uint32_t beforeManual = eventsGetLastId();
    Cmd dailyMan = {CMD_DAILY, CH_MANUAL, 0, 0, 0, 0, 0, ""};
    TEST_ASSERT_TRUE(controlSubmit(dailyMan, err));
    controlApplyQueued();
    Cmd pickRain = {CMD_DAILYTANK, 2, 0, 0, 0, 0, 0, ""};
    TEST_ASSERT_TRUE(controlSubmit(pickRain, err));
    controlApplyQueued();
    advanceSimMs(500);
    controlTick();

    size_t nMan = eventsCopySince(beforeManual, eventsGetBoot(), evts);
    for (size_t i = 0; i < nMan; i++) {
        TEST_ASSERT_TRUE(strcmp(evts[i].code, "DAILY_SWITCH") != 0);
    }
}

void test_uncal_tank_with_valid_echo_no_sensor_fault_and_sim_expiry(void) {
    setSoilCalibration(3000, 1500, true);
    sensorsInjectTankDistance(0, 12.64f);
    sensorsInjectTankDistance(1, 11.34f);
    sensorsInjectTankDistance(2, 12.40f);
    sensorsInjectSoilRaw(2200);
    settleSensors(9);
    controlTick();

    for (int i = 0; i < 13; i++) {
        advanceSimMs(1000);
        sensorsTick();
        controlTick();
        feedHeartbeat();
    }

    TEST_ASSERT_EQUAL_STRING("UNCAL", getTankStatusStr(0));
    TEST_ASSERT_EQUAL_STRING("UNCAL", getTankStatusStr(1));
    TEST_ASSERT_EQUAL_STRING("UNCAL", getTankStatusStr(2));
    TEST_ASSERT_FLOAT_WITHIN(0.1f, 12.64f, getRawDistanceCm(0));
    TEST_ASSERT_EQUAL_INT(-1, getTankDisplayLevel(0));

    size_t n = 0;
    Event* evts = eventsSince(0, n);
    for (size_t i = 0; i < n; i++) {
        TEST_ASSERT_TRUE(strcmp(evts[i].code, "SENSOR_FAULT") != 0);
    }

    // Verify timed simulation injection reaches >=90% and expires after 60 s
    setTankCalibration(0, 20.0f, 10.0f, true);
    sensorsSimTankDistance(0, 10.9f, 60000UL);
    settleSensors(9);
    TEST_ASSERT_TRUE(getTankDisplayLevel(0) >= 90);
    TEST_ASSERT_TRUE(isTankFull(0));

    advanceSimMs(61000UL);
    settleSensors(6);
    TEST_ASSERT_TRUE(getRawDistanceCm(0) < 0.0f);
    TEST_ASSERT_EQUAL_INT(-1, getTankDisplayLevel(0));
}

int main(int argc, char** argv) {
    UNITY_BEGIN();
    RUN_TEST(test_boot_uncalibrated_never_falls_back_to_20_2);
    RUN_TEST(test_cal_median_and_spread80_math);
    RUN_TEST(test_cal_tare_setHeight_and_validation_errors);
    RUN_TEST(test_zero_snap_display_vs_raw_float_for_events);
    RUN_TEST(test_events_boot_counter_and_reboot_recovery_copy);
    RUN_TEST(test_busy_cal_rejected_while_pump_running);
    RUN_TEST(test_daily_switch_auto_only_and_manual_no_event);
    RUN_TEST(test_uncal_tank_with_valid_echo_no_sensor_fault_and_sim_expiry);
    return UNITY_END();
}
