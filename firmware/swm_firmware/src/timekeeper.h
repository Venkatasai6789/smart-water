#ifndef SWM_TIMEKEEPER_H
#define SWM_TIMEKEEPER_H

#include <stdint.h>
#include <stdbool.h>

#ifdef ARDUINO
#include <Arduino.h>
#endif

void timekeeperInit();
void timekeeperSet(uint32_t epoch, int16_t tzMin);
uint32_t timeNowEpoch();
bool timeSynced();
int16_t timeGetTzMin();
bool timekeeperCheckMidnightRollover();

#ifndef ARDUINO
// Host test helper: override millis() source for deterministic unit tests
void timekeeperSetMockMillis(uint32_t nowMs);
#endif

#endif // SWM_TIMEKEEPER_H
