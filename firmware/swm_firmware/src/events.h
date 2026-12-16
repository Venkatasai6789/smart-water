#ifndef SWM_EVENTS_H
#define SWM_EVENTS_H

#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>

struct EventRecord {
    uint32_t id;
    uint32_t boot;
    uint32_t ts;
    uint32_t up;
    char code[24];
    int8_t tank; // 0..2, 3 soil, -1 none
    int8_t to;   // target tank or state (-1 none)
    int16_t v;   // numeric value (-1 none)
    char r[16];  // reason string ("LOW", "FAULT", "RECOVERED", "")
};

// Initialize event subsystem and increment NVS boot counter
void eventsInit();

// Boot counter
uint32_t eventsGetBoot();

// Last event ID
uint32_t eventsGetLastId();

// Push an event into the ring buffer
void eventsEmit(const char* code, int8_t tank = -1, int8_t to = -1, int16_t v = -1, const char* r = "");

// Fetch events since given ID.
// If clientBoot != current boot, returns ALL events in buffer for reboot recovery.
size_t eventsCopySince(uint32_t sinceId, uint32_t clientBoot, EventRecord out[30]);

// Testing / debug injection
void eventsInject(const char* code, int8_t tank = -1, int8_t to = -1, int16_t v = -1, const char* r = "");

#endif // SWM_EVENTS_H
