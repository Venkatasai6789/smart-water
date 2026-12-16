#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>
#include <assert.h>

#include "config.h"
#include "sensors.h"
#include "relays.h"
#include "storage.h"
#include "control.h"
#include "lcd_ui.h"

// ----------------------------------------------------------------------------
// Stubs for Agent B's timekeeper symbols (linked on ESP32 via timekeeper.cpp)
// ----------------------------------------------------------------------------
static uint32_t stubEpoch = 1764000000UL;
static bool stubSynced = false;
static int16_t stubTzMin = 0;

void timekeeperInit() {
    stubEpoch = 1764000000UL;
    stubSynced = false;
    stubTzMin = 0;
}

uint32_t timeNowEpoch() {
    return stubEpoch;
}

bool timeSynced() {
    return stubSynced;
}

int16_t timeGetTzMin() {
    return stubTzMin;
}

// ----------------------------------------------------------------------------
// Minimal test harness
// ----------------------------------------------------------------------------
static int g_testsRun = 0;
static int g_testsPassed = 0;

#define RUN_TEST(fn) do { \
    g_testsRun++; \
    printf("RUN  %s...\n", #fn); \
    fn(); \
    g_testsPassed++; \
    printf("PASS %s\n", #fn); \
} while (0)

#define ASSERT_TRUE(cond) do { \
    if (!(cond)) { \
        fprintf(stderr, "FAIL %s:%d: %s\n", __FILE__, __LINE__, #cond); \
        exit(1); \
    } \
} while (0)

#define ASSERT_FALSE(cond) ASSERT_TRUE(!(cond))
#define ASSERT_EQ(a, b) do { \
    if ((a) != (b)) { \
        fprintf(stderr, "FAIL %s:%d: %lld != %lld\n", __FILE__, __LINE__, (long long)(a), (long long)(b)); \
        exit(1); \
    } \
} while (0)

#define ASSERT_NEAR(a, b, eps) do { \
    if (fabs((double)(a) - (double)(b)) > (eps)) { \
        fprintf(stderr, "FAIL %s:%d: %f != %f\n", __FILE__, __LINE__, (double)(a), (double)(b)); \
        exit(1); \
    } \
} while (0)

#define ASSERT_STREQ(a, b) do { \
    if (strcmp((a), (b)) != 0) { \
        fprintf(stderr, "FAIL %s:%d: \"%s\" != \"%s\"\n", __FILE__, __LINE__, (a), (b)); \
        exit(1); \
    } \
} while (0)

// Helper: feed sensor ticks to converge tank & soil levels in integration tests
static void feedSensors(float d0, float d1, float d2, int soilAdc, unsigned long& tMs, int rounds = 6) {
    sensorsInjectTankDistance(TANK_GROUND, d0);
    sensorsInjectTankDistance(TANK_RAIN, d1);
    sensorsInjectTankDistance(TANK_RECYCLE, d2);
    sensorsInjectSoilRaw(soilAdc);
    for (int i = 0; i < rounds * 3; i++) {
        tMs += 500;
        controlSetTimeMs(tMs);
        controlTick();
    }
}

