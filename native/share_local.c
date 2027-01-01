// A web server on the church's own network, with two rooms: one for people's phones, one for video
// programs such as OBS. Each has a page and a stream of captions. One thread looks after every
// connection; `cc_local_tell` hands each reader the news straight away.
#ifndef _WIN32
#define _DARWIN_C_SOURCE
#endif
#include "share.h"
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
uint64_t cc_now_ms(void);

#ifdef _WIN32
#include <winsock2.h>
#include <ws2tcpip.h>
#include <windows.h>
typedef SOCKET sock;
typedef WSAPOLLFD pfd;
#define NO_SOCK INVALID_SOCKET
#define poll_all(p, n, ms) WSAPoll(p, (ULONG)(n), ms)
#define shut(s) closesocket(s)
static bool again(void) { return WSAGetLastError() == WSAEWOULDBLOCK; }
static CRITICAL_SECTION g_lock;
static HANDLE g_thread;
static bool g_ready;
static void lock(void) { if (!g_ready) { InitializeCriticalSection(&g_lock); g_ready = true; } EnterCriticalSection(&g_lock); }
static void unlock(void) { LeaveCriticalSection(&g_lock); }
#else
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <ifaddrs.h>
#include <net/if.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <poll.h>
#include <pthread.h>
#include <sys/resource.h>
#include <sys/socket.h>
#include <unistd.h>
typedef int sock;
typedef struct pollfd pfd;
#define NO_SOCK (-1)
#define poll_all(p, n, ms) poll(p, (nfds_t)(n), ms)
#define shut(s) close(s)
static bool again(void) { return errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR; }
static pthread_mutex_t g_lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_t g_thread;
static void lock(void) { pthread_mutex_lock(&g_lock); }
static void unlock(void) { pthread_mutex_unlock(&g_lock); }
#endif

enum {
    READERS = 600,
    REQUEST = 4096,           // longest request
    BEHIND = 256 * 1024,      // a reader this far behind is dropped; its page comes back and catches up
    PATIENCE_MS = 10000,      // for a request to arrive, or a page to be taken
    BEAT_MS = 15000,          // a feed with nothing to say still shows that it is there
};

typedef struct {
    sock s;
    bool live;                // gets the captions
    bool last;                // close once everything is out
    bool tunnel;              // came through the tunnel
    bool feed;                // gets finished lines, not the captions
    int room;
    uint64_t since;
    size_t n;                 // bytes of `in`
    uint8_t in[REQUEST];
    uint8_t *out;
    size_t len, cap;          // bytes waiting in `out`
} reader;

typedef struct { uint8_t *p; size_t n; } bytes;

static reader *g_readers;
static int g_count;
static sock g_listener = NO_SOCK, g_inner = NO_SOCK;
static int g_inner_port;
static struct { char code[64]; bytes page; } g_rooms[2]; // closed while `code` is empty
static bytes g_whole;         // everything the phones have been told
static int g_port;
static bool g_on, g_stop;     // g_stop is read and written under the lock

static bool keep(bytes *b, const uint8_t *p, size_t n) {
    uint8_t *q = malloc(n ? n : 1);
    if (!q) return false;
    memcpy(q, p, n);
    free(b->p);
    *b = (bytes){q, n};
    return true;
}

// ---- one reader; call with the lock held ----

static void drop(int i) {
    shut(g_readers[i].s);
    free(g_readers[i].out);
    g_readers[i] = g_readers[--g_count];
}

// False when the reader is gone.
static bool flush(reader *r) {
    size_t at = 0;
    while (at < r->len) {
        long n = (long)send(r->s, (const char *)r->out + at, (int)(r->len - at), 0);
        if (n < 0) { if (again()) break; return false; }
        at += (size_t)n;
    }
    memmove(r->out, r->out + at, r->len - at);
    r->len -= at;
    return !(r->last && r->len == 0);
}

static bool put(reader *r, const void *p, size_t n) {
    if (r->len + n > r->cap) {
        size_t cap = (r->len + n) * 2;
        uint8_t *q = realloc(r->out, cap);
        if (!q) return false;
        r->out = q;
        r->cap = cap;
    }
    memcpy(r->out + r->len, p, n);
    r->len += n;
    return true;
}

