//
//  sbcustomizer.m
//

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import "sbcustomizer.h"
#import "cylinder_home.h"
#import "remote_objc.h"
#import "../TaskRop/RemoteCall.h"
#import <stdio.h>
#import <string.h>
#import <unistd.h>
#import "../LogTextView.h"

static int clamp(int v, int lo, int hi) {
    if (v < lo) return lo;
    if (v > hi) return hi;
    return v;
}

static uint64_t try_msg0(uint64_t obj, const char *selName)
{
    if (!r_is_objc_ptr(obj) || !r_responds(obj, selName)) return 0;
    return r_msg2(obj, selName, 0, 0, 0, 0);
}

static uint64_t retain_remote_object(uint64_t obj)
{
    if (!r_is_objc_ptr(obj)) return 0;
    uint64_t retained = r_dlsym_call(
        R_TIMEOUT, "CFRetain", obj, 0, 0, 0, 0, 0, 0, 0);
    return r_is_objc_ptr(retained) ? retained : 0;
}

static void release_remote_object(uint64_t obj)
{
    if (!r_is_objc_ptr(obj)) return;
    r_dlsym_call(R_TIMEOUT, "CFRelease", obj, 0, 0, 0, 0, 0, 0, 0);
}

static void disable_list_autofit(uint64_t listView, const char *tag)
{
    if (!r_is_objc_ptr(listView) || !r_responds(listView, "setAutomaticallyAdjustsLayoutMetricsToFit:")) return;
    r_msg2(listView, "setAutomaticallyAdjustsLayoutMetricsToFit:", 0, 0, 0, 0);
    printf("[SBC] v3: %s autoFit=NO\n", tag);
}

static uint64_t list_view_model(uint64_t listView)
{
    uint64_t model = try_msg0(listView, "model");
    if (!model) model = try_msg0(listView, "iconListModel");
    if (!model) model = try_msg0(listView, "displayedModel");
    return model;
}

static bool patch_list_model_grid(uint64_t listView, const char *tag, int cols, int rows)
{
    if (!r_is_objc_ptr(listView)) return false;

    uint64_t model = list_view_model(listView);
    if (!r_is_objc_ptr(model) || !r_responds(model, "gridSize")) {
        printf("[SBC] v3: %s missing grid model\n", tag);
        return false;
    }

    uint64_t newGrid = (((uint64_t)rows & 0xffffULL) << 16) | ((uint64_t)cols & 0xffffULL);
    uint64_t oldGrid = r_msg2(model, "gridSize", 0, 0, 0, 0);
    if (!r_last_call_ok()) return false;
    oldGrid &= 0xffffffffULL;

    if (r_responds(model, "setGridSize:")) {
        r_msg2(model, "setGridSize:", newGrid, 0, 0, 0);
    } else if (r_responds(model, "changeGridSize:options:")) {
        r_msg2(model, "changeGridSize:options:", newGrid, 0, 0, 0);
    } else {
        printf("[SBC] v3: %s model lacks grid setter\n", tag);
        return false;
    }
    if (!r_last_call_ok()) return false;

    uint64_t afterGrid = r_msg2(model, "gridSize", 0, 0, 0, 0);
    if (!r_last_call_ok()) return false;
    afterGrid &= 0xffffffffULL;
    printf("[SBC] v3: %s model gridSize 0x%llx -> 0x%llx\n", tag, oldGrid, afterGrid);
    return afterGrid == newGrid;
}

// Resolve the Dock's SBIconListView across iOS versions. On iOS 27 / foldable
// layouts (e.g. iPhone Duo), iconManager.dockListView and iconCtrl.dockListView
// can both return nil while rootFolderController.rootFolderView still exposes
// dockListView or dockView.dockListView, or a floatingDockViewController holds
// userIconListView.
static uint64_t resolve_dock_list_view(uint64_t mgr, uint64_t iconCtrl)
{
    uint64_t dock = mgr ? try_msg0(mgr, "dockListView") : 0;
    if (r_is_objc_ptr(dock)) return dock;

    dock = iconCtrl ? try_msg0(iconCtrl, "dockListView") : 0;
    if (r_is_objc_ptr(dock)) return dock;

    uint64_t root = mgr ? try_msg0(mgr, "rootFolderController") : 0;
    if (!r_is_objc_ptr(root) && iconCtrl) root = try_msg0(iconCtrl, "rootFolderController");
    uint64_t rootView = r_is_objc_ptr(root) ? try_msg0(root, "rootFolderView") : 0;
    if (r_is_objc_ptr(rootView)) {
        dock = try_msg0(rootView, "dockListView");
        if (r_is_objc_ptr(dock)) {
            printf("[SBC] dock: resolved via rootFolderView.dockListView\n");
            return dock;
        }
        uint64_t dockView = try_msg0(rootView, "dockView");
        if (r_is_objc_ptr(dockView)) {
            dock = try_msg0(dockView, "dockListView");
            if (r_is_objc_ptr(dock)) {
                printf("[SBC] dock: resolved via rootFolderView.dockView.dockListView\n");
                return dock;
            }
        }
    }

    uint64_t fdc = mgr ? try_msg0(mgr, "floatingDockViewController") : 0;
    if (!r_is_objc_ptr(fdc) && root) fdc = try_msg0(root, "floatingDockViewController");
    if (!r_is_objc_ptr(fdc) && iconCtrl) fdc = try_msg0(iconCtrl, "floatingDockViewController");
    if (r_is_objc_ptr(fdc)) {
        uint64_t fdv = try_msg0(fdc, "floatingDockView");
        if (r_is_objc_ptr(fdv)) {
            dock = try_msg0(fdv, "userIconListView");
            if (r_is_objc_ptr(dock)) {
                printf("[SBC] dock: resolved via floatingDockView.userIconListView\n");
                return dock;
            }
        }
        dock = try_msg0(fdc, "userIconListView");
        if (r_is_objc_ptr(dock)) {
            printf("[SBC] dock: resolved via floatingDockViewController.userIconListView\n");
            return dock;
        }
    }

    printf("[SBC] dock: probe mgr=0x%llx root=0x%llx rootView=0x%llx fdc=0x%llx\n",
           mgr, root, rootView, fdc);
    return 0;
}

static bool patch_dock_layout_cfg(uint64_t cfg, int dockIcons, const char *label)
{
    if (!r_is_objc_ptr(cfg)) return false;
    bool ok = false;
    uint64_t curPCols = r_responds(cfg, "numberOfPortraitColumns") ? r_msg2(cfg, "numberOfPortraitColumns", 0, 0, 0, 0) : 0;
    uint64_t curPRows = r_responds(cfg, "numberOfPortraitRows") ? r_msg2(cfg, "numberOfPortraitRows", 0, 0, 0, 0) : 0;
    uint64_t curLCols = r_responds(cfg, "numberOfLandscapeColumns") ? r_msg2(cfg, "numberOfLandscapeColumns", 0, 0, 0, 0) : 0;
    uint64_t curLRows = r_responds(cfg, "numberOfLandscapeRows") ? r_msg2(cfg, "numberOfLandscapeRows", 0, 0, 0, 0) : 0;
    printf("[SBC] scene-dock: %s before portrait=%llux%llu landscape=%llux%llu\n",
           label,
           (unsigned long long)curPCols, (unsigned long long)curPRows,
           (unsigned long long)curLCols, (unsigned long long)curLRows);
    if (curPCols > 1 && curPRows == 1 && r_responds(cfg, "setNumberOfPortraitColumns:")) {
        r_msg2(cfg, "setNumberOfPortraitColumns:", (uint64_t)dockIcons, 0, 0, 0);
        ok = r_last_call_ok() || ok;
        printf("[SBC] scene-dock: %s portraitCols %llu -> %d\n", label, (unsigned long long)curPCols, dockIcons);
    } else if (curPRows > 1 && r_responds(cfg, "setNumberOfPortraitRows:")) {
        r_msg2(cfg, "setNumberOfPortraitRows:", (uint64_t)dockIcons, 0, 0, 0);
        ok = r_last_call_ok() || ok;
        printf("[SBC] scene-dock: %s portraitRows %llu -> %d\n", label, (unsigned long long)curPRows, dockIcons);
        if (curPCols > 1 && r_responds(cfg, "setNumberOfPortraitColumns:")) {
            r_msg2(cfg, "setNumberOfPortraitColumns:", 1, 0, 0, 0);
            printf("[SBC] scene-dock: %s portraitCols %llu -> 1 (vertical)\n", label, (unsigned long long)curPCols);
        }
    }
    if (curLCols > 1 && curLRows == 1 && r_responds(cfg, "setNumberOfLandscapeColumns:")) {
        r_msg2(cfg, "setNumberOfLandscapeColumns:", (uint64_t)dockIcons, 0, 0, 0);
        ok = r_last_call_ok() || ok;
        printf("[SBC] scene-dock: %s landscapeCols %llu -> %d\n", label, (unsigned long long)curLCols, dockIcons);
    } else if (curLRows > 1 && r_responds(cfg, "setNumberOfLandscapeRows:")) {
        r_msg2(cfg, "setNumberOfLandscapeRows:", (uint64_t)dockIcons, 0, 0, 0);
        ok = r_last_call_ok() || ok;
        printf("[SBC] scene-dock: %s landscapeRows %llu -> %d\n", label, (unsigned long long)curLRows, dockIcons);
        if (curLCols > 1 && r_responds(cfg, "setNumberOfLandscapeColumns:")) {
            r_msg2(cfg, "setNumberOfLandscapeColumns:", 1, 0, 0, 0);
            printf("[SBC] scene-dock: %s landscapeCols %llu -> 1 (vertical)\n", label, (unsigned long long)curLCols);
        }
    }
    return ok;
}

