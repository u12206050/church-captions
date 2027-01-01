package org.churchcaptions;

import android.Manifest;
import android.app.Activity;
import android.app.AlertDialog;
import android.content.Intent;
import android.content.pm.ApplicationInfo;
import android.content.pm.PackageManager;
import android.content.res.Configuration;
import android.graphics.Insets;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.provider.OpenableColumns;
import android.provider.Settings;
import android.text.InputType;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.view.WindowInsets;
import android.view.WindowInsetsController;
import android.view.WindowManager;
import android.view.inputmethod.EditorInfo;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import android.widget.Toast;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Date;
import java.util.List;
import java.util.Locale;
import org.json.JSONArray;
import org.json.JSONObject;

/** The one screen: the words, the verses being read, and a bar of large buttons. */
public final class MainActivity extends Activity implements Core.Watcher {
    private static final int ASK_MIC = 1, SAVE_FILE = 2, PICK_BIBLE = 3;

    private final Handler clock = new Handler(Looper.getMainLooper());
    private Look look;
    private Ui ui;
    private JSONObject state = new JSONObject();

    private LinearLayout root, page, panel, verses;
    private ScrollView words, card;
    private TextView notice, start, newest, waiting, reference, live;
    private View level;
    private Thread fetching;
    /** What the core was last told, and how far the file for another language is. */
    private String spokenNow, shownNow, arriving = "";

    /** What each paragraph view shows, to leave unchanged ones alone. */
    private final List<String> keys = new ArrayList<>();
    private int firstShown = -1;
    private boolean follow = true;
    private String cardKey = "", cardPlace = "";
    private long exported = -1, notFound = -1;
    private Runnable afterExport;

    @Override protected void onCreate(Bundle saved) {
        super.onCreate(saved);
        look = new Look(this);
        build();
        if (Models.ready(this, look.spoken)) begin();
        test(getIntent());
    }

    @Override protected void onNewIntent(Intent i) { super.onNewIntent(i); test(i); }

    /** Test builds can play a sound file in place of the microphone. */
    private void test(Intent i) {
        if ((getApplicationInfo().flags & ApplicationInfo.FLAG_DEBUGGABLE) == 0 || i.getStringExtra("play") == null) return;
        ListenService.play = i.getStringExtra("play");
        listen();
    }

    private void begin() {
        Core.start(this, look.spoken, look.shown);
        spokenNow = look.spoken;
        shownNow = look.shown;
        Core.send("translation " + look.translation);
        Core.send("translation " + look.bibel);
        Core.send("sentences " + look.sentences);
        Core.send("english " + (look.englishOnly ? 1 : 0));
        Core.send("wait " + look.hold);
    }

    @Override protected void onStart() {
        super.onStart();
        Core.send("quiet 0");
        Core.add(this);
        clock.post(tick);
    }

    @Override protected void onStop() {
        clock.removeCallbacks(tick);
        Core.remove(this);
        // Nobody is reading along: listening goes on, without redrawing every word.
        Core.send("quiet 1");
        super.onStop();
    }

    @Override public void onConfigurationChanged(Configuration c) { super.onConfigurationChanged(c); build(); onState(state); }

    /** Loudness, and anything the service has to say. */
    private final Runnable tick = new Runnable() {
        @Override public void run() {
            if (level != null) level.setScaleX(ListenService.running ? Math.min(1, Core.level() * 1.6f) : 0);
            status();
            clock.postDelayed(this, 100);
        }
    };

    // ---- building the screen ----

