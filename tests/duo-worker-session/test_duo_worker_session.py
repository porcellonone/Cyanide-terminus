#!/usr/bin/env python3
"""Issue #399: sequential Duo sessions must fail closed with visible logs and
bounded waits instead of stalling silently until Cyanide is force-quit.

Compiles the real RCDuoWorkerIOConnect / Close / Abort and
krw_duo_general_session_start_for_process / stop bodies against local socket
servers and simulated session threads (timeouts scaled down in source text
with exact-match assertions so tests finish in seconds).
"""
import pathlib
import re
import subprocess
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
KRW = ROOT / "Cyanide/terminus/sources/krw"
SELFTEST = (ROOT / "Cyanide/kexploit/terminus_duo_selftest.m").read_text()
WORKER = (KRW / "duo_worker_io.m").read_text()
WORKER_H = (KRW / "duo_worker_io.h").read_text()
DUO = (KRW / "duo_milestone.m").read_text()

WORKER_IO_TYPEDEF = re.search(
    r"typedef struct \{\s*int fd;.*?\} RCDuoWorkerIO;", WORKER_H, re.S)[0]


def cut_fn(src, signature):
    i = src.index(signature)
    j = src.index("\n}\n", i) + 3
    return src[i:j]


def compile_and_run(source, tmp, timeout=40):
    path = pathlib.Path(tmp, "harness.m")
    path.write_text(source)
    exe = pathlib.Path(tmp, "harness")
    subprocess.run(
        ["clang", "-w", "-fobjc-arc", "-O0", "-framework", "Foundation",
         str(path), "-o", str(exe)],
        check=True,
    )
    return subprocess.run([str(exe)], capture_output=True, text=True,
                          timeout=timeout)


WORKER_CLOSE_SRC = (
    cut_fn(WORKER, "void RCDuoWorkerIOClose(RCDuoWorkerIO *io)") + "\n" +
    cut_fn(WORKER, "void RCDuoWorkerIOAbort(RCDuoWorkerIO *io)")
)
WORKER_CLOSE_MAIN = r"""
static int exchangeCalls = 0, endCalls = 0;
static BOOL RCIOExchange(RCDuoWorkerIO *io, RCDuoWorkerOp op,
                         uint64_t a, uint64_t v, void *out, size_t len,
                         int32_t *st, NSError **err) {
    (void)io; (void)a; (void)v; (void)out; (void)len; (void)st; (void)err;
    exchangeCalls++;
    return YES;
}
static BOOL RCDuoWorkerIOReadSessionEnd(RCDuoWorkerIO *io, NSError **error) {
    (void)error;
    endCalls++;
    io->readSessionActive = 0;
    return YES;
}
static int peerSeesEOF(int fd) {
    struct pollfd pfd = {.fd = fd, .events = POLLIN};
    if (poll(&pfd, 1, 1000) != 1) return -1;
    char b[8];
    ssize_t n = recv(fd, b, sizeof(b), 0);
    return n == 0 ? 1 : 0;
}
int main(void) {
    int bad = 0;
    // Dirty struct: Close must not exchange or hang, must close and zero all fields.
    int fds[2];
    if (socketpair(AF_UNIX, SOCK_STREAM, 0, fds) != 0) return 100;
    RCDuoWorkerIO io = {.fd = fds[0], .sequence = 42, .pendingScriptSequence = 7,
                        .postWakeScriptSequence = 3, .readSessionActive = 1,
                        .slide = 1, .base = 2};
    exchangeCalls = endCalls = 0;
    RCDuoWorkerIOClose(&io);
    if (io.fd != -1 || io.pendingScriptSequence != 0 || io.postWakeScriptSequence != 0 ||
        io.readSessionActive != 0 || io.sequence != 0) bad |= 1;
    if (exchangeCalls != 0 || endCalls != 0) bad |= 2;
    if (peerSeesEOF(fds[1]) != 1) bad |= 4;
    close(fds[1]);

    // Clean idle close still ends read session and sends OpClose.
    if (socketpair(AF_UNIX, SOCK_STREAM, 0, fds) != 0) return 101;
    io = (RCDuoWorkerIO){.fd = fds[0], .sequence = 5, .readSessionActive = 1};
    exchangeCalls = endCalls = 0;
    RCDuoWorkerIOClose(&io);
    if (exchangeCalls != 1 || endCalls != 1 || io.fd != -1) bad |= 8;
    if (peerSeesEOF(fds[1]) != 1) bad |= 16;
    close(fds[1]);

    // Abort on quarantined/pending socket with non-reading peer must never block
    // on writes and must wake peer immediately.
    if (socketpair(AF_UNIX, SOCK_STREAM, 0, fds) != 0) return 102;
    io = (RCDuoWorkerIO){.fd = fds[0], .pendingScriptSequence = 99, .readSessionActive = 1};
    uint64_t start = clock_gettime_nsec_np(CLOCK_MONOTONIC);
    RCDuoWorkerIOAbort(&io);
    uint64_t ms = (clock_gettime_nsec_np(CLOCK_MONOTONIC) - start) / 1000000ULL;
    if (io.fd != -1 || io.pendingScriptSequence != 0 || ms > 500) bad |= 32;
    if (peerSeesEOF(fds[1]) != 1) bad |= 64;
    close(fds[1]);
    printf("close/abort socket checks bad=0x%x\n", bad);
    return bad ? 1 : 0;
}
"""