static bool patch_all_scene_floating_docks(int dockIcons, uint64_t alreadyPatchedFdc)
{
    uint64_t appCls = r_class("UIApplication");
    uint64_t app = appCls ? r_msg2(appCls, "sharedApplication", 0, 0, 0, 0) : 0;
    if (!r_is_objc_ptr(app) || !r_responds(app, "connectedScenes")) return false;
    uint64_t set = r_msg2_main_retained(app, "connectedScenes");
    if (!r_is_objc_ptr(set) || !r_responds(set, "allObjects")) {
        if (set) release_remote_object(set);
        return false;
    }
    uint64_t arr = r_msg2_main_retained(set, "allObjects");
    bool anyOK = false;
    if (r_is_objc_ptr(arr)) {
        uint64_t sc = r_msg2_main(arr, "count", 0, 0, 0, 0);
        for (uint64_t i = 0; i < sc && i < 16; i++) {
            uint64_t scene = r_msg2_main(arr, "objectAtIndex:", i, 0, 0, 0);
            if (!r_is_objc_ptr(scene) || !r_responds(scene, "floatingDockController")) continue;
            uint64_t fdcOuter = try_msg0(scene, "floatingDockController");
            if (!r_is_objc_ptr(fdcOuter)) continue;

            uint64_t fdc = 0;
            if (r_responds(fdcOuter, "floatingDockViewController")) fdc = try_msg0(fdcOuter, "floatingDockViewController");
            if (!r_is_objc_ptr(fdc) && r_responds(fdcOuter, "userIconListView")) fdc = fdcOuter;
            if (!r_is_objc_ptr(fdc) || fdc == alreadyPatchedFdc) continue;

            char sceneTag[32];
            snprintf(sceneTag, sizeof(sceneTag), "scene[%llu]", (unsigned long long)i);

            uint64_t fdv = r_responds(fdc, "dockView") ? try_msg0(fdc, "dockView") : 0;
            if (!r_is_objc_ptr(fdv) && r_responds(fdc, "floatingDockView")) fdv = try_msg0(fdc, "floatingDockView");
            uint64_t dock = r_responds(fdc, "userIconListView") ? try_msg0(fdc, "userIconListView") : 0;
            if (!r_is_objc_ptr(dock) && r_is_objc_ptr(fdv) && r_responds(fdv, "userIconListView")) {
                dock = try_msg0(fdv, "userIconListView");
            }

            uint64_t prov = r_responds(fdc, "listLayoutProvider") ? try_msg0(fdc, "listLayoutProvider") : 0;
            if (r_is_objc_ptr(prov) && r_responds(prov, "layoutForIconLocation:")) {
                static const char * const locs[] = { "SBIconLocationDock", "SBIconLocationFloatingDock", NULL };
                for (int li = 0; locs[li]; li++) {
                    uint64_t ls = r_cfstr(locs[li]);
                    uint64_t ll = ls ? r_msg2(prov, "layoutForIconLocation:", ls, 0, 0, 0) : 0;
                    uint64_t lc = r_is_objc_ptr(ll) ? try_msg0(ll, "layoutConfiguration") : 0;
                    if (!r_is_objc_ptr(lc)) continue;
                    char lbl[96];
                    snprintf(lbl, sizeof(lbl), "%s.prov(%s)", sceneTag, locs[li]);
                    if (patch_dock_layout_cfg(lc, dockIcons, lbl)) anyOK = true;
                }
            }
            if (r_is_objc_ptr(dock)) {
                uint64_t layout = try_msg0(dock, "layout");
                uint64_t cfg = r_is_objc_ptr(layout) ? try_msg0(layout, "layoutConfiguration") : 0;
                char lbl[96];
                snprintf(lbl, sizeof(lbl), "%s.dock.cfg", sceneTag);
                if (patch_dock_layout_cfg(cfg, dockIcons, lbl)) anyOK = true;

                if (r_responds(dock, "setAutomaticallyAdjustsLayoutMetricsToFit:")) {
                    r_msg2(dock, "setAutomaticallyAdjustsLayoutMetricsToFit:", 1, 0, 0, 0);
                }
                uint64_t model = try_msg0(dock, "model");
                if (!model) model = try_msg0(dock, "iconListModel");
                if (r_is_objc_ptr(model) && r_responds(model, "gridSize") && r_responds(model, "setGridSize:")) {
                    uint64_t oldG = r_msg2(model, "gridSize", 0, 0, 0, 0) & 0xffffffffULL;
                    uint64_t newG = (oldG & 0xffff0000ULL) | (uint64_t)dockIcons;
                    r_msg2(model, "setGridSize:", newG, 0, 0, 0);
                    uint64_t afterG = r_msg2(model, "gridSize", 0, 0, 0, 0) & 0xffffffffULL;
                    printf("[SBC] scene-dock: %s gridSize 0x%llx -> 0x%llx\n",
                           sceneTag, (unsigned long long)oldG, (unsigned long long)afterG);
                    if (afterG == newG) anyOK = true;
                }
                if (r_responds(dock, "setIconsNeedLayout")) r_perform_main(dock, r_sel("setIconsNeedLayout"), 0, false);
                if (r_responds(dock, "layoutIconsIfNeeded")) r_perform_main(dock, r_sel("layoutIconsIfNeeded"), 0, false);
                if (r_responds(dock, "layoutIconsNow")) r_perform_main(dock, r_sel("layoutIconsNow"), 0, false);
            }
            if (r_is_objc_ptr(fdv)) {
                if (r_responds(fdv, "updateMainPlatterMetrics")) r_perform_main(fdv, r_sel("updateMainPlatterMetrics"), 0, false);
                if (r_responds(fdv, "setNeedsLayout")) r_perform_main(fdv, r_sel("setNeedsLayout"), 0, false);
                if (r_responds(fdv, "layoutIfNeeded")) r_perform_main(fdv, r_sel("layoutIfNeeded"), 0, false);
            }
        }
        release_remote_object(arr);
    }
    release_remote_object(set);
    return anyOK;
}

// True when at least one lever verifiably took the new size: the model's grid
// (read back) or the layout configuration's column count (call completed).
static bool patch_dock(uint64_t iconCtrl, int dockIcons)
{
    bool modelOK = false, cfgOK = false, providerOK = false;
    uint64_t mgr = try_msg0(iconCtrl, "iconManager");
    if (!mgr) { printf("[SBC] dock: nil iconManager\n"); return false; }

    // First try the location-based layout provider (SBIconLocationDock and
    // SBIconLocationFloatingDock), which works even when dockListView is
    // hidden behind a foldable/floating wrapper.
    uint64_t provider = try_msg0(mgr, "listLayoutProvider");
    if (r_is_objc_ptr(provider) && r_responds(provider, "layoutForIconLocation:")) {
        static const char * const dockLocs[] = {
            "SBIconLocationDock",
            "SBIconLocationFloatingDock",
            NULL
        };
        for (int li = 0; dockLocs[li]; li++) {
            uint64_t dockLoc = r_cfstr(dockLocs[li]);
            uint64_t locLayout = dockLoc ? r_msg2(provider, "layoutForIconLocation:", dockLoc, 0, 0, 0) : 0;
            uint64_t locCfg = r_is_objc_ptr(locLayout) ? try_msg0(locLayout, "layoutConfiguration") : 0;
            if (!r_is_objc_ptr(locCfg)) continue;

            uint64_t curPCols = r_responds(locCfg, "numberOfPortraitColumns") ? r_msg2(locCfg, "numberOfPortraitColumns", 0, 0, 0, 0) : 0;
            uint64_t curPRows = r_responds(locCfg, "numberOfPortraitRows") ? r_msg2(locCfg, "numberOfPortraitRows", 0, 0, 0, 0) : 0;
            uint64_t curLCols = r_responds(locCfg, "numberOfLandscapeColumns") ? r_msg2(locCfg, "numberOfLandscapeColumns", 0, 0, 0, 0) : 0;
            uint64_t curLRows = r_responds(locCfg, "numberOfLandscapeRows") ? r_msg2(locCfg, "numberOfLandscapeRows", 0, 0, 0, 0) : 0;
            printf("[SBC] dock: provider(%s) before portrait=%llux%llu landscape=%llux%llu\n",
                   dockLocs[li],
                   (unsigned long long)curPCols, (unsigned long long)curPRows,
                   (unsigned long long)curLCols, (unsigned long long)curLRows);
            if (curPCols > 1 && r_responds(locCfg, "setNumberOfPortraitColumns:")) {
                r_msg2(locCfg, "setNumberOfPortraitColumns:", (uint64_t)dockIcons, 0, 0, 0);
                providerOK = providerOK || r_last_call_ok();
                printf("[SBC] dock: provider(%s) portraitCols %llu -> %d\n", dockLocs[li], (unsigned long long)curPCols, dockIcons);
            }
            if (curPRows > 1 && r_responds(locCfg, "setNumberOfPortraitRows:")) {
                r_msg2(locCfg, "setNumberOfPortraitRows:", (uint64_t)dockIcons, 0, 0, 0);
                providerOK = providerOK || r_last_call_ok();
                printf("[SBC] dock: provider(%s) portraitRows %llu -> %d\n", dockLocs[li], (unsigned long long)curPRows, dockIcons);
            }
            if (curLCols > 1 && curLRows == 1 && r_responds(locCfg, "setNumberOfLandscapeColumns:")) {
                r_msg2(locCfg, "setNumberOfLandscapeColumns:", (uint64_t)dockIcons, 0, 0, 0);
                providerOK = providerOK || r_last_call_ok();
                printf("[SBC] dock: provider(%s) landscapeCols %llu -> %d\n", dockLocs[li], (unsigned long long)curLCols, dockIcons);
            } else if (curLRows > 1 && r_responds(locCfg, "setNumberOfLandscapeRows:")) {
                r_msg2(locCfg, "setNumberOfLandscapeRows:", (uint64_t)dockIcons, 0, 0, 0);
                providerOK = providerOK || r_last_call_ok();
                printf("[SBC] dock: provider(%s) landscapeRows %llu -> %d\n", dockLocs[li], (unsigned long long)curLRows, dockIcons);
                if (curLCols > 1 && r_responds(locCfg, "setNumberOfLandscapeColumns:")) {
                    r_msg2(locCfg, "setNumberOfLandscapeColumns:", 1, 0, 0, 0);
                    printf("[SBC] dock: provider(%s) landscapeCols %llu -> 1 (vertical dock)\n", dockLocs[li], (unsigned long long)curLCols);
                }
            }
        }
    }

    uint64_t dock = resolve_dock_list_view(mgr, iconCtrl);
    if (!dock) {
        printf("[SBC] dock: nil dockListView (providerOK=%d)\n", providerOK);
        return providerOK;
    }

    uint64_t fdc = mgr ? try_msg0(mgr, "floatingDockViewController") : 0;
    if (!r_is_objc_ptr(fdc) && iconCtrl) fdc = try_msg0(iconCtrl, "floatingDockViewController");
    bool isFloatingDock = r_is_objc_ptr(fdc);

    if (isFloatingDock) {
        if (r_responds(dock, "setAutomaticallyAdjustsLayoutMetricsToFit:")) {
            r_msg2(dock, "setAutomaticallyAdjustsLayoutMetricsToFit:", 1, 0, 0, 0);
            printf("[SBC] dock: floatingDock autoFit=YES\n");
        }
    } else {
        disable_list_autofit(dock, "dockListView");
    }

    uint64_t model = try_msg0(dock, "model");
    if (!model) model = try_msg0(dock, "iconListModel");
    if (!model) model = try_msg0(dock, "displayedModel");
    if (model && r_responds(model, "gridSize") && r_responds(model, "setGridSize:")) {
        uint64_t oldGrid = r_msg2(model, "gridSize", 0, 0, 0, 0) & 0xffffffffULL;
        if (r_last_call_ok()) {
            uint64_t newGrid = (oldGrid & 0xffff0000ULL) | (uint64_t)dockIcons;
            r_msg2(model, "setGridSize:", newGrid, 0, 0, 0);
            uint64_t afterGrid = r_last_call_ok() ? r_msg2(model, "gridSize", 0, 0, 0, 0) & 0xffffffffULL : 0;
            modelOK = r_last_call_ok() && afterGrid == newGrid;
            printf("[SBC] dock: gridSize 0x%llx -> 0x%llx%s\n", oldGrid, afterGrid,
                   modelOK ? "" : " (NOT verified)");
        }
    }

    uint64_t layout = try_msg0(dock, "layout");
    if (layout) {
        uint64_t cfg = try_msg0(layout, "layoutConfiguration");
        uint64_t curPCols = r_responds(cfg, "numberOfPortraitColumns") ? r_msg2(cfg, "numberOfPortraitColumns", 0, 0, 0, 0) : 0;
        uint64_t curPRows = r_responds(cfg, "numberOfPortraitRows") ? r_msg2(cfg, "numberOfPortraitRows", 0, 0, 0, 0) : 0;
        uint64_t curLCols = r_responds(cfg, "numberOfLandscapeColumns") ? r_msg2(cfg, "numberOfLandscapeColumns", 0, 0, 0, 0) : 0;
        uint64_t curLRows = r_responds(cfg, "numberOfLandscapeRows") ? r_msg2(cfg, "numberOfLandscapeRows", 0, 0, 0, 0) : 0;
        printf("[SBC] dock: cfg before portrait=%llux%llu landscape=%llux%llu\n",
               (unsigned long long)curPCols, (unsigned long long)curPRows,
               (unsigned long long)curLCols, (unsigned long long)curLRows);
        if (curPCols > 1 && r_responds(cfg, "setNumberOfPortraitColumns:")) {
            r_msg2(cfg, "setNumberOfPortraitColumns:", (uint64_t)dockIcons, 0, 0, 0);
            cfgOK = r_last_call_ok() || cfgOK;
            printf("[SBC] dock: portraitColumns %llu -> %d\n", (unsigned long long)curPCols, dockIcons);
        }
        if (curPRows > 1 && r_responds(cfg, "setNumberOfPortraitRows:")) {
            r_msg2(cfg, "setNumberOfPortraitRows:", (uint64_t)dockIcons, 0, 0, 0);
            cfgOK = r_last_call_ok() || cfgOK;
            printf("[SBC] dock: portraitRows %llu -> %d\n", (unsigned long long)curPRows, dockIcons);
        }
        if (curLCols > 1 && curLRows == 1 && r_responds(cfg, "setNumberOfLandscapeColumns:")) {
            r_msg2(cfg, "setNumberOfLandscapeColumns:", (uint64_t)dockIcons, 0, 0, 0);
            cfgOK = r_last_call_ok() || cfgOK;
            printf("[SBC] dock: landscapeColumns %llu -> %d\n", (unsigned long long)curLCols, dockIcons);
        } else if (curLRows > 1 && r_responds(cfg, "setNumberOfLandscapeRows:")) {
            r_msg2(cfg, "setNumberOfLandscapeRows:", (uint64_t)dockIcons, 0, 0, 0);
            cfgOK = r_last_call_ok() || cfgOK;
            printf("[SBC] dock: landscapeRows %llu -> %d\n", (unsigned long long)curLRows, dockIcons);
            if (curLCols > 1 && r_responds(cfg, "setNumberOfLandscapeColumns:")) {
                r_msg2(cfg, "setNumberOfLandscapeColumns:", 1, 0, 0, 0);
                printf("[SBC] dock: landscapeCols %llu -> 1 (vertical dock)\n", (unsigned long long)curLCols);
            }
        }
    }

    if (isFloatingDock) {
        uint64_t fdv = try_msg0(fdc, "dockView");
        if (!r_is_objc_ptr(fdv)) fdv = try_msg0(fdc, "floatingDockView");
        uint64_t fdcView = try_msg0(fdc, "view");
        if (!r_is_objc_ptr(fdv)) fdv = fdcView;
        if (r_responds(dock, "setIconsNeedLayout")) r_perform_main(dock, r_sel("setIconsNeedLayout"), 0, false);
        if (r_responds(dock, "layoutIconsIfNeeded")) r_perform_main(dock, r_sel("layoutIconsIfNeeded"), 0, false);
        if (r_is_objc_ptr(fdv) && r_responds(fdv, "updateMainPlatterMetrics")) {
            r_perform_main(fdv, r_sel("updateMainPlatterMetrics"), 0, false);
        }
        uint64_t layoutViews[2] = { fdv, fdcView };
        for (int i = 0; i < 2; i++) {
            uint64_t v = layoutViews[i];
            if (!r_is_objc_ptr(v)) continue;
            if (i == 1 && v == layoutViews[0]) continue;
            if (r_responds(v, "setNeedsLayout")) r_perform_main(v, r_sel("setNeedsLayout"), 0, false);
            if (r_responds(v, "layoutIfNeeded")) r_perform_main(v, r_sel("layoutIfNeeded"), 0, false);
        }
        // Patch floating docks across all SBWindowScenes (iPhone Duo has separate outer & inner scenes)
        if (patch_all_scene_floating_docks(dockIcons, fdc)) {
            cfgOK = true;
        }
    }

    if (r_responds(dock, "setNeedsLayout")) {
        uint64_t selSetNeedsLayout = r_sel("setNeedsLayout");
        r_perform_main(dock, selSetNeedsLayout, 0, false);
    }
    if (r_responds(dock, "layoutIconsNow")) {
        r_perform_main(dock, r_sel("layoutIconsNow"), 0, false);
    }
    // Walk up 3 superviews so the floating dock platter pill re-measures too.
    uint64_t sup = r_responds(dock, "superview") ? try_msg0(dock, "superview") : 0;
    for (int i = 0; i < 3 && r_is_objc_ptr(sup); i++) {
        if (r_responds(sup, "setNeedsLayout")) {
            r_perform_main(sup, r_sel("setNeedsLayout"), 0, false);
        }
        if (r_responds(sup, "layoutIfNeeded")) {
            r_perform_main(sup, r_sel("layoutIfNeeded"), 0, false);
        }
        sup = r_responds(sup, "superview") ? try_msg0(sup, "superview") : 0;
    }
    if (!modelOK && !cfgOK && !providerOK) printf("[SBC] dock: no lever took the new size\n");
    return modelOK || cfgOK || providerOK;
}

