package org.churchcaptions;

import android.content.Context;
import android.content.SharedPreferences;

/** What the user chose, and the colours and sizes that follow from it. */
final class Look {
    static final int LATEST = 0, PARAGRAPHS = 1, FULL_PAGE = 2;
    static final int PANEL = 0, IN_TEXT = 1, OFF = 2;
    private static final float[] SIZES = {14, 17, 20, 24, 28, 33, 39, 46, 54, 64, 76, 90};
    // background, panel, text, quiet, accent, line, start, stop, on start and stop, mark, on mark
    private static final int[][] PALETTES = {
        {0xFF14161A, 0xFF20242B, 0xFFF4F3EE, 0xFFB9BEC8, 0xFF8CCBFF, 0xFF3D444F, 0xFF1E7A46, 0xFFB3362B, 0xFFFFFFFF, 0xFF1F4A6E, 0xFFFFFFFF},
        {0xFFFCFBF7, 0xFFF0EEE6, 0xFF14161A, 0xFF474C55, 0xFF0B4F94, 0xFFBDB9AC, 0xFF176B3A, 0xFFA32A20, 0xFFFFFFFF, 0xFFFFE08A, 0xFF14161A},
        {0xFF000000, 0xFF000000, 0xFFFFFFFF, 0xFFFFFFFF, 0xFFFFFFFF, 0xFFFFFFFF, 0xFFFFFFFF, 0xFFFFFFFF, 0xFF000000, 0xFFFFFFFF, 0xFF000000},
        {0xFF000000, 0xFF000000, 0xFFFFEB3B, 0xFFFFEB3B, 0xFFFFEB3B, 0xFFFFEB3B, 0xFFFFEB3B, 0xFFFFEB3B, 0xFF000000, 0xFFFFEB3B, 0xFF000000},
    };

    private final SharedPreferences prefs;
    int layout, colours, verses, size, sentences;
    /** Seconds that words wait before they are shown, so that they need not change afterwards. */
    int hold;
    boolean bold, speakers, englishOnly, keepOn, panelOpen;
    /** The Bible on show, for each language. */
    String translation, bibel;
    /** The language spoken and the one shown: "en" or "no". */
    String spoken, shown;
    int bg, panel, text, quiet, accent, line, go, stop, onGo, mark, onMark;

    Look(Context c) {
        prefs = c.getSharedPreferences("look", Context.MODE_PRIVATE);
        layout = prefs.getInt("layout", PARAGRAPHS);
        colours = prefs.getInt("colours", 0);
        verses = prefs.getInt("verses", PANEL);
        size = prefs.getInt("size", 3);
        sentences = prefs.getInt("sentences", 3);
        hold = prefs.getInt("hold", 0);
        bold = prefs.getBoolean("bold", false);
        speakers = prefs.getBoolean("speakers", true);
        englishOnly = prefs.getBoolean("englishOnly", false);
        keepOn = prefs.getBoolean("keepOn", true);
        panelOpen = prefs.getBoolean("panelOpen", true);
        translation = prefs.getString("translation", "KJV");
        bibel = prefs.getString("bibel", "NB1930");
        spoken = prefs.getString("spoken", own());
        shown = prefs.getString("shown", own());
        colour();
    }

    /** The phone's own language, where the app speaks it. */
    private static String own() { return java.util.Arrays.asList("nb", "nn", "no").contains(java.util.Locale.getDefault().getLanguage()) ? "no" : "en"; }

    /** A text of the app, in the language shown. */
    String t(String english, String norwegian) { return shown.equals("no") ? norwegian : english; }
    /** The same, away from the screen. */
    static String say(Context c, String english, String norwegian) { return new Look(c).t(english, norwegian); }
    String[] colourNames() { return new String[] {t("Dark", "Mørk"), t("Light", "Lys"), t("White on black", "Hvitt på svart"), t("Yellow on black", "Gult på svart")}; }
    /** "the English": what is left when an interpreter's other language is left out. */
    String theSpoken() { return spoken.equals("no") ? t("the Norwegian", "det norske") : t("the English", "det engelske"); }

    void save() {
        prefs.edit().putInt("layout", layout).putInt("colours", colours).putInt("verses", verses).putInt("size", size)
            .putInt("sentences", sentences).putInt("hold", hold).putBoolean("bold", bold).putBoolean("speakers", speakers).putBoolean("englishOnly", englishOnly).putBoolean("keepOn", keepOn)
            .putBoolean("panelOpen", panelOpen).putString("translation", translation)
            .putString("bibel", bibel).putString("spoken", spoken).putString("shown", shown).apply();
        colour();
    }

    private void colour() {
        int[] p = PALETTES[colours];
        bg = p[0]; panel = p[1]; text = p[2]; quiet = p[3]; accent = p[4]; line = p[5];
        go = p[6]; stop = p[7]; onGo = p[8]; mark = p[9]; onMark = p[10];
    }

    /** What can be chosen for `hold`. */
    static final int[] HOLDS = {0, 1, 2, 4, 6};
    String[] holdNames() { return new String[] {t("Off", "Av"), "1 s", "2 s", "4 s", "6 s"}; }
    int holdChosen() { for (int i = 0; i < HOLDS.length; i++) if (HOLDS[i] == hold) return i; return 0; }

    boolean light() { return colours == 1; }
    void bigger() { size = Math.min(size + 1, SIZES.length - 1); }
    void smaller() { size = Math.max(size - 1, 0); }

    float words() { return SIZES[size] * (layout == LATEST ? 1.35f : layout == FULL_PAGE ? 0.78f : 1f); }
    /** Verses keep a little smaller than the words, so more of the passage fits. */
    float verse() { return Math.max(16, Math.min(SIZES[size] * 0.85f, 54)); }
}
