#!/usr/bin/env python3
"""Every phone Cyanide approves on iOS 27 gets its own kernel layout."""
import pathlib, re, subprocess, sys, tempfile
HERE = pathlib.Path(__file__).resolve().parent
KEX = HERE.parent.parent / "Cyanide" / "kexploit"
A13 = dict(t_tro=0x408, ctid=0x4d8, ast=0x424, threads=0x3f8, code=0x3b0, guard=0x5ec, cpu=0x1b0, name=0x55c, wide=0)
A17 = dict(t_tro=0x410, ctid=0x4e8, ast=0x42c, threads=0x400, code=0x3b8, guard=0x614, cpu=0x1b8, name=0x55c, wide=0)
A18 = dict(t_tro=0x418, ctid=0x4f0, ast=0x434, threads=0x408, code=0x3c0, guard=0x614, cpu=0x1b8, name=0x55c, wide=0)
A19 = dict(t_tro=0x420, ctid=0x4f8, ast=0x43c, threads=0x410, code=0x3c8, guard=0x614, cpu=0x1b8, name=0x56d, wide=1)
A20 = dict(t_tro=0x428, ctid=0x500, ast=0x444, threads=0x418, code=0x3d0, guard=0x614, cpu=0x1b8, name=0x56d, wide=1)
LIGHTNING, COLL, NEW = "0x462504D2", "0x2876F5B5", "0x1"
CASES = [("iPhone12,1", "24B156", "27.2.1", LIGHTNING, A13), ("iPhone12,3", "24B156", "27.2.1", LIGHTNING, A13),
         ("iPhone12,8", "24B156", "27.2.1", LIGHTNING, A13), ("iPhone12,8", "24A446", "27.0.1", LIGHTNING, A13),
         ("iPhone16,1", "24A446", "27.0.1", COLL, A17), ("iPhone16,2", "24A446", "27.0.1", COLL, A17),
         ("iPhone17,1", "24A446", "27.0.1", NEW, A18), ("iPhone17,2", "24A446", "27.0.1", NEW, A18),
         ("iPhone18,1", "24A446", "27.0.1", NEW, A19), ("iPhone18,2", "24A446", "27.0.1", NEW, A19),
         ("iPhone18,3", "24A446", "27.0.1", NEW, A19),
         ("iPhone18,4", "24B156", "27.2.1", NEW, A19),
         ("iPhone19,2", "24A446", "27.0.1", NEW, A20), ("iPhone19,4", "24A94425", "27.1", NEW, A20),
         ("iPhone19,4", "24A94232", "27.1", NEW, A20),
         ("iPhone15,3", "24B156", "27.2.1", NEW, None), ("iPhone15,3", "24B5089g", "27.2", NEW, None),
         ("iPhone18,1", "24B156", "27.2.1", NEW, A19), ("iPhone17,3", "24A446", "27.0.1", NEW, None)]
KEYS = dict(t_tro="off_thread_t_tro", ctid="off_thread_ctid", ast="off_thread_ast", threads="off_thread_task_threads_next",
            code="off_thread_mach_exc_info_code", guard="off_task_task_exc_guard", cpu="off_thread_machine_cpu_data", name="off_proc_p_name")
# The iPad Air 5 is open to the kernel self-test only; that needs its address range.
IPAD = ("iPad13,17", "24A446", "27.0.1", "0x1B588BB3")
bad = 0
with tempfile.TemporaryDirectory() as tmp:
    src = (KEX / "terminus_backend.m").read_text()
    helpers = re.search(r"static bool TerminusIsA13Machine\(.*?\n}\n", src, re.S)
    gate = re.search(r"static bool TerminusCyanideOffsetsSupported\(.*?\n}\n", src, re.S)
    pathlib.Path(tmp, "approval.inc").write_text(helpers[0] + gate[0])
    exe = f"{tmp}/layouts"
    subprocess.run(["clang", "-w", "-fobjc-arc", "-framework", "Foundation", "-I", str(HERE / "stub"), "-I", tmp,
                    "-I", str(KEX), str(HERE / "layouts.m"), "-o", exe], check=True)
    for machine, build, ios, family, want in CASES:
        out = subprocess.run([exe, machine, build, ios, family], check=True, capture_output=True, text=True).stdout
        if want is None or "blocked" in out:
            blocked = out.strip().endswith("blocked")
            ok, why = want is None and blocked, "blocked" if blocked else "should be blocked"
        else:
            got = {k: int(v, 16) for k, v in re.findall(r"^(\w+)=(0x\w+)$", out, re.M)}
            wrong = [k for k, name in KEYS.items() if got[name] != want[k]]
            window = (0xFFFFFE0000000000, 0x11) if want["wide"] else (0xFFFFFFDC00000000, 0x19)
            if (got["VM_MIN_KERNEL_ADDRESS"], got["t1sz_boot"]) != window: wrong.append("address range")
            ok, why = not wrong, "own layout" if not wrong else "wrong: " + ", ".join(wrong)
        bad += not ok
        print("ok  " if ok else "FAIL", machine, build, why)
    for args, want in (([], "blocked"), (["-TerminusSelfTest", "YES"], "VM_MIN_KERNEL_ADDRESS=0xfffffe0000000000")):
        out = subprocess.run([exe, *IPAD, *args], check=True, capture_output=True, text=True).stdout
        ok = want in out
        bad += not ok
        print("ok  " if ok else "FAIL", "iPad13,17 24A446", "self-test: M-series address range" if args else "normal run: blocked")
sys.exit(bool(bad))
