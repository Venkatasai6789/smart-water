#include "sensors.h"
#include "config.h"
#include "cal.h"
#include <string.h>
#include <math.h>

#ifdef ARDUINO
#include <Arduino.h>
#else
#include <chrono>
static inline unsigned long hostSensorMillis() {
    using namespace std::chrono;
    static auto start = steady_clock::now();
    return (unsigned long)duration_cast<milliseconds>(steady_clock::now() - start).count();
}
#define millis hostSensorMillis
#define digitalWrite(p, v) (void)0
#define pinMode(p, m) (void)0
#define delayMicroseconds(us) (void)0
#define delay(ms) (void)0
#define analogRead(p) 2410
#define pulseIn(p, v, t) 0
#define INPUT 0
#define OUTPUT 1
#endif

static const uint8_t TRIG_PINS[3] = {
    PIN_GROUND_TRIG,
    PIN_RAIN_TRIG,
    PIN_RECYCLE_TRIG
};

static const uint8_t ECHO_PINS[3] = {
    PIN_GROUND_ECHO,
    PIN_RAIN_ECHO,
    PIN_RECYCLE_ECHO
};

// Ultrasonic state
static float rawDistance[3] = {-1.0f, -1.0f, -1.0f};
static float tankFloatPct[3] = {-1.0f, -1.0f, -1.0f};
static float lastConfirmedDist[3] = {-1.0f, -1.0f, -1.0f};
static float pendingSpikeDist[3] = {-1.0f, -1.0f, -1.0f};
static int spikeCount[3] = {0, 0, 0};

static bool usable[3] = {false, false, false};
static bool needInit[3] = {true, true, true};
static bool fullLatched[3] = {false, false, false};

// Soil state
static int soilSamples[10];
static int soilSampleCount = 0;
static int soilRawValue = -1;
static int soilMoisturePct = -1;

// Timing & Sequencing
static int currentTankCycle = 0;
static unsigned long lastUltrasonicReadMs = 0;
static bool hasReadUltrasonic = false;
static unsigned long injectedTimeMs = 0;
static bool hasInjectedSensorTime = false;

static unsigned long sensorNowMs() {
    if (hasInjectedSensorTime) {
        return injectedTimeMs;
    }
    return millis();
}

void sensorsSetTimeMs(unsigned long nowMs) {
    hasInjectedSensorTime = true;
    injectedTimeMs = nowMs;
}

void sensorsUseRealTime() {
    hasInjectedSensorTime = false;
}

// Debounce and Event Tracking
static unsigned long sensorFaultStartMs[4] = {0, 0, 0, 0}; // 0..2 tank, 3 soil
static bool sensorFaultDebounced[4] = {false, false, false, false};

static bool eventPendingFull[3] = {false, false, false};
static bool prevFullLatched[3] = {false, false, false};

static bool eventPendingLow[3] = {false, false, false};
static bool prevUsable[3] = {false, false, false};

static bool eventPendingFault[4] = {false, false, false, false};
static bool prevFault[4] = {false, false, false, false};

// Injection state for host testing and timed serial simulation
static float injectedDistance[3] = {-999.0f, -999.0f, -999.0f};
static unsigned long injectedExpiryMs[3] = {0, 0, 0};
static int injectedSoil = -999;

void sensorsInjectTankDistance(int tank, float distanceCm) {
    if (tank >= 0 && tank < 3) {
        injectedDistance[tank] = distanceCm;
        injectedExpiryMs[tank] = 0;
    }
}

void sensorsSimTankDistance(int tank, float distanceCm, unsigned long ttlMs) {
    if (tank < 0 || tank >= 3) return;
    injectedDistance[tank] = distanceCm;
    if (distanceCm <= -900.0f) {
        injectedExpiryMs[tank] = 0;
    } else {
        unsigned long exp = sensorNowMs() + ttlMs;
        injectedExpiryMs[tank] = (exp == 0) ? 1 : exp;
    }
    lastConfirmedDist[tank] = -1.0f;
    spikeCount[tank] = 0;
}