// ----------------------------------------------------------------------------
// 1. Sensor filtering and calibration math
// ----------------------------------------------------------------------------
static void test_ultrasonic_median_and_percent() {
    float s1[3] = {10.0f, 15.0f, 12.0f};
    ASSERT_NEAR(filterUltrasonicMedian3(s1, 3), 12.0f, 0.01);

    // 1 outlier > 35 cm, 2 valid -> average of 2
    float s2[3] = {10.0f, 40.0f, 12.0f};
    ASSERT_NEAR(filterUltrasonicMedian3(s2, 3), 11.0f, 0.01);

    // 1 outlier < 1 cm, 2 valid -> average of 2
    float s3[3] = {0.5f, 14.0f, 16.0f};
    ASSERT_NEAR(filterUltrasonicMedian3(s3, 3), 15.0f, 0.01);

    // Only 1 valid -> fault (-1)
    float s4[3] = {0.5f, 36.0f, 12.0f};
    ASSERT_NEAR(filterUltrasonicMedian3(s4, 3), -1.0f, 0.01);

    // Only 2 samples populated in array (index 2 ignored)
    float s5[3] = {10.0f, 14.0f, 20.0f};
    ASSERT_NEAR(filterUltrasonicMedian3(s5, 2), 12.0f, 0.01);

    // Tank percent math (empty=20, full=2)
    ASSERT_NEAR(calculateTankPercent(20.0f, 20.0f, 2.0f), 0.0f, 0.01);
    ASSERT_NEAR(calculateTankPercent(2.0f, 20.0f, 2.0f), 100.0f, 0.01);
    ASSERT_NEAR(calculateTankPercent(11.0f, 20.0f, 2.0f), 50.0f, 0.01);
    // Clamping
    ASSERT_NEAR(calculateTankPercent(22.0f, 20.0f, 2.0f), 0.0f, 0.01);
    ASSERT_NEAR(calculateTankPercent(1.5f, 20.0f, 2.0f), 100.0f, 0.01);
    // Invalid span (< 5 cm)
    ASSERT_NEAR(calculateTankPercent(5.0f, 6.0f, 2.0f), -1.0f, 0.01);
}

static void test_soil_filter_and_percent() {
    int samples[10] = {20, 4075, 2250, 2250, 2250, 2250, 2250, 2250, 2250, 2250};
    ASSERT_EQ(filterSoilAverage10(samples, 10), 2250);

    // Fewer than 3 valid -> -1
    int badSamples[10] = {10, 15, 4080, 4095, 2200, 2300, 0, 4090, 5, 4075};
    ASSERT_EQ(filterSoilAverage10(badSamples, 10), -1);

    // Percent (dry=3000, wet=1500)
    ASSERT_EQ(calculateSoilPercent(3000, 3000, 1500), 0);
    ASSERT_EQ(calculateSoilPercent(1500, 3000, 1500), 100);
    ASSERT_EQ(calculateSoilPercent(2250, 3000, 1500), 50);
    ASSERT_EQ(calculateSoilPercent(3500, 3000, 1500), 0);
    ASSERT_EQ(calculateSoilPercent(1000, 3000, 1500), 100);
}

// ----------------------------------------------------------------------------
// 2. Tank status hysteresis & full latch
// ----------------------------------------------------------------------------
static void test_tank_usability_and_full_latch() {
    bool needInit = true;

    // Uncalibrated is never usable
    ASSERT_FALSE(computeTankUsability(80.0f, false, needInit, false));
    ASSERT_TRUE(needInit);

    // First valid reading >= 10% -> usable
    ASSERT_TRUE(computeTankUsability(12.0f, true, needInit, false));
    ASSERT_FALSE(needInit);

    // Drops below 10% -> unusable
    bool usable = computeTankUsability(9.5f, true, needInit, true);
    ASSERT_FALSE(usable);

    // Rises to 15% -> stays unusable (hysteresis)
    usable = computeTankUsability(15.0f, true, needInit, usable);
    ASSERT_FALSE(usable);

    // Rises to 20% -> usable again
    usable = computeTankUsability(20.0f, true, needInit, usable);
    ASSERT_TRUE(usable);

    // Fault resets needInit
    usable = computeTankUsability(-1.0f, true, needInit, usable);
    ASSERT_FALSE(usable);
    ASSERT_TRUE(needInit);

    // Full latch 90 / 85
    bool full = false;
    full = computeFullLatch(89.0f, full);
    ASSERT_FALSE(full);
    full = computeFullLatch(90.0f, full);
    ASSERT_TRUE(full);
    full = computeFullLatch(86.0f, full);
    ASSERT_TRUE(full);
    full = computeFullLatch(84.9f, full);
    ASSERT_FALSE(full);
}

