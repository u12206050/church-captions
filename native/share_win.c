// The link to the relay, with Windows' own networking (WinHTTP), so proxies and certificates are its
// business. One thread connects and listens, another sends.
#include "cc_native.h"
#include "share.h"
#include <windows.h>
#include <winhttp.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct note { struct note *next; size_t len; uint8_t text[]; } note;

typedef struct {
    LONG refs;                 // the window, the listener and the sender
    HINTERNET session, connection, request, socket;
    wchar_t url[600], auth[600];
    int32_t state;
    bool closing;
    note *in, *out;            // oldest first
    int waiting;               // notes in `out`, with the one being sent
    HANDLE wake;
} link_t;

static CRITICAL_SECTION g_lock;
static bool g_ready;
static link_t *g_link;
static void lock(void) { if (!g_ready) { InitializeCriticalSection(&g_lock); g_ready = true; } EnterCriticalSection(&g_lock); }
static void unlock(void) { LeaveCriticalSection(&g_lock); }

static bool add(note **list, const void *p, size_t n) {
    note *x = malloc(sizeof *x + n);
    if (!x) return false;
    x->next = NULL;
    x->len = n;
    memcpy(x->text, p, n);
    while (*list) list = &(*list)->next;
    *list = x;
    return true;
}
static note *take(note **list) { note *x = *list; if (x) *list = x->next; return x; }

static void finish(link_t *l, int32_t state) {
    lock();
    if (l->state < CC_LINK_LOST) l->state = state;
    unlock();
    SetEvent(l->wake);
}

static void let_go(link_t *l) {
    if (InterlockedDecrement(&l->refs)) return;
    HINTERNET all[] = {l->socket, l->request, l->connection, l->session};
    for (int i = 0; i < 4; i++) if (all[i]) WinHttpCloseHandle(all[i]);
    note *x;
    while ((x = take(&l->in))) free(x);
    while ((x = take(&l->out))) free(x);
    CloseHandle(l->wake);
    free(l);
}

static DWORD WINAPI send_all(void *arg) {
    link_t *l = arg;
    for (;;) {
        WaitForSingleObject(l->wake, 1000);
        for (;;) {
            lock();
            note *x = take(&l->out);
            bool over = l->state != CC_LINK_OPEN, closing = l->closing;
            unlock();
            if (over) { free(x); let_go(l); return 0; }
            if (!x) { if (closing) WinHttpWebSocketShutdown(l->socket, WINHTTP_WEB_SOCKET_SUCCESS_CLOSE_STATUS, NULL, 0); break; }
            DWORD bad = WinHttpWebSocketSend(l->socket, WINHTTP_WEB_SOCKET_UTF8_MESSAGE_BUFFER_TYPE, x->text, (DWORD)x->len);
            free(x);
            lock();
            l->waiting--;
            unlock();
            if (bad) finish(l, CC_LINK_LOST);
        }
    }
}

static int32_t connect_to(link_t *l) {
    URL_COMPONENTS u = {.dwStructSize = sizeof u};
    wchar_t host[300], path[300];
    u.lpszHostName = host; u.dwHostNameLength = 300;
    u.lpszUrlPath = path; u.dwUrlPathLength = 300;
    if (!WinHttpCrackUrl(l->url, 0, 0, &u)) return CC_LINK_REFUSED;
    l->session = WinHttpOpen(L"ChurchCaptions", WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY, NULL, NULL, 0);
    if (l->session) WinHttpSetTimeouts(l->session, 10000, 10000, 15000, 60000);
    l->connection = l->session ? WinHttpConnect(l->session, host, u.nPort, 0) : NULL;
    l->request = l->connection ? WinHttpOpenRequest(l->connection, L"GET", path, NULL, NULL, NULL, u.nScheme == INTERNET_SCHEME_HTTPS ? WINHTTP_FLAG_SECURE : 0) : NULL;
    if (!l->request || !WinHttpSetOption(l->request, WINHTTP_OPTION_UPGRADE_TO_WEB_SOCKET, NULL, 0)
        || !WinHttpAddRequestHeaders(l->request, l->auth, (DWORD)-1, WINHTTP_ADDREQ_FLAG_ADD)
        || !WinHttpSendRequest(l->request, NULL, 0, NULL, 0, 0, 0) || !WinHttpReceiveResponse(l->request, NULL)) return CC_LINK_LOST;
    DWORD status = 0, size = sizeof status;
    WinHttpQueryHeaders(l->request, WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER, NULL, &status, &size, NULL);
    if (status == 403 || status == 404) return CC_LINK_REFUSED;
    if (status != 101 || !(l->socket = WinHttpWebSocketCompleteUpgrade(l->request, 0))) return CC_LINK_LOST;
    return CC_LINK_OPEN;
}

