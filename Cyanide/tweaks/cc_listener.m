//
//  cc_listener.m
//  Cyanide
//
//  See cc_listener.h.
//
//  No code of ours runs in SpringBoard, so the listener is put together from
//  Foundation's: notifyd can report a notification by writing to a file
//  descriptor, NSFileHandle turns that into a notification inside SpringBoard,
//  and its observer is an NSInvocation. That one runs a list of two more: read
//  again, and the call Cyanide makes itself otherwise:
//  +[CLLocationManager setLocationServicesEnabled:] (location_services.m) or
//  -[FBSystemService exitAndRelaunch:] and shutdownAndReboot: (respring.m).
//

#import "cc_listener.h"
#import "cylinder_home.h"
#import "remote_objc.h"
#import "../LogTextView.h"
#import "../TaskRop/RemoteCall.h"

#import <Foundation/Foundation.h>
#import <dlfcn.h>
#import <stdio.h>
#import <string.h>

// In the main thread's dictionary: found again after Cyanide restarts, gone with SpringBoard.
#define LISTENER_KEY "cyanideCCListener"

// [target sel:a0]. `types` is the method's type encoding, with at most one argument.
static uint64_t listener_call(uint64_t target, const char *sel, const char *types, uint64_t a0)
{
    uint64_t text = r_alloc_str(types), scratch = r_dlsym_call(R_TIMEOUT, "calloc", 1, 8, 0, 0, 0, 0, 0, 0);
    uint64_t signature = text ? cyl_send(r_class("NSMethodSignature"), "signatureWithObjCTypes:", text, 0) : 0;
    uint64_t call = r_is_objc_ptr(signature) ? cyl_send(r_class("NSInvocation"), "invocationWithMethodSignature:", signature, 0) : 0;
    const uint64_t values[] = { target, r_sel(sel), a0 };
    const uint64_t count = strlen(types) - 1;     // without the return type
    bool ok = r_is_objc_ptr(call) && scratch != 0;
    for (uint64_t i = 0; ok && i < count && i < 3; i++) {
        ok = remote_write64(scratch, values[i]);
        if (ok) { cyl_send(call, "setArgument:atIndex:", scratch, i); ok = r_last_call_ok(); }
    }
    if (text) r_free(text);
    if (scratch) r_free(scratch);
    return ok ? call : 0;
}

// [target sel:flag] whenever `name` is posted. Everything it consists of goes into `parts`.
static bool listener_add(uint64_t parts, const char *name, uint64_t target, const char *sel, bool flag, uint64_t modes)
{
    uint64_t text = r_alloc_str(name), ids = r_dlsym_call(R_TIMEOUT, "calloc", 2, 4, 0, 0, 0, 0, 0, 0);
    int32_t got[2] = { -1, -1 };     // file descriptor, token
    bool registered = text && ids && remote_write(ids, got, sizeof(got)) &&
        (uint32_t)r_dlsym_call(R_TIMEOUT, "notify_register_file_descriptor", text, ids, 0, ids + 4, 0, 0, 0, 0) == 0 &&
        r_last_call_ok() && remote_read(ids, got, sizeof(got)) && got[0] >= 0 && got[1] >= 0;
    if (text) r_free(text);
    if (ids) r_free(ids);
    if (!registered) { printf("[CCLISTEN] %s: not registered\n", name); return false; }

    uint64_t listener = cyl_send(r_class("NSMutableDictionary"), "new", 0, 0);
    cyl_set(listener, "token", cyl_number(got[1]));
    cyl_send(parts, "addObject:", listener, 0);
    if (r_is_objc_ptr(listener)) r_release(listener);

    uint64_t handle = cyl_send(cyl_send(r_class("NSFileHandle"), "alloc", 0, 0), "initWithFileDescriptor:closeOnDealloc:", (uint64_t)got[0], 0);
    uint64_t again = listener_call(handle, "readInBackgroundAndNotifyForModes:", "v@:@", modes);
    uint64_t change = listener_call(target, sel, "v@:B", flag);
    uint64_t steps = cyl_send(r_class("NSMutableArray"), "new", 0, 0);
    if (!r_is_objc_ptr(handle) || !again || !change || !r_is_objc_ptr(steps)) return false;
    cyl_send(steps, "addObject:", again, 0);
    cyl_send(steps, "addObject:", change, 0);
    uint64_t run = listener_call(steps, "makeObjectsPerformSelector:", "v@::", r_sel("invoke"));
    if (!run) return false;
    // An invocation doesn't keep what it calls, a notification center not its observer.
    cyl_set(listener, "handle", handle);
    cyl_set(listener, "steps", steps);
    cyl_set(listener, "modes", modes);
    if (!cyl_set(listener, "run", run)) return false;

    uint64_t event = r_nsstr_retained("NSFileHandleReadCompletionNotification");
    uint64_t center = cyl_main(r_class("NSNotificationCenter"), "defaultCenter", 0, 0);
    if (!r_is_objc_ptr(event) || !r_is_objc_ptr(center)) return false;
    r_msg2_main(center, "addObserver:selector:name:object:", run, r_sel("invoke"), event, handle);
    bool ok = r_last_main_ok();
    if (ok) { cyl_main(handle, "readInBackgroundAndNotifyForModes:", modes, 0); ok = r_last_main_ok(); }
    r_release(event);
    printf("[CCLISTEN] %s: fd=%d token=%d result=%d\n", name, got[0], got[1], ok);
    return ok;
}

