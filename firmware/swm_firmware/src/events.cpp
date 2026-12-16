#include "events.h"
#include "timekeeper.h"
#include <string.h>

#ifdef ARDUINO
#include "net.h"
#include <Arduino.h>
#include <Preferences.h>
static Preferences prefsBoot;
static portMUX_TYPE s_evtMux = portMUX_INITIALIZER_UNLOCKED;
#define EVT_LOCK() portENTER_CRITICAL(&s_evtMux)
#define EVT_UNLOCK() portEXIT_CRITICAL(&s_evtMux)
#else
#include <chrono>
static inline unsigned long hostEvtMillis() {
    using namespace std::chrono;
    static auto start = steady_clock::now();
    return (unsigned long)duration_cast<milliseconds>(steady_clock::now() - start).count();
}
#define millis hostEvtMillis
#define EVT_LOCK() (void)0
#define EVT_UNLOCK() (void)0
#endif

static const size_t EVENT_RING_SIZE = 30;
static EventRecord s_eventRing[EVENT_RING_SIZE];
static size_t s_eventHead = 0;
static size_t s_eventCount = 0;
static uint32_t s_nextEventId = 1;
static uint32_t s_bootCount = 1;
static unsigned long s_bootStartMillis = 0;

static uint32_t getUptimeSec() {
    return (uint32_t)((millis() - s_bootStartMillis) / 1000UL);
}

void eventsInit() {
    s_bootStartMillis = millis();
    s_eventHead = 0;
    s_eventCount = 0;
    s_nextEventId = 1;

#ifdef ARDUINO
    if (prefsBoot.begin("swm_boot", false)) {
        s_bootCount = prefsBoot.getUInt("boot_cnt", 0) + 1;
        prefsBoot.putUInt("boot_cnt", s_bootCount);
        prefsBoot.end();
    } else {
        s_bootCount = 1;
    }
#else
    s_bootCount = 1;
#endif
}

uint32_t eventsGetBoot() {
    return s_bootCount;
}

uint32_t eventsGetLastId() {
    EVT_LOCK();
    uint32_t last = (s_nextEventId > 1) ? (s_nextEventId - 1) : 0;
    EVT_UNLOCK();
    return last;
}

void eventsEmit(const char* code, int8_t tank, int8_t to, int16_t v, const char* r) {
    if (code == nullptr) return;

    EVT_LOCK();
    EventRecord rec;
    rec.id = s_nextEventId++;
    rec.boot = s_bootCount;
    rec.ts = (uint32_t)timeNowEpoch();
    rec.up = getUptimeSec();
    strncpy(rec.code, code, sizeof(rec.code) - 1);
    rec.code[sizeof(rec.code) - 1] = '\0';
    rec.tank = tank;
    rec.to = to;
    rec.v = v;
    if (r != nullptr) {
        strncpy(rec.r, r, sizeof(rec.r) - 1);
        rec.r[sizeof(rec.r) - 1] = '\0';
    } else {
        rec.r[0] = '\0';
    }

    s_eventRing[s_eventHead] = rec;
    s_eventHead = (s_eventHead + 1) % EVENT_RING_SIZE;
    if (s_eventCount < EVENT_RING_SIZE) {
        s_eventCount++;
    }
    EVT_UNLOCK();

#ifdef ARDUINO
    netNotifyStateChange();
#endif
}

size_t eventsCopySince(uint32_t sinceId, uint32_t clientBoot, EventRecord out[30]) {
    EVT_LOCK();
    size_t count = 0;
    size_t start = (s_eventHead + EVENT_RING_SIZE - s_eventCount) % EVENT_RING_SIZE;

    bool returnAll = (clientBoot != 0 && clientBoot != s_bootCount);

    for (size_t i = 0; i < s_eventCount; i++) {
        size_t idx = (start + i) % EVENT_RING_SIZE;
        if (returnAll || s_eventRing[idx].id > sinceId) {
            out[count++] = s_eventRing[idx];
            if (count >= 30) break;
        }
    }
    EVT_UNLOCK();
    return count;
}

void eventsInject(const char* code, int8_t tank, int8_t to, int16_t v, const char* r) {
    eventsEmit(code, tank, to, v, r);
}
