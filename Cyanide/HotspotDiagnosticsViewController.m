#import "HotspotDiagnosticsViewController.h"

#import "LogTextView.h"
#import <math.h>

static const NSTimeInterval kCNDiagnosticsTimeout = 10.0;
static const NSUInteger kCNDiagnosticsMaxBytes = 4 * 1024 * 1024;

static NSArray<NSDictionary *> *CNDiagnosticsEndpoints(void)
{
    static NSArray<NSDictionary *> *endpoints;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        endpoints = @[
            @{ @"title": @"Cloudflare",
               @"url": @"https://speed.cloudflare.com/__down?bytes=6000000" },
            @{ @"title": @"CacheFly",
               @"url": @"https://cachefly.cachefly.net/10mb.test" },
            @{ @"title": @"OVHcloud",
               @"url": @"https://proof.ovh.net/files/10Mb.dat" },
        ];
    });
    return endpoints;
}

typedef void (^CNDiagnosticsCompletion)(BOOL ok,
                                        BOOL timedOut,
                                        double mbps,
                                        NSUInteger bytes,
                                        NSTimeInterval seconds,
                                        NSInteger statusCode,
                                        NSString * _Nullable detail);

/// Counts bytes as they arrive instead of buffering the whole response. This
/// keeps a test bounded even when a server ignores our Range header.
@interface CNHotspotSpeedProbe : NSObject <NSURLSessionDataDelegate, NSURLSessionTaskDelegate>
@property (nonatomic, strong, nullable) NSURLSession *session;
@property (nonatomic, strong, nullable) NSURLSessionDataTask *task;
@property (nonatomic, strong) NSDate *startDate;
@property (nonatomic, copy, nullable) CNDiagnosticsCompletion completion;
@property (nonatomic, assign) NSUInteger bytes;
@property (nonatomic, assign) NSUInteger maxBytes;
@property (nonatomic, assign) NSInteger statusCode;
@property (atomic, assign) BOOL timedOut;
@property (atomic, assign) BOOL sizeCapped;
@property (atomic, assign) BOOL cancelRequested;
@property (atomic, assign) BOOL invalidResponse;
@property (atomic, assign) BOOL completed;
@end

@implementation CNHotspotSpeedProbe

- (void)startWithURL:(NSURL *)url
             timeout:(NSTimeInterval)timeout
            maxBytes:(NSUInteger)maxBytes
          completion:(CNDiagnosticsCompletion)completion
{
    self.completion = completion;
    self.maxBytes = maxBytes;
    self.startDate = [NSDate date];

    NSURLSessionConfiguration *configuration = [NSURLSessionConfiguration ephemeralSessionConfiguration];
    configuration.URLCache = nil;
    configuration.requestCachePolicy = NSURLRequestReloadIgnoringLocalAndRemoteCacheData;
    configuration.timeoutIntervalForRequest = timeout + 2.0;
    configuration.timeoutIntervalForResource = timeout + 2.0;
    configuration.HTTPMaximumConnectionsPerHost = 1;

    NSOperationQueue *queue = [[NSOperationQueue alloc] init];
    queue.maxConcurrentOperationCount = 1;
    queue.name = @"cyanide.hotspot.diagnostics";
    self.session = [NSURLSession sessionWithConfiguration:configuration
                                                  delegate:self
                                             delegateQueue:queue];

    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url
                                                           cachePolicy:NSURLRequestReloadIgnoringLocalAndRemoteCacheData
                                                       timeoutInterval:timeout + 2.0];
    request.HTTPMethod = @"GET";
    [request setValue:@"identity" forHTTPHeaderField:@"Accept-Encoding"];
    [request setValue:[NSString stringWithFormat:@"bytes=0-%lu", (unsigned long)(maxBytes - 1)]
   forHTTPHeaderField:@"Range"];

    self.task = [self.session dataTaskWithRequest:request];
    [self.task resume];

    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(timeout * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        typeof(self) me = weakSelf;
        if (!me || me.completed) return;
        me.timedOut = YES;
        [me.task cancel];
    });
}

