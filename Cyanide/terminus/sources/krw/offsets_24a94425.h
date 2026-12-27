// Part of Terminus, https://github.com/Revealer-team/Terminus
// Copyright (C) 2026 Terminus contributors. License: GPL-3.0.
// Modified for Cyanide since 2026-12-26. See PROVENANCE.txt and
// LICENSE-Terminus-GPL-3.0.txt in Cyanide/terminus.

#ifndef KRW_REMOTECALL_OFFSETS_24A94425_H
#define KRW_REMOTECALL_OFFSETS_24A94425_H

#include <dispatch/dispatch.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>
#include <sys/sysctl.h>

extern uint64_t TerminusResolvedAllproc;
extern uint64_t TerminusResolvedPidHashDescriptor;
extern uint64_t TerminusResolvedPlatformTaskPolicy;
extern uint32_t TerminusResolvedProcTaskOffset;
extern uint32_t TerminusResolvedThreadTROOffset;
extern uint32_t TerminusResolvedThreadROTaskOffset;
extern uint32_t TerminusResolvedTaskSharedSlideOffset;

/*
 * iPhone19,4 / 24A94425 only.
 *
 * Every value below was checked in the exact full-fileset IDA database for
 * kernelcache.release.iPhone19,4.  This table is intentionally separate from
 * the older 24B156 preflight layout.
 */
typedef struct {
    uint64_t allproc;
    uint64_t pid_hash_descriptor;
    uint64_t platform_task_policy;

    uint32_t proc_list_next;
    uint32_t proc_ro;
    uint32_t proc_ro_ucred;
    uint32_t proc_pid;
    uint32_t proc_name;
    uint32_t proc_task;
    uint32_t proc_pid_hash_link;
    uint32_t proc_uthlist;
    uint32_t proc_sigacts;
    uint32_t proc_sigmask;
    uint32_t proc_sigignore;
    uint32_t proc_sigcatch;

    uint32_t task_threads;
    uint32_t task_map;
    uint32_t task_itk_space;
    uint32_t task_exc_guard;
    uint32_t task_map_access_flags;
    uint32_t task_shared_region_slide;

    uint32_t vm_map_pmap;

    uint32_t pmap_tte;
    uint32_t pmap_ttep;
    uint32_t pmap_min;
    uint32_t pmap_max;
    uint32_t pmap_pt_attr;

    uint32_t thread_task_threads;
    uint32_t thread_t_tro;
    uint32_t thread_options;
    uint32_t thread_machine_flags;
    uint32_t thread_control_port;
    uint32_t thread_machine_user_state;
    uint32_t thread_machine_kstackptr;
    uint32_t thread_machine_cpu_data;
    uint32_t thread_rop_pid;
    uint32_t thread_jop_pid;
    uint32_t thread_mutex_lck_mtx_data;
    uint32_t thread_ctid;
    uint32_t thread_mach_exc_os_reason;
    uint32_t thread_mach_exc_type;
    uint32_t thread_mach_exc_code;
    uint32_t thread_mach_exc_subcode;
    uint32_t thread_ipc_active;
    uint32_t thread_ast;
    uint32_t thread_size;

    uint32_t cpu_active_thread;
    uint32_t cpu_pending_ast;

    uint32_t uthread_siglist;
    uint32_t uthread_sigmask;
    uint32_t uthread_list;
    uint32_t thread_zone_element_size;

    uint32_t thread_ro_owner;
    uint32_t thread_ro_task;
    uint32_t thread_ro_exc_actions;

    uint32_t arm_kernel_saved_state_sp;

    uint32_t ipc_space_table;
    uint32_t ipc_entry_object;
    uint32_t ipc_entry_size;
    uint32_t ipc_port_kobject;
} KRWDuoRemoteCallOffsets;

