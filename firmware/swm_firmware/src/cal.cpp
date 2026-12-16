#include "cal.h"
#include "config.h"
#include "sensors.h"
#include "relays.h"
#include "timekeeper.h"
#include <string.h>
#include <math.h>

#ifdef ARDUINO
#include <Arduino.h>
#include <Preferences.h>
static Preferences prefsCal;
#else
#include <chrono>
static inline unsigned long hostCalMillis() {
    using namespace std::chrono;
    static auto start = steady_clock::now();
    return (unsigned long)duration_cast<milliseconds>(steady_clock::now() - start).count();
}
#define millis hostCalMillis
#define delay(ms) (void)0
#endif

static TankCalData s_tankCal[3] = {
    {0.0f, 0.0f, 0.0f, false, 0, 0.0f, 0.0f},
    {0.0f, 0.0f, 0.0f, false, 0, 0.0f, 0.0f},
    {0.0f, 0.0f, 0.0f, false, 0, 0.0f, 0.0f}
};

static SoilCalData s_soilCal = {
    DEFAULT_SOIL_DRY_RAW,
    DEFAULT_SOIL_WET_RAW,
    false
};

static void sortFloats(float* arr, int n) {
    for (int i = 0; i < n - 1; i++) {
        for (int j = 0; j < n - i - 1; j++) {
            if (arr[j] > arr[j + 1]) {
                float tmp = arr[j];
                arr[j] = arr[j + 1];
                arr[j + 1] = tmp;
            }
        }
    }
}

float calComputeMedian(float* sorted, int n) {
    if (n <= 0) return -1.0f;
    if (n % 2 == 1) {
        return sorted[n / 2];
    }
    return (sorted[(n / 2) - 1] + sorted[n / 2]) * 0.5f;
}

float calComputeSpread80(float* sorted, int n) {
    if (n < 5) return 0.0f;
    // 10th percentile index to 90th percentile index
    int idxLow = (int)floorf((float)n * 0.10f);
    int idxHigh = (int)ceilf((float)n * 0.90f) - 1;
    if (idxLow < 0) idxLow = 0;
    if (idxHigh >= n) idxHigh = n - 1;
    if (idxHigh < idxLow) idxHigh = idxLow;
    return sorted[idxHigh] - sorted[idxLow];
}

float calComputeResolutionPct(float emptyCm, float fullCm) {
    float span = emptyCm - fullCm;
    if (span <= 0.1f) return 100.0f;
    // Ultrasonic resolution ~0.3 cm step
    return (0.3f / span) * 100.0f;
}

static void updateTankDerived(int t) {
    if (t < 0 || t >= 3) return;
    float span = s_tankCal[t].emptyCm - s_tankCal[t].fullCm;
    s_tankCal[t].heightCm = span > 0.0f ? span : 0.0f;
    s_tankCal[t].resPct = calComputeResolutionPct(s_tankCal[t].emptyCm, s_tankCal[t].fullCm);
    s_tankCal[t].ok = (s_tankCal[t].emptyCm > 0.0f && span >= 3.0f && s_tankCal[t].fullCm >= 2.0f);
}

void calInit() {
#ifdef ARDUINO
    if (prefsCal.begin("swm_cal", false)) {
        const char* prefix[3] = {"g_", "r_", "c_"};
        for (int i = 0; i < 3; i++) {
            char kE[12], kF[12], kC[12], kA[12], kS[12];
            snprintf(kE, sizeof(kE), "%se", prefix[i]);
            snprintf(kF, sizeof(kF), "%sf", prefix[i]);
            snprintf(kC, sizeof(kC), "%sc", prefix[i]);
            snprintf(kA, sizeof(kA), "%sat", prefix[i]);
            snprintf(kS, sizeof(kS), "%ssp", prefix[i]);

            s_tankCal[i].emptyCm = prefsCal.getFloat(kE, 0.0f);
            s_tankCal[i].fullCm = prefsCal.getFloat(kF, 0.0f);
            s_tankCal[i].ok = prefsCal.getBool(kC, false);
            s_tankCal[i].at = prefsCal.getUInt(kA, 0);
            s_tankCal[i].spreadCm = prefsCal.getFloat(kS, 0.0f);
            updateTankDerived(i);
        }

        s_soilCal.dryRaw = prefsCal.getInt("s_dry", DEFAULT_SOIL_DRY_RAW);
        s_soilCal.wetRaw = prefsCal.getInt("s_wet", DEFAULT_SOIL_WET_RAW);
        s_soilCal.ok = prefsCal.getBool("s_cal", false);

        prefsCal.end();
    }
#else
    for (int i = 0; i < 3; i++) {
        s_tankCal[i] = {0.0f, 0.0f, 0.0f, false, 0, 0.0f, 0.0f};
        updateTankDerived(i);
    }
    s_soilCal = {DEFAULT_SOIL_DRY_RAW, DEFAULT_SOIL_WET_RAW, false};
#endif
}