// ----------------------------------------------------------------------------
// 3. Pure Logic v2 decision tests (Daily & Garden)
// ----------------------------------------------------------------------------
static void test_pure_daily_decisions() {
    bool usable[3] = {true, true, true};
    float level[3] = {80.0f, 100.0f, 50.0f};
    const char* alert = nullptr;
    const char* code = nullptr;

    // Auto: Ground first even when Rain is fuller
    ASSERT_EQ(evalDailyDesired(false, CH_AUTO, 0, usable, level, &alert, &code), TANK_GROUND);

    // Auto: Ground unusable -> Rain
    usable[TANK_GROUND] = false;
    level[TANK_GROUND] = 8.0f;
    ASSERT_EQ(evalDailyDesired(false, CH_AUTO, 0, usable, level, &alert, &code), TANK_RAIN);

    // Auto: Both unusable -> -1 + DAILY_LOW
    usable[TANK_RAIN] = false;
    level[TANK_RAIN] = 5.0f;
    ASSERT_EQ(evalDailyDesired(false, CH_AUTO, 0, usable, level, &alert, &code), -1);
    ASSERT_STREQ(code, "DAILY_LOW");

    // Auto: Both sensor fault -> -1 + SENSOR_FAULT
    level[TANK_GROUND] = -1.0f;
    level[TANK_RAIN] = -1.0f;
    ASSERT_EQ(evalDailyDesired(false, CH_AUTO, 0, usable, level, &alert, &code), -1);
    ASSERT_STREQ(code, "SENSOR_FAULT");

    // Manual: Ground selected but low -> -1, NO silent swap to Rain!
    usable[TANK_GROUND] = false;
    usable[TANK_RAIN] = true;
    level[TANK_GROUND] = 5.0f;
    level[TANK_RAIN] = 80.0f;
    ASSERT_EQ(evalDailyDesired(false, CH_MANUAL, 1, usable, level, &alert, &code), -1);
    ASSERT_STREQ(code, "TANK_LOW");

    // Manual: Rain selected and usable -> Rain
    ASSERT_EQ(evalDailyDesired(false, CH_MANUAL, 2, usable, level, &alert, &code), TANK_RAIN);

    // E-stop overrides
    ASSERT_EQ(evalDailyDesired(true, CH_AUTO, 0, usable, level, &alert, &code), -1);
}

static void test_pure_garden_decisions() {
    GardenEvalState st = {false, false, 0, 0};
    bool manualOn = false;
    bool timedOut = false;
    const char* alert = nullptr;
    const char* code = nullptr;

    // Auto: soil 40% (between 35 and 55) -> no demand
    ASSERT_FALSE(evalGardenDesired(false, CH_AUTO, false, true, 40, 1000, st, manualOn, timedOut, &alert, &code));

    // Auto: soil <= 35% -> starts
    ASSERT_TRUE(evalGardenDesired(false, CH_AUTO, false, true, 35, 2000, st, manualOn, timedOut, &alert, &code));

    // Auto: soil 45% -> stays running (hysteresis up to 55%)
    ASSERT_TRUE(evalGardenDesired(false, CH_AUTO, false, true, 45, 3000, st, manualOn, timedOut, &alert, &code));

    // Auto: Recycle unusable while demanding -> false + RECYCLE_LOW
    ASSERT_FALSE(evalGardenDesired(false, CH_AUTO, false, false, 45, 4000, st, manualOn, timedOut, &alert, &code));
    ASSERT_STREQ(code, "RECYCLE_LOW");

    // Auto: Recycle back, soil reaches 55% -> stops
    ASSERT_FALSE(evalGardenDesired(false, CH_AUTO, false, true, 55, 5000, st, manualOn, timedOut, &alert, &code));

    // Auto: soil fault -> stops + SENSOR_FAULT
    ASSERT_FALSE(evalGardenDesired(false, CH_AUTO, false, true, -1, 6000, st, manualOn, timedOut, &alert, &code));
    ASSERT_STREQ(code, "SENSOR_FAULT");

    // Manual: runs regardless of wet soil (80%)
    st = {false, false, 0, 0};
    manualOn = true;
    ASSERT_TRUE(evalGardenDesired(false, CH_MANUAL, manualOn, true, 80, 10000, st, manualOn, timedOut, &alert, &code));
    ASSERT_FALSE(timedOut);

    // Manual: 600 s max run -> timeout + locked
    ASSERT_FALSE(evalGardenDesired(false, CH_MANUAL, manualOn, true, 80, 10000 + MAX_GARDEN_RUN_SEC * 1000UL, st, manualOn, timedOut, &alert, &code));
    ASSERT_TRUE(timedOut);
    ASSERT_TRUE(st.locked);
    ASSERT_FALSE(manualOn);
    ASSERT_STREQ(code, "GARDEN_TIMEOUT");

    // Cooldown unlock after 1800 s
    ASSERT_FALSE(evalGardenDesired(false, CH_AUTO, false, true, 30, 10000 + MAX_GARDEN_RUN_SEC * 1000UL + 100000UL, st, manualOn, timedOut, &alert, &code));
    ASSERT_TRUE(st.locked);
    ASSERT_TRUE(evalGardenDesired(false, CH_AUTO, false, true, 30, 10000 + MAX_GARDEN_RUN_SEC * 1000UL + GARDEN_COOLDOWN_SEC * 1000UL, st, manualOn, timedOut, &alert, &code));
    ASSERT_FALSE(st.locked);
}

