#include "config.h"
#include "control.h"
#include "lcd_ui.h"
#include "net.h"
#include "serial_cli.h"
#include <Arduino.h>

static unsigned long lastControlTickMs = 0;

void setup() {
    Serial.begin(115200);
    delay(50);

    controlInit();
    lcdUiInit();
    netInit();
    serialCliInit();

    lastControlTickMs = millis();
}

void loop() {
    controlApplyQueued();
    serialCliTick();

    unsigned long now = millis();
    if (now - lastControlTickMs >= CONTROL_TICK_MS) {
        lastControlTickMs += CONTROL_TICK_MS;
        if (now - lastControlTickMs >= CONTROL_TICK_MS) {
            lastControlTickMs = now;
        }
        controlTick();
        lcdUiUpdate(controlSnapshot());
        netNotifyStateChange();
    }

    netLoop();
    delay(2);
}
