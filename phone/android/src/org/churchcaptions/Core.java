package org.churchcaptions;

import android.content.Context;
import android.os.Handler;
import android.os.Looper;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.util.concurrent.CopyOnWriteArrayList;
import org.json.JSONException;
import org.json.JSONObject;

/** The way to the shared core (phone.blood): text commands in, the state to show out. */
final class Core {
    interface Watcher { void onState(JSONObject state); }

    private static final Handler MAIN = new Handler(Looper.getMainLooper());
    private static final CopyOnWriteArrayList<Watcher> watchers = new CopyOnWriteArrayList<>();
    private static JSONObject last;
    private static boolean started;

    static { System.loadLibrary("captions"); }

    private static native void start0(byte[] engine, byte[] models, byte[] bibles, byte[] files, byte[] spoken, byte[] shown);
    private static native void send0(byte[] command);
    private static native byte[] state0(long[] seen);
    static native float level();
    /** 16 kHz, one channel. */
    static native void sound(float[] samples, int count);

    static File bibles(Context c) { return new File(c.getFilesDir(), "bibles"); }

    /** Starts the core once the speech files are there. Call from the main thread. */
    static void start(Context c, String spoken, String shown) {
        if (started) return;
        started = true;
        Context app = c.getApplicationContext();
        new Thread(() -> {
            File included = new File(app.getFilesDir(), "included");
            try { unpack(app, included); } catch (IOException e) { android.util.Log.e("captions", "Bibles", e); }
            bibles(app).mkdirs();
            start0(utf8(app.getApplicationInfo().nativeLibraryDir), utf8(Models.dir(app).getPath()), utf8(included.getPath()), utf8(app.getFilesDir().getPath()), utf8(spoken), utf8(shown));
            watch();
        }, "state").start();
    }

    static void send(String command) { if (started) send0(utf8(command)); }

    static void add(Watcher w) { watchers.add(w); if (last != null) w.onState(last); }
    static void remove(Watcher w) { watchers.remove(w); }

    private static void watch() {
        long[] seen = {0};
        while (true) {
            // With nobody watching there is nothing to do but wait.
            byte[] raw = watchers.isEmpty() ? null : state0(seen);
            if (raw != null) {
                try {
                    JSONObject state = new JSONObject(new String(raw, StandardCharsets.UTF_8));
                    MAIN.post(() -> { last = state; for (Watcher w : watchers) w.onState(state); });
                } catch (JSONException e) { android.util.Log.e("captions", "state", e); }
            }
            android.os.SystemClock.sleep(watchers.isEmpty() ? 300 : 60);
        }
    }

    /** The included Bibles, as files the core can read. */
    private static void unpack(Context c, File to) throws IOException {
        to.mkdirs();
        for (String name : c.getAssets().list("bibles")) {
            File file = new File(to, name);
            try (InputStream in = c.getAssets().open("bibles/" + name)) {
                if (file.length() == in.available()) continue;
                File part = new File(to, name + ".part");
                try (FileOutputStream out = new FileOutputStream(part)) { Models.copy(in, out); }
                if (!part.renameTo(file)) throw new IOException("could not write " + file);
            }
        }
    }

    private static byte[] utf8(String s) { return s.getBytes(StandardCharsets.UTF_8); }
}