static bool put_frame(reader *r, uint8_t op, const void *p, size_t n) {
    uint8_t h[10] = {(uint8_t)(0x80 | op)};
    size_t k = 2;
    if (n < 126) h[1] = (uint8_t)n;
    else if (n < 65536) { h[1] = 126; h[2] = (uint8_t)(n >> 8); h[3] = (uint8_t)n; k = 4; }
    else { h[1] = 127; for (int i = 0; i < 8; i++) h[2 + i] = (uint8_t)((uint64_t)n >> (56 - 8 * i)); k = 10; }
    return put(r, h, k) && put(r, p, n);
}

// ---- the WebSocket handshake ----

static uint32_t rol(uint32_t x, int n) { return x << n | x >> (32 - n); }
// SHA-1 of a message under 120 bytes, all the handshake needs.
static void sha1(const uint8_t *m, size_t n, uint8_t out[20]) {
    uint8_t b[128] = {0};
    memcpy(b, m, n);
    b[n] = 0x80;
    size_t total = n + 9 <= 64 ? 64 : 128;
    for (int i = 0; i < 8; i++) b[total - 1 - i] = (uint8_t)((uint64_t)n * 8 >> (8 * i));
    uint32_t h[5] = {0x67452301, 0xEFCDAB89, 0x98BADCFE, 0x10325476, 0xC3D2E1F0};
    for (size_t at = 0; at < total; at += 64) {
        uint32_t w[80];
        for (int i = 0; i < 16; i++) w[i] = (uint32_t)b[at + 4 * i] << 24 | (uint32_t)b[at + 4 * i + 1] << 16 | (uint32_t)b[at + 4 * i + 2] << 8 | b[at + 4 * i + 3];
        for (int i = 16; i < 80; i++) w[i] = rol(w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16], 1);
        uint32_t a = h[0], c = h[1], d = h[2], e = h[3], f = h[4];
        for (int i = 0; i < 80; i++) {
            uint32_t g = i < 20 ? (c & d) | (~c & e) : i < 40 ? c ^ d ^ e : i < 60 ? (c & d) | (c & e) | (d & e) : c ^ d ^ e;
            static const uint32_t k[4] = {0x5A827999, 0x6ED9EBA1, 0x8F1BBCDC, 0xCA62C1D6};
            uint32_t t = rol(a, 5) + g + f + k[i / 20] + w[i];
            f = e; e = d; d = rol(c, 30); c = a; a = t;
        }
        h[0] += a; h[1] += c; h[2] += d; h[3] += e; h[4] += f;
    }
    for (int i = 0; i < 20; i++) out[i] = (uint8_t)(h[i / 4] >> (24 - 8 * (i % 4)));
}

static void accept_key(const char *key, size_t n, char out[29]) {
    static const char tail[] = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11", abc[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    uint8_t m[100], d[21] = {0};
    memcpy(m, key, n);
    memcpy(m + n, tail, sizeof tail - 1);
    sha1(m, n + sizeof tail - 1, d);
    for (int i = 0; i < 7; i++) {
        uint32_t v = (uint32_t)d[3 * i] << 16 | (uint32_t)d[3 * i + 1] << 8 | d[3 * i + 2];
        for (int j = 0; j < 4; j++) out[4 * i + j] = abc[v >> (18 - 6 * j) & 63];
    }
    out[27] = '=';
    out[28] = 0;
}

static char lower(char c) { return c >= 'A' && c <= 'Z' ? (char)(c + 32) : c; }

// The value of a header in `head`, which ends in a NUL. `name` is lower case with its colon.
static const char *header(const char *head, const char *name, size_t *len) {
    for (const char *p = strstr(head, "\r\n"); p; p = strstr(p, "\r\n")) {
        p += 2;
        size_t k = 0;
        while (name[k] && lower(p[k]) == name[k]) k++;
        if (name[k]) continue;
        p += k;
        while (*p == ' ' || *p == '\t') p++;
        const char *end = strstr(p, "\r\n");
        if (!end) return NULL;
        while (end > p && (end[-1] == ' ' || end[-1] == '\t')) end--;
        *len = (size_t)(end - p);
        return p;
    }
    return NULL;
}