// Icon arrays are transient: changing a grid or moving an icon can replace
// them between two RemoteCall messages. Return an explicitly retained array
// so a following count/objectAtIndex: cannot target a deallocated instance.
static uint64_t model_icons_retained(uint64_t model)
{
    uint64_t stableModel = retain_remote_object(model);
    if (!stableModel) return 0;
    uint64_t icons = try_msg0(stableModel, "icons");
    if (!icons) icons = try_msg0(stableModel, "allIcons");
    if (!icons) icons = try_msg0(stableModel, "visibleIcons");
    if (!icons) icons = try_msg0(stableModel, "displayedIcons");
    uint64_t retainedIcons = retain_remote_object(icons);
    release_remote_object(stableModel);
    return retainedIcons;
}

static bool icon_matches_bundle(uint64_t icon, const char *bundleID)
{
    if (!r_is_objc_ptr(icon) || !bundleID || !bundleID[0]) return false;

    // Only use the known-safe SBApplication bundle path. Some legacy icon
    // identifier getters advertise Objective-C-looking return values but
    // actually return private payloads; probing those with
    // respondsToSelector: can terminate SpringBoard with a PAC exception.
    if (!r_responds(icon, "application")) return false;
    uint64_t app = r_msg2(icon, "application", 0, 0, 0, 0);
    if (!r_is_objc_ptr(app) || !r_responds(app, "bundleIdentifier")) return false;
    uint64_t value = r_msg2(app, "bundleIdentifier", 0, 0, 0, 0);
    char actual[192] = {0};
    return r_is_objc_ptr(value) &&
           r_read_nsstring(value, actual, sizeof(actual)) &&
           strcmp(actual, bundleID) == 0;
}

static uint64_t find_icon_in_array_by_bundle(uint64_t icons, uint64_t listView,
                                             const char *bundleID,
                                             uint64_t *indexOut)
{
    if (!r_is_objc_ptr(icons) || !r_responds(icons, "count") ||
        !r_responds(icons, "objectAtIndex:")) return 0;
    uint64_t count = r_msg2_main(icons, "count", 0, 0, 0, 0);
    if (!r_last_main_ok()) return 0;
    uint64_t limit = count < 256 ? count : 256;
    const char *viewSels[] = {
        "displayedIconViewForIcon:",
        "iconViewForIcon:",
        "_iconViewForIcon:",
        NULL,
    };
    // Whether listView implements each selector is the same for every icon;
    // probe each one at most once per search (-1 = not probed yet).
    int viewSelOK[3] = { -1, -1, -1 };
    for (uint64_t i = 0; i < limit; i++) {
        uint64_t candidate = r_msg2_main(icons, "objectAtIndex:", i, 0, 0, 0);
        bool matched = icon_matches_bundle(candidate, bundleID);
        if (!matched && r_is_objc_ptr(listView)) {
            for (int s = 0; viewSels[s] && !matched; s++) {
                if (viewSelOK[s] < 0)
                    viewSelOK[s] = r_responds_main(listView, viewSels[s]) ? 1 : 0;
                if (!viewSelOK[s]) continue;
                uint64_t iconView = r_msg2_main(
                    listView, viewSels[s], candidate, 0, 0, 0);
                uint64_t displayedIcon = try_msg0(iconView, "icon");
                matched = icon_matches_bundle(displayedIcon, bundleID);
            }
        }
        if (!matched) continue;
        if (indexOut) *indexOut = i;
        return candidate;
    }
    return 0;
}

// Which of the mutation selectors a model has. Page and Dock models can be of
// different classes, so each is asked.
// 0 removeIcon:, 1 removeIconAtIndex:, 2 unsupported
static int remove_sel_for(uint64_t model)
{
    return r_responds(model, "removeIcon:") ? 0
         : r_responds(model, "removeIconAtIndex:") ? 1 : 2;
}

// 0 insertIcon:atIndex:, 1 addIcon:, 2 unsupported
static int insert_sel_for(uint64_t model)
{
    return r_responds(model, "insertIcon:atIndex:") ? 0
         : r_responds(model, "addIcon:") ? 1 : 2;
}

static bool model_can_remove(uint64_t model)
{
    return remove_sel_for(model) != 2;
}

static bool model_can_insert(uint64_t model)
{
    return insert_sel_for(model) != 2;
}

static bool remove_icon_from_model(uint64_t model, uint64_t index, uint64_t icon)
{
    int sel = remove_sel_for(model);
    if (sel == 2) return false;
    if (sel == 0) {
        r_msg2_main(model, "removeIcon:", icon, 0, 0, 0);
    } else {
        r_msg2_main(model, "removeIconAtIndex:", index, 0, 0, 0);
    }
    // false = the main-thread call didn't complete; it may or may not have run.
    return r_last_main_ok();
}

static bool insert_icon_into_model(uint64_t model, uint64_t index, uint64_t icon)
{
    int sel = insert_sel_for(model);
    if (sel == 2) return false;
    if (sel == 0) {
        r_msg2_main(model, "insertIcon:atIndex:", icon, index, 0, 0);
    } else {
        r_msg2_main(model, "addIcon:", icon, 0, 0, 0);
    }
    // false = the main-thread call didn't complete; it may or may not have run.
    return r_last_main_ok();
}