void calSave() {
#ifdef ARDUINO
    if (prefsCal.begin("swm_cal", false)) {
        const char* prefix[3] = {"g_", "r_", "c_"};
        for (int i = 0; i < 3; i++) {
            char kE[12], kF[12], kC[12], kA[12], kS[12];
            snprintf(kE, sizeof(kE), "%se", prefix[i]);
            snprintf(kF, sizeof(kF), "%sf", prefix[i]);
            snprintf(kC, sizeof(kC), "%sc", prefix[i]);
            snprintf(kA, sizeof(kA), "%sat", prefix[i]);
            snprintf(kS, sizeof(kS), "%ssp", prefix[i]);

            prefsCal.putFloat(kE, s_tankCal[i].emptyCm);
            prefsCal.putFloat(kF, s_tankCal[i].fullCm);
            prefsCal.putBool(kC, s_tankCal[i].ok);
            prefsCal.putUInt(kA, s_tankCal[i].at);
            prefsCal.putFloat(kS, s_tankCal[i].spreadCm);
        }

        prefsCal.putInt("s_dry", s_soilCal.dryRaw);
        prefsCal.putInt("s_wet", s_soilCal.wetRaw);
        prefsCal.putBool("s_cal", s_soilCal.ok);

        prefsCal.end();
    }
#endif
}

TankCalData calGetTank(int tank) {
    if (tank < 0 || tank >= 3) return {0.0f, 0.0f, 0.0f, false, 0, 0.0f, 0.0f};
    return s_tankCal[tank];
}

SoilCalData calGetSoil() {
    return s_soilCal;
}

bool calIsTankOk(int tank) {
    if (tank < 0 || tank >= 3) return false;
    return s_tankCal[tank].ok;
}

bool calIsSoilOk() {
    return s_soilCal.ok;
}

static bool isPumpActive() {
    return (getActiveDaily() != -1 || isGardenPumpActive());
}

CalOpResult calTare(uint8_t mask) {
    CalOpResult result;
    memset(&result, 0, sizeof(result));

    if (isPumpActive()) {
        result.ok = false;
        strncpy(result.err, "BUSY_CAL", sizeof(result.err) - 1);
        return result;
    }

    if (mask == 0 || mask > 7) {
        result.ok = false;
        strncpy(result.err, "BAD_MASK", sizeof(result.err) - 1);
        return result;
    }

    float valid[21];

    for (int t = 0; t < 3; t++) {
        if ((mask & (1 << t)) == 0) continue;

        int validCount = 0;
        int noEchoCount = 0;
        int outOfRangeCount = 0;
        for (int s = 0; s < 21; s++) {
            float d = sensorsReadRawPing(t);
            if (d < 0.0f) {
                noEchoCount++;
            } else if (d < MIN_VALID_DISTANCE_CM || d > MAX_VALID_DISTANCE_CM) {
                outOfRangeCount++;
            } else {
                valid[validCount++] = d;
            }
            if (s < 20) {
                delay(100);
            }
        }

        if (validCount < 15) {
            result.ok = false;
            strncpy(result.err, (outOfRangeCount > noEchoCount) ? "OUT_OF_RANGE" : "NO_ECHO", sizeof(result.err) - 1);
            return result;
        }

        sortFloats(valid, validCount);
        float med = calComputeMedian(valid, validCount);
        float spread = calComputeSpread80(valid, validCount);

        if (spread > 0.6f) {
            result.ok = false;
            strncpy(result.err, "UNSTABLE", sizeof(result.err) - 1);
            return result;
        }

        s_tankCal[t].emptyCm = roundf(med * 100.0f) / 100.0f;
        s_tankCal[t].spreadCm = roundf(spread * 100.0f) / 100.0f;
        s_tankCal[t].at = (uint32_t)timeNowEpoch();
        updateTankDerived(t);

        CalOpTankResult item;
        item.tank = t;
        item.emptyCm = s_tankCal[t].emptyCm;
        item.fullCm = s_tankCal[t].fullCm;
        item.spreadCm = s_tankCal[t].spreadCm;
        item.samples = validCount;
        item.levelNow = 0.0f;
        result.res[result.count++] = item;
    }

    calSave();
    result.ok = true;
    return result;
}

