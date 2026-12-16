#include "control.h"
#include "events.h"
#include "cal.h"
#include "relays.h"
#include "sensors.h"
#include "storage.h"
#include "lcd_ui.h"
#include <string.h>
#include <stdlib.h>
#include <math.h>

// Symbols provided by Agent B (timekeeper.cpp) or host test stubs
extern void timekeeperInit();
extern uint32_t timeNowEpoch();
extern bool timeSynced();
extern int16_t timeGetTzMin();

#ifdef ARDUINO
#include <Arduino.h>
static portMUX_TYPE controlMux = portMUX_INITIALIZER_UNLOCKED;
static QueueHandle_t cmdQueue = NULL;
#define LOCK_CONTROL()   portENTER_CRITICAL(&controlMux)
#define UNLOCK_CONTROL() portEXIT_CRITICAL(&controlMux)
#else
#include <chrono>
static inline unsigned long hostControlMillis() {
    using namespace std::chrono;
    static auto start = steady_clock::now();
    return (unsigned long)duration_cast<milliseconds>(steady_clock::now() - start).count();
}
#define millis hostControlMillis
#define LOCK_CONTROL()   do {} while (0)
#define UNLOCK_CONTROL() do {} while (0)
#endif

#define CMD_QUEUE_LEN      16
#define EVENT_BUFFER_SIZE  30
#define TRANSIENT_ALERT_MS 3000UL

static void safeStrCopy(char* dst, size_t dstSize, const char* src) {
    if (dstSize == 0) return;
    if (!src) {
        dst[0] = '\0';
        return;
    }
    strncpy(dst, src, dstSize - 1);
    dst[dstSize - 1] = '\0';
}

// State variables
static ChannelMode dailyMode = CH_OFF;
static ChannelMode gardenMode = CH_OFF;
static int dailyManualTank = 0; // 0 none, 1 Ground, 2 Rain
static bool gardenManualOn = false;
static bool estopLatched = false;

static unsigned long lastHeartbeatMs = 0;
static bool heartbeatReceived = false;

// Garden safety timing
static GardenEvalState gardenState = {false, false, 0, 0};

// Runtime tracking
static uint32_t dailyRunSec = 0;
static uint32_t gardenRunSec = 0;
static unsigned long lastSecTickMs = 0;
static unsigned long lastNvsSaveMs = 0;
static UsageCounters dailyUsage = {0, 0, 0, 0};
static int prevActiveDaily = -1;
static bool prevActiveGarden = false;

// Sequence & alerts
static uint32_t stateSeq = 1;
static char currentAlert[32] = "SYSTEM IDLE";
static char currentAlertCode[24] = "IDLE";
static char transientAlert[32] = "";
static char transientAlertCode[24] = "";
static unsigned long transientAlertUntilMs = 0;
static char relayWaitAlert[32] = "";
static char relayWaitAlertCode[24] = "";
static uint8_t connectedClients = 0;

// Event ring buffer (capacity 30)
static Event eventBuffer[EVENT_BUFFER_SIZE];
static size_t eventHead = 0;
static size_t eventCount = 0;
static uint32_t nextEventId = 1;

// Simulated time override for host tests
static unsigned long injectedTimeMs = 0;
static bool hasInjectedTime = false;

#ifndef ARDUINO
static Cmd hostQueueBuf[CMD_QUEUE_LEN];
static size_t hostQueueHead = 0;
static size_t hostQueueTail = 0;
static size_t hostQueueCount = 0;
#endif

static unsigned long controlNowMs() {
    if (hasInjectedTime) {
        return injectedTimeMs;
    }
    return millis();
}

void controlSetTimeMs(unsigned long nowMs) {
    hasInjectedTime = true;
    injectedTimeMs = nowMs;
    sensorsSetTimeMs(nowMs);
    relaysSetTimeMs(nowMs);
    lcdUiSetTimeMs(nowMs);
}

void controlUseRealTime() {
    hasInjectedTime = false;
    sensorsUseRealTime();
    relaysUseRealTime();
    lcdUiUseRealTime();
}

// Called by relays.cpp when !ALLOW_PARALLEL_PUMPS causes garden to wait
void setControlAlert(const char* alertText, const char* alertCode) {
    safeStrCopy(relayWaitAlert, sizeof(relayWaitAlert), alertText);
    safeStrCopy(relayWaitAlertCode, sizeof(relayWaitAlertCode), alertCode);
}

static void setTransientAlert(const char* alertText, const char* alertCode) {
    safeStrCopy(transientAlert, sizeof(transientAlert), alertText);
    safeStrCopy(transientAlertCode, sizeof(transientAlertCode), alertCode);
    transientAlertUntilMs = controlNowMs() + TRANSIENT_ALERT_MS;
}

void addEvent(const char* code, int8_t tank, int16_t v) {
    eventsEmit(code, tank, -1, v, "");
    stateSeq++;
}

void addEventFull(const char* code, int8_t tank, int8_t to, int16_t v, const char* r) {
    eventsEmit(code, tank, to, v, r);
    stateSeq++;
}

