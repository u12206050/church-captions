// The Mac's own sound, through a Core Audio process tap (macOS 14.4+). No virtual driver needed;
// macOS asks the user for permission the first time.
#import <CoreAudio/AudioHardwareTapping.h>
#import <CoreAudio/CATapDescription.h>
#import <CoreAudio/CoreAudio.h>
#import <Foundation/Foundation.h>
#include "cc_native.h"
#define MA_NO_DEVICE_IO
#include "vendor/miniaudio.h"

static AudioObjectID g_tap = kAudioObjectUnknown, g_agg = kAudioObjectUnknown;
static AudioDeviceIOProcID g_proc;
static ma_resampler g_rs;
static bool g_rs_ok;
static UInt32 g_channels;

static int fail(NSString *what, OSStatus st) {
    cc_audio_set_error([NSString stringWithFormat:@"%@ (error %d)", what, (int)st].UTF8String);
    cc_tap_stop();
    return -1;
}
static OSStatus on_audio(AudioObjectID dev, const AudioTimeStamp *now, const AudioBufferList *in,
                         const AudioTimeStamp *t, AudioBufferList *out, const AudioTimeStamp *ot, void *user) {
    (void)dev; (void)now; (void)t; (void)out; (void)ot; (void)user;
    if (!in || !in->mNumberBuffers || !in->mBuffers[0].mData) return noErr;
    const float *src = in->mBuffers[0].mData;
    UInt32 ch = in->mBuffers[0].mNumberChannels ? in->mBuffers[0].mNumberChannels : g_channels;
    ma_uint64 left = in->mBuffers[0].mDataByteSize / sizeof(float) / ch;
    float mono[1024], res[1024];
    while (left) {
        ma_uint64 n = left < 1024 ? left : 1024;
        for (ma_uint64 i = 0; i < n; i++) {
            float s = 0;
            for (UInt32 c = 0; c < ch; c++) s += src[i * ch + c];
            mono[i] = s / (float)ch;
        }
        ma_uint64 used = n, made = 1024;
        ma_resampler_process_pcm_frames(&g_rs, mono, &used, res, &made);
        cc_audio_push(res, (size_t)made);
        if (!used) break;
        src += used * ch;
        left -= used;
    }
    return noErr;
}

int cc_tap_start(void) {
    if (@available(macOS 14.4, *)) {
        CATapDescription *d = [[CATapDescription alloc] initMonoGlobalTapButExcludeProcesses:@[]];
        d.name = @"Church Captions";
        d.privateTap = YES;
        d.muteBehavior = CATapUnmuted;
        OSStatus st = AudioHardwareCreateProcessTap(d, &g_tap);
        if (st) return fail(@"Computer audio is not allowed yet. Turn it on in System Settings, "
                             "Privacy & Security, Screen & System Audio Recording", st);
        AudioStreamBasicDescription f = {0};
        UInt32 size = sizeof f;
        AudioObjectPropertyAddress a = {kAudioTapPropertyFormat, kAudioObjectPropertyScopeGlobal,
                                        kAudioObjectPropertyElementMain};
        if ((st = AudioObjectGetPropertyData(g_tap, &a, 0, NULL, &size, &f))) return fail(@"read audio format", st);
        g_channels = f.mChannelsPerFrame ? f.mChannelsPerFrame : 1;
        NSDictionary *agg = @{
            @kAudioAggregateDeviceNameKey: @"Church Captions",
            @kAudioAggregateDeviceUIDKey: NSUUID.UUID.UUIDString,
            @kAudioAggregateDeviceIsPrivateKey: @YES,
            @kAudioAggregateDeviceTapAutoStartKey: @YES,
            @kAudioAggregateDeviceTapListKey: @[@{@kAudioSubTapUIDKey: d.UUID.UUIDString,
                                                  @kAudioSubTapDriftCompensationKey: @YES}],
        };
        if ((st = AudioHardwareCreateAggregateDevice((__bridge CFDictionaryRef)agg, &g_agg)))
            return fail(@"open computer audio", st);
        ma_resampler_config rc = ma_resampler_config_init(ma_format_f32, 1, (ma_uint32)f.mSampleRate, 16000,
                                                          ma_resample_algorithm_linear);
        rc.linear.lpfOrder = 8;
        if (ma_resampler_init(&rc, NULL, &g_rs)) return fail(@"prepare computer audio", 0);
        g_rs_ok = true;
        if ((st = AudioDeviceCreateIOProcID(g_agg, on_audio, NULL, &g_proc)) || (st = AudioDeviceStart(g_agg, g_proc)))
            return fail(@"start computer audio", st);
        return 0;
    }
    cc_audio_set_error("Computer audio needs macOS 14.4 or newer. Use the microphone instead.");
    return -1;
}
void cc_tap_stop(void) {
    if (@available(macOS 14.4, *)) {
        if (g_proc) { AudioDeviceStop(g_agg, g_proc); AudioDeviceDestroyIOProcID(g_agg, g_proc); }
        if (g_agg) AudioHardwareDestroyAggregateDevice(g_agg);
        if (g_tap) AudioHardwareDestroyProcessTap(g_tap);
    }
    if (g_rs_ok) ma_resampler_uninit(&g_rs, NULL);
    g_proc = NULL; g_agg = g_tap = kAudioObjectUnknown; g_rs_ok = false;
}
