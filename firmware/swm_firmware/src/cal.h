#ifndef SWM_CAL_H
#define SWM_CAL_H

#include <stdint.h>
#include <stdbool.h>

struct TankCalData {
    float emptyCm;
    float fullCm;
    float heightCm;
    bool ok;
    uint32_t at;       // epoch seconds
    float spreadCm;
    float resPct;
};

struct SoilCalData {
    int dryRaw;
    int wetRaw;
    bool ok;
};

struct CalOpTankResult {
    int tank;
    float emptyCm;
    float fullCm;
    float spreadCm;
    int samples;
    float levelNow;
};

struct CalOpResult {
    bool ok;
    char err[24];
    int count;
    CalOpTankResult res[3];
};

// Initialize calibration subsystem, loads from NVS ("swm_cal")
void calInit();

// Accessors
TankCalData calGetTank(int tank);
SoilCalData calGetSoil();
bool calIsTankOk(int tank);
bool calIsSoilOk();
void calSave();

// Calibration operations per Contract v1.1
// Returns CalOpResult with ok=true or error code ("BUSY_CAL", "UNSTABLE", "BAD_MASK", etc.)
CalOpResult calTare(uint8_t mask);
CalOpResult calSetHeight(int tank, float heightCm);
CalOpResult calCaptureFull(uint8_t mask);
CalOpResult calSet(int tank, float emptyCm, float fullCm);
CalOpResult calReset(uint8_t mask);
CalOpResult calSetSoil(int dryRaw, int wetRaw);
CalOpResult calCaptureSoilDry();
CalOpResult calCaptureSoilWet();

// Pure math / helper functions (exposed for testing)
float calComputeMedian(float* sorted, int n);
float calComputeSpread80(float* sorted, int n);
float calComputeResolutionPct(float emptyCm, float fullCm);

#endif // SWM_CAL_H
