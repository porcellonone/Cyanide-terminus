#!/usr/bin/env python3
"""A SpringBoard session that never opens must be reported, not waited for in silence (#399)."""
from pathlib import Path

SRC = (Path(__file__).resolve().parents[2] / "Cyanide/SettingsViewController.m").read_text()

watch = SRC[SRC.index("static void settings_watch_session_opening("):]
watch = watch[:watch.index("\n}\n")]
# Only the attempt it was started for, and only while that one still waits.
assert "!g_springboard_session_opening || g_springboard_session_attempt != attempt" in watch
assert "Close Cyanide, open it again" in watch
# It tells and does nothing else: a slow start may still succeed.
for word in ("destroy", "Stop(", "exit(", "g_springboard_rc_ready ="):
    assert word not in watch, word

opening = SRC[SRC.index('"[SESSION] Opening Duo SpringBoard session...'):]
opening = opening[:opening.index("__sync_lock_release(&g_springboard_session_opening)")]
flag = opening.index("__sync_lock_test_and_set(&g_springboard_session_opening, 1)")
assert flag < opening.index("settings_watch_session_opening(") < opening.index("TerminusDuoGeneralSessionStart")
print("PASS: a session that doesn't open is reported after a while")
