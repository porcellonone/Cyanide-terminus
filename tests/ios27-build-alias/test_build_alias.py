#!/usr/bin/env python3
"""iOS 27.0 uses the 27.0.1 profile and offsets only on devices whose kernels were compared."""
import pathlib, subprocess, sys, tempfile
HERE = pathlib.Path(__file__).resolve().parent
KRW = HERE.parent.parent / "Cyanide" / "terminus" / "sources" / "krw"
BOTH = [f"iPhone{a},{b}" for a, n in ((13, range(1, 5)), (14, range(2, 9)), (15, range(2, 6)), (16, (1, 2)), (17, range(1, 6)), (18, range(1, 6))) for b in n]
RELEASE_ONLY = ["iPhone19,2", "iPhone19,3", "iPhone19,7"] + [f"iPhone12,{n}" for n in (1, 3, 5, 8)] + ["iPad13,16", "iPad13,17"]
OTHERS = ["iPhone19,4"]
bad = 0
with tempfile.TemporaryDirectory() as tmp:
    exe = f"{tmp}/alias"
    subprocess.run(["clang", "-w", "-fobjc-arc", "-framework", "Foundation", "-I", str(KRW), str(HERE / "alias.m"), "-o", exe], check=True)
    look = lambda m, b: subprocess.run([exe, m, b], check=True, capture_output=True, text=True).stdout.strip()
    for m in BOTH + RELEASE_ONLY + OTHERS:
        base = look(m, "24A446")
        for b in ("24A435", "24A437"):
            shared = m in BOTH or (m in RELEASE_ONLY and b == "24A437") or (m == "iPhone12,1" and b == "24A435")
            got = look(m, b)
            if shared:
                ok = got == base and not base.endswith(" 0")
            else:
                # Non-aliased builds must never resolve to the 24A446 profile
                # identifier or inherit its target via KRWOffsetsBuild. They have
                # no profile, or their own exact <machine>-<build> profile row
                # (with target 0 or their own exact wired target).
                ok = got == "unsupported 0" or got.startswith(f"{m.lower()}-{b} ")
            bad += not ok
            print("ok  " if ok else "FAIL", m, b, "same as 24A446" if shared else f"not aliased ({got})")
        got_beta = look(m, "24A5390f")
        ok = got_beta in ("unsupported 0", f"{m.lower()}-24A5390f 0")
        bad += not ok
        if not ok: print("FAIL", m, "a 27.0 beta must not alias 24A446", got_beta)
        ok = look(m, "24A5999z") == "unsupported 0"
        bad += not ok
        if not ok: print("FAIL", m, "an unprofiled 27.0 beta must not match")
    # 24A427 / 24A8428 factory/carrier labels on iPhone19,2/19,3/19,7 carry the exact
    # 24A446 T8160 kernel compile (issues #312, #2, #218) and use the 24A446 profile.
    for m in ("iPhone19,2", "iPhone19,3", "iPhone19,7"):
        base = look(m, "24A446")
        for b in ("24A427", "24A8428"):
            got = look(m, b)
            ok = got == base and not base.endswith(" 0")
            bad += not ok
            print("ok  " if ok else "FAIL", m, b, "aliases 24A446:", got)
    for m, b in (("iPhone19,4", "24A427"), ("iPhone12,1", "24A8428"), ("iPhone19,2", "24A428")):
        got = look(m, b)
        ok = got == "unsupported 0" or got.startswith(f"{m.lower()}-{b} ")
        bad += not ok
        print("ok  " if ok else "FAIL", m, b, "must not alias:", got)

    krwm = (KRW / "krw.m").read_text()
    assert '([build isEqualToString:@"24A427"] || [build isEqualToString:@"24A8428"])' in krwm
    assert 'imageBuild = @"24A446";' in krwm
    sys.exit(bool(bad))
