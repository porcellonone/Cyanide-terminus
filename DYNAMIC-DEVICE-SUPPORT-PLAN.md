# Dynamic Device Support for Cyanide Terminus (jinsb model)

Stand: 2026-12-31.
Status on branch `dynamic-device-support`: **A14 `cloneOnDirectFailure` quick win (Phase 3.1), Phase 1 (dynamic file-tools admission), Phase 2 (live-proven tweaks for static-less targets, including A13 via A13 Legacy) and hardware test tooling implemented**. Phase 2 keeps first-run dynamic pairs in file-tools-only mode, then verifies offsets read-only at KRW init: 42-bit targets use `RCDemoResolveTarget` + supplemental `allproc`/`user_state`/`thread_control_port`/PAC-key proofs and promote into Duo SpringBoard tweaks (`KRWDuoRemoteCallOffsetsEffective()` non-NULL, `offsets.m` refreshed); A13 verifies `RCDemoResolveTarget` resolving to the 39-bit `RCDemoTargetLegacy` layout, refreshes `RCDemoCurrentLayout()`/`off_*` globals, and enables tweaks through the existing A13 Legacy session (`TerminusA13LegacyDevice()`), never Duo. Promotion persists per machine/build (`Experimental` opt-in pairs keep their explicit opt-in; `iPad14,3`/`24B156` #107 and subtype-1 `iPad8,*` stay hard-blocked for dynamic file tools). Hardware test tooling: System Info → Terminus adds **Force dynamic offsets (live proof)** (`CyanideTerminusForceDynamicOffsets`, clears stored promotion on enable so the next run re-proves from scratch and makes `Effective()` use only the live-built struct; Duo milestone/session gates stay off unless that live struct exists) and **Copy Live Offset Report** (`KRWDuoRemoteCallLiveOffsetReport()`, a 55-field live-vs-static comparison plus `platform_task_policy` info; also captured automatically after `krw_init` into the log as `[LIVE-OFFSETS]` and into `NSUserDefaults` `CyanideLastLiveOffsetReport`). Basis: `jinsb` (`34306/jinsb`, commit `19ec6e6`) and Cyanide `beta-10-changes` (commit `50ec263`).
Goal: admit and run devices/iOS builds **from runtime capability and live verification**, instead of requiring a pre-shipped `machine-build` row in allowlists, JSON profiles, or the RemoteCall target enum.

---

## 1. How jinsb does dynamic device support

jinsb has **no** `device_profiles/`, **no** `kernel_manifest.h`, **no** `offsets_24a94425.h`, and **no** `KRWDuoRemoteCallCurrentTarget()` machine/build switch. Its support comes from four mechanisms working together:

### 1.1 On-device kernelcache fetch, caching, and version check (`libgrabkernel2` + `partial`)
- `KRWContext downloadKernelcacheToURL:machine:build:` (`libgrabkernel2` + `partial` ZIP-range downloader) fetches **only the kernelcache** (~25 MB compressed, HTTP range requests against the IPSW/OTA zip), not the full IPSW.
- Firmware lookup: AppleDB API (`https://api.appledb.dev/ios/<product>;<build>.json`) plus known restore URLs; build aliases for factory-only labels (`24A94232` → `24A94425`, `24A427` → `24A437`).
- Cache location: kernelcache in `Library/Caches/Kernelcaches` (re-downloadable), derived process layout cached in **`Documents/krw-process-layout.plist`** because iOS purges `Library/Caches` at random (jinsb issue #93). Derived blob is keyed by `machine-build-sizeof(KPFResult)`.
- Safety: KASLR slide disclosure still verifies the kernel version string against the running kernel, so a mismatched/aliased kernelcache cannot silently pass off wrong offsets.
- Ordering: layout + kernelcache fetch happen **before** `krw_init` (`Kernel.m`), never while an ANE session is open.

### 1.2 `kpf` — kernel patch finder on the fileset kernelcache (`terminus/kpf/kpf.c`, ~1.1k lines)
`kpf_derive_file` parses the decompressed fileset kernelcache offline (top-level + `__PRELINK_TEXT` fileset entries) and derives:
- Kernel image layout (`staticKernelBase`, `imageSize`, `textExecBase`, `filesetBase`).
- ANE interface generation and full **plane geometry** from code: call chain `populateBindIO` → `populateAllIOBinds` → `traverseAllProcedureAndOperationGraphs` → `programLoadFromMachoFile`, stack frame sizes, saved-plane registers, `callerProcedureLowPlane`, `readPostObjectLinkOffset` (`kpf_ane_geometry`).
- `host_statistics64` cache table + `HOST_VM_INFO64` relay + the two bulk slots (control/data/ack control/ack data) with chained-fixup decoding (`kpf_host_stats`).
- Graphics trace ring + counter (`kpf_trace_ring`) and a verified zero-filled `0x3000` scratch window (`kpf_scratch`).
- **Process & sandbox fields from kernelcode patterns (`kpf_process_layout`)**: `allproc`, `procPidOffset`, `procROOffset`, `procROCredOffset`, `credLabelOffset`, `labelSandboxOffset`.
- `kernelUUID` (Mach-O UUID string) — a natural cache/identity key for kernels shared by several models.

### 1.3 Subtype + geometry carrier plan with runtime fallback (`target.m`, `Kernel.m`)
- Carrier plan selection takes only `KRWKernelLayout` (from `kernel_layout.c` on the kernelcache) + live `_ANEDeviceInfo aneSubType` (or architecture string fallback). No model-specific profile JSON is consulted.
- **`case 4` (A14): `cloneArchitecture = "h13"` on BOTH legacy and redirect geometry**, with `KRWCloneMLIR(arch, NO)` (modern MPS dialect first, legacy fallback). jinsb comment: *"H13 takes the compiler clone on both geometries: handed to aned directly, its carriers are refused (error 57)"*.
  - **Direct match to Cyanide's open A14 issues (#154, #303, #374, #316, #91, #219)** on `24B119`/`24B156`, which all fail in pre-prime `write64_max` with `com.apple.appleneuralengine:57 … operation not permitted (underlying=0x17)` (`loaded=0 handle=0`).
- **`socketOptional`**: A13 on redirect geometry gets socket carrier enabled but optional — if socket setup fails cleanly, `krw.m:856` stays on the ANE carrier instead of aborting `krw_init`.
- **Runtime zero-carrier fallback (`gKRWExtGenericS9`)**: if `krw_init` fails with native zero model *loading completely* (`did not reach the pinned post-store failure: loaded=1`), `Kernel.m` retries `krw_init` with generic read/zero models and persists `krw.genericS9=YES` in `NSUserDefaults`. Replaces per-build `sysctl` hacks with evidence-driven fallback.

### 1.4 Live-kernel thread/proc offset discovery (`Inject.m` `inj_discover`, `krw_process_layout`)
- Process fields (`allproc`, `proc_pid`, `proc_ro`, `proc_ro_cred`) come from `kpf` on the kernelcache.
- Thread fields are **found on the live kernel from own objects and cross-checked**, not read from chip tables:
  - Walk own task thread queue head (`task->threads`, common offset `0x50`), read the first thread (main thread, never freed), get real `thread_id` values from `thread_info(acts[i], THREAD_IDENTIFIER_INFO)` for own threads, and find the **unique** matching word in the thread window → `ctid`.
  - Find `t_tro` below `ctid` by structural proof: preceding list link's `prev`/`next` ends at the task queue head and the candidate `thread_ro` pointer's first word points back to the thread. Requires **exactly 1** candidate.
  - Derived invariants asserted before any write: `ctid - t_tro == 0xd8 || 0xd0` (A13 uses `0xd0`), `mutex = t_tro + 0x20` (state word before mutex has top byte `0x07`), `mach_exc_info = t_tro - 0x60` (all zero), `t_tro` back-pointer matches thread.
  - `jop_pid` found via the `{0, rop_pid, jop_pid}` triple appearing in both thread and task.
  - Nine fields observed constant across all seven checked iOS 27 kernels (A13–M5) are defaults, and every bootstrap read verifies them before writing.

---

## 2. Where Cyanide already is (closer than it looks) and what is still static

Cyanide **already has most of jinsb's dynamic KRW and live RemoteCall machinery**, but gates it behind static tables:

| Layer | Already dynamic on `beta-10-changes` | Still static (the actual blocker) |
| --- | --- | --- |
| Kernelcache on device | `libgrabkernel2` + `partial` already vendored; `kaslr_slide.c` downloads the exact KC and runs `krw_kernel_layout_resolve` at runtime | Alias/factory builds without AppleDB URL handling differ slightly; verify cache location/retention in `Documents` for derived layout |
| KRW layout & geometry | `kernel_layout.c` derives full `KRWKernelLayout` incl. planes, trace ring, scratch, `hostVMInfo64`, bulk slots, `socketPIDHashDescriptor`, `remoteCallTROLockReturn`, thread mutex/ctid/ipc/ast/task_exc_guard offsets | Works; `target.m` already switches only on ANE subtype + plane geometry (JSON geometry no longer used) |
| Carrier plan | `target.m` `KRWTargetConfigure(layout, subtype)` picks templates by subtype + geometry | Some special cases are build-specific `sysctl` helpers (e.g. `KRWIsIPad17_3Beta()`); no generic `loaded=1` retry fallback; A14 legacy lacks `cloneOnDirectFailure` |
| Process/task/thread live layout | `rc_layout.m` `RCDemoResolveTarget` proves proc (via PID hash), task, thread, `t_tro`, TRO, exception, IPC offsets on the live kernel and overlays them in `KRWDuoRemoteCallOffsetsEffective()`; `duo_milestone.m` derives `proc_task` and `thread_ro_task` live | `rc_layout.m` still calls `KRWDuoRemoteCallCurrentTarget()` for A13 check and `KRWDuoRemoteCallOffsetsEffective()` still **requires non-NULL `KRWDuoRemoteCallOffsetsForCurrentTarget()` base** |
| Backend admission | `CyanideOSAllowed()` gates iOS 27.0–27.2.1 (`24A`/`24B`) — already allows betas by numeric version | `TerminusCyanideOffsetsSupported` (hardcoded allowlist), `KRWTargetProfileFind` (static `target_profile.m` row from 897 JSONs), `kernel_manifest.h` (`device_profiles/` DB), `TerminusIsBetaBuild` (**iPhones A13–A20 only**, and routes betas to **file-tools-only** with no SpringBoard tweaks) |
| RemoteCall target identity | `offsets_24a94425.h` has runtime `TerminusResolved*` overrides | `KRWDuoRemoteCallCurrentTarget()` is a hardcoded `if/else` chain over `hw.machine`/`kern.osversion` returning ~400 enum constants; returns `KRWDuoRemoteCallTargetUnsupported` for unknown pairs → `KRWDuoRemoteCallOffsetsForCurrentTarget()` returns `NULL` → `krw_duo_remotecall_milestone_is_supported()` returns NO (`duo_milestone.m:549`), `offsets.m` ignores live offsets, `KRWDuoRemoteCallOffsetsEffective()` returns NULL |
| Cyanide `offsets.m` | Sets iOS 27 baseline for file/fd/socket fields (already used by beta file tools today) | `offsets_init()` calls `exit(EXIT_FAILURE)` if `!terminus_backend_target_supported()`; pulls thread fields from `KRWDuoRemoteCallOffsetsForCurrentTarget()` (not `Effective()`); decides VA window (`VM_MIN_KERNEL_ADDRESS`, `t1sz_boot`) via `duo->allproc >> 40` |

### Fields still needed by `offsets.m` / Duo that `RCDemoLayout` does not currently overlay
1. `allproc` — used by `offsets.m` only for VA window detection and by `offsets_24a94425.h` consumers; can come from kernelcache resolver (XPF/pattern like `TerminusResolvedAllproc`, or `kpf`-style finder) or be replaced in `offsets.m` by `kernelBase` window prefix.
2. `proc_ro_ucred` (`0x30` in all current 27 rows, also derived by `kpf` — or provable live from own proc → `proc_ro` → ucred chain).
3. `thread_machine_user_state` (`0x110` in 72 rows, `0x108` in 18 rows) and `thread_machine_cpu_data` (`0x1b8` / `0x1b0` / `0x1a0`) — `offsets.m` maps `upcb = user_state` and `contextdata = user_state - 8`, and `process.m:3006` uses `off_thread_machine_upcb` to kill a process via saved-state SP. Must be resolved/verified on dynamic targets (kernelcache pattern finder in `kernel_layout.c` or live check against own thread's known user state), not guessed.
4. `task_map` (`0x28`), `vm_map_pmap` (`0x58`), `pmap_tte`/`ttep` (`0x0`/`0x8`) — check which Terminus consumers actually read these on the Duo path; verify constant or derive.

---

## 3. What we should borrow — and what we should NOT

**Borrow from jinsb:**
- Capability-based admission driven by `CyanideOSAllowed()` + downloadable exact kernelcache + `kernel_layout.c` resolution + `KRWTargetConfigure` plan validity (instead of JSON profile/allowlist existence).
- Kernel UUID as cache key and kernel-group identity; derived layout cache persisted in `Documents` with struct-size/version + kernel UUID key.
- jinsb's `inj_discover` cross-check invariants added as **extra proof inside Cyanide's `rc_layout.m`** (`thread_id` from `thread_info` → unique `ctid` match, `t_tro` list-link/back-pointer proof, `ctid - t_tro` distance sanity, mutex state byte `0x07`, zero `mach_exc_info`). This is pure verification on already-allocated own objects — it makes live resolution *safer* than static tables on new chips (would have caught the M5 `+0x8` shift automatically).
- A14 `cloneOnDirectFailure` on subtype 4 (and legacy A14 H13 clone fallback): Cyanide's `transport.m` already has `cloneOnDirectFailure` which switches to clone transport on **any** `loaded=0 && handle==0` failure and tries both modern and legacy MPS dialects. Setting `cloneArchitecture = "h13"` + `cloneOnDirectFailure = YES` on subtype 4 keeps direct loading on builds where it works (`24A446`) and falls back to compiler clone on error-57 builds (`24B119`/`24B156`) — lower risk than jinsb's clone-always switch.
- Generic `krw_init` retry fallback for zero carriers (`loaded=1` on two-map native zero, or ANE load rejection `code 6`/`0x10004`) using generic one-map `kZeroGeneric` (+ `acceptsCompletedLoad` where appropriate), cached per kernel UUID. Subsumes per-build `sysctl` hacks over time.

**Do NOT borrow / do NOT change in this plan:**
- Do **not** replace Cyanide's `duo_milestone` persistent SpringBoard session / worker engine with jinsb's `Inject.m` borrowed-thread + exception-port pumps. Cyanide's tweaks and live-session lifecycle depend on Duo; `rc_layout.m` already proves live offsets without jinsb's pump model.
- Do **not** delete `device_profiles/`, `kernel_manifest.h`, `target_profile.m`, or `TerminusCyanideOffsetsSupported` in the first rollout. Keep them as the **"confirmed on hardware"** fast-path/badge, offline regression oracle, and instant rollback target.
- Do **not** route A13 (`iPhone12,*`, subtype 3) into the Duo live-session path blindly: A13 uses `TerminusA13Legacy` and its own session rules (`terminus_a13_legacy.m`, `ios27_availability.m`). Keep A13 on its existing session model initially; allow its KRW/file-tools admission dynamically via layout+subtype only where carrier plan is proven (and optional `socketOptional` fallback later).
- Do **not** enable any silent Terminus run on an unverified pair (hard rule from earlier user feedback: no silent background exploit runs — always explicit user tap + visible progress, incl. the ~25 MB first-time kernelcache download and estimated time).

---

## 4. Implementation plan (phased, each phase buildable & testable alone)

### Phase 1 — Dynamic KRW + file-tool admission (no per-model profile needed)
Goal: any iPhone/iPad on an allowed iOS 27 build whose exact kernelcache resolves and whose subtype+geometry has a valid `KRWTarget` plan can run KRW and file tools without a profile JSON, allowlist row, or Experimental toggle.

1. **Kernelcache/layout preflight helper** (new small module or extension in `krw.m`/`target_profile` replacement, e.g. `dynamic_support.m/.h` in `Cyanide/terminus/sources/krw/`):
   - Input: `machine`, `build` (apply `KRWOffsetsBuild` alias only for verified kernel-identical aliases; factory-only `24A94232`/`24A427` aliases handled like jinsb's `KRWExtKernelBuild`).
   - Ensures exact kernelcache is on disk or downloads via existing `downloadKernelcacheToURL` (with existing AppleDB known-URL fallbacks; verify AppleDB lookup handles iPad betas and missing entries like `24B120`/`24A94232`).
   - Runs `krw_kernel_layout_resolve` + `krw_kernel_layout_validate` + `KRWTargetConfigure(layout, liveSubtype)` (live subtype readable pre-KRW via `KRWReadANECPUSubtype` using `_ANEDeviceInfo` — check sandbox allows `_ANEDeviceInfo aneSubType` before KRW; if sandbox blocks it pre-KRW, do subtype check inside `krw_init` and preflight only layout+geometry validity).
   - Caches derived `KRWKernelLayout` + `kernelUUID` + plan result in `Documents/krw-dynamic-layout-<uuid>.plist` (versioned struct encoding), invalidated on build/UUID change. Reuse the already-downloaded kernelcache from `kaslr_slide.c` cache so preflight does not download twice.

2. **Admission gates in `Cyanide/kexploit/terminus_backend.m`**:
   - `TerminusDynamicKRWEligible()` (or extend `TerminusCyanideOffsetsSupported` replacement path): `CyanideOSAllowed()` && not on explicit hard-blocklist (`ipad14,3-24B156` #107, known fatal pairs, unsupported OS trains) && preflight layout resolves (or pair already in confirmed allowlist/profile).
   - `terminus_backend_target_supported()`: admit confirmed allowlist/profile pairs (today's behavior) **OR** dynamically eligible pairs (returning YES once layout preflight has succeeded; for first-run before download, return a new candidate state rather than pretending ready — see UI below).
   - `terminus_backend_file_tools_only()`: return YES only if SpringBoard/RemoteCall dynamic readiness has not been proven — **decouple this from "is a beta build"** and from `!TerminusCyanideOffsetsSupported`. Initially for new dynamic pairs default to file-tools-first on first run, then upgrade cached status to full tweaks after `rc_layout` + Duo self-check passes on device (safe ramp: file tools → RemoteCall → tweaks). Known confirmed allowlist pairs keep their current level immediately.
   - `terminus_backend_support_level()` / `terminus_backend_springboard_session_supported()` (`terminus_backend.m`) and `ios27_availability.m` (coordinate with other session — it is currently dirty): use the same cached support state instead of static beta/iPhone checks.
   - `terminus_prober.m` (`KRWTargetProfileFind` display): show `"dynamic (<kernelUUID prefix>)"` when no static profile row exists, so "Share Device Info" stays informative.

3. **UI & user consent (no silent runs)**:
   - Where the app currently shows "Not Supported" / "Run Exploit" (`SettingsViewController.m` and HomeViewController/Packages gates — check clean status before editing any dirty file):
     - Known-confirmed pair: current flow unchanged.
     - Dynamically eligible / unverified candidate: label "Supported via dynamic detection (untested on this build)" and show the existing explicit Run Terminus confirmation dialog with an extra line: *"First run on this build downloads the kernelcache (~25 MB) to derive offsets. It takes about 1–2 minutes."*
     - Network unavailable + no cached kernelcache: clear error before starting KASLR (jinsb's pattern: fetch layout before session so failure is clean and panic-free).

4. **`offsets_init()` guard (`Cyanide/kexploit/offsets.m`)**:
   - Never `exit(EXIT_FAILURE)` for a missing profile row on an allowed OS: only fail hard when `!CyanideOSAllowed()`. For dynamically admitted pairs before live thread layout exists, set baseline + VA window from `KRWKernelLayout.staticKernelBase` (`(base >> 40) == 0xffffff` → 39-bit `0xfffffff0…` window; else 42-bit `0xfffffe00…` window) and mark thread-dependent offsets unready until Phase 2 overlays them (file tools never touch thread offsets — already true today for beta file tools).

**Tests (Phase 1):**
- Offline harness over all **133 local kernelcaches** in `.triage-cache/kltest/sha_paths.json` (and/or the 132 already resolved): assert `krw_kernel_layout_resolve` + `KRWTargetConfigure` succeeds for supported geometry/subtypes and check derived addresses against the 897 existing `device_profiles/*.json` files that share each kernel SHA (free oracle — thousands of cross-checks with zero downloads).
- Update `tests/ios27-layouts/test_layouts.py` and `tools/terminus/gen_support_matrix.py` to reflect capability-based admission (add a "Dynamic (layout-derived)" state rather than "Blocked" for profile-less builds in range, keep `Blocked` for `24C*` and #107 blocklist). Add new test under `tests/dynamic-admission/`.

---

### Phase 2 — Dynamic RemoteCall & `offsets.m` offsets (SpringBoard tweaks on unlisted builds)
Goal: RemoteCall and tweaks run from live-verified offsets on devices/builds without an `offsets_24a94425.h` block.

1. **Decouple `rc_layout.m` from `KRWDuoRemoteCallCurrentTarget()`**:
   - In `RCDemoResolveTarget` (and `KRWDuoRemoteCallOffsetsEffective`): replace `KRWDuoRemoteCallTargetIsA13(KRWDuoRemoteCallCurrentTarget())` with a machine/kernel check that does not depend on the enum (`TerminusIsA13Machine(hw.machine)` — already available and used elsewhere).
   - Add jinsb-style proof inside `rc_layout.m` for unknown/unlisted targets (and optionally as sanity check everywhere):
     - Use own `task_threads(mach_task_self(), …)` + `thread_info(THREAD_IDENTIFIER_INFO)` to cross-check `layout.thread_ctid` (exactly one matching `thread_id` word in first thread's `0x300..0x600` window, matching `layout.thread_ctid` offset).
     - Cross-check `layout.thread_t_tro` relationship (`ctid - t_tro` in `{0xd0, 0xd8}`, list link at `t_tro - 0x10` ending at task queue head, `*t_tro` points to `thread_ro` whose first word matches thread, `mach_exc_info` qwords zero on own idle main thread before guard state is installed — note timing: check before Duo arms exception ports).
     - Verify `thread_machine_user_state` (for `offsets.m` `upcb`): locate via kernelcache pattern in `kernel_layout.c` (like existing `remoteCallThread*Offset` fields) OR verify on live own thread by finding pointer to userspace `arm_saved_state` whose `sp` matches current thread stack bounds / `thread_get_state` values; store into `layout.thread_machine_user_state` and `thread_machine_cpu_data` (or derive `cpu_data` only if needed — audit consumers of `off_thread_machine_cpu_data` first).
   - Extend `RCDemoLayout` (versioned) with `proc_ro_ucred` (or verify constant `0x30` against own `proc` → `proc_ro` → `ucred` pointer chain) and `thread_machine_user_state` so `KRWDuoRemoteCallOffsetsEffective()` has a complete answer.

2. **Make `KRWDuoRemoteCallOffsetsEffective()` return a live-built struct without a static base** (`rc_layout.m` + `offsets_24a94425.h` declarations):
   - When `KRWDuoRemoteCallOffsetsForCurrentTarget()` returns non-NULL: keep current behavior (static base + live overlay + existing `TerminusResolved*` hooks) — zero change for all currently working pairs.
   - When it returns NULL (unknown enum): construct a zeroed `KRWDuoRemoteCallOffsets` from `krw_info()` / `krw_pid_hash_descriptor` / `krw_remotecall_stack_layout` + `RCDemoLayout` (requires `RCDemoResolveTarget` to have run, or returns a preflight struct for read-only offsets and full struct after `RCDemoResolveTarget`), filling remaining fields with verified constants/derived values (`proc_ro_ucred`, `allproc` from runtime resolver on downloaded KC — implement XPF-less `allproc` pattern finder from `kpf.c` `kpf_process_layout` in `kernel_layout.c`, which derives `allproc` without symbols!). Remove the `if (!base) return NULL;` early-out once a live layout exists.

3. **Update consumers to use `Effective()` and dynamic gates**:
   - `Cyanide/kexploit/offsets.m`: use `KRWDuoRemoteCallOffsetsEffective()` instead of `KRWDuoRemoteCallOffsetsForCurrentTarget()`; compute `VM_MIN_KERNEL_ADDRESS`/`VM_MAX_KERNEL_ADDRESS`/`t1sz_boot` from `krw_info().kernelBase` prefix rather than `duo->allproc >> 40` (`allproc` becomes `layout`/`kernel_layout`-derived or unused for window math). Keep A13's special `24B156A13` branch via `TerminusIsA13Machine` instead of enum equality.
   - `duo_milestone.m` (coordinate with other session — currently dirty!):
     - `krw_duo_remotecall_milestone_is_supported()`: allow dynamic targets when layout preflight + `RCDemo` capability succeeded (or defer to runtime `RCDemoResolveTarget` return value once KRW is up). Replace enum-only check with `(KRWDuoRemoteCallOffsetsForCurrentTarget() != NULL) || terminus_backend_dynamic_remote_call_eligible()`.
     - `krw_duo_general_pump_supported()`: replace `KRWDuoRemoteCallCurrentTarget() == KRWDuoRemoteCallTarget24A446H18Phone14` special case with direct `machine`+`build` comparison (functionally identical, removes enum dependency).
     - Verify `offsets_24a94425.h:10206` wrapper (`KRWDuoRemoteCallOffsetsEffective()` callers in `TaskRop`, `Exception`, `VM.m`) all go through `Effective()` — grep for any remaining direct `KRWDuoRemoteCallOffsetsForCurrentTarget()` consumers and switch RemoteCall consumers to `Effective()` (`duo_milestone.m` lines 1025, 1047, 1702 currently call `ForCurrentTarget()` just for side-effect caching — make those cache-independent).

4. **Support-level promotion**:
   - After a dynamic pair completes KRW + `RCDemoResolveTarget` + Duo session self-test on device, write a `NSUserDefaults`/Documents cache entry keyed by `kernelUUID` (e.g. `krw.verifiedTweaks.<uuid> = YES`) so subsequent runs immediately report full support (no repeated slow proof or re-prompt).
   - If `RCDemoResolveTarget` or Duo self-test fails on a dynamic pair, keep that kernel UUID in file-tools-only mode (persist failure reason for diagnostics) and never retry silently.

**Tests (Phase 2):**
- Compiled unit tests for the new `ctid`/`t_tro`/`user_state` invariant checkers on synthetic thread/task buffers (valid M5 `0x420` layout, A13 `0x408`/`0xd0` layout, shifted-by-8 corrupted layout must be rejected or re-found, two candidate `t_tro` rejected).
- Unit test `KRWDuoRemoteCallOffsetsEffective()` fallback path with `KRWDuoRemoteCallCurrentTarget() == KRWDuoRemoteCallTargetUnsupported` (stubbed KRW/`RCDemo` getters via harness) — assert non-NULL and consistent thread/task fields.
- Offline cross-check of `kernel_layout.c` new `allproc`/`user_state` finders against XPF/allproc values on all local kernelcaches (we have 133 locally, incl. A13–A20 and M1–M5) and against existing `offsets_24a94425.h` `allproc` rows (compare VA-window-normalized offsets where different builds share `__DATA` deltas).

---

### Phase 3 — jinsb's carrier robustness (fixes non-offset issue classes on known & new builds)
Independent of Phases 1–2 (can ship earlier if desired — good quick win):

1. **A14 subtype 4 compiler-clone fallback (`target.m` `case 4`)**:
   - For non-M1-iPad A14 (`subtype == 4`), add:
     `configured.cloneArchitecture = "h13"; configured.cloneOnDirectFailure = YES;` on **both** legacy and redirect geometry (keep redirect's existing `readCarrierKind`/`kReadH13` selections).
   - `transport.m` already engages clone transport on `loaded=0 && handle==0` (error 57 included) and tries modern then legacy MPS dialect (`transport.m:722`). Confirm `traceCarrierLifetime` is not required for A14 (only M1 sets it — check `transport.m` clone path works for non-M1 subtype 4; M1 already uses `cloneArchitecture="h13"` + `cloneOnDirectFailure=YES` + `cloneUsesLegacyMPSDialect=YES`, so `transport.m` supports it).
   - Target issues to cite for testers: #154, #303, #374, #316, #91, #219 (all `24B119`/`24B156` A14 error-57 logs). Note: this is a **candidate carrier fix**, must be labeled unverified until an A14 user confirms on device — add to `BETA-10` notes as test request, not guaranteed fix.
2. **Generic zero-carrier retry fallback (`krw.m` + `target.m`)**:
   - Port jinsb's `gKRWExtGenericS9` idea generalized for Cyanide: if `krw_init` fails on a two-map zero plan with `loaded=1` ("did not reach the pinned post-store failure: loaded=1") **or** ANE program load refusal on `zero_h18` (`code 6` / status `0x10004`), retry `krw_init` once with a fallback plan (`kReadS9`/`kReadGeneric` + one-map `kZeroGeneric` + `acceptsCompletedLoad`, `zeroMapCount=1`, `transientZeroWrite=YES`) and persist success per `kernelUUID` in `NSUserDefaults`.
   - Keep our verified `KRWIsIPad17_3Beta()` branch as primary for that known pair; generic retry covers future betas/models with the same failure without new `sysctl` code.

---

### Phase 4 — Cleanup, matrix regeneration & rollout
1. Once dynamic path is proven on hardware across representative chips (A13 iPhone 11 Pro, A14 iPhone 12 on `24B156`, A15–A18 iPhone, M1 iPad, M5 `iPad17,x`):
   - Shrink `TerminusCyanideOffsetsSupported` to an optional "hardware-confirmed overrides/badges" list (or keep as fast-path only) and make `TerminusExperimentalEntry` obsolete for pairs that pass preflight — remove the Experimental opt-in requirement for dynamically verified pairs (keep Experimental toggle only for explicitly experimental edge cases if needed).
   - Keep `device_profiles/*.json` for matrix metadata and offline tests, or reduce regeneration churn by having `SUPPORT-MATRIX.md` distinguish "Confirmed (profile + allowlist)", "Dynamic (layout-verified capability)", "Blocked (27.3+ / blocklist)". Update `tests/terminus-profiles/test_profiles.py` and related matrix tests in the same commit so `--check` and CI stay green.
2. Observability (no telemetry on `beta-10-changes` — compatibility telemetry was deliberately held back to `compat-telemetry` branch in `0fd2777`; do **not** reintroduce network telemetry here):
   - Add clear lines in the local Terminus log / Share Device Info: `kernelUUID`, derived layout source (`cached` / `kernelcache`), carrier plan used (`direct` / `clone-h13` / `generic-fallback`), `rc_layout` live proof result and discovered key offsets. Users can paste that block in device issues — zero server needed.

---

## 5. Risks and concrete mitigations

| Risk | Mitigation |
| --- | --- |
| Wrong thread/struct offset on new chip causes kernel panic during RemoteCall or process kill | Reuse `rc_layout.m` live proof + add jinsb's `thread_id`/`t_tro` invariants; stage rollout as file-tools → RemoteCall self-test → tweaks; never write kernel thread memory until all cross-checks pass. |
| `process.m` force-kill via `off_thread_machine_upcb` uses wrong `user_state` on an unverified chip | Gate kernel-kill / saved-state-SP writes on `user_state` having been explicitly proven (derived + cross-checked), not on a default constant. |
| `Library/Caches` purge or OTA update leaves stale layout cache | Store derived layout/verified plan cache in `Documents`, key by Mach-O `kernelUUID` + `kern.osversion` + resolver version, and re-check `kernelcache` version string before KASLR (already done by `kaslr_slide.c`). |
| First-run kernelcache download (~25 MB) fails on beta firmware absent from AppleDB/CDN | Reuse existing `libgrabkernel2` known-URL fallbacks + OTA asset lookup (already in Cyanide `appledb.m`); fail cleanly *before* KASLR/ANE session starts with clear "kernelcache could not be downloaded — check internet" message (jinsb does exactly this). |
| Sandbox blocks `_ANEDeviceInfo` subtype read before `krw_init` | Check with a tiny test/preflight; if blocked, derive layout before `krw_init` and validate subtype+geometry inside `krw_init` as Cyanide already does. |
| Other agent sessions editing `duo_milestone.m`, `Exception.m`, `SettingsViewController.m`, `ios27_availability.m`, `PackageCatalog.m` concurrently | Do Phases 1–2 in a dedicated branch (e.g. `dynamic-device-support`) off a recent `beta-10-changes` commit, keep diffs minimal at gate boundaries, and coordinate merge/rebase for shared files. Do not re-add telemetry files. |
| Existing profile/matrix tests assert static admission buckets | Update `test_layouts.py`, `gen_support_matrix.py`, `test_profiles.py`, and related tests in the same commits that change the gates, and keep `gen_kernel_manifest.py --check` / `gen_support_matrix.py --check` green if files remain generated. |

---

## 6. Suggested execution order (effort & payoff)

1. **Quick win PR-sized commit (Phase 3.1):** A14 `case 4` `cloneOnDirectFailure` for error-57 builds — ~10 lines + test, directly addresses a large cluster of open A14 issues with hardware-independent reasoning (and existing M1-proven clone transport).
2. **Phase 1 (dynamic KRW/file-tool admission + layout cache + no-silent-run UI):** medium size, mostly `terminus_backend.m`, `offsets.m` baseline gate, preflight cache helper, matrix/test updates. Immediately makes all iPads and unlisted iPhones on 27.0–27.2.1 eligible like jinsb, without needing `rc_layout` changes yet.
3. **Phase 2 (live `Effective()` offsets + `ctid`/`t_tro`/`user_state` proofs + `duo_milestone`/`offsets.m` gates):** the core change that lets SpringBoard tweaks run on unlisted pairs. Highest care needed; land behind the staged promotion (file tools → verified tweaks).
4. **Phase 3.2 (generic zero-carrier fallback per `kernelUUID`) + Phase 4 cleanup.**
