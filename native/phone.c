// Between the phone apps and the core in phone.blood: a queue of commands in, the newest state out.
#include "phone.h"
#include "cc_native.h"
// Nothing on a computer uses this, but the tests link the whole core there.
#ifndef _WIN32
#include <pthread.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

extern int32_t captions_phone_run(void); // phone.blood

static pthread_mutex_t g_lock = PTHREAD_MUTEX_INITIALIZER;
static struct line { struct line *next; size_t len; char text[]; } *g_first, *g_last;
static char *g_state;
static size_t g_state_len;
static uint64_t g_version;
static char g_dirs[4][1024];
static char g_languages[2][8] = {"en", "en"};
static int g_force_cpu;
static bool g_started;
static _Atomic float g_level;

static void set_state(const void *text, size_t len) {
    char *copy = malloc(len + 1);
    if (!copy) return;
    memcpy(copy, text, len);
    copy[len] = 0;
    pthread_mutex_lock(&g_lock);
    free(g_state);
    g_state = copy;
    g_state_len = len;
    g_version++;
    pthread_mutex_unlock(&g_lock);
}

static void *core(void *unused) {
    (void)unused;
    if (captions_phone_run() != 1) {
        static const char broken[] = "{\"status\":\"broken\",\"trouble\":\"Church Captions stopped because of a fault. Close it and open it again.\"}";
        set_state(broken, sizeof broken - 1);
    }
    return NULL;
}

void cp_start(const char *engine, const char *models, const char *bibles, const char *files, int force_cpu) {
    pthread_mutex_lock(&g_lock);
    bool first = !g_started;
    g_started = true;
    pthread_mutex_unlock(&g_lock);
    if (!first) return;
    const char *dirs[4] = {engine, models, bibles, files};
    for (int i = 0; i < 4; i++) snprintf(g_dirs[i], sizeof g_dirs[i], "%s", dirs[i]);
    g_force_cpu = force_cpu;
    pthread_attr_t a;
    pthread_t t;
    pthread_attr_init(&a);
    pthread_attr_setstacksize(&a, 8u << 20);
    pthread_attr_setdetachstate(&a, PTHREAD_CREATE_DETACHED);
    pthread_create(&t, &a, core, NULL);
    pthread_attr_destroy(&a);
}

void cp_languages(const char *spoken, const char *shown) {
    snprintf(g_languages[0], sizeof g_languages[0], "%s", spoken);
    snprintf(g_languages[1], sizeof g_languages[1], "%s", shown);
}
void cp_translate_with(cc_translator t) { cc_translate_with(t); }

void cp_send(const char *command) {
    size_t len = strlen(command);
    struct line *l = malloc(sizeof *l + len);
    if (!l) return;
    l->next = NULL;
    l->len = len;
    memcpy(l->text, command, len);
    pthread_mutex_lock(&g_lock);
    if (g_last) g_last->next = l; else g_first = l;
    g_last = l;
    pthread_mutex_unlock(&g_lock);
}

char *cp_state(uint64_t *seen) {
    char *copy = NULL;
    pthread_mutex_lock(&g_lock);
    if (g_state && g_version != *seen && (copy = malloc(g_state_len + 1))) {
        memcpy(copy, g_state, g_state_len + 1);
        *seen = g_version;
    }
    pthread_mutex_unlock(&g_lock);
    return copy;
}
void cp_free(char *state) { free(state); }
float cp_level(void) { return atomic_load(&g_level); }
void cp_sound(const float *samples, size_t count) { cc_audio_push(samples, count); }

// ---- called from phone.blood ----
int64_t cc_phone_next(uint8_t *out, size_t cap) {
    pthread_mutex_lock(&g_lock);
    struct line *l = g_first;
    if (l) { g_first = l->next; if (!g_first) g_last = NULL; }
    pthread_mutex_unlock(&g_lock);
    if (!l) return -1;
    size_t n = l->len < cap ? l->len : cap;
    memcpy(out, l->text, n);
    free(l);
    return (int64_t)n;
}
void cc_phone_publish(const uint8_t *state, size_t len) { set_state(state, len); }
void cc_phone_level(float level) { atomic_store(&g_level, level); }
size_t cc_phone_dir(int32_t which, uint8_t *out, size_t cap) {
    if (which < 0 || which > 3) return 0;
    size_t n = strlen(g_dirs[which]);
    if (n > cap) return 0;
    memcpy(out, g_dirs[which], n);
    return n;
}
size_t cc_phone_language(int32_t which, uint8_t *out, size_t cap) {
    size_t n = strlen(g_languages[which == 1]);
    if (n > cap) return 0;
    memcpy(out, g_languages[which == 1], n);
    return n;
}
int32_t cc_phone_force_cpu(void) { return g_force_cpu; }

#ifdef CC_PHONE
// The desktop's folders do not exist here.
size_t cc_exe_dir(uint8_t *out, size_t cap) { (void)out; (void)cap; return 0; }
size_t cc_data_dir(uint8_t *out, size_t cap) { return cc_phone_dir(3, out, cap); }
size_t cc_documents_dir(uint8_t *out, size_t cap) { return cc_phone_dir(3, out, cap); }
#endif
#else
// There is no phone app for Windows, but its linker wants every function that phone.blood names.
int64_t cc_phone_next(uint8_t *out, size_t cap) { (void)out; (void)cap; return -1; }
void cc_phone_publish(const uint8_t *state, size_t len) { (void)state; (void)len; }
void cc_phone_level(float level) { (void)level; }
size_t cc_phone_dir(int32_t which, uint8_t *out, size_t cap) { (void)which; (void)out; (void)cap; return 0; }
size_t cc_phone_language(int32_t which, uint8_t *out, size_t cap) { (void)which; (void)out; (void)cap; return 0; }
int32_t cc_phone_force_cpu(void) { return 0; }
#endif
