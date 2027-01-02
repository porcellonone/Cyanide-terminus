// Part of Terminus, https://github.com/Revealer-team/Terminus
// Copyright (C) 2026 Terminus contributors. License: GPL-3.0.
// Modified for Cyanide since 2026-12-28. See PROVENANCE.txt and
// LICENSE-Terminus-GPL-3.0.txt in Cyanide/terminus.

#import "rc_layout.h"

#import "krw.h"
#import "krw_private.h"
#import "offsets_24a94425.h"

#import <dlfcn.h>
#import <fcntl.h>
#import <limits.h>
#import <mach-o/dyld.h>
#import <mach/mach.h>
#import <pthread.h>
#import <string.h>
#import <sys/stat.h>
#import <unistd.h>

extern int proc_listpids(uint32_t type, uint32_t typeInfo,
                         void *buffer, int bufferSize);
extern int proc_name(int pid, void *buffer, uint32_t bufferSize);
extern int proc_pidinfo(int pid, int flavor, uint64_t arg,
                        void *buffer, int buffersize);

enum {
    RCProcAllPIDs = 1,
    RCProcPIDOffset = 0x60,
    RCProcPIDHashLinkOffset = 0xa0,
    RCProcListNextOffset = 0,
    RCProcROOffset = 0x18,
    RCProcROTaskOffset = 0x8,
    RCTaskThreadsOffset = 0x50,
    RCTaskItkSpaceOffset = 0x310,
    RCThreadROOwnerOffset = 0,
    RCThreadROTaskOffset = 0x28,
    RCIPCSpaceTableOffset = 0x48,
    RCIPCEntryObjectOffset = 0,
    RCIPCEntrySize = 0x18,
    RCIPCPortKobjectOffset = 0x50,
};

static RCDemoLayout gLayout;
static BOOL gLayoutReady;
static pid_t gSpringBoardPID = -1;
static uint64_t gSpringBoardProc;

static BOOL RCFail(NSString **error, NSString *message)
{
    if (error) *error = message;
    return NO;
}

extern bool gKernelUsesMTE;
/* Cyanide's single hardware MTE flag (device_has_mte()). Using it instead of a
 * partial list of non-MTE target enums keeps every non-MTE 42-bit kernel (all
 * M1 iPads, not just Air 5) on canonical pointers in RCPointerForAccess while
 * true MTE devices keep their tags, and leaves this file machine-independent. */
static BOOL RCKernelUsesMTE(void)
{
    return gKernelUsesMTE;
}

static BOOL RCRead(uint64_t address, void *output, size_t size)
{
    return krw_kreadbuf(address, output, size) == KRWStatusOK;
}

static uint64_t RCCanonicalize(uint64_t raw, uint32_t bits)
{
    if (bits != 39 && bits != 42) return 0;
    uint64_t mask = (UINT64_C(1) << bits) - 1;
    uint64_t value = raw & mask;
    if (value & (UINT64_C(1) << (bits - 1))) value |= ~mask;
    return value;
}

static uint64_t RCPointerForAccess(uint64_t raw, uint32_t bits)
{
    uint64_t canonical = RCCanonicalize(raw, bits);
    const uint64_t tagMask = UINT64_C(0x0f00000000000000);
    return bits == 42 && RCKernelUsesMTE() ?
        (canonical & ~tagMask) | (raw & tagMask) : canonical;
}

static BOOL RCKernelPointer(uint64_t value, uint32_t bits)
{
    uint64_t canonical = RCCanonicalize(value, bits);
    if (bits == 39) {
        uint64_t top = canonical >> 32;
        return canonical != 0 && top >= UINT64_C(0xffffffc0) &&
            top <= UINT64_C(0xfffffff0);
    }
    uint64_t top = canonical >> 32;
    return canonical != 0 && top >= UINT64_C(0xfffffc00) &&
        top <= UINT64_C(0xfffffeff);
}

static BOOL RCReadPointer(uint64_t address, uint32_t bits, uint64_t *value)
{
    uint64_t raw = 0;
    if (!RCRead(address, &raw, sizeof(raw))) return NO;
    uint64_t resolved = RCPointerForAccess(raw, bits);
    if (!RCKernelPointer(resolved, bits)) return NO;
    *value = resolved;
    return YES;
}

static uint64_t RCDecodeSMRPointer(uint64_t raw, uint32_t bits)
{
    if (bits == 39) {
        uint64_t value = RCCanonicalize(raw, bits);
        const uint64_t smrBit = UINT64_C(2) << 37;
        const uint64_t compact = UINT64_C(0xffffffffffffc000) & ~smrBit;
        const uint64_t pointer = UINT64_C(0xffffffffffffffe0) & ~smrBit;
        if ((value & smrBit) == 0) {
            if (value) value = (value & compact) | smrBit;
        } else {
            value = (value & pointer) | smrBit;
        }
        return RCCanonicalize(value, bits);
    }

    const uint64_t mask = (UINT64_C(1) << 42) - 1;
    const uint64_t sign = UINT64_C(1) << 41;
    uint64_t value = raw & mask;
    if ((value & sign) == 0) {
        if (!value) return 0;
        value = (value & ~UINT64_C(0x3fff) & ~sign) | sign;
    } else {
        value &= ~UINT64_C(0x1f);
    }
    uint64_t canonical = RCCanonicalize(value, bits);
    const uint64_t tagMask = UINT64_C(0x0f00000000000000);
    return RCKernelUsesMTE() ?
        (canonical & ~tagMask) | (raw & tagMask) : canonical;
}

static uint32_t RCPIDHash(uint32_t pid)
{
    pid ^= pid >> 16;
    pid *= UINT32_C(0x7feb352d);
    pid ^= pid >> 15;
    pid *= UINT32_C(0x846ca68b);
    pid ^= pid >> 16;
    return pid;
}

static BOOL RCResolveProc(const RCDemoLayout *layout, pid_t wanted,
                          uint64_t *proc, NSString **error)
{
    uint64_t descriptor = 0;
    if (!RCRead(layout->pid_hash_descriptor, &descriptor,
                sizeof(descriptor))) {
        return RCFail(error, @"could not read the PID-hash descriptor");
    }
    unsigned shift = (unsigned)((descriptor >> 48) & 0x3f);
    if (shift < 32 || shift > 63) {
        return RCFail(error, @"PID-hash descriptor has an invalid shift");
    }
    uint64_t mask = UINT64_MAX >> shift;
    if (mask < 7 || mask > UINT32_MAX || (mask & (mask + 1)) != 0) {
        return RCFail(error, @"PID-hash descriptor has an invalid mask");
    }
    // The descriptor stores its bucket-mask shift in bits 55:48. Its low
    // virtual-address bits identify the table, and a 42-bit kernel keeps the
    // table's four-bit MTE allocation tag in bits 59:56. Preserve that tag
    // when the socket primitive later asks the kernel to read the bucket.
    uint64_t table = RCPointerForAccess(
        descriptor, layout->kernel_va_bits);
    uint64_t index = RCPIDHash((uint32_t)wanted) & (uint32_t)mask;
    if (!RCKernelPointer(table, layout->kernel_va_bits) || index > mask) {
        return RCFail(error, @"PID-hash table address is invalid");
    }

    uint64_t rawLink = 0;
    if (!RCRead(table + index * sizeof(uint64_t), &rawLink,
                sizeof(rawLink))) {
        return RCFail(error, @"could not read the PID-hash bucket");
    }
    for (unsigned chain = 0; chain < 24 && rawLink; ++chain) {
        uint64_t link = RCPointerForAccess(
            rawLink, layout->kernel_va_bits);
        if (!RCKernelPointer(link, layout->kernel_va_bits) ||
            link < layout->proc_pid_hash_link) break;
        uint64_t candidate = link - layout->proc_pid_hash_link;
        uint32_t pid = UINT32_MAX;
        if (!RCRead(candidate + layout->proc_pid, &pid, sizeof(pid))) {
            return RCFail(error, @"could not validate a PID-hash entry");
        }
        if (pid == (uint32_t)wanted) {
            *proc = candidate;
            return YES;
        }
        if (!RCRead(link, &rawLink, sizeof(rawLink))) {
            return RCFail(error, @"could not follow the PID-hash chain");
        }
    }
    return RCFail(error, [NSString stringWithFormat:
        @"PID %d is absent from its kernel hash bucket", wanted]);
}

