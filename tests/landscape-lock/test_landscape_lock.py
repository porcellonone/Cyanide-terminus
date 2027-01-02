#!/usr/bin/env python3
"""Landscape Lock uses iOS's own lock, believes only what it reads back, and is a
tool: nothing to queue."""
import pathlib, subprocess, sys, tempfile

CY = pathlib.Path(__file__).resolve().parents[2] / "Cyanide"
settings = (CY / "SettingsViewController.m").read_text()
catalog = (CY / "installer/PackageCatalog.m").read_text()
assert "Landscape Lock" not in catalog
apply = settings[settings.index("static BOOL settings_apply_landscape_lock("):]
apply = apply[:apply.index("\n}\n")]
assert apply.index("landscape_lock_set_in_session(lock)") < apply.index("settings_close_springboard_session_locked(")
assert "settings_release_actions_lock();" in apply

source = (CY / "tweaks/landscape_lock.m").read_text()
source = "\n".join(l for l in source.splitlines() if not l.startswith("#import"))
header = (CY / "tweaks/landscape_lock.h").read_text()
program = header + r"""
#include <stdint.h>
#include <stdio.h>
#include <string.h>
static long locked; static int refuses, missing, calls;
#define log_user(...) ((void)0)
static uint64_t r_class(const char *n) { return 0x20000; }
static bool r_is_objc_ptr(uint64_t p) { return p > 0x10000; }
static bool r_responds(uint64_t o, const char *s) { return !missing; }
static bool r_last_main_ok(void) { return true; }
static uint64_t r_msg2_main(uint64_t o, const char *s, uint64_t a, uint64_t b, uint64_t c, uint64_t d) {
    if (!strcmp(s, "sharedInstance")) return 0x30000;
    if (!strcmp(s, "lock:")) { calls++; if (!refuses) locked = (long)a; return 0; }
    if (!strcmp(s, "unlock")) { calls++; if (!refuses) locked = 0; return 0; }
    if (!strcmp(s, "isUserLocked")) return locked != 0;
    return (uint64_t)locked; }
#define printf(...) ((void)0)
""" + source + r"""
#undef printf
#define T(x) if (!(x)) { printf("FAIL %s\n", #x); return 1; }
int main(void) {
    T(landscape_lock_set_in_session(LandscapeLockTopLeft) && locked == 3)
    T(landscape_lock_set_in_session(LandscapeLockTopRight) && locked == 4)
    refuses = 1; T(!landscape_lock_set_in_session(LandscapeLockOff)) T(!landscape_lock_set_in_session(LandscapeLockTopLeft))
    refuses = 0; T(landscape_lock_set_in_session(LandscapeLockOff) && locked == 0)
    missing = 1; calls = 0; T(!landscape_lock_set_in_session(LandscapeLockTopLeft) && calls == 0)
    printf("ok\n"); return 0; }
"""
with tempfile.TemporaryDirectory() as d:
    f = pathlib.Path(d) / "t.c"
    f.write_text(program)
    subprocess.run(["cc", "-w", "-o", f"{d}/t", str(f)], check=True)
    sys.exit(subprocess.run([f"{d}/t"]).returncode)
