//
//  cc_listener.h
//  Cyanide
//
//  Control Center buttons that work without Cyanide: SpringBoard listens for them
//  and does it itself. Set up once; it sleeps until a button asks.
//

#ifndef cc_listener_h
#define cc_listener_h

#include <stdbool.h>

// What the buttons post (CyanideControls/LocationServicesControl.swift has the same
// names). While SpringBoard listens, the first one's state is CC_LISTENER_READY;
// notifyd drops it with SpringBoard.
#define CC_LISTENER_LOCATION_ON  "com.zeroxjf.ios-cyanide1.location.on"
#define CC_LISTENER_LOCATION_OFF "com.zeroxjf.ios-cyanide1.location.off"
#define CC_LISTENER_RESPRING     "com.zeroxjf.ios-cyanide1.respring"
#define CC_LISTENER_REBOOT       "com.zeroxjf.ios-cyanide1.reboot"
enum { CC_LISTENER_READY = 1 };

// Both need an open SpringBoard session.
bool cclistener_apply_in_session(void);
bool cclistener_stop_in_session(void);

#endif /* cc_listener_h */