// Decode a pointer from an already-read kernel object snapshot using the
// exact same canonicalization and range check as RCReadPointer. Offsets that
// would cross the snapshot boundary fall back to a direct kernel read.
static BOOL RCSnapPointer(const uint8_t *buf, size_t size, uint32_t fieldOff,
                          uint32_t bits, uint64_t *value)
{
    if (fieldOff + sizeof(uint64_t) <= size) {
        uint64_t raw = 0;
        memcpy(&raw, buf + fieldOff, sizeof(raw));
        uint64_t resolved = RCPointerForAccess(raw, bits);
        if (!RCKernelPointer(resolved, bits)) return NO;
        *value = resolved;
        return YES;
    }
    return NO;
}

// kstackptr lives in machine_thread near upcb/contextData and holds the thread's
// blocked kernel stack saved-state frame. Every blocked thread satisfies the
// same frame relationship Cyanide already relies on in RCDuoA13TROSlot:
// fp at kstack + (spOffset - 0x10) and saved sp at kstack + spOffset, with
// sp < fp < kstack and all three inside the thread's kernel stack window.
// A real kernel saved state also has an LR in the loaded kernel image; that
// separates the kstackptr field from neighbouring machine_thread fields that
// merely happen to contain a plausible fp/sp pair. Real tasks may expose only
// one or two blocked kernel frames, so one confirmation is enough. Choose the
// unique candidate with the most confirmations and fail closed on a tie.
//
// The live scan is inherently sampling: Cyanide's own threads can all be in
// user mode at that instant, leaving no blocked saved state to confirm. For a
// listed build without Force Dynamic Offsets, use the vetted table location
// directly, exactly as Beta 11 did. Force Dynamic Offsets and unlisted builds
// still require the live proof.
static BOOL RCResolveKstackPtrOffset(RCDemoLayout *layout, uint64_t firstThread,
                                     const uint8_t *firstBuf, size_t firstSize)
{
    enum { RCKStackMin = 0x120, RCKStackMax = 0x178,
           RCKStackSlots = (RCKStackMax - RCKStackMin) / 8 + 1 };
    uint32_t counts[RCKStackSlots] = {0};
    uint32_t textCounts[RCKStackSlots] = {0};
    uint64_t visited[32] = {0};
    size_t visitedCount = 0;
    uint64_t cur = firstThread;
    const uint32_t bits = layout->kernel_va_bits;
    const uint32_t chain = layout->thread_task_threads;
    const uint32_t spOff = layout->arm_kernel_saved_state_sp;
    const KRWInfo info = krw_info();
    const uint64_t kernelTextLo = info.kernelBase;
    const uint64_t kernelTextHi = kernelTextLo + 0x08000000ULL;
    const BOOL haveKernelText = kernelTextLo != 0 &&
        kernelTextHi > kernelTextLo;
    if (!spOff || spOff < 0x10 || !chain) return NO;

    const KRWDuoRemoteCallOffsets *staticRow =
        KRWDuoRemoteCallOffsetsForCurrentTarget();
    const uint32_t staticKstack = staticRow ?
        staticRow->thread_machine_kstackptr : 0;
    if (staticKstack >= RCKStackMin && staticKstack <= RCKStackMax &&
        ((staticKstack - RCKStackMin) % 8) == 0 &&
        !KRWDuoRemoteCallForceLiveOffsetsEnabled()) {
        layout->thread_machine_kstackptr = staticKstack;
        return YES;
    }

    while (cur && visitedCount < 32) {
        BOOL seen = NO;
        for (size_t k = 0; k < visitedCount; ++k)
            if (visited[k] == cur) { seen = YES; break; }
        if (seen) break;
        visited[visitedCount++] = cur;

        uint8_t tw[0x80];
        if (visitedCount == 1 && firstBuf && firstSize >= 0x180) {
            memcpy(tw, firstBuf + 0x100, sizeof(tw));
        } else if (!RCRead(cur + 0x100, tw, sizeof(tw))) {
            break;
        }
        for (uint32_t s = 0; s < RCKStackSlots; ++s) {
            uint32_t off = RCKStackMin + s * 8;
            uint64_t raw = 0;
            memcpy(&raw, tw + (off - 0x100), sizeof(raw));
            uint64_t kstack = RCPointerForAccess(raw, bits);
            if (!RCKernelPointer(kstack, bits) || (kstack & 7)) continue;
            uint8_t frames[0x20] = {0};
            if (!RCRead(kstack + (spOff - 0x10), frames, sizeof(frames)))
                continue;
            uint64_t fpRaw = 0, spRaw = 0;
            memcpy(&fpRaw, frames, sizeof(fpRaw));
            memcpy(&spRaw, frames + 0x10, sizeof(spRaw));
            uint64_t lrRaw = 0;
            memcpy(&lrRaw, frames + 8, sizeof(lrRaw));
            uint64_t fp = RCPointerForAccess(fpRaw, bits);
            uint64_t sp = RCPointerForAccess(spRaw, bits);
            uint64_t lr = RCCanonicalize(lrRaw, bits);
            if (RCKernelPointer(fp, bits) && RCKernelPointer(sp, bits) &&
                sp < fp && fp < kstack && (kstack - sp) <= 0x10000) {
                counts[s]++;
                if (haveKernelText && RCKernelPointer(lr, bits) &&
                    lr >= kernelTextLo && lr < kernelTextHi &&
                    (lr & 3) == 0) {
                    textCounts[s]++;
                }
            }
        }

        // task_threads is a LIST_ENTRY chain: le_next holds the next thread_t
        // base pointer (or NULL / queue head at the end), never a link address.
        uint64_t nextThread = 0;
        if (!RCReadPointer(cur + chain, bits, &nextThread) ||
            nextThread == layout->self_task + layout->task_threads ||
            nextThread == firstThread) break;
        if (!RCKernelPointer(nextThread, bits) || (nextThread & 7)) break;
        cur = nextThread;
    }

    uint32_t bestSlot = UINT32_MAX, bestCount = 0;
    BOOL useText = NO;
    for (uint32_t s = 0; s < RCKStackSlots; ++s) {
        if (textCounts[s] > bestCount) {
            bestSlot = s;
            bestCount = textCounts[s];
            useText = YES;
        }
    }
    if (bestSlot == UINT32_MAX) {
        for (uint32_t s = 0; s < RCKStackSlots; ++s) {
            if (counts[s] > bestCount) {
                bestSlot = s;
                bestCount = counts[s];
            }
        }
    }
    if (bestSlot == UINT32_MAX || bestCount == 0) return NO;
    // Prefer the kernel-text-validated score when any saved state provided
    // one; otherwise fall back to frame-only counts. Either way the winner
    // must be strictly unique. A one-off lookalike slot with fewer
    // confirmations is ignored, while a tied competing slot still fails.
    for (uint32_t s = 0; s < RCKStackSlots; ++s) {
        if (s == bestSlot) continue;
        const uint32_t other = useText ? textCounts[s] : counts[s];
        if (other == bestCount) return NO;
    }
    layout->thread_machine_kstackptr = RCKStackMin + bestSlot * 8;
    return YES;
}