CONNECT_WIRE_TYPEDEFS = (
    re.search(r"typedef struct \{\s*uint64_t magic;\s*uint8_t token\[16\][^}]*\} RCDuoWorkerHello;",
              WORKER, re.S)[0] + "\n" +
    re.search(r"typedef struct \{\s*uint64_t magic;\s*uint64_t slide;[^}]*\} RCDuoWorkerHelloReply;",
              WORKER, re.S)[0]
)
CONNECT_CONSTANTS = "\n".join(re.findall(
    r"static const (?:uint16_t|uint64_t|unsigned) (?:kDuoWorkerIOPort|kDuoWorkerIOMagic|kRCDuoWorkerSocketTimeoutSeconds) = [^;]+;",
    WORKER))
CONNECT_FUNCS = "\n".join([
    cut_fn(WORKER, "static NSError *RCIOError(NSInteger code, NSString *message)"),
    cut_fn(WORKER, "void RCDuoWorkerIOSetLogSink(RCDuoWorkerLogSink sink)"),
    cut_fn(WORKER, "static void RCIOLifecycleLog(const char *fmt, ...)"),
    cut_fn(WORKER, "void RCDuoWorkerIOPrepareLocalToken(void)"),
    cut_fn(WORKER, "static BOOL RCIOParseToken(uint8_t token[16])"),
    cut_fn(WORKER, "static uint64_t RCIOMonotonicMilliseconds(void)"),
    cut_fn(WORKER, "static BOOL RCIOTransferTimedNonblocking("),
    cut_fn(WORKER, "static void RCIOSetSocketOptions(int fd)"),
    cut_fn(WORKER, "static struct sockaddr_in RCIOAddress(void)"),
    cut_fn(WORKER, "BOOL RCDuoWorkerIOServerExited(void)"),
])
connect_body = cut_fn(WORKER, "BOOL RCDuoWorkerIOConnect(")
assert "gRCDuoLocalTokenEnabled ? 45000 : 180000" in connect_body
connect_body = connect_body.replace("gRCDuoLocalTokenEnabled ? 45000 : 180000",
                                    "gRCDuoLocalTokenEnabled ? 2500 : 2500")
CONNECT_GLOBALS = """
typedef struct { uint64_t kernelSlide; uint64_t kernelBase; } KRWInfo;
typedef void (*RCDuoWorkerLogSink)(const char *line);
static NSString * const RCDuoWorkerIOErrorDomain = @"test.duo.worker";
static uint8_t gRCDuoLocalToken[16];
static BOOL gRCDuoLocalTokenEnabled;
static RCDuoWorkerLogSink gRCDuoWorkerLogSink;
static _Atomic int gRCDuoWorkerServingClient;
static _Atomic BOOL gRCDuoWorkerServerExited;
#define KRWStatusOK 0
static BOOL krw_duo_remotecall_milestone_is_supported(void) { return YES; }
static BOOL krw_is_ready(void) { return YES; }
static KRWInfo krw_info(void) { KRWInfo i = {0x12345678ULL, 0xfffffff000000000ULL}; return i; }
""" + WORKER_IO_TYPEDEF + "\n"