static bool answer(reader *r, const char *status, const char *more, const void *body, size_t n) {
    char h[640];
    int k = snprintf(h, sizeof h, "HTTP/1.1 %s\r\nContent-Length: %zu\r\nConnection: close\r\nCache-Control: no-store\r\nX-Content-Type-Options: nosniff\r\n%s\r\n", status, n, more);
    r->last = true;
    return put(r, h, (size_t)k) && put(r, body, n);
}

// Answers the request once all of it is here. False = drop the reader.
static bool request(reader *r) {
    r->in[r->n] = 0;
    char *head = (char *)r->in, *end = strstr(head, "\r\n\r\n");
    if (!end) return r->n < REQUEST - 1;
    end[2] = 0;
    char path[96];
    static const char lost[] = "This link is not complete.";
    size_t k = 0;
    if (strncmp(head, "GET /", 5)) return answer(r, "405 Method Not Allowed", "", "", 0);
    for (const char *p = head + 5; *p && *p != ' ' && *p != '?' && k < sizeof path - 1;) path[k++] = *p++;
    path[k] = 0;
    int room = -1;
    size_t c = 0, kn = 0;
    // The tunnel leads to the phones' page only.
    for (int i = 0; i < (r->tunnel ? 1 : 2) && room < 0; i++) {
        c = strlen(g_rooms[i].code);
        if (c && !strncmp(path, g_rooms[i].code, c) && (!path[c] || path[c] == '/')) room = i;
    }
    if (room < 0) return answer(r, "404 Not Found", "Content-Type: text/plain\r\n", lost, sizeof lost - 1);
    r->room = room;
    if (!path[c]) {
        return answer(r, "200 OK",
            "Content-Type: text/html; charset=utf-8\r\nReferrer-Policy: no-referrer\r\nX-Robots-Tag: noindex\r\n"
            "Content-Security-Policy: default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; connect-src 'self' ws:; base-uri 'none'; form-action 'none'; frame-ancestors 'none'\r\n",
            g_rooms[room].page.p, g_rooms[room].page.n);
    }
    if (room == 1 && !strcmp(path + c, "/feed")) {
        // Server-sent events. A web page from anywhere may read them, once it knows the address.
        static const char hello[] = "HTTP/1.1 200 OK\r\nContent-Type: text/event-stream; charset=utf-8\r\nCache-Control: no-store\r\nAccess-Control-Allow-Origin: *\r\nConnection: close\r\n\r\n:\n\n";
        r->live = r->feed = true;
        r->n = 0;
        return put(r, hello, sizeof hello - 1);
    }
    const char *key = header(head, "sec-websocket-key:", &kn);
    if (room != 0 || strcmp(path + c, "/live") || !key || kn == 0 || kn > 60) return answer(r, "404 Not Found", "Content-Type: text/plain\r\n", lost, sizeof lost - 1);
    char accept[29], h[200];
    accept_key(key, kn, accept);
    int n = snprintf(h, sizeof h, "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: %s\r\n\r\n", accept);
    r->live = true;
    size_t used = (size_t)(end + 4 - head);
    r->n -= used;
    memmove(r->in, r->in + used, r->n);
    return put(r, h, (size_t)n) && put_frame(r, 1, g_whole.p, g_whole.n);
}

// What a page sends: "ping" now and then, and goodbye. Everything else is ignored or ends it.
static bool frames(reader *r) {
    size_t at = 0;
    bool ok = true;
    while (ok && r->n - at >= 6) {
        uint8_t *f = r->in + at, op = f[0] & 15;
        size_t len = f[1] & 127;
        if (!(f[1] & 128) || len > 125) return false;
        if (r->n - at < 6 + len) break;
        for (size_t i = 0; i < len; i++) f[6 + i] ^= f[2 + i % 4];
        if (op == 8) { r->last = true; ok = put_frame(r, 8, f + 6, len >= 2 ? 2 : 0); at = r->n; break; }
        if (op == 9) ok = put_frame(r, 10, f + 6, len);
        if (op == 1 && len == 4 && !memcmp(f + 6, "ping", 4)) ok = put_frame(r, 1, "pong", 4);
        at += 6 + len;
    }
    r->n -= at;
    memmove(r->in, r->in + at, r->n);
    return ok;
}