- (void)cancel
{
    self.cancelRequested = YES;
    [self.task cancel];
}

- (void)finishWithError:(nullable NSError *)error
{
    if (self.completed) return;
    self.completed = YES;

    NSTimeInterval seconds = -[self.startDate timeIntervalSinceNow];
    if (!isfinite(seconds) || seconds < 0.05) seconds = 0.05;

    BOOL wasTimedOut = self.timedOut;
    BOOL partial = wasTimedOut || self.sizeCapped;
    BOOL ok = (self.bytes > 0) && !self.invalidResponse && !self.cancelRequested;
    if (error != nil && !partial) ok = NO;

    double mbps = 0.0;
    if (ok) {
        mbps = ((double)self.bytes * 8.0 / 1000000.0) / seconds;
    }

    NSURLSession *session = self.session;
    self.session = nil;
    self.task = nil;
    [session invalidateAndCancel];

    CNDiagnosticsCompletion completion = self.completion;
    self.completion = nil;
    if (!completion) return;

    NSString *detail = nil;
    if (!ok) {
        if (self.cancelRequested) {
            detail = @"Stopped";
        } else if (self.invalidResponse) {
            detail = [NSString stringWithFormat:@"HTTP %ld", (long)self.statusCode];
        } else if (wasTimedOut) {
            detail = @"Timed out";
        } else if (error != nil) {
            detail = error.localizedDescription ?: @"Network error";
        } else if (self.bytes == 0) {
            detail = @"No data received";
        } else {
            detail = @"Test failed";
        }
    }

    dispatch_async(dispatch_get_main_queue(), ^{
        completion(ok, wasTimedOut, mbps, self.bytes, seconds, self.statusCode, detail);
    });
}

- (void)URLSession:(NSURLSession *)session
          dataTask:(NSURLSessionDataTask *)dataTask
didReceiveResponse:(NSURLResponse *)response
 completionHandler:(void (^)(NSURLSessionResponseDisposition))completionHandler
{
    (void)session;
    (void)dataTask;
    if ([response isKindOfClass:[NSHTTPURLResponse class]]) {
        self.statusCode = ((NSHTTPURLResponse *)response).statusCode;
        if (self.statusCode != 200 && self.statusCode != 206) {
            self.invalidResponse = YES;
            completionHandler(NSURLSessionResponseCancel);
            [self finishWithError:[NSError errorWithDomain:NSURLErrorDomain
                                                       code:NSURLErrorBadServerResponse
                                                   userInfo:@{ NSLocalizedDescriptionKey: [NSString stringWithFormat:@"HTTP %ld", (long)self.statusCode] }]];
            return;
        }
    }
    completionHandler(NSURLSessionResponseAllow);
}

- (void)URLSession:(NSURLSession *)session
          dataTask:(NSURLSessionDataTask *)dataTask
    didReceiveData:(NSData *)data
{
    (void)session;
    (void)dataTask;
    self.bytes += data.length;
    if (self.bytes >= self.maxBytes) {
        self.sizeCapped = YES;
        [self.task cancel];
    }
}

- (void)URLSession:(NSURLSession *)session
              task:(NSURLSessionTask *)task
didCompleteWithError:(nullable NSError *)error
{
    (void)session;
    (void)task;
    if (self.completed) return;

    BOOL partial = self.timedOut || self.sizeCapped;
    if (error != nil && !partial) {
        [self finishWithError:error];
    } else {
        [self finishWithError:nil];
    }
}

@end

@interface HotspotDiagnosticsViewController ()
@property (nonatomic, assign) int32_t initialTTL;
@property (nonatomic, assign) int32_t initialHopLimit;
@property (nonatomic, assign) BOOL autoApplyOn;
@property (nonatomic, copy) NSString *profileName;
@property (nonatomic, strong) NSMutableArray<NSMutableDictionary *> *results;
@property (nonatomic, assign) NSInteger runningIndex;
@property (nonatomic, strong, nullable) CNHotspotSpeedProbe *probe;
@property (nonatomic, assign) BOOL testing;
@property (nonatomic, assign) BOOL stopped;
@property (nonatomic, strong) UIButton *runButton;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UITextView *resultsView;
@end

