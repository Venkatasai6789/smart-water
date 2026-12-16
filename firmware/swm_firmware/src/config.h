#ifndef SWM_CONFIG_H
#define SWM_CONFIG_H

#include <stdint.h>

// ============================================================================
// Pin Map
// ============================================================================

// Ultrasonic Sensors (HC-SR04)
#define PIN_GROUND_TRIG        13
#define PIN_GROUND_ECHO        34  // Input-only pin

#define PIN_RAIN_TRIG          18
#define PIN_RAIN_ECHO          35  // Input-only pin

#define PIN_RECYCLE_TRIG       19
#define PIN_RECYCLE_ECHO       36  // Input-only pin

// Soil Moisture Sensor (ADC1, works alongside Wi-Fi)
#define PIN_SOIL               32

// Relays (Active-LOW, safe at boot)
#define PIN_RELAY_GROUND       25
#define PIN_RELAY_RAIN         26
#define PIN_RELAY_RECYCLE      27

// LCD 16x2 I2C
#define PIN_LCD_SDA            21
#define PIN_LCD_SCL            22
#define LCD_I2C_ADDR           0x27
#define LCD_COLS               16
#define LCD_ROWS               2

// ============================================================================
// Relay Polarity & Safety
// ============================================================================
#define RELAY_ACTIVE_LOW       true
#if RELAY_ACTIVE_LOW
#ifndef RELAY_ON
#define RELAY_ON               0  // LOW
#endif
#ifndef RELAY_OFF
#define RELAY_OFF              1  // HIGH
#endif
#else
#ifndef RELAY_ON
#define RELAY_ON               1  // HIGH
#endif
#ifndef RELAY_OFF
#define RELAY_OFF              0  // LOW
#endif
#endif

// ============================================================================
// Control Thresholds (docs/CONTRACT.md section 2.3)
// ============================================================================
constexpr float TANK_LOW_CUTOFF           = 10.0f;  // Tank becomes unusable below 10%
constexpr float TANK_RECOVER_AT           = 20.0f;  // Tank becomes usable again at >= 20%
constexpr float TANK_FULL_THRESHOLD       = 90.0f;  // Full alert & latch at >= 90%
constexpr float TANK_FULL_CLEAR_THRESHOLD = 85.0f;  // Full latch clears below 85%

constexpr float SOIL_DRY_THRESHOLD        = 35.0f;  // Garden demand starts at <= 35%
constexpr float SOIL_WET_THRESHOLD        = 55.0f;  // Garden demand stops at >= 55%

constexpr uint32_t MAX_GARDEN_RUN_SEC     = 600;    // 10 minutes maximum garden run
constexpr uint32_t GARDEN_COOLDOWN_SEC    = 1800;   // 30 minutes cooldown after timeout

// ============================================================================
// Timing & Operational Constants
// ============================================================================
constexpr unsigned long DAILY_SWITCH_GAP_MS    = 300;   // Break-before-make gap Ground <-> Rain
constexpr unsigned long POWER_STAGGER_MS       = 500;   // Motor start stagger
constexpr unsigned long HEARTBEAT_TIMEOUT_MS   = 30000; // Manual channels shut down after 30s
constexpr unsigned long SENSOR_FAULT_DEBOUNCE_MS = 10000; // Debounce before raising SENSOR_FAULT
constexpr unsigned long USAGE_SAVE_INTERVAL_MS = 300000; // Persist counters to NVS every 5 min
constexpr unsigned long CONTROL_TICK_MS        = 500;   // Control loop cadence (500 ms)
constexpr unsigned long ULTRASONIC_READ_GAP_MS = 100;   // Minimum gap between ultrasonic reads
constexpr unsigned long LCD_ROTATE_INTERVAL_MS = 3000;  // LCD screen rotation interval (3 s)

constexpr bool ALLOW_PARALLEL_PUMPS            = true;  // Daily & Garden can run simultaneously

// ============================================================================
// Sensor Limits & Defaults
// ============================================================================
constexpr float MIN_VALID_DISTANCE_CM    = 2.5f;   // Reject under 2.5 cm (HC-SR04 blind zone)
constexpr float MAX_VALID_DISTANCE_CM    = 100.0f; // Reject over 100 cm
constexpr unsigned long ECHO_TIMEOUT_US  = 12000;  // Pulse timeout (~205 cm round trip)

constexpr int SOIL_ADC_RAIL_LOW          = 20;     // Rail rejection low limit (<= 20)
constexpr int SOIL_ADC_RAIL_HIGH         = 4075;   // Rail rejection high limit (>= 4075)

constexpr float MIN_CAL_SPAN_CM          = 5.0f;   // emptyCm must exceed fullCm by >= 5 cm

constexpr int DEFAULT_SOIL_DRY_RAW       = 3000;   // Default raw ADC for dry air
constexpr int DEFAULT_SOIL_WET_RAW       = 1500;   // Default raw ADC for water

// ============================================================================
// Metadata
// ============================================================================
#define SWM_FW_VERSION         "2.0.0"
#define SWM_DEVICE_ID          "ESP32_SWM_01"
#define SWM_AP_SSID            "SmartWater_ESP32"
#define SWM_LCD_AP_LABEL       "SmartWater"

#endif // SWM_CONFIG_H
