// Loads transcribe.cpp at run time, so one executable works with the Metal, Vulkan or CPU build
// placed next to it, and flattens its struct API for Blood.
#include "cc_native.h"
#include "vendor/transcribe.h"
#include "vendor/transcribe/diarize.h"
#include "vendor/transcribe/nemotron3_diar.h"
#include "vendor/transcribe/vad.h"
#include <stdio.h>
#include <string.h>

#ifdef _WIN32
#include <windows.h>
static HMODULE g_lib;
#define LIB_FILE "transcribe.dll"
#else
#include <dlfcn.h>
static void *g_lib;
#if defined(__ANDROID__)
#define LIB_FILE "libtranscribe.so"
#elif defined(CC_PHONE)
#define LIB_FILE "CTranscribe.framework/CTranscribe"
#else
#define LIB_FILE "libtranscribe.dylib"
#endif
#endif

#define API(X)                                                                                     \
    X(transcribe_status_string) X(transcribe_log_set) X(transcribe_init_backends)                  \
    X(transcribe_abi_struct_size) X(transcribe_model_load_params_init)                             \
    X(transcribe_model_load_file) X(transcribe_model_free) X(transcribe_model_backend)             \
    X(transcribe_session_params_init) X(transcribe_session_init) X(transcribe_session_free)        \
    X(transcribe_run_params_init) X(transcribe_run) X(transcribe_full_text) X(transcribe_n_words)  \
    X(transcribe_word_init) X(transcribe_get_word) X(transcribe_vad_session_init)                  \
    X(transcribe_vad_session_free) X(transcribe_vad_stream_feed) X(transcribe_vad_stream_reset)    \
    X(transcribe_vad_result_init) X(transcribe_vad_get_result) X(transcribe_vad_probs)             \
    X(transcribe_diarize_session_init) X(transcribe_diarize_session_free)                          \
    X(transcribe_diarize_session_params_init)                                                 \
    X(transcribe_diarize_params_init) X(transcribe_nemotron3_diar_diarize_ext_init)                \
    X(transcribe_diarize_stream_begin) X(transcribe_diarize_stream_feed)                           \
    X(transcribe_diarize_result_init) X(transcribe_diarize_get_result)                             \
    X(transcribe_speaker_segment_init) X(transcribe_diarize_get_segment)
#define DECL(f) static __typeof__(&f) p_##f;
API(DECL)

#ifdef CC_PHONE
#include <unistd.h>
// How many of the processor's cores are fast ones: the slow ones would hold them up.
static int fast_cores(void) {
#ifdef __ANDROID__
    long speed[16], top = 0;
    int n = (int)sysconf(_SC_NPROCESSORS_CONF), fast = 0;
    if (n > 16) n = 16;
    for (int i = 0; i < n; i++) {
        char file[96];
        snprintf(file, sizeof file, "/sys/devices/system/cpu/cpu%d/cpufreq/cpuinfo_max_freq", i);
        FILE *f = fopen(file, "r");
        speed[i] = 0;
        if (f) { if (fscanf(f, "%ld", &speed[i]) != 1) speed[i] = 0; fclose(f); }
        if (speed[i] > top) top = speed[i];
    }
    for (int i = 0; i < n; i++) if (speed[i] * 10 >= top * 7) fast++;
    return fast < 2 ? 2 : fast > 4 ? 4 : fast;
#else
    return 4;
#endif
}
#endif

static char g_err[512];
static bool g_cpu; // the models run on the processor, not on a graphics chip
static struct transcribe_model *g_model[3];
static struct transcribe_session *g_asr;
static struct transcribe_vad_session *g_vad;
static struct transcribe_diarize_session *g_diar;

static size_t copy_out(const char *s, uint8_t *out, size_t cap) {
    size_t n = s ? strlen(s) : 0;
    if (n > cap) n = cap;
    if (n) memcpy(out, s, n);
    return n;
}
static int fail(const char *what, int status) {
    snprintf(g_err, sizeof g_err, "%s: %s", what,
             p_transcribe_status_string ? p_transcribe_status_string(status) : "engine not loaded");
    return -1;
}
size_t cc_engine_error(uint8_t *out, size_t cap) { return copy_out(g_err, out, cap); }

static void on_log(transcribe_log_level level, const char *msg, void *user) {
    (void)user;
    if (level == TRANSCRIBE_LOG_LEVEL_ERROR && msg) fprintf(stderr, "engine: %s", msg);
}
static int to_path(const uint8_t *s, size_t n, char *out, size_t cap) {
    if (n + 1 > cap) { snprintf(g_err, sizeof g_err, "path too long"); return -1; }
    memcpy(out, s, n);
    out[n] = 0;
    return 0;
}

