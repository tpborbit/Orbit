package com.ponpaul.orbit.nativeplugin.editor;

import android.annotation.SuppressLint;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.LinearGradient;
import android.graphics.Paint;
import android.graphics.Shader;
import android.view.MotionEvent;
import android.view.View;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.HorizontalScrollView;
import android.widget.LinearLayout;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.function.Consumer;
import org.json.JSONArray;
import org.json.JSONObject;

/** colours: the full picker, ready-made palettes, your palettes (new, rename, delete, from a picture) and the ones you made */
final class ColorPanel {
    private final EditorScreen s;
    private final Ui ui;
    private final EdConfig cfg;
    /** "ink" or "highlighter": each has its own palettes */
    private final String kind;

    ColorPanel(EditorScreen s, String kind) { this.s = s; ui = s.ui; cfg = s.cfg; this.kind = kind; }

    static final String[] PRESETS = {"#1d1d1f", "#48484a", "#8e8e93", "#c7c7cc", "#ffffff", "#7f1d1d", "#ff3b30", "#ff6482", "#ff2d92", "#bf5af2", "#5e5ce6", "#0a3d91", "#0a84ff", "#5ac8fa", "#00a3a3", "#34c759", "#1e7d34", "#a3d977", "#ffcc00", "#ff9500", "#a2845e", "#5c4033", "#2f3e52", "#6b7f99", "#9aa77b", "#d98c7a", "#e8b4b8", "#b8a9c9", "#f2d388", "#88b7b5"};
    static final Object[][] READY = {
        {"Study", new String[] {"#1d1d1f", "#d7263d", "#1b5fc1", "#2e8b57", "#8e44ad", "#e67e22"}}, {"Pastel", new String[] {"#f7a6c1", "#ffd6a5", "#fdffb6", "#caffbf", "#9bf6ff", "#bdb2ff"}},
        {"Muted", new String[] {"#2f3e52", "#6b7f99", "#9aa77b", "#d98c7a", "#c9a66b", "#7d6b7d"}}, {"Morandi", new String[] {"#8d8a84", "#b7a99a", "#a3b1a8", "#c9b6b0", "#94a0ab", "#d6cfc4"}},
        {"Ocean", new String[] {"#03045e", "#0077b6", "#00b4d8", "#48cae4", "#90e0ef", "#014f86"}}, {"Forest", new String[] {"#1b4332", "#2d6a4f", "#40916c", "#74c69d", "#8a5a44", "#d4a373"}},
        {"Autumn", new String[] {"#6f1d1b", "#99582a", "#bb9457", "#d68c45", "#432818", "#a44a3f"}}, {"Berry", new String[] {"#590d22", "#a4133c", "#ff4d6d", "#ff8fa3", "#7b2cbf", "#3c096c"}},
        {"Highlighters", new String[] {"#ffcc00", "#34c759", "#5ac8fa", "#ff6482", "#bf5af2", "#ff9500"}}, {"Soft highlighters", new String[] {"#fff3a3", "#c9f2c7", "#bfe6ff", "#ffd1dc", "#e3d2ff", "#ffe0b5"}}};

    // MARK: the palettes (options.paletteSets / activeSet / palettes, the web's)

