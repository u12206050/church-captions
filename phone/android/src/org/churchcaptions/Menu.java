package org.churchcaptions;

import android.app.AlertDialog;
import android.app.Dialog;
import android.content.res.ColorStateList;
import android.graphics.drawable.ColorDrawable;
import android.text.InputType;
import android.view.View;
import android.view.WindowInsets;
import android.view.WindowManager;
import android.view.inputmethod.EditorInfo;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import org.json.JSONArray;
import org.json.JSONObject;

/** Everything that is not needed at every moment: how the text looks, finding a verse, saving. */
final class Menu {
    private final MainActivity main;
    private final Look look;
    private final JSONObject state;
    private Ui ui;
    private Dialog dialog;
    private LinearLayout all;
    private int scrolled;

    Menu(MainActivity main, Look look, JSONObject state) { this.main = main; this.look = look; this.state = state; }

    void show() {
        dialog = new Dialog(main, android.R.style.Theme_DeviceDefault_NoActionBar);
        fill();
        dialog.show();
    }

    private void fill() {
        ui = new Ui(main, look);
        ScrollView s = new ScrollView(main);
        s.setBackgroundColor(look.bg);
        all = ui.column();
        all.setPadding(ui.dp(18), ui.dp(12), ui.dp(18), ui.dp(24));
        s.addView(all);
        s.setOnApplyWindowInsetsListener((v, in) -> {
            v.setPadding(in.getSystemWindowInsetLeft(), in.getSystemWindowInsetTop(), in.getSystemWindowInsetRight(), in.getSystemWindowInsetBottom());
            return in;
        });
        s.setOnScrollChangeListener((v, x, y, ox, oy) -> scrolled = y);
        int at = scrolled;

        LinearLayout top = ui.row();
        TextView title = ui.text(look.t("Menu", "Meny"), 28, look.text, true);
        title.setAccessibilityHeading(true);
        top.addView(title, new LinearLayout.LayoutParams(0, -2, 1));
        top.addView(ui.button(look.t("Done", "Ferdig"), look.accent, look.bg, dialog::dismiss));
        all.addView(top, ui.wide());

        heading(look.t("Find a verse", "Finn et vers"));
        LinearLayout find = ui.row();
        EditText field = new EditText(main);
        field.setHint(look.t("John 3:16", "Johannes 3,16"));
        field.setTextSize(20);
        field.setTextColor(look.text);
        field.setHintTextColor(look.quiet);
        field.setSingleLine(true);
        field.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_CAP_WORDS | InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS);
        field.setImeOptions(EditorInfo.IME_ACTION_SEARCH);
        Runnable go = () -> {
            String what = field.getText().toString().trim();
            if (what.isEmpty()) return;
            if (look.verses != Look.PANEL || !look.panelOpen) { look.verses = Look.PANEL; look.panelOpen = true; main.changed(); }
            Core.send("find " + what);
            dialog.dismiss();
        };
        field.setOnEditorActionListener((v, id, e) -> { go.run(); return true; });
        find.addView(field, new LinearLayout.LayoutParams(0, -2, 1));
        find.addView(ui.outlined(look.t("Find", "Finn"), go));
        all.addView(find, ui.wide());
        JSONArray earlier = state.optJSONArray("earlier");
        if (earlier != null && earlier.length() > 0) {
            heading(look.t("Earlier verses", "Tidligere vers"));
            for (int i = 0; i < earlier.length(); i++) {
                JSONObject e = earlier.optJSONObject(i);
                TextView t = ui.plain(e.optString("label"), () -> { Core.send("show " + e.optInt("i")); dialog.dismiss(); });
                t.setTextSize(20);
                all.addView(t, ui.wide());
            }
        }

        heading(look.t("Languages", "Språk"));
        main.languages(all, look.t("Language spoken", "Språket som snakkes"), look.spoken, l -> { main.speak(l); if (look.spoken.equals(l)) fill(); else dialog.dismiss(); });
        main.languages(all, look.t("Language shown", "Språket som vises"), look.shown, l -> { look.shown = l; changed(); });

        heading(look.t("Words on the screen", "Ordene på skjermen"));
        choices(new String[] {look.t("Latest", "Siste"), look.t("Paragraphs", "Avsnitt"), look.t("Full page", "Hel side")}, look.layout, i -> look.layout = i);
        if (look.layout == Look.LATEST) stepper(look.t("Sentences", "Setninger"), look.sentences, 1, 8, n -> look.sentences = n);
        TextView calmer = ui.text(look.t("Calmer text: words come a little later, and then stay put", "Roligere tekst: ordene kommer litt senere, og står så i ro"), 19, look.text, false);
        calmer.setPadding(0, ui.dp(10), 0, 0);
        all.addView(calmer, ui.wide());
        choices(look.holdNames(), look.holdChosen(), i -> look.hold = Look.HOLDS[i]);
        toggle(look.t("Bold text", "Fet skrift"), look.bold, on -> look.bold = on);
        toggle(look.t("Show who is speaking", "Vis hvem som snakker"), look.speakers, on -> look.speakers = on);
        toggle(look.t("When someone interprets, show only ", "Når noen tolker, vis bare ") + look.theSpoken(), look.englishOnly, on -> look.englishOnly = on);
        toggle(look.t("Keep the screen on while listening", "Hold skjermen på mens appen lytter"), look.keepOn, on -> look.keepOn = on);

