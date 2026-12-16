#ifndef SWM_LCD_UI_H
#define SWM_LCD_UI_H

#include <stdint.h>
#include <stdbool.h>
#include "control.h"

#define LCD_SCREEN_COUNT 4

// Initialize I2C LCD hardware (safe to call multiple times)
void lcdUiInit();

// Update LCD with latest state snapshot (non-blocking, rotates screens every 3 s,
// interrupts rotation on active alerts, never calls lcd.clear() during updates)
void lcdUiUpdate(const Snapshot& snap);

// Test/simulation time helpers
void lcdUiSetTimeMs(unsigned long nowMs);
void lcdUiUseRealTime();
uint8_t lcdUiCurrentScreen();

// Pure formatting helpers (output buffers are always 16 chars + NUL)
void lcdFormatPumpsLabel(uint8_t ds, bool gp, char out[5]);
void lcdFormatScreen(uint8_t screenIdx, const Snapshot& snap, char row0[17], char row1[17]);
bool lcdFormatAlert(const Snapshot& snap, char row0[17], char row1[17]);

#endif // SWM_LCD_UI_H