    private JSONArray sets() {
        try {
            JSONObject all = cfg.options.optJSONObject("paletteSets");
            if (all == null) cfg.options.put("paletteSets", all = new JSONObject());
            JSONArray a = all.optJSONArray(kind);
            if (a == null || a.length() == 0) {
                a = new JSONArray();
                a.put(new JSONObject().put("id", "default").put("name", "My palette").put("colors", new JSONArray(kind.equals("ink") ? cfg.inkPalette : cfg.highlighterPalette)));
                all.put(kind, a);
            }
            return a;
        } catch (Exception e) { return new JSONArray(); }
    }
    private JSONObject set() {
        JSONArray a = sets();
        JSONObject act = cfg.options.optJSONObject("activeSet");
        String id = act == null ? "" : act.optString(kind);
        for (int i = 0; i < a.length(); i++) if (a.optJSONObject(i).optString("id").equals(id)) return a.optJSONObject(i);
        return a.optJSONObject(0);
    }
    private void use(String id) {
        try {
            JSONObject act = cfg.options.optJSONObject("activeSet");
            if (act == null) cfg.options.put("activeSet", act = new JSONObject());
            act.put(kind, id);
            store(palette());
        } catch (Exception ignored) {}
    }
    List<String> palette() {
        JSONObject o = set();
        List<String> l = new ArrayList<>();
        JSONArray c = o == null ? null : o.optJSONArray("colors");
        for (int i = 0; c != null && i < c.length(); i++) l.add(c.optString(i));
        return l;
    }
    void store(List<String> l) {
        try {
            set().put("colors", new JSONArray(l));
            JSONObject p = cfg.options.optJSONObject("palettes");
            if (p == null) cfg.options.put("palettes", p = new JSONObject());
            p.put(kind, new JSONArray(l));
            List<String> now = kind.equals("ink") ? cfg.inkPalette : cfg.highlighterPalette;
            now.clear();
            now.addAll(l);
        } catch (Exception ignored) {}
    }
    private String addSet(String name, List<String> colours) {
        String id = EdObj.newId();
        try { sets().put(new JSONObject().put("id", id).put("name", name).put("colors", new JSONArray(colours))); } catch (Exception ignored) {}
        use(id);
        return id;
    }
    private List<String> recent() {
        List<String> l = new ArrayList<>();
        JSONArray a = cfg.options.optJSONArray("recentColors");
        for (int i = 0; a != null && i < a.length(); i++) l.add(a.optString(i));
        return l;
    }
    private void remember(String hex) {
        List<String> l = recent();
        l.removeIf(x -> x.equalsIgnoreCase(hex));
        l.add(0, hex);
        ToolOptions.put(cfg.options, "recentColors", new JSONArray(l));
    }

    // MARK: the picker

    static String hex(int c) { return String.format("#%02x%02x%02x", Color.red(c), Color.green(c), Color.blue(c)); }

