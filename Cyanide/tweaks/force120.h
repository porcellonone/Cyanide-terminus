//
//  force120.h
//  Cyanide
//
//  120 Hz for apps, and for SpringBoard itself. Set up once; nothing keeps running.
//

#ifndef force120_h
#define force120_h

#include <stdbool.h>

// A 120 Hz screen, and an iOS that knows the setting.
bool force120_supported(void);

// Need an open SpringBoard session. Apps get it when they are opened, so the ones
// that are open keep what they have until they are closed.
bool force120_apply_in_session(bool apps, bool springboard);
bool force120_stop_in_session(void);

#endif /* force120_h */
