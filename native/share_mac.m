// The link to the relay, with the Mac's own networking, so proxies and certificates are its business.
#import <Foundation/Foundation.h>
#include "cc_native.h"
#include "share.h"
#include <errno.h>
#include <fcntl.h>
#include <spawn.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>

@interface CCLink : NSObject <NSURLSessionWebSocketDelegate>
@property(nonatomic) NSURLSession *session;
@property(nonatomic) NSURLSessionWebSocketTask *task;
@property(nonatomic) NSMutableArray<NSData *> *inbox;
@property(nonatomic) int32_t state;
@property(nonatomic) int sending;
@end

// Guards g_link and everything in it: the calls come from the window's thread, the news from the session's.
static NSObject *g_guard;
static CCLink *g_link;
static id g_awake;

static NSObject *guard(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{ g_guard = [NSObject new]; });
    return g_guard;
}

@implementation CCLink
- (void)listen {
    __weak CCLink *me = self;
    [self.task receiveMessageWithCompletionHandler:^(NSURLSessionWebSocketMessage *m, NSError *error) {
        CCLink *link = me;
        if (!link || error) return; // didCompleteWithError says so too
        NSData *text = [m.string dataUsingEncoding:NSUTF8StringEncoding];
        @synchronized(guard()) { if (text && link.inbox.count < 256) [link.inbox addObject:text]; }
        [link listen];
    }];
}
- (void)end:(int32_t)state {
    @synchronized(guard()) { if (self.state < CC_LINK_LOST) self.state = state; }
    [self.session finishTasksAndInvalidate];
}
- (void)URLSession:(NSURLSession *)s webSocketTask:(NSURLSessionWebSocketTask *)t didOpenWithProtocol:(NSString *)p {
    @synchronized(guard()) { self.state = CC_LINK_OPEN; }
    [self listen];
}
- (void)URLSession:(NSURLSession *)s webSocketTask:(NSURLSessionWebSocketTask *)t didCloseWithCode:(NSURLSessionWebSocketCloseCode)code reason:(NSData *)reason {
    [self end:(NSInteger)code == 4000 ? CC_LINK_REPLACED : CC_LINK_LOST];
}
- (void)URLSession:(NSURLSession *)s task:(NSURLSessionTask *)t didCompleteWithError:(NSError *)error {
    NSHTTPURLResponse *r = (NSHTTPURLResponse *)t.response;
    BOOL refused = [r isKindOfClass:NSHTTPURLResponse.class] && (r.statusCode == 403 || r.statusCode == 404);
    [self end:refused ? CC_LINK_REFUSED : CC_LINK_LOST];
}
@end

void cc_link_open(const uint8_t *url, size_t url_len, const uint8_t *key, size_t key_len) {
    cc_link_close(0);
    NSString *u = [[NSString alloc] initWithBytes:url length:url_len encoding:NSUTF8StringEncoding];
    NSString *k = [[NSString alloc] initWithBytes:key length:key_len encoding:NSUTF8StringEncoding];
    CCLink *link = [CCLink new];
    link.inbox = [NSMutableArray new];
    link.state = CC_LINK_CONNECTING;
    NSURL *at = u ? [NSURL URLWithString:u] : nil;
    if (!at || !k || !([at.scheme isEqual:@"wss"] || [at.scheme isEqual:@"ws"])) link.state = CC_LINK_REFUSED;
    else {
        NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:at];
        [r setValue:[@"Bearer " stringByAppendingString:k] forHTTPHeaderField:@"Authorization"];
        NSURLSessionConfiguration *c = NSURLSessionConfiguration.ephemeralSessionConfiguration;
        c.timeoutIntervalForRequest = 60; // without a word from the other side; "ping" goes every 20 s
        c.waitsForConnectivity = NO;
        NSOperationQueue *q = [NSOperationQueue new];
        q.maxConcurrentOperationCount = 1;
        link.session = [NSURLSession sessionWithConfiguration:c delegate:link delegateQueue:q];
        link.task = [link.session webSocketTaskWithRequest:r];
        link.task.maximumMessageSize = 64 * 1024;
        [link.task resume];
    }
    @synchronized(guard()) { g_link = link; }
}

int32_t cc_link_state(void) {
    @synchronized(guard()) { return g_link ? g_link.state : CC_LINK_OFF; }
}

int32_t cc_link_send(const uint8_t *text, size_t len) {
    CCLink *link;
    @synchronized(guard()) {
        link = g_link;
        // On a line this slow the text would only fall further behind. A new link starts from now.
        if (!link || link.state != CC_LINK_OPEN || link.sending > 200) return -1;
        link.sending++;
    }
    NSString *s = [[NSString alloc] initWithBytes:text length:len encoding:NSUTF8StringEncoding];
    if (!s) { @synchronized(guard()) { link.sending--; } return -1; }
    [link.task sendMessage:[[NSURLSessionWebSocketMessage alloc] initWithString:s] completionHandler:^(NSError *error) {
        (void)error; // the session's delegate hears about it
        @synchronized(guard()) { link.sending--; }
    }];
    return 0;
}

int64_t cc_link_next(uint8_t *out, size_t cap) {
    @synchronized(guard()) {
        while (g_link.inbox.count) {
            NSData *d = g_link.inbox.firstObject;
            [g_link.inbox removeObjectAtIndex:0];
            if (d.length > cap) continue;
            memcpy(out, d.bytes, d.length);
            return (int64_t)d.length;
        }
    }
    return -1;
}