    /** hue strip and shade square */
    @SuppressLint("ViewConstructor")
    static final class Picker extends View {
        final float[] hsv = {0, 1, 1};
        final Ui ui;
        final Runnable changed;
        private final Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
        private int on;
        Picker(Ui ui, String hex, Runnable changed) { super(ui.c); this.ui = ui; this.changed = changed; set(hex); setContentDescription("Colour picker"); }
        void set(String hex) { float h = hsv[0]; Color.colorToHSV(NotebookView.parseColor(hex, 1), hsv); if (hsv[1] < 0.01f) hsv[0] = h; invalidate(); }
        int colour() { return Color.HSVToColor(hsv); }
        private float strip() { return ui.px(26); }
        @Override protected void onMeasure(int w, int h) { setMeasuredDimension(MeasureSpec.getSize(w), ui.px(190)); }
        @Override protected void onDraw(Canvas c) {
            float W = getWidth(), H = getHeight() - strip() - ui.px(12), r = ui.px(12);
            p.setStyle(Paint.Style.FILL);
            p.setShader(new LinearGradient(0, 0, W, 0, Color.WHITE, Color.HSVToColor(new float[] {hsv[0], 1, 1}), Shader.TileMode.CLAMP));
            c.drawRoundRect(0, 0, W, H, r, r, p);
            p.setShader(new LinearGradient(0, 0, 0, H, Color.TRANSPARENT, Color.BLACK, Shader.TileMode.CLAMP));
            c.drawRoundRect(0, 0, W, H, r, r, p);
            int[] hues = new int[13];
            for (int i = 0; i < 13; i++) hues[i] = Color.HSVToColor(new float[] {i * 30 % 360, 1, 1});
            float y = H + ui.px(12), k = strip();
            p.setShader(new LinearGradient(0, 0, W, 0, hues, null, Shader.TileMode.CLAMP));
            c.drawRoundRect(0, y, W, y + k, k / 2, k / 2, p);
            p.setShader(null);
            knob(c, k / 2 + (W - k) * hsv[0] / 360, y + k / 2, Color.HSVToColor(new float[] {hsv[0], 1, 1}));
            knob(c, Math.max(ui.px(11), Math.min(W - ui.px(11), hsv[1] * W)), Math.max(ui.px(11), Math.min(H - ui.px(11), (1 - hsv[2]) * H)), colour());
        }
        private void knob(Canvas c, float x, float y, int col) {
            p.setColor(Color.argb(60, 0, 0, 0)); c.drawCircle(x, y + 1, ui.px(12), p);
            p.setColor(Color.WHITE); c.drawCircle(x, y, ui.px(11), p);
            p.setColor(col); c.drawCircle(x, y, ui.px(8), p);
        }
        @SuppressLint("ClickableViewAccessibility")
        @Override public boolean onTouchEvent(MotionEvent e) {
            float W = getWidth(), H = getHeight() - strip() - ui.px(12), k = strip();
            if (e.getActionMasked() == MotionEvent.ACTION_DOWN) { getParent().requestDisallowInterceptTouchEvent(true); on = e.getY() > H + ui.px(5) ? 1 : 0; }
            if (on == 1) hsv[0] = Math.max(0, Math.min(359.9f, (e.getX() - k / 2) / (W - k) * 360));
            else { hsv[1] = Math.max(0, Math.min(1, e.getX() / W)); hsv[2] = Math.max(0, Math.min(1, 1 - e.getY() / H)); }
            invalidate();
            changed.run();
            return true;
        }
    }

    /** slot: the palette's colour being changed (-1: none) */
    void open(View anchor, String now, int slot, Consumer<String> pick) {
        LinearLayout c = ui.col();
        Ui.Pop[] pop = new Ui.Pop[1];
        String[] cur = {now.isEmpty() ? "#1d1d1f" : now};
        View chip = ui.drawn(cv -> { Paint p = new Paint(Paint.ANTI_ALIAS_FLAG); p.setColor(NotebookView.parseColor(cur[0], 1)); cv.drawRoundRect(0, 0, Ui.vw, Ui.vh, ui.px(10), ui.px(10), p); });
        EditText hex = ui.field("#1d1d1f", cur[0]);
        hex.setContentDescription("Colour code");
        boolean[] typing = {false};
        Picker[] pk = new Picker[1];
        pk[0] = new Picker(ui, cur[0], () -> { cur[0] = hex(pk[0].colour()); typing[0] = true; hex.setText(cur[0]); typing[0] = false; chip.invalidate(); pick.accept(cur[0]); });
        hex.addTextChangedListener(new android.text.TextWatcher() {
            @Override public void beforeTextChanged(CharSequence a, int b, int d, int e) {}
            @Override public void onTextChanged(CharSequence a, int b, int d, int e) {}
            @Override public void afterTextChanged(android.text.Editable e) {
                if (typing[0]) return;
                String t = e.toString().trim();
                if (!t.startsWith("#")) t = "#" + t;
                if (t.matches("#[0-9a-fA-F]{6}")) { cur[0] = t.toLowerCase(); pk[0].set(cur[0]); chip.invalidate(); pick.accept(cur[0]); }
            }
        });
        // your palettes first
        c.addView(palettes(cur, pick, pop, anchor, slot));
        c.addView(pk[0], ui.m(Ui.full(), 0, 6, 0, 0));
        LinearLayout r = ui.row();
        r.addView(chip, ui.size(46, 46));
        r.addView(hex, ui.m(ui.grow(46), 8, 0, 8, 0));
        if (slot >= 0) {
            r.addView(ui.button("Replace", true, () -> { List<String> l = palette(); if (slot < l.size()) l.set(slot, cur[0]); store(l); remember(cur[0]); pop[0].close(); }), ui.size(-2, 46));
            View del = ui.icon("trash-2", "Remove from the palette", 20, ui.red, () -> { List<String> l = palette(); if (l.size() > 1 && slot < l.size()) l.remove(slot); store(l); pop[0].close(); });
            r.addView(del, ui.size(42, 46));
        } else r.addView(ui.button("Add", true, () -> { List<String> l = palette(); l.removeIf(x -> x.equalsIgnoreCase(cur[0])); l.add(cur[0]); store(l); remember(cur[0]); pop[0].close(); }), ui.size(-2, 46));
        c.addView(r, ui.m(Ui.full(), 0, 12, 0, 0));
        c.addView(ui.head("Colours"));
        c.addView(dots(Arrays.asList(PRESETS), cur[0], x -> { cur[0] = x; pick.accept(x); pop[0].close(); }));
        List<String> rec = recent();
        if (!rec.isEmpty()) { c.addView(ui.head("Yours")); c.addView(dots(rec.subList(0, Math.min(24, rec.size())), cur[0], x -> { pick.accept(x); pop[0].close(); })); }
        c.addView(ui.head("Ready-made palettes"));
        for (Object[] a : READY) {
            String[] cs = (String[]) a[1];
            c.addView(line((String) a[0], Arrays.asList(cs), false, () -> { addSet((String) a[0], Arrays.asList(cs)); pick.accept(cs[0]); pop[0].close(); ui.toast("“" + a[0] + "” is now one of your palettes"); }));
        }
        pop[0] = ui.pop(c, anchor, 344);
        pop[0].onClose = s::rebuild;
    }