        heading(look.t("Colours", "Farger"));
        choices(new String[] {look.colourNames()[0], look.colourNames()[1]}, look.colours, i -> look.colours = i);
        choices(new String[] {look.colourNames()[2], look.colourNames()[3]}, look.colours - 2, i -> look.colours = i + 2);

        heading(look.t("Bible verses", "Bibelvers"));
        choices(new String[] {main.beside() ? look.t("Beside", "Ved siden") : look.t("Below", "Under"), look.t("In the text", "I teksten"), look.t("Off", "Av")}, look.verses, i -> { look.verses = i; look.panelOpen = true; });
        JSONArray names = state.optJSONArray("translations"), titles = state.optJSONArray("titles");
        boolean norwegian = state.optString("shown").equals("no");
        for (int i = 0; names != null && i < names.length(); i += 3) {
            int first = i;
            String[] some = new String[Math.min(3, names.length() - i)];
            int chosen = -1;
            for (int k = 0; k < some.length; k++) { some[k] = titles.optString(i + k); if (names.optString(i + k).equals(state.optString("translation"))) chosen = k; }
            choices(some, chosen, k -> { String name = names.optString(first + k); if (norwegian) look.bibel = name; else look.translation = name; });
        }
        all.addView(ui.plain(look.t("Add a Bible from a file…", "Legg til en bibel fra en fil…"), () -> { dialog.dismiss(); main.pickBible(); }), ui.wide());

        heading(look.t("This service", "Dette møtet"));
        all.addView(ui.outlined(look.t("Share the text…", "Del teksten…"), () -> { dialog.dismiss(); main.share(); }), row());
        all.addView(ui.outlined(look.t("Save as a file…", "Lagre som en fil…"), () -> { dialog.dismiss(); main.saveFile(); }), row());
        all.addView(ui.outlined(look.t("Clear everything…", "Slett alt…"), () -> new AlertDialog.Builder(main).setMessage(look.t("Clear all the text? It is gone unless you saved it.", "Slette all tekst? Den er borte hvis du ikke har lagret den."))
            .setPositiveButton(look.t("Clear", "Slett"), (d, w) -> { Core.send("clear"); dialog.dismiss(); }).setNegativeButton(look.t("Keep", "Behold"), null).show()), row());

        dialog.setContentView(s);
        dialog.getWindow().setBackgroundDrawable(new ColorDrawable(look.bg));
        dialog.getWindow().setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_STATE_HIDDEN | WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE);
        s.post(() -> s.scrollTo(0, at));
    }

    private interface Chose { void at(int i); }
    private interface Switched { void to(boolean on); }

    private void changed() {
        main.changed();
        fill();
    }

    private void heading(String s) {
        TextView t = ui.text(s, 18, look.quiet, true);
        t.setPadding(0, ui.dp(22), 0, ui.dp(6));
        t.setAccessibilityHeading(true);
        all.addView(t, ui.wide());
    }

    private LinearLayout.LayoutParams row() {
        LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(-1, ui.dp(56));
        p.topMargin = ui.dp(6);
        return p;
    }

    private void choices(String[] names, int chosen, Chose chose) {
        LinearLayout r = ui.row();
        for (int i = 0; i < names.length; i++) {
            int n = i;
            LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(0, ui.dp(60), 1);
            p.setMargins(i == 0 ? 0 : ui.dp(6), ui.dp(4), 0, ui.dp(4));
            r.addView(ui.choice(names[i], i == chosen, () -> { chose.at(n); changed(); }), p);
        }
        all.addView(r, ui.wide());
    }

    private void toggle(String name, boolean on, Switched to) {
        android.widget.Switch s = new android.widget.Switch(main);
        s.setText(name);
        s.setTextSize(19);
        s.setTextColor(look.text);
        s.setMinHeight(ui.dp(56));
        s.setChecked(on);
        s.setThumbTintList(ColorStateList.valueOf(on ? look.accent : look.quiet));
        s.setTrackTintList(ColorStateList.valueOf(look.line));
        s.setOnCheckedChangeListener((v, now) -> { to.to(now); changed(); });
        all.addView(s, ui.wide());
    }

    private void stepper(String name, int now, int least, int most, Chose chose) {
        LinearLayout r = ui.row();
        r.addView(ui.text(name + ": " + now, 19, look.text, false), new LinearLayout.LayoutParams(0, -2, 1));
        TextView less = ui.outlined("−", () -> { chose.at(Math.max(least, now - 1)); changed(); }), more = ui.outlined("+", () -> { chose.at(Math.min(most, now + 1)); changed(); });
        less.setContentDescription(look.t("Fewer ", "Færre ") + name.toLowerCase(java.util.Locale.ROOT));
        more.setContentDescription(look.t("More ", "Flere ") + name.toLowerCase(java.util.Locale.ROOT));
        r.addView(less, new LinearLayout.LayoutParams(ui.dp(60), ui.dp(56)));
        r.addView(space());
        r.addView(more, new LinearLayout.LayoutParams(ui.dp(60), ui.dp(56)));
        all.addView(r, ui.wide());
    }

    private View space() { View v = new View(main); v.setLayoutParams(new LinearLayout.LayoutParams(ui.dp(6), 1)); return v; }
}