CONNECT_MAIN = r"""
static NSMutableArray<NSString *> *gSinkLines;
static void sinkCallback(const char *line) {
    [gSinkLines addObject:[NSString stringWithUTF8String:line]];
}
static int serverFD = -1;
static BOOL sinkHas(NSString *needle) {
    for (NSString *l in gSinkLines) if ([l containsString:needle]) return YES;
    return NO;
}
static int recvFull(int fd, void *buf, size_t size) {
    size_t done = 0;
    while (done < size) {
        ssize_t n = recv(fd, (char *)buf + done, size - done, 0);
        if (n <= 0) return 0;
        done += (size_t)n;
    }
    return 1;
}
static void *serverMain(void *arg) {
    (void)arg;
    int reuse = 1;
    setsockopt(serverFD, SOL_SOCKET, SO_REUSEADDR, &reuse, sizeof(reuse));
    struct sockaddr_in addr = {0};
    addr.sin_len = sizeof(addr);
    addr.sin_family = AF_INET;
    addr.sin_port = htons(47193);
    addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    if (bind(serverFD, (struct sockaddr *)&addr, sizeof(addr)) != 0 ||
        listen(serverFD, 4) != 0) {
        printf("server bind/listen failed errno=%d\n", errno);
        exit(2);
    }
    // Connection 1: read hello and drop it without replying (server busy /
    // reinit race on a sequential reconnect).
    int c1 = accept(serverFD, NULL, NULL);
    RCDuoWorkerHello h1 = {0};
    if (c1 < 0 || !recvFull(c1, &h1, sizeof(h1))) exit(3);
    close(c1);
    // Connection 2: complete handshake normally.
    int c2 = accept(serverFD, NULL, NULL);
    RCDuoWorkerHello h2 = {0};
    if (c2 < 0 || !recvFull(c2, &h2, sizeof(h2))) exit(4);
    RCDuoWorkerHelloReply reply = {
        .magic = kDuoWorkerIOMagic, .slide = h2.slide, .base = h2.base,
        .status = 0, .reserved = 0,
    };
    send(c2, &reply, sizeof(reply), 0);
    usleep(400000);
    close(c2);
    return NULL;
}
static _Atomic BOOL gExpiredFlag;

int main(void) { @autoreleasepool {
    int bad = 0;
    gSinkLines = [NSMutableArray array];
    RCDuoWorkerIOSetLogSink(sinkCallback);
    RCDuoWorkerIOPrepareLocalToken();

    // 1. First handshake dropped by server -> client retries and succeeds.
    serverFD = socket(AF_INET, SOCK_STREAM, 0);
    pthread_t srv;
    pthread_create(&srv, NULL, serverMain, NULL);
    usleep(100000);
    RCDuoWorkerIO io = {.fd = -1};
    NSError *err = nil;
    uint64_t t0 = RCIOMonotonicMilliseconds();
    BOOL ok = RCDuoWorkerIOConnect(&io, NULL, &err);
    uint64_t dt = RCIOMonotonicMilliseconds() - t0;
    pthread_join(srv, NULL);
    close(serverFD);
    serverFD = -1;
    if (io.fd >= 0) close(io.fd);
    if (!ok || dt > 5000 || !sinkHas(@"connect_start") ||
        !sinkHas(@"connected=1 attempt=2") || !sinkHas(@"handshake retry=1")) {
        printf("FAIL scenario1 ok=%d dt=%llu err=%s logs=%s\n", ok, dt,
               err.localizedDescription.UTF8String,
               [gSinkLines componentsJoinedByString:@" | "].UTF8String);
        bad |= 1;
    }

    // 2. Nobody listening: bounded by local budget (~2.5s scaled), never silent.
    [gSinkLines removeAllObjects];
    t0 = RCIOMonotonicMilliseconds();
    ok = RCDuoWorkerIOConnect(&io, NULL, &err);
    dt = RCIOMonotonicMilliseconds() - t0;
    if (ok || dt < 2000 || dt > 6000 || err.code != 7 ||
        ![err.localizedDescription containsString:@"did not accept"] ||
        !sinkHas(@"connect_timeout")) {
        printf("FAIL scenario2 ok=%d dt=%llu err=%s\n", ok, dt,
               err.localizedDescription.UTF8String);
        bad |= 2;
    }

    // 3. Expiry flag cancels promptly instead of waiting the budget.
    atomic_store(&gExpiredFlag, NO);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 300 * NSEC_PER_MSEC),
                   dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
        atomic_store(&gExpiredFlag, YES);
    });
    t0 = RCIOMonotonicMilliseconds();
    ok = RCDuoWorkerIOConnect(&io, &gExpiredFlag, &err);
    dt = RCIOMonotonicMilliseconds() - t0;
    if (ok || dt > 1800 || err.code != 8) {
        printf("FAIL scenario3 ok=%d dt=%llu err=%s\n", ok, dt,
               err.localizedDescription.UTF8String);
        bad |= 4;
    }

    // 4. Server exited flag aborts immediately without burning connect budget.
    atomic_store(&gRCDuoWorkerServerExited, YES);
    t0 = RCIOMonotonicMilliseconds();
    ok = RCDuoWorkerIOConnect(&io, NULL, &err);
    dt = RCIOMonotonicMilliseconds() - t0;
    atomic_store(&gRCDuoWorkerServerExited, NO);
    if (ok || dt > 1500 || ![err.localizedDescription containsString:@"Duo worker exited"]) {
        printf("FAIL scenario4 ok=%d dt=%llu err=%s\n", ok, dt,
               err.localizedDescription.UTF8String);
        bad |= 8;
    }

    printf("worker connect checks done bad=%d\n", bad);
    return bad ? 1 : 0;
} }
"""

