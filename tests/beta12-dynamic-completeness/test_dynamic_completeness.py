#!/usr/bin/env python3
"""Dynamic completeness on kernelcache-capable devices (Beta 12 dynamic Phase 4).

Covers the three additions on beta-12-dynamic without needing a physical device:
1. offsets.m consumes live-proven kstackptr and file/vnode/label offsets only
   under the exact fileOffsetsReady contract (and never derives p_stat before
   the proven p_flag is applied). The unsafe candidate-pointer file proof is
   disabled, so fileOffsetsReady stays clear and offsets.m keeps its defaults.
2. kslide_kernelcache_matches_running() checks com.apple.kernel's inner LC_UUID
   (never the outer collection UUID) or the running kern.version string against
   a decoded candidate file, returning 1 / 0 / -1 without touching loader state.
3. Source wiring pins for manifest-free non-beta admission and the bounded,
   identity-verified kernelcache fallback chain in krw.m.
"""
import pathlib
import struct
import subprocess
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
KEX = ROOT / "Cyanide/kexploit"
KRW = ROOT / "Cyanide/terminus/sources/krw"
KASLR = ROOT / "Cyanide/terminus/sources/kaslr"


OFFSETS_HARNESS = r'''
#import <Foundation/Foundation.h>
#include <sys/sysctl.h>
#include <string.h>

static const char *gMachine = "iPhone99,1", *gBuild = "24B9999";
static int gLayoutMode = 0; // 0: NULL layout, 1: fileOffsetsReady=1, 2: fileOffsetsReady=0
static int fake_sysctl(const char *name, void *out, size_t *size, void *n, size_t nl) {
    (void)n; (void)nl;
    const char *s = strcmp(name, "hw.machine") == 0 ? gMachine :
                    strcmp(name, "kern.osversion") == 0 ? gBuild :
                    strcmp(name, "kern.osproductversion") == 0 ? "27.2" : NULL;
    if (s) {
        size_t need = strlen(s) + 1;
        if (out) { if (*size < need) return -1; memcpy(out, s, need); }
        *size = need;
        return 0;
    }
    uint32_t v = 0x462504d2;
    if (out) memcpy(out, &v, 4);
    *size = 4;
    return 0;
}
#define sysctlbyname fake_sysctl

#import "offsets.m"
#include "rc_layout.h"

static RCDemoLayout gL;
const RCDemoLayout *RCDemoCurrentLayout(void) {
    return gLayoutMode == 0 ? NULL : &gL;
}
const KRWDuoRemoteCallOffsets *KRWDuoRemoteCallOffsetsEffective(void) {
    return NULL;
}
bool terminus_backend_target_supported(void) { return true; }
bool terminus_backend_file_tools_only(void) { return true; }
void log_write(const char *s) { (void)s; }
uint64_t TerminusResolvedAllproc, TerminusResolvedPidHashDescriptor, TerminusResolvedPlatformTaskPolicy;
uint32_t TerminusResolvedProcTaskOffset, TerminusResolvedThreadTROOffset,
         TerminusResolvedThreadROTaskOffset, TerminusResolvedTaskSharedSlideOffset;

int main(int argc, char **argv) {
    if (argc < 2) return 2;
    gLayoutMode = atoi(argv[1]);
    memset(&gL, 0, sizeof(gL));
    gL.thread_machine_kstackptr = 0x148;
    gL.fileOffsetsReady = (gLayoutMode == 1) ? 1 : 0;
    gL.proc_p_fd = 0xd8;
    gL.proc_p_flag = 0x460;
    gL.proc_p_textvp = 0x530;
    gL.ucred_cr_label = 0x70;
    gL.fd_ofiles = 0x30;
    gL.fd_cdir = 0x40;
    gL.fp_glob = 0x18;
    gL.fg_data = 0x30;
    gL.vnode_v_name = 0xc0;
    gL.vnode_v_data = 0xd8;
    gL.vnode_v_parent = 0xb8;

    offsets_init();
    printf("kstack=0x%x fd=0x%x flag=0x%x stat=0x%x textvp=0x%x label=0x%x "
           "ofiles=0x%x cdir=0x%x fpglob=0x%x fgdata=0x%x vname=0x%x vdata=0x%x vparent=0x%x\n",
           off_thread_machine_kstackptr, off_proc_p_fd, off_proc_p_flag, off_proc_p_stat,
           off_proc_p_textvp, off_ucred_cr_label, off_filedesc_fd_ofiles, off_filedesc_fd_cdir,
           off_fileproc_fp_glob, off_fileglob_fg_data, off_vnode_v_name, off_vnode_v_data,
           off_vnode_v_parent);
    return 0;
}
'''


