#ifndef SWM_NET_H
#define SWM_NET_H

#include <stdint.h>
#include <stdbool.h>

#ifndef SWM_DEFAULT_AP_PASS
#define SWM_DEFAULT_AP_PASS "SmartWater123"
#endif

void netInit();
void netLoop();
void netNotifyStateChange();

#endif // SWM_NET_H