static DWORD WINAPI listen_to(void *arg) {
    link_t *l = arg;
    int32_t got = connect_to(l);
    lock();
    bool closing = l->closing;
    if (got == CC_LINK_OPEN && !closing) l->state = got;
    unlock();
    if (got != CC_LINK_OPEN || closing) { finish(l, got == CC_LINK_OPEN ? CC_LINK_LOST : got); let_go(l); return 0; }
    InterlockedIncrement(&l->refs);
    HANDLE sender = CreateThread(NULL, 0, send_all, l, 0, NULL);
    if (sender) CloseHandle(sender); else { let_go(l); finish(l, CC_LINK_LOST); }
    static const size_t LONGEST = 64 * 1024;
    uint8_t *buf = malloc(LONGEST);
    size_t at = 0;
    while (buf) {
        DWORD n = 0;
        WINHTTP_WEB_SOCKET_BUFFER_TYPE type;
        if (at == LONGEST || WinHttpWebSocketReceive(l->socket, buf + at, (DWORD)(LONGEST - at), &n, &type)) break;
        if (type == WINHTTP_WEB_SOCKET_CLOSE_BUFFER_TYPE) {
            USHORT code = 0;
            DWORD used = 0;
            WinHttpWebSocketQueryCloseStatus(l->socket, &code, NULL, 0, &used);
            if (code == 4000) finish(l, CC_LINK_REPLACED);
            break;
        }
        at += n;
        if (type == WINHTTP_WEB_SOCKET_UTF8_FRAGMENT_BUFFER_TYPE) continue;
        if (type == WINHTTP_WEB_SOCKET_UTF8_MESSAGE_BUFFER_TYPE) { lock(); add(&l->in, buf, at); unlock(); }
        at = 0;
    }
    free(buf);
    finish(l, CC_LINK_LOST);
    let_go(l);
    return 0;
}

static bool widen(const uint8_t *p, size_t n, wchar_t *out, int cap) {
    int k = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, (const char *)p, (int)n, out, cap - 1);
    if (k <= 0) return false;
    out[k] = 0;
    return true;
}

void cc_link_open(const uint8_t *url, size_t url_len, const uint8_t *key, size_t key_len) {
    cc_link_close(0);
    link_t *l = calloc(1, sizeof *l);
    if (!l) return;
    l->refs = 1;
    l->state = CC_LINK_CONNECTING;
    l->wake = CreateEventW(NULL, FALSE, FALSE, NULL);
    // WinHTTP knows these addresses as http and https.
    char at[600];
    static const wchar_t bearer[] = L"Authorization: Bearer ";
    wcscpy(l->auth, bearer);
    size_t skip = url_len > 2 && !memcmp(url, "ws", 2) ? 2 : 0;
    bool ok = skip && url_len < 590 && key_len > 0;
    if (ok) {
        memcpy(at, "http", 4);
        memcpy(at + 4, url + skip, url_len - skip);
        ok = widen((const uint8_t *)at, url_len + 2, l->url, 600) && widen(key, key_len, l->auth + wcslen(bearer), 500);
    }
    if (ok) {
        InterlockedIncrement(&l->refs);
        HANDLE t = CreateThread(NULL, 0, listen_to, l, 0, NULL);
        if (t) CloseHandle(t); else { InterlockedDecrement(&l->refs); l->state = CC_LINK_LOST; }
    } else l->state = CC_LINK_REFUSED;
    lock();
    g_link = l;
    unlock();
}

int32_t cc_link_state(void) {
    lock();
    int32_t s = g_link ? g_link->state : CC_LINK_OFF;
    unlock();
    return s;
}

int32_t cc_link_send(const uint8_t *text, size_t len) {
    lock();
    // On a line this slow the text would only fall further behind. A new link starts from now.
    bool ok = g_link && g_link->state == CC_LINK_OPEN && g_link->waiting < 200 && add(&g_link->out, text, len);
    if (ok) { g_link->waiting++; SetEvent(g_link->wake); }
    unlock();
    return ok ? 0 : -1;
}

int64_t cc_link_next(uint8_t *out, size_t cap) {
    int64_t n = -1;
    lock();
    note *x = g_link ? take(&g_link->in) : NULL;
    if (x && x->len <= cap) { memcpy(out, x->text, x->len); n = (int64_t)x->len; }
    unlock();
    free(x);
    return n;
}

void cc_link_close(int32_t wait_ms) {
    lock();
    link_t *l = g_link;
    g_link = NULL;
    if (l) l->closing = true;
    unlock();
    if (!l) return;
    SetEvent(l->wake);
    for (int32_t t = 0; t < wait_ms; t += 10) {
        lock();
        bool done = !l->waiting || l->state != CC_LINK_OPEN;
        unlock();
        if (done) break;
        Sleep(10);
    }
    let_go(l);
}