    private void build() {
        ui = new Ui(this, look);
        keys.clear();
        firstShown = -1;
        cardKey = cardPlace = "";
        root = ui.column();
        root.setBackgroundColor(look.bg);
        setContentView(root);
        bars();
        if (!Models.ready(this, look.spoken)) { welcome(); return; }

        notice = ui.text("", 17, look.text, false);
        notice.setBackgroundColor(look.panel);
        notice.setPadding(ui.dp(16), ui.dp(10), ui.dp(16), ui.dp(10));
        root.addView(notice, ui.wide());

        boolean beside = beside();
        LinearLayout body = beside ? ui.row() : ui.column();
        body.setGravity(Gravity.TOP);
        root.addView(body, ui.filling(false, 1));

        FrameLayout left = new FrameLayout(this);
        words = new ScrollView(this);
        words.setFillViewport(true);
        page = ui.column();
        page.setPadding(ui.dp(18), ui.dp(12), ui.dp(18), ui.dp(16));
        page.setGravity(look.layout == Look.LATEST ? Gravity.BOTTOM : Gravity.TOP);
        waiting = ui.text(look.t("Waiting for ", "Venter på ") + look.theSpoken() + "…", Math.max(17, look.words() * 0.65f), look.quiet, false);
        words.addView(page);
        words.setOnScrollChangeListener((v, x, y, ox, oy) -> {
            boolean end = y + words.getHeight() >= page.getHeight() - ui.dp(24);
            if (end) follow = true; else if (y < oy) follow = false;
            newest.setVisibility(follow ? View.GONE : View.VISIBLE);
        });
        page.addOnLayoutChangeListener((v, l, t, r, b, ol, ot, or, ob) -> { if (follow) words.post(() -> words.scrollTo(0, page.getHeight())); });
        left.addView(words);
        newest = ui.button(look.t("↓  Newest words", "↓  Nyeste ord"), look.accent, look.bg, () -> { follow = true; Core.send("recent"); words.scrollTo(0, page.getHeight()); newest.setVisibility(View.GONE); });
        newest.setVisibility(View.GONE);
        FrameLayout.LayoutParams at = new FrameLayout.LayoutParams(-2, -2, Gravity.BOTTOM | Gravity.CENTER_HORIZONTAL);
        at.bottomMargin = ui.dp(10);
        left.addView(newest, at);
        body.addView(left, ui.filling(beside, beside ? 1.2f : 1));

        panel = ui.column();
        panel.setBackgroundColor(look.panel);
        panel.setPadding(ui.dp(12), ui.dp(4), ui.dp(12), ui.dp(4));
        LinearLayout head = ui.row();
        reference = ui.text("", 21, look.accent, true);
        reference.setPadding(ui.dp(6), ui.dp(8), 0, ui.dp(8));
        reference.setAccessibilityHeading(true);
        head.addView(reference, new LinearLayout.LayoutParams(0, -2, 1));
        TextView hide = ui.plain(look.panelOpen || beside ? look.t("Hide", "Skjul") : look.t("Show", "Vis"), () -> { look.panelOpen = !look.panelOpen; look.save(); build(); onState(state); });
        hide.setContentDescription(look.panelOpen ? look.t("Hide the verses", "Skjul versene") : look.t("Show the verses", "Vis versene"));
        if (!beside) head.addView(hide);
        panel.addView(head, ui.wide());
        card = new ScrollView(this);
        verses = ui.column();
        card.addView(verses);
        panel.addView(card, ui.filling(false, 1));
        LinearLayout steps = ui.row();
        steps.addView(ui.outlined(look.t("‹  Before", "‹  Forrige"), () -> Core.send("step back")), ui.share());
        live = ui.button(look.t("Follow", "Følg"), look.accent, look.bg, () -> Core.send("latest"));
        live.setContentDescription(look.t("Follow the reading again", "Følg lesingen igjen"));
        steps.addView(live, ui.share());
        steps.addView(ui.outlined(look.t("After  ›", "Neste  ›"), () -> Core.send("step next")), ui.share());
        panel.addView(steps, ui.wide());
        boolean open = look.panelOpen || beside;
        card.setVisibility(open ? View.VISIBLE : View.GONE);
        steps.setVisibility(open ? View.VISIBLE : View.GONE);
        panel.setVisibility(View.GONE);
        View line = new View(this);
        line.setBackgroundColor(look.line);
        body.addView(line, beside ? new LinearLayout.LayoutParams(ui.dp(1), -1) : new LinearLayout.LayoutParams(-1, ui.dp(1)));
        body.addView(panel, open ? ui.filling(beside, beside ? 1 : 0.85f) : ui.wide());

        FrameLayout meter = new FrameLayout(this);
        meter.setBackgroundColor(look.panel);
        level = new View(this);
        level.setBackgroundColor(look.accent);
        level.setPivotX(0);
        level.setScaleX(0);
        meter.addView(level, new FrameLayout.LayoutParams(-1, -1));
        root.addView(meter, new LinearLayout.LayoutParams(-1, ui.dp(4)));

        LinearLayout bar = ui.row();
        bar.setPadding(ui.dp(8), ui.dp(8), ui.dp(8), ui.dp(8));
        start = ui.button("Start", look.go, look.onGo, this::startStop);
        bar.addView(start, new LinearLayout.LayoutParams(0, ui.dp(60), 1.7f));
        bar.addView(space());
        TextView small = ui.outlined("A −", () -> size(false)), big = ui.outlined("A +", () -> size(true));
        small.setContentDescription(look.t("Smaller text", "Mindre tekst"));
        big.setContentDescription(look.t("Larger text", "Større tekst"));
        bar.addView(small, new LinearLayout.LayoutParams(0, ui.dp(60), 1));
        bar.addView(space());
        bar.addView(big, new LinearLayout.LayoutParams(0, ui.dp(60), 1));
        bar.addView(space());
        bar.addView(ui.outlined(look.t("Menu", "Meny"), () -> new Menu(this, look, state).show()), new LinearLayout.LayoutParams(0, ui.dp(60), 1.2f));
        root.addView(bar, ui.wide());
        status();
    }