@implementation HotspotDiagnosticsViewController

- (instancetype)initWithIPv4TTL:(int32_t)ttl
                    ipv6HopLimit:(int32_t)hopLimit
                     autoApplyOn:(BOOL)autoApplyOn
                     profileName:(NSString *)profileName
{
    self = [super initWithNibName:nil bundle:nil];
    if (!self) return nil;
    _initialTTL = ttl;
    _initialHopLimit = hopLimit;
    _autoApplyOn = autoApplyOn;
    _profileName = [profileName copy];
    _results = [NSMutableArray array];
    return self;
}

- (void)viewDidLoad
{
    [super viewDidLoad];
    self.title = @"Hotspot Diagnostics";
    self.view.backgroundColor = [UIColor systemGroupedBackgroundColor];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
        initWithBarButtonSystemItem:UIBarButtonSystemItemDone
                             target:self
                             action:@selector(doneTapped)];

    UIButton *runButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [runButton setTitle:@"Run iPhone-only tests" forState:UIControlStateNormal];
    runButton.titleLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
    runButton.backgroundColor = [UIColor systemBlueColor];
    [runButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    runButton.layer.cornerRadius = 10.0;
    [runButton addTarget:self action:@selector(runButtonTapped) forControlEvents:UIControlEventTouchUpInside];
    runButton.translatesAutoresizingMaskIntoConstraints = NO;
    [runButton.heightAnchor constraintEqualToConstant:46.0].active = YES;
    self.runButton = runButton;

    UILabel *statusLabel = [[UILabel alloc] init];
    statusLabel.numberOfLines = 0;
    statusLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    statusLabel.textColor = [UIColor secondaryLabelColor];
    statusLabel.text = @"Ready. Turn Personal Hotspot off for the phone-only baseline.";
    statusLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.statusLabel = statusLabel;

    UITextView *resultsView = [[UITextView alloc] init];
    resultsView.editable = NO;
    resultsView.selectable = YES;
    resultsView.alwaysBounceVertical = YES;
    resultsView.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    resultsView.layer.cornerRadius = 12.0;
    resultsView.textContainerInset = UIEdgeInsetsMake(14.0, 12.0, 14.0, 12.0);
    resultsView.font = [UIFont monospacedSystemFontOfSize:12.0 weight:UIFontWeightRegular];
    resultsView.textColor = [UIColor labelColor];
    resultsView.translatesAutoresizingMaskIntoConstraints = NO;
    self.resultsView = resultsView;

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[runButton, statusLabel, resultsView]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 10.0;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:stack];

    UILayoutGuide *guide = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [stack.topAnchor constraintEqualToAnchor:guide.topAnchor constant:14.0],
        [stack.leadingAnchor constraintEqualToAnchor:guide.leadingAnchor constant:16.0],
        [stack.trailingAnchor constraintEqualToAnchor:guide.trailingAnchor constant:-16.0],
        [stack.bottomAnchor constraintEqualToAnchor:guide.bottomAnchor constant:-12.0],
        [resultsView.heightAnchor constraintGreaterThanOrEqualToConstant:220.0],
    ]];

    [self buildInitialResults];
    [self renderResults];
    log_user("[DIAG] Hotspot diagnostics opened. profile=%s ipv4_ttl=%d ipv6_hlim=%d auto_apply=%s\n",
             self.profileName.UTF8String ?: "(unknown)", self.initialTTL, self.initialHopLimit,
             self.autoApplyOn ? "on" : "off");
    log_user("[DIAG] Setup: phone-side throughput only; the app cannot observe a tethered client's traffic. Scope: default IPv4 TTL / IPv6 hop limit, not forwarded packets or DPI/QoS evasion.\n");
}