// ----------------------------------------------------------------------------
// 4. Integration tests: parallel channels, relay gap/stagger, commands, safety
// ----------------------------------------------------------------------------
static void test_parallel_and_relay_timing() {
    storageResetMock();
    unsigned long t = 1000;
    controlSetTimeMs(t);
    controlInit();

    // Ground 80% (~5.6 cm), Rain 100% (2.0 cm), Recycle 50% (11.0 cm), soil dry (2700 -> ~20%)
    feedSensors(5.6f, 2.0f, 11.0f, 2700, t, 4);

    char err[24];
    ASSERT_TRUE(controlSubmit({CMD_DAILY, CH_AUTO, 0, 0, 0, 0, 0, ""}, err));
    ASSERT_TRUE(controlSubmit({CMD_GARDEN, CH_AUTO, 0, 0, 0, 0, 0, ""}, err));
    controlApplyQueued();

    // Tick 1: Ground turns ON immediately, Garden waits 500 ms stagger
    t += 500;
    controlSetTimeMs(t);
    controlTick();
    ASSERT_EQ(getActiveDaily(), TANK_GROUND);
    ASSERT_FALSE(isGardenPumpActive());

    // Tick 2 (+500 ms): Ground stays ON, Recycle now turns ON (both running together!)
    t += 500;
    controlSetTimeMs(t);
    controlTick();
    ASSERT_EQ(getActiveDaily(), TANK_GROUND);
    ASSERT_TRUE(isGardenPumpActive());

    // Switch Daily to MANUAL Ground -> Rain: 300 ms break-before-make, Garden untouched!
    ASSERT_TRUE(controlSubmit({CMD_DAILY, CH_MANUAL, 0, 0, 0, 0, 0, ""}, err));
    controlApplyQueued();
    ASSERT_TRUE(controlSubmit({CMD_DAILYTANK, 1, 0, 0, 0, 0, 0, ""}, err));
    controlApplyQueued();
    t += 500;
    controlSetTimeMs(t);
    controlTick();
    ASSERT_EQ(getActiveDaily(), TANK_GROUND);
    ASSERT_TRUE(isGardenPumpActive());

    // Now request Rain
    ASSERT_TRUE(controlSubmit({CMD_DAILYTANK, 2, 0, 0, 0, 0, 0, ""}, err));
    controlApplyQueued();
    t += 100; // < 300 ms: Ground turns OFF, Rain NOT ON yet
    controlSetTimeMs(t);
    controlTick();
    ASSERT_EQ(getActiveDaily(), -1);
    ASSERT_TRUE(isGardenPumpActive()); // Garden unaffected!

    t += 300; // >= 300 ms: Rain turns ON
    controlSetTimeMs(t);
    controlTick();
    ASSERT_EQ(getActiveDaily(), TANK_RAIN);
    ASSERT_TRUE(isGardenPumpActive());
}

