package org.churchcaptions;

import android.annotation.SuppressLint;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.Context;
import android.content.Intent;
import android.content.pm.ServiceInfo;
import android.media.AudioFormat;
import android.media.AudioRecord;
import android.media.AudioRecordingConfiguration;
import android.media.AudioManager;
import android.media.MediaRecorder;
import android.os.Build;
import android.os.IBinder;
import android.os.PowerManager;
import android.os.Process;
import android.os.SystemClock;
import java.util.List;
import org.json.JSONArray;
import org.json.JSONObject;

/**
 * Listens. A foreground service, so Android lets it keep the microphone and the processor while
 * another app is in front or the screen is off. Its notice shows the verse being read and a Stop
 * button.
 */
public final class ListenService extends Service implements Core.Watcher {
    private static final String CHANNEL = "listening", STOP = "stop";
    private static final int RATE = 16000, NOTE = 1;
    /** Eight steps of a 16-bit sample: what some phones make up when there is no microphone. */
    private static final float HISS = 1 / 4096f;

    /** Why there is no sound although the app is listening, or "". */
    static volatile String trouble = "";
    static volatile boolean running;
    /** A sound file to play in place of the microphone, in test builds. */
    static String play;

    private volatile boolean recording;
    /** Another app has the microphone, so silence is expected. */
    private volatile boolean silenced;
    private Thread recorder;
    private PowerManager.WakeLock awake;
    private String shown = "";
    private long shownAt;

    static void start(Context c) { c.startForegroundService(new Intent(c, ListenService.class)); }
    static void stop(Context c) { if (running) c.startService(new Intent(c, ListenService.class).setAction(STOP)); }

    @Override public IBinder onBind(Intent i) { return null; }

