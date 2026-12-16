#ifndef SWM_CAL_API_H
#define SWM_CAL_API_H

#ifdef ARDUINO
#include <ESPAsyncWebServer.h>

void registerCalApi(AsyncWebServer& server);
#endif

#endif // SWM_CAL_API_H