static void test_command_errors_estop_and_heartbeat() {
    storageResetMock();
    unsigned long t = 1000;
    controlSetTimeMs(t);
    controlInit();
    feedSensors(5.6f, 5.6f, 11.0f, 2700, t, 4);

    char err[24];

    // Daily not manual
    ASSERT_FALSE(controlSubmit({CMD_DAILYTANK, 1, 0, 0, 0, 0, 0, ""}, err));
    ASSERT_STREQ(err, "DAILY_NOT_MANUAL");

    // Garden not manual
    ASSERT_FALSE(controlSubmit({CMD_GARDENPUMP, 1, 0, 0, 0, 0, 0, ""}, err));
    ASSERT_STREQ(err, "GARDEN_NOT_MANUAL");

    // Recycle in daily manual -> RECYCLE_GARDEN_ONLY
    ASSERT_TRUE(controlSubmit({CMD_DAILY, CH_MANUAL, 0, 0, 0, 0, 0, ""}, err));
    controlApplyQueued();
    ASSERT_FALSE(controlSubmit({CMD_DAILYTANK, 3, 0, 0, 0, 0, 0, ""}, err));
    ASSERT_STREQ(err, "RECYCLE_GARDEN_ONLY");

    // Start Daily manual Ground and Garden manual Recycle
    ASSERT_TRUE(controlSubmit({CMD_DAILYTANK, 1, 0, 0, 0, 0, 0, ""}, err));
    ASSERT_TRUE(controlSubmit({CMD_GARDEN, CH_MANUAL, 0, 0, 0, 0, 0, ""}, err));
    controlApplyQueued();
    ASSERT_TRUE(controlSubmit({CMD_GARDENPUMP, 1, 0, 0, 0, 0, 0, ""}, err));
    controlApplyQueued();
    t += 500; controlSetTimeMs(t); controlTick();
    t += 500; controlSetTimeMs(t); controlTick();
    ASSERT_EQ(getActiveDaily(), TANK_GROUND);
    ASSERT_TRUE(isGardenPumpActive());

    // E-stop latches both channels OFF
    ASSERT_TRUE(controlSubmit({CMD_ESTOP, 1, 0, 0, 0, 0, 0, ""}, err));
    controlApplyQueued();
    t += 500; controlSetTimeMs(t); controlTick();
    Snapshot snap = controlSnapshot();
    ASSERT_TRUE(snap.estop);
    ASSERT_EQ(snap.dm, CH_OFF);
    ASSERT_EQ(snap.gm, CH_OFF);
    ASSERT_EQ(snap.ds, 0);
    ASSERT_FALSE(snap.gp);

    // Commands rejected while estop active
    ASSERT_FALSE(controlSubmit({CMD_DAILY, CH_AUTO, 0, 0, 0, 0, 0, ""}, err));
    ASSERT_STREQ(err, "ESTOP_ACTIVE");

    // Release E-stop leaves both channels OFF
    ASSERT_TRUE(controlSubmit({CMD_ESTOP, 0, 0, 0, 0, 0, 0, ""}, err));
    controlApplyQueued();
    t += 500; controlSetTimeMs(t); controlTick();
    snap = controlSnapshot();
    ASSERT_FALSE(snap.estop);
    ASSERT_EQ(snap.dm, CH_OFF);
    ASSERT_EQ(snap.gm, CH_OFF);

    // Heartbeat timeout turns OFF MANUAL but keeps AUTO running
    ASSERT_TRUE(controlSubmit({CMD_DAILY, CH_AUTO, 0, 0, 0, 0, 0, ""}, err));
    ASSERT_TRUE(controlSubmit({CMD_GARDEN, CH_MANUAL, 0, 0, 0, 0, 0, ""}, err));
    controlApplyQueued();
    ASSERT_TRUE(controlSubmit({CMD_GARDENPUMP, 1, 0, 0, 0, 0, 0, ""}, err));
    controlApplyQueued();
    t += 500; controlSetTimeMs(t); controlTick();
    t += 500; controlSetTimeMs(t); controlTick();
    ASSERT_EQ(getActiveDaily(), TANK_GROUND);
    ASSERT_TRUE(isGardenPumpActive());

    // Advance 31 s without heartbeat
    t += 31000;
    controlSetTimeMs(t);
    controlTick();
    snap = controlSnapshot();
    ASSERT_EQ(snap.dm, CH_AUTO);
    ASSERT_EQ(snap.ds, 1);         // Daily AUTO still running!
    ASSERT_EQ(snap.gm, CH_OFF);
    ASSERT_FALSE(snap.gp);         // Garden MANUAL stopped!

    // Check LINK_LOST_MANUAL event was recorded
    size_t n = 0;
    Event* evts = eventsSince(0, n);
    bool foundLinkLost = false;
    for (size_t i = 0; i < n; i++) {
        if (strcmp(evts[i].code, "LINK_LOST_MANUAL") == 0) foundLinkLost = true;
    }
    ASSERT_TRUE(foundLinkLost);
}