static const KRWDuoRemoteCallOffsets kKRWDuoRemoteCallOffsets24A94425 = {
    /* proc_iterate / proc_find. */
    .allproc = 0xfffffe000b7cc840ULL,
    .pid_hash_descriptor = 0xfffffe000b883948ULL,
    /* convert_port_to_task policy gate at 0xfffffe000ac04838. */
    .platform_task_policy = 0xfffffe0007ee4d88ULL,

    .proc_list_next = 0x0,
    /* proc_ucred at 0xfffffe000b12bafc: proc->p_ro is a type-5
     * object, owned by the proc at +0x0, with cr_posix at +0x30. */
    .proc_ro = 0x18,
    .proc_ro_ucred = 0x30,
    .proc_pid = 0x60,
    /* 0xfffffe000b11cdfc / 0xfffffe000b11ce40. */
    .proc_name = 0x56d,
    .proc_task = 0x768,
    .proc_pid_hash_link = 0xa0,
    /* Live tagged-list and two-handler differential probes on this build. */
    .proc_uthlist = 0x90,
    .proc_sigacts = 0x190,
    .proc_sigmask = 0x548,
    .proc_sigignore = 0x54c,
    .proc_sigcatch = 0x550,

    /* Thread insertion at 0xfffffe000ac5cdcc. */
    .task_threads = 0x50,
    /* convert_port_to_map at 0xfffffe000ac05ecc. */
    .task_map = 0x28,
    .task_itk_space = 0x310,
    .task_exc_guard = 0x614,
    .task_map_access_flags = 0x6c8,
    /* task_exc_guard is followed by mach_header_vm_address, the I/O and
     * frozen-cseg queue heads, donates_own_pages, then this cached slide. */
    .task_shared_region_slide = 0x644,

    /* Exact authenticated chain at 0xfffffe000ad322fc:
     * task->map is +0x28 / discriminator 0x5ef8 and map->pmap is
     * +0x58 / discriminator 0x250c. */
    .vm_map_pmap = 0x58,

    /* struct pmap on this SPTM build.  The +0x8 ttep use is visible after
     * map->pmap authentication at 0xfffffe000ace388c. */
    .pmap_tte = 0x0,
    .pmap_ttep = 0x8,
    .pmap_min = 0x10,
    .pmap_max = 0x18,
    .pmap_pt_attr = 0x20,
    .thread_task_threads = 0x418,
    .thread_t_tro = 0x428,
    .thread_options = 0xc8,
    /* machine_thread_state_convert_{to,from}_user at
     * 0xfffffe000ad9a820 / 0xfffffe000ad9a4b0 tests bit 0 here before
     * touching the opaque ARM_THREAD_STATE64 pointer fields. */
    .thread_machine_flags = 0x100,
    /* Type-13 thread control port stored at 0xfffffe000ac03b04. */
    .thread_control_port = 0x460,
    /* machine_thread_set_state loads the authenticated arm_saved_state
     * pointer at 0xfffffe000ad9c9f0 before copying ARM_THREAD_STATE64. */
    .thread_machine_user_state = 0x110,
    /* machine_switch_context at 0xfffffe000ab842c8. */
    .thread_machine_kstackptr = 0x150,
    /* arm64e.x1 machine_switch_context at 0xfffffe000ab842c0 loads the
     * per-thread cpu_data pointer from +0x1b8, then publishes the incoming
     * thread at cpu_data+0x30.  This differs from the older A13 layout. */
    .thread_machine_cpu_data = 0x1b8,
    /* machine_thread_create at 0xfffffe000ad97e10. */
    .thread_rop_pid = 0x1d0,
    .thread_jop_pid = 0x1d8,
    /* thread_set_exception_ports lock at 0xfffffe000ac06f1c. */
    .thread_mutex_lck_mtx_data = 0x450,
    .thread_ctid = 0x500,
    /* guard exception setup at 0xfffffe000ac5e250. */
    .thread_mach_exc_os_reason = 0x3c8,
    .thread_mach_exc_type = 0x3cc,
    .thread_mach_exc_code = 0x3d0,
    .thread_mach_exc_subcode = 0x3d8,
    .thread_ipc_active = 0x443,
    .thread_ast = 0x444,
    /* `threads` zone startup at 0xfffffe000b460288 passes 0x7e8.
     * The live first-thread/first-uthread tagged-pointer delta is 0x5e8. */
    .thread_size = 0x5e8,

    /* Guard AST propagation at 0xfffffe000ac5e2f0 ORs the thread AST into
     * cpu_data.cpu_pending_ast at +0x4c. */
    .cpu_active_thread = 0x30,
    .cpu_pending_ast = 0x4c,

    /* uu_siglist and uu_list are live-probed.  uu_sigmask is the adjacent
     * exact-build layout inferred from the bounded structure sequence and is
     * not used until separately read back and validated. */
    .uthread_siglist = 0xf4,
    .uthread_sigmask = 0xfc,
    .uthread_list = 0x118,
    .thread_zone_element_size = 0x7e8,

    /* get_thread_ro / thread_set_exception_ports. */
    .thread_ro_owner = 0x0,
    .thread_ro_task = 0x28,
    .thread_ro_exc_actions = 0x30,

    .arm_kernel_saved_state_sp = 0x60,

    .ipc_space_table = 0x48,
    .ipc_entry_object = 0x0,
    .ipc_entry_size = 0x18,
    /* convert_port_to_thread at 0xfffffe000ac060bc. */
    .ipc_port_kobject = 0x50,
};

/*
 * iPhone12,3 / 24B156 (A13).  These are the live-verified offsets from the
 * Terminus 24B156 A13 RemoteCall record.  The 24B156 allproc value is the
 * iPhone12,3 static address; RCResolveProcByPID falls back to the allproc
 * walk because this generation has no verified smr_hash descriptor yet.
 * task_shared_region_slide is the verified A13/24B156 task offset (runtime
 * fallback; the Duo session also rediscovers it from the dyld slide).
 */
static const KRWDuoRemoteCallOffsets kKRWDuoRemoteCallOffsets24B156A13 = {
    .allproc = 0xfffffff00ad68200ULL,
    .pid_hash_descriptor = 0,
    .platform_task_policy = 0,

    .proc_list_next = 0x0,
    .proc_ro = 0x18,
    .proc_ro_ucred = 0x30,
    .proc_pid = 0x60,
    .proc_name = 0x55c,
    .proc_task = 0x768,
    .proc_pid_hash_link = 0,

    .task_threads = 0x50,
    .task_map = 0x28,
    .task_itk_space = 0x310,
    .task_exc_guard = 0x5ec,
    .task_shared_region_slide = 0x618,

    .vm_map_pmap = 0x58,
    .pmap_ttep = 0x8,

    .thread_task_threads = 0x3f8,
    .thread_t_tro = 0x408,
    .thread_options = 0xc8,
    .thread_machine_flags = 0x100,
    .thread_control_port = 0,
    .thread_machine_user_state = 0x108,
    .thread_machine_kstackptr = 0x150,
    .thread_machine_cpu_data = 0x1b0,
    .thread_rop_pid = 0x1c8,
    .thread_jop_pid = 0x1d0,
    .thread_mutex_lck_mtx_data = 0x430,
    .thread_ctid = 0x4d8,
    .thread_mach_exc_os_reason = 0x3a8,
    .thread_mach_exc_type = 0x3ac,
    .thread_mach_exc_code = 0x3b0,
    .thread_mach_exc_subcode = 0x3b8,
    .thread_ast = 0x424,

    .cpu_active_thread = 0x30,
    .cpu_pending_ast = 0x4c,

    .thread_ro_owner = 0x0,
    .thread_ro_task = 0x28,
    .thread_ro_exc_actions = 0x30,

    .arm_kernel_saved_state_sp = 0x60,

    .ipc_space_table = 0x48,
    .ipc_entry_object = 0x0,
    .ipc_entry_size = 0x18,
    .ipc_port_kobject = 0x50,
};