static uint64_t icon_array_count(uint64_t model);

static bool auto_add_app_to_dock(uint64_t iconCtrl, int dockIcons, const char *bundleID)
{
    if (!bundleID || !bundleID[0]) {
        printf("[SBC:DOCKAPP] no bundle identifier selected\n");
        return false;
    }

    uint64_t mgr = try_msg0(iconCtrl, "iconManager");
    uint64_t dockView = resolve_dock_list_view(mgr, iconCtrl);
    uint64_t dockModel = list_view_model(dockView);
    if (!r_is_objc_ptr(dockModel)) {
        printf("[SBC:DOCKAPP] dock model unavailable\n");
        return false;
    }

    uint64_t iconModel = try_msg0(mgr, "iconModel");
    if (!iconModel) iconModel = try_msg0(iconCtrl, "model");
    if (!iconModel) iconModel = try_msg0(iconCtrl, "iconModel");
    if (!r_is_objc_ptr(iconModel) ||
        !r_responds(iconModel, "applicationIconForBundleIdentifier:")) {
        printf("[SBC:DOCKAPP] application icon lookup unavailable\n");
        return false;
    }

    uint64_t bundle = r_nsstr_retained(bundleID);
    uint64_t icon = bundle
        ? r_msg2_main(iconModel, "applicationIconForBundleIdentifier:", bundle, 0, 0, 0)
        : 0;
    release_remote_object(bundle);
    if (!r_is_objc_ptr(icon)) {
        // The configured dock app simply isn't installed on this device. That is
        // not a failure of the home-screen customization — there's just nothing to
        // move. Returning false here marked the whole SBCustomizer apply as failed
        // (ok = ... && dockAppOK), which showed a spurious "pending change"
        // on devices without that app (e.g. iOS 17 test devices without Watusi).
        printf("[SBC:DOCKAPP] app not installed bundle=%s — skipping (not a failure)\n", bundleID);
        log_user("[SBC] Dock app %s isn't installed, so nothing was added. Pick another with Choose Dock App.\n", bundleID);
        return true;
    }

    uint64_t dockIconsArray = model_icons_retained(dockModel);
    uint64_t dockMatchIndex = 0;
    uint64_t dockMatch = find_icon_in_array_by_bundle(
        dockIconsArray, dockView, bundleID, &dockMatchIndex);
    if (r_is_objc_ptr(dockMatch)) {
        release_remote_object(dockIconsArray);
        printf("[SBC:DOCKAPP] already in dock bundle=%s\n", bundleID);
        return true;
    }
    uint64_t dockCount = r_is_objc_ptr(dockIconsArray)
        ? r_msg2_main(dockIconsArray, "count", 0, 0, 0, 0) : 0;
    release_remote_object(dockIconsArray);
    if (dockCount >= (uint64_t)dockIcons) {
        printf("[SBC:DOCKAPP] dock full count=%llu capacity=%d bundle=%s\n",
               dockCount, dockIcons, bundleID);
        log_user("[SBC] The Dock is full, so %s wasn't added. Raise Dock icons or move an app out of the Dock.\n", bundleID);
        return false;
    }

    uint64_t rootFolder = try_msg0(mgr, "rootFolderController");
    uint64_t sourceModel = 0;
    uint64_t sourceIndex = 0;
    uint64_t sourcePage = UINT64_MAX;
    if (r_is_objc_ptr(rootFolder) &&
        r_responds(rootFolder, "iconListViewCount") &&
        r_responds(rootFolder, "iconListViewAtIndex:")) {
        uint64_t pages = r_msg2_main(rootFolder, "iconListViewCount", 0, 0, 0, 0);
        uint64_t limit = pages < 64 ? pages : 64;
        for (uint64_t i = 0; i < limit; i++) {
            uint64_t listView = r_msg2_main(rootFolder, "iconListViewAtIndex:", i, 0, 0, 0);
            uint64_t candidate = list_view_model(listView);
            uint64_t icons = model_icons_retained(candidate);
            uint64_t matched = find_icon_in_array_by_bundle(
                icons, listView, bundleID, &sourceIndex);
            if (!r_is_objc_ptr(matched)) {
                release_remote_object(icons);
                continue;
            }
            uint64_t retainedIcon = retain_remote_object(matched);
            uint64_t retainedModel = retain_remote_object(candidate);
            release_remote_object(icons);
            if (!retainedIcon || !retainedModel) {
                release_remote_object(retainedIcon);
                release_remote_object(retainedModel);
                continue;
            }
            icon = retainedIcon;
            sourceModel = retainedModel;
            sourcePage = i;
            break;
        }
    }
    if (!r_is_objc_ptr(sourceModel)) {
        printf("[SBC:DOCKAPP] top-level source not found; refusing duplicate insertion bundle=%s\n",
               bundleID);
        log_user("[SBC] %s isn't on a Home Screen page, so it wasn't added to the Dock. Move it out of its folder or the App Library first.\n", bundleID);
        return false;
    }

    bool canRemove = model_can_remove(sourceModel);
    bool canInsert = model_can_insert(dockModel);
    if (!canRemove || !canInsert) {
        printf("[SBC:DOCKAPP] mutation selectors unavailable remove=%d insert=%d\n",
               canRemove, canInsert);
        release_remote_object(sourceModel);
        release_remote_object(icon);
        return false;
    }

    uint64_t sourceCountBefore = icon_array_count(sourceModel);
    bool removalConfirmed = remove_icon_from_model(sourceModel, sourceIndex, icon);
    release_remote_object(sourceModel);

    // Removing an icon can rebuild every list model. Reacquire the Dock
    // model before inserting instead of messaging the pre-removal pointer.
    // The removal's own reply proves nothing — a lost reply can mean the
    // removal still ran, and treating that as "nothing moved" would leave
    // the icon detached from every page until the next respring. The page
    // count is authoritative.
    mgr = try_msg0(iconCtrl, "iconManager");
    rootFolder = try_msg0(mgr, "rootFolderController");
    uint64_t sourceCountAfter = UINT64_MAX;
    for (int attempt = 0; attempt < 5; attempt++) {
        uint64_t sourceView = r_msg2_main(
            rootFolder, "iconListViewAtIndex:", sourcePage, 0, 0, 0);
        sourceCountAfter = icon_array_count(list_view_model(sourceView));
        if (sourceCountBefore != UINT64_MAX &&
            (sourceCountAfter + 1 == sourceCountBefore ||
             (!removalConfirmed && sourceCountAfter == sourceCountBefore))) break;
        usleep(5000);
        mgr = try_msg0(iconCtrl, "iconManager");
        rootFolder = try_msg0(mgr, "rootFolderController");
    }
    if (sourceCountBefore == UINT64_MAX || sourceCountAfter == UINT64_MAX ||
        (sourceCountAfter + 1 != sourceCountBefore && sourceCountAfter != sourceCountBefore)) {
        printf("[SBC:DOCKAPP] page[%llu] removal count mismatch %llu -> %llu; aborting Dock insert\n",
               sourcePage, sourceCountBefore, sourceCountAfter);
        release_remote_object(icon);
        return false;
    }
    if (sourceCountAfter == sourceCountBefore) {
        // The removal verifiably did not run: nothing moved, clean stop.
        printf("[SBC:DOCKAPP] source removal %s — not moving bundle=%s\n",
               removalConfirmed ? "confirmed but the count never dropped"
                                : "reply lost and the removal did not run",
               bundleID);
        release_remote_object(icon);
        return false;
    }
    if (!removalConfirmed)
        printf("[SBC:DOCKAPP] removal reply lost but the removal ran; continuing\n");

    dockView = resolve_dock_list_view(mgr, iconCtrl);
    dockModel = list_view_model(dockView);
    // The verification below is authoritative: a failed status doesn't mean
    // the insert didn't run, and restoring an icon that did land duplicates it.
    insert_icon_into_model(dockModel, dockCount, icon);
    bool inserted = true;
    mgr = try_msg0(iconCtrl, "iconManager");
    dockView = resolve_dock_list_view(mgr, iconCtrl);
    dockModel = list_view_model(dockView);
    uint64_t verifyIcons = model_icons_retained(dockModel);
    inserted = inserted && r_is_objc_ptr(find_icon_in_array_by_bundle(
        verifyIcons, dockView, bundleID, NULL)) &&
        icon_array_count(dockModel) == dockCount + 1;
    release_remote_object(verifyIcons);
    if (!inserted) {
        printf("[SBC:DOCKAPP] insertion failed; restoring page[%llu]\n", sourcePage);
        // The restore insert's reply proves nothing either (a lost reply can
        // mean it ran), so the page count is authoritative: retry only while
        // the icon is verifiably absent — never a blind re-insert that could
        // duplicate it. Without this, one lost reply here strands the icon
        // outside every model until the next respring.
        bool restored = false;
        for (int attempt = 0; attempt < 3 && !restored; attempt++) {
            rootFolder = try_msg0(mgr, "rootFolderController");
            uint64_t restoreView = r_msg2_main(
                rootFolder, "iconListViewAtIndex:", sourcePage, 0, 0, 0);
            insert_icon_into_model(list_view_model(restoreView), sourceIndex, icon);
            uint64_t restoreCount = UINT64_MAX;
            for (int settle = 0; settle < 5; settle++) {
                mgr = try_msg0(iconCtrl, "iconManager");
                rootFolder = try_msg0(mgr, "rootFolderController");
                restoreView = r_msg2_main(
                    rootFolder, "iconListViewAtIndex:", sourcePage, 0, 0, 0);
                restoreCount = icon_array_count(list_view_model(restoreView));
                if (restoreCount == sourceCountBefore) { restored = true; break; }
                usleep(5000);
            }
            if (restored) break;
            if (restoreCount == UINT64_MAX) break;   // can't verify: a blind retry could duplicate
            printf("[SBC:DOCKAPP] restore attempt %d unconfirmed (count %llu != %llu); retrying\n",
                   attempt + 1, restoreCount, sourceCountBefore);
        }
        if (!restored)
            printf("[SBC:DOCKAPP] RESTORE FAILED bundle=%s — the icon may be missing until the next respring\n",
                   bundleID);
        release_remote_object(icon);
        return false;
    }

    if (r_responds(dockView, "setNeedsLayout")) {
        r_perform_main(dockView, r_sel("setNeedsLayout"), 0, false);
    }
    release_remote_object(icon);
    printf("[SBC:DOCKAPP] moved bundle=%s to dock index=%llu\n", bundleID, dockCount);
    return true;
}