    /** Whether the verses stand beside the words, on a wide screen, or below them. */
    boolean beside() {
        Configuration c = getResources().getConfiguration();
        return c.screenWidthDp >= 600 && c.screenWidthDp > c.screenHeightDp;
    }

    private View space() {
        View v = new View(this);
        v.setLayoutParams(new LinearLayout.LayoutParams(ui.dp(6), 1));
        return v;
    }

    /** Room for the clock, the camera and the navigation bar, and icons that show on the colours. */
    private void bars() {
        root.setOnApplyWindowInsetsListener((v, in) -> {
            if (Build.VERSION.SDK_INT >= 30) {
                Insets i = in.getInsets(WindowInsets.Type.systemBars() | WindowInsets.Type.displayCutout() | WindowInsets.Type.ime());
                v.setPadding(i.left, i.top, i.right, i.bottom);
            } else v.setPadding(in.getSystemWindowInsetLeft(), in.getSystemWindowInsetTop(), in.getSystemWindowInsetRight(), in.getSystemWindowInsetBottom());
            return in;
        });
        if (Build.VERSION.SDK_INT >= 30) {
            getWindow().setDecorFitsSystemWindows(false);
            int light = WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS | WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS;
            root.post(() -> { if (getWindow().getInsetsController() != null) getWindow().getInsetsController().setSystemBarsAppearance(look.light() ? light : 0, light); });
        }
        getWindow().setStatusBarColor(look.bg);
        getWindow().setNavigationBarColor(look.bg);
    }

    /** The first time: fetching the speech files. */
    private void welcome() {
        ScrollView s = new ScrollView(this);
        LinearLayout all = ui.column();
        all.setPadding(ui.dp(24), ui.dp(32), ui.dp(24), ui.dp(24));
        s.addView(all);
        root.addView(s, new LinearLayout.LayoutParams(-1, -1));
        TextView title = ui.text("Church Captions", 32, look.text, true);
        title.setAccessibilityHeading(true);
        all.addView(title, ui.wide());
        String size = Models.missing(this, look.spoken) / 1000000 + "\u00a0MB";
        TextView what = ui.text(look.t("Writes down what is said, and shows the Bible verses being read.", "Skriver ned det som blir sagt, og viser bibelversene som blir lest."), 20, look.text, false);
        what.setPadding(0, ui.dp(16), 0, ui.dp(8));
        all.addView(what, ui.wide());
        // Both can be changed later, under Menu.
        if (fetching == null) {
            languages(all, look.t("Language spoken", "Språket som snakkes"), look.spoken, l -> { look.spoken = l; look.save(); build(); if (Models.ready(this, l)) begin(); });
            languages(all, look.t("Language shown", "Språket som vises"), look.shown, l -> { look.shown = l; look.save(); build(); });
        }
        TextView needs = ui.text(look.t("It needs its speech files once: " + size + ", best over Wi-Fi. After that it works without the internet, and nothing it hears leaves this phone.",
            "Den trenger talefilene sine én gang: " + size + ", helst over Wi-Fi. Etter det virker den uten internett, og ingenting den hører forlater denne telefonen."), 20, look.text, false);
        needs.setPadding(0, ui.dp(20), 0, ui.dp(24));
        all.addView(needs, ui.wide());
        TextView progress = ui.text("", 20, look.text, false);
        progress.setPadding(0, ui.dp(20), 0, 0);
        TextView get = ui.button(look.t("Download", "Last ned"), look.go, look.onGo, null);
        get.setOnClickListener(v -> fetch(get, progress));
        all.addView(get, new LinearLayout.LayoutParams(-1, ui.dp(64)));
        all.addView(progress, ui.wide());
        if (fetching != null) fetch(get, progress);
    }