void cc_stay_awake(int32_t on) { SetThreadExecutionState(ES_CONTINUOUS | (on ? ES_SYSTEM_REQUIRED : 0)); }

// ---- the tunnel ----

static HANDLE g_job, g_tunnel, g_hear; // the job ends what is in it when the app is gone, also after a crash

size_t cc_tunnel_tool(uint8_t *out, size_t cap) {
    // The one that comes with the app, then one that somebody installed.
    char own[1100];
    size_t dir = cc_exe_dir((uint8_t *)own, sizeof own - 32);
    if (dir) {
        strcpy(own + dir, "/cloudflared.exe");
        wchar_t w[MAX_PATH];
        size_t len = strlen(own);
        if (len <= cap && MultiByteToWideChar(CP_UTF8, 0, own, -1, w, MAX_PATH) > 0 && GetFileAttributesW(w) != INVALID_FILE_ATTRIBUTES) { memcpy(out, own, len); return len; }
    }
    static const wchar_t *const places[] = {L"%ProgramFiles%\\cloudflared\\cloudflared.exe", L"%ProgramFiles(x86)%\\cloudflared\\cloudflared.exe", L"%LOCALAPPDATA%\\Microsoft\\WinGet\\Links\\cloudflared.exe"};
    for (size_t i = 0; i < sizeof places / sizeof *places; i++) {
        wchar_t path[MAX_PATH];
        DWORD n = ExpandEnvironmentStringsW(places[i], path, MAX_PATH);
        if (!n || n > MAX_PATH || GetFileAttributesW(path) == INVALID_FILE_ATTRIBUTES) continue;
        int len = WideCharToMultiByte(CP_UTF8, 0, path, (int)n - 1, (char *)out, (int)cap, NULL, NULL);
        if (len > 0) return (size_t)len;
    }
    return 0;
}

int32_t cc_tunnel_start(const uint8_t *tool, size_t tool_len, int32_t port) {
    cc_tunnel_stop();
    wchar_t path[MAX_PATH], line[MAX_PATH + 100];
    int n = MultiByteToWideChar(CP_UTF8, 0, (const char *)tool, (int)tool_len, path, MAX_PATH - 1);
    if (n <= 0 || port <= 0) return -1;
    path[n] = 0;
    _snwprintf(line, sizeof line / sizeof *line, L"\"%ls\" tunnel --config NUL --no-autoupdate --url http://127.0.0.1:%d", path, (int)port);
    line[sizeof line / sizeof *line - 1] = 0;
    SECURITY_ATTRIBUTES pass = {.nLength = sizeof pass, .bInheritHandle = TRUE};
    HANDLE theirs = NULL;
    if (!CreatePipe(&g_hear, &theirs, &pass, 0)) return -1;
    SetHandleInformation(g_hear, HANDLE_FLAG_INHERIT, 0);
    g_job = CreateJobObjectW(NULL, NULL);
    JOBOBJECT_EXTENDED_LIMIT_INFORMATION limit = {.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE};
    STARTUPINFOW si = {.cb = sizeof si, .dwFlags = STARTF_USESTDHANDLES, .hStdOutput = theirs, .hStdError = theirs};
    PROCESS_INFORMATION pi = {0};
    // It starts only once it is in the job, so it cannot be left behind.
    bool ok = g_job && SetInformationJobObject(g_job, JobObjectExtendedLimitInformation, &limit, sizeof limit)
        && CreateProcessW(path, line, NULL, NULL, TRUE, CREATE_NO_WINDOW | CREATE_SUSPENDED, NULL, NULL, &si, &pi);
    CloseHandle(theirs);
    if (ok && !AssignProcessToJobObject(g_job, pi.hProcess)) { TerminateProcess(pi.hProcess, 1); ok = false; }
    if (ok) ResumeThread(pi.hThread);
    if (pi.hThread) CloseHandle(pi.hThread);
    g_tunnel = pi.hProcess;
    if (!ok) { cc_tunnel_stop(); return -1; }
    return 0;
}

int64_t cc_tunnel_read(uint8_t *out, size_t cap) {
    DWORD there = 0, n = 0;
    if (!g_hear || !PeekNamedPipe(g_hear, NULL, 0, NULL, &there, NULL)) return -2;
    if (!there) return -1;
    if (!ReadFile(g_hear, out, there < cap ? there : (DWORD)cap, &n, NULL)) return -2;
    for (DWORD i = 0; i < n; i++) if (out[i] > 126) out[i] = '?';
    return n;
}

void cc_tunnel_stop(void) {
    if (g_tunnel && g_job) Sleep(300);
    if (g_job) CloseHandle(g_job);
    if (g_tunnel) CloseHandle(g_tunnel);
    if (g_hear) CloseHandle(g_hear);
    g_job = g_tunnel = g_hear = NULL;
}