// Hide the app-name labels on iOS 17. The layout configs expose no label toggle
// there (issue #7: the provider-level setShowsLabels: works on iOS 18 but is a
// no-op on 17); the lever is per icon view — SBIconView responds to
// -setLabelHidden:. Called after the grid so moved or rebuilt views are
// covered, and from the Hide Labels live loop.
//
// Same fast path as the HSSCALE icon resize: only -subviews is fetched on the
// main thread (a worker-thread view walk PAC-crashes SpringBoard); the retained
// snapshot is read on the worker thread, and the mutation is one prebuilt
// -setLabelHidden: invocation retargeted per view plus a direct
// performSelectorOnMainThread: of -_updateLabel. ~5 round trips per icon
// instead of ~5 main-thread hops (~115).
static int set_icon_views_label_hidden(uint64_t listView, uint64_t wantHidden,
                                       uint64_t *invHidden, int *changed)
{
    uint64_t clsIconView = r_class("SBIconView");
    uint64_t selIsHidden = r_sel("isLabelHidden");
    uint64_t selUpdate   = r_sel("_updateLabel");
    if (!r_is_objc_ptr(listView) || !clsIconView) return 0;

    uint64_t subs = r_msg2_main_retained(listView, "subviews");
    if (!subs) return 0;
    uint64_t views[512];
    int n = r_array_items_of_class(subs, clsIconView, views, 512);
    for (int i = 0; i < n; i++) {
        uint64_t v = views[i];
        // BOOL return: only the low byte is defined.
        if ((r_msg(v, selIsHidden, 0, 0, 0, 0) & 0xff) == wantHidden) continue;   // already right
        if (!*invHidden) {
            uint8_t arg = wantHidden ? 1 : 0;
            *invHidden = r_invocation_retained(v, "setLabelHidden:", &arg, sizeof(arg));
            if (!*invHidden) break;
        }
        // Count (and refresh) only views whose setLabelHidden: verifiably ran.
        if (!r_invocation_invoke_main(*invHidden, v)) continue;
        r_perform_main(v, selUpdate, 0, true);
        (*changed)++;
    }
    r_release(subs);
    return n;
}

static int hide_home_icon_labels(uint64_t iconCtrl)
{
    uint64_t mgr = try_msg0(iconCtrl, "iconManager");
    uint64_t rootFolder = try_msg0(mgr, "rootFolderController");
    if (!r_is_objc_ptr(rootFolder) ||
        !r_responds(rootFolder, "iconListViewCount") ||
        !r_responds(rootFolder, "iconListViewAtIndex:")) {
        printf("[SBC] labels: no list-view accessors\n");
        return 0;
    }
    if (!r_class("SBIconView") || !r_sel("setLabelHidden:")) {
        printf("[SBC] labels: SBIconView/setLabelHidden: missing\n");
        return 0;
    }

    uint64_t pages = r_msg2_main(rootFolder, "iconListViewCount", 0, 0, 0, 0);
    if (pages > 64) pages = 64;
    int hidden = 0;
    uint64_t invHidden = 0;
    for (uint64_t p = 0; p < pages; p++) {
        uint64_t lv = r_msg2_main(rootFolder, "iconListViewAtIndex:", p, 0, 0, 0);
        set_icon_views_label_hidden(lv, 1, &invHidden, &hidden);
    }
    r_release(invHidden);
    if (hidden) printf("[SBC] labels: hid %d icon view(s)\n", hidden);
    return hidden;
}

// Public entry point: resolve the icon controller and hide labels. Called as the
// LAST home-screen step (after HSSCALE's relayout) so our own relayout can't undo
// it. Returns the number of icon views hidden.
int sbcustomizer_hide_home_labels_in_session(void)
{
    uint64_t cls = r_class("SBIconController");
    uint64_t iconCtrl = cls ? r_msg2(cls, "sharedInstance", 0, 0, 0, 0) : 0;
    if (!r_is_objc_ptr(iconCtrl)) { printf("[SBC] labels: no SBIconController\n"); return 0; }
    return hide_home_icon_labels(iconCtrl);
}

// Durable iOS 17 Hide Labels: instead of chasing per-view setLabelHidden: with a
// live loop, repoint -[SBIconView _shouldShowLabel] at -[NSObject isProxy] (which
// returns NO) via a remote method_setImplementation. Every icon view then computes
// "no label" at build time — including off-screen pages when they are lazily
// rebuilt on a swipe — so labels stay hidden across swipes and lock/unlock with no
// polling and no keep-alive. method_setImplementation runs inside SpringBoard so it
// signs the new IMP (PAC) itself, and isProxy is a real in-image function, so there
// is no gadget to hunt or pointer to forge. The original IMP is saved so the toggle
// can restore it (a respring also clears it). Same technique as the iOS 17 App
// Library disable (ds_force_method_zero in springboard_tweaks.m).
// The genuine original -[SBIconView _shouldShowLabel] IMP, captured when WE install
// the hook, so an explicit toggle-off can put it back. Only valid within the same
// SpringBoard session that installed it; a respring makes it stale, so it is dropped
// as soon as we observe the hook is no longer live (see the hook-active check).
static uint64_t g_labels_shouldshow_old_imp = 0;

// The mirror of the hide hook, for Dock Labels on iOS 17.
//
// -[NSObject isProxy] returns NO and -[NSProxy isProxy] returns YES: a
// documented pair of real in-image functions with the same signature, so the
// same method_setImplementation trick points _shouldShowLabel at either answer
// with no gadget to hunt and no pointer to forge. SpringBoard signs the IMP
// (PAC) itself, as it does for the NO direction above.
//
// Both directions write the SAME method, so Hide Labels and Dock Labels cannot
// both hold it on iOS 17. The caller checks that; this just resolves.
static int labels_resolve_show_hook(uint64_t *methodOut, uint64_t *trueIMPOut)
{
    uint64_t clsIconView   = r_class("SBIconView");
    uint64_t selShouldShow = r_sel("_shouldShowLabel");
    uint64_t NSProxy       = r_class("NSProxy");
    uint64_t selTrue       = r_sel("isProxy");   // -[NSProxy isProxy] => YES
    if (!r_is_objc_ptr(clsIconView) || !selShouldShow ||
        !r_is_objc_ptr(NSProxy) || !selTrue) return 0;
    uint64_t method = r_dlsym_call(R_TIMEOUT, "class_getInstanceMethod",
                                   clsIconView, selShouldShow, 0, 0, 0, 0, 0, 0);
    uint64_t trueMethod = r_dlsym_call(R_TIMEOUT, "class_getInstanceMethod",
                                       NSProxy, selTrue, 0, 0, 0, 0, 0, 0);
    uint64_t trueIMP = trueMethod
        ? r_dlsym_call(R_TIMEOUT, "method_getImplementation",
                       trueMethod, 0, 0, 0, 0, 0, 0, 0)
        : 0;
    if (!method || !trueIMP) return 0;

    // Sanity: NSProxy's isProxy must be a DIFFERENT function from NSObject's,
    // or we would be installing the NO answer while believing it is YES.
    uint64_t NSObject = r_class("NSObject");
    uint64_t falseMethod = NSObject
        ? r_dlsym_call(R_TIMEOUT, "class_getInstanceMethod",
                       NSObject, selTrue, 0, 0, 0, 0, 0, 0)
        : 0;
    uint64_t falseIMP = falseMethod
        ? r_dlsym_call(R_TIMEOUT, "method_getImplementation",
                       falseMethod, 0, 0, 0, 0, 0, 0, 0)
        : 0;
    if (falseIMP && falseIMP == trueIMP) {
        printf("[SBC] dock labels: NSProxy/NSObject isProxy share an IMP; refusing to hook\n");
        return 0;
    }

    if (methodOut)  *methodOut = method;
    if (trueIMPOut) *trueIMPOut = trueIMP;
    return 1;
}

// Install the YES answer. Only called once the probe has shown that this dock
// icon's _shouldShowLabel really does answer NO -- that is the condition where
// this is the right lever, and the only one where it is worth rewriting a
// method table inside SpringBoard.
int sbcustomizer_swizzle_labels_shown(void)
{
    uint64_t method = 0, trueIMP = 0;
    if (!labels_resolve_show_hook(&method, &trueIMP)) {
        printf("[SBC] dock labels: show hook unavailable (no session or selector missing)\n");
        return 0;
    }
    // Same idempotence rule as the hide hook: never rewrite a live method table
    // that already holds our IMP. Re-writing it (and flushing the cache) while
    // SpringBoard animates icons can branch through a half-updated IMP.
    uint64_t curIMP = r_dlsym_call(R_TIMEOUT, "method_getImplementation",
                                   method, 0, 0, 0, 0, 0, 0, 0);
    if (curIMP == trueIMP) {
        printf("[SBC] dock labels: _shouldShowLabel already forced YES; leaving as-is\n");
        return 1;
    }
    uint64_t oldIMP = r_dlsym_call(R_TIMEOUT, "method_setImplementation",
                                   method, trueIMP, 0, 0, 0, 0, 0, 0);
    if (oldIMP && oldIMP != trueIMP) g_labels_shouldshow_old_imp = oldIMP;
    printf("[SBC] dock labels: swizzled SBIconView._shouldShowLabel -> YES oldIMP=0x%llx\n",
           oldIMP);
    return oldIMP != 0;
}

// Resolve the pieces once. Returns 0 (and leaves outs untouched) if unavailable
// (e.g. no live SpringBoard session yet).
static int labels_resolve_hook(uint64_t *methodOut, uint64_t *falseIMPOut)
{
    uint64_t clsIconView  = r_class("SBIconView");
    uint64_t selShouldShow = r_sel("_shouldShowLabel");
    uint64_t NSObject     = r_class("NSObject");
    uint64_t selFalse     = r_sel("isProxy");   // -(BOOL)isProxy => NO
    if (!r_is_objc_ptr(clsIconView) || !selShouldShow ||
        !r_is_objc_ptr(NSObject) || !selFalse) return 0;
    uint64_t method = r_dlsym_call(R_TIMEOUT, "class_getInstanceMethod",
                                   clsIconView, selShouldShow, 0, 0, 0, 0, 0, 0);
    uint64_t falseMethod = r_dlsym_call(R_TIMEOUT, "class_getInstanceMethod",
                                        NSObject, selFalse, 0, 0, 0, 0, 0, 0);
    uint64_t falseIMP = falseMethod
        ? r_dlsym_call(R_TIMEOUT, "method_getImplementation",
                       falseMethod, 0, 0, 0, 0, 0, 0, 0)
        : 0;
    if (!method || !falseIMP) return 0;
    if (methodOut)   *methodOut = method;
    if (falseIMPOut) *falseIMPOut = falseIMP;
    return 1;
}

// Authoritative: read SpringBoard's LIVE _shouldShowLabel IMP and compare it to
// isProxy's. This is the truth (the hook lives in SpringBoard's method table, not in
// our process), so it correctly reports "gone" after a respring even though our
// process is still running. Needs a live session; returns 0 if it can't check.
int sbcustomizer_home_labels_hook_active(void)
{
    uint64_t method = 0, falseIMP = 0;
    if (!labels_resolve_hook(&method, &falseIMP)) return 0;
    uint64_t curIMP = r_dlsym_call(R_TIMEOUT, "method_getImplementation",
                                   method, 0, 0, 0, 0, 0, 0, 0);
    int active = (curIMP && curIMP == falseIMP) ? 1 : 0;
    // If the hook is gone (respring), any saved "original" is from a dead session
    // and must not be used to restore — drop it.
    if (!active) g_labels_shouldshow_old_imp = 0;
    return active;
}

