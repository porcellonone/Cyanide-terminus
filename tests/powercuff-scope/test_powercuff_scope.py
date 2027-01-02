#!/usr/bin/env python3
"""A CarPlay run on the iOS 27 one-connection path must not pull in enabled
SpringBoard tweaks: both need the connection."""
import pathlib
import re
import subprocess
import tempfile

ROOT = pathlib.Path(__file__).resolve().parents[2]
SRC = (ROOT / "Cyanide/SettingsViewController.m").read_text()

helper_start = SRC.index("static BOOL settings_run_is_process_only(")
helper_end = SRC.index("\n}\n", helper_start) + len("\n}\n")
helper = SRC[helper_start:helper_end]

compact = re.sub(r"\s+", " ", SRC)
assert "BOOL processOnlyRun = settings_run_is_process_only(oneConnection, runCarPlaySiri);" in compact
assert "BOOL forceSpringBoardRefresh = runCarPlaySiri && settings_has_persistent_springboard_remote_call_user() && !processOnlyRun;" in compact
assert SRC.index("BOOL processOnlyRun = settings_run_is_process_only") < SRC.index(
    "BOOL springBoardPendingOnly = pendingOnly && !forceSpringBoardRefresh;"
)
assert "if (processOnlyRun) {" in SRC

HARNESS = r'''
#import <Foundation/Foundation.h>
#include <assert.h>
@@HELPER@@
int main(void) { @autoreleasepool {
    assert(settings_run_is_process_only(YES, YES));
    assert(!settings_run_is_process_only(YES, NO));
    assert(!settings_run_is_process_only(NO, YES));
    return 0;
} }
'''

with tempfile.TemporaryDirectory() as tmp:
    path = pathlib.Path(tmp, "scope.m")
    path.write_text(HARNESS.replace("@@HELPER@@", helper))
    subprocess.run(
        ["xcrun", "--sdk", "macosx", "clang", "-fobjc-arc", "-Wno-everything",
         str(path), "-framework", "Foundation", "-o", str(pathlib.Path(tmp, "scope"))],
        check=True,
    )
    subprocess.run([str(pathlib.Path(tmp, "scope"))], check=True)
print("PASS: CarPlay runs skip enabled SpringBoard tweaks")
