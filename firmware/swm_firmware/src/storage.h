#ifndef SWM_STORAGE_H
#define SWM_STORAGE_H

#include <stdint.h>
#include <stdbool.h>
#include "sensors.h"

struct UsageCounters {
    uint32_t useG;
    uint32_t useR;
    uint32_t useC;
    uint32_t dayIndex;
};

// Initialize non-volatile storage
void storageInit();

// Load calibration from NVS (falls back to defaults if not found)
void storageLoadCalibration(TankCal cal[3], SoilCal& soilCal);

// Save per-tank calibration to NVS
// Returns false if parameters violate safety (e.g. empty - full < MIN_CAL_SPAN_CM)
bool storageSaveTankCalibration(int tank, float emptyCm, float fullCm, bool calibrated);

// Save soil moisture calibration to NVS
bool storageSaveSoilCalibration(int dryRaw, int wetRaw, bool calibrated);

// Load and save daily usage counters
void storageLoadUsage(UsageCounters& usage);
void storageSaveUsage(const UsageCounters& usage);

// Host test helper (resets in-memory mock NVS on non-Arduino builds; no-op on device)
void storageResetMock();

#endif // SWM_STORAGE_H
