#include "relays.h"
#include "config.h"

#ifdef ARDUINO
#include <Arduino.h>
#else
#include <chrono>
static inline unsigned long defaultHostMillis() {
    using namespace std::chrono;
    static auto start = steady_clock::now();
    return (unsigned long)duration_cast<milliseconds>(steady_clock::now() - start).count();
}
#define millis defaultHostMillis
#define digitalWrite(pin, val) do { (void)(pin); (void)(val); } while(0)
#define pinMode(pin, mode) do { (void)(pin); (void)(mode); } while(0)
#define OUTPUT 1
#endif

// Forward declaration of alert setter from control module
extern void setControlAlert(const char* alertText, const char* alertCode);

static const uint8_t RELAY_PINS[3] = {
    PIN_RELAY_GROUND,
    PIN_RELAY_RAIN,
    PIN_RELAY_RECYCLE
};

static bool relayState[3] = {false, false, false};
static int activeDaily = -1;       // Energized daily relay: 0, 1 or -1
static bool gardenOn = false;      // Energized recycle relay
static unsigned long lastRelayChange = 0;
static unsigned long injectedTimeMs = 0;
static bool hasInjectedTime = false;

static unsigned long nowMs() {
    if (hasInjectedTime) {
        return injectedTimeMs;
    }
    return millis();
}

void relaysSetTimeMs(unsigned long t) {
    hasInjectedTime = true;
    injectedTimeMs = t;
}

void relaysUseRealTime() {
    hasInjectedTime = false;
}

void relayPinInit(uint8_t pin) {
    // Pre-load OFF level before setting pin mode to OUTPUT (prevents boot glitches)
    digitalWrite(pin, RELAY_OFF);
    pinMode(pin, OUTPUT);
    digitalWrite(pin, RELAY_OFF);
}

void relaysInit() {
    for (int i = 0; i < 3; i++) {
        relayPinInit(RELAY_PINS[i]);
        relayState[i] = false;
    }
    activeDaily = -1;
    gardenOn = false;
    lastRelayChange = 0;
    hasInjectedTime = false;
    injectedTimeMs = 0;
}

void setRelay(int tank, bool on) {
    if (tank < 0 || tank >= 3) return;
    relayState[tank] = on;
    digitalWrite(RELAY_PINS[tank], on ? RELAY_ON : RELAY_OFF);
}

void allRelaysOff() {
    for (int i = 0; i < 3; i++) {
        setRelay(i, false);
    }
    activeDaily = -1;
    gardenOn = false;
}

bool isRelayOn(int tank) {
    if (tank < 0 || tank >= 3) return false;
    return relayState[tank];
}

int getActiveDaily() {
    return activeDaily;
}

bool isGardenPumpActive() {
    return gardenOn;
}

void relaysEmergencyStop() {
    allRelaysOff();
    lastRelayChange = nowMs();
}

// LOGIC_V2.md section 3.4
void applyOutputs(int dailyWant, bool gardenWant) {
    unsigned long now = nowMs();

    // ---- Daily channel: one of Ground/Rain, break-before-make ----
    if (dailyWant != activeDaily) {
        if (activeDaily != -1) {
            // 1) Turn the currently active pump OFF first
            setRelay(activeDaily, false);
            activeDaily = -1;
            lastRelayChange = now;
        } else if (now - lastRelayChange >= DAILY_SWITCH_GAP_MS) {
            // 2) Wait switch gap, then turn new pump ON
            if (dailyWant >= 0 && dailyWant < 2) {
                setRelay(dailyWant, true);
                activeDaily = dailyWant;
                lastRelayChange = now;
            }
        }
    }

    // ---- Garden channel: Recycle, independent of Daily ----
    if (!ALLOW_PARALLEL_PUMPS && activeDaily != -1) {
        if (gardenWant) {
            setControlAlert("GARDEN WAITS", "GARDEN_WAITS");
        }
        gardenWant = false;
    }

    if (gardenWant != gardenOn) {
        if (!gardenWant) {
            // Turn garden pump OFF immediately
            setRelay(TANK_RECYCLE, false);
            gardenOn = false;
            lastRelayChange = now;
        } else if (now - lastRelayChange >= POWER_STAGGER_MS) {
            // Stagger motor start: wait at least 500 ms after any relay action
            setRelay(TANK_RECYCLE, true);
            gardenOn = true;
            lastRelayChange = now;
        }
    }
}