static void test_events_usage_midnight_and_calibration() {
    storageResetMock();
    unsigned long t = 1000;
    controlSetTimeMs(t);
    controlInit();

    // Sync time to 23:59:58 UTC on day D
    stubSynced = true;
    stubTzMin = 0;
    stubEpoch = 1764028798UL; // 1764028800 is exact midnight

    // Ground 80%, Rain 95% (2.9 cm -> >= 90%), Recycle 50%, soil dry
    feedSensors(5.6f, 2.9f, 11.0f, 2700, t, 4);

    // Check TANK_FULL event fired for Rain (tank 1)
    size_t n = 0;
    Event* evts = eventsSince(0, n);
    bool rainFull = false;
    for (size_t i = 0; i < n; i++) {
        if (strcmp(evts[i].code, "TANK_FULL") == 0 && evts[i].tank == TANK_RAIN) {
            rainFull = true;
        }
    }
    ASSERT_TRUE(rainFull);
    ASSERT_TRUE(controlSnapshot().full[TANK_RAIN]);

    // Run Daily AUTO for 2 seconds via usageTick()
    char err[24];
    ASSERT_TRUE(controlSubmit({CMD_DAILY, CH_AUTO, 0, 0, 0, 0, 0, ""}, err));
    controlApplyQueued();
    t += 500; controlSetTimeMs(t); controlTick();
    ASSERT_EQ(getActiveDaily(), TANK_GROUND);

    stubEpoch = 1764028799UL;
    usageTick();
    ASSERT_EQ(controlSnapshot().useG, 1U);

    // Cross midnight
    stubEpoch = 1764028801UL;
    usageTick();
    ASSERT_EQ(controlSnapshot().useG, 0U); // Reset at local midnight!

    // Calibration blocked while Daily is AUTO -> BUSY_CAL
    Cmd calCmd = {};
    calCmd.type = CMD_CAL_TANK;
    calCmd.tank = 0;
    calCmd.emptyCm = 25.0f;
    calCmd.fullCm = 3.0f;
    ASSERT_FALSE(controlSubmit(calCmd, err));
    ASSERT_STREQ(err, "BUSY_CAL");

    // Turn Daily OFF, calibration still rejects span < 5 cm
    ASSERT_TRUE(controlSubmit({CMD_DAILY, CH_OFF, 0, 0, 0, 0, 0, ""}, err));
    controlApplyQueued();
    t += 500; controlSetTimeMs(t); controlTick();

    calCmd.emptyCm = 6.0f;
    calCmd.fullCm = 3.0f;
    ASSERT_FALSE(controlSubmit(calCmd, err));
    ASSERT_STREQ(err, "BAD_VALUE");

    // Valid calibration succeeds and updates snapshot
    calCmd.emptyCm = 25.0f;
    calCmd.fullCm = 3.0f;
    ASSERT_TRUE(controlSubmit(calCmd, err));
    controlApplyQueued();
    Snapshot snap = controlSnapshot();
    ASSERT_NEAR(snap.emptyCm[0], 25.0f, 0.01);
    ASSERT_NEAR(snap.fullCm[0], 3.0f, 0.01);
    ASSERT_TRUE(snap.calibrated[0]);

    // Uncalibrated tank must report FAULT
    setTankCalibration(TANK_GROUND, 25.0f, 3.0f, false);
    snap = controlSnapshot();
    ASSERT_STREQ(snap.gs, "FAULT");
    ASSERT_NEAR(snap.g, -1.0f, 0.01);
    ASSERT_FALSE(isTankUsable(TANK_GROUND));
}