Event* eventsSince(uint32_t id, size_t& n) {
    static Event temp[30];
    n = eventsCopySince(id, 0, temp);
    return temp;
}

uint32_t lastEventId() {
    return eventsGetLastId();
}

void feedHeartbeat() {
    LOCK_CONTROL();
    lastHeartbeatMs = controlNowMs();
    heartbeatReceived = true;
    UNLOCK_CONTROL();
}

void controlSetClientCount(uint8_t count) {
    LOCK_CONTROL();
    if (connectedClients != count) {
        connectedClients = count;
        stateSeq++;
    }
    UNLOCK_CONTROL();
}

// ----------------------------------------------------------------------------
// Pure decision functions (Logic v2 Section 3)
// ----------------------------------------------------------------------------

int evalDailyDesired(bool estop, ChannelMode mode, int manualTank,
                     const bool usable[3], const float level[3],
                     const char** outAlert, const char** outAlertCode) {
    if (outAlert) *outAlert = nullptr;
    if (outAlertCode) *outAlertCode = nullptr;

    if (estop || mode == CH_OFF) {
        return -1;
    }

    if (mode == CH_MANUAL) {
        if (manualTank == 1) {
            if (usable[TANK_GROUND]) return TANK_GROUND;
            if (outAlert) *outAlert = "SELECTED TANK LOW";
            if (outAlertCode) *outAlertCode = "TANK_LOW";
            return -1;
        }
        if (manualTank == 2) {
            if (usable[TANK_RAIN]) return TANK_RAIN;
            if (outAlert) *outAlert = "SELECTED TANK LOW";
            if (outAlertCode) *outAlertCode = "TANK_LOW";
            return -1;
        }
        return -1;
    }

    // AUTO: Ground first, then Rain
    if (usable[TANK_GROUND]) {
        return TANK_GROUND;
    }
    if (usable[TANK_RAIN]) {
        return TANK_RAIN;
    }

    if (level[TANK_GROUND] < 0.0f && level[TANK_RAIN] < 0.0f) {
        if (outAlert) *outAlert = "DAILY SENSOR ERR";
        if (outAlertCode) *outAlertCode = "SENSOR_FAULT";
    } else {
        if (outAlert) *outAlert = "DAILY WATER LOW";
        if (outAlertCode) *outAlertCode = "DAILY_LOW";
    }
    return -1;
}

static bool gardenWithinRunLimit(unsigned long nowMs, GardenEvalState& state,
                                 bool& outManualOn, bool& outTimedOut,
                                 const char** outAlert, const char** outAlertCode) {
    if (state.startMs == 0) {
        state.startMs = (nowMs == 0) ? 1 : nowMs;
    }
    if (nowMs - state.startMs >= (MAX_GARDEN_RUN_SEC * 1000UL)) {
        state.locked = true;
        state.lockMs = nowMs;
        state.demand = false;
        state.startMs = 0;
        outManualOn = false;
        outTimedOut = true;
        if (outAlert) *outAlert = "GARDEN TIMEOUT";
        if (outAlertCode) *outAlertCode = "GARDEN_TIMEOUT";
        return false;
    }
    return true;
}

bool evalGardenDesired(bool estop, ChannelMode mode, bool manualOn,
                       bool recycleUsable, int soilMoisture,
                       unsigned long nowMs, GardenEvalState& state,
                       bool& outManualOn, bool& outTimedOut,
                       const char** outAlert, const char** outAlertCode) {
    outManualOn = manualOn;
    outTimedOut = false;
    if (outAlert) *outAlert = nullptr;
    if (outAlertCode) *outAlertCode = nullptr;

    if (estop || mode == CH_OFF) {
        state.demand = false;
        state.startMs = 0;
        return false;
    }

    // Cooldown / unlock check
    if (state.locked) {
        bool soilWet = (soilMoisture >= (int)SOIL_WET_THRESHOLD);
        bool timeoutDone = (nowMs - state.lockMs >= (GARDEN_COOLDOWN_SEC * 1000UL));
        if (soilWet || timeoutDone) {
            state.locked = false;
            state.startMs = 0;
        } else {
            if (outAlert) *outAlert = "GARDEN TIMEOUT";
            if (outAlertCode) *outAlertCode = "GARDEN_TIMEOUT";
            return false;
        }
    }

    if (mode == CH_MANUAL) {
        if (!manualOn) {
            state.demand = false;
            state.startMs = 0;
            return false;
        }
        if (!recycleUsable) {
            state.demand = false;
            state.startMs = 0;
            if (outAlert) *outAlert = "RECYCLE LOW";
            if (outAlertCode) *outAlertCode = "RECYCLE_LOW";
            return false;
        }
        return gardenWithinRunLimit(nowMs, state, outManualOn, outTimedOut, outAlert, outAlertCode);
    }

    // AUTO mode: soil decides, Recycle only
    if (soilMoisture < 0) {
        state.demand = false;
        state.startMs = 0;
        if (outAlert) *outAlert = "SOIL SENSOR ERR";
        if (outAlertCode) *outAlertCode = "SENSOR_FAULT";
        return false;
    }

    if (!state.demand && soilMoisture <= (int)SOIL_DRY_THRESHOLD) {
        state.demand = true;
    }
    if (state.demand && soilMoisture >= (int)SOIL_WET_THRESHOLD) {
        state.demand = false;
        state.startMs = 0;
    }

    if (!state.demand) {
        return false;
    }

    if (!recycleUsable) {
        state.startMs = 0;
        if (outAlert) *outAlert = "RECYCLE LOW";
        if (outAlertCode) *outAlertCode = "RECYCLE_LOW";
        return false;
    }

    return gardenWithinRunLimit(nowMs, state, outManualOn, outTimedOut, outAlert, outAlertCode);
}

