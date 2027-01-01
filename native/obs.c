// A WebSocket client for one connection, to the WebSocket server in OBS. It runs in the calls themselves
// and never waits, so the window's own thread can use it. OBS is on this computer or the one beside it.
#ifndef _WIN32
#define _DARWIN_C_SOURCE
#endif
#include "share.h"
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifdef _WIN32
#include <winsock2.h>
#include <ws2tcpip.h>
typedef SOCKET sock;
typedef WSAPOLLFD pfd;
#define NO_SOCK INVALID_SOCKET
#define poll_one(p) WSAPoll(p, 1, 0)
#define shut(s) closesocket(s)
unsigned int __stdcall SystemFunction036(void *, unsigned long); // RtlGenRandom, in advapi32
static bool again(void) { int e = WSAGetLastError(); return e == WSAEWOULDBLOCK || e == WSAEINPROGRESS; }
static void random_bytes(void *p, size_t n) { SystemFunction036(p, (unsigned long)n); }
#else
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <poll.h>
#include <sys/socket.h>
#include <unistd.h>
typedef int sock;
typedef struct pollfd pfd;
#define NO_SOCK (-1)
#define poll_one(p) poll(p, 1, 0)
#define shut(s) close(s)
static bool again(void) { return errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR || errno == EINPROGRESS; }
static void random_bytes(void *p, size_t n) { arc4random_buf(p, n); }
#endif

enum { LONGEST = 64 * 1024 };  // a message, or what is waiting to go out

static sock g_s = NO_SOCK;
static int32_t g_state;
static bool g_asked;           // the request to become a WebSocket has gone out
static bool g_over;            // OBS has hung up; what it said before that can still be read
static uint8_t g_in[LONGEST + 16], g_out[LONGEST];
static size_t g_n, g_len;

static void end(int32_t state) {
    if (g_s != NO_SOCK) shut(g_s);
    g_s = NO_SOCK;
    g_n = g_len = 0;
    g_state = state;
}

static bool put(const void *p, size_t n) {
    if (g_len + n > sizeof g_out) return false;
    memcpy(g_out + g_len, p, n);
    g_len += n;
    return true;
}

static void flush(void) {
    while (g_len) {
        long n = (long)send(g_s, (const char *)g_out, (int)g_len, 0);
        if (n < 0) { if (!again()) end(CC_OBS_LOST); return; }
        memmove(g_out, g_out + n, g_len -= (size_t)n);
    }
}

// What a client sends is masked, as the standard asks.
static bool put_frame(uint8_t op, const uint8_t *p, size_t n) {
    uint8_t h[8] = {(uint8_t)(0x80 | op)};
    size_t k = 2;
    if (n > 65535 || g_len + n + 8 > sizeof g_out) return false;
    if (n < 126) h[1] = (uint8_t)(0x80 | n);
    else { h[1] = 0x80 | 126; h[2] = (uint8_t)(n >> 8); h[3] = (uint8_t)n; k = 4; }
    random_bytes(h + k, 4);
    put(h, k + 4);
    for (size_t i = 0; i < n; i++) g_out[g_len + i] = p[i] ^ h[k + i % 4];
    g_len += n;
    return true;
}