def build_fileset_kc(path: pathlib.Path, inner_uuid: bytes, outer_uuid: bytes,
                     version_text: bytes) -> None:
    # Outer MH_FILESET Mach-O: header + LC_UUID(24) + LC_FILESET_ENTRY(56).
    # Inner com.apple.kernel Mach-O at fileoff 0x400 with its own LC_UUID,
    # and the kernel version C string placed inside the image at 0x800.
    entry_cmdsize = 56
    name = b"com.apple.kernel\0"
    outer_sizeofcmds = 24 + entry_cmdsize
    outer_hdr = struct.pack("<IiiIIIII", 0xFEEDFACF, 0x100000C, 0, 0x11, 2,
                            outer_sizeofcmds, 0, 0)
    outer_uuid_cmd = struct.pack("<II", 0x1B, 24) + outer_uuid
    vmaddr = 0xFFFFFFF00700C000
    entry_cmd = struct.pack("<IIQQII", 0x80000035, entry_cmdsize, vmaddr, 0x400,
                            32, 0)
    entry_tail = name + b"\0" * (entry_cmdsize - 32 - len(name))
    buf = bytearray(0x2000)
    buf[0:32] = outer_hdr
    buf[32:56] = outer_uuid_cmd
    buf[56:56 + entry_cmdsize] = entry_cmd + entry_tail

    inner_hdr = struct.pack("<IiiIIIII", 0xFEEDFACF, 0x100000C, 0, 2, 1,
                            24, 0, 0)
    inner_uuid_cmd = struct.pack("<II", 0x1B, 24) + inner_uuid
    buf[0x400:0x420] = inner_hdr
    buf[0x420:0x438] = inner_uuid_cmd
    buf[0x800:0x800 + len(version_text) + 1] = version_text + b"\0"
    path.write_bytes(bytes(buf))


KS_PROBE_HARNESS = r'''
#include <stdio.h>
#include <string.h>
#include <sys/sysctl.h>

static int gUUIDMode = 0;
static const char *gUUID = "";
static const char *gVersion = "";

int fake_sysctlbyname(const char *name, void *oldp, size_t *oldlenp,
                      void *newp, size_t newlen) {
    (void)newp; (void)newlen;
    if (strcmp(name, "kern.uuid") == 0) {
        if (!gUUIDMode) return -1;
        size_t n = strlen(gUUID) + 1;
        if (oldp) memcpy(oldp, gUUID, n);
        if (oldlenp) *oldlenp = n;
        return 0;
    }
    if (strcmp(name, "kern.version") == 0) {
        size_t n = strlen(gVersion) + 1;
        if (oldp) memcpy(oldp, gVersion, n);
        if (oldlenp) *oldlenp = n;
        return 0;
    }
    return -1;
}

#define sysctlbyname fake_sysctlbyname
#include "kaslr_slide.c"
#undef sysctlbyname

int main(int argc, char **argv) {
    if (argc < 7) return 2;
    gUUIDMode = atoi(argv[1]);
    gUUID = argv[2];
    gVersion = argv[3];
    const char *pa = argv[4], *pb = argv[5], *pbad = argv[6];
    printf("%d %d %d\n",
           kslide_kernelcache_matches_running(pa),
           kslide_kernelcache_matches_running(pb),
           kslide_kernelcache_matches_running(pbad));
    return 0;
}
'''


