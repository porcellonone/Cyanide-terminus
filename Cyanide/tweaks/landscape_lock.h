//
//  landscape_lock.h
//  Cyanide
//
//  iOS's own rotation lock, in landscape. The Control Center button can only lock
//  an iPhone in portrait. iOS saves the lock itself: it stays after a respring or
//  restart, until it is turned off here or in Control Center.
//

#ifndef landscape_lock_h
#define landscape_lock_h

#include <stdbool.h>

typedef enum {
    LandscapeLockOff = 0,
    LandscapeLockTopLeft = 3,    // the top of the device points left
    LandscapeLockTopRight = 4,
} LandscapeLock;

// Needs an open SpringBoard session.
bool landscape_lock_set_in_session(LandscapeLock lock);

#endif /* landscape_lock_h */
