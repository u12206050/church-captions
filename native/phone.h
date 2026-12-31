// What the Android and iPhone apps call. Safe from any thread.
#pragma once
#include <stddef.h>
#include <stdint.h>

// Starts the app's core on a thread of its own. Folders: the speech engine, the models, the Bibles
// that come with the app, and the app's own files. Later calls do nothing.
void cp_start(const char *engine, const char *models, const char *bibles, const char *files, int force_cpu);
// The languages to begin with, "en" or "no": the one spoken and the one shown. Call it before cp_start.
void cp_languages(const char *spoken, const char *shown);
// Something in the app that can translate, called on a thread of its own (cc_translator in cc_native.h).
void cp_translate_with(int32_t (*t)(const char *from, const char *to, const char *text, char *out, int32_t cap));
// One command, such as "start", "stop" or "find John 3:16" (see Core.obey in phone.blood).
void cp_send(const char *command);
// What to show, as JSON, when it is newer than *seen; NULL when it is not. Free it with cp_free.
char *cp_state(uint64_t *seen);
void cp_free(char *state);
// Loudness now, 0 to 1.
float cp_level(void);
// Sound from the microphone: 16 kHz, one channel, -1 to 1.
void cp_sound(const float *samples, size_t count);
