#ifndef SWM_RELAYS_H
#define SWM_RELAYS_H

#include <stdint.h>
#include <stdbool.h>

enum TankIndex : uint8_t {
    TANK_GROUND  = 0,
    TANK_RAIN    = 1,
    TANK_RECYCLE = 2
};

// Safe relay pin initialization (pre-loads OFF level before enabling OUTPUT)
void relayPinInit(uint8_t pin);

// Initialize all relay hardware pins safely at boot
void relaysInit();

// Directly control a tank relay (low-level)
void setRelay(int tank, bool on);

// Immediately shut off all relays (hardware level)
void allRelaysOff();

// Check if a specific tank relay is currently energized
bool isRelayOn(int tank);

// Safe output state machine (break-before-make for daily, power stagger for garden)
// Implements LOGIC_V2.md Section 3.4
void applyOutputs(int dailyWant, bool gardenWant);

// Query output state machine status
int getActiveDaily();      // TANK_GROUND (0), TANK_RAIN (1), or -1 (none)
bool isGardenPumpActive();  // true if Recycle pump energized

// Immediate shutdown for E-Stop
void relaysEmergencyStop();

// For testing / simulation
void relaysSetTimeMs(unsigned long nowMs);
void relaysUseRealTime();

#endif // SWM_RELAYS_H