// ----------------------------------------------------------------------------
// Lifecycle & Usage Counters
// ----------------------------------------------------------------------------

void controlInit() {
    eventsInit();
    calInit();
#ifdef ARDUINO
    if (cmdQueue == NULL) {
        cmdQueue = xQueueCreate(CMD_QUEUE_LEN, sizeof(Cmd));
    }
#else
    hostQueueHead = 0;
    hostQueueTail = 0;
    hostQueueCount = 0;
#endif

    dailyMode = CH_OFF;
    gardenMode = CH_OFF;
    dailyManualTank = 0;
    gardenManualOn = false;
    estopLatched = false;
    gardenState = {false, false, 0, 0};

    dailyRunSec = 0;
    gardenRunSec = 0;
    prevActiveDaily = -1;
    prevActiveGarden = false;

    stateSeq = 1;
    safeStrCopy(currentAlert, sizeof(currentAlert), "SYSTEM IDLE");
    safeStrCopy(currentAlertCode, sizeof(currentAlertCode), "IDLE");
    transientAlert[0] = '\0';
    transientAlertCode[0] = '\0';
    transientAlertUntilMs = 0;
    relayWaitAlert[0] = '\0';
    relayWaitAlertCode[0] = '\0';
    connectedClients = 0;

    eventHead = 0;
    eventCount = 0;
    nextEventId = 1;

    storageInit();
    relaysInit();
    sensorsInit();
    timekeeperInit();
    lcdUiInit();

    // Calibration is already loaded from NVS by calInit() inside sensorsInit(),
    // preserving per-tank spreadCm, timestamp (at), and UNCAL state.
    storageLoadUsage(dailyUsage);

    unsigned long now = controlNowMs();
    lastHeartbeatMs = now;
    heartbeatReceived = false;
    lastSecTickMs = now;
    lastNvsSaveMs = now;
}

void usageTick() {
    unsigned long now = controlNowMs();
    int activeDaily = getActiveDaily();
    bool activeGarden = isGardenPumpActive();

    LOCK_CONTROL();
    if (activeDaily >= 0) {
        dailyRunSec++;
        if (activeDaily == TANK_GROUND) dailyUsage.useG++;
        else if (activeDaily == TANK_RAIN) dailyUsage.useR++;
        stateSeq++;
    } else {
        dailyRunSec = 0;
    }

    if (activeGarden) {
        gardenRunSec++;
        dailyUsage.useC++;
        stateSeq++;
    } else {
        gardenRunSec = 0;
    }

    // Midnight rollover using timeNowEpoch()
    if (timeSynced()) {
        int64_t localSec = (int64_t)timeNowEpoch() + ((int64_t)timeGetTzMin() * 60LL);
        if (localSec >= 0) {
            uint32_t localDay = (uint32_t)(localSec / 86400LL);
            if (dailyUsage.dayIndex != 0 && localDay > dailyUsage.dayIndex) {
                dailyUsage.useG = 0;
                dailyUsage.useR = 0;
                dailyUsage.useC = 0;
                dailyUsage.dayIndex = localDay;
                storageSaveUsage(dailyUsage);
                lastNvsSaveMs = now;
                stateSeq++;
            } else if (dailyUsage.dayIndex == 0) {
                dailyUsage.dayIndex = localDay;
            }
        }
    }
    UNLOCK_CONTROL();

    // Persist to NVS every 5 minutes
    if (now - lastNvsSaveMs >= USAGE_SAVE_INTERVAL_MS) {
        lastNvsSaveMs = now;
        storageSaveUsage(dailyUsage);
    }
}