// Drop our saved-original record WITHOUT touching SpringBoard. Used when the session
// died; the hook (if any) stays in SpringBoard and is re-detected authoritatively.
void sbcustomizer_forget_home_labels_hook_state(void)
{
    g_labels_shouldshow_old_imp = 0;
}

int sbcustomizer_swizzle_home_labels_hidden(void)
{
    uint64_t method = 0, falseIMP = 0;
    if (!labels_resolve_hook(&method, &falseIMP)) {
        printf("[SBC] labels: hook unavailable (no session or selector missing)\n");
        return 0;
    }
    // Idempotent against the LIVE method table: if _shouldShowLabel already points at
    // our NO-IMP, do NOT rewrite it. Re-writing the table (with its cache flush) while
    // SpringBoard animates icons races with concurrent objc_msgSend on its worker
    // threads and can branch through a half-updated IMP -> crash. So we only ever
    // write when the hook is genuinely absent (first apply, or after a respring).
    uint64_t curIMP = r_dlsym_call(R_TIMEOUT, "method_getImplementation",
                                   method, 0, 0, 0, 0, 0, 0, 0);
    if (curIMP == falseIMP) {
        printf("[SBC] labels: _shouldShowLabel already hooked; leaving as-is\n");
        return 1;
    }
    uint64_t oldIMP = r_dlsym_call(R_TIMEOUT, "method_setImplementation",
                                   method, falseIMP, 0, 0, 0, 0, 0, 0);
    if (oldIMP && oldIMP != falseIMP) g_labels_shouldshow_old_imp = oldIMP;
    printf("[SBC] labels: swizzled SBIconView._shouldShowLabel -> NO oldIMP=0x%llx\n",
           oldIMP);
    return oldIMP != 0;
}

int sbcustomizer_restore_home_labels(void)
{
    if (!g_labels_shouldshow_old_imp) return 0;   // nothing we can safely restore
    uint64_t method = 0, falseIMP = 0;
    if (!labels_resolve_hook(&method, &falseIMP)) return 0;
    // Only restore if OUR hook is still the current IMP; otherwise a respring already
    // cleared it and the saved pointer is stale. Either direction counts: Hide Labels
    // installs the NO answer and Dock Labels the YES one, both over this same method.
    uint64_t trueIMP = 0, showMethod = 0;
    (void)labels_resolve_show_hook(&showMethod, &trueIMP);
    uint64_t curIMP = r_dlsym_call(R_TIMEOUT, "method_getImplementation",
                                   method, 0, 0, 0, 0, 0, 0, 0);
    if (curIMP != falseIMP && !(trueIMP && curIMP == trueIMP)) {
        g_labels_shouldshow_old_imp = 0;
        return 0;
    }
    r_dlsym_call(R_TIMEOUT, "method_setImplementation",
                 method, g_labels_shouldshow_old_imp, 0, 0, 0, 0, 0, 0);
    printf("[SBC] labels: restored SBIconView._shouldShowLabel\n");
    g_labels_shouldshow_old_imp = 0;
    return 1;
}

// Cheap identity of the currently-shown home-screen page (its SBIconListView
// pointer). The live loop polls this every tick and only does the full label
// walk when it changes (a swipe), so it can poll fast without hammering.
uint64_t sbcustomizer_current_page_token(void)
{
    uint64_t cls = r_class("SBIconController");
    uint64_t iconCtrl = cls ? r_msg2(cls, "sharedInstance", 0, 0, 0, 0) : 0;
    if (!r_is_objc_ptr(iconCtrl)) return 0;
    uint64_t mgr = try_msg0(iconCtrl, "iconManager");
    uint64_t rootFolder = try_msg0(mgr, "rootFolderController");
    if (!r_is_objc_ptr(rootFolder) || !r_responds_main(rootFolder, "currentIconListView"))
        return 0;
    return r_msg2_main(rootFolder, "currentIconListView", 0, 0, 0, 0);
}

uint64_t sbcustomizer_dock_list_view(void)
{
    uint64_t cls = r_class("SBIconController");
    uint64_t iconCtrl = cls ? r_msg2(cls, "sharedInstance", 0, 0, 0, 0) : 0;
    uint64_t mgr = r_is_objc_ptr(iconCtrl) ? try_msg0(iconCtrl, "iconManager") : 0;
    uint64_t root = r_is_objc_ptr(mgr) ? try_msg0(mgr, "rootFolderController") : 0;
    uint64_t rootView = r_is_objc_ptr(root) ? try_msg0(root, "rootFolderView") : 0;
    uint64_t dock = r_is_objc_ptr(rootView) ? try_msg0(rootView, "dockListView") : 0;
    if (r_is_objc_ptr(dock)) return dock;
    uint64_t floating = r_is_objc_ptr(mgr) ? try_msg0(mgr, "floatingDockViewController") : 0;
    dock = r_is_objc_ptr(floating) ? try_msg0(floating, "userIconListView") : 0;
    return r_is_objc_ptr(dock) ? dock : 0;
}

static int patch_homescreen_list_models_v3(uint64_t mgr, int cols, int rows)
{
    uint64_t rootFolder = try_msg0(mgr, "rootFolderController");
    if (!r_is_objc_ptr(rootFolder)) {
        printf("[SBC] v3: nil rootFolderController\n");
        return 0;
    }

    int touched = 0;
    if (r_responds(rootFolder, "iconListViewCount") &&
        r_responds(rootFolder, "iconListViewAtIndex:")) {
        uint64_t count = r_msg2(rootFolder, "iconListViewCount", 0, 0, 0, 0);
        uint64_t limit = count < 64 ? count : 64;
        printf("[SBC] v3: iconListViewCount=%llu\n", count);
        for (uint64_t i = 0; i < limit; i++) {
            uint64_t listView = r_msg2(rootFolder, "iconListViewAtIndex:", i, 0, 0, 0);
            if (!r_is_objc_ptr(listView)) continue;

            char tag[32];
            snprintf(tag, sizeof(tag), "page[%llu]", i);
            disable_list_autofit(listView, tag);
            if (patch_list_model_grid(listView, tag, cols, rows)) touched++;
        }
    } else if (r_responds(rootFolder, "currentIconListView")) {
        uint64_t current = r_msg2(rootFolder, "currentIconListView", 0, 0, 0, 0);
        disable_list_autofit(current, "currentIconListView");
        if (patch_list_model_grid(current, "currentIconListView", cols, rows)) touched++;
    } else {
        printf("[SBC] v3: no list-view accessor path\n");
    }

    uint64_t dockListView = resolve_dock_list_view(mgr, 0);
    if (r_is_objc_ptr(dockListView)) {
        uint64_t fdc = mgr ? try_msg0(mgr, "floatingDockViewController") : 0;
        if (r_is_objc_ptr(fdc)) {
            if (r_responds(dockListView, "setAutomaticallyAdjustsLayoutMetricsToFit:")) {
                // The iPad's Dock shrinks its icons itself. With auto-fit on top
                // they came out tiny; stock is off, so this also repairs a Dock
                // that Beta 7 to 9 switched on.
                bool isPad = UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPad;
                r_msg2_main(dockListView, "setAutomaticallyAdjustsLayoutMetricsToFit:", isPad ? 0 : 1, 0, 0, 0);
                printf("[SBC] v3: floatingDock autoFit=%s\n", isPad ? "NO (stock)" : "YES");
                if (isPad && r_responds(dockListView, "setIconsNeedLayout"))
                    r_msg2_main(dockListView, "setIconsNeedLayout", 0, 0, 0, 0);
            }
        } else {
            disable_list_autofit(dockListView, "dockListView");
        }
    }

    printf("[SBC] v3: patched home list models=%d\n", touched);
    return touched;
}

// iOS 18: force the icon-label switch off for a given icon location via the list
// layout provider. The home screen (SBIconLocationRoot) is handled inline in
// patch_homescreen_grid; each OTHER location (notably folders) has its own layout
// configuration, so the root setShowsLabels: does not reach it — that is why Hide
// Labels left folder icons labelled. Safe no-op if the location, config, or
// selector is absent (and on iOS 17, where setShowsLabels: is a no-op — the
// process-wide _shouldShowLabel swizzle already covers folder icons there).
static bool set_shows_labels_for_location(uint64_t provider, const char *locName, bool shows)
{
    if (!provider || !locName) return false;
    uint64_t loc = r_cfstr(locName);
    if (!loc || !r_responds(provider, "layoutForIconLocation:")) return false;
    uint64_t layout = r_msg2(provider, "layoutForIconLocation:", loc, 0, 0, 0);
    if (!layout) { printf("[SBC] labels: no layout for %s\n", locName); return false; }
    uint64_t cfg = try_msg0(layout, "layoutConfiguration");
    if (!r_is_objc_ptr(cfg) || !r_responds(cfg, "setShowsLabels:")) {
        printf("[SBC] labels: %s cfg lacks setShowsLabels:\n", locName);
        return false;
    }
    r_msg2(cfg, "setShowsLabels:", shows ? 1 : 0, 0, 0, 0);
    printf("[SBC] labels: showsLabels=%s for %s\n", shows ? "YES" : "NO", locName);
    return true;
}

