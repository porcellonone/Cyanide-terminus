#!/usr/bin/env python3
"""A changed option queues its tweak again; leaving the queue never switches an active tweak off."""
import pathlib, plistlib, re, subprocess, tempfile
C = pathlib.Path(__file__).resolve().parents[2] / "Cyanide"
S, Q, D, P, V = ((C / f).read_text() for f in ("SettingsViewController.m", "installer/PackageQueue.m",
    "installer/PackageDetailViewController.m", "installer/PackagesViewController.m", "installer/QueueReviewViewController.m"))
def body(src, sig):
    i = src.index(sig + "\n{"); return src[i:src.index("\n}\n", i) + 3]

STATE = "".join(body(S, s) for s in (
    "static NSMutableSet<NSString *> *settings_reapply_requested_set(void)",
    "static void settings_mark_tweak_applied(NSString *key, BOOL applied)",
    "BOOL settings_tweak_is_applied(NSString *key)", "BOOL settings_tweak_needs_apply(NSString *key)",
    "void settings_queue_tweak_again(NSString *key)", "void settings_unqueue_tweak_again(NSString *key)",
    "static BOOL settings_key_is_sbc_configuration(NSString *key)",
    "static NSString *settings_tweak_key_for_option(NSString *key)",
    "static void settings_note_package_configuration_changed(NSString *key)"))
QUEUE = "".join(body(Q, s) for s in (
    "- (Package *)packageInArray:(NSArray<Package *> *)array matching:(Package *)package",
    "- (void)queueIntent:(PackageQueueIntent)intent forPackage:(Package *)package",
    "- (void)removePackage:(Package *)package", "- (void)clear",
    "- (void)deactivatePackage:(Package *)package", "- (void)applyPackageNow:(Package *)package"))
consts = "\n".join(f'static NSString *const {k} = @"{k}";' for k in sorted(set(re.findall(r"\bkSettings\w+", STATE))))
SRC = r'''
#import <Foundation/Foundation.h>
#include <assert.h>
@@CONSTS@@
static int notes;
static void settings_notify_package_queue_changed_async(void) { notes++; }
static BOOL settings_sbtools_has_changes(NSUserDefaults *d) { return YES; }
static NSMutableSet *settings_applied_keys_set(void) { static NSMutableSet *s; if (!s) s = [NSMutableSet set]; return s; }
static BOOL settings_persisted_applied(NSString *k) { return NO; }
static void settings_set_persisted_applied(NSString *k, BOOL a) {}
@@STATE@@
typedef enum { PackageInstallKindToggle, PackageInstallKindRepoTweak } PackageInstallKind;
typedef enum { PackageQueueIntentNone, PackageQueueIntentInstall, PackageQueueIntentUninstall } PackageQueueIntent;
@interface Package : NSObject @property PackageInstallKind kind; @property (copy) NSString *enabledKey, *identifier; @end
@implementation Package
- (BOOL)applyCommittedState:(BOOL)s { [NSUserDefaults.standardUserDefaults setBool:s forKey:self.enabledKey]; return YES; }
@end
static BOOL on(NSString *k) { return [NSUserDefaults.standardUserDefaults boolForKey:k]; }
static BOOL PackageCanQueueInstall(Package *p) { return YES; }
static BOOL PackageShouldAutoQueueForApply(Package *p) { return on(p.enabledKey) && settings_tweak_needs_apply(p.enabledKey); }
static NSArray *catalog;
@interface Queue : NSObject @property (strong) NSMutableArray *installs, *uninstalls; @property int enqueued; @end
@implementation Queue
- (NSArray *)queuedInstalls { NSMutableArray *a = [self.installs mutableCopy];
    for (Package *p in catalog) if (PackageShouldAutoQueueForApply(p) && ![a containsObject:p] && ![self.uninstalls containsObject:p]) [a addObject:p];
    return a; }
- (BOOL)canQueueIntent:(PackageQueueIntent)i forPackage:(Package *)p reason:(id *)r { return YES; }
- (void)notifyChange {} - (void)notifyEnqueue { self.enqueued++; }
@@QUEUE@@
@end
static Package *pkg(NSString *k, BOOL enabled, BOOL applied) { Package *p = [Package new]; p.identifier = p.enabledKey = k;
    [NSUserDefaults.standardUserDefaults setBool:enabled forKey:k]; settings_mark_tweak_applied(k, applied); return p; }
int main(void) { @autoreleasepool {
    Queue *q = [Queue new]; q.installs = [NSMutableArray array]; q.uninstalls = [NSMutableArray array];
    Package *layout = pkg(kSettingsLayoutExtrasEnabled, YES, YES), *circle = pkg(kSettingsCircleIconsEnabled, YES, YES),
            *waiting = pkg(kSettingsCylinderEnabled, YES, NO), *off = pkg(kSettingsFoldFXEnabled, NO, NO);
    catalog = @[layout, circle, waiting, off];
    assert([q.queuedInstalls isEqual:@[waiting]]);
    // A changed option: only its tweak, and it stays applied.
    settings_note_package_configuration_changed(kSettingsLayoutHomeScalePct);
    assert(notes == 1 && ([q.queuedInstalls isEqual:@[layout, waiting]]) && settings_tweak_is_applied(layout.enabledKey));
    settings_note_package_configuration_changed(kSettingsFoldFXEffect);          // off: nothing to apply
    settings_note_package_configuration_changed(kSettingsCircleIconsEnabled);    // a switch is no option
    settings_note_package_configuration_changed(@"Else"); settings_note_package_configuration_changed(nil);
    assert(q.queuedInstalls.count == 2);
    // Cancel: out of the queue, still on and applied.
    [q removePackage:layout];
    assert([q.queuedInstalls isEqual:@[waiting]] && on(layout.enabledKey) && settings_tweak_is_applied(layout.enabledKey));
    // Apply Again: explicit (so it can run right away), and Cancel takes it back whole.
    [q applyPackageNow:circle];
    assert(q.enqueued == 1 && [q.installs isEqual:@[circle]] && settings_tweak_needs_apply(circle.enabledKey));
    [q removePackage:circle];
    assert([q.queuedInstalls isEqual:@[waiting]] && on(circle.enabledKey));
    // Clear Queue: the active ones stay on, one that isn't active goes off, a planned switch-off is dropped.
    [q applyPackageNow:circle]; settings_note_package_configuration_changed(kSettingsLayoutDockScalePct);
    Package *leaving = pkg(kSettingsDSHidePageDots, YES, YES); catalog = [catalog arrayByAddingObject:leaving];
    [q queueIntent:PackageQueueIntentUninstall forPackage:leaving];
    [q clear];
    assert(q.queuedInstalls.count == 0 && q.uninstalls.count == 0 && on(layout.enabledKey) && on(circle.enabledKey) && on(leaving.enabledKey) && !on(waiting.enabledKey));
    // Deactivate still deactivates: through a run when active, else at once.
    settings_queue_tweak_again(circle.enabledKey); [q deactivatePackage:circle];
    assert([q.uninstalls isEqual:@[circle]] && q.queuedInstalls.count == 0 && settings_tweak_is_applied(circle.enabledKey));
    [waiting applyCommittedState:YES]; [q deactivatePackage:waiting];
    assert(!on(waiting.enabledKey) && ![q.uninstalls containsObject:waiting]);
    // A run that applied it, or found it gone, ends the request.
    settings_queue_tweak_again(layout.enabledKey); settings_mark_tweak_applied(layout.enabledKey, YES);
    assert(!settings_tweak_needs_apply(layout.enabledKey));
} }
'''.replace("@@CONSTS@@", consts).replace("@@STATE@@", STATE).replace("@@QUEUE@@", QUEUE)
with tempfile.TemporaryDirectory() as t:
    t = pathlib.Path(t); (t / "m.m").write_text(SRC)
    subprocess.run(["xcrun", "clang", "-fobjc-arc", "-Wno-everything", "-framework", "Foundation", t / "m.m", "-o", t / "queue_reapply"], check=True)
    subprocess.run([t / "queue_reapply"], check=True)