void controlTick() {
    unsigned long now = controlNowMs();

    // Snapshot previous state digest to bump stateSeq on meaningful changes
    int prevDs = (getActiveDaily() == TANK_GROUND) ? 1 : ((getActiveDaily() == TANK_RAIN) ? 2 : 0);
    bool prevGp = isGardenPumpActive();
    char prevAlertCode[24];
    safeStrCopy(prevAlertCode, sizeof(prevAlertCode), currentAlertCode);
    int prevG = (int)roundf(getTankLevel(TANK_GROUND));
    int prevR = (int)roundf(getTankLevel(TANK_RAIN));
    int prevC = (int)roundf(getTankLevel(TANK_RECYCLE));
    int prevSoil = getSoilMoisture();

    sensorsTick();

    // Check sensor transition events
    for (int t = 0; t < 3; t++) {
        if (checkAndClearTankFullEvent(t)) {
            addEvent("TANK_FULL", (int8_t)t, (int16_t)roundf(getTankLevel(t)));
        }
        if (checkAndClearTankLowEvent(t)) {
            addEvent("TANK_LOW", (int8_t)t, (int16_t)roundf(getTankLevel(t)));
        }
        if (checkAndClearSensorFaultEvent(t)) {
            addEvent("SENSOR_FAULT", (int8_t)t, -1);
        }
    }
    if (checkAndClearSensorFaultEvent(3)) {
        addEvent("SENSOR_FAULT", 3, -1);
    }

    // Link loss safety: manual channels switch OFF after 30 s without heartbeat; AUTO keeps running
    if (now - lastHeartbeatMs >= HEARTBEAT_TIMEOUT_MS) {
        bool switchedOff = false;
        LOCK_CONTROL();
        if (dailyMode == CH_MANUAL) {
            if (dailyManualTank != 0) switchedOff = true;
            dailyMode = CH_OFF;
            dailyManualTank = 0;
        }
        if (gardenMode == CH_MANUAL) {
            if (gardenManualOn) switchedOff = true;
            gardenMode = CH_OFF;
            gardenManualOn = false;
        }
        heartbeatReceived = false;
        UNLOCK_CONTROL();
        if (switchedOff) {
            addEvent("LINK_LOST_MANUAL", -1, 0);
            setTransientAlert("LINK LOST", "LINK_LOST_MANUAL");
        }
    }

    // Evaluate desired outputs
    bool usableArr[3] = {
        isTankUsable(TANK_GROUND),
        isTankUsable(TANK_RAIN),
        isTankUsable(TANK_RECYCLE)
    };
    float levelArr[3] = {
        getTankLevel(TANK_GROUND),
        getTankLevel(TANK_RAIN),
        getTankLevel(TANK_RECYCLE)
    };

    const char* dailyAlert = nullptr;
    const char* dailyAlertCode = nullptr;
    int wantDaily = evalDailyDesired(estopLatched, dailyMode, dailyManualTank,
                                     usableArr, levelArr,
                                     &dailyAlert, &dailyAlertCode);

    const char* gardenAlert = nullptr;
    const char* gardenAlertCode = nullptr;
    bool nextManualOn = gardenManualOn;
    bool timedOut = false;
    bool wantGarden = evalGardenDesired(estopLatched, gardenMode, gardenManualOn,
                                        usableArr[TANK_RECYCLE], getSoilMoisture(),
                                        now, gardenState, nextManualOn, timedOut,
                                        &gardenAlert, &gardenAlertCode);
    gardenManualOn = nextManualOn;
    if (timedOut) {
        addEvent("GARDEN_TIMEOUT", TANK_RECYCLE, MAX_GARDEN_RUN_SEC);
    }

    // Apply outputs (break-before-make & stagger)
    relayWaitAlert[0] = '\0';
    relayWaitAlertCode[0] = '\0';
    applyOutputs(wantDaily, wantGarden);

    int curActiveDaily = getActiveDaily();
    bool curActiveGarden = isGardenPumpActive();

    // Contract v1.1 event emissions:
    static int s_prevActiveDailySource = -1;
    static bool s_dailyNoSourceEmitted = false;
    static bool s_recycleLowWaitEmitted = false;

    if (dailyMode == CH_AUTO) {
        if (curActiveDaily >= 0 && curActiveDaily != s_prevActiveDailySource) {
            if (s_prevActiveDailySource == TANK_GROUND && curActiveDaily == TANK_RAIN) {
                const char* r = (!usableArr[TANK_GROUND]) ? "LOW" : ((levelArr[TANK_GROUND] < 0) ? "FAULT" : "AUTO");
                addEventFull("DAILY_SWITCH", TANK_GROUND, TANK_RAIN, (int16_t)roundf(levelArr[TANK_RAIN]), r);
            } else if (s_prevActiveDailySource == TANK_RAIN && curActiveDaily == TANK_GROUND) {
                addEventFull("DAILY_SWITCH", TANK_RAIN, TANK_GROUND, (int16_t)roundf(levelArr[TANK_GROUND]), "RECOVERED");
            }
            s_prevActiveDailySource = curActiveDaily;
            s_dailyNoSourceEmitted = false;
        } else if (curActiveDaily < 0 && wantDaily < 0 && !estopLatched) {
            if (!s_dailyNoSourceEmitted && (!usableArr[TANK_GROUND] && !usableArr[TANK_RAIN])) {
                addEventFull("DAILY_NO_SOURCE", -1, -1, 0, "NO_USABLE_SOURCE");
                s_dailyNoSourceEmitted = true;
                s_prevActiveDailySource = -1;
            }
        }
    } else {
        s_prevActiveDailySource = -1;
        s_dailyNoSourceEmitted = false;
    }

    if (gardenMode == CH_AUTO && !estopLatched) {
        int sm = getSoilMoisture();
        if (sm >= 0 && sm <= (int)SOIL_DRY_THRESHOLD && !usableArr[TANK_RECYCLE]) {
            if (!s_recycleLowWaitEmitted) {
                addEventFull("RECYCLE_LOW_WAIT", TANK_RECYCLE, -1, (int16_t)roundf(levelArr[TANK_RECYCLE]), "RECYCLE_LOW");
                s_recycleLowWaitEmitted = true;
            }
        } else if (usableArr[TANK_RECYCLE] || sm > (int)SOIL_DRY_THRESHOLD) {
            s_recycleLowWaitEmitted = false;
        }
    } else {
        s_recycleLowWaitEmitted = false;
    }

    // Persist usage counters immediately when any pump stops
    bool dailyStopped = (prevActiveDaily >= 0 && curActiveDaily != prevActiveDaily);
    bool gardenStopped = (prevActiveGarden && !curActiveGarden);
    if (dailyStopped || gardenStopped) {
        storageSaveUsage(dailyUsage);
        lastNvsSaveMs = now;
    }
    if (curActiveDaily < 0) {
        dailyRunSec = 0;
    }
    if (!curActiveGarden) {
        gardenRunSec = 0;
    }
    prevActiveDaily = curActiveDaily;
    prevActiveGarden = curActiveGarden;

    // 1-second usage tick
    if (now - lastSecTickMs >= 1000UL) {
        if (now - lastSecTickMs >= 5000UL) {
            lastSecTickMs = now;
        } else {
            lastSecTickMs += 1000UL;
        }
        usageTick();
    }

    // Alert resolution (priority: E-stop > transient cmd > errors/warnings > running > idle)
    LOCK_CONTROL();
    if (estopLatched) {
        safeStrCopy(currentAlert, sizeof(currentAlert), "EMERGENCY STOP ACTIVE");
        safeStrCopy(currentAlertCode, sizeof(currentAlertCode), "ESTOP");
    } else if (transientAlertUntilMs > now && transientAlertCode[0] != '\0') {
        safeStrCopy(currentAlert, sizeof(currentAlert), transientAlert);
        safeStrCopy(currentAlertCode, sizeof(currentAlertCode), transientAlertCode);
    } else if (gardenAlertCode != nullptr) {
        safeStrCopy(currentAlert, sizeof(currentAlert), gardenAlert);
        safeStrCopy(currentAlertCode, sizeof(currentAlertCode), gardenAlertCode);
    } else if (dailyAlertCode != nullptr) {
        safeStrCopy(currentAlert, sizeof(currentAlert), dailyAlert);
        safeStrCopy(currentAlertCode, sizeof(currentAlertCode), dailyAlertCode);
    } else if (relayWaitAlertCode[0] != '\0') {
        safeStrCopy(currentAlert, sizeof(currentAlert), relayWaitAlert);
        safeStrCopy(currentAlertCode, sizeof(currentAlertCode), relayWaitAlertCode);
    } else if (curActiveDaily >= 0 && curActiveGarden) {
        safeStrCopy(currentAlert, sizeof(currentAlert), "DAILY & GARDEN RUNNING");
        safeStrCopy(currentAlertCode, sizeof(currentAlertCode), "BOTH_ACTIVE");
    } else if (curActiveDaily >= 0) {
        safeStrCopy(currentAlert, sizeof(currentAlert), "DAILY SUPPLY ACTIVE");
        safeStrCopy(currentAlertCode, sizeof(currentAlertCode), "DAILY_ACTIVE");
    } else if (curActiveGarden) {
        safeStrCopy(currentAlert, sizeof(currentAlert), "GARDEN WATERING ACTIVE");
        safeStrCopy(currentAlertCode, sizeof(currentAlertCode), "GARDEN_ACTIVE");
    } else {
        safeStrCopy(currentAlert, sizeof(currentAlert), "SYSTEM IDLE");
        safeStrCopy(currentAlertCode, sizeof(currentAlertCode), "IDLE");
    }

    int curDs = (curActiveDaily == TANK_GROUND) ? 1 : ((curActiveDaily == TANK_RAIN) ? 2 : 0);
    int curG = (int)roundf(getTankLevel(TANK_GROUND));
    int curR = (int)roundf(getTankLevel(TANK_RAIN));
    int curC = (int)roundf(getTankLevel(TANK_RECYCLE));
    int curSoil = getSoilMoisture();
    if (curDs != prevDs || curActiveGarden != prevGp ||
        strcmp(prevAlertCode, currentAlertCode) != 0 ||
        curG != prevG || curR != prevR || curC != prevC || curSoil != prevSoil) {
        stateSeq++;
    }
    UNLOCK_CONTROL();

    // Refresh LCD (non-blocking)
    Snapshot snap = controlSnapshot();
    lcdUiUpdate(snap);
}