static uint64_t listener_home(void)
{
    return cyl_main(cyl_main(r_class("NSThread"), "mainThread", 0, 0), "threadDictionary", 0, 0);
}

static bool listener_remove(uint64_t parts)
{
    uint64_t center = cyl_main(r_class("NSNotificationCenter"), "defaultCenter", 0, 0);
    const uint64_t count = cyl_send(parts, "count", 0, 0);
    bool ok = r_is_objc_ptr(center);
    for (uint64_t i = 0; ok && i < count && i < 8; i++) {
        uint64_t listener = cyl_send(parts, "objectAtIndex:", i, 0), run = cyl_get(listener, "run");
        // First: once the token is gone its file descriptor is closed, and
        // reading it again and again would keep SpringBoard busy.
        if (run) { cyl_main(center, "removeObserver:", run, 0); ok = r_last_main_ok(); }
        uint64_t token = cyl_get(listener, "token");
        if (ok && token) r_dlsym_call(R_TIMEOUT, "notify_cancel", cyl_send(token, "intValue", 0, 0) & 0xffffffff, 0, 0, 0, 0, 0, 0, 0);
    }
    return ok;
}

bool cclistener_stop_in_session(void)
{
    uint64_t home = listener_home(), parts = cyl_get(home, LISTENER_KEY);
    if (!r_is_objc_ptr(home)) return false;
    if (!parts) return true;
    bool ok = listener_remove(parts) && cyl_set(home, LISTENER_KEY, 0);
    log_user(ok ? "[CCLISTEN] SpringBoard no longer listens for the CC Toggles.\n"
                : "[CCLISTEN] The CC Toggles could not be removed; a respring clears them.\n");
    return ok;
}

static uint64_t listener_location_class(void)
{
    uint64_t location = r_class("CLLocationManager");
    if (r_is_objc_ptr(location)) return location;
    uint64_t path = r_alloc_str("/System/Library/Frameworks/CoreLocation.framework/CoreLocation");
    if (path) {
        r_dlsym_call(R_TIMEOUT, "dlopen", path, RTLD_LAZY | RTLD_GLOBAL, 0, 0, 0, 0, 0, 0);
        r_free(path);
    }
    return r_class("CLLocationManager");
}

bool cclistener_apply_in_session(void)
{
    uint64_t home = listener_home();
    if (!r_is_objc_ptr(home) || !cclistener_stop_in_session()) return false;

    const uint64_t location = listener_location_class(), system = cyl_main(r_class("FBSystemService"), "sharedInstance", 0, 0);
    const struct { const char *name; uint64_t target; const char *sel; bool flag; } signals[] = {
        { CC_LISTENER_LOCATION_ON,  location, "setLocationServicesEnabled:", true },
        { CC_LISTENER_LOCATION_OFF, location, "setLocationServicesEnabled:", false },
        { CC_LISTENER_RESPRING,     system,   "exitAndRelaunch:",            true },
        { CC_LISTENER_REBOOT,       system,   "shutdownAndReboot:",          true },
    };
    const int count = sizeof(signals) / sizeof(signals[0]);
    for (int i = 0; i < count; i++) {
        if (r_is_objc_ptr(signals[i].target) && r_responds(signals[i].target, signals[i].sel)) continue;
        printf("[CCLISTEN] no %s\n", signals[i].sel);
        log_user("[CCLISTEN] SpringBoard can't do what the CC Toggles need on this iOS build. Nothing changed.\n");
        return false;
    }

    // While something scrolls, too. NSFileHandle doesn't take the common modes' name.
    uint64_t parts = cyl_send(r_class("NSMutableArray"), "new", 0, 0), modes = cyl_send(r_class("NSMutableArray"), "new", 0, 0);
    const char *const names[] = { "kCFRunLoopDefaultMode", "UITrackingRunLoopMode" };
    for (int i = 0; i < 2; i++) {
        uint64_t mode = r_nsstr_retained(names[i]);
        if (!r_is_objc_ptr(mode)) continue;
        cyl_send(modes, "addObject:", mode, 0);
        r_release(mode);
    }
    bool ok = r_is_objc_ptr(parts) && r_is_objc_ptr(modes);
    for (int i = 0; ok && i < count; i++)
        ok = listener_add(parts, signals[i].name, signals[i].target, signals[i].sel, signals[i].flag, modes);
    ok = ok && cyl_set(home, LISTENER_KEY, parts);
    // Last: now the buttons may rely on it.
    if (ok) {
        uint64_t token = cyl_get(cyl_send(parts, "objectAtIndex:", 0, 0), "token");
        ok = (uint32_t)r_dlsym_call(R_TIMEOUT, "notify_set_state", cyl_send(token, "intValue", 0, 0) & 0xffffffff,
                                    CC_LISTENER_READY, 0, 0, 0, 0, 0, 0) == 0 && r_last_call_ok();
    }
    if (!ok && r_is_objc_ptr(parts)) { (void)listener_remove(parts); cyl_set(home, LISTENER_KEY, 0); }
    if (r_is_objc_ptr(parts)) r_release(parts);
    if (r_is_objc_ptr(modes)) r_release(modes);
    log_user(ok ? "[CCLISTEN] The CC Toggles in Control Center now work without Cyanide, until the next respring.\n"
                : "[CCLISTEN] The CC Toggles could not be set up. They stay off.\n");
    return ok;
}