// Dock labels. Stock iOS draws the dock without app names; the same two levers
// Hide Labels uses can put them back, pointed the other way.
//
//  * iOS 18: the dock is its own icon location with its own layout
//    configuration, so setShowsLabels: on it survives relayouts. This is also
//    why Dock Labels and Hide Labels do not fight on 18 -- Hide Labels only
//    touches SBIconLocationRoot and SBIconLocationFolder.
//  * iOS 17: setShowsLabels: is a no-op there (issue #7), so clear
//    setLabelHidden: on each of the dock's own SBIconViews instead. The walk
//    runs on the main thread; a worker-thread view walk PAC-crashes
//    SpringBoard, same as the home-screen one above.
//
// The per-view pass runs on both versions: on 18 it makes the change visible
// immediately instead of waiting for the next relayout.
//
// Caveat on iOS 17: Hide Labels installs a process-wide _shouldShowLabel hook
// that answers NO for every SBIconView, the dock included. While that hook is
// up a rebuilt dock icon comes back unlabelled no matter what is set here.
static int set_dock_icon_labels(uint64_t iconCtrl, bool show, bool mayForceShowLabels)
{
    uint64_t mgr = try_msg0(iconCtrl, "iconManager");
    if (!mgr) { printf("[SBC] dock labels: nil iconManager\n"); return 0; }

    // Durable lever first, so a later relayout keeps the setting.
    uint64_t provider = try_msg0(mgr, "listLayoutProvider");
    if (provider) {
        set_shows_labels_for_location(provider, "SBIconLocationDock", show);
    }

    uint64_t dock = resolve_dock_list_view(mgr, iconCtrl);
    if (!r_is_objc_ptr(dock)) { printf("[SBC] dock labels: nil dockListView\n"); return 0; }

    uint64_t clsIconView = r_class("SBIconView");
    uint64_t selIsHidden = r_sel("isLabelHidden");
    if (!clsIconView || !r_sel("setLabelHidden:")) {
        printf("[SBC] dock labels: SBIconView/setLabelHidden: missing\n");
        return 0;
    }

    // Report what the first dock icon actually exposes. Clearing labelHidden
    // on four real icon views changed nothing on iOS 17 (chain log
    // 20261004-113402), and the guess that fits both that and Hide Labels
    // working is that _updateLabel computes "_shouldShowLabel && !labelHidden"
    // -- NO for a dock icon either way. Print the pieces rather than keep
    // inferring them. Runs before the relabel pass below, so a forced YES
    // gives that pass something to build.
    uint64_t subs = r_msg2_main_retained(dock, "subviews");
    uint64_t first = 0;
    if (subs) r_array_items_of_class(subs, clsIconView, &first, 1);
    r_release(subs);
    if (first) {
        uint64_t v = first;
        uint64_t selShouldShow = r_sel("_shouldShowLabel");
        int responds = selShouldShow ? r_responds(v, "_shouldShowLabel") : 0;
        uint64_t shouldShow = responds ? r_msg_main(v, selShouldShow, 0, 0, 0, 0) : 2;
        printf("[SBC] dock labels: probe labelHidden=%llu _shouldShowLabel=%s"
               " labelView=%d _labelView=%d iconLabelView=%d alpha=%d\n",
               (unsigned long long)r_msg_main(v, selIsHidden, 0, 0, 0, 0),
               responds ? (shouldShow ? "YES" : "NO") : "absent",
               r_responds(v, "labelView"),
               r_responds(v, "_labelView"),
               r_responds(v, "iconLabelView"),
               r_responds(v, "setIconLabelAlpha:"));

        // Clearing labelHidden is not enough when the icon itself answers
        // "no label here": _updateLabel takes both into account. Force the
        // answer to YES, but only on the evidence of this probe -- never
        // speculatively, because this rewrites a method table inside a live
        // SpringBoard.
        if (show && responds && !shouldShow) {
            if (!mayForceShowLabels) {
                // Caller withheld permission (Hide icon labels holds this same
                // method). Today the caller also passes show=false in that case,
                // so this is belt and braces rather than a path you should see.
                printf("[SBC] dock labels: _shouldShowLabel=NO and forcing not allowed; "
                       "dock follows the home screen\n");
            } else if (sbcustomizer_swizzle_labels_shown()) {
                printf("[SBC] dock labels: forced _shouldShowLabel=YES for this session\n");
            }
        }
    }

    int changed = 0;
    uint64_t invHidden = 0;
    set_icon_views_label_hidden(dock, show ? 0 : 1, &invHidden, &changed);
    r_release(invHidden);

    printf("[SBC] dock labels: %s on %d icon view(s)\n", show ? "shown" : "hidden", changed);
    return changed;
}

// Public entry point. Called as a late home-screen step, after the dock has been
// resized and any auto-dock move has run, so every icon view that will exist is
// there to be relabelled. Session must be open.
int sbcustomizer_set_dock_labels_in_session(bool show, bool mayForceShowLabels)
{
    uint64_t cls = r_class("SBIconController");
    uint64_t iconCtrl = cls ? r_msg2(cls, "sharedInstance", 0, 0, 0, 0) : 0;
    if (!r_is_objc_ptr(iconCtrl)) { printf("[SBC] dock labels: no SBIconController\n"); return 0; }
    return set_dock_icon_labels(iconCtrl, show, mayForceShowLabels);
}

// The widget-page layout path has been tied to SpringBoard WebCore MTE
// resprings on this target. The user has no Home Screen widgets; keep the
// icon-grid resize only and do not touch the separate widget-page location.
static const bool kSBCWidgetPageLayoutEnabled = false;

// iOS 26+: pages with widgets can use a location of their own, with its own
// layout configuration. Without this they lay out in the stock grid.
static void patch_widget_page_layout(uint64_t provider, int cols, int rows, bool hideLabels)
{
    uint64_t loc = r_cfstr("SBIconLocationRootWithWidgets");
    if (!loc || !r_responds(provider, "layoutForIconLocation:")) return;
    uint64_t cfg = try_msg0(r_msg2(provider, "layoutForIconLocation:", loc, 0, 0, 0),
                            "layoutConfiguration");
    if (!r_is_objc_ptr(cfg) || !r_responds(cfg, "setNumberOfPortraitColumns:") ||
        !r_responds(cfg, "setNumberOfPortraitRows:")) {
        printf("[SBC] hs: no separate layout for pages with widgets\n");
        return;
    }
    r_msg2(cfg, "setNumberOfPortraitColumns:", (uint64_t)cols, 0, 0, 0);
    r_msg2(cfg, "setNumberOfPortraitRows:", (uint64_t)rows, 0, 0, 0);
    if (hideLabels && r_responds(cfg, "setShowsLabels:"))
        r_msg2(cfg, "setShowsLabels:", 0, 0, 0, 0);
    printf("[SBC] hs: widget pages cols=%d rows=%d\n", cols, rows);
}

// iOS 26+: a page SpringBoard adds later gets its capacity from the root
// folder's listGridSize, which has no setter. Write the field itself, but only
// if it holds exactly what the getter returns: that proves the offset.
static void patch_new_page_grid(uint64_t mgr, int cols, int rows)
{
    uint64_t folder = try_msg0(mgr, "rootFolder");
    if (!folder) folder = try_msg0(try_msg0(mgr, "rootFolderController"), "folder");
    if (!r_is_objc_ptr(folder) || !r_responds(folder, "listGridSize")) {
        printf("[SBC] new pages: no listGridSize; they keep the stock grid\n");
        return;
    }
    uint32_t current = (uint32_t)r_msg2(folder, "listGridSize", 0, 0, 0, 0);
    if (!r_last_call_ok()) return;
    uint32_t wanted = ((uint32_t)rows << 16) | (uint32_t)cols;
    if (current == wanted) return;

    uint64_t cls = r_dlsym_call(R_TIMEOUT, "object_getClass", folder, 0, 0, 0, 0, 0, 0, 0);
    uint64_t name = cls ? r_alloc_str("listGridSize") : 0;
    uint64_t ivar = name ? r_dlsym_call(R_TIMEOUT, "class_getInstanceVariable",
                                        cls, name, 0, 0, 0, 0, 0, 0) : 0;
    if (name) r_free(name);
    uint64_t offset = ivar ? r_dlsym_call(R_TIMEOUT, "ivar_getOffset", ivar, 0, 0, 0, 0, 0, 0, 0) : 0;
    uint32_t field = 0;
    if (offset < 8 || offset > 0x1000 || (offset & 1) ||
        !remote_read(folder + offset, &field, sizeof(field)) || field != current) {
        printf("[SBC] new pages: listGridSize field not confirmed (offset=0x%llx); not written\n", offset);
        return;
    }
    bool ok = remote_write(folder + offset, &wanted, sizeof(wanted));
    uint32_t after = (uint32_t)r_msg2(folder, "listGridSize", 0, 0, 0, 0);
    printf("[SBC] new pages: listGridSize 0x%x -> 0x%x%s\n", current, after,
           ok && after == wanted ? "" : " (NOT verified)");
}

// Pages keep their measured layout until something changes in them; a new
// landscape grid alone changes nothing there. Runs at SpringBoard's next layout.
static void refresh_home_pages(uint64_t mgr)
{
    uint64_t root = try_msg0(mgr, "rootFolderController");
    if (!r_is_objc_ptr(root) || !r_responds(root, "iconListViewCount") ||
        !r_responds(root, "iconListViewAtIndex:")) return;
    uint64_t count = r_msg2_main(root, "iconListViewCount", 0, 0, 0, 0);
    if (!r_last_main_ok()) return;
    for (uint64_t i = 0; i < count && i < 64; i++) {
        uint64_t page = r_msg2_main(root, "iconListViewAtIndex:", i, 0, 0, 0);
        if (r_is_objc_ptr(page) && r_responds(page, "setIconsNeedLayout"))
            r_msg2_main(page, "setIconsNeedLayout", 0, 0, 0, 0);
    }
}

// The iPhone Duo's inner screen has a layout provider of its own. The pages are the
// same ones, so their size changes with the outer screen's, but how many columns and
// rows are drawn does not. In landscape it shows two pages side by side, so the grid
// stays as it is there instead of being turned around.
// Returns how many other screens there are, or -1 if one didn't take the grid.
static int patch_other_screens_grid(uint64_t mainProvider, int cols, int rows,
                                    int landscapeCols, int landscapeRows, bool hideLabels)
{
    CylHome homes[8];
    const int count = cyl_find_homes(homes, 8);
    int others = 0;
    bool ok = true;
    for (int i = 0; i < count; i++) {
        uint64_t folderView = homes[i].folderView;
        uint64_t provider = r_responds(folderView, "listLayoutProvider")
            ? r_msg2_main(folderView, "listLayoutProvider", 0, 0, 0, 0) : 0;
        if (!r_is_objc_ptr(provider) || provider == mainProvider ||
            !r_responds(provider, "layoutForIconLocation:")) continue;
        others++;

        uint64_t loc = r_cfstr("SBIconLocationRoot");
        uint64_t layout = loc ? r_msg2_main(provider, "layoutForIconLocation:", loc, 0, 0, 0) : 0;
        uint64_t cfg = r_is_objc_ptr(layout) ? try_msg0(layout, "layoutConfiguration") : 0;
        if (!r_is_objc_ptr(cfg) || !r_responds(cfg, "setNumberOfPortraitColumns:") ||
            !r_responds(cfg, "setNumberOfPortraitRows:")) {
            printf("[SBC] other screen: no layout to change\n");
            ok = false;
            continue;
        }
        const uint64_t pCols = r_msg2(cfg, "numberOfPortraitColumns", 0, 0, 0, 0);
        const uint64_t pRows = r_msg2(cfg, "numberOfPortraitRows", 0, 0, 0, 0);
        const uint64_t lCols = r_msg2(cfg, "numberOfLandscapeColumns", 0, 0, 0, 0);
        const uint64_t lRows = r_msg2(cfg, "numberOfLandscapeRows", 0, 0, 0, 0);
        r_msg2(cfg, "setNumberOfPortraitColumns:", (uint64_t)cols, 0, 0, 0);
        r_msg2(cfg, "setNumberOfPortraitRows:", (uint64_t)rows, 0, 0, 0);
        const bool turns = lCols > 0 && lRows > 0, sameTurned = lCols == pCols && lRows == pRows;
        if (turns) {
            r_msg2(cfg, "setNumberOfLandscapeColumns:", (uint64_t)(sameTurned ? cols : landscapeCols), 0, 0, 0);
            r_msg2(cfg, "setNumberOfLandscapeRows:", (uint64_t)(sameTurned ? rows : landscapeRows), 0, 0, 0);
        }
        const bool took = r_msg2(cfg, "numberOfPortraitColumns", 0, 0, 0, 0) == (uint64_t)cols &&
                          r_msg2(cfg, "numberOfPortraitRows", 0, 0, 0, 0) == (uint64_t)rows && r_last_call_ok();
        printf("[SBC] other screen: %llux%llu -> %dx%d, landscape %llux%llu%s%s\n", pCols, pRows, cols, rows, lCols, lRows,
               !turns ? " (doesn't turn)" : sameTurned ? " -> the same" : " -> turned", took ? "" : " (NOT verified)");
        if (!took) ok = false;
        if (hideLabels) {
            if (r_responds(cfg, "setShowsLabels:")) r_msg2(cfg, "setShowsLabels:", 0, 0, 0, 0);
            set_shows_labels_for_location(provider, "SBIconLocationFolder", false);
        }

        // Its pages are narrower in landscape. SpringBoard makes the icons fit as
        // long as this is on, which it is unless something switched it off.
        uint64_t lists = r_msg2_main_retained(folderView, "iconListViews");
        const uint64_t pages = r_is_objc_ptr(lists) ? r_msg2(lists, "count", 0, 0, 0, 0) : 0;
        for (uint64_t p = 0; p < pages && p < 64; p++) {
            uint64_t page = r_msg2(lists, "objectAtIndex:", p, 0, 0, 0);
            if (!r_is_objc_ptr(page)) continue;
            if (r_responds(page, "setAutomaticallyAdjustsLayoutMetricsToFit:"))
                r_msg2_main(page, "setAutomaticallyAdjustsLayoutMetricsToFit:", 1, 0, 0, 0);
            if (r_responds(page, "setIconsNeedLayout"))
                r_msg2_main(page, "setIconsNeedLayout", 0, 0, 0, 0);
        }
        if (r_is_objc_ptr(lists)) r_release(lists);
    }
    return ok ? others : -1;
}