static bool receive(reader *r) {
    for (;;) {
        long n = (long)recv(r->s, (char *)r->in + r->n, (int)(REQUEST - 1 - r->n), 0);
        if (n == 0) return false;
        if (n < 0) return again();
        r->n += (size_t)n;
        if (r->last || r->feed) { r->n = 0; continue; }
        if (!r->live && !request(r)) return false;
        if (r->live && !r->feed && !frames(r)) return false;
        if (r->n >= REQUEST - 1) return false;
    }
}

static bool set_up(sock s) {
    int on = 1;
    setsockopt(s, IPPROTO_TCP, TCP_NODELAY, (const char *)&on, sizeof on);
#ifdef _WIN32
    u_long nb = 1;
    return ioctlsocket(s, FIONBIO, &nb) == 0;
#else
    setsockopt(s, SOL_SOCKET, SO_NOSIGPIPE, &on, sizeof on);
    return fcntl(s, F_SETFL, O_NONBLOCK) == 0;
#endif
}

#ifdef _WIN32
static DWORD WINAPI look_after(void *arg) {
#else
static void *look_after(void *arg) {
#endif
    (void)arg;
    static pfd p[READERS + 2];
    for (;;) {
        lock();
        if (g_stop) break;
        int n = g_count;
        p[0] = (pfd){.fd = g_listener, .events = POLLIN};
        p[1] = (pfd){.fd = g_inner, .events = POLLIN};
        for (int i = 0; i < n; i++) p[i + 2] = (pfd){.fd = g_readers[i].s, .events = (short)(POLLIN | (g_readers[i].len ? POLLOUT : 0))};
        unlock();
        poll_all(p, n + 2, 100);
        lock();
        // Only this thread adds or removes readers, so `p` still lines up. Backwards, since `drop`
        // moves the last one into the gap.
        uint64_t now = cc_now_ms();
        for (int i = n - 1; i >= 0; i--) {
            reader *r = &g_readers[i];
            bool ok = true;
            if (p[i + 2].revents & (POLLIN | POLLHUP | POLLERR | POLLNVAL)) ok = receive(r);
            static const char here[] = "event: here\ndata: 1\n\n";
            if (ok && r->feed && now - r->since > BEAT_MS) { r->since = now; ok = put(r, here, sizeof here - 1); }
            if (ok && r->len) ok = flush(r);
            if (r->last && !r->len) ok = false;
            if (!ok || r->len > BEHIND + g_rooms[r->room].page.n || (!r->live && now - r->since > PATIENCE_MS)) drop(i);
        }
        for (int door = 0; door < 2; door++) if (p[door].revents & POLLIN) for (;;) {
            sock s = accept(door ? g_inner : g_listener, NULL, NULL);
            if (s == NO_SOCK) break;
            if (g_count == READERS || !set_up(s)) { shut(s); continue; }
            reader *r = &g_readers[g_count++];
            memset(r, 0, sizeof *r);
            r->s = s;
            r->since = now;
            r->tunnel = door;
        }
        unlock();
    }
    while (g_count) drop(g_count - 1);
    unlock();
    return 0;
}

// The tunnel's own way in, on a port of its own. On 8080 and the like another program of this computer
// could be the one that answers, and would then be open to the internet.
static sock inner(int *port) {
    sock s = socket(AF_INET, SOCK_STREAM, 0);
    if (s == NO_SOCK) return s;
    struct sockaddr_in a = {.sin_family = AF_INET};
    a.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    socklen_t len = sizeof a;
    if (bind(s, (struct sockaddr *)&a, sizeof a) || getsockname(s, (struct sockaddr *)&a, &len) || !set_up(s) || listen(s, 128)) { shut(s); return NO_SOCK; }
    *port = ntohs(a.sin_port);
    return s;
}

// Says goodbye to everybody in a room; call with the lock held.
static void empty(int room) {
    g_rooms[room].code[0] = 0;
    for (int i = 0; i < g_count; i++) if (g_readers[i].room == room && g_readers[i].live) g_readers[i].last = true;
}

static bool furnish(int room, const uint8_t *code, size_t code_len, const uint8_t *page, size_t page_len) {
    static const char nothing[] = "{\"all\":true,\"s\":\"waiting\"}";
    if (!keep(&g_rooms[room].page, page, page_len) || (room == 0 && !keep(&g_whole, (const uint8_t *)nothing, sizeof nothing - 1))) return false;
    memcpy(g_rooms[room].code, code, code_len);
    g_rooms[room].code[code_len] = 0;
    return true;
}

int32_t cc_local_start(int32_t room, const uint8_t *code, size_t code_len, const uint8_t *page, size_t page_len, int32_t wanted) {
    if (room < 0 || room > 1 || code_len == 0 || code_len >= sizeof g_rooms[0].code) return -1;
    if (g_on) {
        lock();
        empty(room);
        bool done = furnish(room, code, code_len, page, page_len);
        unlock();
        return done ? g_port : -1;
    }
#ifdef _WIN32
    WSADATA w;
    if (WSAStartup(MAKEWORD(2, 2), &w)) return -1;
#else
    // A Mac app may only have 256 files open unless it asks for more.
    struct rlimit lim;
    if (!getrlimit(RLIMIT_NOFILE, &lim) && lim.rlim_cur < READERS + 200) {
        lim.rlim_cur = lim.rlim_max < READERS + 200 ? lim.rlim_max : READERS + 200;
        setrlimit(RLIMIT_NOFILE, &lim);
    }
#endif
    sock s = socket(AF_INET, SOCK_STREAM, 0);
    if (s == NO_SOCK) return -1;
    int on = 1, port = 0;
#ifdef _WIN32
    setsockopt(s, SOL_SOCKET, SO_EXCLUSIVEADDRUSE, (const char *)&on, sizeof on);
#else
    setsockopt(s, SOL_SOCKET, SO_REUSEADDR, &on, sizeof on);
#endif
    // The same port as last time if it is free: the address is written down in other programs.
    for (int i = -1; i < 10 && !port; i++) {
        int p = i < 0 ? wanted : 8080 + i;
        if (p < 1024 || p > 65535) continue;
        struct sockaddr_in a = {.sin_family = AF_INET, .sin_port = htons((uint16_t)p)};
        a.sin_addr.s_addr = htonl(INADDR_ANY);
        if (!bind(s, (struct sockaddr *)&a, sizeof a)) port = p;
    }
    int inner_port = 0;
    sock in = inner(&inner_port);
    lock();
    if (!g_readers) g_readers = calloc(READERS, sizeof *g_readers);
    g_rooms[!room].code[0] = 0;
    bool ok = port && in != NO_SOCK && g_readers && furnish(room, code, code_len, page, page_len) && set_up(s) && !listen(s, 128);
    g_listener = s;
    g_inner = in;
    g_inner_port = inner_port;
    g_port = port;
    g_stop = false;
    unlock();
#ifdef _WIN32
    ok = ok && (g_thread = CreateThread(NULL, 0, look_after, NULL, 0, NULL));
#else
    ok = ok && !pthread_create(&g_thread, NULL, look_after, NULL);
#endif
    if (!ok) { shut(s); if (in != NO_SOCK) shut(in); g_listener = g_inner = NO_SOCK; return -1; }
    g_on = true;
    return port;
}

void cc_local_stop(int32_t room) {
    if (!g_on) return;
    lock();
    empty(room != 0);
    g_stop = !g_rooms[0].code[0] && !g_rooms[1].code[0];
    bool over = g_stop;
    unlock();
    if (!over) return;
#ifdef _WIN32
    WaitForSingleObject(g_thread, INFINITE);
    CloseHandle(g_thread);
#else
    pthread_join(g_thread, NULL);
#endif
    shut(g_listener);
    shut(g_inner);
    g_listener = g_inner = NO_SOCK;
    g_on = false;
}

void cc_local_tell(const uint8_t *change, size_t change_len, const uint8_t *whole, size_t whole_len) {
    if (!g_on) return;
    lock();
    keep(&g_whole, whole, whole_len);
    // Whoever cannot take it now is looked after, or dropped, by the thread.
    for (int i = 0; i < g_count; i++) {
        reader *r = &g_readers[i];
        if (r->live && !r->feed && !r->last && put_frame(r, 1, change, change_len)) flush(r);
    }
    unlock();
}

void cc_local_feed(const uint8_t *line, size_t len) {
    if (!g_on) return;
    lock();
    for (int i = 0; i < g_count; i++) {
        reader *r = &g_readers[i];
        if (r->feed && !r->last && put(r, "data: ", 6) && put(r, line, len) && put(r, "\n\n", 2)) flush(r);
    }
    unlock();
}

int32_t cc_local_inner(void) { return g_on ? g_inner_port : -1; }

int32_t cc_local_viewers(int32_t room, int32_t tunnel) {
    if (!g_on) return 0;
    lock();
    int32_t n = 0;
    for (int i = 0; i < g_count; i++) n += g_readers[i].live && !g_readers[i].last && g_readers[i].room == room && g_readers[i].tunnel == (tunnel != 0);
    unlock();
    return n;
}

// Addresses that only mean something inside a building.
static bool inside(uint32_t ip) { return ip >> 24 == 10 || ip >> 20 == 0xAC1 || ip >> 16 == 0xC0A8; }

static size_t show(uint32_t ip, uint8_t *out, size_t cap) {
    char s[16];
    int n = snprintf(s, sizeof s, "%u.%u.%u.%u", ip >> 24, ip >> 16 & 255, ip >> 8 & 255, ip & 255);
    if (n <= 0 || (size_t)n > cap) return 0;
    memcpy(out, s, (size_t)n);
    return (size_t)n;
}

size_t cc_local_address(uint8_t *out, size_t cap) {
    uint32_t found = 0;
#ifdef _WIN32
    WSADATA w;
    if (WSAStartup(MAKEWORD(2, 2), &w)) return 0;
    // Nothing is sent: this only asks which way out the system would take.
    sock s = socket(AF_INET, SOCK_DGRAM, 0);
    struct sockaddr_in a = {.sin_family = AF_INET, .sin_port = htons(53)}, me = {0};
    int len = sizeof me;
    a.sin_addr.s_addr = htonl(0x08080808);
    if (s != NO_SOCK && !connect(s, (struct sockaddr *)&a, sizeof a) && !getsockname(s, (struct sockaddr *)&me, &len) && inside(ntohl(me.sin_addr.s_addr))) found = ntohl(me.sin_addr.s_addr);
    if (s != NO_SOCK) shut(s);
    char host[256];
    struct addrinfo want = {.ai_family = AF_INET}, *all = NULL;
    if (!found && !gethostname(host, sizeof host) && !getaddrinfo(host, NULL, &want, &all)) {
        for (struct addrinfo *i = all; i && !found; i = i->ai_next) {
            uint32_t ip = ntohl(((struct sockaddr_in *)i->ai_addr)->sin_addr.s_addr);
            if (inside(ip)) found = ip;
        }
        freeaddrinfo(all);
    }
    WSACleanup();
#else
    // The real network ports are en0, en1 and so on; the rest are VPNs and virtual machines.
    struct ifaddrs *all = NULL;
    char best[IFNAMSIZ] = "";
    if (getifaddrs(&all)) return 0;
    for (struct ifaddrs *i = all; i; i = i->ifa_next) {
        if (!i->ifa_addr || i->ifa_addr->sa_family != AF_INET || !(i->ifa_flags & IFF_RUNNING) || strncmp(i->ifa_name, "en", 2)) continue;
        uint32_t ip = ntohl(((struct sockaddr_in *)i->ifa_addr)->sin_addr.s_addr);
        if (!inside(ip) || (found && strcmp(i->ifa_name, best) >= 0)) continue;
        found = ip;
        snprintf(best, sizeof best, "%s", i->ifa_name);
    }
    freeifaddrs(all);
#endif
    return found ? show(found, out, cap) : 0;
}