void sensorsInjectSoilRaw(int rawAdc) {
    injectedSoil = rawAdc;
}

// Low-level hardware reading
static float readDistanceOnce(uint8_t trigPin, uint8_t echoPin) {
#ifdef ARDUINO
    digitalWrite(trigPin, LOW);
    delayMicroseconds(3);
    digitalWrite(trigPin, HIGH);
    delayMicroseconds(10);
    digitalWrite(trigPin, LOW);

    unsigned long pulseUs = pulseIn(echoPin, HIGH, ECHO_TIMEOUT_US);
    if (pulseUs == 0) {
        return -1.0f; // Timeout
    }
    float cm = (float)pulseUs * 0.0343f / 2.0f;
    if (cm < MIN_VALID_DISTANCE_CM || cm > MAX_VALID_DISTANCE_CM) {
        return -1.0f;
    }
    return cm;
#else
    (void)trigPin;
    (void)echoPin;
    return -1.0f;
#endif
}

static int readSoilRawAdc() {
#ifdef ARDUINO
    return analogRead(PIN_SOIL);
#else
    return -1;
#endif
}

float sensorsReadRawPing(int tank) {
    if (tank < 0 || tank >= 3) return -1.0f;
    if (injectedDistance[tank] > -900.0f) {
        return injectedDistance[tank];
    }
    return readDistanceOnce(TRIG_PINS[tank], ECHO_PINS[tank]);
}

int sensorsReadRawSoil() {
    if (injectedSoil > -900) {
        return injectedSoil;
    }
    return readSoilRawAdc();
}

// ----------------------------------------------------------------------------
// Pure calculation functions
// ----------------------------------------------------------------------------

