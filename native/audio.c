// Audio input as 16 kHz mono float: any microphone or line input, the computer's own sound, or a
// file played at normal speed. The device thread writes one ring buffer; the worker reads it.
// On phones (CC_PHONE) the app records and hands the sound over, because only the app can keep the
// microphone while it is in the background.
#include "cc_native.h"
#if defined(__APPLE__) && !defined(CC_PHONE)
#include <CoreFoundation/CoreFoundation.h>
#include <pthread.h>
#endif
#include <stdatomic.h>
#include <stdio.h>
#include <string.h>
#include <time.h>

#define MINIAUDIO_IMPLEMENTATION
#define MA_NO_ENCODING
#define MA_NO_GENERATION
#define MA_NO_ENGINE
#define MA_NO_NODE_GRAPH
#define MA_NO_RESOURCE_MANAGER
#ifdef CC_PHONE
#define MA_NO_DEVICE_IO
#endif
#include "vendor/miniaudio.h"

#define RATE 16000u
#define RING (1u << 20) // 65 s, so a slow computer catches up instead of losing words
static float g_ring[RING];
static _Atomic uint64_t g_w, g_r, g_dropped;
static _Atomic int g_finished;

static bool g_file_ok;
#ifndef CC_PHONE
static ma_context g_ctx;
static bool g_ctx_ok, g_dev_ok, g_tap_on;
static ma_device g_dev;
static ma_device_info g_inputs[32];
static ma_uint32 g_input_count;
#endif
static ma_decoder g_file;
static ma_thread g_file_thread;
static _Atomic int g_file_stop;
static char g_err[256];

void cc_audio_set_error(const char *msg) { snprintf(g_err, sizeof g_err, "%s", msg); }
static int fail(const char *what, ma_result r) {
    snprintf(g_err, sizeof g_err, "%s: %s", what, ma_result_description(r));
    return -1;
}
size_t cc_audio_error(uint8_t *out, size_t cap) {
    size_t n = strlen(g_err);
    if (n > cap) n = cap;
    memcpy(out, g_err, n);
    return n;
}

void cc_audio_push(const float *in, size_t n) {
    uint64_t w = atomic_load_explicit(&g_w, memory_order_relaxed);
    uint64_t space = RING - (w - atomic_load_explicit(&g_r, memory_order_acquire));
    if (n > space) { atomic_fetch_add(&g_dropped, n - space); n = (size_t)space; }
    for (size_t i = 0; i < n; i++) g_ring[(w + i) & (RING - 1)] = in[i];
    atomic_store_explicit(&g_w, w + n, memory_order_release);
}
size_t cc_audio_read(float *out, size_t cap) {
    uint64_t r = atomic_load_explicit(&g_r, memory_order_relaxed);
    uint64_t have = atomic_load_explicit(&g_w, memory_order_acquire) - r;
    size_t n = have < cap ? (size_t)have : cap;
    for (size_t i = 0; i < n; i++) out[i] = g_ring[(r + i) & (RING - 1)];
    atomic_store_explicit(&g_r, r + n, memory_order_release);
    return n;
}
uint64_t cc_audio_dropped(void) { return atomic_load(&g_dropped); }
int32_t cc_audio_finished(void) { return atomic_load(&g_finished); }
void cc_sleep_ms(uint32_t ms) {
#if defined(__APPLE__) && !defined(CC_PHONE)
    // Apple's translation answers by way of the main thread's loop, so that must not sleep.
    if (pthread_main_np()) { CFRunLoopRunInMode(kCFRunLoopDefaultMode, ms / 1000.0, false); return; }
#endif
    ma_sleep(ms);
}
uint64_t cc_now_ms(void) {
#ifdef _WIN32
    return GetTickCount64();
#else
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return (uint64_t)t.tv_sec * 1000u + (uint64_t)t.tv_nsec / 1000000u;
#endif
}

