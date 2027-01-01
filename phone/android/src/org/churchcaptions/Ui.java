package org.churchcaptions;

import android.content.Context;
import android.content.res.ColorStateList;
import android.graphics.Typeface;
import android.graphics.drawable.Drawable;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.RippleDrawable;
import android.util.TypedValue;
import android.view.Gravity;
import android.widget.LinearLayout;
import android.widget.TextView;

/** Text, buttons and rows in the chosen colours. */
final class Ui {
    private final Context c;
    private final Look look;

    Ui(Context c, Look look) { this.c = c; this.look = look; }

    int dp(float n) { return Math.round(TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, n, c.getResources().getDisplayMetrics())); }
    int sp(float n) { return Math.round(TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, n, c.getResources().getDisplayMetrics())); }

    LinearLayout column() { LinearLayout l = new LinearLayout(c); l.setOrientation(LinearLayout.VERTICAL); return l; }
    LinearLayout row() { LinearLayout l = new LinearLayout(c); l.setGravity(Gravity.CENTER_VERTICAL); return l; }
    LinearLayout.LayoutParams wide() { return new LinearLayout.LayoutParams(-1, -2); }
    /** Takes a share of the room left, across a row or down a column. */
    LinearLayout.LayoutParams filling(boolean inRow, float weight) { return inRow ? new LinearLayout.LayoutParams(0, -1, weight) : new LinearLayout.LayoutParams(-1, 0, weight); }
    /** An equal part of a row of buttons. */
    LinearLayout.LayoutParams share() {
        LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(0, -2, 1);
        p.setMargins(dp(3), dp(4), dp(3), dp(4));
        return p;
    }

    TextView text(String s, float size, int colour, boolean bold) {
        TextView t = new TextView(c);
        t.setText(s);
        t.setTextSize(size);
        t.setTextColor(colour);
        t.setTypeface(Typeface.DEFAULT, bold ? Typeface.BOLD : Typeface.NORMAL);
        return t;
    }

    /** A rounded box, with an outline unless `line` is 0. */
    Drawable box(int fill, int line) {
        GradientDrawable g = new GradientDrawable();
        g.setColor(fill);
        g.setCornerRadius(dp(10));
        if (line != 0) g.setStroke(dp(1.5f), line);
        return g;
    }

    TextView button(String s, int fill, int ink, Runnable press) {
        TextView t = pressable(s, ink, press);
        t.setBackground(new RippleDrawable(ColorStateList.valueOf(0x40FFFFFF), box(fill, 0), null));
        return t;
    }
    TextView outlined(String s, Runnable press) {
        TextView t = pressable(s, look.text, press);
        t.setBackground(new RippleDrawable(ColorStateList.valueOf(0x40808080), box(look.bg, look.line), null));
        return t;
    }
    /** One of a set of choices. */
    TextView choice(String s, boolean chosen, Runnable press) {
        TextView t = chosen ? button(s, look.accent, look.bg, press) : outlined(s, press);
        t.setSelected(chosen);
        if (chosen) t.setTypeface(Typeface.DEFAULT, Typeface.BOLD);
        return t;
    }
    /** Pressable words without a box. */
    TextView plain(String s, Runnable press) {
        TextView t = pressable(s, look.accent, press);
        t.setGravity(Gravity.CENTER_VERTICAL);
        t.setTypeface(Typeface.DEFAULT, Typeface.BOLD);
        TypedValue v = new TypedValue();
        c.getTheme().resolveAttribute(android.R.attr.selectableItemBackground, v, true);
        t.setBackgroundResource(v.resourceId);
        return t;
    }

    private TextView pressable(String s, int ink, Runnable press) {
        TextView t = text(s, 18, ink, false);
        t.setGravity(Gravity.CENTER);
        t.setMinHeight(dp(48));
        t.setMinWidth(dp(48));
        t.setPadding(dp(10), dp(6), dp(10), dp(6));
        t.setAccessibilityDelegate(new android.view.View.AccessibilityDelegate() {
            @Override public void onInitializeAccessibilityNodeInfo(android.view.View v, android.view.accessibility.AccessibilityNodeInfo i) {
                super.onInitializeAccessibilityNodeInfo(v, i);
                i.setClassName("android.widget.Button");
            }
        });
        if (press != null) t.setOnClickListener(v -> press.run());
        return t;
    }
}
