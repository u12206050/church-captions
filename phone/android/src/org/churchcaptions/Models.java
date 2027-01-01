package org.churchcaptions;

import android.content.Context;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;

/** The speech files, fetched once, and those for a language only when it is spoken. An interrupted download carries on where it stopped. */
final class Models {
    interface Progress { void at(long done, long total); }

    private static final String HUB = "https://huggingface.co/";
    /** Name, place, checksum, size, and the language it is for, if not for all. */
    private static final String[][] FILES = {
        {"silero-vad-v6.2-F32.gguf", "handy-computer/silero-vad-v6.2-gguf/resolve/a9b2d61c20ae4ddf3644edb34969e8185a485448/", "0d871a800c420fdd5d1b17a3aea4296d1c39608f0ff4a9295eb76457eb1c88e6", "1241056", ""},
        {"Nemotron-3-Diarization-Q8_0.gguf", "handy-computer/Nemotron-3-Diarization-gguf/resolve/dfb4385f5adcd8a108821404b787dbf3835b4590/", "8bb6dbb3de10c94f2b413e83e0219f6a7c4a86e3a9be3074e2b46e17b9770028", "108664384", ""},
        {"cohere-transcribe-2.0-nano-Q8_0.gguf", "handy-computer/cohere-transcribe-2.0-nano-gguf/resolve/e964315c3683c5c767418452ccce0819f455ac11/", "2afb16bce03e75f2c25aefc3dbc0eaba8734a98a6ddb3bba50147d6b6fcbcd89", "527797280", "en"},
        {"pianissimo-no-Q4_K_M.gguf", "KlangAI/pianissimo-no-gguf/resolve/5ed9d63ae367a4e9d8e0136452d63882c1bbecf8/", "108cfbfc3f4b5b716f965f0e396e0ab9e9d9bc93b23f5c1f2a4f4cf90c933fb4", "489124576", "no"},
    };

    static File dir(Context c) { return new File(c.getFilesDir(), "models"); }

    /** What is still to be fetched to listen to a language. */
    static long missing(Context c, String language) {
        long n = 0;
        for (String[] f : FILES) if (needed(f, language) && !new File(dir(c), f[0]).isFile()) n += Long.parseLong(f[3]);
        return n;
    }
    private static boolean needed(String[] f, String language) { return f[4].isEmpty() || f[4].equals(language); }

    /** Files get their final name only after they have been checked. */
    static boolean ready(Context c, String language) { return missing(c, language) == 0; }

    /** Fetches what is missing. Runs until done, an error, or the thread is interrupted. */
    static void fetch(Context c, String language, Progress progress) throws IOException {
        dir(c).mkdirs();
        long total = missing(c, language), missing = total + (50L << 20) - dir(c).getUsableSpace();
        for (File f : dir(c).listFiles()) if (f.getName().endsWith(".part")) missing -= f.length();
        if (missing > 0) throw new IOException(Look.say(c, "This phone is too full. Free up " + (missing / 1000000 + 1) + " MB first.", "Telefonen er for full. Frigjør " + (missing / 1000000 + 1) + " MB først."));
        long before = 0;
        for (String[] f : FILES) {
            File file = new File(dir(c), f[0]);
            if (!needed(f, language) || file.isFile()) continue;
            long size = Long.parseLong(f[3]);
            File part = new File(dir(c), f[0] + ".part");
            if (part.length() < size) get(c, HUB + f[1] + f[0], part, before, total, progress);
            if (!sha256(part).equals(f[2])) {
                part.delete();
                throw new IOException(Look.say(c, "A file arrived damaged. Please try again.", "En fil ble skadet på veien. Prøv igjen."));
            }
            if (!part.renameTo(file)) throw new IOException(Look.say(c, "The file could not be saved.", "Filen kunne ikke lagres."));
            before += size;
            progress.at(before, total);
        }
    }

    private static void get(Context c, String url, File part, long before, long total, Progress progress) throws IOException {
        HttpURLConnection h = (HttpURLConnection) new URL(url).openConnection();
        h.setConnectTimeout(20000);
        h.setReadTimeout(20000);
        long have = part.length();
        if (have > 0) h.setRequestProperty("Range", "bytes=" + have + "-");
        try {
            int code = h.getResponseCode();
            if (code != 200 && code != 206) throw new IOException(Look.say(c, "The download site answered with error ", "Nedlastingssiden svarte med feil ") + code + ".");
            if (code == 200) have = 0;
            byte[] buffer = new byte[1 << 16];
            try (InputStream in = h.getInputStream(); FileOutputStream out = new FileOutputStream(part, code == 206)) {
                for (int n; (n = in.read(buffer)) > 0; ) {
                    if (Thread.interrupted()) throw new IOException("Stopped.");
                    out.write(buffer, 0, n);
                    have += n;
                    progress.at(before + have, total);
                }
            }
        } finally { h.disconnect(); }
    }

    private static String sha256(File f) throws IOException {
        try (InputStream in = new FileInputStream(f)) {
            MessageDigest d = MessageDigest.getInstance("SHA-256");
            byte[] buffer = new byte[1 << 16];
            for (int n; (n = in.read(buffer)) > 0; ) d.update(buffer, 0, n);
            StringBuilder s = new StringBuilder();
            for (byte b : d.digest()) s.append(String.format("%02x", b));
            return s.toString();
        } catch (NoSuchAlgorithmException e) { throw new IOException(e); }
    }

    static void copy(InputStream in, OutputStream out) throws IOException {
        byte[] buffer = new byte[1 << 16];
        for (int n; (n = in.read(buffer)) > 0; ) out.write(buffer, 0, n);
    }
}
