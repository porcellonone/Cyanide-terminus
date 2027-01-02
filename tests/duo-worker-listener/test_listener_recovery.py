#!/usr/bin/env python3
"""RCDuoWorkerIOServer must recreate its listener after accept() fails.

The device repro is: start a Duo worker, background Cyanide for ten minutes,
return, and start another run without closing the app. iOS can invalidate the
listening fd during that suspension; the old loop kept calling accept() on the
dead fd and logged errno 53 every 100 ms forever.

This test compiles the real RCIOOpenListener / RCDuoWorkerIOServer bodies with
scripted sockets so the failure burst, listener recreation, retry limit, and
log suppression are deterministic.
"""
import pathlib
import re
import subprocess
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
KRW = ROOT / "Cyanide/terminus/sources/krw"
WORKER = (KRW / "duo_worker_io.m").read_text()
LISTENER_CONSTANTS = "\n".join(re.findall(
    r"static const unsigned (?:kRCDuoWorkerListenerMaxRetries|"
    r"kRCDuoWorkerListenerRetryDelayUs) = [^;]+;", WORKER))


def cut_fn(src, signature):
    i = src.index(signature)
    j = src.index("\n}\n", i) + 3
    return src[i:j]


HARNESS = r'''
#include <arpa/inet.h>
#include <errno.h>
#include <netinet/in.h>
#include <stdarg.h>
#include <stdbool.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/select.h>
#include <sys/socket.h>
#include <unistd.h>

typedef bool BOOL;
#define YES true
#define NO false
#define nil NULL
#define KRWStatusOK 0

typedef struct { uint64_t slide; uint64_t base; } KRWInfo;

static _Atomic BOOL gRCDuoWorkerServerExited;
static char gLog[4096];
static int gMode, gSocketCalls, gBindCalls, gListenCalls, gCloseCalls;
static int gAcceptCalls, gSelectCalls, gServeCalls, gSleepCalls;
static int gNextFd = 100;

static void test_log(const char *fmt, ...) {
    char line[512];
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(line, sizeof(line), fmt, ap);
    va_end(ap);
    strncat(gLog, line, sizeof(gLog) - strlen(gLog) - 2);
    strncat(gLog, "\n", sizeof(gLog) - strlen(gLog) - 1);
}
static int count_log(const char *needle) {
    int n = 0;
    const char *p = gLog;
    while ((p = strstr(p, needle)) != NULL) { ++n; ++p; }
    return n;
}
static struct sockaddr_in RCIOAddress(void) {
    struct sockaddr_in address = {0};
    address.sin_len = sizeof(address);
    address.sin_family = AF_INET;
    address.sin_port = htons(47193);
    address.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    return address;
}
static int test_socket(int domain, int type, int protocol) {
    (void)domain; (void)type; (void)protocol;
    ++gSocketCalls;
    return gNextFd++;
}
static int test_setsockopt(int fd, int level, int option,
                           const void *value, socklen_t length) {
    (void)fd; (void)level; (void)option; (void)value; (void)length;
    return 0;
}
static int test_bind(int fd, const struct sockaddr *address, socklen_t length) {
    (void)fd; (void)address; (void)length;
    ++gBindCalls;
    return 0;
}
static int test_listen(int fd, int backlog) {
    (void)fd; (void)backlog;
    ++gListenCalls;
    return 0;
}
static int test_close(int fd) { (void)fd; ++gCloseCalls; return 0; }
static int test_select(int nfds, fd_set *rfds, fd_set *wfds, fd_set *efds,
                       struct timeval *timeout) {
    (void)nfds; (void)rfds; (void)wfds; (void)efds; (void)timeout;
    ++gSelectCalls;
    return 1;
}
static int test_usleep(useconds_t usec) {
    (void)usec;
    ++gSleepCalls;
    return 0;
}
static int test_accept(int fd, struct sockaddr *address, socklen_t *length) {
    (void)fd; (void)address; (void)length;
    ++gAcceptCalls;
    if (gMode == 1) {
        // EINTR must not invalidate the listener.
        if (gAcceptCalls == 1) { errno = EINTR; return -1; }
        if (gAcceptCalls == 2) return 90;
        errno = EINVAL;
        return -1;
    }
    if (gAcceptCalls == 1) { errno = EBADF; return -1; }
    if (gAcceptCalls == 2) { errno = ECONNABORTED; return -1; }
    if (gAcceptCalls == 3) return 90;
    errno = EINVAL;
    return -1;
}

static bool RCIOParseToken(uint8_t token[16]) {
    memset(token, 1, 16);
    return true;
}
static bool krw_duo_remotecall_milestone_is_supported(void) { return true; }
static int krw_init(void *unused) { (void)unused; return KRWStatusOK; }
static KRWInfo krw_info(void) { return (KRWInfo){0, 0}; }
static bool krw_is_ready(void) { return true; }
static int RCIOServeConnection(int client, uint8_t token[16], KRWInfo info) {
    (void)client; (void)token; (void)info;
    ++gServeCalls;
    return 0;
}

#define socket test_socket
#define setsockopt test_setsockopt
#define bind test_bind
#define listen test_listen
#define close test_close
#define select test_select
#define accept test_accept
#define usleep test_usleep
#define RCIOLifecycleLog test_log

''' + cut_fn(WORKER, "static int RCIOOpenListener(void)") + "\n" + \
    LISTENER_CONSTANTS + "\n" + \
    cut_fn(WORKER, "void RCDuoWorkerIOServer(void)") + r'''

int main(int argc, char **argv) {
    gMode = argc > 1 ? atoi(argv[1]) : 0;
    memset(gLog, 0, sizeof(gLog));
    RCDuoWorkerIOServer();
    printf("socket=%d bind=%d listen=%d accept=%d serve=%d close=%d sleep=%d\n",
           gSocketCalls, gBindCalls, gListenCalls, gAcceptCalls, gServeCalls,
           gCloseCalls, gSleepCalls);
    printf("log9=%d log53=%d log22=%d limit=%d exited=%d\n",
           count_log("accept_errno=9"), count_log("accept_errno=53"),
           count_log("accept_errno=22"), count_log("server_relisten_limit="),
           atomic_load(&gRCDuoWorkerServerExited) ? 1 : 0);
    return 0;
}
'''