static void sortArray(float* arr, int n) {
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

float filterUltrasonicMedian3(const float samples[3], int sampleCount) {
    if (sampleCount < 2) return -1.0f;
    float valid[3];
    int n = 0;
    int limit = (sampleCount < 3) ? sampleCount : 3;
    for (int i = 0; i < limit; i++) {
        if (samples[i] >= MIN_VALID_DISTANCE_CM && samples[i] <= MAX_VALID_DISTANCE_CM) {
            valid[n++] = samples[i];
        }
    }
    if (n < 2) return -1.0f;
    if (n == 2) return (valid[0] + valid[1]) * 0.5f;

    sortArray(valid, 3);
    return valid[1]; // Median of 3
}

float filterUltrasonicMedian5(const float samples[5], int sampleCount) {
    if (sampleCount < 2) return -1.0f;
    float valid[5];
    int n = 0;
    int limit = (sampleCount < 5) ? sampleCount : 5;
    for (int i = 0; i < limit; i++) {
        if (samples[i] >= MIN_VALID_DISTANCE_CM && samples[i] <= MAX_VALID_DISTANCE_CM) {
            valid[n++] = samples[i];
        }
    }
    if (n < 2) return -1.0f;
    sortArray(valid, n);
    if (n % 2 == 1) return valid[n / 2];
    return (valid[(n / 2) - 1] + valid[n / 2]) * 0.5f;
}

float calculateTankPercent(float distanceCm, float emptyCm, float fullCm) {
    if (distanceCm < 0.0f) return -1.0f;
    float span = emptyCm - fullCm;
    if (span < 3.0f) return -1.0f;

    float pct = (emptyCm - distanceCm) / span * 100.0f;
    if (pct < 0.0f) pct = 0.0f;
    if (pct > 100.0f) pct = 100.0f;
    return pct;
}

int filterSoilAverage10(const int samples[10], int count) {
    int sum = 0;
    int validCount = 0;
    for (int i = 0; i < count && i < 10; i++) {
        int s = samples[i];
        if (s > SOIL_ADC_RAIL_LOW && s < SOIL_ADC_RAIL_HIGH) {
            sum += s;
            validCount++;
        }
    }
    if (validCount < 3) return -1;
    return sum / validCount;
}

int calculateSoilPercent(int rawAdc, int dryRaw, int wetRaw) {
    if (rawAdc < 0) return -1;
    float span = (float)(wetRaw - dryRaw);
    if (fabsf(span) < 1.0f) return -1;

    float pct = ((float)(rawAdc - dryRaw) / span) * 100.0f;
    if (pct < 0.0f) pct = 0.0f;
    if (pct > 100.0f) pct = 100.0f;
    return (int)roundf(pct);
}

bool computeTankUsability(float level, bool calibrated, bool& needInitFlag, bool currentUsable) {
    if (level < 0.0f || !calibrated) {
        needInitFlag = true;
        return false;
    }
    if (needInitFlag) {
        needInitFlag = false;
        return (level >= TANK_LOW_CUTOFF);
    }
    if (currentUsable && level <= TANK_LOW_CUTOFF) {
        return false;
    }
    if (!currentUsable && level >= TANK_RECOVER_AT) {
        return true;
    }
    return currentUsable;
}

bool computeFullLatch(float level, bool currentFull) {
    if (level < 0.0f) return false;
    if (level >= TANK_FULL_THRESHOLD) return true;
    if (level < TANK_FULL_CLEAR_THRESHOLD) return false;
    return currentFull;
}

// ----------------------------------------------------------------------------
// Public API
// ----------------------------------------------------------------------------

void sensorsInit() {
    for (int t = 0; t < 3; t++) {
        pinMode(TRIG_PINS[t], OUTPUT);
        digitalWrite(TRIG_PINS[t], LOW);
        pinMode(ECHO_PINS[t], INPUT);

        rawDistance[t] = -1.0f;
        tankFloatPct[t] = -1.0f;
        lastConfirmedDist[t] = -1.0f;
        pendingSpikeDist[t] = -1.0f;
        spikeCount[t] = 0;
        usable[t] = false;
        needInit[t] = true;
        fullLatched[t] = false;
        prevFullLatched[t] = false;
        prevUsable[t] = false;
        sensorFaultStartMs[t] = 0;
        sensorFaultDebounced[t] = false;
        eventPendingFull[t] = false;
        eventPendingLow[t] = false;
        eventPendingFault[t] = false;
        prevFault[t] = false;
        injectedDistance[t] = -999.0f;
        injectedExpiryMs[t] = 0;
    }

    pinMode(PIN_SOIL, INPUT);
    for (int i = 0; i < 10; i++) {
        soilSamples[i] = -1;
    }
    soilSampleCount = 0;
    soilRawValue = -1;
    soilMoisturePct = -1;
    sensorFaultStartMs[3] = 0;
    sensorFaultDebounced[3] = false;
    eventPendingFault[3] = false;
    prevFault[3] = false;
    injectedSoil = -999;

    currentTankCycle = 0;
    lastUltrasonicReadMs = 0;
    hasReadUltrasonic = false;
    hasInjectedSensorTime = false;
    injectedTimeMs = 0;

    calInit();
}

void setTankCalibration(int tank, float emptyCm, float fullCm, bool calibrated) {
    if (tank < 0 || tank >= 3) return;
    if (calibrated) {
        calSet(tank, emptyCm, fullCm);
    } else {
        calReset(1 << tank);
    }
    needInit[tank] = true;
    if (!calibrated) {
        tankFloatPct[tank] = -1.0f;
        usable[tank] = false;
        fullLatched[tank] = false;
    }
}

void setSoilCalibration(int dryRaw, int wetRaw, bool calibrated) {
    if (calibrated) {
        calSetSoil(dryRaw, wetRaw);
    }
}

TankCal getTankCalibration(int tank) {
    TankCalData cd = calGetTank(tank);
    return {cd.emptyCm, cd.fullCm, cd.ok};
}

SoilCal getSoilCalibration() {
    SoilCalData sd = calGetSoil();
    return {sd.dryRaw, sd.wetRaw, sd.ok};
}

bool isTankCalibrated(int tank) {
    return calIsTankOk(tank);
}

void sensorsTick() {
    unsigned long now = sensorNowMs();
    if (hasReadUltrasonic && (now - lastUltrasonicReadMs < ULTRASONIC_READ_GAP_MS)) {
        return;
    }
    hasReadUltrasonic = true;
    lastUltrasonicReadMs = now;

    int t = currentTankCycle;
    float dist = -1.0f;

    if (injectedDistance[t] > -900.0f && injectedExpiryMs[t] != 0 &&
        (long)(now - injectedExpiryMs[t]) >= 0) {
        injectedDistance[t] = -999.0f;
        injectedExpiryMs[t] = 0;
        lastConfirmedDist[t] = -1.0f;
        spikeCount[t] = 0;
    }

    if (injectedDistance[t] > -900.0f) {
        dist = injectedDistance[t];
    } else {
        // Collect 5 pings with median filter
        float samples[5];
        int n = 0;
        for (int i = 0; i < 5; i++) {
            float s = readDistanceOnce(TRIG_PINS[t], ECHO_PINS[t]);
            if (s >= MIN_VALID_DISTANCE_CM && s <= MAX_VALID_DISTANCE_CM) {
                samples[n++] = s;
            }
            if (i < 4) {
#ifdef ARDUINO
                delay(12);
#endif
            }
        }
        dist = filterUltrasonicMedian5(samples, n);
    }

    // Spike guard: jumps > 3.0 cm must be held for 2 consecutive cycles
    if (dist >= 0.0f) {
        if (lastConfirmedDist[t] < 0.0f) {
            lastConfirmedDist[t] = dist;
            spikeCount[t] = 0;
        } else if (fabsf(dist - lastConfirmedDist[t]) > 3.0f) {
            if (spikeCount[t] >= 2 && fabsf(dist - pendingSpikeDist[t]) < 1.0f) {
                lastConfirmedDist[t] = dist;
                spikeCount[t] = 0;
            } else {
                pendingSpikeDist[t] = dist;
                spikeCount[t]++;
                dist = lastConfirmedDist[t]; // suppress spike
            }
        } else {
            lastConfirmedDist[t] = dist;
            spikeCount[t] = 0;
        }
    }

    rawDistance[t] = dist;
    TankCalData cal = calGetTank(t);

    if (dist >= 0.0f && cal.ok) {
        float rawPct = calculateTankPercent(dist, cal.emptyCm, cal.fullCm);
        if (rawPct < 0.0f) {
            tankFloatPct[t] = -1.0f;
        } else if (tankFloatPct[t] < 0.0f) {
            tankFloatPct[t] = rawPct;
        } else {
            // EMA smoothing with alpha = 0.35
            tankFloatPct[t] = 0.35f * rawPct + 0.65f * tankFloatPct[t];
        }
    } else {
        tankFloatPct[t] = -1.0f;
    }

    currentTankCycle = (currentTankCycle + 1) % 3;

    // Soil reading
    for (int i = 0; i < 10; i++) {
        soilSamples[i] = (injectedSoil > -900) ? injectedSoil : readSoilRawAdc();
    }
    soilSampleCount = 10;

    int avgSoil = filterSoilAverage10(soilSamples, 10);
    soilRawValue = avgSoil;

    SoilCalData soilCal = calGetSoil();
    if (avgSoil >= 0 && soilCal.ok) {
        soilMoisturePct = calculateSoilPercent(avgSoil, soilCal.dryRaw, soilCal.wetRaw);
    } else {
        soilMoisturePct = -1;
    }

    updateSensorsState();
}

void updateSensorsState() {
    unsigned long now = sensorNowMs();

    for (int t = 0; t < 3; t++) {
        float l = tankFloatPct[t];
        bool isCal = calIsTankOk(t);

        usable[t] = computeTankUsability(l, isCal, needInit[t], usable[t]);
        fullLatched[t] = computeFullLatch(l, fullLatched[t]);

        if (fullLatched[t] && !prevFullLatched[t]) {
            eventPendingFull[t] = true;
        }
        prevFullLatched[t] = fullLatched[t];

        if (!usable[t] && prevUsable[t] && l >= 0.0f) {
            eventPendingLow[t] = true;
        }
        prevUsable[t] = usable[t];

        // Uncalibrated tanks with valid ultrasonic pings report UNCAL rather than SENSOR_FAULT.
        bool isFault = isCal ? (l < 0.0f) : (rawDistance[t] < 0.0f);
        if (isFault) {
            if (sensorFaultStartMs[t] == 0) {
                sensorFaultStartMs[t] = now;
            } else if (now - sensorFaultStartMs[t] >= SENSOR_FAULT_DEBOUNCE_MS) {
                sensorFaultDebounced[t] = true;
            }
        } else {
            sensorFaultStartMs[t] = 0;
            sensorFaultDebounced[t] = false;
        }

        if (sensorFaultDebounced[t] && !prevFault[t]) {
            eventPendingFault[t] = true;
        }
        prevFault[t] = sensorFaultDebounced[t];
    }

    bool isSoilFault = (soilMoisturePct < 0 || !calIsSoilOk());
    if (isSoilFault) {
        if (sensorFaultStartMs[3] == 0) {
            sensorFaultStartMs[3] = now;
        } else if (now - sensorFaultStartMs[3] >= SENSOR_FAULT_DEBOUNCE_MS) {
            sensorFaultDebounced[3] = true;
        }
    } else {
        sensorFaultStartMs[3] = 0;
        sensorFaultDebounced[3] = false;
    }

    if (sensorFaultDebounced[3] && !prevFault[3]) {
        eventPendingFault[3] = true;
    }
    prevFault[3] = sensorFaultDebounced[3];
}

float getTankLevel(int tank) {
    if (tank < 0 || tank >= 3) return -1.0f;
    return tankFloatPct[tank];
}

float getTankFloatLevel(int tank) {
    if (tank < 0 || tank >= 3) return -1.0f;
    return tankFloatPct[tank];
}

int getTankDisplayLevel(int tank) {
    if (tank < 0 || tank >= 3) return -1;
    if (!calIsTankOk(tank)) return -1;
    float l = tankFloatPct[tank];
    if (l < 0.0f) return -1;
    if (l <= 3.0f) return 0;
    if (l >= 97.0f) return 100;
    return (int)roundf(l);
}

float getRawDistanceCm(int tank) {
    if (tank < 0 || tank >= 3) return -1.0f;
    return rawDistance[tank];
}

const char* getTankStatusStr(int tank) {
    if (tank < 0 || tank >= 3) return "FAULT";
    if (!calIsTankOk(tank)) return "UNCAL";
    if (tankFloatPct[tank] < 0.0f) return "FAULT";
    if (fullLatched[tank]) return "FULL";
    if (!usable[tank]) return "LOW";
    return "OK";
}

bool isTankFull(int tank) {
    if (tank < 0 || tank >= 3) return false;
    return fullLatched[tank];
}

bool isTankUsable(int tank) {
    if (tank < 0 || tank >= 3) return false;
    return usable[tank];
}

int getSoilMoisture() {
    return soilMoisturePct;
}

int getSoilRaw() {
    return soilRawValue;
}

const char* getSoilStatusStr() {
    if (soilMoisturePct < 0 || !calIsSoilOk()) return "FAULT";
    if (soilMoisturePct <= 35) return "DRY";
    if (soilMoisturePct >= 55) return "WET";
    return "OK";
}

bool isSoilSensorFault() {
    return sensorFaultDebounced[3];
}

bool checkAndClearTankFullEvent(int tank) {
    if (tank < 0 || tank >= 3) return false;
    if (eventPendingFull[tank]) {
        eventPendingFull[tank] = false;
        return true;
    }
    return false;
}

bool checkAndClearTankLowEvent(int tank) {
    if (tank < 0 || tank >= 3) return false;
    if (eventPendingLow[tank]) {
        eventPendingLow[tank] = false;
        return true;
    }
    return false;
}

bool checkAndClearSensorFaultEvent(int tank) {
    if (tank < 0 || tank >= 4) return false;
    if (eventPendingFault[tank]) {
        eventPendingFault[tank] = false;
        return true;
    }
    return false;
}