static BOOL RCResolveTaskAndThread(RCDemoLayout *layout, NSString **error)
{
    uint64_t procRO = 0;
    uint64_t task = 0;
    uint64_t thread = 0;
    uint64_t selectedThread = 0;
    uint64_t selectedTRO = 0;
    uint64_t selectedOwner = 0;
    uint64_t selectedOwnerTask = 0;
    uint32_t selectedThreadTRO = 0;
    uint32_t selectedThreadROProc = 0;
    size_t matches = 0;

    // These proc, task, and thread_ro fields are common to every supported
    // XNU family. Follow only those owned objects. Snapshot the thread (0x600
    // bytes, already read whole by the PAC proof) and each candidate thread_ro
    // (0x30 bytes, covering owner/troProc/ownerTask) in single reads instead
    // of a dozen separate locked carrier exchanges per candidate.
    uint8_t threadBuf[0x600];
    if (!RCReadPointer(layout->self_proc + RCProcROOffset,
                       layout->kernel_va_bits, &procRO) ||
        !RCReadPointer(procRO + RCProcROTaskOffset,
                       layout->kernel_va_bits, &task) ||
        !RCReadPointer(task + RCTaskThreadsOffset,
                       layout->kernel_va_bits, &thread) ||
        !RCRead(thread, threadBuf, sizeof(threadBuf))) {
        return RCFail(error, @"live proc/task/thread anchors did not resolve");
    }
    for (uint32_t threadTRO = 0x3d0; threadTRO <= 0x448;
         threadTRO += 8) {
        uint32_t chain = threadTRO - 0x10;
        uint64_t predecessor = 0;
        if (!RCSnapPointer(threadBuf, sizeof(threadBuf), chain + 8,
                           layout->kernel_va_bits, &predecessor) ||
            predecessor != task + RCTaskThreadsOffset) continue;
        uint64_t tro = 0;
        uint64_t owner = 0;
        uint64_t ownerTask = 0;
        uint8_t troBuf[0x30];
        if (!RCSnapPointer(threadBuf, sizeof(threadBuf), threadTRO,
                           layout->kernel_va_bits, &tro) ||
            !RCRead(tro, troBuf, sizeof(troBuf)) ||
            !RCSnapPointer(troBuf, sizeof(troBuf), RCThreadROOwnerOffset,
                           layout->kernel_va_bits, &owner) ||
            !RCSnapPointer(troBuf, sizeof(troBuf), RCThreadROTaskOffset,
                           layout->kernel_va_bits, &ownerTask) ||
            owner != thread || ownerTask != task) continue;
        for (uint32_t troProc = 0x18; troProc <= 0x20; troProc += 8) {
            uint64_t ownerProc = 0;
            if (!RCSnapPointer(troBuf, sizeof(troBuf), troProc,
                               layout->kernel_va_bits, &ownerProc) ||
                ownerProc != layout->self_proc) continue;
            ++matches;
            selectedThread = thread;
            selectedTRO = tro;
            selectedOwner = owner;
            selectedOwnerTask = ownerTask;
            selectedThreadTRO = threadTRO;
            selectedThreadROProc = troProc;
        }
    }
    if (matches != 1) {
        return RCFail(error, [NSString stringWithFormat:
            @"live proc/task/thread layout is ambiguous (%zu matches)",
            matches]);
    }

    uint32_t threadChain = selectedThreadTRO - 0x10;
    uint32_t ctid = 0;
    BOOL ctidRead = NO;
    if (layout->thread_ctid + sizeof(ctid) <= sizeof(threadBuf)) {
        memcpy(&ctid, threadBuf + layout->thread_ctid, sizeof(ctid));
        ctidRead = YES;
    } else {
        ctidRead = RCRead(selectedThread + layout->thread_ctid,
                          &ctid, sizeof(ctid));
    }
    if (!ctidRead || ctid == 0 ||
        selectedOwner != selectedThread || selectedOwnerTask != task) {
        return RCFail(error, @"live thread relationship validation failed");
    }

    layout->self_task = task;
    layout->proc_ro = RCProcROOffset;
    layout->proc_ro_task = RCProcROTaskOffset;
    layout->task_threads = RCTaskThreadsOffset;
    layout->thread_task_threads = threadChain;
    layout->thread_t_tro = selectedThreadTRO;
    layout->thread_ro_owner = RCThreadROOwnerOffset;
    layout->thread_ro_proc = selectedThreadROProc;
    layout->thread_ro_task = RCThreadROTaskOffset;
    layout->thread_ro_exc_actions = RCThreadROTaskOffset + 8;

    layout->thread_mach_exc_os_reason = threadChain - 0x50;
    layout->thread_mach_exc_type = layout->thread_mach_exc_os_reason + 4;
    layout->thread_mach_exc_code = layout->thread_mach_exc_os_reason + 8;
    layout->thread_mach_exc_subcode =
        layout->thread_mach_exc_os_reason + 0x10;
    layout->thread_options = 0xc8;
    layout->thread_machine_flags = 0x100;
    layout->arm_kernel_saved_state_sp = 0x60;
    layout->thread_machine_kstackptr = 0;
    if (!RCResolveKstackPtrOffset(layout, thread, threadBuf,
                                  sizeof(threadBuf))) {
        return RCFail(error,
            @"live thread kstackptr frame proof was not unique");
    }
    layout->thread_rop_pid = layout->kernel_va_bits == 42 ? 0x1d0 : 0;
    layout->thread_jop_pid = layout->thread_rop_pid ?
        layout->thread_rop_pid + 8 : 0;
    layout->target = layout->kernel_va_bits == 42 ?
        RCDemoTargetDuo : RCDemoTargetLegacy;
    return YES;
}

static BOOL RCResolveIPC(RCDemoLayout *layout, NSString **error)
{
    mach_port_t taskPort = mach_task_self();
    uint64_t space = 0;
    uint64_t rawTable = 0;
    uint64_t port = 0;
    uint64_t object = 0;
    if (!RCReadPointer(layout->self_task + RCTaskItkSpaceOffset,
                       layout->kernel_va_bits, &space) ||
        !RCRead(space + RCIPCSpaceTableOffset, &rawTable,
                sizeof(rawTable))) {
        return RCFail(error, @"live task IPC anchors did not resolve");
    }
    uint64_t table = RCDecodeSMRPointer(rawTable, layout->kernel_va_bits);
    uint64_t entry = table +
        ((uint64_t)(uint32_t)taskPort >> 8) * RCIPCEntrySize;
    if (!RCKernelPointer(table, layout->kernel_va_bits) ||
        !RCReadPointer(entry + RCIPCEntryObjectOffset,
                       layout->kernel_va_bits, &port) ||
        !RCReadPointer(port + RCIPCPortKobjectOffset,
                       layout->kernel_va_bits, &object) ||
        object != layout->self_task) {
        return RCFail(error, @"live task port did not point back to its task");
    }
    layout->task_itk_space = RCTaskItkSpaceOffset;
    layout->ipc_space_table = RCIPCSpaceTableOffset;
    layout->ipc_entry_size = RCIPCEntrySize;
    layout->ipc_entry_object = RCIPCEntryObjectOffset;
    layout->ipc_port_kobject = RCIPCPortKobjectOffset;
    return YES;
}

// The former candidate-pointer file/vnode/sandbox proof lived here. It
// dereferenced every candidate pointer it found, so one stale offset produced a
// fatal kernel tag-check or data abort before the read could fail gracefully.
// RCDemoResolveTarget now leaves fileOffsetsReady clear and offsets.m keeps the
// vetted iOS 27 defaults. Any replacement proof must only inspect offsets or
// objects already proven by the structural resolver, never probe candidates.

static BOOL RCDyldSharedCacheSlide(uint32_t *slide)
{
    Dl_info info = {0};
    void *symbol = dlsym(RTLD_DEFAULT, "getpid");
    if (!symbol || dladdr(symbol, &info) == 0 || !info.dli_fbase) return NO;
    for (uint32_t index = 0; index < _dyld_image_count(); ++index) {
        if (_dyld_get_image_header(index) != info.dli_fbase) continue;
        intptr_t value = _dyld_get_image_vmaddr_slide(index);
        if (value < 0 || (uint64_t)value > UINT32_MAX) return NO;
        *slide = (uint32_t)value;
        return YES;
    }
    return NO;
}