/*
 * The iPhone19,2 / 24A446 kernel has the same arm64e.x1 structure layout as
 * iPhone19,4 / 24A94425.  The corresponding code sites are instruction-for-
 * instruction matches at a -0x4000 VM shift.  Only these two late __DATA
 * globals move; the platform policy pointer remains at the same address.
 * Keep this as a separate exact target so neither tuple can silently accept a
 * future build.
 */
typedef enum {
    KRWDuoRemoteCallTargetUnsupported = 0,
    KRWDuoRemoteCallTarget24A94425,
    KRWDuoRemoteCallTarget24A446,
    KRWDuoRemoteCallTarget24A446H18,
    KRWDuoRemoteCallTarget24A446H18Air,
    KRWDuoRemoteCallTarget24A446H18Phone16,
    KRWDuoRemoteCallTarget24B156A13,
    KRWDuoRemoteCallTarget24B156H18,
    KRWDuoRemoteCallTarget24A446H17Phone17_5,
    KRWDuoRemoteCallTarget24A446H17Phone17_1,
    KRWDuoRemoteCallTarget24B91034,
    KRWDuoRemoteCallTarget24A446ProMax,
    KRWDuoRemoteCallTarget24A446H18Phone14,
    KRWDuoRemoteCallTarget24B156H18_3,
    KRWDuoRemoteCallTarget24B156H18Air,
} KRWDuoRemoteCallTarget;

static inline int KRWDuoSystemValueEquals(const char *name,
                                          const char *expected)
{
    char value[64] = {0};
    size_t size = sizeof(value);
    if (sysctlbyname(name, value, &size, NULL, 0) != 0 || size == 0 ||
        size > sizeof(value)) {
        return 0;
    }
    value[sizeof(value) - 1] = '\0';
    return strcmp(value, expected) == 0;
}

