// Where the app lives and where it keeps its files.
#include "cc_native.h"
#include <stdio.h>
#include <string.h>
#include <time.h>

// Local date and time as "2026-12-30 10.15", fit for a file name.
size_t cc_stamp(uint8_t *out, size_t cap) {
    char s[32];
    time_t now = time(NULL);
    struct tm t;
#ifdef _WIN32
    if (localtime_s(&t, &now)) return 0;
#else
    if (!localtime_r(&now, &t)) return 0;
#endif
    size_t n = strftime(s, sizeof s, "%Y-%m-%d %H.%M", &t);
    if (n > cap) return 0;
    memcpy(out, s, n);
    return n;
}

#ifdef CC_PHONE
// On a phone the app says where its files are (phone.c).
#elif defined(_WIN32)
#include <windows.h>
#include <shlobj.h>
static size_t give(const wchar_t *w, const char *tail, uint8_t *out, size_t cap) {
    char s[2048];
    int n = WideCharToMultiByte(CP_UTF8, 0, w, -1, s, (int)sizeof s - 64, NULL, NULL);
    if (n <= 0) return 0;
    strcat(s, tail);
    size_t len = strlen(s);
    for (size_t i = 0; i < len; i++) if (s[i] == '\\') s[i] = '/';
    if (len > cap) return 0;
    memcpy(out, s, len);
    return len;
}
size_t cc_exe_dir(uint8_t *out, size_t cap) {
    wchar_t w[1024];
    DWORD n = GetModuleFileNameW(NULL, w, 1024);
    while (n > 0 && w[n - 1] != L'\\') n--;
    if (n == 0) return 0;
    w[n - 1] = 0;
    return give(w, "", out, cap);
}
size_t cc_data_dir(uint8_t *out, size_t cap) {
    wchar_t w[1024], d[1100];
    DWORD n = GetEnvironmentVariableW(L"LOCALAPPDATA", w, 1024);
    if (n == 0 || n >= 1024) return 0;
    swprintf(d, 1100, L"%ls\\ChurchCaptions", w);
    CreateDirectoryW(d, NULL);
    return give(w, "/ChurchCaptions", out, cap);
}
size_t cc_documents_dir(uint8_t *out, size_t cap) {
    wchar_t w[MAX_PATH], d[MAX_PATH + 32];
    if (SHGetFolderPathW(NULL, CSIDL_PERSONAL, NULL, 0, w) != S_OK) return 0;
    swprintf(d, MAX_PATH + 32, L"%ls\\Church Captions", w);
    CreateDirectoryW(d, NULL);
    return give(w, "/Church Captions", out, cap);
}
#else
#include <mach-o/dyld.h>
#include <stdlib.h>
#include <sys/stat.h>
size_t cc_exe_dir(uint8_t *out, size_t cap) {
    char raw[2048], real[4096];
    uint32_t n = sizeof raw;
    if (_NSGetExecutablePath(raw, &n) || !realpath(raw, real)) return 0;
    char *slash = strrchr(real, '/');
    if (!slash) return 0;
    size_t len = (size_t)(slash - real);
    if (len > cap) return 0;
    memcpy(out, real, len);
    return len;
}
static size_t under_home(const char *sub, uint8_t *out, size_t cap) {
    const char *home = getenv("HOME");
    char d[2048];
    if (!home) return 0;
    int n = snprintf(d, sizeof d, "%s/%s", home, sub);
    if (n <= 0 || (size_t)n > cap || (size_t)n >= sizeof d) return 0;
    mkdir(d, 0755);
    memcpy(out, d, (size_t)n);
    return (size_t)n;
}
size_t cc_data_dir(uint8_t *out, size_t cap) { return under_home("Library/Application Support/ChurchCaptions", out, cap); }
size_t cc_documents_dir(uint8_t *out, size_t cap) { return under_home("Documents/Church Captions", out, cap); }
#endif