class DynamicCompletenessTests(unittest.TestCase):
    def test_offsets_m_live_override_contract(self):
        with tempfile.TemporaryDirectory() as tmp:
            m = pathlib.Path(tmp, "off.m")
            m.write_text(OFFSETS_HARNESS)
            exe = pathlib.Path(tmp, "off")
            subprocess.run([
                "clang", "-fobjc-arc", "-w", "-I", str(KEX), "-I", str(KRW),
                str(m), "-framework", "Foundation", "-o", str(exe),
            ], check=True)

            def run(mode):
                out = subprocess.run([str(exe), str(mode)], check=True,
                                     capture_output=True, text=True).stdout
                return {k: int(v, 16) for k, v in
                        (p.split("=") for p in out.strip().split())}

            proven = run(1)
            self.assertEqual(proven["kstack"], 0x148)
            self.assertEqual(proven["fd"], 0xD8)
            self.assertEqual(proven["flag"], 0x460)
            self.assertEqual(proven["stat"], 0x464, "p_stat must follow proven p_flag")
            self.assertEqual(proven["textvp"], 0x530)
            self.assertEqual(proven["label"], 0x70)
            self.assertEqual(proven["ofiles"], 0x30)
            self.assertEqual(proven["cdir"], 0x40)
            self.assertEqual(proven["fpglob"], 0x18)
            self.assertEqual(proven["fgdata"], 0x30)
            self.assertEqual(proven["vname"], 0xC0)
            self.assertEqual(proven["vdata"], 0xD8)
            self.assertEqual(proven["vparent"], 0xB8)

            unproven = run(2)
            self.assertEqual(unproven["kstack"], 0x148,
                             "proven kstackptr still applies without fileOffsetsReady")
            self.assertEqual(unproven["fd"], 0xD0)
            self.assertEqual(unproven["flag"], 0x454)
            self.assertEqual(unproven["stat"], 0x458)
            self.assertEqual(unproven["textvp"], 0x548)
            self.assertEqual(unproven["label"], 0x78)

            absent = run(0)
            self.assertEqual(absent["kstack"], 0x150)
            self.assertEqual({k: v for k, v in absent.items() if k != "kstack"},
                             {k: v for k, v in unproven.items() if k != "kstack"})

    def test_kslide_identity_probe_inner_uuid_and_version(self):
        with tempfile.TemporaryDirectory() as tmp:
            tmp = pathlib.Path(tmp)
            ver_a = b"Darwin Kernel Version 27.2.1: Thu Dec 11 02:03:04 PDT 2026; root:xnu-13432.60.1~1/RELEASE_ARM64_T8130"
            ver_b = b"Darwin Kernel Version 27.1.0: Fri Oct 10 10:00:00 PDT 2026; root:xnu-13432.10.1~2/RELEASE_ARM64_T8130"
            inner_a = bytes(range(1, 17))
            outer_a = bytes(range(101, 117))
            inner_b = bytes(range(21, 37))
            outer_b = bytes(range(121, 137))
            pa = tmp / "kc_a.im4p"
            pb = tmp / "kc_b.im4p"
            pbad = tmp / "missing.im4p"
            build_fileset_kc(pa, inner_a, outer_a, ver_a)
            build_fileset_kc(pb, inner_b, outer_b, ver_b)

            def uuid_hex(b):
                h = b.hex().upper()
                return f"{h[:8]}-{h[8:12]}-{h[12:16]}-{h[16:20]}-{h[20:]}"

            shim = tmp / "shim.h"
            shim.write_text(
                "#include <stddef.h>\n"
                "static inline size_t fake_avail_mem(void) { return 1ULL << 30; }\n"
                "#define os_proc_available_memory fake_avail_mem\n"
            )
            m = tmp / "probe.c"
            m.write_text(KS_PROBE_HARNESS)
            exe = tmp / "probe"
            subprocess.run([
                "xcrun", "clang", "-O1", "-w", "-include", str(shim),
                "-I", str(KASLR), str(m), str(KASLR / "kernel_layout.c"),
                str(KASLR / "leak.c"), "-lcompression", "-o", str(exe),
            ], check=True)

            # kern.uuid hidden -> kern.version substring in decoded image.
            r = subprocess.run([str(exe), "0", "", ver_a.decode(), str(pa), str(pb), str(pbad)],
                               check=True, capture_output=True, text=True).stdout.split()
            self.assertEqual(r, ["1", "0", "-1"], r)

            # kern.uuid readable -> inner com.apple.kernel LC_UUID, not outer UUID.
            r = subprocess.run([str(exe), "1", uuid_hex(inner_a), ver_a.decode(), str(pa), str(pb), str(pbad)],
                               check=True, capture_output=True, text=True).stdout.split()
            self.assertEqual(r, ["1", "0", "-1"], r)
            r = subprocess.run([str(exe), "1", uuid_hex(outer_a), ver_a.decode(), str(pa), str(pb), str(pbad)],
                               check=True, capture_output=True, text=True).stdout.split()
            self.assertEqual(r, ["0", "0", "-1"], r)

    def test_source_wiring_for_admission_and_fallback(self):
        backend = (KEX / "terminus_backend.m").read_text()
        self.assertIn("if (!entry || entry->plan == 0) return true;", backend)
        self.assertIn("return entry->plan == 2 && entry->hwxSubtype == 3;", backend)
        self.assertIn('strcmp(m, "iPad14,3") == 0 && strcmp(b, "24B156") == 0', backend)

        krw = (KRW / "krw.m").read_text()
        self.assertIn("- (BOOL)prepareKernelcacheToURL:(NSURL *)url", krw)
        self.assertIn('#import "kernel_identity.h"', krw)
        self.assertIn("KRWKernelIdentityMatches(", krw)
        self.assertIn("[self downloadKernelcacheToURL:url", krw)
        self.assertIn("kslide_kernelcache_matches_running(url.fileSystemRepresentation)", krw)
        self.assertIn("if (tried >= 8) break;", krw)
        self.assertIn("if (!e->supported || !e->machine || !e->build) continue;", krw)
        self.assertIn('if (strcmp(e->machine, m) != 0) continue;', krw)
        self.assertIn("[self prepareKernelcacheToURL:cacheURL", krw)
        self.assertNotIn("KRWTargetProfileFind", krw)
        # Every successful return YES is preceded by a kernel identity match:
        # exact/alias, the direct identity lookup, and the bounded fallback.
        prep_start = krw.index("- (BOOL)prepareKernelcacheToURL:(NSURL *)url")
        prep_end = krw.index("- (void)storeSlide:", prep_start)
        prep = krw[prep_start:prep_end]
        self.assertEqual(prep.count("return YES;"), 3)
        self.assertNotIn("KRWKernelManifestFindBySHA", prep)

        layout = (KRW / "rc_layout.m").read_text()
        self.assertIn("RCResolveKstackPtrOffset(", layout)
        self.assertNotIn("layout->thread_machine_kstackptr = 0x150;", layout)
        self.assertIn("for (uint32_t threadTRO = 0x3d0; threadTRO <= 0x448;", layout)
        self.assertNotIn("RCResolveFileOffsets", layout)
        self.assertIn("layout.fileOffsetsReady = 0;", layout)

        offsets = (KEX / "offsets.m").read_text()
        self.assertIn("if (liveLayout->fileOffsetsReady)", offsets)
        self.assertLess(offsets.index("if (liveLayout->fileOffsetsReady)"),
                        offsets.index("off_proc_p_stat = off_proc_p_flag + 4;"))


if __name__ == "__main__":
    unittest.main()
