//
//  force120.m
//  Cyanide
//
//  See force120.h.
//
//  QuartzCore has a setting CA_FORCE_120HZ. With it, iOS 27 asks for 120 Hz for
//  every display link (scrolling) and every animation of a process, whatever rate
//  it wanted: -[CAAnimation _setCARenderAnimation:layer:] and
//  CA::Display::DisplayLinkItem::set_preferred_fps_range_locked in 24A446. With
//  nothing moving there is no request, and the display may slow down.
//
//   - Apps read it from an environment variable. FrontBoard asks
//     +[FBApplicationProcess _internalDebugEnvironmentVariables] for more of those
//     each time it opens one. That method becomes objc_getAssociatedObject, which
//     as a method is asked for the class's object under the method's own name: a
//     dictionary we leave there. No code of ours is in SpringBoard.
//   - In SpringBoard the setting is switched on directly.
//
//  The launch method and the setting come from elixss's pull request 239 and
//  SamZong233's 117.
//

#import "force120.h"
#import "remote_objc.h"
#import "../LogTextView.h"

#import <UIKit/UIKit.h>
#import <dlfcn.h>
#import <stdio.h>
#import <string.h>

#define SETTING "CA_FORCE_120HZ"
#define LAUNCH_METHOD "_internalDebugEnvironmentVariables"

// Settings are numbered, differently in each iOS. SpringBoard has the same QuartzCore. -1 if there is none.
static int force120_number(void)
{
    static int number = -1;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        void *quartz = dlopen("/System/Library/Frameworks/QuartzCore.framework/QuartzCore", RTLD_NOW);
        const char *(*name)(unsigned) = quartz ? dlsym(quartz, "CAGetDebugOptionEnvVariableName") : NULL;
        for (unsigned i = 0; name && number < 0 && i < 1024; i++) {
            const char *text = name(i);
            if (text && strcmp(text, SETTING) == 0) number = (int)i;
        }
    });
    return number;
}

bool force120_supported(void)
{
    static bool fast;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ fast = UIScreen.mainScreen.maximumFramesPerSecond >= 120; });
    return fast && force120_number() >= 0;
}

static uint64_t force120_kept(uint64_t owner, uint64_t key)
{
    return r_dlsym_call(R_TIMEOUT, "objc_getAssociatedObject", owner, key, 0, 0, 0, 0, 0, 0);
}

// Atomic: FrontBoard may be opening an app.
static bool force120_keep(uint64_t owner, uint64_t key, uint64_t value)
{
    r_dlsym_call(R_TIMEOUT, "objc_setAssociatedObject", owner, key, value, 0x301 /* retain */, 0, 0, 0, 0);
    return r_last_call_ok() && force120_kept(owner, key) == value && r_last_call_ok();
}

// A new dictionary like `stock`, with the setting. Retained.
static uint64_t force120_variables(uint64_t stock)
{
    uint64_t variables = r_msg2(r_class("NSMutableDictionary"), "new", 0, 0, 0, 0);
    uint64_t key = r_nsstr_retained(SETTING), value = r_nsstr_retained("1");
    bool ok = r_is_objc_ptr(variables) && r_is_objc_ptr(key) && r_is_objc_ptr(value);
    if (ok) { r_msg2(variables, "addEntriesFromDictionary:", stock, 0, 0, 0); ok = r_last_call_ok(); }
    if (ok) { r_msg2(variables, "setObject:forKey:", value, key, 0, 0); ok = r_last_call_ok(); }
    if (r_is_objc_ptr(key)) r_release(key);
    if (r_is_objc_ptr(value)) r_release(value);
    if (ok) return variables;
    if (r_is_objc_ptr(variables)) r_release(variables);
    return 0;
}