# Every option on a one-time tweak's own page has a tweak to queue.
option = body(S, "static NSString *settings_tweak_key_for_option(NSString *key)")
for rows in ("layoutExtrasRows", "circleIconsRows", "foldFXRows", "floatingDockRows"):
    code = S[S.index(f"- (NSArray<NSDictionary *> *){rows}\n"):]; code = code[:code.index("\n}\n")]
    keys = set(re.findall(r'@"key": *(kSettings\w+)', code)) - {"kSettingsLayoutExtrasEnabled"}
    assert keys, rows
    for k in keys: assert k + ":" in option, (rows, k)
# The option handlers must not drop the applied state: Cancel would switch the tweak off then.
live = body(S, "static void settings_schedule_live_apply_for_key(NSString *key)")
for name in ("Cylinder", "FoldFX", "CircleIcons"):
    line = f"settings_mark_tweak_applied(kSettings{name}Enabled, NO);"
    assert live.count(line) == 1 and f"if ([key isEqualToString:kSettings{name}Enabled]) {line}" in live
assert "settings_mark_tweak_applied(kSettingsDSHidePageDots, NO)" not in live

button = body(D, "- (void)updateActionButton")
assert "if ([self canApplyAgain]) {" in button and "rightBarButtonItems = @[item, again]" in button
assert "deactivatePackage:strongSelf.package" in body(D, "- (UIMenu *)applyNowMenu")
again = body(P, "- (void)reapplyAppliedTweaks")
assert again.index("settings_requeue_applied_tweaks_for_reapply()") < again.index("showQueueReview]")
assert 'initWithTitle:@"Re-apply All"' in P
clear = re.search(r'alertControllerWithTitle:@"Clear Queue\?"\s+message:@"([^"]+)"', V).group(1)
texts = ["Apply Again", "Re-apply All", "Re-apply Pending", "Active; will be applied again", clear]
files = sorted(C.glob("Localization-*.plist")); assert len(files) == 15
for f in files:
    strings = plistlib.loads(f.read_bytes())["strings"]
    for text in texts: assert strings.get(text), (f.name, text)
print("queue reapply ok")