    private View dots(List<String> l, String now, Consumer<String> pick) {
        Ui.Flow f = ui.flow(4);
        for (String x : l) f.put(ui.dot(x, 28, x.equalsIgnoreCase(now), "Colour " + x, () -> pick.accept(x)), ui.px(36), ui.px(36));
        return f;
    }
    /** a palette as a row: name, its colours */
    private View line(String name, List<String> cs, boolean on, Runnable tap) {
        LinearLayout r = ui.row();
        r.setMinimumHeight(ui.px(42));
        r.setPadding(ui.px(8), 0, ui.px(8), 0);
        r.setBackground(ui.ripple(on ? ui.round(ui.wash(0.16), 10, false) : null, 10));
        android.widget.TextView t = ui.text(name, 14, ui.ink);
        t.setSingleLine(true);
        t.setEllipsize(android.text.TextUtils.TruncateAt.END);
        r.addView(t, ui.grow(-2));
        View v = ui.drawn(c -> {
            Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
            int n = Math.min(9, cs.size());
            for (int i = 0; i < n; i++) { p.setColor(NotebookView.parseColor(cs.get(i), 1)); c.drawCircle(Ui.vw - ui.px(9) - (n - 1 - i) * ui.px(17), Ui.vh / 2f, ui.px(8), p); }
        });
        r.addView(v, ui.size(160, 30));
        r.setContentDescription("Palette " + name);
        r.setOnClickListener(x -> tap.run());
        return r;
    }

