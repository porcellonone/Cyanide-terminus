#!/usr/bin/env python3
"""Phase 2: live-proven offsets for targets with no static offsets_24a94425.h row.

Compiles the real rc_layout.m into a test binary with a simulated kernel RAM
buffer, runs it on a fake unlisted machine/build (so KRWDuoRemoteCallCurrentTarget()
is Unsupported and KRWDuoRemoteCallOffsetsForCurrentTarget() is NULL), and checks
that KRWDuoRemoteCallOffsetsEffective() only returns a struct when every
supplemental structural proof is unique and exact.
"""
import pathlib
import subprocess
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
KRW = ROOT / "Cyanide/terminus/sources/krw"
KEX = ROOT / "Cyanide/kexploit"

HARNESS = r'''
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <stdbool.h>
#include <mach/mach.h>
#include <mach-o/dyld.h>
#include <dlfcn.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <sys/sysctl.h>
#include <unistd.h>

static const char *gMachine = "iPhone99,9", *gBuild = "24A5399z";
static int fake_sysctl(const char *name, void *out, size_t *size, void *n, size_t nl) {
    (void)n; (void)nl;
    const char *s = strcmp(name, "hw.machine") == 0 ? gMachine :
                    strcmp(name, "kern.osversion") == 0 ? gBuild :
                    strcmp(name, "kern.osproductversion") == 0 ? "27.0" : NULL;
    if (s) {
        size_t need = strlen(s) + 1;
        if (out) { if (*size < need) return -1; memcpy(out, s, need); }
        *size = need;
        return 0;
    }
    uint32_t v = 0x1b588bb3;
    if (out) memcpy(out, &v, 4);
    *size = 4;
    return 0;
}
#define sysctlbyname fake_sysctl
#define proc_listpids fake_proc_listpids
#define proc_name fake_proc_name
#define proc_pidinfo fake_proc_pidinfo
#define open fake_open
#define fstat fake_fstat
#define chdir fake_chdir
#define getcwd fake_getcwd
#define close fake_close
#define unlink fake_unlink
static int fake_proc_listpids(uint32_t a, uint32_t b, void *c, int d);
static int fake_proc_name(int pid, void *buf, uint32_t size);
static int fake_proc_pidinfo(int pid, int flavor, uint64_t arg, void *buf, int size);
static int fake_open(const char *path, int flags, ...);
static int fake_fstat(int fd, struct stat *st);
static int fake_chdir(const char *path);
static char *fake_getcwd(char *buf, size_t size);
static int fake_close(int fd);
static int fake_unlink(const char *path);

#include "rc_layout.m"

static int gPidListMode = 0; // 0: empty; 1: report extra pid 4242
static int fake_proc_listpids(uint32_t a, uint32_t b, void *c, int d) {
    (void)a; (void)b;
    if (!gPidListMode) return 0;
    if (!c) return (int)sizeof(pid_t);
    if (d < (int)sizeof(pid_t)) return 0;
    pid_t p = 4242;
    memcpy(c, &p, sizeof(p));
    return (int)sizeof(p);
}
static int fake_proc_name(int pid, void *buf, uint32_t size) {
    (void)pid;
    const char *name = "DynTest";
    size_t n = strlen(name) + 1;
    if (size < n) return 0;
    if (size < n) return 0;
    memcpy(buf, name, n);
    return (int)n;
}

bool gKernelUsesMTE = false;
uint64_t TerminusResolvedAllproc, TerminusResolvedPidHashDescriptor, TerminusResolvedPlatformTaskPolicy;
uint32_t TerminusResolvedProcTaskOffset, TerminusResolvedThreadTROOffset,
         TerminusResolvedThreadROTaskOffset, TerminusResolvedTaskSharedSlideOffset;

#define RAM_SIZE (32u * 1024u * 1024u)
static uint8_t simRam[RAM_SIZE];      // static kernel image window
static uint8_t heapRam[RAM_SIZE];     // far-away zone heap (simBase + 1 GB)
static uint64_t simBase;
static uint64_t simHeapBase;
static uint64_t simSlide = 0x24000000ULL;
static uint32_t stackMutex, stackCtid, stackIPC, stackAST, stackGuard;

static uint8_t *simPtr(uint64_t addr) {
    if (addr >= simBase && addr - simBase < RAM_SIZE)
        return simRam + (addr - simBase);
    if (addr >= simHeapBase && addr - simHeapBase < RAM_SIZE)
        return heapRam + (addr - simHeapBase);
    return NULL;
}

static long gResolveReads = 0;
static long gCrossPageReads = 0;
static int gForbidPageCross = 0;
int krw_kreadbuf(uint64_t kaddr, void *output, size_t size) {
    ++gResolveReads;
    if (size == 0) return KRWStatusOK;
    if (gForbidPageCross) {
        size_t page = (size_t)getpagesize();
        if (((size_t)kaddr & (page - 1)) + size > page) {
            ++gCrossPageReads;
            fprintf(stderr, "cross-page read: addr=%#llx size=%zu\n",
                    (unsigned long long)kaddr, size);
            return 1;
        }
    }
    uint8_t *p0 = simPtr(kaddr), *plast = simPtr(kaddr + size - 1);
    if (!p0 || !plast || plast < p0) return 1;
    memcpy(output, p0, size);
    return KRWStatusOK;
}
KRWInfo krw_info(void) {
    KRWInfo i = { .kernelSlide = simSlide, .kernelBase = simBase };
    return i;
}
BOOL krw_is_ready(void) { return YES; }
int krw_pid_hash_descriptor(uint64_t *address) {
    *address = simBase + 0x1801000ULL;
    return KRWStatusOK;
}
int krw_remotecall_stack_layout(KRWRemoteCallStackLayout *l) {
    memset(l, 0, sizeof(*l));
    l->lockReturn = simBase + 0x123456ULL;
    l->spillFromFP = -72;
    l->threadMutexOffset = stackMutex;
    l->threadCtidOffset = stackCtid;
    l->threadIPCActiveOffset = stackIPC;
    l->threadASTOffset = stackAST;
    l->taskExcGuardOffset = stackGuard;
    l->exceptionActionSize = 0x20;
    return KRWStatusOK;
}

static void w32(uint64_t addr, uint32_t v) { memcpy(simPtr(addr), &v, 4); }
static void w64(uint64_t addr, uint64_t v) { memcpy(simPtr(addr), &v, 8); }
static void wstr(uint64_t addr, const char *s) { strcpy((char *)simPtr(addr), s); }

static uint32_t gOffPfd = 0xd0, gOffFlag = 0x454, gOffTextvp = 0x548, gOffLabel = 0x78;
static uint32_t gOffKstack = 0x150, gOffOfiles = 0x28, gOffCdir = 0x48;
static uint32_t gOffFpGlob = 0x10, gOffFgData = 0x38, gOffVName = 0xb8;
static uint32_t gOffVData = 0xe0, gOffVParent = 0xc0;
static uint32_t gSelfTaskOffset = 0x900;
static int gAmbigFile = 0, gAmbigKstack = 0, gSparseKstack = 0,
    gWeakKstack = 0, gNoKstackFrames = 0;
static uint64_t gHeapAllocOff = 0x400000;
static uint64_t allocObj(void) { uint64_t a = simHeapBase + gHeapAllocOff; gHeapAllocOff += 0x2000; return a; }

static uint64_t gSelfVnode, gNameBufAddr;
static uint64_t gFsIno = 0x123456789ULL;
static uint32_t gFsUid = 501, gFsGid = 502;
static uint16_t gFsMode = 0100644;

static int fake_open(const char *path, int flags, ...) {
    (void)flags;
    const char *base = strrchr(path, '/');
    base = base ? base + 1 : path;
    if (strncmp(base, "cyfd", 4) != 0) return -1;
    memcpy(simPtr(gNameBufAddr), base, strlen(base) + 1);
    w64(gSelfVnode + gOffVName, gNameBufAddr);
    return 11;
}
static int fake_fstat(int fd, struct stat *st) {
    if (fd != 11) return -1;
    memset(st, 0, sizeof(*st));
    st->st_ino = (ino_t)gFsIno;
    st->st_uid = (uid_t)gFsUid;
    st->st_gid = (gid_t)gFsGid;
    st->st_mode = (mode_t)gFsMode;
    return 0;
}
static int fake_chdir(const char *path) { (void)path; return 0; }
static char *fake_getcwd(char *buf, size_t size) {
    if (size < 10) return NULL;
    strcpy(buf, "/fakecwd");
    return buf;
}
static int fake_close(int fd) { (void)fd; return 0; }
static int fake_unlink(const char *path) { (void)path; return 0; }
static int fake_proc_pidinfo(int pid, int flavor, uint64_t arg, void *buf, int size) {
    (void)flavor; (void)arg;
    if (!buf || size < 8) return 0;
    uint32_t st = 0;
    if (pid == getpid()) st = 2;
    else if (pid == 4242) st = 1;
    else return 0;
    uint32_t flags = 0x1400110;
    memcpy(buf, &flags, 4);
    memcpy((uint8_t *)buf + 4, &st, 4);
    return size < 136 ? size : 136;
}

static uint32_t hash_pid(uint32_t pid);
static void add_pid_hash(uint64_t tableVA, uint64_t proc, uint32_t pid) {
    uint64_t slot = tableVA + (hash_pid(pid) & 7) * 8ULL;
    uint64_t head = 0; memcpy(&head, simPtr(slot), 8);
    w64(proc + 0xa0, 0);
    if (!head) { w64(slot, proc + 0xa0); return; }
    uint64_t cur = head;
    for (int k = 0; k < 16; ++k) {
        uint64_t nxt = 0; memcpy(&nxt, simPtr(cur), 8);
        if (!nxt) { w64(cur, proc + 0xa0); return; }
        cur = nxt;
    }
}

static void build_file_fixtures(uint64_t selfProc, uint64_t lproc, uint64_t extraProc) {
    uint64_t fdesc = allocObj(), ofiles = allocObj(), fileproc = allocObj();
    uint64_t glob = allocObj(), vnode = allocObj(), fsnode = allocObj();
    uint64_t usrVnode = allocObj(), usrName = allocObj();
    uint64_t lVnode = allocObj(), lName = allocObj();
    uint64_t sbinVnode = allocObj(), sbinName = allocObj();
    uint64_t selfExeVnode = allocObj(), selfExeName = allocObj();
    uint64_t nameBuf = allocObj();
    w64(selfProc + gOffPfd, fdesc);
    w64(fdesc + gOffOfiles, ofiles);
    w64(ofiles + 8 * 11ULL, fileproc);
    w64(fileproc + gOffFpGlob, glob);
    w64(glob + gOffFgData, vnode);
    w64(vnode + gOffVName, nameBuf);
    gSelfVnode = vnode; gNameBufAddr = nameBuf;
    w64(vnode + gOffVData, fsnode);
    w64(fsnode + 0x08, gFsIno);
    w32(fsnode + 0x80, gFsUid); w32(fsnode + 0x84, gFsGid);
    w32(fsnode + 0x88, (uint32_t)gFsMode);

    w64(fdesc + gOffCdir, usrVnode);
    w64(usrVnode + gOffVName, usrName); wstr(usrName, "usr");

    const char *exeBase = [[[NSBundle mainBundle] executablePath] lastPathComponent].UTF8String;
    w64(selfProc + gOffTextvp, selfExeVnode);
    w64(selfExeVnode + gOffVName, selfExeName); wstr(selfExeName, exeBase ?: "DynTest");
    w64(lproc + gOffTextvp, lVnode);
    w64(lVnode + gOffVName, lName); wstr(lName, "launchd");
    w64(lVnode + gOffVParent, sbinVnode);
    w64(sbinVnode + gOffVName, sbinName); wstr(sbinName, "sbin");

    if (gAmbigFile) {
        uint64_t fdesc2 = allocObj();
        w64(fdesc2 + gOffOfiles, ofiles);
        uint32_t decoy = gOffPfd == 0xd8 ? 0xd0 : 0xd8;
        w64(selfProc + decoy, fdesc2);
    }

    uint64_t lro = allocObj();
    w64(lproc + 0x18, lro);
    uint64_t ucredSelf = allocObj(), ucredL = allocObj();
    uint64_t labelSelf = allocObj(), labelL = allocObj(), amfiObj = allocObj(), sbObj = allocObj();
    uint64_t selfRo = 0; memcpy(&selfRo, simPtr(selfProc + 0x18), 8);
    w64(selfRo + 0x30, ucredSelf);
    w64(lro + 0x30, ucredL);
    w64(ucredSelf + gOffLabel, labelSelf);
    w64(ucredL + gOffLabel, labelL);
    w64(labelSelf + 0x08, amfiObj);
    w64(labelL + 0x08, amfiObj + 0x200);
    w64(labelSelf + 0x10, 0);          // NULL sandbox slot allowed
    w64(labelL + 0x10, sbObj);         // non-NULL pointer slot allowed

    w32(selfProc + gOffFlag, 0x1000);
    uint8_t s2 = 2, l3 = 3, e1 = 1;
    memcpy(simPtr(selfProc + gOffFlag + 4), &s2, 1);
    w32(lproc + gOffFlag, 0x1000);
    memcpy(simPtr(lproc + gOffFlag + 4), &l3, 1);
    w32(extraProc + gOffFlag, 0x1000);
    memcpy(simPtr(extraProc + gOffFlag + 4), &e1, 1);
}

static uint32_t hash_pid(uint32_t pid) {
    pid ^= pid >> 16; pid *= 0x7feb352dU;
    pid ^= pid >> 15; pid *= 0x846ca68bU;
    pid ^= pid >> 16;
    return pid;
}

static void build_kernel(int selfIndex, uint64_t t_tro, uint32_t userStateOff,
                         uint32_t ctrlPortOff, uint32_t ropOff,
                         int breakAllproc, int dupUserState) {
    memset(simRam, 0, sizeof(simRam));
    memset(heapRam, 0, sizeof(heapRam));
    simHeapBase = simBase + 0x40000000ULL;
    stackMutex = (uint32_t)(t_tro + 0x28);
    stackCtid = (uint32_t)(t_tro + 0xd8);
    stackIPC = 0x43b;
    stackAST = (uint32_t)(t_tro + 0x1c);
    stackGuard = 0x614;

    uint64_t heap = simHeapBase;
    uint64_t allprocVar = simBase + 0x1800000ULL;
    uint64_t procAddr[6];
    for (int i = 0; i < 6; ++i) {
        uint64_t p = heap + (uint64_t)i * 0x10000ULL;
        procAddr[i] = p;
        w64(p + 0x18, p + 0x2000ULL);
        w64(p + 0x2000ULL + 0x8, p + gSelfTaskOffset);
        w32(p + 0x60, (uint32_t)(getpid() + i + 100));
    }
    for (int i = 0; i < 6; ++i) {
        uint64_t p = procAddr[i];
        w64(p + 0, (i < 5) ? procAddr[i + 1] : 0);
        w64(p + 0x8, (i == 0) ? allprocVar : procAddr[i - 1]);
    }
    w64(allprocVar, procAddr[0]);
    if (breakAllproc) {
        for (int i = 0; i < 6; ++i) w64(procAddr[i] + 0, 0x1234); // breaks *(prev)==cur backlink
    }

    gHeapAllocOff = 0x400000;
    uint64_t selfProc = procAddr[selfIndex];
    w32(selfProc + 0x60, (uint32_t)getpid());
    uint64_t lproc = allocObj(), extraProc = allocObj();
    w32(lproc + 0x60, 1);
    w32(extraProc + 0x60, 4242);

    uint64_t tableVA = simBase + 0x1908000ULL;
    uint64_t desc = (tableVA & ((1ULL << 42) - 1)) |
        (tableVA & 0x0f00000000000000ULL) | (61ULL << 48); // mask = 7
    w64(simBase + 0x1801000ULL, desc);
    add_pid_hash(tableVA, selfProc, (uint32_t)getpid());
    add_pid_hash(tableVA, lproc, 1);
    add_pid_hash(tableVA, extraProc, 4242);

    memcpy(simPtr(selfProc + 0x56d), "DynTest", 8);

    uint64_t selfTask = selfProc + gSelfTaskOffset;
    uint64_t th = selfProc + 0x4000ULL;
    w64(selfTask + 0x50, th);
    w64(th + t_tro - 8, selfTask + 0x50);
    uint64_t troAddr = selfProc + 0x6000ULL;
    w64(th + t_tro, troAddr);
    w64(troAddr + 0x0, th);
    w64(troAddr + 0x28, selfTask);
    w64(troAddr + 0x18, selfProc); // troProc = 0x18 (0x20 left 0)

    w32(th + stackCtid, 4242);

    Dl_info dinfo; void *sym = dlsym(RTLD_DEFAULT, "getpid");
    uint32_t liveSlide = 0;
    if (sym && dladdr(sym, &dinfo)) {
        for (uint32_t i = 0; i < _dyld_image_count(); ++i) {
            if (_dyld_get_image_header(i) == dinfo.dli_fbase) {
                liveSlide = (uint32_t)_dyld_get_image_vmaddr_slide(i); break;
            }
        }
    }
    w32(selfTask + 0x640, liveSlide);

    uint64_t u1 = selfProc + 0x8000ULL;
    w64(th + userStateOff, u1);
    w32(u1 + 0, 0x15);
    w64(u1 + 0x100, 0x16f123450ULL);
    if (dupUserState) {
        uint32_t otherOff = userStateOff == 0x110 ? 0x108 : 0x110;
        if (dupUserState == 2) {
            // Real iOS 27 kernels expose the same saved state at both fields.
            w64(th + otherOff, u1);
        } else {
            // Two different valid-looking states must remain ambiguous.
            uint64_t u2 = selfProc + 0x8100ULL;
            w64(th + otherOff, u2);
            w32(u2 + 0, 0x15);
            w64(u2 + 0x100, 0x16f123450ULL);
        }
    }

    uint64_t portAddr = selfProc + 0x8200ULL;
    w64(th + ctrlPortOff, portAddr);
    w32(portAddr + 0, 0x80000d); // io_bits IKOT_THREAD_CONTROL = decimal 13
    w64(portAddr + 0x50, th);

    uint64_t keyA = 0x1122334455667788ULL, keyB = 0x99aabbccddeeff00ULL;
    // M1/24A446 has a nonzero word before the ROP/JOP pair. The proof must
    // identify the pair itself, as jinsb inj_discover does, not a 0-key-key
    // triple.
    w64(th + ropOff - 8, 0x0102030405060708ULL);
    w64(th + ropOff, keyA);
    w64(th + ropOff + 8, keyB);
    w64(selfTask + 0x400, keyA);
    w64(selfTask + 0x408, keyB);

    uint64_t space = selfProc + 0x9000ULL;
    uint64_t ipcTable = simBase + 0x1a08000ULL;
    uint64_t portSelf = selfProc + 0x9100ULL;
    w64(selfTask + 0x310, space);
    w64(space + 0x48, ipcTable);
    uint64_t entry = ipcTable + ((uint64_t)(uint32_t)mach_task_self() >> 8) * 0x18ULL;
    w64(entry + 0, portSelf);
    w64(portSelf + 0x50, selfTask);

    // Four linked threads with blocked kernel-stack frame invariants at
    // gOffKstack. Real tasks can expose only one blocked frame, so the sparse
    // mode leaves only the last thread with a valid saved state.
    uint64_t ths[4] = {th, allocObj(), allocObj(), allocObj()};
    uint32_t chain = (uint32_t)(t_tro - 0x10);
    for (int i = 0; i < 4; ++i) {
        w64(ths[i] + chain, i < 3 ? ths[i+1] : 0);
        w64(ths[i] + chain + 8, i == 0 ? selfTask + 0x50 : ths[i-1]);
        uint64_t ks = allocObj();
        w64(ths[i] + gOffKstack, ks);
        if (gNoKstackFrames) continue;
        if (gSparseKstack && i != 3) continue;
        w64(ks + 0x50, ks - 0x100);
        w64(ks + 0x58, simBase + 0x1000 + (uint64_t)i * 0x10);
        w64(ks + 0x60, ks - 0x200);
    }
    if (gAmbigKstack) {
        // A second candidate offset also holds a valid-looking kstack frame on
        // every thread -> multi-candidate ambiguity must fail closed.
        for (int i = 0; i < 4; ++i) {
            uint64_t ks2 = allocObj();
            w64(ths[i] + 0x158, ks2);
            w64(ks2 + 0x50, ks2 - 0x100);
            w64(ks2 + 0x58, simBase + 0x2000 + (uint64_t)i * 0x10);
            w64(ks2 + 0x60, ks2 - 0x200);
        }
    }
    if (gWeakKstack) {
        // A neighbouring field looks like an fp/sp frame but its saved-state
        // LR is not a kernel text address. It must not win over kstackptr.
        for (int i = 0; i < 4; ++i) {
            uint64_t ks2 = allocObj();
            w64(ths[i] + 0x158, ks2);
            w64(ks2 + 0x50, ks2 - 0x100);
            w64(ks2 + 0x60, ks2 - 0x200);
        }
    }

    build_file_fixtures(selfProc, lproc, extraProc);
}

static int check(int cond, const char *what) {
    if (!cond) { printf("FAIL: %s\n", what); return 1; }
    return 0;
}

int main(int argc, char **argv) {
    if (argc < 2) return 2;
    const char *mode = argv[1];
    int failures = 0;

    const char *geometry = argc > 2 ? argv[2] : "";
    int is39 = strcmp(mode, "variant") == 0 ||
               strcmp(mode, "mirror_userstate39") == 0 ||
               strcmp(geometry, "39") == 0;
    int isM1 = strcmp(mode, "m1") == 0 ||
               strcmp(geometry, "m1") == 0;
    simBase = is39 ? 0xfffffff00700c000ULL : 0xfffffe000700c000ULL;
    int selfIndex = strcmp(mode, "firstnode") == 0 ? 0 : 2;
    uint64_t t_tro = is39 ? 0x410 : isM1 ? 0x408 : 0x420;
    uint32_t userStateOff = is39 ? 0x108 : 0x110;
    uint32_t ctrlPort = (t_tro == 0x408) ? 0x440 :
        (t_tro == 0x410 ? 0x448 : 0x458);
    uint32_t ropOff = (t_tro == 0x408) ? 0x1c0 :
        (t_tro == 0x410 ? 0x1c8 : 0x1d0);
    int dupU = strcmp(mode, "bad_userstate") == 0 ? 1 :
        (strstr(mode, "mirror_userstate") == mode ? 2 : 0);
    int badAP = strcmp(mode, "bad_allproc") == 0;
    if (dupU == 1 || badAP) {
        // Use default m5 fixture with the requested corruption.
        t_tro = 0x420; userStateOff = 0x110; ctrlPort = 0x458; ropOff = 0x1d0;
    }

    if (strcmp(mode, "listed") == 0 || strcmp(mode, "listed-force") == 0 ||
        strcmp(mode, "listed-noframes") == 0) {
        gMachine = "iPhone17,2";
        gBuild = "24B115";
        if (strcmp(mode, "listed-noframes") == 0) gNoKstackFrames = 1;
    }

    if (strcmp(mode, "file_alt") == 0) {
        gOffPfd = 0xd8; gOffFlag = 0x45c; gOffTextvp = 0x538; gOffLabel = 0x80;
        gOffKstack = 0x148; gOffOfiles = 0x30; gOffCdir = 0x40;
        gOffFpGlob = 0x18; gOffFgData = 0x30; gOffVName = 0xc0;
        gOffVData = 0xd8; gOffVParent = 0xb8;
    }
    if (strcmp(mode, "file_ambig") == 0) gAmbigFile = 1;
    if (strcmp(mode, "extra_refs") == 0) gPidListMode = 1;
    if (strcmp(mode, "bad_kstack") == 0) gAmbigKstack = 1;
    if (strcmp(mode, "sparse_kstack") == 0) gSparseKstack = 1;
    if (strcmp(mode, "weak_kstack") == 0) gWeakKstack = 1;
    if (strcmp(mode, "slide_page_edge") == 0) {
        // Put the task 0x700 bytes before a page boundary. The old 0x400-byte
        // scan at +0x480 crossed that boundary with the task pointer's MTE tag.
        gSelfTaskOffset = 0x3900;
        gForbidPageCross = 1;
        gKernelUsesMTE = true;
    }

    build_kernel(selfIndex, t_tro, userStateOff, ctrlPort, ropOff, badAP, dupU);
    if (strcmp(mode, "slide_618") == 0 || strcmp(mode, "slide_6a0") == 0 ||
        strcmp(mode, "slide_494") == 0) {
        // Move the live slide outside the old window or to a lower real value.
        uint64_t st = simHeapBase + (uint64_t)selfIndex * 0x10000ULL +
            gSelfTaskOffset;
        uint32_t v = 0; memcpy(&v, simPtr(st + 0x640), 4);
        w32(st + 0x640, 0);
        uint32_t dst = strcmp(mode, "slide_618") == 0 ? 0x618 :
            (strcmp(mode, "slide_6a0") == 0 ? 0x6a0 : 0x494);
        w32(st + dst, v);
    }

    if (strcmp(mode, "listed") == 0 || strcmp(mode, "listed-force") == 0 ||
        strcmp(mode, "listed-noframes") == 0) {
        failures += check(KRWDuoRemoteCallOffsetsForCurrentTarget() != NULL, "expected static row for iPhone17,2/24B115");
        BOOL forceExpected = strcmp(mode, "listed-force") == 0;
        failures += check(KRWDuoRemoteCallForceLiveOffsetsEnabled() == forceExpected, "force-live flag state");
        NSString *err2 = nil;
        failures += check(RCDemoResolveTarget(&err2), "listed RCDemoResolveTarget succeeds");
        const KRWDuoRemoteCallOffsets *ef = KRWDuoRemoteCallOffsetsEffective();
        failures += check(ef != NULL, "listed Effective non-NULL");
        if (strcmp(mode, "listed-noframes") == 0) {
            const RCDemoLayout *rl = RCDemoCurrentLayout();
            failures += check(rl && rl->thread_machine_kstackptr == 0x150,
                              "force-off uses vetted static kstackptr without live frames");
        }
        if (ef) {
            if (forceExpected) {
                failures += check(ef->thread_control_port == 0x458 && ef->thread_machine_user_state == 0x110,
                                  "force-live returns live-proven user_state/control_port");
                failures += check(ef->allproc == simBase + 0x1800000ULL - simSlide, "force-live unslid allproc");
            } else {
                failures += check(ef->allproc == KRWDuoRemoteCallOffsetsForCurrentTarget()->allproc,
                                  "normal listed Effective keeps static allproc base");
            }
        }
        NSString *rep = KRWDuoRemoteCallLiveOffsetReport();
        if (forceExpected) {
            failures += check([rep containsString:@"SUMMARY:"] &&
                              [rep containsString:@"platform_task_policy (info):"],
                              "force-live report has summary and policy note");
        } else {
            failures += check([rep containsString:@"static RemoteCall row is active"] &&
                              [rep containsString:@"Live shadow comparison skipped"],
                              "force-off report stays on the static row");
        }
        if (failures) { printf("%s: %d checks FAILED\n%s\n", mode, failures, rep.UTF8String); return 1; }
        printf("%s: listed live/force checks passed\n", mode);
        return failures ? 1 : 0;
    }

    failures += check(KRWDuoRemoteCallCurrentTarget() == KRWDuoRemoteCallTargetUnsupported, "expected Unsupported enum");
    failures += check(KRWDuoRemoteCallOffsetsForCurrentTarget() == NULL, "expected NULL static ForCurrentTarget");
    failures += check(KRWDuoRemoteCallOffsetsEffective() == NULL, "Effective before resolve must be NULL");

    NSString *err = nil;
    gResolveReads = 0;
    BOOL ok = RCDemoResolveTarget(&err);
    if (!ok) printf("resolve error: %s\n", err.UTF8String ?: "?");
    failures += check(gCrossPageReads == 0,
                      "task reads stay inside one MTE page");
    int badKstack = strcmp(mode, "bad_kstack") == 0;
    failures += check(ok != badKstack, badKstack ? "ambiguous kstack must fail resolve" : "RCDemoResolveTarget base layout should succeed");
    const KRWDuoRemoteCallOffsets *e = KRWDuoRemoteCallOffsetsEffective();
    if (dupU == 1 || badAP || badKstack) {
        failures += check(e == NULL, "corrupt supplemental/kstack input must not yield Effective offsets");
        failures += check(KRWDuoRemoteCallOffsetsEffective() == NULL, "still NULL");
    } else {
        if (e == NULL) {
            printf("FAIL: Expected non-NULL dynamic Effective offsets\n");
            failures++;
        } else {
            uint64_t allprocExpected = simBase + 0x1800000ULL;
            failures += check(e->allproc == allprocExpected - simSlide, "allproc unslid mismatch");
            failures += check(e->pid_hash_descriptor == (simBase + 0x1801000ULL) - simSlide, "pid_hash unslid mismatch");
            failures += check(e->thread_t_tro == t_tro, "thread_t_tro mismatch");
            failures += check(e->thread_task_threads == t_tro - 0x10, "thread_task_threads mismatch");
            failures += check(e->thread_machine_user_state == userStateOff, "user_state mismatch");
            failures += check(e->thread_control_port == ctrlPort, "control_port mismatch");
            failures += check(e->thread_rop_pid == ropOff, "rop_pid mismatch");
            failures += check(e->thread_jop_pid == ropOff + 8, "jop_pid mismatch");
            failures += check(e->thread_mach_exc_os_reason == (t_tro - 0x60), "mach_exc os_reason mismatch");
            failures += check(e->thread_mach_exc_code == (t_tro - 0x58), "mach_exc code mismatch");
            failures += check(e->task_shared_region_slide != 0, "task_shared_region_slide nonzero");
            if (strcmp(mode, "slide_618") == 0)
                failures += check(e->task_shared_region_slide == 0x618, "slide offset 0x618 resolved live");
            if (strcmp(mode, "slide_6a0") == 0)
                failures += check(e->task_shared_region_slide == 0x6a0, "slide offset 0x6a0 resolved live");
            if (strcmp(mode, "slide_494") == 0)
                failures += check(e->task_shared_region_slide == 0x494, "slide offset 0x494 resolved live");
            failures += check(e->proc_task == gSelfTaskOffset, "proc_task delta");
            failures += check(e->ipc_port_kobject == 0x50 && e->ipc_space_table == 0x48, "ipc constants");
            failures += check(KRWDuoRemoteCallOffsetsEffective() == e, "stable cached pointer");
            failures += check(e->thread_machine_kstackptr == gOffKstack, "live kstackptr proven");
            const RCDemoLayout *rl = RCDemoCurrentLayout();
            if (!rl || rl->fileOffsetsReady != 0u)
                printf("file proof report:\n%s\n", KRWDuoRemoteCallLiveOffsetReport().UTF8String);
            failures += check(rl != NULL && rl->fileOffsetsReady == 0u,
                              "candidate-pointer file proof stays disabled");
            // Structural/kstack resolve read budget.
            printf("%s: resolve kreadbuf calls = %ld\n", mode, gResolveReads);
            failures += check(gResolveReads <= 900, "resolve read budget (<= 900 kreadbuf calls)");
        }
    }

    if (failures) { printf("%s: %d checks FAILED\n", mode, failures); return 1; }
    printf("%s: all dynamic live-offset checks passed\n", mode);
    return 0;
}
'''


class DynamicTweaksTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory()
        tmp = pathlib.Path(cls.tmp.name)
        m = tmp / "h.m"
        m.write_text(HARNESS)
        cls.exe = tmp / "h"
        subprocess.run([
            "clang", "-fobjc-arc", "-w",
            "-I", str(KRW), "-I", str(KEX),
            str(m), "-framework", "Foundation", "-o", str(cls.exe),
        ], check=True)

    @classmethod
    def tearDownClass(cls):
        cls.tmp.cleanup()

    def run_scenario(self, name, extra_args=()):
        r = subprocess.run([str(self.exe), name, *extra_args], capture_output=True, text=True)
        self.assertEqual(r.returncode, 0, f"{name}: {r.stdout}\n{r.stderr}")

    def test_dynamic_live_offset_proofs(self):
        for name in ("m5", "m1", "variant", "firstnode", "bad_userstate",
                     "bad_allproc", "mirror_userstate", "mirror_userstate39",
                     "slide_618", "slide_6a0", "file_alt", "file_ambig",
                     "extra_refs", "slide_494", "slide_page_edge",
                     "bad_kstack"):
            self.run_scenario(name)

    def test_kstack_ptr_single_blocked_frame_and_lookalike(self):
        # Build 153c050 failed live resolution on iPhone18,2/24A446,
        # iPad13,17/24A446 and iPhone12,3/24B156 because the kstackptr proof
        # required three blocked frames. Real tasks can expose only one. Cover
        # the 42-bit, M1 and 39-bit layouts, plus a neighbouring frame-only
        # lookalike slot that must not win over the kernel-text-validated one.
        for geometry in ([], ["m1"], ["39"]):
            self.run_scenario("sparse_kstack", geometry)
            self.run_scenario("weak_kstack", geometry)

    def test_listed_and_force_live_offsets_and_report(self):
        self.run_scenario("listed")
        self.run_scenario("listed-noframes")
        # NSArgumentDomain argument: never touches on-disk preferences.
        self.run_scenario("listed-force", ["-CyanideTerminusForceDynamicOffsets", "YES"])

    def test_gates_and_wiring(self):
        backend = (KEX / "terminus_backend.m").read_text()
        duo = (KRW / "duo_milestone.m").read_text()
        self.assertIn("!TerminusDynamicTweaksPromotedFor(machine, build);", backend)
        self.assertIn("if (TerminusDynamicTweaksPromotedFor(machine, build))\n        return TerminusSupportSupported;", backend)
        self.assertIn("TerminusTryVerifyDynamicTweaksNow();", backend)
        self.assertNotIn("TerminusDynamicTweaksPromotedFor(m, TerminusSysctl(@\"kern.osversion\")) &&", backend)
        self.assertIn("terminus_backend_dynamic_tweaks_promoted();", duo)
        self.assertIn("dynamicStaticless && (!liveResolved || !KRWDuoRemoteCallOffsetsEffective())", duo)
        # Force-live UI, backend persistence, and A13 Legacy routing.
        si = (ROOT / "Cyanide/SystemInfoViewController.m").read_text()
        self.assertIn("terminus_backend_set_force_dynamic_offsets(true)", si)
        self.assertIn("terminus_backend_live_offset_report()", si)
        self.assertIn("void terminus_backend_set_force_dynamic_offsets(bool enabled)", backend)
        self.assertIn("RCDemoCurrentTarget() == RCDemoTargetLegacy", backend)
        self.assertIn("TerminusCaptureLiveOffsetReport();", backend)
        capture_start = backend.index("static void TerminusCaptureLiveOffsetReport")
        capture_end = backend.index("\n}\n", capture_start)
        capture = backend[capture_start:capture_end]
        self.assertIn("terminus_backend_force_dynamic_offsets()", capture)
        self.assertIn('@"CyanideTerminusForceDynamicOffsets"', backend)
        layout = (KRW / "rc_layout.m").read_text()
        self.assertNotIn("RCResolveFileOffsets", layout)
        self.assertIn("layout.fileOffsetsReady = 0;", layout)
        self.assertIn("KRWDuoRemoteCallOffsetsForCurrentTarget() == NULL ||", layout)
        self.assertIn("Live shadow comparison skipped", layout)
        offsets = (KEX / "offsets.m").read_text()
        self.assertIn("(KRWDuoRemoteCallOffsetsEffective() ?", offsets)

    def test_beta_force_proof_runs_before_springboard_gate(self):
        settings = (ROOT / "Cyanide/SettingsViewController.m").read_text()
        helper_start = settings.index(
            "static BOOL settings_beta_live_proof_pending(void)")
        helper_end = settings.index("\n}\n", helper_start)
        helper = settings[helper_start:helper_end]
        self.assertIn("terminus_backend_force_dynamic_offsets()", helper)
        self.assertIn("terminus_backend_is_ios_beta_build()", helper)
        self.assertIn("terminus_backend_file_tools_only()", helper)

        run_start = settings.index(
            "static void settings_run_actions_internal(")
        early_gate = settings.index(
            "if (needsSpringBoard && settings_springboard_session_blocked() &&",
            run_start)
        kernel_stage = settings.index(
            "if (needsKernelPrimitiveStage)", run_start)
        deferred_gate = settings.index(
            "// If the forced proof did not unlock this build", run_start)
        self.assertIn("!betaLiveProofPending", settings[early_gate:early_gate + 180])
        self.assertLess(early_gate, kernel_stage)
        self.assertLess(kernel_stage, deferred_gate)
        self.assertIn(
            "settings_springboard_session_blocked())",
            settings[deferred_gate:deferred_gate + 700])

    def test_failed_live_proof_demotes_saved_promotion(self):
        backend = (KEX / "terminus_backend.m").read_text()
        self.assertIn(
            "removeObjectForKey:TerminusDynamicVerifiedKey(machine, build)]",
            backend)
        start = backend.index("static void TerminusTryVerifyDynamicTweaksNow")
        end = backend.index(
            "NSString *terminus_backend_live_offset_report", start)
        body = backend[start:end]
        # Force-dynamic, A13 Legacy, and 42-bit Duo failure paths must all
        # revoke an earlier success for the same machine/build.
        self.assertGreaterEqual(
            body.count("TerminusDemoteDynamicTweaks(dynMachine, dynBuild);"),
            3,
            "every live-proof failure path must demote the stored promotion")


if __name__ == "__main__":
    unittest.main()