    private void fetch(TextView button, TextView progress) {
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        button.setEnabled(false);
        button.setAlpha(0.5f);
        progress.setText(look.t("Starting…", "Starter…"));
        if (fetching != null) { fetching.interrupt(); }
        Thread before = fetching;
        String language = look.spoken;
        fetching = new Thread(() -> {
            try {
                if (before != null) before.join();
                Models.fetch(getApplicationContext(), language, telling(text -> progress.setText(text)));
                clock.post(() -> { fetching = null; getWindow().clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON); build(); begin(); });
            } catch (InterruptedException ignored) {
            } catch (IOException e) {
                clock.post(() -> {
                    fetching = null;
                    getWindow().clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
                    button.setEnabled(true);
                    button.setAlpha(1);
                    button.setText(look.t("Try again", "Prøv igjen"));
                    progress.setText(stopped(e));
                });
            }
        }, "download");
        fetching.start();
    }

    private interface Tell { void now(String text); }
    /** Says how far a download is, not too often. */
    private Models.Progress telling(Tell tell) {
        long[] shown = {0};
        return (done, total) -> {
            if (done - shown[0] < 2000000 && done != total) return;
            shown[0] = done;
            String text = done >= total ? look.t("Checking…", "Kontrollerer…")
                : look.t(done / 1000000 + " of " + total / 1000000 + " MB. Please keep this open.", done / 1000000 + " av " + total / 1000000 + " MB. La appen være åpen.");
            clock.post(() -> tell.now(text));
        };
    }
    private String stopped(IOException e) { return look.t("The download stopped. What has arrived is kept.", "Nedlastingen stoppet. Det som har kommet er tatt vare på.") + "\n\n" + e.getMessage(); }

    /** Another language is going to be spoken. The first time, its file has to be fetched. */
    void speak(String l) {
        if (l.equals(look.spoken) || fetching != null) return;
        if (Models.ready(this, l)) { look.spoken = l; changed(); return; }
        String size = Models.missing(this, l) / 1000000 + "\u00a0MB";
        new AlertDialog.Builder(this).setMessage(look.t((l.equals("no") ? "Norwegian" : "English") + " speech needs one more file: " + size + ", best over Wi-Fi.",
                (l.equals("no") ? "Norsk" : "Engelsk") + " tale trenger én fil til: " + size + ", helst over Wi-Fi."))
            .setPositiveButton(look.t("Download", "Last ned"), (d, w) -> {
                arriving = look.t("Starting…", "Starter…");
                fetching = new Thread(() -> {
                    try {
                        Models.fetch(getApplicationContext(), l, telling(text -> arriving = text));
                        clock.post(() -> { fetching = null; arriving = ""; look.spoken = l; changed(); });
                    } catch (IOException e) { clock.post(() -> { fetching = null; arriving = stopped(e); }); }
                }, "download");
                fetching.start();
            }).setNegativeButton(look.t("Not now", "Ikke nå"), null).show();
    }

    interface Chose { void at(String language); }

    /** Two large buttons to choose a language with. */
    void languages(LinearLayout into, String name, String chosen, Chose chose) {
        TextView t = ui.text(name, 18, look.quiet, false);
        t.setPadding(0, ui.dp(12), 0, ui.dp(2));
        into.addView(t, ui.wide());
        LinearLayout r = ui.row();
        for (String[] l : new String[][] {{"en", "English"}, {"no", "Norsk"}}) {
            LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(0, ui.dp(60), 1);
            p.setMargins(l[0].equals("en") ? 0 : ui.dp(6), ui.dp(4), 0, ui.dp(4));
            TextView b = ui.choice(l[1], l[0].equals(chosen), () -> chose.at(l[0]));
            b.setContentDescription(name + ": " + l[1]);
            r.addView(b, p);
        }
        into.addView(r, ui.wide());
    }

    // ---- pressing things ----

    private void size(boolean bigger) {
        if (bigger) look.bigger(); else look.smaller();
        changed();
    }

    /** The user changed how things look. */
    void changed() {
        look.save();
        Core.send("sentences " + look.sentences);
        Core.send("english " + (look.englishOnly ? 1 : 0));
        Core.send("wait " + look.hold);
        if (!look.spoken.equals(spokenNow)) { spokenNow = look.spoken; Core.send("spoken " + spokenNow); }
        if (!look.shown.equals(shownNow)) { shownNow = look.shown; Core.send("shown " + shownNow); }
        Core.send("translation " + look.translation);
        Core.send("translation " + look.bibel);
        build();
        onState(state);
    }

    private void startStop() {
        if (ListenService.running) { ListenService.stop(this); return; }
        List<String> ask = new ArrayList<>();
        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) ask.add(Manifest.permission.RECORD_AUDIO);
        if (Build.VERSION.SDK_INT >= 33 && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) ask.add(Manifest.permission.POST_NOTIFICATIONS);
        if (ask.isEmpty()) listen(); else requestPermissions(ask.toArray(new String[0]), ASK_MIC);
    }

    @Override public void onRequestPermissionsResult(int code, String[] what, int[] given) {
        if (code != ASK_MIC) return;
        // Listening works without the notice; it does not without the microphone.
        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED) { listen(); return; }
        new AlertDialog.Builder(this).setTitle(look.t("The microphone is off", "Mikrofonen er av"))
            .setMessage(look.t("Church Captions needs the microphone to write down what is said. Turn it on under Permissions.", "Church Captions trenger mikrofonen for å skrive ned det som blir sagt. Slå den på under Tillatelser."))
            .setPositiveButton(look.t("Open settings", "Åpne innstillinger"), (d, w) -> startActivity(new Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", getPackageName(), null))))
            .setNegativeButton(look.t("Not now", "Ikke nå"), null).show();
    }

    private void listen() {
        follow = true;
        ListenService.start(this);
        status();
    }

    private void status() {
        if (start == null) return;
        String s = state.optString("status", "loading");
        boolean on = ListenService.running, can = s.equals("ready") || s.equals("listening") || on;
        String label = on ? look.t("■  Stop", "■  Stopp") : can ? "●  Start" : s.equals("broken") ? look.t("Stopped", "Stoppet") : look.t("Getting ready…", "Gjør klar…");
        if (!label.contentEquals(start.getText())) {
            start.setText(label);
            start.setContentDescription(on ? look.t("Stop listening", "Slutt å lytte") : can ? look.t("Start listening", "Begynn å lytte") : label);
            start.setBackground(ui.box(on ? look.stop : look.go, 0));
            start.setEnabled(can);
            start.setAlpha(can ? 1 : 0.6f);
        }
        String trouble = !arriving.isEmpty() ? arriving : on && !ListenService.trouble.isEmpty() ? ListenService.trouble : state.optString("trouble", "");
        if (!trouble.contentEquals(notice.getText())) notice.setText(trouble);
        notice.setVisibility(trouble.isEmpty() ? View.GONE : View.VISIBLE);
        int keep = WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON;
        if ((on && look.keepOn) || fetching != null) getWindow().addFlags(keep); else getWindow().clearFlags(keep);
    }

    // ---- showing what the core says ----

    @Override public void onState(JSONObject s) {
        state = s;
        if (page == null || page.getParent() == null) return;
        showWords();
        showCard();
        status();
        if (exported >= 0 && s.optLong("exported") > exported && afterExport != null) { Runnable r = afterExport; afterExport = null; r.run(); }
        exported = s.optLong("exported");
        if (notFound >= 0 && s.optLong("not_found") > notFound) Toast.makeText(this, look.t("No such verse. Try “John 3:16”.", "Fant ikke verset. Prøv «Johannes 3,16»."), Toast.LENGTH_LONG).show();
        notFound = s.optLong("not_found");
    }

    private void showWords() {
        JSONArray all = state.optJSONArray(look.layout == Look.LATEST ? "latest" : "paragraphs");
        int n = all == null ? 0 : all.length();
        page.removeView(waiting);
        if (state.optBoolean("waiting")) {
            if (firstShown == -2) { page.removeAllViews(); firstShown = -1; }
            showParagraphs(all, n);
            page.addView(waiting, ui.wide());
        } else if (n == 0) {
            if (!(firstShown == -2)) {
                page.removeAllViews();
                keys.clear();
                firstShown = -2;
                TextView hint = ui.text(look.t("Press Start, and what is said appears here.\n\nIt goes on listening while you use another app, such as your Bible.", "Trykk Start, så kommer det som blir sagt her.\n\nAppen lytter videre mens du bruker en annen app, som Bibelen din."), 22, look.quiet, false);
                page.addView(hint, ui.wide());
            }
        } else showParagraphs(all, n);
    }

    private void showParagraphs(JSONArray all, int n) {
        if (n == 0) { page.removeAllViews(); keys.clear(); firstShown = -1; return; }
        boolean naming = look.speakers && state.optBoolean("naming"), more = state.optBoolean("more") && look.layout != Look.LATEST;
        int first = all.optJSONObject(0).optInt("i") * 2 + (more ? 1 : 0);
        if (first != firstShown) {
            // The oldest ones have dropped off the top.
            page.removeAllViews();
            keys.clear();
            firstShown = first;
            if (more) page.addView(ui.plain(look.t("↑  Show from the beginning", "↑  Vis fra begynnelsen"), () -> { follow = false; Core.send("all"); }));
        }
        int above = more ? 1 : 0;
        while (keys.size() > n) { page.removeViewAt(above + keys.size() - 1); keys.remove(keys.size() - 1); }
        for (int k = 0; k < n; k++) {
            JSONObject p = all.optJSONObject(k);
            boolean head = naming && p.optBoolean("head");
            List<JSONObject> inside = look.verses == Look.IN_TEXT ? passages(p.optInt("i")) : new ArrayList<>();
            String key = (head ? p.optString("name") + p.optBoolean("named") : "") + "\n" + p.optString("text") + inside;
            if (k < keys.size() && keys.get(k).equals(key)) continue;
            View v = paragraph(p, head, inside);
            if (k < keys.size()) { page.removeViewAt(above + k); keys.set(k, key); } else keys.add(key);
            page.addView(v, above + k, ui.wide());
        }
    }

    private List<JSONObject> passages(int paragraph) {
        List<JSONObject> out = new ArrayList<>();
        JSONArray all = state.optJSONArray("passages");
        for (int i = all == null ? -1 : all.length() - 1; i >= 0; i--) if (all.optJSONObject(i).optInt("at") == paragraph) out.add(all.optJSONObject(i));
        return out;
    }

    private View paragraph(JSONObject p, boolean head, List<JSONObject> inside) {
        LinearLayout box = ui.column();
        float size = look.words();
        box.setPadding(0, 0, 0, ui.sp(size * (look.layout == Look.FULL_PAGE ? 0.3f : 0.7f)));
        if (head) {
            String name = p.optString("name");
            boolean named = p.optBoolean("named");
            TextView who = ui.plain(named ? name : name + look.t(" – add name", " – legg til navn"), () -> name(p.optLong("who"), p.optInt("i"), named ? name : ""));
            who.setTextSize(Math.max(17, size * 0.65f));
            who.setPadding(0, 0, ui.dp(12), 0);
            who.setContentDescription(name + (named ? look.t(". Change the name", ". Endre navnet") : look.t(". Add a name", ". Legg til et navn")));
            box.addView(who);
        }
        TextView t = ui.text(p.optString("text"), size, look.text, look.bold);
        t.setLineSpacing(0, look.layout == Look.FULL_PAGE ? 1.1f : 1.2f);
        t.setTextIsSelectable(look.layout != Look.LATEST);
        t.setDefaultFocusHighlightEnabled(false);
        box.addView(t, ui.wide());
        for (JSONObject c : inside) {
            LinearLayout quote = ui.column();
            quote.setBackground(ui.box(look.panel, look.accent));
            quote.setPadding(ui.dp(12), ui.dp(10), ui.dp(12), ui.dp(10));
            quote.addView(ui.text(c.optString("label") + "  (" + title() + ")", look.verse(), look.accent, true), ui.wide());
            lines(quote, c.optJSONArray("lines"));
            LinearLayout.LayoutParams at = ui.wide();
            at.topMargin = ui.dp(8);
            box.addView(quote, at);
        }
        return box;
    }

    /** Verses: those that have been read stand on a colour, and the one being read now is bold. */
    private View lines(LinearLayout into, JSONArray all) {
        View now = null;
        for (int i = 0; i < all.length(); i++) {
            JSONObject l = all.optJSONObject(i);
            boolean read = l.optBoolean("read") && (all.length() > 1), current = l.optBoolean("now");
            TextView t = ui.text(l.optString("n") + "  " + l.optString("text"), look.verse(), read ? look.onMark : l.optBoolean("inside") ? look.text : look.quiet, current || look.bold);
            t.setLineSpacing(0, 1.15f);
            t.setPadding(ui.dp(8), ui.dp(read ? 7 : 3), ui.dp(8), ui.dp(read ? 7 : 3));
            if (read) t.setBackground(ui.box(look.mark, 0));
            if (current) { t.setContentDescription(look.t("Being read, verse ", "Leses nå, vers ") + t.getText()); now = t; }
            LinearLayout.LayoutParams at = ui.wide();
            at.topMargin = ui.dp(4);
            into.addView(t, at);
        }
        return now;
    }

    /** The translation on show as it is called. */
    private String title() {
        JSONArray names = state.optJSONArray("translations"), titles = state.optJSONArray("titles");
        for (int i = 0; names != null && titles != null && i < names.length(); i++) if (names.optString(i).equals(state.optString("translation"))) return titles.optString(i);
        return state.optString("translation");
    }

    private void showCard() {
        JSONObject c = state.optJSONObject("card");
        boolean show = c != null && look.verses == Look.PANEL;
        panel.setVisibility(show ? View.VISIBLE : View.GONE);
        if (!show) return;
        boolean picked = state.optBoolean("picked");
        live.setVisibility(picked ? View.VISIBLE : View.GONE);
        String key = c + title();
        if (key.equals(cardKey)) return;
        cardKey = key;
        reference.setText(c.optString("label") + "  (" + title() + ")");
        verses.removeAllViews();
        View now = lines(verses, c.optJSONArray("lines"));
        String place = "";
        JSONArray all = c.optJSONArray("lines");
        for (int i = 0; i < all.length(); i++) if (all.optJSONObject(i).optBoolean("now")) place = c.optString("label").split("[:,]")[0] + all.optJSONObject(i).optString("n");
        // Turn to the verse being read when it moves; otherwise leave the page where the user put it.
        if (now == null || place.equals(cardPlace)) return;
        cardPlace = place;
        now.addOnLayoutChangeListener(new View.OnLayoutChangeListener() {
            @Override public void onLayoutChange(View v, int l, int t, int r, int b, int ol, int ot, int or, int ob) {
                v.removeOnLayoutChangeListener(this);
                int above = Math.max(0, Math.min((card.getHeight() - (b - t)) * 2 / 5, card.getHeight() * 3 / 10));
                card.post(() -> card.scrollTo(0, Math.max(0, t - above)));
            }
        });
    }

    // ---- naming, saving, Bibles ----

    private void name(long who, int paragraph, String now) {
        EditText field = new EditText(this);
        field.setText(now);
        field.setSelectAllOnFocus(true);
        field.setTextSize(22);
        field.setHint(look.t("Name", "Navn"));
        field.setSingleLine(true);
        field.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_CAP_WORDS);
        FrameLayout pad = new FrameLayout(this);
        pad.setPadding(ui.dp(22), ui.dp(8), ui.dp(22), 0);
        pad.addView(field);
        AlertDialog d = new AlertDialog.Builder(this).setTitle(look.t("Who is speaking?", "Hvem snakker?")).setView(pad)
            .setPositiveButton(look.t("Everywhere", "Overalt"), (x, w) -> Core.send("name " + who + " " + field.getText().toString().trim()))
            .setNeutralButton(look.t("Only here", "Bare her"), (x, w) -> Core.send("only " + paragraph + " " + field.getText().toString().trim()))
            .setNegativeButton(look.t("Cancel", "Avbryt"), null).create();
        d.getWindow().setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_STATE_VISIBLE);
        d.show();
        for (int b : new int[] {AlertDialog.BUTTON_POSITIVE, AlertDialog.BUTTON_NEUTRAL, AlertDialog.BUTTON_NEGATIVE}) { d.getButton(b).setTextSize(19); d.getButton(b).setMinHeight(ui.dp(52)); }
        field.requestFocus();
    }

    /** Has the core write out the whole transcript, then carries on with it. */
    private void export(Runnable then) { afterExport = then; Core.send("export"); }

    private File transcript() { return new File(getFilesDir(), "transcript.txt"); }

    void share() {
        export(() -> {
            try {
                String text = new String(Files.readAllBytes(transcript().toPath()), StandardCharsets.UTF_8);
                startActivity(Intent.createChooser(new Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text), look.t("Share the text", "Del teksten")));
            } catch (IOException | RuntimeException e) { sorry(look.t("The text could not be shared. Save it as a file instead.", "Teksten kunne ikke deles. Lagre den som en fil i stedet.")); }
        });
    }

    void saveFile() {
        export(() -> startActivityForResult(new Intent(Intent.ACTION_CREATE_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("text/plain")
            .putExtra(Intent.EXTRA_TITLE, "Church " + new SimpleDateFormat("yyyy-MM-dd HH.mm", Locale.ROOT).format(new Date()) + ".txt"), SAVE_FILE));
    }

    void pickBible() {
        startActivityForResult(new Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("text/*"), PICK_BIBLE);
    }

    @Override protected void onActivityResult(int code, int result, Intent data) {
        if (result != RESULT_OK || data == null || data.getData() == null) return;
        Uri uri = data.getData();
        try {
            if (code == SAVE_FILE) {
                try (OutputStream out = getContentResolver().openOutputStream(uri)) { Files.copy(transcript().toPath(), out); }
                Toast.makeText(this, look.t("Saved", "Lagret"), Toast.LENGTH_SHORT).show();
            } else if (code == PICK_BIBLE) addBible(uri);
        } catch (IOException | RuntimeException e) { sorry(look.t("That did not work: ", "Det gikk ikke: ") + e.getMessage()); }
    }

    /** The core knows a translation by its file name: NKJV.txt. */
    private void addBible(Uri uri) throws IOException {
        String name = "";
        try (android.database.Cursor c = getContentResolver().query(uri, new String[] {OpenableColumns.DISPLAY_NAME}, null, null, null)) { if (c != null && c.moveToFirst()) name = c.getString(0); }
        String abbreviation = name.replaceFirst("\\.[^.]*$", "").toUpperCase(Locale.ROOT);
        boolean norwegian = Arrays.asList("BIBEL2011", "NB88", "BGO", "BIBEL1978", "BIBEL1985").contains(abbreviation);
        if (!norwegian && !Arrays.asList("NKJV", "NIV", "ESV", "NLT", "NASB", "CSB", "AMP").contains(abbreviation)) {
            sorry(look.t("Name the file after its translation, such as NKJV.txt. It can be NKJV, NIV, ESV, NLT, NASB, CSB or AMP, or BIBEL2011, NB88, BGO, BIBEL1978 or BIBEL1985 in Norwegian.",
                "Gi filen navn etter oversettelsen, som BIBEL2011.txt. Den kan være BIBEL2011, NB88, BGO, BIBEL1978 eller BIBEL1985, eller NKJV, NIV, ESV, NLT, NASB, CSB eller AMP på engelsk."));
            return;
        }
        File file = new File(Core.bibles(this), abbreviation + ".txt");
        try (InputStream in = getContentResolver().openInputStream(uri); FileOutputStream out = new FileOutputStream(file)) { Models.copy(in, out); }
        if (norwegian) look.bibel = abbreviation; else look.translation = abbreviation;
        Core.send("reload");
        changed();
    }

    private void sorry(String text) { new AlertDialog.Builder(this).setMessage(text).setPositiveButton("OK", null).show(); }
}