GENERAL_ENUM_TYPEDEF = (
    "typedef enum { RCDuoGeneralCommandNone = 0 } RCDuoGeneralCommandKind;\n" +
    re.search(r"typedef struct \{\s*pthread_mutex_t apiMutex;.*?\} RCDuoGeneralSessionState;",
              DUO, re.S)[0]
)
general_block = DUO[DUO.index("enum {\n    kRCDuoGeneralStartTimeoutSeconds"):
                    DUO.index("BOOL krw_duo_general_session_active(void)")]
for old, new in [
    ("kRCDuoGeneralStartTimeoutSeconds = 90,", "kRCDuoGeneralStartTimeoutSeconds = 2,"),
    ("kRCDuoGeneralStartLogIntervalSeconds = 15,", "kRCDuoGeneralStartLogIntervalSeconds = 1,"),
    ("kRCDuoGeneralStopTimeoutSeconds = 20,", "kRCDuoGeneralStopTimeoutSeconds = 1,"),
]:
    assert old in general_block, old
    general_block = general_block.replace(old, new)

GENERAL_PREFIX = r"""
#import <pthread.h>
#import <stdarg.h>
#import <stdatomic.h>
#import <time.h>
typedef void (^krw_log_block_t)(NSString *line);
static NSString * const KRWDuoRCErrorDomain = @"test.duo.general";
static NSError *RCError(NSInteger code, NSString *message) {
    return [NSError errorWithDomain:KRWDuoRCErrorDomain code:code
                          userInfo:@{NSLocalizedDescriptionKey: message}];
}
static NSMutableArray<NSString *> *gLogs;
static void RCLog(krw_log_block_t logger, NSString *format, ...) {
    va_list args;
    va_start(args, format);
    NSString *line = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    [gLogs addObject:line];
    if (logger) logger(line);
}
static BOOL KRWDuoRemoteCallOffsetsEffective(void) { return YES; }
static RCDuoGeneralSessionState gRCDuoGeneral;
static pthread_once_t gRCDuoGeneralInitOnce = PTHREAD_ONCE_INIT;
static __strong krw_log_block_t gRCDuoGeneralLogger;
static _Atomic BOOL gRCDuoGeneralStartStalled;
static volatile int gThreadMode;
BOOL krw_duo_general_session_start_for_process(const char *processName,
                                               krw_log_block_t logger,
                                               NSError **error);
""" + "\n" + cut_fn(DUO, "static void RCDuoGeneralInitOnce(void)") + "\n" + \
    cut_fn(DUO, "static void RCDuoGeneralStoreErrorLocked(int code, NSError *error)") + "\n" + r"""
// Stand-in for RCDuoGeneralThreadMain (which calls RCRunDuoRemoteCall).
// Mirrors its state publication on exit, including start_stalled clear.
static void *RCDuoGeneralThreadMain(void *argument) {
    (void)argument;
    int mode = gThreadMode;
    if (mode == 2) {
        // Wedged before ready for 6s, then unwinds cleanly.
        sleep(6);
        pthread_mutex_lock(&gRCDuoGeneral.mutex);
        gRCDuoGeneral.failed = YES;
        RCDuoGeneralStoreErrorLocked(194, RCError(194, @"late failure"));
    } else {
        pthread_mutex_lock(&gRCDuoGeneral.mutex);
        gRCDuoGeneral.ready = YES;
        gRCDuoGeneral.everReady = YES;
        gRCDuoGeneral.active = YES;
        gRCDuoGeneral.failed = NO;
        gRCDuoGeneral.stop = NO;
        pthread_cond_broadcast(&gRCDuoGeneral.cond);
        while (!gRCDuoGeneral.stop)
            pthread_cond_wait(&gRCDuoGeneral.cond, &gRCDuoGeneral.mutex);
        pthread_mutex_unlock(&gRCDuoGeneral.mutex);
        if (mode == 3) sleep(5);  // ignores stop inside cleanup for 5s
        pthread_mutex_lock(&gRCDuoGeneral.mutex);
    }
    atomic_store(&gRCDuoGeneralStartStalled, NO);
    gRCDuoGeneral.threadStarted = NO;
    gRCDuoGeneral.active = NO;
    gRCDuoGeneral.ready = NO;
    pthread_cond_broadcast(&gRCDuoGeneral.cond);
    pthread_mutex_unlock(&gRCDuoGeneral.mutex);
    return NULL;
}
"""