    private View palettes(String[] cur, Consumer<String> pick, Ui.Pop[] pop, View anchor, int slot) {
        LinearLayout c = ui.col();
        LinearLayout h = ui.row();
        h.addView(ui.head(kind.equals("ink") ? "Your palettes" : "Your highlighter palettes"), ui.grow(-2));
        FrameLayout add = ui.icon("plus", "New palette", 19, ui.ink, null);
        add.setOnClickListener(v -> {
            List<Ui.Item> l = new ArrayList<>();
            l.add(new Ui.Item("plus", "New palette", () -> { pop[0].close(); ui.ask("New palette", null, "Name", "Palette " + (sets().length() + 1), "Make", n -> { addSet(n.trim().isEmpty() ? "Palette" : n.trim(), new ArrayList<>(Arrays.asList(cur[0]))); s.rebuild(); ui.toast("Add its colours with the palette button"); }); }));
            l.add(new Ui.Item("image", "From a picture…", () -> { pop[0].close(); s.pictures.pick(uri -> fromPicture(uri, pick)); }));
            JSONObject o = set();
            l.add(new Ui.Item("pencil", "Rename “" + o.optString("name") + "”", () -> { pop[0].close(); ui.ask("Rename palette", null, "Name", o.optString("name"), "Save", n -> { if (!n.trim().isEmpty()) ToolOptions.put(o, "name", n.trim()); }); }));
            l.add(new Ui.Item("trash-2", "Delete “" + o.optString("name") + "”", () -> { delete(o.optString("id")); pop[0].close(); }).danger().off(sets().length() < 2));
            ui.menu(add, null, l, 280);
        });
        h.addView(add, ui.size(42, 40));
        c.addView(h);
        JSONArray a = sets();
        String on = set().optString("id");
        for (int i = 0; i < a.length(); i++) {
            JSONObject o = a.optJSONObject(i);
            List<String> cs = new ArrayList<>();
            JSONArray q = o.optJSONArray("colors");
            for (int k = 0; q != null && k < q.length(); k++) cs.add(q.optString(k));
            c.addView(line(o.optString("name"), cs, o.optString("id").equals(on), () -> { use(o.optString("id")); pop[0].close(); }));
        }
        return c;
    }
    private void delete(String id) {
        JSONArray a = sets(), n = new JSONArray();
        for (int i = 0; i < a.length(); i++) if (!a.optJSONObject(i).optString("id").equals(id)) n.put(a.optJSONObject(i));
        if (n.length() == 0) return;
        try { cfg.options.getJSONObject("paletteSets").put(kind, n); } catch (Exception ignored) {}
        use(n.optJSONObject(0).optString("id"));
    }

    // MARK: a palette from a picture (EditorPaletteMaker.swift): Orbit finds the main colours; mood and how many to choose