class DuoWorkerListenerTests(unittest.TestCase):
    def run_mode(self, mode):
        with tempfile.TemporaryDirectory() as tmp:
            src = pathlib.Path(tmp, "harness.c")
            exe = pathlib.Path(tmp, "harness")
            src.write_text(HARNESS)
            subprocess.run(["clang", "-w", "-std=c11", str(src), "-o", str(exe)],
                           check=True)
            r = subprocess.run([str(exe), str(mode)], capture_output=True,
                               text=True, timeout=20)
            self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
            return dict(line.split("=") for line in r.stdout.split()
                        if "=" in line)

    def test_relisten_after_bad_fd_and_limit_retries(self):
        values = self.run_mode(0)
        # Initial listener + two reconnects after EBADF/ECONNABORTED, then five
        # retries after the next failure burst.
        self.assertEqual(values["socket"], "8")
        self.assertEqual(values["bind"], "8")
        self.assertEqual(values["listen"], "8")
        self.assertEqual(values["accept"], "9")
        self.assertEqual(values["serve"], "1")
        self.assertEqual(values["close"], "8")
        self.assertEqual(values["log9"], "1")
        self.assertEqual(values["log53"], "0")
        # After a successful accept, the next burst logs its own first failure.
        self.assertEqual(values["log22"], "1")
        self.assertEqual(values["limit"], "1")
        self.assertEqual(values["exited"], "1")

    def test_eintr_does_not_recreate_listener(self):
        values = self.run_mode(1)
        # EINTR keeps the initial listener; only the final five retries recreate.
        self.assertEqual(values["socket"], "6")
        self.assertEqual(values["accept"], "8")
        self.assertEqual(values["serve"], "1")
        self.assertEqual(values["log9"], "0")
        self.assertEqual(values["log22"], "1")
        self.assertEqual(values["limit"], "1")


if __name__ == "__main__":
    unittest.main()
