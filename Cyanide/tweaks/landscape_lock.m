//
//  landscape_lock.m
//  Cyanide
//
//  See landscape_lock.h.
//
//  -[SBOrientationLockManager lock:] takes any UIInterfaceOrientation, tells the
//  apps and saves it as lastLockedOrientation, which -restoreStateFromPrefs reads
//  when SpringBoard starts. -lock, behind the Control Center button, always passes
//  portrait on an iPhone. (SpringBoard of iOS 27.0.1, 24A446.)
//

#import "landscape_lock.h"
#import "remote_objc.h"
#import "../LogTextView.h"

#import <stdio.h>

bool landscape_lock_set_in_session(LandscapeLock lock)
{
    uint64_t cls = r_class("SBOrientationLockManager");
    uint64_t manager = r_is_objc_ptr(cls) ? r_msg2_main(cls, "sharedInstance", 0, 0, 0, 0) : 0;
    if (!r_is_objc_ptr(manager) || !r_responds(manager, "lock:") || !r_responds(manager, "unlock") ||
        !r_responds(manager, "isUserLocked") || !r_responds(manager, "userLockOrientation")) {
        log_user("[ROTATION] The rotation lock could not be reached on this iOS build. Nothing changed.\n");
        return false;
    }
    if (lock == LandscapeLockOff) r_msg2_main(manager, "unlock", 0, 0, 0, 0);
    else r_msg2_main(manager, "lock:", (uint64_t)lock, 0, 0, 0);

    bool locked = (r_msg2_main(manager, "isUserLocked", 0, 0, 0, 0) & 0xff) != 0;
    bool ok = r_last_main_ok();
    uint64_t orientation = r_msg2_main(manager, "userLockOrientation", 0, 0, 0, 0);
    ok = ok && r_last_main_ok() && locked == (lock != LandscapeLockOff) && (!locked || orientation == (uint64_t)lock);
    printf("[ROTATION] wanted=%d locked=%d orientation=%llu\n", (int)lock, locked, orientation);
    log_user("[ROTATION] %s\n", !ok ? "SpringBoard did not take the rotation lock."
                              : locked ? "Rotation is locked in landscape." : "The rotation lock is off.");
    return ok;
}