GENERAL_MAIN = r"""
static uint64_t msNow(void) {
    return clock_gettime_nsec_np(CLOCK_MONOTONIC) / 1000000ULL;
}
static int logsContain(NSString *needle) {
    for (NSString *l in gLogs) if ([l containsString:needle]) return 1;
    return 0;
}
static int waitStalledClear(uint64_t budgetMs) {
    uint64_t start = msNow();
    while (msNow() - start < budgetMs) {
        if (!krw_duo_general_session_start_stalled()) return 1;
        usleep(50000);
    }
    return !krw_duo_general_session_start_stalled();
}

int main(void) { @autoreleasepool {
    int bad = 0;
    gLogs = [NSMutableArray array];
    krw_log_block_t logger = ^(NSString *line) { (void)line; };
    NSError *err = nil;

    // 1. Healthy session still starts and stops quickly.
    gThreadMode = 1;
    uint64_t t0 = msNow();
    BOOL ok = krw_duo_general_session_start(logger, &err);
    uint64_t dt = msNow() - t0;
    if (!ok || dt > 1500) { printf("FAIL healthy start dt=%llu\n", dt); bad |= 1; }
    t0 = msNow();
    krw_duo_general_session_stop();
    if (msNow() - t0 > 1500) bad |= 2;

    // 2. Thread never reaches ready: bounded timeout (2s scaled), start_stalled set,
    //    apiMutex released (immediate second start rejected fast, stop not stuck).
    gThreadMode = 2;
    [gLogs removeAllObjects];
    t0 = msNow();
    ok = krw_duo_general_session_start(logger, &err);
    dt = msNow() - t0;
    if (ok || dt < 1700 || dt > 4500 || err.code != 237 ||
        !krw_duo_general_session_start_stalled() ||
        !logsContain(@"RC DUO START waiting for ready elapsed_s=") ||
        !logsContain(@"RC DUO START timeout=1")) {
        printf("FAIL hung start ok=%d dt=%llu code=%ld\n", ok, dt, (long)err.code);
        bad |= 4;
    }
    t0 = msNow();
    ok = krw_duo_general_session_start(logger, &err);
    uint64_t secondDt = msNow() - t0;
    if (ok || err.code != 190 || secondDt > 200) {
        printf("FAIL concurrent spawn guard dt=%llu code=%ld\n", secondDt, (long)err.code);
        bad |= 8;
    }
    t0 = msNow();
    krw_duo_general_session_stop();
    dt = msNow() - t0;
    if (dt > 2500 || !krw_duo_general_session_start_stalled()) {
        printf("FAIL bounded stop during start hang dt=%llu stalled=%d\n",
               dt, krw_duo_general_session_start_stalled());
        bad |= 16;
    }
    // Thread finishes its 6s hang and exits; flag clears without manual reset.
    if (!waitStalledClear(8000)) bad |= 32;

    // 3. Thread reached ready once, then hangs in cleanup ignoring stop:
    //    stop() must not pthread_join forever.
    gThreadMode = 3;
    err = nil;
    if (!krw_duo_general_session_start(logger, &err)) bad |= 64;
    t0 = msNow();
    krw_duo_general_session_stop();
    dt = msNow() - t0;
    if (dt < 800 || dt > 2500 || !krw_duo_general_session_start_stalled()) {
        printf("FAIL bounded stop on stuck cleanup dt=%llu stalled=%d\n",
               dt, krw_duo_general_session_start_stalled());
        bad |= 128;
    }
    if (!waitStalledClear(9000)) bad |= 256;

    printf("general session bounded wait checks done bad=0x%x\n", bad);
    return bad ? 1 : 0;
} }
"""


