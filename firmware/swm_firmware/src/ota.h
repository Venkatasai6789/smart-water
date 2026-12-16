#ifndef SWM_OTA_H
#define SWM_OTA_H

#include <ESPAsyncWebServer.h>

void otaSetup(AsyncWebServer& server);
void otaLoop();

#endif // SWM_OTA_H