static BOOL RCResolveSharedCacheSlide(RCDemoLayout *layout, NSString **error)
{
    uint32_t liveSlide = 0;
    if (!RCDyldSharedCacheSlide(&liveSlide) || liveSlide == 0) {
        return RCFail(error, @"could not read the live shared-cache slide");
    }
    // The task pointer carries the MTE tag of its allocation. A read that
    // crosses into the next page uses the old tag and the kernel panics with
    // a tag-check fault before RCRead can return an error. Never request bytes
    // beyond the page containing self_task.
    const size_t pageSize = (size_t)getpagesize();
    const size_t pageRemaining = pageSize -
        ((size_t)layout->self_task & (pageSize - 1));
    enum { RCSlideScanStart = 0x480, RCSlideScanEnd = 0x880 };
    uint32_t scanEnd = RCSlideScanEnd;
    if (RCKernelUsesMTE() && (uint64_t)scanEnd + sizeof(uint32_t) > pageRemaining) {
        if (pageRemaining < sizeof(uint32_t)) {
            return RCFail(error, @"live task slide field is not in the task page");
        }
        scanEnd = (uint32_t)pageRemaining - (uint32_t)sizeof(uint32_t);
        if (scanEnd < RCSlideScanStart) {
            return RCFail(error, @"live task slide page has no scannable window");
        }
    }
    const KRWDuoRemoteCallOffsets *staticRow =
        KRWDuoRemoteCallOffsetsForCurrentTarget();
    const uint32_t staticSlide = staticRow ?
        staticRow->task_shared_region_slide : 0;
    const BOOL forceLive = KRWDuoRemoteCallForceLiveOffsetsEnabled();
    // A listed build already records where this build keeps the field. With
    // Force Dynamic Offsets off, use that vetted location directly. This is
    // the Beta 11 behavior and avoids both a wide scan and an MTE-crossing
    // read. On a listed build in force-live mode, confirm the same location
    // against the live slide when it is safely inside the task page, then
    // fall back to the bounded scan if the table location is stale.
    if (staticSlide && layout->target == RCDemoTargetDuo && !forceLive) {
        layout->task_shared_region_slide = staticSlide;
        return YES;
    }
    if (staticSlide && layout->target == RCDemoTargetDuo &&
        (uint64_t)staticSlide + sizeof(uint32_t) <= pageRemaining) {
        uint32_t value = 0;
        if (RCRead(layout->self_task + staticSlide, &value, sizeof(value)) &&
            value == liveSlide) {
            layout->task_shared_region_slide = staticSlide;
            return YES;
        }
    }
    size_t matches = 0;
    uint32_t selected = 0;
    // On static-less targets (or a stale listed hint) scan only the part of
    // 0x480..0x880 that lies in self_task's page. The field can sit outside
    // the old 0x620..0x660 window (real rows span 0x494..0x840), and some of
    // those offsets are beyond the first page on MTE kernels. Those targets
    // must fail closed rather than issue a tag-checking read into another page.
    // The whole block is now page-bounded, so one read is safe.
    uint8_t slideWindow[RCSlideScanEnd - RCSlideScanStart + sizeof(uint32_t)] = {0};
    const size_t windowSize = (size_t)scanEnd - RCSlideScanStart +
        sizeof(uint32_t);
    if (RCRead(layout->self_task + RCSlideScanStart, slideWindow,
               windowSize)) {
        for (uint32_t offset = RCSlideScanStart; offset <= RCSlideScanEnd;
             offset += 4) {
            if (offset > scanEnd) break;
            uint32_t value = 0;
            memcpy(&value, slideWindow + (offset - RCSlideScanStart),
                   sizeof(value));
            if (value == liveSlide) {
                ++matches;
                selected = offset;
            }
        }
    } else {
        for (uint32_t offset = RCSlideScanStart; offset <= RCSlideScanEnd;
             offset += 4) {
            if (offset > scanEnd) break;
            uint32_t value = 0;
            if (RCRead(layout->self_task + offset, &value, sizeof(value)) &&
                value == liveSlide) {
                ++matches;
                selected = offset;
            }
        }
    }
    if (matches != 1) {
        return RCFail(error, [NSString stringWithFormat:
            @"live task shared-cache slide is ambiguous (%zu matches)",
            matches]);
    }
    layout->task_shared_region_slide = selected;
    return YES;
}

static BOOL RCResolveProcNames(RCDemoLayout *layout, NSString **error)
{
    char selfName[64] = {0};
    if (proc_name(getpid(), selfName, sizeof(selfName)) <= 0) {
        return RCFail(error, @"could not read this process name");
    }
    size_t nameSize = strnlen(selfName, sizeof(selfName)) + 1;
    if (nameSize < 2 || nameSize > sizeof(selfName)) {
        return RCFail(error, @"this process name is invalid");
    }

    enum { RCProcNameSearchStart = 0x500, RCProcNameSearchSize = 0x100 };
    uint8_t bytes[RCProcNameSearchSize] = {0};
    if (!RCRead(layout->self_proc + RCProcNameSearchStart,
                bytes, sizeof(bytes))) {
        return RCFail(error, @"could not inspect this process name fields");
    }
    for (uint32_t offset = 0;
         offset + nameSize <= sizeof(bytes) &&
         layout->proc_name_count < 4; ++offset) {
        if (memcmp(bytes + offset, selfName, nameSize) != 0) continue;
        layout->proc_name[layout->proc_name_count++] =
            RCProcNameSearchStart + offset;
    }
    if (layout->proc_name_count == 0) {
        return RCFail(error, @"live proc name fields were not found");
    }
    layout->proc_list_next = RCProcListNextOffset;
    return YES;
}

// --- Supplemental live proofs for targets without a static offsets table ---
// Used only when KRWDuoRemoteCallOffsetsForCurrentTarget() is NULL. Every
// field is derived from live kernel reads with a unique-match structural
// proof and fails closed (leaves the target in file-tools-only mode) on any
// ambiguity. Nothing here writes kernel memory.
typedef struct {
    uint64_t allprocRuntime;  // verified runtime address of the allproc list head
    uint32_t userState;       // thread_machine_user_state
    uint32_t controlPort;     // thread_control_port
    uint32_t ropPid;          // thread_rop_pid
    uint32_t jopPid;          // thread_jop_pid
} RCDynamicSupplemental;

static RCDynamicSupplemental gDynamicSupp;
static BOOL gDynamicSuppReady;
static BOOL gDynamicEffectiveBuilt;
static KRWDuoRemoteCallOffsets gDynamicEffective;

static BOOL RCDynReadCanonicalWord(uint64_t address, uint32_t bits,
                                  uint64_t *value)
{
    uint64_t raw = 0;
    if (!RCRead(address, &raw, sizeof(raw))) return NO;
    *value = RCPointerForAccess(raw, bits);
    return YES;
}

// Walk p_list.le_prev (+0x8) from self_proc towards the head. For a non-first
// node le_prev is &prevProc->le_next (prevProc + 0 here), whose first word
// points back at cur. For the first node le_prev points at &allproc.lh_first
// inside the static kernel image: its first word is the first proc and that
// proc's le_prev points back at the list head.
static BOOL RCDynFindAllproc(const RCDemoLayout *layout, uint64_t kernelBase,
                             uint64_t *outAllproc)
{
    const uint32_t bits = layout->kernel_va_bits;
    const uint64_t windowLo = kernelBase - 0x4000000ULL;
    const uint64_t windowHi = kernelBase + 0x10000000ULL;
    uint64_t cur = layout->self_proc;
    if (!cur) return NO;
    for (unsigned step = 0; step < 4096 && cur; ++step) {
        uint64_t prev = 0;
        if (!RCDynReadCanonicalWord(cur + 8, bits, &prev)) return NO;
        if (RCKernelPointer(prev, bits) && prev >= windowLo && prev < windowHi) {
            uint64_t first = 0, firstPrev = 0;
            if (RCDynReadCanonicalWord(prev, bits, &first) &&
                RCKernelPointer(first, bits) &&
                RCDynReadCanonicalWord(first + 8, bits, &firstPrev) &&
                firstPrev == prev) {
                *outAllproc = prev;
                return YES;
            }
            return NO;
        }
        if (!RCKernelPointer(prev, bits)) return NO;
        uint64_t nextBack = 0;
        if (!RCDynReadCanonicalWord(prev, bits, &nextBack) || nextBack != cur)
            return NO;
        cur = prev;
    }
    return NO;
}

// thread_machine_user_state is 0x108 or 0x110 across every iOS 27 table. It
// points at an arm_saved_state whose flavor is 0x15 (checked by Duo itself)
// and whose saved stack pointer is 16-byte-aligned userspace. Current kernels
// can publish the same state pointer at both offsets; that mirror is not an
// ambiguity. Choose the field defined for the VA width (39-bit A13 uses
// 0x108, 42-bit targets use 0x110). Two different valid states still fail.
static BOOL RCDynFindUserStateOffset(uint32_t bits, uint64_t thread,
                                     uint32_t *outOffset)
{
    const uint32_t candidates[2] = {0x108, 0x110};
    uint32_t validOffsets[2] = {0};
    uint64_t validStates[2] = {0};
    uint32_t count = 0;
    for (unsigned i = 0; i < 2; ++i) {
        uint64_t u = 0;
        if (!RCDynReadCanonicalWord(thread + candidates[i], bits, &u) ||
            !RCKernelPointer(u, bits)) continue;
        uint8_t savedHead[0x108] = {0};
        uint32_t flavor = 0;
        uint64_t sp = 0;
        if (!RCRead(u, savedHead, sizeof(savedHead))) continue;
        memcpy(&flavor, savedHead, sizeof(flavor));
        memcpy(&sp, savedHead + 0x100, sizeof(sp));
        if (flavor == 0x15 && (sp & 0xf) == 0 && sp >= 0x10000ULL &&
            sp < 0x0000001000000000ULL) {
            validOffsets[count] = candidates[i];
            validStates[count] = u;
            ++count;
        }
    }
    if (count == 1) {
        *outOffset = validOffsets[0];
        return YES;
    }
    if (count == 2 && validStates[0] == validStates[1] &&
        (bits == 39 || bits == 42)) {
        *outOffset = bits == 39 ? 0x108 : 0x110;
        return YES;
    }
    return NO;
}