class DuoWorkerSessionTests(unittest.TestCase):
    def test_close_and_abort_real_sockets(self):
        src = (
            "#import <Foundation/Foundation.h>\n"
            "#import <stdatomic.h>\n"
            "#import <poll.h>\n"
            "#import <sys/socket.h>\n"
            "#import <time.h>\n"
            "#import <unistd.h>\n"
            "#include <string.h>\n" +
            "typedef NS_ENUM(uint32_t, RCDuoWorkerOp) { RCDuoWorkerOpClose = 5 };\n" +
            WORKER_IO_TYPEDEF + "\n" +
            "static BOOL RCIOExchange(RCDuoWorkerIO *, RCDuoWorkerOp, uint64_t, uint64_t, void *, size_t, int32_t *, NSError **);\n"
            "static BOOL RCDuoWorkerIOReadSessionEnd(RCDuoWorkerIO *, NSError **);\n" +
            WORKER_CLOSE_SRC + "\n" + WORKER_CLOSE_MAIN
        )
        with tempfile.TemporaryDirectory() as tmp:
            r = compile_and_run(src, tmp, timeout=20)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertIn("bad=0x0", r.stdout)

    def test_connect_retry_budget_expiry_and_server_exit(self):
        src = (
            "#import <Foundation/Foundation.h>\n"
            "#import <arpa/inet.h>\n"
            "#import <errno.h>\n"
            "#import <netinet/in.h>\n"
            "#import <pthread.h>\n"
            "#import <stdatomic.h>\n"
            "#import <sys/socket.h>\n"
            "#import <time.h>\n"
            "#import <unistd.h>\n" +
            CONNECT_GLOBALS +
            CONNECT_WIRE_TYPEDEFS + "\n" +
            CONNECT_CONSTANTS + "\n" +
            CONNECT_FUNCS + "\n" +
            connect_body + "\n" +
            CONNECT_MAIN
        )
        with tempfile.TemporaryDirectory() as tmp:
            r = compile_and_run(src, tmp, timeout=30)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertIn("worker connect checks done bad=0", r.stdout)

    def test_general_session_bounded_start_and_stop(self):
        src = (
            "#import <Foundation/Foundation.h>\n"
            "#import <unistd.h>\n" +
            GENERAL_ENUM_TYPEDEF + "\n" +
            GENERAL_PREFIX + "\n" +
            general_block + "\n" +
            GENERAL_MAIN
        )
        with tempfile.TemporaryDirectory() as tmp:
            r = compile_and_run(src, tmp, timeout=45)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertIn("general session bounded wait checks done bad=0x0", r.stdout)

    def test_default_logger_hides_per_call_lines(self):
        start = SELFTEST.index("static BOOL TerminusDuoSessionLineIsNotable(")
        end = SELFTEST.index("static void TerminusDuoCloseWorkerSocket(")
        src = ("#import <Foundation/Foundation.h>\n"
               "typedef void (^krw_log_block_t)(NSString *line);\n" + SELFTEST[start:end] + r"""
int main(void) { @autoreleasepool {
    krw_log_block_t log = TerminusDuoSessionLoggerOrDefault(nil);
    NSString *in = [[NSString alloc] initWithData:[NSFileHandle.fileHandleWithStandardInput readDataToEndOfFile]
                                         encoding:NSUTF8StringEncoding];
    for (NSString *l in [in componentsSeparatedByString:@"\n"]) if (l.length) log(l);
} return 0; }
""")
        call = [
            "RC DUO IO phase=transport-quiesce state=begin label=state-reply-general-session:call-name timeout_ms=45000",
            "RC DUO IO phase=transport-quiesce state=done label=state-reply-general-session:call-name",
            "RC DUO STATE_REPLY phase=general-session:call-name policy=mach-exception-bit-clear options=0x1",
            "RC DUO CALL call=general-session:call-name mode=no-ptrauth function=0x1 return=0x0 exception=1 code1=0x401 valid=1",
            "RC DUO GENERAL_CMD kind=call-name name=free bytes=0 ok=1 dispatches=3 total_ms=0.4",
        ]
        wait = "RC DUO START waiting for ready elapsed_s=15"
        bad = "RC DUO IO phase=transport-quiesce state=failed label=x error=closed"
        with tempfile.TemporaryDirectory() as tmp:
            m, exe = pathlib.Path(tmp) / "t.m", pathlib.Path(tmp) / "t"
            m.write_text(src)
            subprocess.run(["clang", "-fobjc-arc", "-framework", "Foundation", str(m), "-o", str(exe)], check=True)
            run = lambda lines: subprocess.run([str(exe)], input="\n".join(lines), text=True,
                                               capture_output=True, check=True).stdout.splitlines()
            self.assertEqual(run(call * 50), [])
            # A wait or a failure also says what came right before it.
            self.assertEqual(run(call + [wait, bad] + call), [call[-1], wait, bad])

    def test_source_wiring_and_no_fd_leaks(self):
        # Worker lifecycle events reach log_write through printf in selftest.
        self.assertIn("RCDuoWorkerIOSetLogSink(TerminusDuoWorkerLogSink)", SELFTEST)
        self.assertIn("printf(\"[DUO-WORKER] %s\\n\", line)", SELFTEST)
        # Default logger forwards problems and waits to shareable log (not no-op).
        self.assertIn("TerminusDuoSessionLoggerOrDefault(logger)", SELFTEST)
        self.assertIn("printf(\"%s\\n\", line.UTF8String)", SELFTEST)
        for head in ("BOOL TerminusDuoGeneralSessionStartWithLogger(",
                     "BOOL TerminusDuoGeneralSessionStartForProcessWithLogger("):
            body = cut_fn(SELFTEST, head)
            self.assertIn("TerminusDuoSessionLoggerOrDefault(logger)", body)
            self.assertNotIn("(void)line;", body)
        # UsedUp refuses to stack sessions over quarantined/stalled worker.
        used = cut_fn(SELFTEST, "BOOL TerminusDuoSessionUsedUp(void)")
        self.assertIn("krw_duo_general_session_start_stalled()", used)
        # Stop and failure paths close or abort the socket, never just fd = -1.
        stop = cut_fn(SELFTEST, "void TerminusDuoGeneralSessionStop(void)")
        self.assertIn("TerminusDuoCloseWorkerSocket(", stop)
        self.assertNotIn("RCDuoWorkerIOQuiesce(", stop)
        close_helper = cut_fn(
            SELFTEST, "static void TerminusDuoCloseWorkerSocket(BOOL quarantined)")
        self.assertIn("RCDuoWorkerIOAbort(&gTerminusDuoGeneralIO)", close_helper)
        self.assertIn("RCDuoWorkerIOClose(&gTerminusDuoGeneralIO)", close_helper)
        # Server closes client before running final_quiesce and resets serving flag.
        serve = cut_fn(WORKER, "static void RCIOServeConnection(")
        self.assertLess(serve.index("close(client);\n    int sessionEnd"),
                        serve.index("final_quiesce=%d"))
        self.assertIn("atomic_store(&gRCDuoWorkerServingClient, 0);", serve)
        # Start/stop use timed waits with deadline checks, never bare join on timeout.
        start_fn = cut_fn(DUO, "BOOL krw_duo_general_session_start_for_process(")
        self.assertIn("pthread_cond_timedwait(", start_fn)
        self.assertIn("atomic_store(&gRCDuoGeneralStartStalled, YES);", start_fn)
        timeout_branch = start_fn[start_fn.index("if (timedOut) {"):]
        timeout_branch = timeout_branch[:timeout_branch.index("\n    }")]
        self.assertNotIn("pthread_join", timeout_branch)


if __name__ == "__main__":
    unittest.main(verbosity=2)
