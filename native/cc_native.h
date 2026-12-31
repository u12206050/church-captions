// Flat C surface used from Blood (see ../engine.blood). Everything returns plain ints/bytes.
#pragma once
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

// On a phone the app records and says where its files are; phone.c is the way in.
#ifdef __APPLE__
#include <TargetConditionals.h>
#endif
#if defined(__ANDROID__) || (defined(TARGET_OS_IPHONE) && TARGET_OS_IPHONE)
#define CC_PHONE 1
#endif

// ---- speech engine (engine.c) ----
int32_t cc_engine_load(const uint8_t *dir, size_t dir_len);            // 0 = ok
int32_t cc_engine_open(int32_t role, const uint8_t *path, size_t len, int32_t force_cpu); // role 0 ASR, 1 VAD, 2 DIAR, 3 LANGID
void    cc_asr_language(const uint8_t *code, size_t len);              // before opening role 0
void    cc_engine_close(void);
size_t  cc_engine_error(uint8_t *out, size_t cap);
size_t  cc_engine_backend(uint8_t *out, size_t cap);
int32_t cc_asr_run(const float *pcm, size_t n, int32_t clean);         // word count, <0 = error
int64_t cc_asr_word(int32_t i, uint8_t *out, size_t cap, int32_t *t0_ms, int32_t *t1_ms); // bytes
size_t  cc_asr_text(uint8_t *out, size_t cap);
int32_t cc_vad_feed(const float *pcm, size_t n, float *probs, size_t cap); // probs written, <0 = error
void    cc_vad_reset(void);
int32_t cc_diar_begin(void);
int32_t cc_diar_delay_ms(void);                                        // how late the turns come
int32_t cc_engine_on_cpu(void);                                        // 1 = no graphics chip
int32_t cc_diar_feed(const float *pcm, size_t n);                      // turn count, <0 = error
int64_t cc_diar_processed_ms(void);
int32_t cc_diar_turn(int32_t i, int64_t *t0_ms, int64_t *t1_ms);       // speaker id (1-based), 0 = none

// ---- translation (translate.c), nothing leaves the device ----
typedef int32_t (*cc_translator)(const char *from, const char *to, const char *text, char *out, int32_t cap);
void    cc_translate_with(cc_translator t);                            // a phone app hands in its own
int32_t cc_translate(const uint8_t *from, size_t from_len, const uint8_t *to, size_t to_len,
                     const uint8_t *text, size_t len, uint8_t *out, size_t cap); // bytes, or one of these:
enum { CC_NO_TRANSLATOR = -1, CC_NO_LANGUAGE = -2, CC_NOT_TRANSLATED = -3 };

// ---- audio (audio.c, tap_mac.m) ----
enum { CC_SRC_MIC = 0, CC_SRC_SYSTEM = 1, CC_SRC_FILE = 2 };
int32_t cc_audio_refresh(void);                                        // input device count
size_t  cc_audio_device_name(int32_t i, uint8_t *out, size_t cap);
int32_t cc_audio_start(int32_t source, int32_t device, const uint8_t *path, size_t len); // device -1 = default
void    cc_audio_stop(void);
size_t  cc_audio_read(float *out, size_t cap);                         // 16 kHz mono samples
int32_t cc_audio_finished(void);                                       // 1 = file fully read
uint64_t cc_audio_dropped(void);
size_t  cc_audio_error(uint8_t *out, size_t cap);
void    cc_sleep_ms(uint32_t ms);
uint64_t cc_now_ms(void);

// ---- places (paths.c), UTF-8 with forward slashes, 0 = unknown ----
size_t cc_exe_dir(uint8_t *out, size_t cap);
size_t cc_data_dir(uint8_t *out, size_t cap);                          // created if missing
size_t cc_documents_dir(uint8_t *out, size_t cap);                     // created if missing
size_t cc_stamp(uint8_t *out, size_t cap);                             // "2026-12-30 10.15"

// ---- shared by audio.c and tap_mac.m ----
void cc_audio_push(const float *mono16k, size_t n);
void cc_audio_set_error(const char *msg);
int  cc_tap_start(void);   // 0 = ok (macOS only)
void cc_tap_stop(void);
