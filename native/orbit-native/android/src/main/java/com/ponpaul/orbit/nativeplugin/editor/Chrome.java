package com.ponpaul.orbit.nativeplugin.editor;

import android.content.res.ColorStateList;
import android.graphics.Color;
import android.graphics.drawable.Drawable;
import android.graphics.drawable.GradientDrawable;
import android.view.View;
import android.view.ViewGroup;
import android.widget.TextView;
import org.json.JSONObject;

/** the colours of the editor's bars, chosen in Settings › Toolbar (the iPad's EditorChromeLook): toolbarColor / toolbarInk,
 *  headerColor / headerInk, tabMode "paper" and each item's own colours. "" = automatic, "theme", "theme:name" or a colour. */
final class Chrome {
    static final int DARK_INK = Color.argb(240, 31, 31, 31), LIGHT_INK = Color.argb(240, 247, 247, 247);
    private final Ui ui;
    private final EdConfig cfg;

    Chrome(Ui ui, EdConfig cfg) { this.ui = ui; this.cfg = cfg; }

    /** a CSS colour as the web app writes it: #hex, rgb(), rgba() or color(srgb r g b) */
    static Integer css(String s) {
        if (s == null) return null;
        String t = s.trim().toLowerCase(java.util.Locale.ROOT);
        if (t.startsWith("#")) return t.length() == 4 || t.length() >= 7 ? NotebookView.parseColor(t, 1) : null;
        boolean srgb = t.startsWith("color(");
        if (!srgb && !t.startsWith("rgb")) return null;
        String[] p = t.substring(t.indexOf('(') + 1).replace(")", "").replace("srgb", "").replace("display-p3", "").replace('/', ' ').replace(',', ' ').trim().split("\\s+");
        if (p.length < 3) return null;
        try {
            double k = srgb ? 255 : 1, a = p.length > 3 ? Double.parseDouble(p[3]) : 1;
            return Color.argb(byteOf(a * 255), byteOf(Double.parseDouble(p[0]) * k), byteOf(Double.parseDouble(p[1]) * k), byteOf(Double.parseDouble(p[2]) * k));
        } catch (NumberFormatException e) { return null; }
    }
    private static int byteOf(double v) { return (int) Math.max(0, Math.min(255, Math.round(v))); }

    static int blend(int a, int b, double k) {
        return Color.argb(byteOf(Color.alpha(a) + (Color.alpha(b) - Color.alpha(a)) * k), byteOf(Color.red(a) + (Color.red(b) - Color.red(a)) * k),
                byteOf(Color.green(a) + (Color.green(b) - Color.green(a)) * k), byteOf(Color.blue(a) + (Color.blue(b) - Color.blue(a)) * k));
    }
    static int alpha(int c, double a) { return Color.argb(byteOf(a * 255), Color.red(c), Color.green(c), Color.blue(c)); }
    static boolean light(int c) { return Ui.lum(c) > 0.6; }
    static int inkOver(int bg) { return light(bg) ? DARK_INK : LIGHT_INK; }

    private Integer themed(String name) { return cfg.palette == null ? null : css(cfg.palette.optString(name, "")); }

    /** a stored bar colour, or null for automatic */
    Integer resolve(String v, boolean ink) {
        if (v == null || v.isEmpty()) return null;
        if (v.startsWith("theme:")) {
            String name = v.substring(6);
            Integer c = themed(name);
            return c != null ? c : name.equals("accent") ? Integer.valueOf(ui.accent) : null;
        }
        if (v.equals("theme")) {
            if (ink) return ui.accent;
            return cfg.dark ? blend(ui.accent, Color.rgb(20, 18, 23), 0.72) : blend(ui.accent, Color.WHITE, 0.82);
        }
        return css(v);
    }
    private Integer opt(String key) { return resolve(cfg.options.optString(key, ""), key.endsWith("Ink")); }

    // MARK: each item's own

    private JSONObject item(String key) {
        JSONObject all = cfg.options.optJSONObject("barItems");
        return all == null ? null : all.optJSONObject(key);
    }
    Integer bg(String key) { JSONObject o = item(key); return o == null ? null : resolve(o.optString("bg", ""), false); }
    /** its own icon colour, or one that shows on its own background; null: the bar's */
    Integer ink(String key) {
        JSONObject o = item(key);
        Integer i = o == null ? null : resolve(o.optString("ink", ""), true);
        Integer b = bg(key);
        return i != null ? i : b != null ? Integer.valueOf(inkOver(b)) : null;
    }

