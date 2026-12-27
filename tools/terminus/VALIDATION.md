# Terminus validation

The Terminus backend in Cyanide is gated by exact machine/build rows in
`Cyanide/kexploit/terminus_backend.m`. It currently admits:

| Device | iOS | Build | Status |
| --- | --- | --- | --- |
| iPhone 11 / 11 Pro / SE (2nd gen) | 27.2.1 | `24B156` | iPhone 11 Pro: Terminus KRW, kernel-header read, bulk session, and fast SpringBoard lookup validated. RemoteCall init is being ported to the Terminus H12 max/exact carriers; the latest build is awaiting a clean on-device run. `iPhone12,1` / `iPhone12,8` use the same A13 offsets and have allproc anchors, but have not been run in Cyanide. |
| iPhone 17 Pro Max (`iPhone18,2`) | 27.0.1 | `24A446` | Candidate, not yet runtime-validated in Cyanide |

## Build

```sh
cd Cyanide
CONFIG=Release ARCHS=arm64e ./build.sh
```

The IPA is written to `build/Cyanide-<version>.ipa`.

## iPhone 11 Pro (27.2.1, `24B156`)

1. Install the IPA and open Cyanide. The first run needs network access: the
   Terminus KASLR resolver downloads the exact `24B156` kernelcache from the
   Apple firmware CDN. Later runs reuse the cached image and slide.
2. Tap **Run** and watch the log. A successful startup includes:
   - `[TERMINUS] starting profile=iphone12,3-24B156`
   - `[TERMINUS] ... KASLR ...`
   - `[TERMINUS] KRW_API INIT ready slide=... base=...`
   - `[TERMINUS] KRW_API bulk_session_begin PASS`
   - `[TERMINUS] kernel header probe com.apple.kernel ... magic=0x100000cfeedfacf`
   - `[+] Terminus kernel_base:  ...`
   The `iPhone12,3` target is an ANE per-operation profile, not a socket-carrier
   target. Cyanide opens Terminus's acknowledged bulk `host_statistics64`
   session for reads. Do not expect a `SOCKET_CARRIER` line.
3. The first process lookup used to walk allproc and exceed the 12-second
   RemoteCall init watchdog. The iPhone12,3 profile now resolves SpringBoard
   from `kernproc` (`0xfffffff007c82d90` + slide): `kernproc->le_prev` is
   launchd, and SpringBoard is normally one hop away. The boot anchor found
   `kernproc=0xffffffe20e21a410`, `tail=launchd`, then SpringBoard
   `proc=0xffffffe20e902c30 pid=37` in about 0.5 s.
4. Our own proc still uses the allproc head (`0xfffffff00ad68200` + slide).
   `task_self()` now lazily calls the Terminus `proc_self()` path; without
   that, RemoteCall failed with `invalid self task task=0`.
5. The `proc_find` PID hash descriptor for `24B156` is
   `0xfffffff00ada7058`; the bucket link is `proc+0xa0` and the pid sits at
   `link-0x40`. The separate table at `0xfffffff00ada7068` is a `struct pid`
   hash, not the `proc` hash; do not substitute it for `proc_find`.

## RemoteCall on A13/H12

The RemoteCall init is now past the proc lookup and self-task check. The
remaining work is carrier-specific:

- The H12 max carrier needs both 32-bit lanes of the target qword nonzero. A
  32-bit exact store for the JOP bit at `thread+0x100` is rejected, leaving the
  target unchanged and tripping the 12 s init watchdog.
- The target's `TH_IN_MACH_EXCEPTION` bit at `thread+0xc8` must be cleared with
  `krw_kwrite64_exact(...,0)` and restored with
  `krw_kmax64(...,(1ULL<<32)|options)`, matching the Terminus demo.
- The TRO-dance helper's options, mutex and saved TRO slot must use the max /
  exact / write-buffer carriers rather than raw 16/32-bit writes.

The latest build ports those writes from the Terminus demo into
`Thread.m`, `kutils.m` and `RemoteCall.m`. The next clean on-device run should
retry the `-TerminusSelfTest YES -TerminusRemoteCallSelfTest YES` probe.

## Bulk-session lease (important)

`Documents/bulk_session.open` is written before `krw_kread_bulk_session_begin`
and removed only after `krw_kread_bulk_session_end` succeeds. A clean SIGTERM
shutdown removes it. If Cyanide is killed while a run or the kernel session is
still active, the marker remains and the next launch refuses to initialize
Terminus until the device is rebooted. This guard is deliberate: a stale bulk
host_statistics64 session left by a killed run caused the next `krw_init` to
panic during exact-scratch setup.

## Recommended first SpringBoard test

Use **SBCustomizer** (Settings → Home Screen → SBCustomizer):

- Set **Home columns** to `5` for a five-column Home Screen. Set **Dock icons**
  to `5` (4–7) for a five-icon Dock.
- SBCustomizer is RemoteCall-only and verifies each setter, so a renamed iOS 27
  SpringBoard class or selector fails in the log instead of writing blindly.
- StatBar, NSBar, NiceBarLite, AxonLite, Themer, Live Wallpaper and GravityLite
  depend more heavily on SpringBoard view classes; test them only after the
  basic RemoteCall arm and SBCustomizer layout change work.

The first arm is now fast (the SpringBoard tail lookup is a few reads), but the
H12 carrier writes still need the clean run above. If Cyanide goes to the
background, the arm is refused by design.