    private void fromPicture(android.net.Uri uri, Consumer<String> pick) {
        new Thread(() -> {
            Bitmap b = null;
            try {
                byte[] d = Pictures.bytes(s.getContext().getContentResolver(), uri, "image/jpeg", 700);
                b = android.graphics.BitmapFactory.decodeByteArray(d, 0, d.length);
            } catch (Exception ignored) {}
            final Bitmap bm = b;
            s.post(() -> { if (bm == null) ui.toast("That picture can't be read"); else maker(bm, pick); });
        }).start();
    }
    void maker(Bitmap bm, Consumer<String> pick) {
        LinearLayout c = ui.col();
        c.setPadding(ui.px(20), 0, ui.px(20), ui.px(18));
        int[] count = {10}, mood = {0};
        List<String> found = new ArrayList<>();
        android.widget.ImageView iv = new android.widget.ImageView(s.getContext());
        iv.setImageBitmap(bm);
        iv.setAdjustViewBounds(true);
        iv.setMaxHeight(ui.px(220));
        c.addView(iv, new LinearLayout.LayoutParams(-1, ui.px(220)));
        LinearLayout strip = ui.row();
        HorizontalScrollView hs = new HorizontalScrollView(s.getContext());
        hs.setHorizontalScrollBarEnabled(false);
        hs.addView(strip);
        Runnable again = () -> {
            found.clear();
            found.addAll(mainColours(bm, count[0], mood[0]));
            strip.removeAllViews();
            for (String x : new ArrayList<>(found)) strip.addView(ui.dot(x, 32, false, "Remove " + x, () -> { if (found.size() > 1) { found.remove(x); for (int i = 0; i < strip.getChildCount(); i++) if (("Remove " + x).contentEquals(strip.getChildAt(i).getContentDescription())) { strip.removeViewAt(i); break; } } }), ui.size(42, 46));
        };
        String[] ns = {"5", "10", "15", "20", "30"};
        c.addView(ui.head("Colours (tap one to leave it out)"));
        c.addView(hs);
        c.addView(ui.segments(ns, 1, i -> { count[0] = Integer.parseInt(ns[i]); again.run(); }), ui.m(Ui.full(), 0, 10, 0, 0));
        c.addView(ui.segments(new String[] {"Balanced", "Bright", "Soft", "Dark"}, 0, i -> { mood[0] = i; again.run(); }), ui.m(Ui.full(), 0, 10, 0, 0));
        EditText name = ui.field("Name", "From a picture");
        c.addView(name, ui.m(Ui.full(), 0, 12, 0, 12));
        Ui.Pop[] pop = new Ui.Pop[1];
        c.addView(ui.button("Save palette", true, () -> { addSet(name.getText().toString().trim().isEmpty() ? "From a picture" : name.getText().toString().trim(), found); pick.accept(found.get(0)); pop[0].close(); s.rebuild(); }), Ui.full());
        again.run();
        pop[0] = ui.sheet("New palette from picture", ui.scroll(c), 460, 640);
    }
    /** median cut over the picture's pixels */
    static List<String> mainColours(Bitmap bm, int n, int mood) {
        Bitmap sm = Bitmap.createScaledBitmap(bm, 64, Math.max(8, 64 * bm.getHeight() / Math.max(1, bm.getWidth())), true);
        int[] px = new int[sm.getWidth() * sm.getHeight()];
        sm.getPixels(px, 0, sm.getWidth(), 0, 0, sm.getWidth(), sm.getHeight());
        List<int[]> boxes = new ArrayList<>();
        boxes.add(px);
        while (boxes.size() < n) {
            int best = -1, sh = 0;
            double score = 0;
            for (int i = 0; i < boxes.size(); i++) {
                int[] b = boxes.get(i);
                if (b.length < 2) continue;
                for (int k = 0; k <= 16; k += 8) {
                    int lo = 255, hi = 0;
                    for (int v : b) { int x = (v >> k) & 255; lo = Math.min(lo, x); hi = Math.max(hi, x); }
                    double sc = (hi - lo) * Math.sqrt(b.length);
                    if (sc > score) { score = sc; best = i; sh = k; }
                }
            }
            if (best < 0) break;
            Integer[] o = new Integer[boxes.get(best).length];
            for (int i = 0; i < o.length; i++) o[i] = boxes.get(best)[i];
            final int k = sh;
            Arrays.sort(o, (a, b) -> ((a >> k) & 255) - ((b >> k) & 255));
            int m = o.length / 2;
            int[] a = new int[m], b = new int[o.length - m];
            for (int i = 0; i < o.length; i++) if (i < m) a[i] = o[i]; else b[i - m] = o[i];
            boxes.set(best, a);
            boxes.add(b);
        }
        List<String> out = new ArrayList<>();
        for (int[] b : boxes) {
            long r = 0, g = 0, l = 0;
            for (int v : b) { r += (v >> 16) & 255; g += (v >> 8) & 255; l += v & 255; }
            float[] h = new float[3];
            Color.colorToHSV(Color.rgb((int) (r / b.length), (int) (g / b.length), (int) (l / b.length)), h);
            if (mood == 1) { h[1] = Math.min(1, h[1] * 1.5f + 0.08f); h[2] = Math.min(1, h[2] * 1.12f); }
            if (mood == 2) { h[1] *= 0.55f; h[2] = 0.6f + h[2] * 0.38f; }
            if (mood == 3) { h[1] = Math.min(1, h[1] * 1.15f); h[2] *= 0.55f; }
            String x = hex(Color.HSVToColor(h));
            if (!out.contains(x)) out.add(x);
        }
        return out;
    }
}
