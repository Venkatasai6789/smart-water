#ifndef SWM_SENSORS_H
#define SWM_SENSORS_H

#include <stdint.h>
#include <stdbool.h>

struct TankCal {
    float emptyCm;
    float fullCm;
    bool calibrated;
};

struct SoilCal {
    int dryRaw;
    int wetRaw;
    bool calibrated;
};

// Initialize sensor GPIOs and internal state
void sensorsInit();

// Set calibration parameters
void setTankCalibration(int tank, float emptyCm, float fullCm, bool calibrated);
void setSoilCalibration(int dryRaw, int wetRaw, bool calibrated);
TankCal getTankCalibration(int tank);
SoilCal getSoilCalibration();

// Periodic sensor sampling tick
void sensorsTick();

// Update usability and hysteresis status (called after level updates)
void updateSensorsState();

// Getters for live values
float getTankLevel(int tank);          // 0.0 - 100.0 %, or -1.0f on fault / uncalibrated
float getTankFloatLevel(int tank);     // Unrounded raw float percentage
int getTankDisplayLevel(int tank);     // Integer level with 3% / 97% zero-snap (or -1)
float getRawDistanceCm(int tank);      // Raw ultrasonic distance in cm, or -1.0f on fault
const char* getTankStatusStr(int tank);// "OK", "LOW", "FULL", "FAULT", "UNCAL"
bool isTankFull(int tank);             // Full latch (on at >= 90%, off below 85%)
bool isTankUsable(int tank);           // Usable (off below 10%, on at >= 20%)
bool isTankCalibrated(int tank);

int getSoilMoisture();                 // 0 - 100 %, or -1 on fault
int getSoilRaw();                      // Raw ADC reading (0 - 4095)
const char* getSoilStatusStr();        // "DRY", "OK", "WET", "FAULT"
bool isSoilSensorFault();

// Direct ping & read helpers (used by cal subsystem & tests)
float sensorsReadRawPing(int tank);
int sensorsReadRawSoil();

// Event detection queries (reports state transitions)
bool checkAndClearTankFullEvent(int tank);
bool checkAndClearTankLowEvent(int tank);
bool checkAndClearSensorFaultEvent(int tank); // tank 0..2, or 3 for soil

// Pure calculation functions (exposed for host unit tests)
float filterUltrasonicMedian3(const float samples[3], int validCount);
float filterUltrasonicMedian5(const float samples[5], int validCount);
float calculateTankPercent(float distanceCm, float emptyCm, float fullCm);
int filterSoilAverage10(const int samples[10], int validCount);
int calculateSoilPercent(int rawAdc, int dryRaw, int wetRaw);
bool computeTankUsability(float level, bool calibrated, bool& needInit, bool currentUsable);
bool computeFullLatch(float level, bool currentFull);

// Test/simulation helpers
void sensorsInjectTankDistance(int tank, float distanceCm);
void sensorsSimTankDistance(int tank, float distanceCm, unsigned long ttlMs = 60000UL);
void sensorsInjectSoilRaw(int rawAdc);
void sensorsSetTimeMs(unsigned long nowMs);
void sensorsUseRealTime();

#endif // SWM_SENSORS_H