// thread_control_port holds the thread's control ipc_port: io_bits type 13
// (IKOT_THREAD_CONTROL, same check as Duo) and ip_kobject pointing back at
// this thread. Scan the narrow neighbourhood of the list link and require 1.
static BOOL RCDynFindControlPortOffset(uint32_t bits, uint64_t thread,
                                       uint32_t kobjectOffset,
                                       uint32_t *outOffset)
{
    uint32_t found = 0, count = 0;
    for (uint32_t off = 0x420; off <= 0x470; off += 8) {
        uint64_t port = 0, kobject = 0;
        uint32_t portBits = 0;
        if (!RCDynReadCanonicalWord(thread + off, bits, &port) ||
            !RCKernelPointer(port, bits)) continue;
        if (!RCRead(port, &portBits, sizeof(portBits)) ||
            !RCDynReadCanonicalWord(port + kobjectOffset, bits, &kobject))
            continue;
        if ((portBits & 0xffu) == 13u && kobject == thread) {
            found = off;
            ++count;
        }
    }
    if (count != 1) return NO;
    *outOffset = found;
    return YES;
}

// Per-thread PAC keys are an adjacent nonzero ROP/JOP pair in struct thread
// that also appears in struct task (jinsb inj_discover). The word before the
// pair is not always zero (M1/24A446), so it must not be part of the test.
// Random keys make a second match essentially impossible; require one hit.
static BOOL RCDynFindPACKeyOffsets(uint64_t task, uint64_t thread,
                                   uint32_t *outRop, uint32_t *outJop)
{
    uint8_t tb[0x600], kb[0x680];
    if (!RCRead(thread, tb, sizeof(tb)) || !RCRead(task, kb, sizeof(kb)))
        return NO;
    uint32_t found = 0, count = 0;
    for (uint32_t o = 0x100; o <= 0x300; o += 8) {
        uint64_t pair[2] = {0, 0};
        memcpy(pair, tb + o - 8, sizeof(pair));
        if (!pair[0] || !pair[1] || pair[0] == pair[1]) continue;
        BOOL hit = NO;
        for (size_t k = 0; k + 16 <= sizeof(kb); k += 8) {
            if (memcmp(kb + k, pair, 16) == 0) { hit = YES; break; }
        }
        if (hit) { found = o; ++count; }
    }
    if (count != 1) return NO;
    *outJop = found;
    *outRop = found - 8;
    return YES;
}

BOOL KRWDuoRemoteCallForceLiveOffsetsEnabled(void)
{
    return [[NSUserDefaults standardUserDefaults]
        boolForKey:@"CyanideTerminusForceDynamicOffsets"];
}

static void RCComputeDynamicSupplemental(const RCDemoLayout *layout)
{
    gDynamicSupp = (RCDynamicSupplemental){0};
    gDynamicSuppReady = NO;
    if (!layout || !layout->self_proc || !layout->self_task) return;
    KRWInfo info = krw_info();
    RCDynamicSupplemental s = {0};
    uint64_t firstThread = 0;
    if (!RCDynReadCanonicalWord(layout->self_task + RCTaskThreadsOffset,
                                layout->kernel_va_bits, &firstThread) ||
        !RCKernelPointer(firstThread, layout->kernel_va_bits)) return;
    if (!RCDynFindAllproc(layout, info.kernelBase, &s.allprocRuntime) ||
        !RCDynFindUserStateOffset(layout->kernel_va_bits, firstThread,
                                  &s.userState)) return;
    if (layout->kernel_va_bits == 39) {
        // 39-bit Legacy (A13): A13 Legacy RemoteCall reads RC_LAYOUT directly
        // and does not need thread_control_port or PAC keys, so fill them
        // opportunistically when unique but never fail 39-bit on them.
        if (layout->ipc_port_kobject != 0)
            (void)RCDynFindControlPortOffset(layout->kernel_va_bits,
                firstThread, layout->ipc_port_kobject, &s.controlPort);
        (void)RCDynFindPACKeyOffsets(layout->self_task, firstThread,
                                     &s.ropPid, &s.jopPid);
        gDynamicSupp = s;
        gDynamicSuppReady = YES;
        return;
    }
    if (!layout->task_shared_region_slide || layout->ipc_port_kobject == 0)
        return;
    if (!RCDynFindControlPortOffset(layout->kernel_va_bits, firstThread,
                                    layout->ipc_port_kobject, &s.controlPort) ||
        !RCDynFindPACKeyOffsets(layout->self_task, firstThread,
                                &s.ropPid, &s.jopPid)) return;
    gDynamicSupp = s;
    gDynamicSuppReady = YES;
}

// Pure assembly of a live-only KRWDuoRemoteCallOffsets from already-proved
// layout and supplemental values. Returns NO on any prerequisite failure.
static BOOL RCBuildLiveOnlyOffsets(const RCDemoLayout *layout,
                                   const RCDynamicSupplemental *supp,
                                   KRWDuoRemoteCallOffsets *out)
{
    if (!layout || !supp) return NO;
    KRWInfo info = krw_info();
    uint64_t taskDelta = layout->self_task - layout->self_proc;
    BOOL is39 = layout->kernel_va_bits == 39;
    if (layout->self_task <= layout->self_proc ||
        taskDelta > 0x10000 || supp->allprocRuntime <= info.kernelSlide ||
        layout->pid_hash_descriptor <= info.kernelSlide ||
        (!is39 && (!layout->task_shared_region_slide ||
                   supp->controlPort == 0 || supp->userState == 0))) {
        return NO;
    }

    KRWDuoRemoteCallOffsets e;
    memset(&e, 0, sizeof(e));
    e.allproc = supp->allprocRuntime - info.kernelSlide;
    e.pid_hash_descriptor = layout->pid_hash_descriptor - info.kernelSlide;
    e.platform_task_policy = 0;  // 0 skips the policy gate in Duo.

    // Constants identical across every iOS 27 offset table.
    e.proc_ro_ucred = 0x30;
    e.proc_sigacts = 0x190;
    e.proc_sigmask = 0x548;
    e.proc_sigignore = 0x54c;
    e.proc_sigcatch = 0x550;
    e.task_map = 0x28;
    e.task_map_access_flags = 0x6c8;
    e.vm_map_pmap = 0x58;
    e.pmap_tte = 0x0;
    e.pmap_ttep = 0x8;
    e.pmap_min = 0x10;
    e.pmap_max = 0x18;
    e.pmap_pt_attr = 0x20;

    e.proc_list_next = layout->proc_list_next;
    e.proc_ro = layout->proc_ro;
    e.proc_pid = layout->proc_pid;
    e.proc_name = layout->proc_name_count ? layout->proc_name[0] : 0x55c;
    e.proc_task = (uint32_t)taskDelta;
    e.proc_pid_hash_link = layout->proc_pid_hash_link;
    e.proc_ro_task = layout->proc_ro_task;
    e.task_threads = layout->task_threads;
    e.task_itk_space = layout->task_itk_space;
    e.task_exc_guard = layout->task_exc_guard;
    e.task_shared_region_slide = layout->task_shared_region_slide;

    e.thread_task_threads = layout->thread_task_threads;
    e.thread_t_tro = layout->thread_t_tro;
    e.thread_options = layout->thread_options;
    e.thread_machine_flags = layout->thread_machine_flags;
    e.thread_control_port = supp->controlPort;
    e.thread_machine_user_state = supp->userState;
    e.thread_machine_kstackptr = layout->thread_machine_kstackptr;
    // 39-bit Legacy sessions read thread_rop/jop from RC_LAYOUT (0 there);
    // A13 Legacy RemoteCall never reads Effective().rop_pid/jop_pid.
    e.thread_rop_pid = is39 ?
        (supp->ropPid ?: layout->thread_rop_pid) : supp->ropPid;
    e.thread_jop_pid = is39 ?
        (supp->jopPid ?: layout->thread_jop_pid) : supp->jopPid;
    e.thread_mutex_lck_mtx_data = layout->thread_mutex_lck_mtx_data;
    e.thread_ctid = layout->thread_ctid;
    e.thread_mach_exc_os_reason = layout->thread_mach_exc_os_reason;
    e.thread_mach_exc_type = layout->thread_mach_exc_type;
    e.thread_mach_exc_code = layout->thread_mach_exc_code;
    e.thread_mach_exc_subcode = layout->thread_mach_exc_subcode;
    e.thread_ipc_active = layout->thread_ipc_active;
    e.thread_ast = layout->thread_ast;
    e.thread_ro_owner = layout->thread_ro_owner;
    e.thread_ro_proc = layout->thread_ro_proc;
    e.thread_ro_task = layout->thread_ro_task;
    e.thread_ro_exc_actions = layout->thread_ro_exc_actions;
    e.proc_ro_task = layout->proc_ro_task;
    e.exception_action_size = layout->exception_action_size;
    e.tro_lock_return = layout->tro_lock_return;
    e.tro_spill_from_fp = layout->tro_spill_from_fp;
    e.arm_kernel_saved_state_sp = layout->arm_kernel_saved_state_sp;
    e.ipc_space_table = layout->ipc_space_table;
    e.ipc_entry_object = layout->ipc_entry_object;
    e.ipc_entry_size = layout->ipc_entry_size;
    e.ipc_port_kobject = layout->ipc_port_kobject;

    *out = e;
    return YES;
}