CalOpResult calSetHeight(int tank, float heightCm) {
    CalOpResult result;
    memset(&result, 0, sizeof(result));

    if (isPumpActive()) {
        result.ok = false;
        strncpy(result.err, "BUSY_CAL", sizeof(result.err) - 1);
        return result;
    }

    if (tank < 0 || tank >= 3) {
        result.ok = false;
        strncpy(result.err, "BAD_VALUE", sizeof(result.err) - 1);
        return result;
    }

    if (s_tankCal[tank].emptyCm <= 0.0f) {
        result.ok = false;
        strncpy(result.err, "NOT_TARED", sizeof(result.err) - 1);
        return result;
    }

    if (heightCm < 3.0f) {
        result.ok = false;
        strncpy(result.err, "HEIGHT_TOO_SMALL", sizeof(result.err) - 1);
        return result;
    }

    float fullD = s_tankCal[tank].emptyCm - heightCm;
    if (fullD < 2.5f) {
        result.ok = false;
        strncpy(result.err, "FULL_TOO_CLOSE", sizeof(result.err) - 1);
        return result;
    }

    s_tankCal[tank].fullCm = roundf(fullD * 100.0f) / 100.0f;
    s_tankCal[tank].at = (uint32_t)timeNowEpoch();
    updateTankDerived(tank);
    calSave();

    CalOpTankResult item;
    item.tank = tank;
    item.emptyCm = s_tankCal[tank].emptyCm;
    item.fullCm = s_tankCal[tank].fullCm;
    item.spreadCm = s_tankCal[tank].spreadCm;
    item.samples = 0;
    item.levelNow = 0.0f;
    result.res[result.count++] = item;

    result.ok = true;
    return result;
}

CalOpResult calCaptureFull(uint8_t mask) {
    CalOpResult result;
    memset(&result, 0, sizeof(result));

    if (isPumpActive()) {
        result.ok = false;
        strncpy(result.err, "BUSY_CAL", sizeof(result.err) - 1);
        return result;
    }

    if (mask == 0 || mask > 7) {
        result.ok = false;
        strncpy(result.err, "BAD_MASK", sizeof(result.err) - 1);
        return result;
    }

    float valid[21];

    for (int t = 0; t < 3; t++) {
        if ((mask & (1 << t)) == 0) continue;

        int validCount = 0;
        int noEchoCount = 0;
        int outOfRangeCount = 0;
        for (int s = 0; s < 21; s++) {
            float d = sensorsReadRawPing(t);
            if (d < 0.0f) {
                noEchoCount++;
            } else if (d < MIN_VALID_DISTANCE_CM || d > MAX_VALID_DISTANCE_CM) {
                outOfRangeCount++;
            } else {
                valid[validCount++] = d;
            }
            if (s < 20) delay(100);
        }

        if (validCount < 15) {
            result.ok = false;
            strncpy(result.err, (outOfRangeCount > noEchoCount) ? "OUT_OF_RANGE" : "NO_ECHO", sizeof(result.err) - 1);
            return result;
        }

        sortFloats(valid, validCount);
        float med = calComputeMedian(valid, validCount);
        float spread = calComputeSpread80(valid, validCount);

        if (spread > 0.6f) {
            result.ok = false;
            strncpy(result.err, "UNSTABLE", sizeof(result.err) - 1);
            return result;
        }

        if (med < 2.5f) {
            result.ok = false;
            strncpy(result.err, "FULL_TOO_CLOSE", sizeof(result.err) - 1);
            return result;
        }

        if (s_tankCal[t].emptyCm > 0.0f && (s_tankCal[t].emptyCm - med) < 3.0f) {
            result.ok = false;
            strncpy(result.err, "HEIGHT_TOO_SMALL", sizeof(result.err) - 1);
            return result;
        }

        s_tankCal[t].fullCm = roundf(med * 100.0f) / 100.0f;
        s_tankCal[t].spreadCm = roundf(spread * 100.0f) / 100.0f;
        s_tankCal[t].at = (uint32_t)timeNowEpoch();
        updateTankDerived(t);

        CalOpTankResult item;
        item.tank = t;
        item.emptyCm = s_tankCal[t].emptyCm;
        item.fullCm = s_tankCal[t].fullCm;
        item.spreadCm = s_tankCal[t].spreadCm;
        item.samples = validCount;
        item.levelNow = 100.0f;
        result.res[result.count++] = item;
    }

    calSave();
    result.ok = true;
    return result;
}