- (void)buildInitialResults
{
    [self.results removeAllObjects];
    for (NSDictionary *endpoint in CNDiagnosticsEndpoints()) {
        [self.results addObject:[@{
            @"title": endpoint[@"title"],
            @"url": endpoint[@"url"],
            @"state": @"idle",
        } mutableCopy]];
    }
}

- (void)renderResults
{
    NSMutableString *text = [NSMutableString string];
    [text appendString:@"TTL state at open\n"];
    [text appendFormat:@"  Profile:       %@\n", self.profileName];
    [text appendFormat:@"  IPv4 TTL:      %d\n", self.initialTTL];
    [text appendFormat:@"  IPv6 Hop Limit:%d\n", self.initialHopLimit];
    [text appendFormat:@"  Auto-apply:    %@\n\n", self.autoApplyOn ? @"On" : @"Off"];

    [text appendString:@"Phone-only baseline (4 MB Range request per host)\n"];
    for (NSUInteger i = 0; i < self.results.count; i++) {
        NSMutableDictionary *result = self.results[i];
        NSString *state = result[@"state"];
        [text appendFormat:@"%lu. %@\n", (unsigned long)(i + 1), result[@"title"]];
        if ([state isEqualToString:@"idle"]) {
            [text appendString:@"   Not run\n"];
        } else if ([state isEqualToString:@"running"]) {
            [text appendString:@"   Running...\n"];
        } else if ([state isEqualToString:@"done"]) {
            [text appendFormat:@"   %@\n", result[@"summary"]];
        } else {
            [text appendFormat:@"   Failed: %@\n", result[@"detail"] ?: @"unknown error"];
        }
        [text appendFormat:@"   %@\n\n", result[@"url"]];
    }

    [text appendString:@"Tethering comparison\n"];
    [text appendString:@"  This app measures only the iPhone's own connection. It cannot see,\n"];
    [text appendString:@"  capture, or test a connected client's traffic.\n\n"];
    [text appendString:@"  For the tether side, turn Personal Hotspot on, connect the client,\n"];
    [text appendString:@"  and run the same hosts from that client. Compare that result with\n"];
    [text appendString:@"  the phone baseline above. If the client is much slower only when\n"];
    [text appendString:@"  tethered, the carrier may be treating tagged tether traffic\n"];
    [text appendString:@"  differently; this screen cannot by itself prove why.\n\n"];

    [text appendString:@"Scope and limits\n"];
    [text appendString:@"  The TTL setting changes only the kernel defaults for locally\n"];
    [text appendString:@"  generated IPv4 and IPv6 packets. It does not rewrite forwarded\n"];
    [text appendString:@"  tethered packets or intermediate ICMP errors, and it does not\n"];
    [text appendString:@"  defeat DPI, QoS, or plan-level prioritization.\n\n"];
    [text appendString:@"  HTTPS test endpoints: speed.cloudflare.com, cachefly.cachefly.net,\n"];
    [text appendString:@"  proof.ovh.net. Tests stop at 4 MB or 10 seconds.\n"];

    self.resultsView.text = text;
}

- (void)runButtonTapped
{
    if (self.testing) {
        [self stopTesting];
        return;
    }
    [self startTesting];
}

- (void)startTesting
{
    [self buildInitialResults];
    self.runningIndex = 0;
    self.stopped = NO;
    self.testing = YES;
    self.runButton.backgroundColor = [UIColor systemRedColor];
    [self.runButton setTitle:@"Stop tests" forState:UIControlStateNormal];
    self.statusLabel.text = @"Testing the iPhone's own connection...";
    [self renderResults];
    log_user("[DIAG] Phone-only test started. profile=%s ipv4_ttl=%d ipv6_hlim=%d auto_apply=%s\n",
             self.profileName.UTF8String ?: "(unknown)", self.initialTTL, self.initialHopLimit,
             self.autoApplyOn ? "on" : "off");
    [self startNextProbe];
}

