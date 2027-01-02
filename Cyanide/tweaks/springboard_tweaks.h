//
//  springboard_tweaks.h
//

#ifndef springboard_tweaks_h
#define springboard_tweaks_h

#import <stdbool.h>
#import <stdint.h>

bool springboard_tweak_disable_app_library_in_session(void);
bool springboard_tweak_disable_icon_fly_in_in_session(void);
bool springboard_tweak_zero_wake_animation_in_session(void);
bool springboard_tweak_zero_backlight_fade_in_session(void);
bool springboard_tweak_double_tap_to_lock_in_session(void);
// Sizes the Home Screen tap catchers to their pages again; run after layout.
bool springboard_tweak_double_tap_refit_in_session(void);
// Diagnostic, changes nothing: logs per Home Screen page whether the tap
// catcher is still there and whether taps reach it ([LOCKCHECK]).
void springboard_tweak_double_tap_check_in_session(const char *when);
// No blue "new" dot next to the names of newly installed or updated apps:
// clears the existing ones (SpringBoard's own clear, which also drops their
// stored state) and makes SBApplication report none until the next respring.
bool springboard_tweak_hide_new_app_dots_in_session(void);
// No glass or blur behind the dock's icons, until the next respring. On iOS 27
// the icons sit inside the glass view, so they move to a plain one that takes
// its place; before that the background is a separate view and is hidden.
bool springboard_tweak_hide_dock_background_in_session(void);
// After that one: a color where the background was. Red, green, blue and
// opacity, 0 to 1; NULL for none.
bool springboard_tweak_color_dock_in_session(const double *rgba);
// No page dots on the Home Screen, until the next respring. Only the dots: the
// control around them stays, because the Search button's tap goes through it.
// showSlider keeps the control's glass background on screen, as it is while the
// Home Screen is edited.
bool springboard_tweak_hide_page_dots_in_session(bool showSlider);
// No Today View (widgets) page left of the first Home Screen page, until the
// next respring. The Lock Screen's own one stays.
bool springboard_tweak_disable_today_view_in_session(void);
// The Home Screen pages have moved by one because of it since the last call.
bool springboard_tweak_today_view_moved_pages(void);
// Going home from an app opened in Spotlight shows the Home Screen, not the
// search again, until the next respring. iPhone only: iPads never return to it.
bool springboard_tweak_no_spotlight_return_in_session(void);

// Extends the lock-screen idle timer (the short "dim then sleep" countdown
// that is separate from Settings > Auto-Lock) to the given number of seconds.
bool springboard_tweak_extend_lockscreen_duration_in_session(long long seconds);

// Reads the currently-configured lock-screen floor (SBMinimumLockscreenIdleTime
// in com.apple.springboard). Returns the seconds value, 0 if unset (stock), or
// -1 on failure. Must run inside SpringBoard via RemoteCall.
long long springboard_tweak_read_lockscreen_duration_in_session(void);

// Undo. Every memory write and method swap a tweak makes is journaled with
// the value it replaced, per SpringBoard process and kept across Cyanide
// launches, so one tweak can be reverted by itself without a respring. A
// location two tweaks both patched (Zero Wake Animation and Zero Backlight
// Fade share one) is put back only when the last of them is undone.
typedef enum {
    DSTweakAppLibrary = 0,
    DSTweakIconFlyIn,
    DSTweakNewAppDots,
    DSTweakWakeAnimation,
    DSTweakBacklightFade,
    DSTweakDoubleTapLock,
    DSTweakDragCoefficient,
    DSTweakDockBackground,
    DSTweakPageDots,
    DSTweakTodayView,
    DSTweakSpotlightReturn,
    DSTweakCount
} DSTweak;

// Journals the writes and swaps that follow for this tweak (session open).
void springboard_journal_begin(DSTweak tweak);
// Records the value at addr (1, 4 or 8 bytes) before it is overwritten with
// newValue. obj/cls, when given, let the undo check the object is still there.
void springboard_journal_write(uint64_t addr, const void *newValue, int size,
                             uint64_t obj, uint64_t cls);
// True when the tweak has changes to put back in a SpringBoard that is still
// running. No kernel access needed.
bool springboard_tweak_undo_pending(DSTweak tweak);
// Puts the tweak's changes back (session open). True when nothing is left.
bool springboard_tweak_undo_in_session(DSTweak tweak);

bool springboard_tweaks_apply_in_session(bool disableAppLibrary,
                                       bool disableIconFlyIn,
                                       bool zeroWakeAnimation,
                                       bool zeroBacklightFade,
                                       bool doubleTapToLock);

#endif