void cc_link_close(int32_t wait_ms) {
    CCLink *link;
    @synchronized(guard()) { link = g_link; g_link = nil; }
    if (!link) return;
    for (int32_t t = 0; t < wait_ms; t += 10) {
        @synchronized(guard()) { if (!link.sending || link.state != CC_LINK_OPEN) break; }
        [NSThread sleepForTimeInterval:0.01];
    }
    [link.task cancelWithCloseCode:NSURLSessionWebSocketCloseCodeNormalClosure reason:nil];
    [link.session finishTasksAndInvalidate];
}

void cc_stay_awake(int32_t on) {
    if (on && !g_awake) g_awake = [NSProcessInfo.processInfo beginActivityWithOptions:NSActivityUserInitiated | NSActivityIdleSystemSleepDisabled reason:@"Sharing captions"];
    if (!on && g_awake) { [NSProcessInfo.processInfo endActivity:g_awake]; g_awake = nil; }
}

// ---- the tunnel ----

extern char **environ;
static int g_hold = -1, g_hear = -1; // our ends: while `g_hold` is open the tunnel may run, and `g_hear` is what it says

// Runs cloudflared and ends it a second after the app lets go of standard input, which also happens
// when the app crashes. An open link to this computer must not be left behind.
static const char WATCH[] =
    "exec 3<&0\n"
    "\"$0\" \"$@\" 3<&- </dev/null & p=$!\n"
    "{ cat <&3; sleep 1; kill -9 $p; } >/dev/null 2>&1 & w=$!\n"
    "exec 3<&- </dev/null\n"
    "wait $p\n"
    "kill $w\n";

size_t cc_tunnel_tool(uint8_t *out, size_t cap) {
    // The one that comes with the app, then one that somebody installed.
    char own[1024];
    size_t dir = cc_exe_dir((uint8_t *)own, sizeof own - 32);
    if (dir) {
        strcpy(own + dir, "/../Helpers/cloudflared");
        size_t n = strlen(own);
        if (n <= cap && !access(own, X_OK)) { memcpy(out, own, n); return n; }
    }
    static const char *const places[] = {"/opt/homebrew/bin/cloudflared", "/usr/local/bin/cloudflared", "/opt/local/bin/cloudflared"};
    for (size_t i = 0; i < sizeof places / sizeof *places; i++) {
        size_t n = strlen(places[i]);
        if (n <= cap && !access(places[i], X_OK)) { memcpy(out, places[i], n); return n; }
    }
    return 0;
}

int32_t cc_tunnel_start(const uint8_t *tool, size_t tool_len, int32_t port) {
    cc_tunnel_stop();
    char path[1024], url[40];
    if (!tool_len || tool_len >= sizeof path || port <= 0) return -1;
    memcpy(path, tool, tool_len);
    path[tool_len] = 0;
    snprintf(url, sizeof url, "http://127.0.0.1:%d", port);
    int hold[2], hear[2];
    if (pipe(hold)) return -1;
    if (pipe(hear)) { close(hold[0]); close(hold[1]); return -1; }
    // The app's ends stay with the app: a copy in another program would keep the tunnel open.
    fcntl(hold[1], F_SETFD, FD_CLOEXEC);
    fcntl(hear[0], F_SETFD, FD_CLOEXEC);
    fcntl(hear[0], F_SETFL, O_NONBLOCK);

    // Settings somebody made for a tunnel of their own must not change this one.
    static char *env[512];
    size_t n = 0;
    for (char **e = environ; *e && n < 511; e++) if (strncmp(*e, "TUNNEL_", 7)) env[n++] = *e;
    env[n] = NULL;
    char *const args[] = {"sh", "-c", (char *)WATCH, path, "tunnel", "--config", "/dev/null", "--no-autoupdate", "--url", url, NULL};

    posix_spawn_file_actions_t files;
    posix_spawnattr_t how;
    posix_spawn_file_actions_init(&files);
    posix_spawn_file_actions_adddup2(&files, hold[0], 0);
    posix_spawn_file_actions_adddup2(&files, hear[1], 1);
    posix_spawn_file_actions_adddup2(&files, hear[1], 2);
    posix_spawnattr_init(&how);
    // Its own group, so that Ctrl+C in a terminal ends the app first. Nothing else of the app is passed on.
    posix_spawnattr_setflags(&how, POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETPGROUP);
    pid_t pid = 0;
    int failed = posix_spawn(&pid, "/bin/sh", &files, &how, args, env);
    posix_spawn_file_actions_destroy(&files);
    posix_spawnattr_destroy(&how);
    close(hold[0]);
    close(hear[1]);
    if (failed) { close(hold[1]); close(hear[0]); return -1; }
    g_hold = hold[1];
    g_hear = hear[0];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{ while (waitpid(pid, NULL, 0) < 0 && errno == EINTR) {} });
    return 0;
}

int64_t cc_tunnel_read(uint8_t *out, size_t cap) {
    if (g_hear < 0) return -2;
    ssize_t n = read(g_hear, out, cap);
    if (n < 0) return errno == EAGAIN || errno == EINTR ? -1 : -2;
    for (ssize_t i = 0; i < n; i++) if (out[i] > 126) out[i] = '?';
    return n ? n : -2;
}

void cc_tunnel_stop(void) {
    if (g_hold >= 0) close(g_hold);
    if (g_hear >= 0) close(g_hear);
    g_hold = g_hear = -1;
}