// ----------------------------------------------------------------------------
// 5. LCD exact 16-char formatting tests
// ----------------------------------------------------------------------------
static void test_lcd_formatting_16_chars() {
    Snapshot snap = {};
    snap.g = 40.0f; snap.r = 44.0f; snap.c = 37.0f;
    strcpy(snap.gs, "OK"); strcpy(snap.rs, "OK"); strcpy(snap.cs, "OK");
    snap.soil = 35; strcpy(snap.soilSt, "DRY"); snap.soilCalibrated = true;
    snap.dm = CH_AUTO; snap.gm = CH_AUTO;
    snap.ds = 1; snap.gp = true;
    snap.clients = 2;
    strcpy(snap.alertCode, "BOTH_ACTIVE");

    char r0[17], r1[17];

    for (uint8_t s = 0; s < LCD_SCREEN_COUNT; s++) {
        lcdFormatScreen(s, snap, r0, r1);
        ASSERT_EQ(strlen(r0), 16U);
        ASSERT_EQ(strlen(r1), 16U);
    }

    // Check Screen 1 content
    lcdFormatScreen(0, snap, r0, r1);
    ASSERT_STREQ(r0, "G: 40% R: 44%   ");
    ASSERT_STREQ(r1, "C: 37% ON:G+C   ");

    // Check Screen 4 content
    lcdFormatScreen(3, snap, r0, r1);
    ASSERT_STREQ(r0, "AP:SmartWater   ");
    ASSERT_STREQ(r1, "CLIENTS:2       ");

    // Check Alert: RAIN TANK FULL
    snap.full[1] = true;
    snap.r = 95.0f;
    ASSERT_TRUE(lcdFormatAlert(snap, r0, r1));
    ASSERT_EQ(strlen(r0), 16U);
    ASSERT_EQ(strlen(r1), 16U);
    ASSERT_STREQ(r0, "RAIN TANK FULL  ");

    // Check Alert: E-STOP
    snap.estop = true;
    ASSERT_TRUE(lcdFormatAlert(snap, r0, r1));
    ASSERT_EQ(strlen(r0), 16U);
    ASSERT_EQ(strlen(r1), 16U);
    ASSERT_STREQ(r0, "!! E-STOP !!    ");

    // Check remaining alert codes all produce exact 16-char rows
    snap.estop = false;
    snap.full[1] = false;
    const char* codes[] = {
        "GARDEN_TIMEOUT", "RECYCLE_LOW", "GARDEN_WAITS",
        "DAILY_NOT_MANUAL", "RECYCLE_GARDEN_ONLY", "DAILY_LOW",
        "TANK_LOW", "SENSOR_FAULT", "LINK_LOST_MANUAL"
    };
    for (size_t i = 0; i < sizeof(codes) / sizeof(codes[0]); i++) {
        strcpy(snap.alertCode, codes[i]);
        ASSERT_TRUE(lcdFormatAlert(snap, r0, r1));
        ASSERT_EQ(strlen(r0), 16U);
        ASSERT_EQ(strlen(r1), 16U);
    }
}