static const KRWDuoRemoteCallOffsets *RCDynamicEffectiveOffsets(void)
{
    static pthread_mutex_t dynLock = PTHREAD_MUTEX_INITIALIZER;
    pthread_mutex_lock(&dynLock);
    if (!gLayoutReady || !gDynamicSuppReady) {
        pthread_mutex_unlock(&dynLock);
        return NULL;
    }
    if (gDynamicEffectiveBuilt) {
        pthread_mutex_unlock(&dynLock);
        return &gDynamicEffective;
    }
    const RCDemoLayout *layout = RCDemoCurrentLayout();
    KRWDuoRemoteCallOffsets e;
    if (!RCBuildLiveOnlyOffsets(layout, &gDynamicSupp, &e)) {
        pthread_mutex_unlock(&dynLock);
        return NULL;
    }
    gDynamicEffective = e;
    gDynamicEffectiveBuilt = YES;
    pthread_mutex_unlock(&dynLock);
    return &gDynamicEffective;
}

BOOL RCDemoResolveTarget(NSString **error)
{
    RCDemoLayout layout = {0};
    gDynamicSuppReady = NO;
    KRWRemoteCallStackLayout stack = {0};
    KRWInfo info = krw_info();
    if (!krw_is_ready() || info.kernelBase == 0 ||
        krw_pid_hash_descriptor(&layout.pid_hash_descriptor) != KRWStatusOK ||
        krw_remotecall_stack_layout(&stack) != KRWStatusOK) {
        return RCFail(error,
            @"KRW has no resolved process or RemoteCall code layout");
    }
    layout.tro_lock_return = stack.lockReturn;
    layout.tro_spill_from_fp = stack.spillFromFP;
    layout.thread_mutex_lck_mtx_data = stack.threadMutexOffset;
    layout.thread_ctid = stack.threadCtidOffset;
    layout.thread_ipc_active = stack.threadIPCActiveOffset;
    layout.thread_ast = stack.threadASTOffset;
    layout.task_exc_guard = stack.taskExcGuardOffset;
    layout.exception_action_size = stack.exceptionActionSize;
    layout.kernel_va_bits = (info.kernelBase >> 40) == 0xffffff ? 39 : 42;
    layout.proc_pid = RCProcPIDOffset;
    layout.proc_pid_hash_link = RCProcPIDHashLinkOffset;
    if (!RCResolveProc(&layout, getpid(), &layout.self_proc, error) ||
        !RCResolveTaskAndThread(&layout, error) ||
        !RCResolveIPC(&layout, error) ||
        !RCResolveProcNames(&layout, error) ||
        (layout.target == RCDemoTargetDuo &&
         !RCResolveSharedCacheSlide(&layout, error))) {
        memset(&gLayout, 0, sizeof(gLayout));
        gLayoutReady = NO;
        return NO;
    }
    // 39-bit kernels have a table value for the slide field, but it was wrong
    // on the iPhone 15 Pro (24B156, issue #49, PR #163). Prefer the field that
    // holds the live slide. Without exactly one match the table value stays, and
    // the session still compares both slides before it touches SpringBoard. The
    // A13 field is outside the searched range, so that path is left alone.
    if (layout.target != RCDemoTargetDuo &&
        !KRWDuoRemoteCallTargetIsA13(KRWDuoRemoteCallCurrentTarget())) {
        (void)RCResolveSharedCacheSlide(&layout, NULL);
    }
    // The old file/vnode/sandbox proof tried candidate offsets by dereferencing
    // them directly. A wrong candidate is a fatal kernel tag-check or data
    // abort, not a recoverable read error, so it must never run on device.
    // Leave fileOffsetsReady clear; offsets.m then keeps its vetted iOS 27
    // defaults. RemoteCall Effective() does not depend on these fields.
    layout.fileOffsetsReady = 0;
    gLayout = layout;
    gLayoutReady = YES;
    // Only unlisted targets and Force Dynamic Offsets need the supplemental
    // probes (allproc, user_state, control_port, PAC keys). They also inspect
    // candidate fields, so a listed build with the switch off must stay on the
    // vetted static row, exactly as Beta 11 did.
    if (KRWDuoRemoteCallOffsetsForCurrentTarget() == NULL ||
        KRWDuoRemoteCallForceLiveOffsetsEnabled()) {
        RCComputeDynamicSupplemental(&gLayout);
    }
    return YES;
}

RCDemoTarget RCDemoCurrentTarget(void)
{
    return gLayoutReady ? gLayout.target : RCDemoTargetUnsupported;
}

const RCDemoLayout *RCDemoCurrentLayout(void)
{
    return gLayoutReady ? &gLayout : NULL;
}

BOOL RCDemoResolveProcByPID(pid_t pid, uint64_t *proc, NSString **error)
{
    if (!gLayoutReady || pid <= 0 || !proc) {
        return RCFail(error, @"RemoteCall layout is not ready");
    }
    return RCResolveProc(&gLayout, pid, proc, error);
}

BOOL RCDemoResolveTaskForProc(uint64_t proc, uint64_t *task,
                              NSString **error)
{
    if (!gLayoutReady || !RCKernelPointer(proc, gLayout.kernel_va_bits) ||
        !task) {
        return RCFail(error, @"RemoteCall layout is not ready");
    }
    uint64_t procRO = 0;
    uint64_t candidate = 0;
    uint64_t thread = 0;
    uint64_t tro = 0;
    uint64_t ownerProc = 0;
    uint64_t ownerTask = 0;
    uint64_t predecessor = 0;
    if (!RCReadPointer(proc + gLayout.proc_ro, gLayout.kernel_va_bits,
                       &procRO) ||
        !RCReadPointer(procRO + gLayout.proc_ro_task,
                       gLayout.kernel_va_bits, &candidate) ||
        !RCReadPointer(candidate + gLayout.task_threads,
                       gLayout.kernel_va_bits, &thread) ||
        !RCReadPointer(thread + gLayout.thread_t_tro,
                       gLayout.kernel_va_bits, &tro) ||
        !RCReadPointer(tro + gLayout.thread_ro_proc,
                       gLayout.kernel_va_bits, &ownerProc) ||
        !RCReadPointer(tro + gLayout.thread_ro_task,
                       gLayout.kernel_va_bits, &ownerTask) ||
        !RCReadPointer(thread + gLayout.thread_task_threads + 8,
                       gLayout.kernel_va_bits, &predecessor) ||
        ownerProc != proc || ownerTask != candidate ||
        predecessor != candidate + gLayout.task_threads) {
        return RCFail(error, @"proc/task/thread relationship did not match");
    }
    *task = candidate;
    return YES;
}

