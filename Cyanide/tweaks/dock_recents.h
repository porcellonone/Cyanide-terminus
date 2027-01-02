//
//  dock_recents.h
//  Cyanide
//
//  Options of the iPad Dock tweak (floatingdock.h): how many recent apps it
//  shows, and whether it shows them and the App Library button at all. Applied
//  once; nothing runs afterwards.
//

#ifndef dock_recents_h
#define dock_recents_h

#import <stdbool.h>

enum { DOCK_RECENTS_MIN = 1, DOCK_RECENTS_MAX = 8, DOCK_RECENTS_DEFAULT = 3 };

// Both need an open SpringBoard session. Apply fails when there is no
// iPad-style Dock.
bool dockrecents_apply_in_session(long count, bool showRecents, bool showLibrary);
bool dockrecents_stop_in_session(void);
// The two switches are SpringBoard preferences and outlive a respring: true
// while one of them still has to be put back.
bool dockrecents_has_state(void);

#endif /* dock_recents_h */