- (void)startNextProbe
{
    if (self.stopped) return;
    if (self.runningIndex >= (NSInteger)self.results.count) {
        self.testing = NO;
        self.probe = nil;
        self.runButton.backgroundColor = [UIColor systemBlueColor];
        [self.runButton setTitle:@"Run iPhone-only tests" forState:UIControlStateNormal];
        self.statusLabel.text = @"Phone-only tests complete.";
        [self renderResults];
        log_user("[DIAG] Phone-only test finished.\n");
        return;
    }

    NSMutableDictionary *result = self.results[(NSUInteger)self.runningIndex];
    NSURL *url = [NSURL URLWithString:result[@"url"]];
    if (!url) {
        result[@"state"] = @"failed";
        result[@"detail"] = @"Invalid URL";
        self.runningIndex++;
        [self startNextProbe];
        return;
    }

    result[@"state"] = @"running";
    [self renderResults];
    self.statusLabel.text = [NSString stringWithFormat:@"Testing %@ over HTTPS...", result[@"title"]];

    CNHotspotSpeedProbe *probe = [[CNHotspotSpeedProbe alloc] init];
    self.probe = probe;
    __weak typeof(self) weakSelf = self;
    [probe startWithURL:url
                timeout:kCNDiagnosticsTimeout
               maxBytes:kCNDiagnosticsMaxBytes
             completion:^(BOOL ok, BOOL timedOut, double mbps, NSUInteger bytes, NSTimeInterval seconds, NSInteger statusCode, NSString *detail) {
        typeof(self) me = weakSelf;
        if (!me) return;
        if (me.probe == probe) me.probe = nil;
        if (me.stopped || !me.testing) return;

        NSMutableDictionary *row = me.results[(NSUInteger)me.runningIndex];
        if (ok) {
            row[@"state"] = @"done";
            row[@"summary"] = [NSString stringWithFormat:@"%.2f Mbps  (%.2f MB in %.2f s, HTTP %ld%@)",
                               mbps, (double)bytes / 1048576.0, seconds, (long)statusCode,
                               timedOut ? @", 10 s cap" : @""];
            log_user("[DIAG] phone %s ok mbps=%.2f bytes=%lu seconds=%.2f status=%ld timedOut=%s\n",
                     [row[@"title"] UTF8String], mbps, (unsigned long)bytes, seconds, (long)statusCode,
                     timedOut ? "yes" : "no");
        } else {
            row[@"state"] = @"failed";
            row[@"detail"] = detail ?: @"Test failed";
            log_user("[DIAG] phone %s failed detail=%s bytes=%lu status=%ld\n",
                     [row[@"title"] UTF8String], (detail ?: @"unknown").UTF8String,
                     (unsigned long)bytes, (long)statusCode);
        }
        me.runningIndex++;
        [me startNextProbe];
    }];
}

- (void)stopTesting
{
    if (!self.testing) return;
    self.stopped = YES;
    self.testing = NO;
    if (self.runningIndex < (NSInteger)self.results.count) {
        NSMutableDictionary *row = self.results[(NSUInteger)self.runningIndex];
        if ([row[@"state"] isEqualToString:@"running"]) {
            row[@"state"] = @"failed";
            row[@"detail"] = @"Stopped";
        }
    }
    CNHotspotSpeedProbe *probe = self.probe;
    self.probe = nil;
    [probe cancel];
    self.runButton.backgroundColor = [UIColor systemBlueColor];
    [self.runButton setTitle:@"Run iPhone-only tests" forState:UIControlStateNormal];
    self.statusLabel.text = @"Stopped.";
    [self renderResults];
}

- (void)doneTapped
{
    if (self.testing) [self stopTesting];
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)viewWillDisappear:(BOOL)animated
{
    [super viewWillDisappear:animated];
    if (self.testing) [self stopTesting];
}

- (void)dealloc
{
    [self.probe cancel];
}

@end