static bool enqueueCmd(const Cmd& cmd) {
#ifdef ARDUINO
    if (cmdQueue == NULL) return false;
    return (xQueueSend(cmdQueue, &cmd, 0) == pdTRUE);
#else
    if (hostQueueCount >= CMD_QUEUE_LEN) return false;
    hostQueueBuf[hostQueueTail] = cmd;
    hostQueueTail = (hostQueueTail + 1) % CMD_QUEUE_LEN;
    hostQueueCount++;
    return true;
#endif
}

static bool dequeueCmd(Cmd& cmd) {
#ifdef ARDUINO
    if (cmdQueue == NULL) return false;
    return (xQueueReceive(cmdQueue, &cmd, 0) == pdTRUE);
#else
    if (hostQueueCount == 0) return false;
    cmd = hostQueueBuf[hostQueueHead];
    hostQueueHead = (hostQueueHead + 1) % CMD_QUEUE_LEN;
    hostQueueCount--;
    return true;
#endif
}

bool controlSubmit(const Cmd& cmd, char err[24]) {
    err[0] = '\0';

    if (cmd.type == CMD_HB) {
        feedHeartbeat();
        return true;
    }

    if (cmd.type == CMD_ESTOP) {
        if (cmd.v != 0 && cmd.v != 1) {
            safeStrCopy(err, 24, "BAD_VALUE");
            return false;
        }
        if (enqueueCmd(cmd)) {
            return true;
        }
        safeStrCopy(err, 24, "QUEUE_FULL");
        return false;
    }

    LOCK_CONTROL();
    bool estopNow = estopLatched;
    ChannelMode dMode = dailyMode;
    ChannelMode gMode = gardenMode;
    UNLOCK_CONTROL();

    if (estopNow) {
        safeStrCopy(err, 24, "ESTOP_ACTIVE");
        return false;
    }

    if (cmd.type == CMD_DAILY) {
        if (cmd.v < 0 || cmd.v > 2) {
            safeStrCopy(err, 24, "BAD_VALUE");
            return false;
        }
    } else if (cmd.type == CMD_DAILYTANK) {
        if (dMode != CH_MANUAL) {
            safeStrCopy(err, 24, "DAILY_NOT_MANUAL");
            setTransientAlert("DAILY NOT MANUAL", "DAILY_NOT_MANUAL");
            return false;
        }
        if (cmd.v == 3) {
            safeStrCopy(err, 24, "RECYCLE_GARDEN_ONLY");
            setTransientAlert("RECYCLE = GARDEN", "RECYCLE_GARDEN_ONLY");
            return false;
        }
        if (cmd.v < 0 || cmd.v > 2) {
            safeStrCopy(err, 24, "BAD_VALUE");
            return false;
        }
        if (cmd.v == 1 && !isTankUsable(TANK_GROUND)) {
            safeStrCopy(err, 24, "TANK_LOW");
            return false;
        }
        if (cmd.v == 2 && !isTankUsable(TANK_RAIN)) {
            safeStrCopy(err, 24, "TANK_LOW");
            return false;
        }
    } else if (cmd.type == CMD_GARDEN) {
        if (cmd.v < 0 || cmd.v > 2) {
            safeStrCopy(err, 24, "BAD_VALUE");
            return false;
        }
    } else if (cmd.type == CMD_GARDENPUMP) {
        if (gMode != CH_MANUAL) {
            safeStrCopy(err, 24, "GARDEN_NOT_MANUAL");
            return false;
        }
        if (cmd.v != 0 && cmd.v != 1) {
            safeStrCopy(err, 24, "BAD_VALUE");
            return false;
        }
        if (cmd.v == 1 && !isTankUsable(TANK_RECYCLE)) {
            safeStrCopy(err, 24, "TANK_LOW");
            return false;
        }
    } else if (cmd.type == CMD_CAL_TANK) {
        if (dMode != CH_OFF || gMode != CH_OFF || getActiveDaily() != -1 || isGardenPumpActive()) {
            safeStrCopy(err, 24, "BUSY_CAL");
            return false;
        }
        if (cmd.tank < 0 || cmd.tank >= 3 || cmd.fullCm < 0.0f || (cmd.emptyCm - cmd.fullCm < MIN_CAL_SPAN_CM)) {
            safeStrCopy(err, 24, "BAD_VALUE");
            return false;
        }
    } else if (cmd.type == CMD_CAL_SOIL) {
        if (dMode != CH_OFF || gMode != CH_OFF || getActiveDaily() != -1 || isGardenPumpActive()) {
            safeStrCopy(err, 24, "BUSY_CAL");
            return false;
        }
        if (cmd.dryRaw <= SOIL_ADC_RAIL_LOW || cmd.dryRaw >= SOIL_ADC_RAIL_HIGH ||
            cmd.wetRaw <= SOIL_ADC_RAIL_LOW || cmd.wetRaw >= SOIL_ADC_RAIL_HIGH ||
            abs(cmd.dryRaw - cmd.wetRaw) < 100) {
            safeStrCopy(err, 24, "BAD_VALUE");
            return false;
        }
    } else if (cmd.type == CMD_CAL_CAPTURE) {
        if (dMode != CH_OFF || gMode != CH_OFF || getActiveDaily() != -1 || isGardenPumpActive()) {
            safeStrCopy(err, 24, "BUSY_CAL");
            return false;
        }
        bool isEmpty = (strcmp(cmd.captureMode, "empty") == 0);
        bool isFull = (strcmp(cmd.captureMode, "full") == 0);
        bool isSoilDry = (strcmp(cmd.captureMode, "soilDry") == 0);
        bool isSoilWet = (strcmp(cmd.captureMode, "soilWet") == 0);
        if (!isEmpty && !isFull && !isSoilDry && !isSoilWet) {
            safeStrCopy(err, 24, "BAD_VALUE");
            return false;
        }
        if ((isEmpty || isFull) && (cmd.tank < 0 || cmd.tank >= 3)) {
            safeStrCopy(err, 24, "BAD_VALUE");
            return false;
        }
    } else {
        safeStrCopy(err, 24, "BAD_VALUE");
        return false;
    }

    if (enqueueCmd(cmd)) {
        return true;
    }
    safeStrCopy(err, 24, "QUEUE_FULL");
    return false;
}