int32_t cc_engine_load(const uint8_t *dir, size_t len) {
    if (g_lib) return 0;
    char d[1024], file[1100];
    if (to_path(dir, len, d, sizeof d)) return -1;
    snprintf(file, sizeof file, "%s/%s", d, LIB_FILE);
#ifdef _WIN32
    wchar_t w[1100];
    if (!MultiByteToWideChar(CP_UTF8, 0, file, -1, w, 1100)) return fail("path", 0);
    for (wchar_t *c = w; *c; c++) if (*c == L'/') *c = L'\\';
    g_lib = LoadLibraryExW(w, NULL, LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR | LOAD_LIBRARY_SEARCH_DEFAULT_DIRS);
    if (!g_lib) { snprintf(g_err, sizeof g_err, "could not load %s (error %lu)", file, GetLastError()); return -1; }
#define SYM(f) (__typeof__(p_##f))(void *)GetProcAddress(g_lib, #f)
#else
    g_lib = dlopen(file, RTLD_NOW | RTLD_LOCAL);
    if (!g_lib) { snprintf(g_err, sizeof g_err, "%s", dlerror()); return -1; }
#define SYM(f) (__typeof__(p_##f))dlsym(g_lib, #f)
#endif
#define BIND(f) if (!(p_##f = SYM(f))) { snprintf(g_err, sizeof g_err, "engine is missing " #f); return -1; }
    API(BIND)
    // The library is chosen at run time, so check that its struct layout is the one compiled here.
    if (p_transcribe_abi_struct_size(TRANSCRIBE_ABI_RUN_PARAMS) != sizeof(struct transcribe_run_params) ||
        p_transcribe_abi_struct_size(TRANSCRIBE_ABI_WORD) != sizeof(struct transcribe_word)) {
        snprintf(g_err, sizeof g_err, "engine version does not match this app (needs 0.6.0)");
        return -1;
    }
    p_transcribe_log_set(on_log, NULL);
    int st = p_transcribe_init_backends(d);
    return st == TRANSCRIBE_OK ? 0 : fail("start engine", st);
}

// The language the speech model writes: "en" or "nb".
static char g_speech[8] = "en";
void cc_asr_language(const uint8_t *code, size_t len) {
    if (len < sizeof g_speech) { memcpy(g_speech, code, len); g_speech[len] = 0; }
}

int32_t cc_engine_open(int32_t role, const uint8_t *path, size_t len, int32_t force_cpu) {
    char file[1024];
    if (!g_lib) return fail("open model", 0);
    if (role < 0 || role > 2 || to_path(path, len, file, sizeof file)) return -1;
    struct transcribe_model_load_params lp;
    p_transcribe_model_load_params_init(&lp);
    if (force_cpu) lp.backend = TRANSCRIBE_BACKEND_CPU;
    struct transcribe_model *model = NULL;
    int st = p_transcribe_model_load_file(file, &lp, &model);
    if (st) return fail(file, st);
    if (role == 0 && g_model[0]) {
        // Another language: the one before stays until the new one has been read.
        p_transcribe_session_free(g_asr);
        p_transcribe_model_free(g_model[0]);
        g_asr = NULL;
    }
    g_model[role] = model;
    if (role == 0) {
        struct transcribe_session_params sp;
        p_transcribe_session_params_init(&sp);
#ifdef CC_PHONE
        sp.n_threads = fast_cores();
#endif
        const char *on = p_transcribe_model_backend(g_model[0]);
        g_cpu = force_cpu || (on && (on[0] | 32) == 'c' && (on[1] | 32) == 'p');
        st = p_transcribe_session_init(g_model[0], &sp, &g_asr);
    } else if (role == 1) {
        st = p_transcribe_vad_session_init(g_model[1], NULL, &g_vad);
    } else {
        struct transcribe_diarize_session_params dp;
        p_transcribe_diarize_session_params_init(&dp);
        if (g_cpu) dp.n_threads = 2;
        st = p_transcribe_diarize_session_init(g_model[2], &dp, &g_diar);
    }
    return st ? fail(file, st) : 0;
}

void cc_engine_close(void) {
    if (g_asr) p_transcribe_session_free(g_asr);
    if (g_vad) p_transcribe_vad_session_free(g_vad);
    if (g_diar) p_transcribe_diarize_session_free(g_diar);
    for (int i = 0; i < 3; i++) if (g_model[i]) p_transcribe_model_free(g_model[i]);
    g_asr = NULL; g_vad = NULL; g_diar = NULL;
    memset(g_model, 0, sizeof g_model);
}
size_t cc_engine_backend(uint8_t *out, size_t cap) {
    return g_model[0] ? copy_out(p_transcribe_model_backend(g_model[0]), out, cap) : 0;
}

