#include "timekeeper.h"

#ifndef ARDUINO
#include <chrono>
static bool s_useMockMillis = false;
static uint32_t s_mockMillis = 0;

void timekeeperSetMockMillis(uint32_t nowMs) {
    s_useMockMillis = true;
    s_mockMillis = nowMs;
}

static uint32_t tkMillis() {
    if (s_useMockMillis) {
        return s_mockMillis;
    }
    using namespace std::chrono;
    static const auto start = steady_clock::now();
    return (uint32_t)duration_cast<milliseconds>(steady_clock::now() - start).count();
}
#else
static inline uint32_t tkMillis() {
    return millis();
}
#endif

static uint32_t s_baseEpoch = 0;
static uint32_t s_baseMillis = 0;
static bool s_synced = false;
static int16_t s_tzMin = 0;
static int32_t s_lastLocalDay = -1;

static int32_t computeLocalDay(uint32_t epoch, int16_t tzMin) {
    int64_t localSec = (int64_t)epoch + ((int64_t)tzMin * 60LL);
    if (localSec >= 0) {
        return (int32_t)(localSec / 86400LL);
    }
    // Floor division for negative timestamps
    return (int32_t)((localSec - 86399LL) / 86400LL);
}

void timekeeperInit() {
    s_baseEpoch = 0;
    s_baseMillis = tkMillis();
    s_synced = false;
    s_tzMin = 0;
    s_lastLocalDay = -1;
}

void timekeeperSet(uint32_t epoch, int16_t tzMin) {
    s_baseEpoch = epoch;
    s_baseMillis = tkMillis();
    s_synced = true;
    s_tzMin = tzMin;
    s_lastLocalDay = computeLocalDay(epoch, tzMin);
}

uint32_t timeNowEpoch() {
    uint32_t nowMs = tkMillis();
    if (!s_synced) {
        return nowMs / 1000UL;
    }
    uint32_t elapsedMs = nowMs - s_baseMillis;
    uint32_t elapsedSec = elapsedMs / 1000UL;
    // Advance anchor periodically to survive 49.7-day millis() wraparound
    if (elapsedSec >= 3600UL) {
        s_baseEpoch += elapsedSec;
        s_baseMillis += elapsedSec * 1000UL;
        return s_baseEpoch;
    }
    return s_baseEpoch + elapsedSec;
}

bool timeSynced() {
    return s_synced;
}

int16_t timeGetTzMin() {
    return s_tzMin;
}

bool timekeeperCheckMidnightRollover() {
    if (!s_synced) {
        return false;
    }
    uint32_t currentEpoch = timeNowEpoch();
    int32_t currentDay = computeLocalDay(currentEpoch, s_tzMin);
    if (s_lastLocalDay != -1 && currentDay > s_lastLocalDay) {
        s_lastLocalDay = currentDay;
        return true;
    }
    if (s_lastLocalDay == -1) {
        s_lastLocalDay = currentDay;
    }
    return false;
}
