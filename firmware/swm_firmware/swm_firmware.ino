#include "src/config.h"
#include "src/control.h"
#include "src/lcd_ui.h"
#include "src/net.h"

static unsigned long lastControlTickMs = 0;

void setup() {
    Serial.begin(115200);
    delay(50);

    controlInit();
    lcdUiInit();
    netInit();

    lastControlTickMs = millis();
}

void loop() {
    controlApplyQueued();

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
