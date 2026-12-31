// Finds something on this device that can translate. On a Mac that is Apple's own translation, which
// only Swift can call, so it sits in a small library beside the engine (translate_mac.swift).
#include "cc_native.h"
#include <stdio.h>
#include <string.h>

static cc_translator g_translate;
void cc_translate_with(cc_translator t) { g_translate = t; }

#if defined(__APPLE__) && !defined(CC_PHONE)
#include <dlfcn.h>
static void find(void) {
    static bool looked;
    if (looked) return;
    looked = true;
    char dir[2048], file[2200];
    const char *places[] = { "%s/libcctranslate.dylib", "%s/../Frameworks/libcctranslate.dylib" };
    for (int i = 0; i < 3 && !g_translate; i++) {
        size_t n = i < 2 ? cc_exe_dir((uint8_t *)dir, sizeof dir - 1) : cc_data_dir((uint8_t *)dir, sizeof dir - 1);
        dir[n] = 0;
        snprintf(file, sizeof file, i < 2 ? places[i] : "%s/engine/libcctranslate.dylib", dir);
        void *lib = dlopen(file, RTLD_NOW | RTLD_LOCAL);
        if (lib) g_translate = (cc_translator)dlsym(lib, "cc_apple_translate");
    }
}
#else
static void find(void) {}
#endif

int32_t cc_translate(const uint8_t *from, size_t from_len, const uint8_t *to, size_t to_len,
                     const uint8_t *text, size_t len, uint8_t *out, size_t cap) {
    char a[8], b[8], in[4096];
    if (!g_translate) find();
    if (!g_translate) return CC_NO_TRANSLATOR;
    if (from_len >= sizeof a || to_len >= sizeof b || len >= sizeof in) return CC_NOT_TRANSLATED;
    memcpy(a, from, from_len); a[from_len] = 0;
    memcpy(b, to, to_len); b[to_len] = 0;
    memcpy(in, text, len); in[len] = 0;
    return g_translate(a, b, in, (char *)out, (int32_t)cap);
}