static void ask(void) {
    static const char abc[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    uint8_t r[24];
    char key[25] = {0}, h[240];
    random_bytes(r, sizeof r);
    for (int i = 0; i < 21; i++) key[i] = abc[r[i] & 63];
    key[21] = "AQgw"[r[21] & 3]; // the last of 16 bytes leaves four bits empty
    key[22] = key[23] = '=';
    int n = snprintf(h, sizeof h, "GET / HTTP/1.1\r\nHost: obs\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: %s\r\nSec-WebSocket-Version: 13\r\nSec-WebSocket-Protocol: obswebsocket.json\r\n\r\n", key);
    put(h, (size_t)n);
    g_asked = true;
}

void cc_obs_open(const uint8_t *host, size_t host_len, int32_t port) {
    end(CC_OBS_LOST);
#ifdef _WIN32
    static bool ready;
    WSADATA w;
    if (!ready && WSAStartup(MAKEWORD(2, 2), &w)) return;
    ready = true;
#endif
    char name[64];
    struct sockaddr_in a = {.sin_family = AF_INET, .sin_port = htons((uint16_t)port)};
    if (host_len == 0 || host_len >= sizeof name || port <= 0 || port > 65535) return;
    memcpy(name, host, host_len);
    name[host_len] = 0;
    // Looking up any other name could keep the window waiting.
    if (inet_pton(AF_INET, strcmp(name, "localhost") ? name : "127.0.0.1", &a.sin_addr) != 1) return;
    sock s = socket(AF_INET, SOCK_STREAM, 0);
    if (s == NO_SOCK) return;
    int on = 1;
    setsockopt(s, IPPROTO_TCP, TCP_NODELAY, (const char *)&on, sizeof on);
#ifdef _WIN32
    u_long nb = 1;
    bool ok = ioctlsocket(s, FIONBIO, &nb) == 0;
#else
    setsockopt(s, SOL_SOCKET, SO_NOSIGPIPE, &on, sizeof on);
    fcntl(s, F_SETFD, FD_CLOEXEC);
    bool ok = fcntl(s, F_SETFL, O_NONBLOCK) == 0;
#endif
    if (!ok || (connect(s, (struct sockaddr *)&a, sizeof a) && !again())) { shut(s); return; }
    g_s = s;
    g_asked = g_over = false;
    g_state = CC_OBS_CONNECTING;
}

int32_t cc_obs_state(void) {
    if (g_s == NO_SOCK) return g_state;
    if (!g_asked) {
        pfd p = {.fd = g_s, .events = POLLOUT};
        if (poll_one(&p) <= 0) return g_state;
        int bad = 0;
        socklen_t n = sizeof bad;
        if ((p.revents & (POLLERR | POLLHUP | POLLNVAL)) || getsockopt(g_s, SOL_SOCKET, SO_ERROR, (char *)&bad, &n) || bad) { end(CC_OBS_LOST); return g_state; }
        ask();
    }
    flush();
    while (g_s != NO_SOCK && g_n < LONGEST) {
        long n = (long)recv(g_s, (char *)g_in + g_n, (int)(LONGEST - g_n), 0);
        if (n > 0) { g_n += (size_t)n; continue; }
        if (n < 0 && again()) break;
        g_over = true;
        if (g_n == 0) end(CC_OBS_LOST);
        break;
    }
    if (g_state == CC_OBS_CONNECTING) {
        g_in[g_n] = 0;
        char *over = strstr((char *)g_in, "\r\n\r\n");
        if (!over) { if (g_over || g_n > 4096) end(CC_OBS_LOST); return g_state; }
        if (strncmp((char *)g_in, "HTTP/1.1 101", 12)) { end(CC_OBS_LOST); return g_state; }
        size_t used = (size_t)(over + 4 - (char *)g_in);
        memmove(g_in, g_in + used, g_n -= used);
        g_state = CC_OBS_OPEN;
    }
    return g_state;
}

int32_t cc_obs_send(const uint8_t *text, size_t len) {
    if (g_state != CC_OBS_OPEN || !put_frame(1, text, len)) return -1;
    flush();
    return 0;
}

int64_t cc_obs_next(uint8_t *out, size_t cap) {
    while (g_state == CC_OBS_OPEN && g_n >= 2) {
        uint8_t op = g_in[0] & 15;
        uint64_t len = g_in[1] & 127;
        size_t k = 2;
        if (len == 126) { if (g_n < 4) break; len = (uint64_t)g_in[2] << 8 | g_in[3]; k = 4; }
        else if (len == 127) { if (g_n < 10) break; len = 0; for (int i = 0; i < 8; i++) len = len << 8 | g_in[2 + i]; k = 10; }
        // OBS sends whole messages, never masked and never this long.
        if ((g_in[1] & 128) || !(g_in[0] & 128) || len > LONGEST - 16) { end(CC_OBS_LOST); return -1; }
        if (g_n < k + len) break;
        if (op == 8) { end(len >= 2 && g_in[k] >= 15 ? g_in[k] << 8 | g_in[k + 1] : CC_OBS_LOST); return -1; }
        if (op == 9) put_frame(10, g_in + k, (size_t)len);
        bool mine = op == 1 && len <= cap;
        if (mine) memcpy(out, g_in + k, (size_t)len);
        memmove(g_in, g_in + k + len, g_n -= k + (size_t)len);
        if (mine) return (int64_t)len;
    }
    if (g_over && g_state == CC_OBS_OPEN) end(CC_OBS_LOST);
    return -1;
}

void cc_obs_close(void) {
    if (g_state == CC_OBS_OPEN && put_frame(8, (const uint8_t *)"\x03\xe8", 2)) flush();
    end(CC_OBS_OFF);
}