void controlApplyQueued() {
    Cmd cmd;
    while (dequeueCmd(cmd)) {
        feedHeartbeat();
        unsigned long now = controlNowMs();
        LOCK_CONTROL();
        switch (cmd.type) {
            case CMD_DAILY:
                dailyMode = (ChannelMode)cmd.v;
                dailyManualTank = 0; // Garden is untouched
                break;

            case CMD_DAILYTANK:
                if (dailyMode == CH_MANUAL && (cmd.v >= 0 && cmd.v <= 2)) {
                    dailyManualTank = cmd.v;
                }
                break;

            case CMD_GARDEN:
                gardenMode = (ChannelMode)cmd.v;
                gardenManualOn = false;
                gardenState.locked = false; // Mode change clears timeout lock
                gardenState.demand = false;
                gardenState.startMs = 0; // Daily is untouched
                break;

            case CMD_GARDENPUMP:
                if (gardenMode == CH_MANUAL) {
                    gardenManualOn = (cmd.v == 1);
                    if (gardenManualOn) {
                        gardenState.startMs = (now == 0) ? 1 : now;
                    } else {
                        gardenState.startMs = 0;
                    }
                }
                break;

            case CMD_ESTOP:
                if (cmd.v == 1) {
                    bool wasLatched = estopLatched;
                    estopLatched = true;
                    dailyMode = CH_OFF;
                    gardenMode = CH_OFF;
                    dailyManualTank = 0;
                    gardenManualOn = false;
                    gardenState.demand = false;
                    gardenState.startMs = 0;
                    UNLOCK_CONTROL();
                    relaysEmergencyStop();
                    if (!wasLatched) {
                        addEvent("ESTOP", -1, 1);
                    }
                    LOCK_CONTROL();
                } else {
                    bool wasLatched = estopLatched;
                    estopLatched = false;
                    dailyMode = CH_OFF;
                    gardenMode = CH_OFF;
                    dailyManualTank = 0;
                    gardenManualOn = false;
                    gardenState.demand = false;
                    gardenState.startMs = 0;
                    if (wasLatched) {
                        UNLOCK_CONTROL();
                        addEvent("ESTOP", -1, 0);
                        LOCK_CONTROL();
                    }
                }
                break;

            case CMD_CAL_TANK:
                if (dailyMode == CH_OFF && gardenMode == CH_OFF &&
                    getActiveDaily() == -1 && !isGardenPumpActive()) {
                    if (storageSaveTankCalibration(cmd.tank, cmd.emptyCm, cmd.fullCm, true)) {
                        setTankCalibration(cmd.tank, cmd.emptyCm, cmd.fullCm, true);
                    }
                }
                break;

            case CMD_CAL_SOIL:
                if (dailyMode == CH_OFF && gardenMode == CH_OFF &&
                    getActiveDaily() == -1 && !isGardenPumpActive()) {
                    if (storageSaveSoilCalibration(cmd.dryRaw, cmd.wetRaw, true)) {
                        setSoilCalibration(cmd.dryRaw, cmd.wetRaw, true);
                    }
                }
                break;

            case CMD_CAL_CAPTURE:
                if (dailyMode == CH_OFF && gardenMode == CH_OFF &&
                    getActiveDaily() == -1 && !isGardenPumpActive()) {
                    if (strcmp(cmd.captureMode, "empty") == 0) {
                        float curDist = getRawDistanceCm(cmd.tank);
                        if (curDist > 0.0f) {
                            TankCal cal = getTankCalibration(cmd.tank);
                            cal.emptyCm = curDist;
                            cal.calibrated = (cal.emptyCm - cal.fullCm >= MIN_CAL_SPAN_CM);
                            if (cal.calibrated) {
                                storageSaveTankCalibration(cmd.tank, cal.emptyCm, cal.fullCm, true);
                                setTankCalibration(cmd.tank, cal.emptyCm, cal.fullCm, true);
                            }
                        }
                    } else if (strcmp(cmd.captureMode, "full") == 0) {
                        float curDist = getRawDistanceCm(cmd.tank);
                        if (curDist > 0.0f) {
                            TankCal cal = getTankCalibration(cmd.tank);
                            cal.fullCm = curDist;
                            cal.calibrated = (cal.emptyCm - cal.fullCm >= MIN_CAL_SPAN_CM);
                            if (cal.calibrated) {
                                storageSaveTankCalibration(cmd.tank, cal.emptyCm, cal.fullCm, true);
                                setTankCalibration(cmd.tank, cal.emptyCm, cal.fullCm, true);
                            }
                        }
                    } else if (strcmp(cmd.captureMode, "soilDry") == 0) {
                        int curRaw = getSoilRaw();
                        if (curRaw > SOIL_ADC_RAIL_LOW && curRaw < SOIL_ADC_RAIL_HIGH) {
                            SoilCal cal = getSoilCalibration();
                            cal.dryRaw = curRaw;
                            cal.calibrated = (abs(cal.dryRaw - cal.wetRaw) >= 100);
                            if (cal.calibrated) {
                                storageSaveSoilCalibration(cal.dryRaw, cal.wetRaw, true);
                                setSoilCalibration(cal.dryRaw, cal.wetRaw, true);
                            }
                        }
                    } else if (strcmp(cmd.captureMode, "soilWet") == 0) {
                        int curRaw = getSoilRaw();
                        if (curRaw > SOIL_ADC_RAIL_LOW && curRaw < SOIL_ADC_RAIL_HIGH) {
                            SoilCal cal = getSoilCalibration();
                            cal.wetRaw = curRaw;
                            cal.calibrated = (abs(cal.dryRaw - cal.wetRaw) >= 100);
                            if (cal.calibrated) {
                                storageSaveSoilCalibration(cal.dryRaw, cal.wetRaw, true);
                                setSoilCalibration(cal.dryRaw, cal.wetRaw, true);
                            }
                        }
                    }
                }
                break;
        }
        stateSeq++;
        UNLOCK_CONTROL();
    }
}