static inline KRWDuoRemoteCallTarget KRWDuoRemoteCallCurrentTarget(void)
{
    static dispatch_once_t once;
    static KRWDuoRemoteCallTarget target;
    dispatch_once(&once, ^{
        if (KRWDuoSystemValueEquals("hw.machine", "iPhone19,4") &&
            (KRWDuoSystemValueEquals("kern.osversion", "24A94425") ||
             KRWDuoSystemValueEquals("kern.osversion", "24A94232"))) {
            // The factory-preinstalled 24A94232 build shares the same
            // xnu-13432.2.10~176 kernel and arm64e.x1 layout as 24A94425.
            target = KRWDuoRemoteCallTarget24A94425;
        } else if (KRWDuoSystemValueEquals("hw.machine", "iPhone19,2") &&
                   KRWDuoSystemValueEquals("kern.osversion", "24A446")) {
            target = KRWDuoRemoteCallTarget24A446;
        } else if ((KRWDuoSystemValueEquals("hw.machine", "iPhone18,1") ||
                    KRWDuoSystemValueEquals("hw.machine", "iPhone18,2") ||
                    KRWDuoSystemValueEquals("hw.machine", "iPhone18,3")) &&
                   KRWDuoSystemValueEquals("kern.osversion", "24A446")) {
            target = KRWDuoRemoteCallTarget24A446H18;
        } else if (KRWDuoSystemValueEquals("hw.machine", "iPhone18,4") &&
                   KRWDuoSystemValueEquals("kern.osversion", "24A446")) {
            /* iPhone Air (iPhone18,4 / 24A446) -- porcellonone's fix branch;
             * RemoteCall table from 24A437H18 plus a static-analysis allproc;
             * not runtime-validated yet. */
            target = KRWDuoRemoteCallTarget24A446H18Air;
        } else if ((KRWDuoSystemValueEquals("hw.machine", "iPhone16,2") ||
                    KRWDuoSystemValueEquals("hw.machine", "iPhone16,1")) &&
                   KRWDuoSystemValueEquals("kern.osversion", "24A446")) {
            // iPhone16,1 (15 Pro) and iPhone16,2 (15 Pro Max) share the exact
            // 24A446 kernelcache, so they use one RemoteCall block.
            target = KRWDuoRemoteCallTarget24A446H18Phone16;
        } else if (KRWDuoSystemValueEquals("hw.machine", "iPhone12,3") &&
                   KRWDuoSystemValueEquals("kern.osversion", "24B156")) {
            target = KRWDuoRemoteCallTarget24B156A13;
        /* iPhone 17 Pro Max (iPhone18,2 / 24B156) — Terminus PR #8 by @elixss; unverified.
         * iPhone 17 Pro (iPhone18,1 / 24B156), same offsets — PR #26 by @KieranK07; unverified here. */
        } else if ((KRWDuoSystemValueEquals("hw.machine", "iPhone18,1") ||
                    KRWDuoSystemValueEquals("hw.machine", "iPhone18,2")) &&
                   KRWDuoSystemValueEquals("kern.osversion", "24B156")) {
            target = KRWDuoRemoteCallTarget24B156H18;
        /* iPhone 17 (iPhone18,3 / 24B156) — Terminus PR #34 by @Dolos311;
         * its own kernelcache, distinct from iPhone18,1/18,2 on this build. */
        } else if (KRWDuoSystemValueEquals("hw.machine", "iPhone18,3") &&
                   KRWDuoSystemValueEquals("kern.osversion", "24B156")) {
            target = KRWDuoRemoteCallTarget24B156H18_3;
        /* iPhone Air (iPhone18,4 / 24B156) — Fluidity PR #4 by the author of
         * Terminus PR #38; its own kernelcache. */
        } else if (KRWDuoSystemValueEquals("hw.machine", "iPhone18,4") &&
                   KRWDuoSystemValueEquals("kern.osversion", "24B156")) {
            target = KRWDuoRemoteCallTarget24B156H18Air;
        /* iPhone 16e (iPhone17,5 / 24A446) — Terminus PR #13 by @amania-Jailbreak; unverified. */
        } else if (KRWDuoSystemValueEquals("hw.machine", "iPhone17,5") &&
                   KRWDuoSystemValueEquals("kern.osversion", "24A446")) {
            target = KRWDuoRemoteCallTarget24A446H17Phone17_5;
        /* iPhone 16 Pro (iPhone17,1 / 24A446) — PR #10 by @Danoninko; tested by its author. */
        /* iPhone 16 Pro Max (iPhone17,2): identical 24A446 kernelcache, same
         * offsets; not run on that phone. */
        } else if ((KRWDuoSystemValueEquals("hw.machine", "iPhone17,1") ||
                    KRWDuoSystemValueEquals("hw.machine", "iPhone17,2")) &&
                   KRWDuoSystemValueEquals("kern.osversion", "24A446")) {
            target = KRWDuoRemoteCallTarget24A446H17Phone17_1;
        /* iPhone Air (iPhone19,4 / 24B91034) — Terminus PR #17 by @TheAndersMadsen; unverified. */
        } else if (KRWDuoSystemValueEquals("hw.machine", "iPhone19,4") &&
                   KRWDuoSystemValueEquals("kern.osversion", "24B91034")) {
            target = KRWDuoRemoteCallTarget24B91034;
        /* iPhone 17 Pro (iPhone19,3 / 24A446) — Terminus PR #21 by @0xS4D; unverified. */
        } else if (KRWDuoSystemValueEquals("hw.machine", "iPhone19,3") &&
                   KRWDuoSystemValueEquals("kern.osversion", "24A446")) {
            target = KRWDuoRemoteCallTarget24A446ProMax;
        /* iPhone 13 Pro (iPhone14,2 / 24A446) — Terminus PR #22 by @WuChen33417; unverified. */
        } else if (KRWDuoSystemValueEquals("hw.machine", "iPhone14,2") &&
                   KRWDuoSystemValueEquals("kern.osversion", "24A446")) {
            target = KRWDuoRemoteCallTarget24A446H18Phone14;
        } else {
            target = KRWDuoRemoteCallTargetUnsupported;
        }
    });
    return target;
}