static void test_sensor_fault_debounce_and_ring_buffer() {
    storageResetMock();
    unsigned long t = 1000;
    controlSetTimeMs(t);
    controlInit();

    // Valid readings first
    feedSensors(5.6f, 5.6f, 11.0f, 2200, t, 4);
    ASSERT_EQ(lastEventId(), 0U);

    // Inject fault (> 35 cm) on Ground and rail fault on soil
    sensorsInjectTankDistance(TANK_GROUND, 50.0f);
    sensorsInjectSoilRaw(10); // <= 20 rail

    // Advance 6 s (< 10 s debounce): no SENSOR_FAULT event yet
    for (int i = 0; i < 12; i++) {
        t += 500;
        controlSetTimeMs(t);
        controlTick();
    }
    size_t n = 0;
    Event* evts = eventsSince(0, n);
    for (size_t i = 0; i < n; i++) {
        ASSERT_TRUE(strcmp(evts[i].code, "SENSOR_FAULT") != 0);
    }

    // Advance another 9 s (total 15 s, > 3s median lag + 10s debounce): SENSOR_FAULT fires for tank 0 and soil (3)
    for (int i = 0; i < 18; i++) {
        t += 500;
        controlSetTimeMs(t);
        controlTick();
    }
    evts = eventsSince(0, n);
    bool gotTank0Fault = false, gotSoilFault = false;
    for (size_t i = 0; i < n; i++) {
        if (strcmp(evts[i].code, "SENSOR_FAULT") == 0 && evts[i].tank == 0) gotTank0Fault = true;
        if (strcmp(evts[i].code, "SENSOR_FAULT") == 0 && evts[i].tank == 3) gotSoilFault = true;
    }
    ASSERT_TRUE(gotTank0Fault);
    ASSERT_TRUE(gotSoilFault);

    // Ring buffer capacity 30 wrap-around check
    for (int i = 0; i < 35; i++) {
        addEvent("TEST_EVT", -1, (int16_t)i);
    }
    uint32_t latest = lastEventId();
    evts = eventsSince(0, n);
    ASSERT_EQ(n, 30U);
    ASSERT_EQ(evts[n - 1].id, latest);
    ASSERT_EQ(evts[0].id, latest - 29U);
}

static void test_tank_low_rejection_and_cal_capture() {
    storageResetMock();
    unsigned long t = 1000;
    controlSetTimeMs(t);
    controlInit();

    // Ground low (19.0 cm -> 5.5%), Rain OK (5.6 cm -> 80%), Recycle low (19.0 cm -> 5.5%)
    feedSensors(19.0f, 5.6f, 19.0f, 2200, t, 4);

    char err[24];
    ASSERT_TRUE(controlSubmit({CMD_DAILY, CH_MANUAL, 0, 0, 0, 0, 0, ""}, err));
    controlApplyQueued();
    ASSERT_FALSE(controlSubmit({CMD_DAILYTANK, 1, 0, 0, 0, 0, 0, ""}, err));
    ASSERT_STREQ(err, "TANK_LOW");

    ASSERT_TRUE(controlSubmit({CMD_GARDEN, CH_MANUAL, 0, 0, 0, 0, 0, ""}, err));
    controlApplyQueued();
    ASSERT_FALSE(controlSubmit({CMD_GARDENPUMP, 1, 0, 0, 0, 0, 0, ""}, err));
    ASSERT_STREQ(err, "TANK_LOW");

    // Turn both OFF and test CMD_CAL_CAPTURE
    ASSERT_TRUE(controlSubmit({CMD_DAILY, CH_OFF, 0, 0, 0, 0, 0, ""}, err));
    ASSERT_TRUE(controlSubmit({CMD_GARDEN, CH_OFF, 0, 0, 0, 0, 0, ""}, err));
    controlApplyQueued();

    sensorsInjectTankDistance(TANK_RAIN, 3.5f);
    for (int i = 0; i < 9; i++) {
        t += 500; controlSetTimeMs(t); controlTick();
    }
    Cmd cap = {};
    cap.type = CMD_CAL_CAPTURE;
    cap.tank = TANK_RAIN;
    strcpy(cap.captureMode, "full");
    ASSERT_TRUE(controlSubmit(cap, err));
    controlApplyQueued();
    ASSERT_NEAR(controlSnapshot().fullCm[TANK_RAIN], 3.5f, 0.01);
}

int main() {
    RUN_TEST(test_ultrasonic_median_and_percent);
    RUN_TEST(test_soil_filter_and_percent);
    RUN_TEST(test_tank_usability_and_full_latch);
    RUN_TEST(test_pure_daily_decisions);
    RUN_TEST(test_pure_garden_decisions);
    RUN_TEST(test_parallel_and_relay_timing);
    RUN_TEST(test_command_errors_estop_and_heartbeat);
    RUN_TEST(test_events_usage_midnight_and_calibration);
    RUN_TEST(test_lcd_formatting_16_chars);
    RUN_TEST(test_sensor_fault_debounce_and_ring_buffer);
    RUN_TEST(test_tank_low_rejection_and_cal_capture);

    printf("\nAll %d/%d host firmware control tests PASSED!\n", g_testsPassed, g_testsRun);
    return 0;
}
