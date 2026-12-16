#include "storage.h"
#include "config.h"

#ifdef ARDUINO
#include <Arduino.h>
#include <Preferences.h>
static Preferences prefsCal;
static Preferences prefsUse;
#else
// Host in-memory mock for Preferences (uncalibrated by default per Contract v1.1)
static TankCal mockTankCal[3] = {
    {0.0f, 0.0f, false},
    {0.0f, 0.0f, false},
    {0.0f, 0.0f, false}
};
static SoilCal mockSoilCal = {
    DEFAULT_SOIL_DRY_RAW,
    DEFAULT_SOIL_WET_RAW,
    false
};
static UsageCounters mockUsage = {0, 0, 0, 0};
#endif

void storageInit() {
    // Initialized on demand via begin()/end()
}

void storageLoadCalibration(TankCal cal[3], SoilCal& soilCal) {
#ifdef ARDUINO
    if (prefsCal.begin("swm_cal", true)) {
        const char* prefix[3] = {"g_", "r_", "c_"};
        for (int i = 0; i < 3; i++) {
            char kE[8], kF[8], kC[8];
            snprintf(kE, sizeof(kE), "%se", prefix[i]);
            snprintf(kF, sizeof(kF), "%sf", prefix[i]);
            snprintf(kC, sizeof(kC), "%sc", prefix[i]);

            cal[i].emptyCm = prefsCal.getFloat(kE, 0.0f);
            cal[i].fullCm = prefsCal.getFloat(kF, 0.0f);
            cal[i].calibrated = prefsCal.getBool(kC, false);
        }

        soilCal.dryRaw = prefsCal.getInt("s_dry", DEFAULT_SOIL_DRY_RAW);
        soilCal.wetRaw = prefsCal.getInt("s_wet", DEFAULT_SOIL_WET_RAW);
        soilCal.calibrated = prefsCal.getBool("s_cal", false);

        prefsCal.end();
    } else {
        // Uncalibrated defaults per Contract v1.1
        for (int i = 0; i < 3; i++) {
            cal[i].emptyCm = 0.0f;
            cal[i].fullCm = 0.0f;
            cal[i].calibrated = false;
        }
        soilCal.dryRaw = DEFAULT_SOIL_DRY_RAW;
        soilCal.wetRaw = DEFAULT_SOIL_WET_RAW;
        soilCal.calibrated = false;
    }
#else
    for (int i = 0; i < 3; i++) {
        cal[i] = mockTankCal[i];
    }
    soilCal = mockSoilCal;
#endif
}

bool storageSaveTankCalibration(int tank, float emptyCm, float fullCm, bool calibrated) {
    if (tank < 0 || tank >= 3) return false;
    // Contract 2.7: empty must exceed full by at least 5 cm
    if ((emptyCm - fullCm) < MIN_CAL_SPAN_CM) {
        return false;
    }

#ifdef ARDUINO
    if (!prefsCal.begin("swm_cal", false)) {
        return false;
    }
    const char* prefix[3] = {"g_", "r_", "c_"};
    char kE[8], kF[8], kC[8];
    snprintf(kE, sizeof(kE), "%se", prefix[tank]);
    snprintf(kF, sizeof(kF), "%sf", prefix[tank]);
    snprintf(kC, sizeof(kC), "%sc", prefix[tank]);

    prefsCal.putFloat(kE, emptyCm);
    prefsCal.putFloat(kF, fullCm);
    prefsCal.putBool(kC, calibrated);
    prefsCal.end();
#else
    mockTankCal[tank].emptyCm = emptyCm;
    mockTankCal[tank].fullCm = fullCm;
    mockTankCal[tank].calibrated = calibrated;
#endif
    return true;
}

bool storageSaveSoilCalibration(int dryRaw, int wetRaw, bool calibrated) {
    if (dryRaw <= SOIL_ADC_RAIL_LOW || dryRaw >= SOIL_ADC_RAIL_HIGH) return false;
    if (wetRaw <= SOIL_ADC_RAIL_LOW || wetRaw >= SOIL_ADC_RAIL_HIGH) return false;

#ifdef ARDUINO
    if (!prefsCal.begin("swm_cal", false)) {
        return false;
    }
    prefsCal.putInt("s_dry", dryRaw);
    prefsCal.putInt("s_wet", wetRaw);
    prefsCal.putBool("s_cal", calibrated);
    prefsCal.end();
#else
    mockSoilCal.dryRaw = dryRaw;
    mockSoilCal.wetRaw = wetRaw;
    mockSoilCal.calibrated = calibrated;
#endif
    return true;
}

void storageLoadUsage(UsageCounters& usage) {
#ifdef ARDUINO
    if (prefsUse.begin("swm_use", true)) {
        usage.useG = prefsUse.getUInt("use_g", 0);
        usage.useR = prefsUse.getUInt("use_r", 0);
        usage.useC = prefsUse.getUInt("use_c", 0);
        usage.dayIndex = prefsUse.getUInt("day_idx", 0);
        prefsUse.end();
    } else {
        usage.useG = 0;
        usage.useR = 0;
        usage.useC = 0;
        usage.dayIndex = 0;
    }
#else
    usage = mockUsage;
#endif
}

void storageSaveUsage(const UsageCounters& usage) {
#ifdef ARDUINO
    if (prefsUse.begin("swm_use", false)) {
        prefsUse.putUInt("use_g", usage.useG);
        prefsUse.putUInt("use_r", usage.useR);
        prefsUse.putUInt("use_c", usage.useC);
        prefsUse.putUInt("day_idx", usage.dayIndex);
        prefsUse.end();
    }
#else
    mockUsage = usage;
#endif
}

void storageResetMock() {
#ifndef ARDUINO
    for (int i = 0; i < 3; i++) {
        mockTankCal[i] = {0.0f, 0.0f, false};
    }
    mockSoilCal = {DEFAULT_SOIL_DRY_RAW, DEFAULT_SOIL_WET_RAW, false};
    mockUsage = {0, 0, 0, 0};
#endif
}