static inline const KRWDuoRemoteCallOffsets *
KRWDuoRemoteCallOffsetsForCurrentTarget(void)
{
    KRWDuoRemoteCallTarget target = KRWDuoRemoteCallCurrentTarget();
    if (target == KRWDuoRemoteCallTarget24A94425) {
        return &kKRWDuoRemoteCallOffsets24A94425;
    }
    if (target == KRWDuoRemoteCallTarget24B156A13) {
        static dispatch_once_t once;
        static KRWDuoRemoteCallOffsets offsets;
        dispatch_once(&once, ^{
            offsets = kKRWDuoRemoteCallOffsets24B156A13;
        });
        if (TerminusResolvedTaskSharedSlideOffset) {
            offsets.task_shared_region_slide =
                TerminusResolvedTaskSharedSlideOffset;
        }
        return &offsets;
    }
    if (target == KRWDuoRemoteCallTarget24A446) {
        static dispatch_once_t once;
        static KRWDuoRemoteCallOffsets offsets;
        dispatch_once(&once, ^{
            offsets = kKRWDuoRemoteCallOffsets24A94425;
            offsets.allproc = UINT64_C(0xfffffe000b7c8840);
            offsets.pid_hash_descriptor = UINT64_C(0xfffffe000b87f948);
            offsets.platform_task_policy = UINT64_C(0xfffffe0007ee4d88);
        });
        return &offsets;
    }
    if (target == KRWDuoRemoteCallTarget24A446H18) {
        static dispatch_once_t once;
        static KRWDuoRemoteCallOffsets offsets;
        dispatch_once(&once, ^{
            offsets = kKRWDuoRemoteCallOffsets24A94425;
            /* Exact iPhone18,1/24A446 matches.  proc_iterate begins at
             * 0xfffffe000b0f9554 and loads allproc at +0xfc.  proc_find
             * begins at 0xfffffe000b0f1bf8 and loads the PID descriptor at
             * +0x9c.  convert_port_to_task begins at 0xfffffe000abc9328 and
             * loads the platform policy pointer at +0x6c. */
            offsets.allproc = UINT64_C(0xfffffe000b79c840);
            offsets.pid_hash_descriptor = UINT64_C(0xfffffe000b853618);
            offsets.platform_task_policy = UINT64_C(0xfffffe0007ea1600);
            /* Exact create-port path at 0xfffffe000abc8664 stores the
             * authenticated type-13 thread port at +0x458.  +0x460 is the
             * following zeroed qword pair on this H18 layout. */
            offsets.thread_control_port = 0x458;
            /* get_thread_ro at 0xfffffe000ac4b05c loads thread+0x420,
             * validates tro_owner at +0, and get_threadtask loads +0x28. */
            offsets.thread_t_tro = 0x420;
            offsets.thread_task_threads = 0x410;
            offsets.thread_mutex_lck_mtx_data = 0x448;
            offsets.thread_ctid = 0x4f8;
            offsets.thread_ipc_active = 0x43b;
            offsets.thread_ast = 0x43c;
            offsets.thread_size = 0x5e0;
            offsets.thread_zone_element_size = 0x7e0;
            /* Exact guard-delivery stores at 0xfffffe000ac23828..34. */
            offsets.thread_mach_exc_os_reason = 0x3c0;
            offsets.thread_mach_exc_type = 0x3c4;
            offsets.thread_mach_exc_code = 0x3c8;
            offsets.thread_mach_exc_subcode = 0x3d0;
        });
        return &offsets;
    }
if
(target==KRWDuoRemoteCallTarget24A446H18Air){
static
dispatch_once_t
once;
static
KRWDuoRemoteCallOffsets
offsets;
dispatch_once(&once,^{
offsets=kKRWDuoRemoteCallOffsets24A94425;
offsets.allproc=UINT64_C(0xfffffe000b7f8840);
offsets.pid_hash_descriptor=UINT64_C(0xfffffe000b8af618);
offsets.platform_task_policy=UINT64_C(0xfffffe0007ea5600);
offsets.task_shared_region_slide=0x644;
offsets.thread_control_port=0x458;
offsets.thread_t_tro=0x420;
offsets.thread_task_threads=0x410;
offsets.thread_mutex_lck_mtx_data=0x448;
offsets.thread_ctid=0x4f8;
offsets.thread_ipc_active=0x43b;
offsets.thread_ast=0x43c;
offsets.thread_size=0x5e0;
offsets.thread_zone_element_size=0x7e0;
offsets.thread_mach_exc_os_reason=0x3c0;
offsets.thread_mach_exc_type=0x3c4;
offsets.thread_mach_exc_code=0x3c8;
offsets.thread_mach_exc_subcode=0x3d0;
});
return
&offsets;
}

    if (target == KRWDuoRemoteCallTarget24A446H18Phone16) {
        static dispatch_once_t once;
        static KRWDuoRemoteCallOffsets offsets;
        dispatch_once(&once, ^{
            offsets = kKRWDuoRemoteCallOffsets24A94425;
            /* iPhone16,2 / 24A446.  The 24A446 AppleH16ANEInterface kext is
             * the H18-layout kext shared with the iPhone18,1 port, so the H18
             * thread geometry applies.  allproc follows the host_statistics64
             * data window; pid_hash is the matching 24A446 data slot.
             * platform_task_policy is still a placeholder for the kldsym
             * resolve step and must be filled before the overlay path succeeds. */
            offsets.allproc = UINT64_C(0xfffffff00b31da48);
            offsets.pid_hash_descriptor = UINT64_C(0xfffffff00b3a4208);
            offsets.platform_task_policy = 0;
            /* iPhone16,2 / 24A446 proc layout (xnu-8792/modern order):
             * p_list at 0x0 (le_next) / 0x8 (le_prev), p_pptr at 0x10,
             * p_proc_ro at 0x18, p_ppid at 0x20, p_pgrpid at 0x28,
             * p_pid at 0x60.  The task is not a direct field:
             * proc_ro->pr_task at +0x8 (or proc + proc_struct_size).
             * proc_task is derived at runtime and installed through
             * TerminusResolvedProcTaskOffset. */
            offsets.proc_pid_hash_link = 0xa0;
            offsets.proc_pid = 0x60;
            /* p_comm, as on the other 39-bit 24A446 rows (iPhone17,5,
             * iPhone14,2) and the A13.  The base table's 0x56d is p_name on
             * the M-series 24A94425 kernel; inherited here it made the
             * SpringBoard by-name lookup miss (Cyanide-terminus issue #3). */
            offsets.proc_name = 0x55c;
            offsets.proc_task = 0;
            offsets.task_itk_space = 0x310;
            if (TerminusResolvedAllproc) offsets.allproc = TerminusResolvedAllproc;
            if (TerminusResolvedPidHashDescriptor) offsets.pid_hash_descriptor = TerminusResolvedPidHashDescriptor;
            if (TerminusResolvedPlatformTaskPolicy) offsets.platform_task_policy = TerminusResolvedPlatformTaskPolicy;
            /* 24A446 thread layout follows the 24B156 (iPad16,1 / A17 Pro)
             * table: task_threads 0x400 (prev at 0x408, observed pointing at
             * task+0x50), t_tro 0x410. */
            offsets.thread_control_port = 0x448;
            offsets.thread_t_tro = 0x410;
            offsets.thread_task_threads = 0x400;
            offsets.thread_mutex_lck_mtx_data = 0x438;
            offsets.thread_ctid = 0x4e8;
            offsets.thread_ipc_active = 0x42b;
            offsets.thread_ast = 0x42c;
            offsets.thread_size = 0x5d0;
            offsets.thread_zone_element_size = 0x7d0;
            offsets.thread_mach_exc_os_reason = 0x3b0;
            offsets.thread_mach_exc_type = 0x3b4;
            offsets.thread_mach_exc_code = 0x3b8;
            offsets.thread_mach_exc_subcode = 0x3c0;
        });
        if (TerminusResolvedProcTaskOffset) {
            offsets.proc_task = TerminusResolvedProcTaskOffset;
        }
        if (TerminusResolvedThreadTROOffset) {
            offsets.thread_t_tro = TerminusResolvedThreadTROOffset;
        }
        if (TerminusResolvedThreadROTaskOffset) {
            offsets.thread_ro_task = TerminusResolvedThreadROTaskOffset;
        }
        return &offsets;
    }
    /* iPhone 17 Pro Max (iPhone18,2 / 24B156) — community-submitted via Terminus PR #8 by @elixss; unverified. */
    if (target == KRWDuoRemoteCallTarget24B156H18) {
        static dispatch_once_t once;
        static KRWDuoRemoteCallOffsets offsets;
        dispatch_once(&once, ^{
            // Exact-build H18 layout, checked against the iPhone18,2/24B156
            // kernelcache and validated with a UI-free getpid RemoteCall.
            offsets = kKRWDuoRemoteCallOffsets24A94425;
            offsets.allproc = UINT64_C(0xfffffe000b7f4940);
            offsets.pid_hash_descriptor = UINT64_C(0xfffffe000b8ab7f8);
            offsets.platform_task_policy = UINT64_C(0xfffffe0007eb1600);
            // shared_region_update_task stores the 32-bit slide at +0x640
            // on this build; the inherited +0x644 reads zero.
            offsets.task_shared_region_slide = 0x640;
            offsets.thread_control_port = 0x458;
            offsets.thread_t_tro = 0x420;
            offsets.thread_task_threads = 0x410;
            offsets.thread_mutex_lck_mtx_data = 0x448;
            offsets.thread_ctid = 0x4f8;
            offsets.thread_ipc_active = 0x43b;
            offsets.thread_ast = 0x43c;
            offsets.thread_size = 0x5e0;
            offsets.thread_zone_element_size = 0x7e0;
            offsets.thread_mach_exc_os_reason = 0x3c0;
            offsets.thread_mach_exc_type = 0x3c4;
            offsets.thread_mach_exc_code = 0x3c8;
            offsets.thread_mach_exc_subcode = 0x3d0;
        });
        return &offsets;
    }

    /* iPhone 16e (iPhone17,5 / 24A446) — community-submitted via Terminus PR #13 by @amania-Jailbreak; unverified. */
    if (target == KRWDuoRemoteCallTarget24A446H17Phone17_5) {
        static dispatch_once_t once;
        static KRWDuoRemoteCallOffsets offsets;
        dispatch_once(&once, ^{
            offsets = kKRWDuoRemoteCallOffsets24A94425;
            offsets.allproc = UINT64_C(0xfffffff00b79c280);
            offsets.pid_hash_descriptor = UINT64_C(0xfffffff00b840308);
            offsets.platform_task_policy = 0;
            offsets.proc_ro = 0x18;
            offsets.proc_pid = 0x60;
            offsets.proc_name = 0x55c;
            offsets.proc_pid_hash_link = 0xa0;
            offsets.proc_task = 0x768;
            offsets.task_itk_space = 0x310;
            offsets.task_threads = 0x50;
            offsets.task_exc_guard = 0x614;
            offsets.thread_control_port = 0x450;
            offsets.thread_task_threads = 0x408;
            offsets.thread_t_tro = 0x418;
            offsets.thread_mutex_lck_mtx_data = 0x440;
            offsets.thread_ctid = 0x4f0;
            offsets.thread_ipc_active = 0x433;
            offsets.thread_ast = 0x434;
            offsets.thread_mach_exc_os_reason = 0x3b8;
            offsets.thread_mach_exc_type = 0x3bc;
            offsets.thread_mach_exc_code = 0x3c0;
            offsets.thread_mach_exc_subcode = 0x3c8;
        });
        if (TerminusResolvedProcTaskOffset) offsets.proc_task = TerminusResolvedProcTaskOffset;
        if (TerminusResolvedThreadTROOffset) offsets.thread_t_tro = TerminusResolvedThreadTROOffset;
        if (TerminusResolvedThreadROTaskOffset) offsets.thread_ro_task = TerminusResolvedThreadROTaskOffset;
        return &offsets;
    }
    /* iPhone 16 Pro (iPhone17,1 / 24A446) — PR #10 by @Danoninko; its author
     * reports the SpringBoard session and a tweak (QuickLoader) working on
     * the phone, not yet run here. The iPhone17,5 H17 layout; allproc is the
     * shutdownwait-function global. The PID hash is off, as in the author's
     * tested setup, so processes are found by walking allproc. (Its
     * descriptor would be 0xfffffff00b834308: rcfinder, 10/10 sites.) */
    if (target == KRWDuoRemoteCallTarget24A446H17Phone17_1) {
        static dispatch_once_t once;
        static KRWDuoRemoteCallOffsets offsets;
        dispatch_once(&once, ^{
            offsets = kKRWDuoRemoteCallOffsets24A94425;
            offsets.allproc = UINT64_C(0xfffffff00b790280);
            offsets.pid_hash_descriptor = 0;
            offsets.platform_task_policy = 0;
            offsets.proc_ro = 0x18;
            offsets.proc_pid = 0x60;
            offsets.proc_name = 0x55c;
            offsets.proc_pid_hash_link = 0xa0;
            offsets.proc_task = 0x768;
            offsets.task_itk_space = 0x310;
            offsets.task_threads = 0x50;
            offsets.task_exc_guard = 0x614;
            offsets.thread_control_port = 0x450;
            offsets.thread_task_threads = 0x408;
            offsets.thread_t_tro = 0x418;
            offsets.thread_mutex_lck_mtx_data = 0x440;
            offsets.thread_ctid = 0x4f0;
            offsets.thread_ipc_active = 0x433;
            offsets.thread_ast = 0x434;
            offsets.thread_mach_exc_os_reason = 0x3b8;
            offsets.thread_mach_exc_type = 0x3bc;
            offsets.thread_mach_exc_code = 0x3c0;
            offsets.thread_mach_exc_subcode = 0x3c8;
        });
        if (TerminusResolvedProcTaskOffset) offsets.proc_task = TerminusResolvedProcTaskOffset;
        if (TerminusResolvedThreadTROOffset) offsets.thread_t_tro = TerminusResolvedThreadTROOffset;
        if (TerminusResolvedThreadROTaskOffset) offsets.thread_ro_task = TerminusResolvedThreadROTaskOffset;
        return &offsets;
    }

    /* iPhone Air (iPhone19,4 / 24B91034) — community-submitted via Terminus PR #17 by @TheAndersMadsen; unverified. */
    if (target == KRWDuoRemoteCallTarget24B91034) {
        static dispatch_once_t once;
        static KRWDuoRemoteCallOffsets offsets;
        dispatch_once(&once, ^{
            // Exact iPhone19,4 / 24B91034 (iOS 27.2.1) layout, checked in its
            // kernelcache.  The T8160 structure layout is the 24A94425 one;
            // only these two late __DATA globals, the platform policy pointer
            // and the task shared-region slide slot move.
            offsets = kKRWDuoRemoteCallOffsets24A94425;
            offsets.allproc = UINT64_C(0xfffffe000b820940);
            offsets.pid_hash_descriptor = UINT64_C(0xfffffe000b8d7a28);
            offsets.platform_task_policy = UINT64_C(0xfffffe0007ef0d88);
            // shared_region_update_task stores the 32-bit slide at +0x640 on
            // this build; the inherited +0x644 is the 27.1 slot.
            offsets.task_shared_region_slide = 0x640;
        });
        return &offsets;
    }

    /* iPhone 17 Pro (iPhone19,3 / 24A446) — community-submitted via Terminus PR #21 by @0xS4D; unverified. */
    if (target == KRWDuoRemoteCallTarget24A446ProMax) {
        static dispatch_once_t once;
        static KRWDuoRemoteCallOffsets offsets;
        dispatch_once(&once, ^{
            offsets = kKRWDuoRemoteCallOffsets24A94425;
            offsets.allproc = UINT64_C(0xfffffe000b780840);
            offsets.pid_hash_descriptor = UINT64_C(0xfffffe000b837948);
            offsets.platform_task_policy = UINT64_C(0xfffffe0007ee0d88);
        });
        return &offsets;
    }

    /* iPhone 13 Pro (iPhone14,2 / 24A446) — community-submitted via Terminus PR #22 by @WuChen33417; unverified. */
    if (target == KRWDuoRemoteCallTarget24A446H18Phone14) {
        static dispatch_once_t once;
        static KRWDuoRemoteCallOffsets offsets;
        dispatch_once(&once, ^{
            offsets = kKRWDuoRemoteCallOffsets24A94425;
            /* iPhone14,2 / 24A446 (A15, T8110).  Every value below was
             * checked in the exact kernelcache.release.iphone14 image
             * extracted from iPhone14,2_27.0.1_24A446_Restore.ipsw
             * (decoded SHA-256 d99b7719...):
             *   pid_hash_descriptor: proc_find hashes p_pid at +0x60 with
             *     0x7feb352d/0x846ca68b and loads the descriptor at
             *     0xfffffff00adb41f8;
             *   task_threads 0x400 / t_tro 0x410: thread_create stores the
             *     thread_ro pointer at +0x410 and links task+0x50 with
             *     thread+0x400/+0x408;
             *   control_port 0x448, ipc_active 0x42b, ast 0x42c:
             *     thread_create's PACDA store and ipc_active bit update;
             *   ctid 0x4e8, mutex 0x438: lck_mtx fast path stores the
             *     current thread's ctid from tpidr_el1+0x4e8 into the
             *     target mutex at +0x438;
             *   mach_exc 0x3b0/0x3b4/0x3b8/0x3c0: the four consecutive
             *     stores in the guard AST path.
             * p_comm is at +0x55c and the 32-byte p_name at +0x56d; use
             * p_comm (always populated, 17 bytes) rather than p_name.
             * allproc: no direct allproc consumer was found in this cache;
             * keep it zero and use the verified PID hash path.  The
             * by-name fallback therefore requires --rc-target-pid. */
            offsets.allproc = 0;
            offsets.pid_hash_descriptor = UINT64_C(0xfffffff00adb41f8);
            offsets.platform_task_policy = 0;
            offsets.proc_pid_hash_link = 0xa0;
            offsets.proc_pid = 0x60;
            offsets.proc_name = 0x55c;
            offsets.proc_task = 0;
            offsets.task_itk_space = 0x310;
            offsets.thread_control_port = 0x448;
            offsets.thread_t_tro = 0x410;
            offsets.thread_task_threads = 0x400;
            offsets.thread_mutex_lck_mtx_data = 0x438;
            offsets.thread_ctid = 0x4e8;
            offsets.thread_ipc_active = 0x42b;
            offsets.thread_ast = 0x42c;
            offsets.thread_size = 0x5d0;
            offsets.thread_zone_element_size = 0x7d0;
            offsets.thread_mach_exc_os_reason = 0x3b0;
            offsets.thread_mach_exc_type = 0x3b4;
            offsets.thread_mach_exc_code = 0x3b8;
            offsets.thread_mach_exc_subcode = 0x3c0;
            if (TerminusResolvedAllproc) offsets.allproc = TerminusResolvedAllproc;
            if (TerminusResolvedPidHashDescriptor) offsets.pid_hash_descriptor = TerminusResolvedPidHashDescriptor;
            if (TerminusResolvedPlatformTaskPolicy) offsets.platform_task_policy = TerminusResolvedPlatformTaskPolicy;
        });
        if (TerminusResolvedProcTaskOffset) {
            offsets.proc_task = TerminusResolvedProcTaskOffset;
        }
        if (TerminusResolvedThreadTROOffset) {
            offsets.thread_t_tro = TerminusResolvedThreadTROOffset;
        }
        if (TerminusResolvedThreadROTaskOffset) {
            offsets.thread_ro_task = TerminusResolvedThreadROTaskOffset;
        }
        return &offsets;
    }

    /* iPhone 17 (iPhone18,3 / 24B156) — community-submitted via Terminus
     * PR #34 by @Dolos311; validated by its author, not run with Cyanide. */
    if (target == KRWDuoRemoteCallTarget24B156H18_3) {
        static dispatch_once_t once;
        static KRWDuoRemoteCallOffsets offsets;
        dispatch_once(&once, ^{
            // Exact-build layout, checked against the iPhone18,3/24B156
            // kernelcache and validated on device by the PR author.
            offsets = kKRWDuoRemoteCallOffsets24A94425;
            offsets.allproc = UINT64_C(0xfffffe000b868940);
            offsets.pid_hash_descriptor = UINT64_C(0xfffffe000b91f7f8);
            offsets.platform_task_policy = UINT64_C(0xfffffe0007ebd600);
            // shared_region_update_task stores the 32-bit slide at +0x640
            // on this build; the inherited +0x644 reads zero.
            offsets.task_shared_region_slide = 0x640;
            offsets.thread_control_port = 0x458;
            offsets.thread_t_tro = 0x420;
            offsets.thread_task_threads = 0x410;
            offsets.thread_mutex_lck_mtx_data = 0x448;
            offsets.thread_ctid = 0x4f8;
            offsets.thread_ipc_active = 0x43b;
            offsets.thread_ast = 0x43c;
            offsets.thread_size = 0x5e0;
            offsets.thread_zone_element_size = 0x7e0;
            offsets.thread_mach_exc_os_reason = 0x3c0;
            offsets.thread_mach_exc_type = 0x3c4;
            offsets.thread_mach_exc_code = 0x3c8;
            offsets.thread_mach_exc_subcode = 0x3d0;
        });
        return &offsets;
    }

    /* iPhone Air (iPhone18,4 / 24B156) — from RomashkaTea/Fluidity PR #4,
     * whose author ran SpringBoard animation changes on the phone with these
     * values; not run with Cyanide. rcfinder, ported from iPhone18,3 / 24B156
     * on Apple's exact kernelcache (sha256 d2847124...), gives the same three
     * globals and the same thread and task fields. */
    if (target == KRWDuoRemoteCallTarget24B156H18Air) {
        static dispatch_once_t once;
        static KRWDuoRemoteCallOffsets offsets;
        dispatch_once(&once, ^{
            offsets = kKRWDuoRemoteCallOffsets24A94425;
            offsets.allproc = UINT64_C(0xfffffe000b854940);
            offsets.pid_hash_descriptor = UINT64_C(0xfffffe000b90b7f8);
            offsets.platform_task_policy = UINT64_C(0xfffffe0007eb9600);
            offsets.task_shared_region_slide = 0x640;
            offsets.thread_control_port = 0x458;
            offsets.thread_t_tro = 0x420;
            offsets.thread_task_threads = 0x410;
            offsets.thread_mutex_lck_mtx_data = 0x448;
            offsets.thread_ctid = 0x4f8;
            offsets.thread_ipc_active = 0x43b;
            offsets.thread_ast = 0x43c;
            offsets.thread_size = 0x5e0;
            offsets.thread_zone_element_size = 0x7e0;
            offsets.thread_mach_exc_os_reason = 0x3c0;
            offsets.thread_mach_exc_type = 0x3c4;
            offsets.thread_mach_exc_code = 0x3c8;
            offsets.thread_mach_exc_subcode = 0x3d0;
        });
        return &offsets;
    }
    return NULL;
}

/* Existing call sites use both address-of and direct-member forms. */
#define kKRWDuoRemoteCallOffsetsCurrent \
    (*KRWDuoRemoteCallOffsetsForCurrentTarget())

#endif