CalOpResult calSet(int tank, float emptyCm, float fullCm) {
    CalOpResult result;
    memset(&result, 0, sizeof(result));

    if (isPumpActive()) {
        result.ok = false;
        strncpy(result.err, "BUSY_CAL", sizeof(result.err) - 1);
        return result;
    }

    if (tank < 0 || tank >= 3) {
        result.ok = false;
        strncpy(result.err, "BAD_VALUE", sizeof(result.err) - 1);
        return result;
    }

    if (emptyCm - fullCm < 3.0f) {
        result.ok = false;
        strncpy(result.err, "HEIGHT_TOO_SMALL", sizeof(result.err) - 1);
        return result;
    }

    if (fullCm < 2.5f) {
        result.ok = false;
        strncpy(result.err, "FULL_TOO_CLOSE", sizeof(result.err) - 1);
        return result;
    }

    s_tankCal[tank].emptyCm = roundf(emptyCm * 100.0f) / 100.0f;
    s_tankCal[tank].fullCm = roundf(fullCm * 100.0f) / 100.0f;
    s_tankCal[tank].at = (uint32_t)timeNowEpoch();
    updateTankDerived(tank);
    calSave();

    CalOpTankResult item;
    item.tank = tank;
    item.emptyCm = s_tankCal[tank].emptyCm;
    item.fullCm = s_tankCal[tank].fullCm;
    item.spreadCm = s_tankCal[tank].spreadCm;
    item.samples = 0;
    item.levelNow = 0.0f;
    result.res[result.count++] = item;

    result.ok = true;
    return result;
}

CalOpResult calReset(uint8_t mask) {
    CalOpResult result;
    memset(&result, 0, sizeof(result));

    if (isPumpActive()) {
        result.ok = false;
        strncpy(result.err, "BUSY_CAL", sizeof(result.err) - 1);
        return result;
    }

    for (int t = 0; t < 3; t++) {
        if ((mask & (1 << t)) != 0) {
            s_tankCal[t].ok = false;
            s_tankCal[t].emptyCm = 0.0f;
            s_tankCal[t].fullCm = 0.0f;
            s_tankCal[t].heightCm = 0.0f;
            s_tankCal[t].spreadCm = 0.0f;
            s_tankCal[t].at = 0;
            s_tankCal[t].resPct = 0.0f;
        }
    }

    calSave();
    result.ok = true;
    return result;
}

CalOpResult calSetSoil(int dryRaw, int wetRaw) {
    CalOpResult result;
    memset(&result, 0, sizeof(result));

    if (dryRaw <= SOIL_ADC_RAIL_LOW || dryRaw >= SOIL_ADC_RAIL_HIGH ||
        wetRaw <= SOIL_ADC_RAIL_LOW || wetRaw >= SOIL_ADC_RAIL_HIGH ||
        abs(dryRaw - wetRaw) < 100) {
        result.ok = false;
        strncpy(result.err, "BAD_VALUE", sizeof(result.err) - 1);
        return result;
    }

    s_soilCal.dryRaw = dryRaw;
    s_soilCal.wetRaw = wetRaw;
    s_soilCal.ok = true;
    calSave();

    result.ok = true;
    return result;
}

CalOpResult calCaptureSoilDry() {
    CalOpResult result;
    memset(&result, 0, sizeof(result));

    int raw = sensorsReadRawSoil();
    if (raw <= SOIL_ADC_RAIL_LOW || raw >= SOIL_ADC_RAIL_HIGH) {
        result.ok = false;
        strncpy(result.err, "SENSOR_FAULT", sizeof(result.err) - 1);
        return result;
    }

    s_soilCal.dryRaw = raw;
    s_soilCal.ok = true;
    calSave();

    result.ok = true;
    return result;
}

CalOpResult calCaptureSoilWet() {
    CalOpResult result;
    memset(&result, 0, sizeof(result));

    int raw = sensorsReadRawSoil();
    if (raw <= SOIL_ADC_RAIL_LOW || raw >= SOIL_ADC_RAIL_HIGH) {
        result.ok = false;
        strncpy(result.err, "SENSOR_FAULT", sizeof(result.err) - 1);
        return result;
    }

    s_soilCal.wetRaw = raw;
    s_soilCal.ok = true;
    calSave();

    result.ok = true;
    return result;
}