pid_t RCDemoPIDForName(const char *name)
{
    if (!name || !*name) return -1;
    BOOL springBoard = strcmp(name, "SpringBoard") == 0;
    if (springBoard && gSpringBoardPID > 1 && gLayoutReady) {
        uint64_t proc = 0;
        if (RCResolveProc(&gLayout, gSpringBoardPID, &proc, NULL) &&
            proc == gSpringBoardProc) return gSpringBoardPID;
        gSpringBoardPID = -1;
        gSpringBoardProc = 0;
    }
    int bytes = proc_listpids(RCProcAllPIDs, 0, NULL, 0);
    if (bytes > 0) {
        NSMutableData *storage =
            [NSMutableData dataWithLength:(NSUInteger)bytes];
        bytes = proc_listpids(RCProcAllPIDs, 0, storage.mutableBytes, bytes);
        if (bytes > 0) {
            pid_t *pids = storage.mutableBytes;
            size_t count = (size_t)bytes / sizeof(*pids);
            for (size_t index = 0; index < count; ++index) {
                if (pids[index] <= 1) continue;
                char processName[64] = {0};
                if (proc_name(pids[index], processName,
                              sizeof(processName)) > 0 &&
                    strcmp(processName, name) == 0) {
                    if (springBoard) {
                        gSpringBoardPID = pids[index];
                        RCResolveProc(&gLayout, gSpringBoardPID,
                                      &gSpringBoardProc, NULL);
                    }
                    return pids[index];
                }
            }
        }
    }

    // Third-party apps can receive a filtered process list. proc_name still
    // accepts a caller-supplied PID, so probe the Darwin PID range without a
    // kernel read. SpringBoard is normally found in the first range.
    static const pid_t limits[] = {4096, 99999};
    pid_t first = 2;
    for (size_t range = 0; range < sizeof(limits) / sizeof(limits[0]);
         ++range) {
        for (pid_t pid = first; pid <= limits[range]; ++pid) {
            char processName[64] = {0};
            if (proc_name(pid, processName, sizeof(processName)) > 0 &&
                strcmp(processName, name) == 0) {
                if (springBoard) {
                    gSpringBoardPID = pid;
                    RCResolveProc(&gLayout, gSpringBoardPID,
                                  &gSpringBoardProc, NULL);
                }
                return pid;
            }
        }
        first = limits[range] + 1;
    }
    if (!gLayoutReady || gLayout.proc_name_count == 0) return -1;

    // New processes are inserted at the process-list head. Start at this app
    // and follow older processes. SpringBoard predates the app, so this never
    // needs a global list-head address or an unowned starting pointer.
    uint64_t proc = gLayout.self_proc;
    size_t wantedSize = strnlen(name, 63) + 1;
    if (wantedSize < 2 || wantedSize > 64) return -1;
    for (unsigned count = 0; count < 4096 && proc; ++count) {
        uint32_t pid = UINT32_MAX;
        if (!RCRead(proc + gLayout.proc_pid, &pid, sizeof(pid)) ||
            pid > 99999) break;
        for (uint32_t index = 0; index < gLayout.proc_name_count; ++index) {
            char processName[64] = {0};
            if (!RCRead(proc + gLayout.proc_name[index], processName,
                        wantedSize)) return -1;
            if (memcmp(processName, name, wantedSize) == 0) {
                if (springBoard) {
                    gSpringBoardPID = (pid_t)pid;
                    gSpringBoardProc = proc;
                }
                return (pid_t)pid;
            }
        }
        uint64_t next = 0;
        if (!RCReadPointer(proc + gLayout.proc_list_next,
                           gLayout.kernel_va_bits, &next) ||
            next == proc) break;
        proc = next;
    }

    // Also walk newer processes (toward allproc head via p_list.le_prev at +8)
    // so targets launched after Cyanide (such as CarPlay) are found even on
    // profiles without a static allproc address. Stop before dereferencing the
    // list head by validating each predecessor as a live proc/task pair.
    proc = gLayout.self_proc;
    for (unsigned count = 0; count < 4096 && proc; ++count) {
        uint64_t prev = 0;
        if (!RCReadPointer(proc + gLayout.proc_list_next + 8,
                           gLayout.kernel_va_bits, &prev) ||
            prev == proc) break;
        uint64_t backNext = 0;
        if (!RCReadPointer(prev + gLayout.proc_list_next,
                           gLayout.kernel_va_bits, &backNext) ||
            backNext != proc) break;
        uint64_t prevTask = 0;
        if (!RCDemoResolveTaskForProc(prev, &prevTask, NULL)) break;
        uint32_t pid = UINT32_MAX;
        if (!RCRead(prev + gLayout.proc_pid, &pid, sizeof(pid)) ||
            pid > 99999) break;
        for (uint32_t index = 0; index < gLayout.proc_name_count; ++index) {
            char processName[64] = {0};
            if (!RCRead(prev + gLayout.proc_name[index], processName,
                        wantedSize)) return -1;
            if (memcmp(processName, name, wantedSize) == 0) {
                if (springBoard) {
                    gSpringBoardPID = (pid_t)pid;
                    gSpringBoardProc = prev;
                }
                return (pid_t)pid;
            }
        }
        proc = prev;
    }
    NSLog(@"[Demo] proc walk did not find %s", name);
    return -1;
}

// The legacy Duo engine still carries fields that the upstream resolver does
// not derive (VM/pmap, uthread/sigacts, CPU accounting, CPU data). Keep the
// per-device base for those, but make the live 42-bit layout authoritative for
// every process/task/thread/IPC field it does prove. All callers share this
// effective copy, including the worker I/O thread.
const KRWDuoRemoteCallOffsets *KRWDuoRemoteCallOffsetsEffective(void) {
    const KRWDuoRemoteCallOffsets *base =
        KRWDuoRemoteCallOffsetsForCurrentTarget();
    if (!base || KRWDuoRemoteCallForceLiveOffsetsEnabled())
        return RCDynamicEffectiveOffsets();

    static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
    static KRWDuoRemoteCallOffsets effective;
    static KRWDuoRemoteCallTarget cachedTarget;
    static BOOL copied;
    pthread_mutex_lock(&lock);
    KRWDuoRemoteCallTarget target = KRWDuoRemoteCallCurrentTarget();
    if (!copied || cachedTarget != target) {
        effective = *base;
        cachedTarget = target;
        copied = YES;
    }
    const RCDemoLayout *layout = RCDemoCurrentLayout();
    if (layout && (layout->kernel_va_bits == 39 ||
                   layout->kernel_va_bits == 42)) {
        // The legacy table stores unslid addresses; its readers add the boot
        // slide themselves. The live resolver returns a runtime address.
        KRWInfo info = krw_info();
        if (layout->pid_hash_descriptor > info.kernelSlide) {
            effective.pid_hash_descriptor =
                layout->pid_hash_descriptor - info.kernelSlide;
        }
        effective.proc_list_next = layout->proc_list_next;
        effective.proc_ro = layout->proc_ro;
        effective.proc_pid = layout->proc_pid;
        effective.proc_name = layout->proc_name_count
            ? layout->proc_name[0] : effective.proc_name;
        effective.proc_pid_hash_link = layout->proc_pid_hash_link;
        effective.proc_ro_task = layout->proc_ro_task;
        if (layout->self_proc && layout->self_task > layout->self_proc) {
            uint64_t delta = layout->self_task - layout->self_proc;
            if (delta <= UINT32_MAX) {
                effective.proc_task = (uint32_t)delta;
            }
        }
        effective.task_threads = layout->task_threads;
        effective.task_itk_space = layout->task_itk_space;
        effective.task_exc_guard = layout->task_exc_guard;
        if (layout->task_shared_region_slide != 0) {
            effective.task_shared_region_slide =
                layout->task_shared_region_slide;
        }
        effective.thread_task_threads = layout->thread_task_threads;
        effective.thread_t_tro = layout->thread_t_tro;
        effective.thread_options = layout->thread_options;
        effective.thread_machine_flags = layout->thread_machine_flags;
        effective.thread_machine_kstackptr =
            layout->thread_machine_kstackptr;
        // Upstream deliberately leaves these zero on 39-bit kernels, where
        // the legacy table's values remain authoritative.
        if (layout->thread_rop_pid != 0) {
            effective.thread_rop_pid = layout->thread_rop_pid;
        }
        if (layout->thread_jop_pid != 0) {
            effective.thread_jop_pid = layout->thread_jop_pid;
        }
        effective.thread_mutex_lck_mtx_data =
            layout->thread_mutex_lck_mtx_data;
        effective.thread_ctid = layout->thread_ctid;
        effective.thread_mach_exc_os_reason =
            layout->thread_mach_exc_os_reason;
        effective.thread_mach_exc_type =
            layout->thread_mach_exc_type;
        effective.thread_mach_exc_code =
            layout->thread_mach_exc_code;
        effective.thread_mach_exc_subcode =
            layout->thread_mach_exc_subcode;
        effective.thread_ipc_active = layout->thread_ipc_active;
        effective.thread_ast = layout->thread_ast;
        effective.thread_ro_owner = layout->thread_ro_owner;
        effective.thread_ro_proc = layout->thread_ro_proc;
        effective.thread_ro_task = layout->thread_ro_task;
        effective.thread_ro_exc_actions =
            layout->thread_ro_exc_actions;
        effective.exception_action_size =
            layout->exception_action_size;
        effective.tro_lock_return = layout->tro_lock_return;
        effective.tro_spill_from_fp = layout->tro_spill_from_fp;
        effective.arm_kernel_saved_state_sp =
            layout->arm_kernel_saved_state_sp;
        effective.ipc_space_table = layout->ipc_space_table;
        effective.ipc_entry_object = layout->ipc_entry_object;
        effective.ipc_entry_size = layout->ipc_entry_size;
        effective.ipc_port_kobject = layout->ipc_port_kobject;
    }
    pthread_mutex_unlock(&lock);
    return &effective;
}