#ifdef CC_PHONE
int32_t cc_audio_refresh(void) { return 0; }
size_t cc_audio_device_name(int32_t i, uint8_t *out, size_t cap) { (void)i; (void)out; (void)cap; return 0; }
#else
static int ctx(void) {
    if (g_ctx_ok) return 0;
    ma_result r = ma_context_init(NULL, 0, NULL, &g_ctx);
    if (r) return fail("audio system", r);
    g_ctx_ok = true;
    return 0;
}
int32_t cc_audio_refresh(void) {
    ma_device_info *in;
    ma_uint32 n = 0;
    if (ctx()) return -1;
    ma_result r = ma_context_get_devices(&g_ctx, NULL, NULL, &in, &n);
    if (r) return fail("list microphones", r);
    g_input_count = n < 32 ? n : 32;
    memcpy(g_inputs, in, g_input_count * sizeof *in);
    return (int32_t)g_input_count;
}
size_t cc_audio_device_name(int32_t i, uint8_t *out, size_t cap) {
    if (i < 0 || (ma_uint32)i >= g_input_count) return 0;
    size_t n = strlen(g_inputs[i].name);
    if (n > cap) n = cap;
    memcpy(out, g_inputs[i].name, n);
    return n;
}

static void on_device(ma_device *d, void *out, const void *in, ma_uint32 frames) {
    (void)d; (void)out;
    if (in) cc_audio_push((const float *)in, frames);
}
static int open_device(ma_device_type type, int32_t device) {
    ma_device_config c = ma_device_config_init(type);
    c.capture.format = ma_format_f32;
    c.capture.channels = 1;
    c.sampleRate = RATE;
    c.periodSizeInMilliseconds = 20;
    c.dataCallback = on_device;
    if (device >= 0 && (ma_uint32)device < g_input_count) c.capture.pDeviceID = &g_inputs[device].id;
    ma_result r = ma_device_init(&g_ctx, &c, &g_dev);
    if (r) return fail("open audio input", r);
    if ((r = ma_device_start(&g_dev))) { ma_device_uninit(&g_dev); return fail("start audio input", r); }
    g_dev_ok = true;
    return 0;
}
#endif

static ma_thread_result MA_THREADCALL file_main(void *user) {
    (void)user;
    float buf[RATE / 50];
    uint64_t began = cc_now_ms(), sent = 0;
    while (!atomic_load(&g_file_stop)) {
        ma_uint64 got = 0;
        ma_decoder_read_pcm_frames(&g_file, buf, RATE / 50, &got);
        if (!got) break;
        cc_audio_push(buf, (size_t)got);
        sent += got;
        uint64_t due = began + sent * 1000 / RATE, now = cc_now_ms();
        if (due > now) ma_sleep((ma_uint32)(due - now));
    }
    atomic_store(&g_finished, 1);
    return (ma_thread_result)0;
}
static int open_file(const uint8_t *path, size_t len) {
    char p[1024];
    if (len + 1 > sizeof p) { cc_audio_set_error("path too long"); return -1; }
    memcpy(p, path, len);
    p[len] = 0;
    ma_decoder_config c = ma_decoder_config_init(ma_format_f32, 1, RATE);
    ma_result r = ma_decoder_init_file(p, &c, &g_file);
    if (r) return fail("open audio file", r);
    atomic_store(&g_file_stop, 0);
    if ((r = ma_thread_create(&g_file_thread, ma_thread_priority_normal, 0, file_main, NULL, NULL))) {
        ma_decoder_uninit(&g_file);
        return fail("play audio file", r);
    }
    g_file_ok = true;
    return 0;
}

int32_t cc_audio_start(int32_t source, int32_t device, const uint8_t *path, size_t len) {
    cc_audio_stop();
    g_err[0] = 0;
    atomic_store(&g_r, 0); atomic_store(&g_w, 0); atomic_store(&g_dropped, 0); atomic_store(&g_finished, 0);
    if (source == CC_SRC_FILE) return open_file(path, len);
#ifdef CC_PHONE
    (void)device;
    return 0; // cc_audio_push brings the sound
#else
    if (ctx()) return -1;
    if (source == CC_SRC_MIC) return open_device(ma_device_type_capture, device);
#ifdef __APPLE__
    if (cc_tap_start()) return -1;
    g_tap_on = true;
    return 0;
#else
    return open_device(ma_device_type_loopback, -1); // WASAPI: the default speakers' output
#endif
#endif
}
void cc_audio_stop(void) {
#ifndef CC_PHONE
#ifdef __APPLE__
    if (g_tap_on) cc_tap_stop();
#endif
    if (g_dev_ok) ma_device_uninit(&g_dev);
    g_tap_on = g_dev_ok = false;
#endif
    if (g_file_ok) {
        atomic_store(&g_file_stop, 1);
        ma_thread_wait(&g_file_thread);
        ma_decoder_uninit(&g_file);
    }
    g_file_ok = false;
}