## iPhone 17 Pro Max (27.0.1, `24A446`) — candidate

Use the same steps. The expected profile is `iphone18,2-24A446`. The kernel
addresses, bulk cache slots and H18 carrier geometry were derived from the
exact `24A446` kernelcache and the device's native H18 models; the HWX CPU
subtype is 10. The profile has **not** been run on hardware yet.

If the ANE model admission fails, the log will stop before any kernel write.
The candidate should remain disabled in `terminus_backend.m` until the
on-device read/write/proof and cleanup pass.

## iPhone Air (27.0.1, `24A446`) — candidate

| Device | iOS | Build | Status |
|---|---|---|---|
| iPhone Air (`iPhone18,4`) | 27.0.1 | `24A446` | Candidate, static derivation only, not yet runtime-validated; test-branch admission for on-device proof, upstream admission should stay gated behind TerminusSelfTest until logs pass |

## What is not yet ported

- Terminus persistence across app launches. Cyanide re-exploits on every
  launch on iOS 27; the old launchd-anchored socket recovery is disabled.
- Cyanide offsets outside the RemoteCall/primitive set. Tweak-specific
  structures still inherit nearby iOS 26 values where no iOS 27 measurement is
  available, so individual tweaks need validation separately.
- The other Terminus profiles (`iPad16,1`, `iPhone19,2`, `iPhone19,4`) are not
  admitted by Cyanide until their Cyanide offsets are ported.

## Community Terminus PR profiles (ported 2026-12-27, untested in Cyanide)

Ported from Revealer-team/Terminus pull requests. Each was runtime-validated
by its PR author on the physical device (except where noted); none has been
run with Cyanide. Offsets were trusted from the PR, not re-derived from the
kernelcache here. Treat every row as a candidate until a tester posts a clean
Terminus Offset Probe.

| Device | iOS | Build | RemoteCall | Source | Upstream evidence |
| --- | --- | --- | --- | --- | --- |
| iPhone 15 Pro (`iPhone16,1`) | 27.0.1 | `24A446` | yes (shares the `iPhone16,2` block and kernelcache) | PR #33 | KRW proof + animated SpringBoard overlay, `getpid=37`, exact restore |
| iPhone 17 (`iPhone18,3`) | 27.0.1 | `24A446` | yes (shares the `iPhone18,2` block and kernelcache) | Cyanide PR #16 | KRW probe passed on the phone (`capabilities=0xbff`); no SpringBoard run reported |
| iPhone 17 (`iPhone18,3`) | 27.2.1 | `24B156` | yes (own block) | PR #34 | KRW proof + SpringBoard overlay on two boots |
| iPhone Air (`iPhone18,4`) | 27.2.1 | `24B156` | yes (own block) | PR #38, Fluidity PR #4 | KRW proof and SpringBoard animation changes in Fluidity on the phone |
| iPhone 14 Pro (`iPhone15,2`) | 27.2 | `24B119` | no | PR #37 | KRW proof on device (`capabilities=0xbff`) |
| iPhone 14 Pro (`iPhone15,2`) | 27.2.1 | `24B156` | no | PR #37 | offsets-verified, on-device validation pending |
| iPhone 16 Pro Max (`iPhone17,2`) | 27.0.1 | `24A446` | yes (shares the `iPhone17,1` profile, block and kernelcache) | Cyanide PR #10 | none on this phone; the PR author reports a SpringBoard session and a tweak on `iPhone17,1` |
| iPhone 16 Pro Max (`iPhone17,2`) | 27.2.1 | `24B156` | no | C4rl0sG fork | none — no device logs or evidence in the fork |

Notes:

- `iPhone16,1` reuses the kernel-R/W profile, RemoteCall block and completed
  model-load acceptance of `iPhone16,2` / 24A446 (identical kernelcache,
  sha256 `71d3232a…feea6f243`). Its only device-specific change is a larger
  KASLR squeeze headroom (1536 MiB), because the 15 Pro jetsams earlier than
  the Pro Max during the disclosure fill.
- `iPhone18,4` takes its RemoteCall block from RomashkaTea/Fluidity PR #4.
  `rcfinder`, ported from `iPhone18,3` / 24B156 on Apple's exact kernelcache
  (sha256 `d2847124…c359270`), gives the same globals and thread fields.
- Both `iPhone15,2` rows carry a kernel-R/W profile but **no RemoteCall offset
  table**, so SpringBoard tweaks cannot inject yet; kernel read/write and the
  offset probe run. RemoteCall offsets for these still have to be derived (see
  `tools/terminus/rcfinder`).
- `iPhone15,2` is A16 (HWX subtype 6) and reuses the existing subtype-6
  carriers shared with `iPhone15,3`; no new templates were added.
- `iPhone17,2` / 24A446 uses the `iPhone17,1` / 24A446 values throughout: both
  of Apple's kernelcaches have sha256 `fa07057b…876e5f95`. The fork's row for
  this build used a one-map zero and direct exact writes, which do not fit this
  ANE driver.
- `iPhone17,2` / 24B156 (16 Pro Max) came from the external
  `C4rl0sG/Cyanide-terminus-16-pro-max` fork, **not** an upstream Terminus
  PR, and the fork carries no test logs or evidence record — treat it as the
  least trusted row here. A18 Pro, HWX subtype 9; `read_s9_template.hwx` is
  byte-identical to ours and `zero_s9_template.hwx` is a new carrier whose
  sha256 matches the profile. No RemoteCall offsets were ported.
