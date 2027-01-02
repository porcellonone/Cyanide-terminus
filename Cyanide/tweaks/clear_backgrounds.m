//
//  clear_backgrounds.m
//  Cyanide
//
//  See clear_backgrounds.h.
//
//  Both kinds of background ask a method of their own whether to have glass,
//  each time they are made or shown again (SpringBoardHome of iOS 27.0.1, 24A446):
//   - -[SBIconImageView applyOrRemoveGlassIfNecessary] asks shouldHaveGlass, which
//     SBFolderIconImageView answers with YES;
//   - -[SBFolderBackgroundView updateGlass] asks usesGlass.
//  The answer becomes NO, with the code of -[NSObject isProxy], which does nothing
//  else. Then those that are there ask again.
//

#import "clear_backgrounds.h"
#import "cylinder_home.h"
#import "remote_objc.h"
#import "sb_walk.h"
#import "../LogTextView.h"

#import <stdio.h>

// On the class: the code it had.
#define CLEAR_STOCK "cyanideClearBackgroundsStock"
#define CLEAR_ICON "SBFolderIconImageView"
#define CLEAR_OPEN "SBFolderBackgroundView"

static uint64_t clear_method(uint64_t cls, const char *name)
{
    uint64_t sel = r_sel(name);
    return r_is_objc_ptr(cls) && sel ? r_dlsym_call(R_TIMEOUT, "class_getInstanceMethod", cls, sel, 0, 0, 0, 0, 0, 0) : 0;
}

static uint64_t clear_code(uint64_t method)
{
    return method ? r_dlsym_call(R_TIMEOUT, "method_getImplementation", method, 0, 0, 0, 0, 0, 0, 0) : 0;
}

static uint64_t clear_stock(uint64_t cls)
{
    return r_dlsym_call(R_TIMEOUT, "objc_getAssociatedObject", cls, r_sel(CLEAR_STOCK), 0, 0, 0, 0, 0, 0);
}

static bool clear_set_stock(uint64_t cls, uint64_t number)
{
    r_dlsym_call(R_TIMEOUT, "objc_setAssociatedObject", cls, r_sel(CLEAR_STOCK), number, 0x301 /* retain */, 0, 0, 0, 0);
    return r_last_call_ok() && clear_stock(cls) == number && r_last_call_ok();
}

// Whether this kind may have glass.
static bool clear_allow(const char *kind, const char *question, bool glass)
{
    uint64_t cls = r_class(kind);
    if (!r_is_objc_ptr(cls)) return glass;
    const uint64_t had = clear_stock(cls);
    if (!r_last_call_ok()) return false;
    if (glass && !had) return true;

    uint64_t method = clear_method(cls, question);
    uint64_t parent = r_dlsym_call(R_TIMEOUT, "class_getSuperclass", cls, 0, 0, 0, 0, 0, 0, 0);
    // An inherited one would be every icon's.
    if (!method || !r_is_objc_ptr(parent) || clear_method(parent, question) == method || !r_last_call_ok()) {
        printf("[CLEAR] %s has no %s of its own\n", kind, question);
        return false;
    }
    const uint64_t no = clear_code(clear_method(r_class("NSObject"), "isProxy")), now = clear_code(method);
    if (!no || !now) return false;

    if (glass) {
        const uint64_t code = r_msg2(had, "unsignedLongLongValue", 0, 0, 0, 0);
        if (!r_last_call_ok() || !code) return false;
        if (now == no) {
            r_dlsym_call(R_TIMEOUT, "method_setImplementation", method, code, 0, 0, 0, 0, 0, 0);
            if (clear_code(method) != code) return false;
        }
        return clear_set_stock(cls, 0);
    }
    if (now == no) return true;
    uint64_t number = r_msg2(r_class("NSNumber"), "numberWithUnsignedLongLong:", now, 0, 0, 0);
    // First, so there is always a way back.
    if (!r_is_objc_ptr(number) || !clear_set_stock(cls, number)) return false;
    r_dlsym_call(R_TIMEOUT, "method_setImplementation", method, no, 0, 0, 0, 0, 0, 0);
    return clear_code(method) == no;
}

