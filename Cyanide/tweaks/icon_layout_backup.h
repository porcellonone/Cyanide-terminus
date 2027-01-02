//
//  icon_layout_backup.h
//  Cyanide
//
//  Icon Layout Backup: SpringBoard saves the home screen's icon layout to a file
//  of ours each time an app opens or the device locks, also with Cyanide closed. After a
//  respring or restart nothing saves any more, so the file keeps the layout from
//  before, and the next run can put it back.
//
//  The idea is SBTweaker's Icon Layout Backup (after OwnGoalStudio's IconRestore).
//  It hooks SpringBoard's own saves; here an observer does it.
//

#ifndef icon_layout_backup_h
#define icon_layout_backup_h

#import <stdbool.h>

// All of these need an open SpringBoard session.

// Whether there is a saved layout to restore.
bool iconlayout_has_backup_in_session(void);

// Next to SpringBoard's own IconState.plist.
#define ICONLAYOUT_SAVED "/var/mobile/Library/SpringBoard/CyanideIconLayout.plist"
#define ICONLAYOUT_BEFORE_RESTORE "/var/mobile/Library/SpringBoard/CyanideIconLayoutBeforeRestore.plist"
#define ICONLAYOUT_IMPORTED "/var/mobile/Library/SpringBoard/CyanideIconLayoutImported.plist"

typedef enum {
    IconLayoutSaved = 0,
    IconLayoutBeforeRestore,
    IconLayoutImported,
} IconLayoutFile;

// Puts one of these layouts back. SpringBoard builds the home screen anew for it: the grid has to be
// set before, and everything else that changes the home screen comes after.
// On false nothing has moved, or the log says what happened.
bool iconlayout_restore_in_session(IconLayoutFile file);

// Saves the layout as it is now and, from here on, whenever an app opens or
// the device locks.
bool iconlayout_save_and_watch_in_session(void);

// No more saves. The files stay.
bool iconlayout_stop_in_session(void);

#endif /* icon_layout_backup_h */
