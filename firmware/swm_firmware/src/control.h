#ifndef SWM_CONTROL_H
#define SWM_CONTROL_H

#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>
#include "config.h"
#include "cal.h"
#include "events.h"

// Channel modes
enum ChannelMode : uint8_t {
    CH_OFF    = 0,
    CH_AUTO   = 1,
    CH_MANUAL = 2
};

// Event structure (Contract v1.1)
typedef EventRecord Event;

// State Snapshot (thread-safe copy matching contract v1.1)
struct Snapshot {
    uint32_t seq;
    uint32_t boot;
    float g, r, c;
    float lv[3];
    bool lowf[3];
    char gs[8], rs[8], cs[8];
    float gd, rd, cd;
    bool full[3];
    int soil;
    int soilRaw;
    char soilSt[8];
    uint8_t dm; // Daily mode (0 off, 1 auto, 2 manual)
    uint8_t gm; // Garden mode (0 off, 1 auto, 2 manual)
    int8_t dt;  // Daily manual tank: 0 none, 1 Ground, 2 Rain
    uint8_t ds; // Daily running source: 0 none, 1 Ground, 2 Rain
    bool gp;    // Garden pump running
    bool estop; // Emergency stop latched
    char alert[32];
    char alertCode[24];
    uint32_t dRun; // Daily run seconds
    uint32_t gRun; // Garden run seconds
    uint32_t useG, useR, useC; // Usage seconds today
    uint32_t up;   // Uptime seconds
    uint8_t clients;
    bool timeSynced;
    uint32_t lastEvt;
    // Config
    float cfgLow, cfgRec, cfgFull, cfgFullClear;
    uint32_t cfgMaxRun;
    float cfgSoilDry, cfgSoilWet;
    float emptyCm[3];
    float fullCm[3];
    bool calibrated[3];
    bool soilCalibrated;
    TankCalData cal[3];
    SoilCalData soilCal;
    char fw[12];
    char id[16];
};

enum CmdType : uint8_t {
    CMD_DAILY = 1,
    CMD_DAILYTANK,
    CMD_GARDEN,
    CMD_GARDENPUMP,
    CMD_ESTOP,
    CMD_HB,
    CMD_CAL_TANK,
    CMD_CAL_SOIL,
    CMD_CAL_CAPTURE
};

struct Cmd {
    uint8_t type;
    int v;
    // Additional parameters for calibration
    int tank;
    float emptyCm;
    float fullCm;
    int dryRaw;
    int wetRaw;
    char captureMode[12]; // "empty", "full", "soilDry", "soilWet"
};

struct GardenEvalState {
    bool demand;
    bool locked;
    unsigned long startMs;
    unsigned long lockMs;
};

// Public control API (for Agent B / main loop)
void controlInit();
void controlTick();            // Call every 500 ms from loop()
void usageTick();              // Advances usage counters 1 s, checks midnight rollover, persists to NVS
Snapshot controlSnapshot();    // Thread-safe copy
bool controlSubmit(const Cmd& cmd, char err[24]);
void controlApplyQueued();     // Call from loop(), executes queued commands
void feedHeartbeat();

// Event queries
Event* eventsSince(uint32_t id, size_t& n);
uint32_t lastEventId();
void addEvent(const char* code, int8_t tank, int16_t v);

// Client tracking
void controlSetClientCount(uint8_t count);

// Pure unit-testable decision functions (Logic v2 Section 3)
int evalDailyDesired(bool estop, ChannelMode mode, int manualTank,
                     const bool usable[3], const float level[3],
                     const char** outAlert = nullptr,
                     const char** outAlertCode = nullptr);

bool evalGardenDesired(bool estop, ChannelMode mode, bool manualOn,
                       bool recycleUsable, int soilMoisture,
                       unsigned long nowMs, GardenEvalState& state,
                       bool& outManualOn, bool& outTimedOut,
                       const char** outAlert = nullptr,
                       const char** outAlertCode = nullptr);

// Test/simulation time helpers
void controlSetTimeMs(unsigned long nowMs);
void controlUseRealTime();

#endif // SWM_CONTROL_H