// True when at least one lever took the grid: the layout configuration
// (call completed) or at least one page model (read back).
static bool patch_homescreen_grid(uint64_t iconCtrl, int cols, int rows,
                                  int landscapeCols, int landscapeRows, bool hideLabels)
{
    bool providerOK = false, landscapeOK = false;
    bool ownLandscape = landscapeCols > 0 && landscapeRows > 0;
    if (!ownLandscape) { landscapeCols = rows; landscapeRows = cols; }
    uint64_t mgr = try_msg0(iconCtrl, "iconManager");
    if (!mgr) { printf("[SBC] hs: nil iconManager\n"); return false; }

    uint64_t provider = try_msg0(mgr, "listLayoutProvider");
    if (provider) {

        uint64_t loc = r_cfstr("SBIconLocationRoot");
        if (!loc) {
            printf("[SBC] hs: cfstr failed\n");
        } else if (!r_responds(provider, "layoutForIconLocation:")) {
            printf("[SBC] hs: provider lacks layoutForIconLocation:\n");
        } else {
            uint64_t layout = r_msg2(provider, "layoutForIconLocation:", loc, 0, 0, 0);
            if (!layout) {
                printf("[SBC] hs: nil layout for root\n");
            } else {
                uint64_t cfg = try_msg0(layout, "layoutConfiguration");
                if (!cfg) {
                    printf("[SBC] hs: nil layoutConfiguration\n");
                } else if (!r_responds(cfg, "setNumberOfPortraitColumns:")) {
                    printf("[SBC] hs: cfg lacks setNumberOfPortraitColumns:\n");
                } else {
                    r_msg2(cfg, "setNumberOfPortraitColumns:", (uint64_t)cols, 0, 0, 0);
                    providerOK = r_last_call_ok();
                    if (r_responds(cfg, "setNumberOfPortraitRows:"))
                        r_msg2(cfg, "setNumberOfPortraitRows:", (uint64_t)rows, 0, 0, 0);
                    if (r_responds(cfg, "setNumberOfLandscapeColumns:"))
                        r_msg2(cfg, "setNumberOfLandscapeColumns:", (uint64_t)landscapeCols, 0, 0, 0);
                    if (r_responds(cfg, "setNumberOfLandscapeRows:"))
                        r_msg2(cfg, "setNumberOfLandscapeRows:", (uint64_t)landscapeRows, 0, 0, 0);
                    if (ownLandscape && r_responds(cfg, "numberOfLandscapeColumns") &&
                        r_responds(cfg, "numberOfLandscapeRows")) {
                        uint64_t gotCols = r_msg2(cfg, "numberOfLandscapeColumns", 0, 0, 0, 0);
                        bool colsOK = r_last_call_ok() && gotCols == (uint64_t)landscapeCols;
                        uint64_t gotRows = r_msg2(cfg, "numberOfLandscapeRows", 0, 0, 0, 0);
                        landscapeOK = colsOK && r_last_call_ok() && gotRows == (uint64_t)landscapeRows;
                    }
                    printf("[SBC] hs: provider cols=%d rows=%d landscape cols=%d rows=%d%s\n",
                           cols, rows, landscapeCols, landscapeRows,
                           !ownLandscape ? "" : landscapeOK ? " (own, verified)" : " (own, NOT verified)");

                    if (hideLabels && r_responds(cfg, "setShowsLabels:")) {
                        r_msg2(cfg, "setShowsLabels:", 0, 0, 0, 0);
                        printf("[SBC] hs: showsLabels=NO\n");
                    }
                }
            }
        }

        // Root (home screen) is done above. Folders have their own layout
        // configuration, so extend the label switch to the folder location too.
        if (hideLabels) {
            set_shows_labels_for_location(provider, "SBIconLocationFolder", false);
        }
        if (kSBCWidgetPageLayoutEnabled &&
            [[NSProcessInfo processInfo] operatingSystemVersion].majorVersion >= 26)
            patch_widget_page_layout(provider, cols, rows, hideLabels);
    } else {
        printf("[SBC] hs: nil listLayoutProvider\n");
    }

    int pages = patch_homescreen_list_models_v3(mgr, cols, rows);
    const bool othersOK = patch_other_screens_grid(provider, cols, rows, landscapeCols, landscapeRows, hideLabels) >= 0;
    if (ownLandscape) {
        refresh_home_pages(mgr);
        // A page stores as many icons as the portrait grid holds.
        if (landscapeCols * landscapeRows < cols * rows)
            log_user("[SBC] Landscape shows %d icons per page, portrait %d. On a fuller page the last icons only appear in portrait.\n",
                     landscapeCols * landscapeRows, cols * rows);
    }
    if (pages > 0 && [[NSProcessInfo processInfo] operatingSystemVersion].majorVersion >= 26)
        patch_new_page_grid(mgr, cols, rows);
    if (!providerOK && pages == 0) printf("[SBC] hs: no lever took the new grid\n");
    return (providerOK || pages > 0) && (!ownLandscape || landscapeOK) && othersOK;
}

static uint64_t icon_array_count(uint64_t model)
{
    uint64_t icons = model_icons_retained(model);
    if (!r_is_objc_ptr(icons)) return UINT64_MAX;
    uint64_t count = r_msg2_main(icons, "count", 0, 0, 0, 0);
    bool countOK = r_last_main_ok();
    release_remote_object(icons);
    return countOK ? count : UINT64_MAX;
}

bool sbcustomizer_apply_in_session(int dockIcons, int hsCols, int hsRows,
                                   int landscapeCols, int landscapeRows, bool hideLabels,
                                   bool autoDockApp, const char *dockAppBundleID)
{
    // The shared Objective-C helper normally leaves 50 ms after every
    // message. These calls already wait for main-thread completion, so that
    // would only add up to a long pause.
    // (The fixed 50 ms sleeps that used to sit between the property gets/sets
    // in patch_dock / patch_homescreen_grid were the same delay hard-coded;
    // those calls are synchronous too, so they are gone.)
    uint32_t oldSettleUS = r_settle_us(0);
    dockIcons = clamp(dockIcons, 4, 7);
    hsCols    = clamp(hsCols,    3, 7);
    hsRows    = clamp(hsRows,    4, 8);
    if (landscapeCols > 0 && landscapeRows > 0) {
        landscapeCols = clamp(landscapeCols, 3, 10);
        landscapeRows = clamp(landscapeRows, 3, 8);
    } else {
        landscapeCols = landscapeRows = 0;
    }
    printf("[SBC] === entry === dock=%d hs=%dx%d hideLabels=%d autoDock=%d bundle=%s\n",
           dockIcons, hsCols, hsRows, hideLabels,
           autoDockApp,
           dockAppBundleID ?: "");

    bool ok = false;
    do {
        usleep(100000);
        uint64_t cls = r_class("SBIconController");
        if (!cls) { printf("[SBC] SBIconController missing\n"); break; }

        uint64_t iconCtrl = r_msg2(cls, "sharedInstance", 0, 0, 0, 0);
        if (!iconCtrl) { printf("[SBC] +sharedInstance nil\n"); break; }
        printf("[SBC] iconCtrl=0x%llx\n", iconCtrl);

        // An iPad has the floating Dock, which sizes itself to its icons, and
        // no Dock icon list on the Home Screen to set a size on.
        bool isPad = UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPad;
        if (isPad) {
            log_user("[SBC] The iPad's Dock sizes itself: Dock icons%s skipped.\n",
                     autoDockApp ? " and Dock app" : "");
        }
        bool dockOK = isPad || patch_dock(iconCtrl, dockIcons);
        bool dockAppOK = true;
        if (isPad) {
            // nothing to add it to
        } else if (autoDockApp && dockIcons > 4) {
            dockAppOK = auto_add_app_to_dock(iconCtrl, dockIcons, dockAppBundleID);
        } else if (autoDockApp) {
            printf("[SBC:DOCKAPP] deferred until Dock capacity is above four\n");
        }
        bool gridOK = patch_homescreen_grid(iconCtrl, hsCols, hsRows,
                                            landscapeCols, landscapeRows, hideLabels);
        // NOTE: label hiding for iOS 17 is applied as the LAST home-screen step
        // (after RUN 5 / HSSCALE) via sbcustomizer_hide_home_labels_in_session(),
        // so our own relayout can't undo it. The provider-config setShowsLabels:
        // in patch_homescreen_grid still runs (the working lever on iOS 18).
        // Applied only when the dock and the grid each verifiably took the
        // new size: a run where every setter was missing or lost stays
        // pending instead of being marked applied.
        ok = dockOK && gridOK && dockAppOK;
        if (!dockOK || !gridOK)
            printf("[SBC] layout not confirmed: dock=%d grid=%d\n", dockOK, gridOK);
    } while (0);

    r_settle_us(oldSettleUS);
    return ok;
}

bool sbcustomizer_apply(int dockIcons, int hsCols, int hsRows,
                        int landscapeCols, int landscapeRows, bool hideLabels,
                        bool autoDockApp, const char *dockAppBundleID)
{
    if (init_remote_call("SpringBoard", false) != 0) {
        printf("[SBC] init_remote_call(SpringBoard) failed\n");
        return false;
    }

    bool ok = sbcustomizer_apply_in_session(dockIcons, hsCols, hsRows,
                                            landscapeCols, landscapeRows, hideLabels,
                                            autoDockApp, dockAppBundleID);
    destroy_remote_call();
    return ok;
}