Snapshot controlSnapshot() {
    LOCK_CONTROL();
    Snapshot snap;
    snap.seq = stateSeq;
    snap.g = getTankLevel(TANK_GROUND);
    snap.r = getTankLevel(TANK_RAIN);
    snap.c = getTankLevel(TANK_RECYCLE);

    safeStrCopy(snap.gs, sizeof(snap.gs), getTankStatusStr(TANK_GROUND));
    safeStrCopy(snap.rs, sizeof(snap.rs), getTankStatusStr(TANK_RAIN));
    safeStrCopy(snap.cs, sizeof(snap.cs), getTankStatusStr(TANK_RECYCLE));

    snap.gd = getRawDistanceCm(TANK_GROUND);
    snap.rd = getRawDistanceCm(TANK_RAIN);
    snap.cd = getRawDistanceCm(TANK_RECYCLE);

    snap.full[0] = isTankFull(TANK_GROUND);
    snap.full[1] = isTankFull(TANK_RAIN);
    snap.full[2] = isTankFull(TANK_RECYCLE);

    snap.soil = getSoilMoisture();
    snap.soilRaw = getSoilRaw();
    safeStrCopy(snap.soilSt, sizeof(snap.soilSt), getSoilStatusStr());

    snap.dm = (uint8_t)dailyMode;
    snap.gm = (uint8_t)gardenMode;
    snap.dt = (int8_t)dailyManualTank;

    int actDaily = getActiveDaily();
    snap.ds = (actDaily == TANK_GROUND) ? 1 : ((actDaily == TANK_RAIN) ? 2 : 0);
    snap.gp = isGardenPumpActive();

    snap.estop = estopLatched;
    safeStrCopy(snap.alert, sizeof(snap.alert), currentAlert);
    safeStrCopy(snap.alertCode, sizeof(snap.alertCode), currentAlertCode);

    snap.dRun = dailyRunSec;
    snap.gRun = gardenRunSec;

    snap.useG = dailyUsage.useG;
    snap.useR = dailyUsage.useR;
    snap.useC = dailyUsage.useC;

    snap.up = controlNowMs() / 1000UL;
    snap.clients = connectedClients;
    snap.timeSynced = timeSynced();
    snap.lastEvt = eventsGetLastId();
    snap.boot = eventsGetBoot();

    snap.cfgLow = TANK_LOW_CUTOFF;
    snap.cfgRec = TANK_RECOVER_AT;
    snap.cfgFull = TANK_FULL_THRESHOLD;
    snap.cfgFullClear = TANK_FULL_CLEAR_THRESHOLD;
    snap.cfgMaxRun = MAX_GARDEN_RUN_SEC;
    snap.cfgSoilDry = SOIL_DRY_THRESHOLD;
    snap.cfgSoilWet = SOIL_WET_THRESHOLD;

    for (int t = 0; t < 3; t++) {
        snap.lv[t] = getTankFloatLevel(t);
        snap.lowf[t] = !isTankUsable(t);
        snap.cal[t] = calGetTank(t);
        snap.emptyCm[t] = snap.cal[t].emptyCm;
        snap.fullCm[t] = snap.cal[t].fullCm;
        snap.calibrated[t] = snap.cal[t].ok;
    }
    snap.soilCal = calGetSoil();
    snap.soilCalibrated = snap.soilCal.ok;

    safeStrCopy(snap.fw, sizeof(snap.fw), SWM_FW_VERSION);
    safeStrCopy(snap.id, sizeof(snap.id), SWM_DEVICE_ID);

    UNLOCK_CONTROL();
    return snap;
}