// Read-only field-by-field comparison of live-only proven offsets against the
// static row. Fields the live builder deliberately does not populate (cpu_data,
// uthread/cpu fields, thread_size) and platform_task_policy (0 skips the Duo
// policy gate) are reported separately and never counted as mismatches.
NSString *KRWDuoRemoteCallLiveOffsetReport(void)
{
    NSMutableString *r = [NSMutableString string];
    KRWInfo info = krw_info();
    [r appendFormat:@"kernel base=0x%llx slide=0x%llx force_live=%d\n",
        info.kernelBase, info.kernelSlide,
        KRWDuoRemoteCallForceLiveOffsetsEnabled() ? 1 : 0];

    const KRWDuoRemoteCallOffsets *base =
        KRWDuoRemoteCallOffsetsForCurrentTarget();
    if (!krw_is_ready()) {
        [r appendFormat:@"KRW not active in this process; static row present: %d. "
            "Run Cyanide once (kernel access) to generate the live proof.\n",
            base != NULL];
        return r;
    }
    if (base && !KRWDuoRemoteCallForceLiveOffsetsEnabled()) {
        [r appendString:@"Force Dynamic Offsets is off; the static RemoteCall row "
            "is active. Live shadow comparison skipped (no live-only probes).\n"];
        return r;
    }

    NSString *resolveError = nil;
    if (!RCDemoResolveTarget(&resolveError)) {
        [r appendFormat:@"live layout resolution FAILED: %@\n",
            resolveError ?: @"unknown error"];
        return r;
    }
    const RCDemoLayout *layout = RCDemoCurrentLayout();
    if (!layout) return [r stringByAppendingString:@"no live layout\n"];

    if (!gDynamicSuppReady)
        RCComputeDynamicSupplemental(layout);

    KRWDuoRemoteCallOffsets live;
    memset(&live, 0, sizeof(live));
    BOOL built = RCBuildLiveOnlyOffsets(layout, &gDynamicSupp, &live);
    [r appendFormat:@"live layout: target=%d va_bits=%u t_tro=0x%x ctid=0x%x "
        "supplemental_ready=%d builder=%@\n",
        (int)layout->target, layout->kernel_va_bits,
        layout->thread_t_tro, layout->thread_ctid,
        gDynamicSuppReady, built ? @"OK" : @"FAILED"];
    if (!built) {
        [r appendString:@"supplemental proofs incomplete or ambiguous; "
            "dynamic tweaks must stay disabled.\n"];
        return r;
    }

    if (!base) {
        [r appendString:@"no static offsets row: dynamic-only target. "
            "Live Effective() is non-NULL; key live values:\n"];
    } else {
        [r appendString:@"static row present; comparing live-only vs static:\n"];
    }

    NSUInteger mismatches = 0;
#define RC_CMP_FIELD(field, width) do { \
    uint64_t sv = (uint64_t)(base ? base->field : 0); \
    uint64_t lv = (uint64_t)live.field; \
    if (base && sv != lv) { \
        ++mismatches; \
        [r appendFormat:@"  MISMATCH %-30s static=0x%llx live=0x%llx\n", \
            #field, (unsigned long long)sv, (unsigned long long)lv]; \
    } \
} while (0)
    RC_CMP_FIELD(allproc, 64);
    RC_CMP_FIELD(pid_hash_descriptor, 64);
    RC_CMP_FIELD(proc_list_next, 32);
    RC_CMP_FIELD(proc_ro, 32);
    RC_CMP_FIELD(proc_ro_ucred, 32);
    RC_CMP_FIELD(proc_pid, 32);
    RC_CMP_FIELD(proc_name, 32);
    RC_CMP_FIELD(proc_task, 32);
    RC_CMP_FIELD(proc_pid_hash_link, 32);
    RC_CMP_FIELD(proc_sigacts, 32);
    RC_CMP_FIELD(proc_sigmask, 32);
    RC_CMP_FIELD(proc_sigignore, 32);
    RC_CMP_FIELD(proc_sigcatch, 32);
    RC_CMP_FIELD(task_threads, 32);
    RC_CMP_FIELD(task_map, 32);
    RC_CMP_FIELD(task_itk_space, 32);
    RC_CMP_FIELD(task_exc_guard, 32);
    RC_CMP_FIELD(task_map_access_flags, 32);
    RC_CMP_FIELD(task_shared_region_slide, 32);
    RC_CMP_FIELD(vm_map_pmap, 32);
    RC_CMP_FIELD(pmap_tte, 32);
    RC_CMP_FIELD(pmap_ttep, 32);
    RC_CMP_FIELD(pmap_min, 32);
    RC_CMP_FIELD(pmap_max, 32);
    RC_CMP_FIELD(pmap_pt_attr, 32);
    RC_CMP_FIELD(thread_task_threads, 32);
    RC_CMP_FIELD(thread_t_tro, 32);
    RC_CMP_FIELD(thread_options, 32);
    RC_CMP_FIELD(thread_machine_flags, 32);
    RC_CMP_FIELD(thread_control_port, 32);
    RC_CMP_FIELD(thread_machine_user_state, 32);
    RC_CMP_FIELD(thread_machine_kstackptr, 32);
    RC_CMP_FIELD(thread_rop_pid, 32);
    RC_CMP_FIELD(thread_jop_pid, 32);
    RC_CMP_FIELD(thread_mutex_lck_mtx_data, 32);
    RC_CMP_FIELD(thread_ctid, 32);
    RC_CMP_FIELD(thread_mach_exc_os_reason, 32);
    RC_CMP_FIELD(thread_mach_exc_type, 32);
    RC_CMP_FIELD(thread_mach_exc_code, 32);
    RC_CMP_FIELD(thread_mach_exc_subcode, 32);
    RC_CMP_FIELD(thread_ipc_active, 32);
    RC_CMP_FIELD(thread_ast, 32);
    RC_CMP_FIELD(thread_ro_owner, 32);
    RC_CMP_FIELD(thread_ro_task, 32);
    RC_CMP_FIELD(thread_ro_exc_actions, 32);
    RC_CMP_FIELD(thread_ro_proc, 32);
    RC_CMP_FIELD(proc_ro_task, 32);
    RC_CMP_FIELD(exception_action_size, 32);
    RC_CMP_FIELD(tro_lock_return, 64);
    RC_CMP_FIELD(tro_spill_from_fp, 32);
    RC_CMP_FIELD(arm_kernel_saved_state_sp, 32);
    RC_CMP_FIELD(ipc_space_table, 32);
    RC_CMP_FIELD(ipc_entry_object, 32);
    RC_CMP_FIELD(ipc_entry_size, 32);
    RC_CMP_FIELD(ipc_port_kobject, 32);
#undef RC_CMP_FIELD

    if (base) {
        [r appendFormat:@"platform_task_policy (info): static=0x%llx live=0x%llx\n",
            base->platform_task_policy, live.platform_task_policy];
        if (layout->kernel_va_bits == 39) {
            [r appendFormat:@"note: 39-bit A13 Legacy reads RC_LAYOUT; "
                "control_port/rop/jop are not part of the Legacy live proof.\n"];
        }
        [r appendFormat:@"SUMMARY: %llu mismatch(es) out of 55 compared fields.\n",
            (unsigned long long)mismatches];
    } else {
        [r appendFormat:@"SUMMARY: dynamic-only allproc=0x%llx user_state=0x%x "
            "control_port=0x%x rop=0x%x jop=0x%x\n",
            live.allproc, live.thread_machine_user_state,
            live.thread_control_port, live.thread_rop_pid, live.thread_jop_pid];
    }
    [r appendFormat:@"live kstackptr=0x%x file_offsets_proven=%d\n",
        live.thread_machine_kstackptr, layout->fileOffsetsReady ? 1 : 0];
    if (!layout->fileOffsetsReady) {
        [r appendString:@"file/vnode live proof disabled (candidate-pointer "
            "probing removed); offsets.m keeps its vetted iOS 27 defaults.\n"];
    }
    if (layout->fileOffsetsReady) {
        [r appendFormat:@"proven file/vnode/label: p_fd=0x%x p_flag=0x%x "
            "p_textvp=0x%x cr_label=0x%x ofiles=0x%x cdir=0x%x v_name=0x%x "
            "v_data=0x%x v_parent=0x%x\n",
            layout->proc_p_fd, layout->proc_p_flag, layout->proc_p_textvp,
            layout->ucred_cr_label, layout->fd_ofiles, layout->fd_cdir,
            layout->vnode_v_name, layout->vnode_v_data,
            layout->vnode_v_parent];
    }
    return r;
}