static bool force120_apps(bool on)
{
    // Under `mine`: what the method answered before us. It's there from the first
    // time on, and the method stays replaced: to switch off, it gets that back.
    const uint64_t owner = r_class("FBApplicationProcess"), name = r_sel(LAUNCH_METHOD), mine = r_sel("cyanideForce120Stock");
    if (!r_is_objc_ptr(owner) || !name || !mine) return !on;
    uint64_t stock = force120_kept(owner, mine);
    if (!r_last_call_ok()) return false;
    const bool first = !stock;
    if (first && !on) return true;

    uint64_t method = 0, answer = 0;
    if (first) {
        method = r_dlsym_call(R_TIMEOUT, "class_getClassMethod", owner, name, 0, 0, 0, 0, 0, 0);
        answer = r_symbol("objc_getAssociatedObject", NULL, false);
        if (!method || !answer) { printf("[120HZ] no launch method\n"); return false; }
        if (force120_kept(owner, name) || !r_last_call_ok()) {
            log_user("[120HZ] Another tweak already changes how apps are opened. Respring, then run only one of them.\n");
            return false;
        }
        uint64_t before = r_msg2(owner, LAUNCH_METHOD, 0, 0, 0, 0);
        if (!r_last_call_ok()) return false;
        stock = r_msg2(r_class("NSMutableDictionary"), "new", 0, 0, 0, 0);
        if (!r_is_objc_ptr(stock)) return false;
        r_msg2(stock, "addEntriesFromDictionary:", before, 0, 0, 0);
        bool ok = r_last_call_ok() && force120_keep(owner, mine, stock);
        r_release(stock);
        if (!ok) { force120_keep(owner, mine, 0); return false; }
    }

    uint64_t variables = on ? force120_variables(stock) : stock;
    bool ok = variables && force120_keep(owner, name, variables);
    if (on && variables) r_release(variables);
    if (ok && first) {
        // Only now: until here the method answered as always.
        uint64_t old = r_dlsym_call(R_TIMEOUT, "method_setImplementation", method, answer, 0, 0, 0, 0, 0, 0);
        ok = r_msg2(owner, LAUNCH_METHOD, 0, 0, 0, 0) == variables && r_last_call_ok();
        if (!ok && old) r_dlsym_call(R_TIMEOUT, "method_setImplementation", method, old, 0, 0, 0, 0, 0, 0);
    }
    if (!ok && first) { force120_keep(owner, name, 0); force120_keep(owner, mine, 0); }
    return ok;
}

static bool force120_springboard(bool on)
{
    const int number = force120_number();
    if (number < 0) return !on;
    const bool is = r_dlsym_call(R_TIMEOUT, "CAGetDebugOption", number, 0, 0, 0, 0, 0, 0, 0) & 1;
    if (!r_last_call_ok()) return false;
    if (is == on) return true;
    r_dlsym_call(R_TIMEOUT, "CASetDebugOption", number, on, 0, 0, 0, 0, 0, 0);
    const bool now = r_dlsym_call(R_TIMEOUT, "CAGetDebugOption", number, 0, 0, 0, 0, 0, 0, 0) & 1;
    return r_last_call_ok() && now == on;
}

bool force120_apply_in_session(bool apps, bool springboard)
{
    if (!force120_supported()) {
        log_user("[120HZ] This device or iOS version has no 120 Hz setting. Nothing changed.\n");
        return false;
    }
    const bool appsOK = force120_apps(apps), springboardOK = force120_springboard(springboard);
    printf("[120HZ] apps=%d ok=%d springboard=%d ok=%d\n", apps, appsOK, springboard, springboardOK);
    if (!appsOK) log_user("[120HZ] The setting for apps could not be changed.\n");
    else if (apps) log_user("[120HZ] Apps opened from now on run at 120 Hz. Close open apps once.\n");
    if (!springboardOK) log_user("[120HZ] The setting for the Home Screen could not be changed.\n");
    else if (springboard) log_user("[120HZ] The Home Screen runs at 120 Hz until the next respring.\n");
    return appsOK && springboardOK;
}

bool force120_stop_in_session(void)
{
    const bool apps = force120_apps(false), springboard = force120_springboard(false);
    log_user(apps && springboard ? "[120HZ] 120 Hz is off. Apps that are open keep it until they are closed.\n"
                                 : "[120HZ] 120 Hz could not be turned off; a respring does it.\n");
    return apps && springboard;
}
