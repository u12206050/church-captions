// phone.h for Java (org.churchcaptions.Core). Text crosses as UTF-8 bytes, since JNI's own string
// calls use a different encoding for some letters.
#include <stdint.h>
#ifdef __ANDROID__
#include "phone.h"
#include <jni.h>
#include <stdlib.h>
#include <string.h>

static char *text(JNIEnv *e, jbyteArray a) {
    jsize n = (*e)->GetArrayLength(e, a);
    char *s = malloc((size_t)n + 1);
    if (!s) abort();
    (*e)->GetByteArrayRegion(e, a, 0, n, (jbyte *)s);
    s[n] = 0;
    return s;
}

static void start0(JNIEnv *e, jclass c, jbyteArray engine, jbyteArray models, jbyteArray bibles, jbyteArray files,
                   jbyteArray spoken, jbyteArray shown) {
    (void)c;
    char *d[6] = {text(e, engine), text(e, models), text(e, bibles), text(e, files), text(e, spoken), text(e, shown)};
    cp_languages(d[4], d[5]);
    cp_start(d[0], d[1], d[2], d[3], 1);
    for (int i = 0; i < 6; i++) free(d[i]);
}
static void send0(JNIEnv *e, jclass c, jbyteArray command) {
    (void)c;
    char *s = text(e, command);
    cp_send(s);
    free(s);
}
// The newest state, or null when it is the one numbered seen[0].
static jbyteArray state0(JNIEnv *e, jclass c, jlongArray seen) {
    (void)c;
    jlong at;
    (*e)->GetLongArrayRegion(e, seen, 0, 1, &at);
    uint64_t v = (uint64_t)at;
    char *s = cp_state(&v);
    if (!s) return NULL;
    at = (jlong)v;
    (*e)->SetLongArrayRegion(e, seen, 0, 1, &at);
    jsize n = (jsize)strlen(s);
    jbyteArray out = (*e)->NewByteArray(e, n);
    if (out) (*e)->SetByteArrayRegion(e, out, 0, n, (const jbyte *)s);
    cp_free(s);
    return out;
}
static jfloat level(JNIEnv *e, jclass c) { (void)e; (void)c; return cp_level(); }
static void sound(JNIEnv *e, jclass c, jfloatArray samples, jint count) {
    (void)c;
    jfloat *s = (*e)->GetFloatArrayElements(e, samples, NULL);
    if (!s) return;
    cp_sound(s, (size_t)count);
    (*e)->ReleaseFloatArrayElements(e, samples, s, JNI_ABORT);
}

// Blood keeps every symbol but its own exports to itself, so Java is told where these are when it
// loads the library (JNI_OnLoad in phone.blood).
int32_t cc_jni_load(uint64_t vm) {
    static const JNINativeMethod all[] = {
        {"start0", "([B[B[B[B[B[B)V", start0}, {"send0", "([B)V", send0}, {"state0", "([J)[B", state0},
        {"level", "()F", level}, {"sound", "([FI)V", sound},
    };
    JNIEnv *e;
    JavaVM *java = (JavaVM *)(uintptr_t)vm;
    if ((*java)->GetEnv(java, (void **)&e, JNI_VERSION_1_6)) return -1;
    jclass c = (*e)->FindClass(e, "org/churchcaptions/Core");
    if (!c || (*e)->RegisterNatives(e, c, all, sizeof all / sizeof *all)) return -1;
    return JNI_VERSION_1_6;
}
#else
int32_t cc_jni_load(uint64_t vm) { (void)vm; return -1; }
#endif