int32_t cc_asr_run(const float *pcm, size_t n, int32_t clean) {
    if (!g_asr) return fail("transcribe", 0);
    struct transcribe_run_params rp;
    p_transcribe_run_params_init(&rp);
    rp.language = g_speech;
    rp.timestamps = TRANSCRIBE_TIMESTAMPS_WORD;
    rp.transcript_style = clean ? TRANSCRIBE_TRANSCRIPT_STYLE_CLEAN : TRANSCRIBE_TRANSCRIPT_STYLE_VERBATIM;
    int st = p_transcribe_run(g_asr, pcm, (int)n, &rp);
    // A truncated decode still leaves its partial transcript readable.
    if (st && st != TRANSCRIBE_ERR_OUTPUT_TRUNCATED) return fail("transcribe", st);
    return p_transcribe_n_words(g_asr);
}
int64_t cc_asr_word(int32_t i, uint8_t *out, size_t cap, int32_t *t0, int32_t *t1) {
    struct transcribe_word w;
    if (!g_asr) return -1;
    p_transcribe_word_init(&w);
    if (p_transcribe_get_word(g_asr, i, &w)) return -1;
    *t0 = (int32_t)w.t0_ms;
    *t1 = (int32_t)w.t1_ms;
    return (int64_t)copy_out(w.text, out, cap);
}
size_t cc_asr_text(uint8_t *out, size_t cap) { return g_asr ? copy_out(p_transcribe_full_text(g_asr), out, cap) : 0; }

int32_t cc_vad_feed(const float *pcm, size_t n, float *probs, size_t cap) {
    if (!g_vad) return fail("voice detection", 0);
    int st = p_transcribe_vad_stream_feed(g_vad, pcm, (int)n);
    if (st) return fail("voice detection", st);
    struct transcribe_vad_result r;
    p_transcribe_vad_result_init(&r);
    if ((st = p_transcribe_vad_get_result(g_vad, &r))) return fail("voice detection", st);
    int32_t k = r.n_probs < (int32_t)cap ? r.n_probs : (int32_t)cap;
    if (k > 0) memcpy(probs, p_transcribe_vad_probs(g_vad), (size_t)k * sizeof(float));
    return k;
}
void cc_vad_reset(void) { if (g_vad) p_transcribe_vad_stream_reset(g_vad); }

int32_t cc_engine_on_cpu(void) { return g_cpu; }

// Naming the speaker within a second goes over the last half minute again for every second heard.
// A graphics chip does not notice. A processor would need more than a whole core for it, against a
// thirtieth of one when it may wait for half a minute of sound.
int32_t cc_diar_delay_ms(void) { return g_cpu ? 30400 : 1040; }

int32_t cc_diar_begin(void) {
    if (!g_diar) return fail("speakers", 0);
    struct transcribe_nemotron3_diar_diarize_ext ext;
    p_transcribe_nemotron3_diar_diarize_ext_init(&ext);
    ext.preset = g_cpu ? TRANSCRIBE_NEMOTRON3_DIAR_PRESET_VERY_HIGH_LATENCY : TRANSCRIBE_NEMOTRON3_DIAR_PRESET_LOW_LATENCY;
    struct transcribe_diarize_params dp;
    p_transcribe_diarize_params_init(&dp);
    dp.family = &ext.ext;
    int st = p_transcribe_diarize_stream_begin(g_diar, &dp);
    return st ? fail("speakers", st) : 0;
}
static int diar_result(struct transcribe_diarize_result *r) {
    p_transcribe_diarize_result_init(r);
    return g_diar ? p_transcribe_diarize_get_result(g_diar, r) : 1;
}
int32_t cc_diar_feed(const float *pcm, size_t n) {
    if (!g_diar) return fail("speakers", 0);
    int st = p_transcribe_diarize_stream_feed(g_diar, pcm, (int)n);
    if (st) return fail("speakers", st);
    struct transcribe_diarize_result r;
    return diar_result(&r) ? -1 : r.n_segments;
}
int64_t cc_diar_processed_ms(void) {
    struct transcribe_diarize_result r;
    return diar_result(&r) ? 0 : r.processed_ms;
}
int32_t cc_diar_turn(int32_t i, int64_t *t0, int64_t *t1) {
    struct transcribe_speaker_segment s;
    if (!g_diar) return 0;
    p_transcribe_speaker_segment_init(&s);
    if (p_transcribe_diarize_get_segment(g_diar, i, &s)) return 0;
    *t0 = s.t0_ms;
    *t1 = s.t1_ms;
    return s.speaker_id;
}
