#!/usr/bin/env python3
"""Hotspot TTL / Hop Limit and its kernelcache-derived addresses.

The two XNU globals are local data, so their addresses are resolved from the
exact kernelcache's sysctl_oid table instead of a per-build address table.
Both writes are read back together, and auto-apply stays opt-in.
"""
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
CY = ROOT / "Cyanide"
S = (CY / "SettingsViewController.m").read_text()
H = (CY / "SettingsViewController.h").read_text()
DIAG_H = (CY / "HotspotDiagnosticsViewController.h").read_text()
DIAG_M = (CY / "HotspotDiagnosticsViewController.m").read_text()
README = (ROOT / "README.md").read_text()
KERNEL_LAYOUT_H = (
    CY / "terminus/sources/kaslr/kernel_layout.h"
).read_text()
KERNEL_LAYOUT_C = (
    CY / "terminus/sources/kaslr/kernel_layout.c"
).read_text()
BACKEND_H = (CY / "kexploit/terminus_backend.h").read_text()
BACKEND = (CY / "kexploit/terminus_backend.m").read_text()
KRW_H = (CY / "terminus/sources/krw/krw.h").read_text()
KRW_BACKEND = (CY / "terminus/sources/krw/krw.m").read_text()


def body(src, head):
    i = src.index(head)
    return src[i:src.index("\n}\n", i)]


assert "extern NSString * const kSettingsHotspotTTL63Enabled;" in H
assert 'NSString * const kSettingsHotspotTTL63Enabled = @"HotspotTTL63Enabled";' in S
assert "kSettingsHotspotTTL63Enabled: @NO," in S  # opt-in
assert "hotspot_profile_supported" not in S
assert "hotspot_kernel_address" not in S
assert "0xfffffe000b705e38ULL" not in S
assert "0xfffffe000b7005e8ULL" not in S

ttl = body(S, "static uint64_t hotspot_ttl_address(void)\n{")
assert "terminus_backend_ip_defttl_address()" in ttl
hlim = body(S, "static uint64_t hotspot_hoplimit_address(void)\n{")
assert "terminus_backend_ip6_defhlim_address()" in hlim
resolved = body(S, "static BOOL hotspot_globals_resolved(void)\n{")
assert "hotspot_ttl_address() != 0" in resolved
assert "hotspot_hoplimit_address() != 0" in resolved

verified = body(S, "static int hotspot_write_both_verified(int32_t target, int32_t *ttl_out, int32_t *hlim_out)\n{")
for needle in ("hotspot_ttl_write(target)", "hotspot_hoplimit_write(target)",
               "hotspot_ttl_read(&ttl)", "hotspot_hoplimit_read(&hlim)",
               "ttl == target && hlim == target"):
    assert needle in verified, needle

# Manual System tool, prompt, diagnostics screen, Launch Options row and run hook.
assert 'custom": @"hotspottll"' in S
assert '[self presentHotspotTTLControls]' in S
assert "HotspotDiagnosticsViewController *vc" in body(S, "- (void)showHotspotTTLPrompt")
assert '"Phone diagnostics"' in S
assert "kSettingsHotspotTTL63Enabled" in S
assert "Auto-apply Hotspot TTL 63" in S
run = body(S, "static void settings_run_actions_internal(")
assert "runHotspotTTL63" in run
assert "hotspot_write_both_verified(63, &ttl, &hlim)" in run
assert "hotspot_globals_resolved()" in run
prompt = body(S, "- (void)showHotspotTTLPrompt\n{")
assert "hotspot_globals_resolved()" in prompt
assert "iphone19,3-24A446" not in prompt

# The exact kernelcache supplies both optional unslid addresses.
assert "uint64_t ipDefaultTTL;" in KERNEL_LAYOUT_H
assert "uint64_t ip6DefaultHopLimit;" in KERNEL_LAYOUT_H
assert "KRWFindSysctlGlobals" in KERNEL_LAYOUT_C
assert '"ttl"' in KERNEL_LAYOUT_C and '"hlim"' in KERNEL_LAYOUT_C
assert "KRWFindChainedSlotsForTarget" in KERNEL_LAYOUT_C
assert "terminus_backend_ip_defttl_address" in BACKEND_H
assert "terminus_backend_ip6_defhlim_address" in BACKEND_H
assert "gTerminusHelperIPDefaultTTL" in BACKEND
assert "gTerminusHelperIP6DefaultHopLimit" in BACKEND
assert "TerminusHelperOpNetworkSysctl" in BACKEND
helper_info = BACKEND[BACKEND.index("typedef struct {\n    uint64_t kernelBase;"):
                     BACKEND.index("} TerminusHelperInfo;")]
assert "ipDefaultTTL" not in helper_info  # keep the original Info wire layout
assert "ipDefaultTTL" in KRW_H and "ip6DefaultHopLimit" in KRW_H
assert '"ip_default_ttl"' in KRW_BACKEND
assert '"ip6_default_hop_limit"' in KRW_BACKEND
assert '"schema": @5' in KRW_BACKEND

assert "initWithIPv4TTL:" in DIAG_H
assert "hotspot.diagnostics" in DIAG_M
assert "speed.cloudflare.com" in DIAG_M
assert "sysctl table" in README
assert "validated only for iPhone 19,3" not in README

# Exercise the name lookup, fixup walk, node validation, parent chain and
# fail-closed ambiguity checks without a device kernelcache.
kaslr = CY / "terminus/sources/kaslr"
fixture = Path(__file__).with_name("sysctl_fixture.c")
with tempfile.TemporaryDirectory() as tmp:
    executable = Path(tmp) / "sysctl_fixture"
    build = subprocess.run(
        ["clang", "-std=c11", f"-I{kaslr}", str(fixture), "-o", str(executable)],
        capture_output=True, text=True)
    assert build.returncode == 0, build.stderr
    run_fixture = subprocess.run(
        [str(executable)], capture_output=True, text=True)
    assert run_fixture.returncode == 0, run_fixture.stderr
    assert "sysctl lookup ok" in run_fixture.stdout

print("hotspot ttl ok")