    // MARK: the top bar

    int headerFill() {
        Integer c = opt("headerColor");
        if (c != null) return alpha(c, 0.95);
        return cfg.dark ? Color.argb(235, 33, 31, 36) : Color.argb(242, 247, 247, 250);
    }
    int headerFill(String key) { Integer c = bg(key); return c != null ? alpha(c, 0.95) : headerFill(); }
    int headerInk() { Integer c = opt("headerInk"); return c != null ? c : inkOver(headerFill()); }
    int headerInk(String key) { Integer c = ink(key); return c != null ? c : headerInk(); }

    /** the folder-tab colours in order (tabMode "paper") */
    int paperTab(int k) {
        int[] seq = {Color.rgb(240, 236, 228), or("pMid", Color.rgb(186, 199, 204)), or("pDark", Color.rgb(74, 59, 48)),
                or("pSand", Color.rgb(201, 176, 138)), Color.rgb(216, 207, 196), or("pLight", Color.rgb(232, 201, 204))};
        return seq[((k % 6) + 6) % 6];
    }
    private int or(String name, int def) { Integer c = themed(name); return c != null ? c : def; }

    private Integer tabBase(String id, int at) {
        Integer c = bg("tab:" + id);
        if (c != null) return c;
        if ("paper".equals(cfg.options.optString("tabMode")) && at >= 0) {
            Integer p = bg("tabpos:" + at % 6);
            return p != null ? p : Integer.valueOf(paperTab(at));
        }
        return bg("bar:tabs");
    }
    /** a notebook tab's backing (the chosen one a little stronger) */
    int tabFill(boolean on, String id, int at) {
        Integer c = tabBase(id, at);
        if (c == null) c = opt("headerColor");
        if (c != null) return on ? alpha(blend(c, light(c) ? Color.BLACK : Color.WHITE, 0.12), 0.96) : alpha(c, 0.94);
        int g = cfg.dark ? (on ? 69 : 38) : (on ? 255 : 237);
        return Color.argb(242, g, g, g);
    }
    int tabInk(boolean on, String id, int at) {
        Integer i = ink("tab:" + id);
        if (i == null) i = ink("bar:tabs");
        if (i == null) i = opt("headerInk");
        return i != null ? i : inkOver(tabFill(on, id, at));
    }

    // MARK: the tool bar

    /** its background; null: see-through */
    Integer toolbarFill() { Integer c = opt("toolbarColor"); return c == null ? null : alpha(c, 0.97); }
    int toolbarInk() {
        Integer c = opt("toolbarInk");
        if (c != null) return c;
        Integer bg = opt("toolbarColor");
        // see-through: over the paper
        return bg != null ? inkOver(bg) : cfg.dark || "dark".equals(cfg.paper) || cfg.invert ? LIGHT_INK : DARK_INK;
    }

    /** every icon, label, chip and hairline under here in one colour */
    static void paint(View v, int ink, int was) {
        Drawable bg = v.getBackground();
        if (bg instanceof Icon) ((Icon) bg).setColor(ink);
        if (v instanceof TextView) {
            TextView t = (TextView) v;
            int now = t.getCurrentTextColor();
            if (now == was) t.setTextColor(ink);
        }
        if (bg instanceof GradientDrawable) tint((GradientDrawable) bg, ink);
        else if (bg instanceof android.graphics.drawable.RippleDrawable) {
            Drawable in = ((android.graphics.drawable.RippleDrawable) bg).getDrawable(0);
            if (in instanceof GradientDrawable) tint((GradientDrawable) in, ink);
        }
        if (v instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) v).getChildCount(); i++) paint(((ViewGroup) v).getChildAt(i), ink, was);
    }
    /** faint chips follow the icons; lit ones (the accent) stay */
    private static void tint(GradientDrawable g, int ink) {
        if (android.os.Build.VERSION.SDK_INT < 24) return;
        ColorStateList l = g.getColor();
        if (l == null) return;
        int c = l.getDefaultColor();
        boolean grey = Math.abs(Color.red(c) - Color.green(c)) < 8 && Math.abs(Color.green(c) - Color.blue(c)) < 12;
        if (grey && Color.alpha(c) == 255 && (Color.red(c) == 240 || Color.red(c) == 62)) g.setColor(alpha(ink, 0.09));
    }
}