    @Override public int onStartCommand(Intent intent, int flags, int id) {
        if (intent != null && STOP.equals(intent.getAction())) { finish(); return START_NOT_STICKY; }
        if (running) return START_NOT_STICKY;
        NotificationChannel ch = new NotificationChannel(CHANNEL, Look.say(this, "Listening", "Lytter"), NotificationManager.IMPORTANCE_LOW);
        ch.setDescription(Look.say(this, "Shown while Church Captions is listening", "Vises mens Church Captions lytter"));
        getSystemService(NotificationManager.class).createNotificationChannel(ch);
        Notification n = note(Look.say(this, "Writing down what is said", "Skriver ned det som blir sagt"));
        if (Build.VERSION.SDK_INT >= 30) startForeground(NOTE, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE);
        else startForeground(NOTE, n);
        running = true;
        trouble = "";
        awake = getSystemService(PowerManager.class).newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "ChurchCaptions:listening");
        awake.acquire();
        Core.send(play == null ? "start" : "play " + play);
        recording = play == null;
        if (recording) { recorder = new Thread(this::record, "microphone"); recorder.start(); }
        play = null;
        Core.add(this);
        return START_NOT_STICKY;
    }

    private void finish() {
        if (running) {
            running = false;
            recording = false;
            Core.send("stop");
            Core.remove(this);
            if (awake != null && awake.isHeld()) awake.release();
        }
        stopForeground(STOP_FOREGROUND_REMOVE);
        stopSelf();
    }

    @Override public void onDestroy() { finish(); super.onDestroy(); }

    @SuppressLint("MissingPermission") // asked for before the service starts
    private void record() {
        Process.setThreadPriority(Process.THREAD_PRIORITY_URGENT_AUDIO);
        float[] block = new float[RATE / 25];
        while (recording) {
            AudioRecord mic = null;
            try {
                int least = AudioRecord.getMinBufferSize(RATE, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_FLOAT);
                // The recognition source leaves out the processing meant for phone calls, which
                // takes a voice at the far end of a hall for noise.
                mic = new AudioRecord.Builder()
                    .setAudioSource(MediaRecorder.AudioSource.VOICE_RECOGNITION)
                    .setAudioFormat(new AudioFormat.Builder().setSampleRate(RATE).setChannelMask(AudioFormat.CHANNEL_IN_MONO).setEncoding(AudioFormat.ENCODING_PCM_FLOAT).build())
                    .setBufferSizeInBytes(Math.max(least, RATE * 4))
                    .build();
                mic.startRecording();
                if (mic.getRecordingState() != AudioRecord.RECORDSTATE_RECORDING) throw new IllegalStateException("not recording");
                watchForOthers(mic);
                // A working microphone always gives some noise. Less than that means that it is
                // switched off or has failed, which Android does not say.
                int still = 0;
                while (recording && still < 10 * RATE) {
                    int n = mic.read(block, 0, block.length, AudioRecord.READ_BLOCKING);
                    if (n < 0) throw new IllegalStateException("read " + n);
                    Core.sound(block, n);
                    boolean silent = true;
                    for (int i = 0; i < n && silent; i++) silent = Math.abs(block[i]) <= HISS;
                    if (silent && !silenced) {
                        still += n;
                        if (still >= 3 * RATE) trouble = Look.say(this, "No sound from the microphone. Is it switched off, or covered?", "Ingen lyd fra mikrofonen. Er den slått av, eller dekket til?");
                    } else if (still > 0) {
                        still = 0;
                        if (!silenced) trouble = "";
                    }
                }
            } catch (RuntimeException e) {
                // Another app may hold the microphone, or a headset was unplugged. Keep trying.
                android.util.Log.w("captions", "microphone", e);
                if (recording) trouble = Look.say(this, "The microphone is not available. Trying again…", "Mikrofonen er ikke tilgjengelig. Prøver igjen…");
                SystemClock.sleep(1000);
            } finally {
                if (mic != null) mic.release();
            }
        }
        trouble = "";
    }

    /** Android gives an app silence, without an error, while a call or another app has the microphone. */
    private void watchForOthers(AudioRecord mic) {
        silenced = false;
        if (Build.VERSION.SDK_INT < 29) return;
        int session = mic.getAudioSessionId();
        mic.registerAudioRecordingCallback(Runnable::run, new AudioManager.AudioRecordingCallback() {
            @Override public void onRecordingConfigChanged(List<AudioRecordingConfiguration> all) {
                for (AudioRecordingConfiguration c : all)
                    if (c.getClientAudioSessionId() == session) {
                        silenced = c.isClientSilenced();
                        trouble = silenced ? Look.say(ListenService.this, "The microphone is switched off, or another app is using it. Listening goes on when it is free.", "Mikrofonen er slått av, eller en annen app bruker den. Appen lytter videre når den er ledig.") : "";
                    }
            }
        });
    }

    @Override public void onState(JSONObject s) {
        if (s.optString("status").equals("broken")) { finish(); return; }
        String text = "";
        JSONObject card = s.optJSONObject("card");
        JSONArray latest = s.optJSONArray("latest");
        if (card != null) text = Look.say(this, "Reading ", "Leser ") + card.optString("label");
        else if (latest != null && latest.length() > 0) text = latest.optJSONObject(latest.length() - 1).optString("text");
        // Android limits how often a notice may change.
        long now = SystemClock.elapsedRealtime();
        if (text.isEmpty() || text.equals(shown) || now - shownAt < 1500) return;
        shown = text;
        shownAt = now;
        getSystemService(NotificationManager.class).notify(NOTE, note(text));
    }

    private Notification note(String text) {
        PendingIntent open = PendingIntent.getActivity(this, 0, new Intent(this, MainActivity.class).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP), PendingIntent.FLAG_IMMUTABLE);
        PendingIntent stop = PendingIntent.getService(this, 1, new Intent(this, ListenService.class).setAction(STOP), PendingIntent.FLAG_IMMUTABLE);
        Notification.Builder b = new Notification.Builder(this, CHANNEL)
            .setSmallIcon(R.drawable.note).setContentTitle(Look.say(this, "Church Captions is listening", "Church Captions lytter")).setContentText(text)
            .setContentIntent(open).setOngoing(true).setOnlyAlertOnce(true).setCategory(Notification.CATEGORY_SERVICE)
            .addAction(new Notification.Action.Builder(null, Look.say(this, "Stop", "Stopp"), stop).build());
        if (Build.VERSION.SDK_INT >= 31) b.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE);
        return b.build();
    }
}