static bool clear_is(uint64_t object, uint64_t cls)
{
    return r_is_objc_ptr(object) && (cyl_send(object, "isKindOfClass:", cls, 0) & 0xff);
}

// Lets the backgrounds that are there ask again. `back`: folders get glass.
// Returns how many.
static int clear_ask_again(bool back)
{
    const uint64_t iconView = r_class("SBIconView"), folderImage = r_class(CLEAR_ICON);
    uint64_t lists[96];
    const int count = sb_collect_views_in_windows_main(r_class("SBIconListView"), lists, 96);
    int asked = 0;
    for (int i = 0; i < count; i++) {
        uint64_t views = r_msg2_main_retained(lists[i], "subviews");
        const uint64_t n = cyl_send(views, "count", 0, 0);
        for (uint64_t j = 0; j < n && j < 200; j++) {
            uint64_t icon = cyl_send(views, "objectAtIndex:", j, 0);
            if (!clear_is(icon, iconView)) continue;
            uint64_t image = cyl_main(icon, "_iconImageView", 0, 0);
            if (!clear_is(image, folderImage)) continue;
            cyl_main(image, "applyOrRemoveGlassIfNecessary", 0, 0);
            asked += r_last_main_ok();
            // Glass that comes back isn't drawn until its grouping changes.
            if (back && r_responds(image, "setAllowsGlassGrouping:") && (cyl_main(image, "allowsGlassGrouping", 0, 0) & 0xff)) {
                cyl_main(image, "setAllowsGlassGrouping:", false, 0);
                cyl_main(image, "setAllowsGlassGrouping:", true, 0);
            }
        }
        if (r_is_objc_ptr(views)) r_release(views);
        // Cyanide may have been opened from a folder; it's still open then.
        uint64_t view = lists[i];
        const uint64_t folder = r_class("SBFloatyFolderView");
        for (int up = 0; up < 6 && r_is_objc_ptr(view) && !clear_is(view, folder); up++) view = cyl_main(view, "superview", 0, 0);
        if (!clear_is(view, folder)) continue;
        uint64_t backgrounds[16];
        const int found = sb_collect_views_main(view, r_class(CLEAR_OPEN), backgrounds, 16);
        for (int j = 0; j < found; j++) {
            cyl_main(backgrounds[j], "updateGlass", 0, 0);
            asked += r_last_main_ok();
        }
    }
    return asked;
}

static bool clear_apply(bool folders, bool openFolders)
{
    const bool iconsOK = clear_allow(CLEAR_ICON, "shouldHaveGlass", !folders);
    const bool openOK = clear_allow(CLEAR_OPEN, "usesGlass", !openFolders);
    // Also if nothing changed: an earlier run may have ended here.
    const int asked = clear_ask_again(!folders);
    printf("[CLEAR] folders=%d ok=%d open=%d ok=%d asked=%d\n", folders, iconsOK, openFolders, openOK, asked);
    if (!iconsOK) log_user("[CLEAR] The background of folders could not be changed on this iOS build.\n");
    if (!openOK) log_user("[CLEAR] The background of open folders could not be changed on this iOS build.\n");
    return iconsOK && openOK;
}

bool clearbg_apply_in_session(bool folders, bool openFolders)
{
    const bool ok = clear_apply(folders, openFolders);
    if (ok && (folders || openFolders))
        log_user("[CLEAR] No background behind %s.\n", folders && openFolders ? "folders, closed or open" :
                                                       folders ? "closed folders" : "open folders");
    else if (ok) log_user("[CLEAR] No place is turned on in Clear Backgrounds' options, so folders keep their background.\n");
    return ok;
}

bool clearbg_stop_in_session(void)
{
    const bool ok = clear_apply(false, false);
    log_user(ok ? "[CLEAR] Folders have their background again.\n"
                : "[CLEAR] Some folders may still have no background; a respring brings it back.\n");
    return ok;
}
