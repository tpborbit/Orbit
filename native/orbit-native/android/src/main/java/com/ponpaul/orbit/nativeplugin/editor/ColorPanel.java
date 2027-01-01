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

    /** the iPad's own preset colours (options.presetColors replaces them; empty = these) */
    static final String[] PRESETS = {"#1d1d1f", "#48484a", "#8e8e93", "#c7c7cc", "#ffffff", "#7a5230",
        "#ff3b30", "#ff9500", "#ffcc00", "#34c759", "#00c7be", "#0a84ff", "#5e5ce6", "#bf5af2", "#ff2d55",
        "#a3123f", "#b3261e", "#c4651a", "#8a5a00", "#2f8a3a", "#0b6b78", "#1f4fa8", "#3a2d8a", "#6a1b9a",
        "#ffadad", "#ffd6a5", "#fdffb6", "#caffbf", "#9bf6ff", "#a0c4ff", "#bdb2ff", "#ffc6ff", "#e4c1f9"};
    /** the example palettes, as the iPad names them */
    static final Object[][] READY = {
        {"Classic", new String[] {"#1d1d1f", "#ff3b30", "#0a84ff", "#34c759", "#ff9500", "#bf5af2"}},
        {"Pastel", new String[] {"#ffadad", "#ffd6a5", "#fdffb6", "#caffbf", "#9bf6ff", "#a0c4ff", "#bdb2ff", "#ffc6ff"}},
        {"Vivid", new String[] {"#ff2d55", "#ff9500", "#ffcc00", "#34c759", "#00c7be", "#0a84ff", "#5e5ce6", "#bf5af2"}},
        {"Study", new String[] {"#1d1d1f", "#1f4fa8", "#b3261e", "#2f8a3a", "#c4651a", "#6a1b9a"}},
        {"Earth", new String[] {"#7a5230", "#8a5a00", "#c4651a", "#2f8a3a", "#0b6b78", "#48484a"}},
        {"Ocean", new String[] {"#0b6b78", "#00c7be", "#9bf6ff", "#0a84ff", "#1f4fa8", "#3a2d8a"}},
        {"Mono", new String[] {"#1d1d1f", "#48484a", "#8e8e93", "#c7c7cc", "#ffffff"}}};
    static final Object[][] READY_HIGHLIGHT = {
        {"Highlighters", new String[] {"#ffe94d", "#7cf5a0", "#7cc8ff", "#ff9ad5", "#ffb347"}},
        {"Soft", new String[] {"#fdffb6", "#caffbf", "#9bf6ff", "#ffc6ff", "#ffd6a5"}}};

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
        try { sets().put(new JSONObject().put("id", id).put("name", name).put("colors", new JSONArray(colours)).put("original", new JSONArray(colours))); } catch (Exception ignored) {}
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

    // MARK: the panel: Colours, Custom, Palettes (the iPad's)

    /** opened from the toolbar itself: a colour chosen there is put on the toolbar and used */
    ColorPanel onBar() { bar = true; return this; }
    private boolean bar, editingPresets;
    private static int lastTab;

    private int tab, slot = -1;
    private String draft, replaceSet;
    private int replaceAt;
    private Consumer<String> pick;
    private LinearLayout body;
    private Ui.Pop pop;

    /** slot: the toolbar colour being changed (-1: none) */
    void open(View anchor, String now, int slot, Consumer<String> pick) {
        this.slot = slot;
        this.pick = pick;
        draft = now.isEmpty() ? "#1d1d1f" : now.toLowerCase();
        tab = slot >= 0 ? 1 : lastTab;
        body = ui.col();
        build();
        pop = ui.pop(body, anchor, 344);
        pop.onClose = () -> {
            // a colour made here is still kept under My colours
            if (!draft.equalsIgnoreCase(now) && (this.slot >= 0 || has(palette(), draft)) && !has(presets(), draft)) remember(draft);
            s.rebuild();
        };
    }
    private void close() { if (pop != null) pop.close(); }

    private static boolean has(List<String> l, String c) { for (String x : l) if (x.equalsIgnoreCase(c)) return true; return false; }
    private static List<String> list(JSONArray a) {
        List<String> l = new ArrayList<>();
        for (int i = 0; a != null && i < a.length(); i++) l.add(a.optString(i));
        return l;
    }
    List<String> presets() {
        List<String> l = list(cfg.options.optJSONArray("presetColors"));
        return l.isEmpty() ? new ArrayList<>(Arrays.asList(PRESETS)) : l;
    }
    private void presets(List<String> l) { ToolOptions.put(cfg.options, "presetColors", new JSONArray(l)); }

    private void build() {
        body.removeAllViews();
        header();
        body.addView(ui.segments(new String[] {"Colours", "Custom", "Palettes"}, tab, k -> { tab = lastTab = k; build(); }), ui.m(Ui.full(), 0, 8, 0, 4));
        if (tab == 1) custom(); else if (tab == 2) palettes(); else colours();
    }

    private void header() {
        LinearLayout r = ui.row();
        View chip = ui.drawn(cv -> { Paint p = new Paint(Paint.ANTI_ALIAS_FLAG); p.setColor(NotebookView.parseColor(draft, 1)); cv.drawRoundRect(0, 0, Ui.vw, Ui.vh, ui.px(10), ui.px(10), p); });
        r.addView(chip, ui.size(40, 40));
        LinearLayout t = ui.col();
        android.widget.TextView code = ui.text(draft.toUpperCase(), 16, ui.ink);
        code.setTypeface(android.graphics.Typeface.MONOSPACE, android.graphics.Typeface.BOLD);
        t.addView(code);
        String where;
        JSONObject in = whereSet(draft);
        String use = bar && has(palette(), draft) ? "In use · " : "";
        if (slot >= 0) where = "Editing a toolbar colour · changes apply at once";
        else if (in != null) where = use + "in “" + in.optString("name", "Palette") + "” palette";
        else if (has(presets(), draft)) where = use + "a preset";
        else where = "Not in a palette yet";
        android.widget.TextView sub = ui.text(where, 12, ui.soft);
        sub.setMaxLines(2);
        t.addView(sub);
        r.addView(t, ui.m(ui.grow(-2), 12, 0, 6, 0));
        if (slot >= 0) {
            android.widget.TextView rm = ui.button("Remove", false, () -> {
                List<String> l = palette();
                if (l.size() > 1 && slot < l.size()) { l.remove(slot); store(l); pick.accept(l.get(0)); slot = -1; draft = l.get(0); close(); }
            });
            rm.setTextColor(ui.red);
            rm.setAlpha(palette().size() > 1 ? 1 : 0.35f);
            r.addView(rm);
        }
        body.addView(r);
    }
    private JSONObject whereSet(String c) {
        JSONArray a = sets();
        JSONObject on = set();
        if (on != null && has(list(on.optJSONArray("colors")), c)) return on;
        for (int i = 0; i < a.length(); i++) if (has(list(a.optJSONObject(i).optJSONArray("colors")), c)) return a.optJSONObject(i);
        return null;
    }

    /** the draft as it stands: a toolbar colour being edited follows at once */
    private void applyNow() {
        if (slot >= 0) {
            List<String> l = palette();
            if (slot < l.size()) l.set(slot, draft);
            store(l);
        } else if (bar) {
            List<String> l = palette();
            if (!has(l, draft)) { l.add(draft); store(l); }
        }
        pick.accept(draft);
    }
    /** a swatch tapped. On the toolbar's panel it is added and used, and the panel stays for more; elsewhere it is picked */
    private void choose(String c) {
        if (slot >= 0) { draft = c; applyNow(); build(); return; }
        if (bar && has(palette(), c)) { takeOff(c); return; }
        draft = c.toLowerCase();
        applyNow();
        if (bar) build(); else close();
    }
    /** off the toolbar (it always keeps one colour) */
    private void takeOff(String c) {
        List<String> l = palette();
        if (l.size() < 2) { ui.toast("A palette keeps at least one colour"); return; }
        boolean using = draft.equalsIgnoreCase(c);
        l.removeIf(x -> x.equalsIgnoreCase(c));
        store(l);
        if (using) { draft = l.get(0); pick.accept(draft); }
        s.rebuild();
        build();
    }

    private View swatch(String c, boolean on, Runnable tap, Runnable hold) {
        View d = ui.dot(c, 28, on, "Colour " + c, tap);
        if (hold != null) d.setOnLongClickListener(v -> { hold.run(); return true; });
        return d;
    }
    private Ui.Flow grid(List<String> l, List<String> ticked, Consumer<String> tap, java.util.function.BiConsumer<View, String> hold) {
        Ui.Flow f = ui.flow(4);
        for (String c : l) {
            View[] d = new View[1];
            d[0] = swatch(c, has(ticked, c), () -> tap.accept(c), hold == null ? null : () -> hold.accept(d[0], c));
            f.put(d[0], ui.px(36), ui.px(36));
        }
        return f;
    }
    private void one(View at, String title, String icon, String label, Runnable run) {
        ui.menu(at, title, java.util.Collections.singletonList(new Ui.Item(icon, label, run).danger()), 250);
    }

    private void colours() {
        List<String> pal = palette();
        if (slot < 0 && bar) {
            body.addView(ui.head("On your toolbar (" + set().optString("name", "My palette") + ")"));
            body.addView(grid(pal, Arrays.asList(draft), c -> {
                if (draft.equalsIgnoreCase(c)) takeOff(c);
                else { draft = c; pick.accept(c); build(); }
            }, this::toolbarColourMenu));
            body.addView(ui.hint("Tap to use · tap the ringed one again to take it off the toolbar · hold to move"));
        }
        LinearLayout h = ui.row();
        h.addView(ui.head(editingPresets ? "Presets · tap one to delete it" : "Presets"), ui.grow(-2));
        if (editingPresets) h.addView(ui.button("Reset", false, () -> ui.confirm("Bring back Samut's presets?", "Your own preset colours will be replaced.", "Reset", true, () -> { presets(new ArrayList<>()); build(); })));
        h.addView(ui.button(editingPresets ? "Done" : "Edit", false, () -> { editingPresets = !editingPresets; build(); }), ui.m(Ui.wrap(), 6, 0, 0, 0));
        body.addView(h);
        Consumer<String> delete = c -> { List<String> l = presets(); l.removeIf(x -> x.equalsIgnoreCase(c)); presets(l); build(); };
        if (editingPresets) body.addView(grid(presets(), new ArrayList<>(), delete, null));
        else {
            body.addView(grid(presets(), bar ? pal : Arrays.asList(draft), this::choose, (v, c) -> one(v, c.toUpperCase(), "trash-2", "Delete", () -> delete.accept(c))));
            if (slot < 0 && bar) body.addView(ui.hint("✓ = on your toolbar. Tap to use and add · tap a ticked one to take it off · hold to delete"));
        }
        List<String> rec = recent();
        if (!rec.isEmpty()) {
            body.addView(ui.head("Recent"));
            body.addView(grid(rec.subList(0, Math.min(9, rec.size())), bar ? pal : Arrays.asList(draft), this::choose, null));
        }
    }
    /** hold a toolbar colour: move it along, or take it off */
    private void toolbarColourMenu(View at, String c) {
        List<String> p = palette();
        int i = p.indexOf(c);
        if (i < 0) return;
        Consumer<Integer> move = d -> { List<String> q = palette(); java.util.Collections.swap(q, i, i + d); store(q); s.rebuild(); build(); };
        ui.menu(at, c.toUpperCase(), Arrays.asList(
            new Ui.Item("arrow-left", "Move left", () -> move.accept(-1)).off(i == 0),
            new Ui.Item("arrow-right", "Move right", () -> move.accept(1)).off(i >= p.size() - 1),
            new Ui.Item("circle-minus", "Take off the toolbar", () -> takeOff(c)).danger()), 260);
    }

    private void custom() {
        Picker[] pk = new Picker[1];
        EditText hex = ui.field("#1D1D1F", draft.toUpperCase());
        hex.setContentDescription("Colour code");
        boolean[] typing = {false};
        android.widget.TextView[] keep = {null};
        // the head of the panel and "Add to presets" follow the colour as it is made
        Runnable shown = () -> {
            body.removeViewAt(0);
            header();
            View made = body.getChildAt(body.getChildCount() - 1);
            body.removeView(made);
            body.addView(made, 0);
            if (keep[0] != null) presetState(keep[0]);
        };
        pk[0] = new Picker(ui, draft, () -> { draft = hex(pk[0].colour()); typing[0] = true; hex.setText(draft.toUpperCase()); typing[0] = false; if (slot >= 0 || !bar) applyNow(); shown.run(); });
        hex.addTextChangedListener(new android.text.TextWatcher() {
            @Override public void beforeTextChanged(CharSequence a, int b, int d, int e) {}
            @Override public void onTextChanged(CharSequence a, int b, int d, int e) {}
            @Override public void afterTextChanged(android.text.Editable e) {
                String t = normal(e.toString());
                if (typing[0] || t == null) return;
                draft = t;
                pk[0].set(t);
                if (slot >= 0 || !bar) applyNow();
                shown.run();
            }
        });
        body.addView(pk[0], ui.m(Ui.full(), 0, 6, 0, 0));
        LinearLayout r = ui.row();
        r.addView(hex, ui.grow(46));
        r.addView(ui.button("From page", false, this::fromPage), ui.m(ui.size(-2, 46), 8, 0, 0, 0));
        body.addView(r, ui.m(Ui.full(), 0, 10, 0, 0));
        if (replaceSet != null) {
            JSONObject o = byId(replaceSet);
            if (o != null) body.addView(ui.button("Replace in “" + o.optString("name", "palette") + "”", true, () -> {
                List<String> cs = list(o.optJSONArray("colors"));
                if (replaceAt < cs.size()) cs.set(replaceAt, draft);
                setColours(replaceSet, cs);
                replaceSet = null;
                tab = 2;
                build();
            }), ui.m(Ui.full(), 0, 10, 0, 0));
        }
        LinearLayout b = ui.row();
        b.addView(ui.button(slot < 0 ? "Use" : "Done", false, () -> { applyNow(); if (!has(presets(), draft)) remember(draft); close(); }), ui.grow(44));
        android.widget.TextView add = ui.button("Add to presets", true, () -> {
            if (has(presets(), draft)) return;
            List<String> l = presets();
            l.add(draft);
            presets(l);
            applyNow();
            ui.toast("Added to presets");
            build();
        });
        keep[0] = add;
        presetState(add);
        b.addView(add, ui.m(ui.grow(44), 8, 0, 0, 0));
        body.addView(b, ui.m(Ui.full(), 0, 10, 0, 0));
        List<String> mine = recent();
        body.addView(ui.head("My colours · " + mine.size()));
        Ui.Flow f = grid(mine, Arrays.asList(draft), c -> { draft = c; applyNow(); build(); }, (v, c) -> one(v, c.toUpperCase(), "trash-2", "Delete", () -> {
            List<String> l = recent();
            l.removeIf(x -> x.equalsIgnoreCase(c));
            ToolOptions.put(cfg.options, "recentColors", new JSONArray(l));
            build();
        }));
        FrameLayout plus = ui.icon("plus", "Keep this colour", 18, ui.ink, () -> { remember(draft); build(); });
        plus.setBackground(ui.ripple(ui.round(ui.fill, 18, false), 18));
        f.put(plus, ui.px(36), ui.px(36));
        body.addView(f);
    }
    private void presetState(android.widget.TextView add) {
        boolean in = has(presets(), draft);
        add.setText(in ? "In presets" : "Add to presets");
        add.setContentDescription(add.getText());
        add.setAlpha(in ? 0.45f : 1);
    }
    static String normal(String t) {
        String h = t.trim().replace("#", "");
        if (h.length() == 3) h = "" + h.charAt(0) + h.charAt(0) + h.charAt(1) + h.charAt(1) + h.charAt(2) + h.charAt(2);
        return h.matches("[0-9a-fA-F]{6}") ? "#" + h.toLowerCase() : null;
    }
    /** out of the way for one tap: the colour under the finger on the page */
    private void fromPage() {
        close();
        ui.toast("Tap the page to take its colour");
        View cover = new View(s.getContext());
        cover.setContentDescription("Pick the colour from the page");
        cover.setOnTouchListener((v, e) -> {
            if (e.getActionMasked() != MotionEvent.ACTION_UP) return true;
            int[] a = new int[2], b = new int[2];
            v.getLocationInWindow(a);
            s.pages.getLocationInWindow(b);
            int x = (int) e.getX() + a[0] - b[0], y = (int) e.getY() + a[1] - b[1];
            s.removeView(v);
            if (x < 0 || y < 0 || x >= s.pages.getWidth() || y >= s.pages.getHeight()) return true;
            Bitmap one = Bitmap.createBitmap(1, 1, Bitmap.Config.ARGB_8888);
            Canvas c = new Canvas(one);
            c.translate(-x, -y);
            s.pages.draw(c);
            String got = hex(one.getPixel(0, 0));
            ColorPanel next = new ColorPanel(s, kind);
            next.bar = bar;
            lastTab = 1;
            next.open(s.pages, got, slot, pick);
            next.draft = got;
            next.applyNow();
            next.build();
            return true;
        });
        s.addView(cover, new FrameLayout.LayoutParams(-1, -1));
    }

    // MARK: palettes

    private JSONObject byId(String id) {
        JSONArray a = sets();
        for (int i = 0; i < a.length(); i++) if (a.optJSONObject(i).optString("id").equals(id)) return a.optJSONObject(i);
        return null;
    }
    /** a palette's colours changed (the one on the toolbar changes the toolbar too) */
    private void setColours(String id, List<String> cs) {
        JSONObject o = byId(id);
        if (o == null) return;
        if (id.equals(set().optString("id"))) store(cs);
        else ToolOptions.put(o, "colors", new JSONArray(cs));
        s.rebuild();
    }
    /** a new palette from these colours (each once) */
    void add(String name, List<String> colours) {
        List<String> cs = new ArrayList<>();
        for (String c : colours) if (!has(cs, c)) cs.add(c.toLowerCase());
        if (cs.isEmpty()) { ui.toast("No colours found"); return; }
        String n = name.trim().isEmpty() ? "Palette " + (sets().length() + 1) : name.trim();
        addSet(n, cs);
        s.rebuild();
        ui.toast("Added “" + n + "” · " + cs.size() + " colours");
        if (body != null) { tab = lastTab = 2; build(); }
    }
    private List<Object[]> examples() {
        List<Object[]> l = new ArrayList<>(), all = new ArrayList<>();
        if (kind.equals("highlighter")) all.addAll(Arrays.asList(READY_HIGHLIGHT));
        all.addAll(Arrays.asList(READY));
        List<String> hidden = list(cfg.options.optJSONArray("hiddenExamples"));
        JSONArray a = sets();
        for (Object[] e : all) {
            boolean have = hidden.contains((String) e[0]);
            for (int i = 0; i < a.length(); i++) {
                JSONObject o = a.optJSONObject(i);
                have |= o.optString("name").equals(e[0]) || String.join(",", list(o.optJSONArray("colors"))).equalsIgnoreCase(String.join(",", (String[]) e[1]));
            }
            if (!have) l.add(e);
        }
        return l;
    }

    private void palettes() {
        JSONArray a = sets();
        LinearLayout h = ui.row();
        h.addView(ui.head("Your palettes · " + a.length()), ui.grow(-2));
        FrameLayout plus = ui.icon("plus", "New palette", 20, ui.ink, null);
        plus.setOnClickListener(v -> newMenu(plus));
        h.addView(plus, ui.size(48, 44));
        body.addView(h);
        String on = set().optString("id");
        for (int i = 0; i < a.length(); i++) {
            JSONObject o = a.optJSONObject(i);
            card(o.optString("name", "Palette"), o.optString("id").equals(on) ? "on your toolbar" : null, list(o.optJSONArray("colors")), o.optString("id"), i, a.length());
        }
        for (Object[] e : examples()) card((String) e[0], "example", Arrays.asList((String[]) e[1]), null, 0, 0);
        body.addView(ui.hint("Tap a palette to put it on your toolbar · tap a colour to use it · hold a colour to edit, copy, move or delete · ＋ adds the colour you're using"));
    }

    private void card(String name, String sub, List<String> cs, String id, int index, int count) {
        LinearLayout c = ui.col();
        c.setPadding(ui.px(10), ui.px(4), ui.px(4), ui.px(8));
        c.setBackground(ui.ripple(ui.round(ui.fill, 14, false), 14));
        c.setContentDescription("Palette " + name);
        c.setOnClickListener(v -> {
            if (id == null) add(name, cs);
            else { use(id); s.rebuild(); build(); }
        });
        LinearLayout h = ui.row();
        LinearLayout t = ui.col();
        t.addView(ui.text(name, 14.5, ui.ink));
        if (sub != null) t.addView(ui.text(sub, 11.5, ui.soft));
        h.addView(t, ui.grow(-2));
        FrameLayout more = ui.icon("ellipsis", "More for " + name, 20, ui.ink, null);
        more.setOnClickListener(v -> cardMenu(more, name, cs, id, index, count));
        h.addView(more, ui.size(48, 40));
        c.addView(h);
        Ui.Flow f = ui.flow(2);
        for (int i = 0; i < cs.size(); i++) {
            String x = cs.get(i);
            final int k = i;
            View[] d = new View[1];
            d[0] = ui.dot(x, 24, id != null && x.equalsIgnoreCase(draft), "Colour " + x, () -> {
                draft = x.toLowerCase();
                applyNow();
                if (bar) build(); else close();
            });
            d[0].setOnLongClickListener(v -> { colourMenu(d[0], x, k, id); return true; });
            f.put(d[0], ui.px(32), ui.px(34));
        }
        if (id != null) {
            FrameLayout add = ui.icon("plus", "Add the colour you're using to " + name, 16, ui.ink, () -> {
                if (has(cs, draft)) return;
                List<String> l = new ArrayList<>(cs);
                l.add(draft);
                setColours(id, l);
                build();
            });
            f.put(add, ui.px(32), ui.px(34));
        }
        c.addView(f);
        body.addView(c, ui.m(Ui.full(), 0, 0, 0, 8));
    }

    private void colourMenu(View at, String c, int index, String id) {
        List<Ui.Item> l = new ArrayList<>();
        if (id != null) l.add(new Ui.Item("sliders-horizontal", "Edit", () -> { replaceSet = id; replaceAt = index; draft = c.toLowerCase(); tab = 1; build(); }));
        l.add(new Ui.Item("copy", "Copy code", () -> {
            ((android.content.ClipboardManager) s.getContext().getSystemService(android.content.Context.CLIPBOARD_SERVICE)).setPrimaryClip(android.content.ClipData.newPlainText("Colour", c.toUpperCase()));
            ui.toast("Copied " + c.toUpperCase());
        }).sub(c.toUpperCase()));
        if (id != null) {
            if (sets().length() > 1) l.add(new Ui.Item("arrow-right", "Move to…", () -> {
                List<Ui.Item> to = new ArrayList<>();
                JSONArray a = sets();
                for (int i = 0; i < a.length(); i++) {
                    JSONObject o = a.optJSONObject(i);
                    String other = o.optString("id");
                    if (other.equals(id)) continue;
                    to.add(new Ui.Item("palette", o.optString("name", "Palette"), () -> {
                        List<String> from = list(byId(id).optJSONArray("colors")), into = list(byId(other).optJSONArray("colors"));
                        if (from.size() < 2) { ui.toast("A palette keeps at least one colour"); return; }
                        from.removeIf(x -> x.equalsIgnoreCase(c));
                        if (!has(into, c)) into.add(c);
                        setColours(id, from);
                        setColours(other, into);
                        build();
                    }));
                }
                ui.menu(at, "Move to…", to, 250);
            }));
            l.add(new Ui.Item("trash-2", "Delete", () -> {
                List<String> cs = list(byId(id).optJSONArray("colors"));
                if (cs.size() < 2) { ui.toast("A palette keeps at least one colour"); return; }
                if (index < cs.size()) cs.remove(index);
                setColours(id, cs);
                build();
            }).danger());
        }
        ui.menu(at, c.toUpperCase(), l, 250);
    }

    /** the colours a palette started with (kept when it's made; ready-made ones are known by name) */
    private List<String> original(JSONObject o) {
        List<String> l = list(o.optJSONArray("original"));
        if (!l.isEmpty()) return l;
        for (Object[][] r : new Object[][][] {READY_HIGHLIGHT, READY}) for (Object[] e : r) if (e[0].equals(o.optString("name"))) return Arrays.asList((String[]) e[1]);
        return null;
    }

    private void cardMenu(View at, String name, List<String> cs, String id, int index, int count) {
        List<Ui.Item> l = new ArrayList<>();
        if (id == null) {
            l.add(new Ui.Item("plus", "Add to my palettes", () -> add(name, cs)));
            l.add(new Ui.Item("circle-check", "Use on my toolbar", () -> { addSet(name, cs); s.rebuild(); build(); }));
            l.add(new Ui.Item("eye-off", "Hide", () -> {
                List<String> h = list(cfg.options.optJSONArray("hiddenExamples"));
                h.add(name);
                ToolOptions.put(cfg.options, "hiddenExamples", new JSONArray(h));
                build();
            }));
        } else {
            List<String> was = original(byId(id));
            boolean same = was == null || String.join(",", was).equalsIgnoreCase(String.join(",", cs));
            l.add(new Ui.Item("circle-check", "Use on my toolbar", () -> { use(id); s.rebuild(); build(); }).on(id.equals(set().optString("id"))));
            l.add(new Ui.Item("pencil", "Rename", () -> ui.ask("Rename palette", null, "Name", name, "Save", n -> { if (!n.trim().isEmpty()) ToolOptions.put(byId(id), "name", n.trim()); build(); })));
            l.add(new Ui.Item("copy", "Duplicate", () -> add(name + " copy", cs)));
            l.add(new Ui.Item("undo-2", "Revert to original", () -> ui.confirm("Revert “" + name + "” to original?", "It goes back to its " + was.size() + " original colours. Colours you added or changed in it are removed.", "Revert", true, () -> {
                setColours(id, was);
                build();
                ui.toast("“" + name + "” is back to its original colours");
            })).sub(was == null ? "No original kept for this palette" : same ? "Already as it started" : was.size() + " colours").off(same));
            l.add(new Ui.Item("share", "Share", () -> share(name, cs)));
            l.add(Ui.LINE);
            l.add(new Ui.Item("arrow-up", "Move up", () -> moveSet(index, -1)).off(index == 0));
            l.add(new Ui.Item("arrow-down", "Move down", () -> moveSet(index, 1)).off(index >= count - 1));
            l.add(new Ui.Item("trash-2", "Delete", () -> { delete(id); s.rebuild(); build(); }).danger().off(count < 2));
        }
        ui.menu(at, name, l, 270);
    }
    private void moveSet(int i, int d) {
        JSONArray a = sets();
        try {
            Object one = a.get(i);
            a.put(i, a.get(i + d));
            a.put(i + d, one);
        } catch (Exception ignored) {}
        build();
    }
    private void delete(String id) {
        JSONArray a = sets(), n = new JSONArray();
        for (int i = 0; i < a.length(); i++) if (!a.optJSONObject(i).optString("id").equals(id)) n.put(a.optJSONObject(i));
        if (n.length() == 0) return;
        try { cfg.options.getJSONObject("paletteSets").put(kind, n); } catch (Exception ignored) {}
        use(n.optJSONObject(0).optString("id"));
    }
    /** a palette as a GIMP / Inkscape .gpl file (opens in most drawing apps) */
    static String gpl(String name, List<String> cs) {
        StringBuilder t = new StringBuilder("GIMP Palette\nName: " + name + "\nColumns: 12\n#\n");
        for (String c : cs) {
            int v = NotebookView.parseColor(c, 1);
            t.append(String.format(java.util.Locale.ROOT, "%3d %3d %3d\t%s\n", Color.red(v), Color.green(v), Color.blue(v), c.toUpperCase()));
        }
        return t.toString();
    }
    private void share(String name, List<String> cs) {
        try {
            java.io.File dir = new java.io.File(s.getContext().getCacheDir(), "exports");
            dir.mkdirs();
            java.io.File f = new java.io.File(dir, (name.isEmpty() ? "Palette" : name).replaceAll("[\\\\/:*?\"<>|]", "-") + ".gpl");
            try (java.io.FileOutputStream o = new java.io.FileOutputStream(f)) { o.write(gpl(name, cs).getBytes("UTF-8")); }
            android.net.Uri u = androidx.core.content.FileProvider.getUriForFile(s.getContext(), s.getContext().getPackageName() + ".fileprovider", f);
            android.content.Intent i = new android.content.Intent(android.content.Intent.ACTION_SEND).setType("application/octet-stream").putExtra(android.content.Intent.EXTRA_STREAM, u).addFlags(android.content.Intent.FLAG_GRANT_READ_URI_PERMISSION);
            i.setClipData(android.content.ClipData.newRawUri(name, u));
            s.getContext().startActivity(android.content.Intent.createChooser(i, name));
        } catch (Exception e) { ui.toast("Couldn't share the palette"); }
    }

    private void newMenu(View at) {
        List<Ui.Item> l = new ArrayList<>();
        l.add(new Ui.Item("layout-grid", "Create new palette", () -> ui.menu(at, "New palette", Arrays.asList(
            new Ui.Item("circle", "Start with 1 colour", () -> add("", Arrays.asList(draft))),
            new Ui.Item("copy", "Copy this palette", () -> add(set().optString("name", "My palette") + " copy", palette()))), 260)));
        l.add(new Ui.Item("camera", "New from camera", () -> {
            close();
            java.io.File f = new java.io.File(s.getContext().getCacheDir(), "camera-palette-" + System.currentTimeMillis() + ".jpg");
            android.net.Uri u = androidx.core.content.FileProvider.getUriForFile(s.getContext(), s.getContext().getPackageName() + ".fileprovider", f);
            s.pictures.launch(new androidx.activity.result.contract.ActivityResultContracts.TakePicture(), u, ok -> { if (Boolean.TRUE.equals(ok)) read(u); });
        }));
        l.add(new Ui.Item("image", "New from photos", () -> { close(); s.pictures.pick(this::read); }));
        l.add(new Ui.Item("folder", "New from file", () -> {
            close();
            s.pictures.launch(new androidx.activity.result.contract.ActivityResultContracts.GetContent(), "*/*", u -> { if (u != null) read(u); });
        }).sub("A picture, or .swatches, .ase, .gpl"));
        l.add(new Ui.Item("file-text", "From this page", () -> add("Page " + (s.pages.currentPage() + 1) + " colours", pageColours())).sub("Colours used on this page"));
        l.add(new Ui.Item("copy", "From my toolbar", () -> add(set().optString("name", "My palette") + " copy", palette())));
        l.add(Ui.LINE);
        l.add(new Ui.Item("rotate-ccw", "Restore example palettes", () -> { ToolOptions.put(cfg.options, "hiddenExamples", new JSONArray()); build(); }).off(list(cfg.options.optJSONArray("hiddenExamples")).isEmpty()));
        ui.menu(at, null, l, 280);
    }
    /** the colours used on the page being read, most used first */
    List<String> pageColours() {
        java.util.Map<String, Integer> n = new java.util.LinkedHashMap<>();
        for (EdObj o : s.model.on(s.page().owner)) {
            if (s.model.fixed(o)) continue;
            for (String k : new String[] {o.isStroke() ? "color" : "stroke", "fill", o.isStroke() ? "" : "color"}) {
                String c = k.isEmpty() ? null : normal(o.data().optString(k, k.equals("color") && o.isStroke() ? o.color : ""));
                if (c != null) n.merge(c, 1, Integer::sum);
            }
        }
        List<String> l = new ArrayList<>(n.keySet());
        l.sort((a, b) -> n.get(b) - n.get(a));
        return l.size() > 30 ? new ArrayList<>(l.subList(0, 30)) : l;
    }

    /** a picture (main colours to choose from) or a palette file */
    void read(android.net.Uri uri) {
        new Thread(() -> {
            byte[] d = null;
            Bitmap b = null;
            try (java.io.InputStream in = s.getContext().getContentResolver().openInputStream(uri)) {
                java.io.ByteArrayOutputStream o = new java.io.ByteArrayOutputStream();
                byte[] buf = new byte[65536];
                int n;
                while ((n = in.read(buf)) > 0 && o.size() < 40_000_000) o.write(buf, 0, n);
                d = o.toByteArray();
            } catch (Exception ignored) {}
            PaletteFile file = d == null ? null : PaletteFile.of(d);
            if (d != null && file == null) try {
                byte[] small = Pictures.bytes(s.getContext().getContentResolver(), uri, "image/jpeg", 700);
                b = android.graphics.BitmapFactory.decodeByteArray(small, 0, small.length);
            } catch (Exception ignored) {}
            final Bitmap bm = b;
            s.post(() -> {
                if (file != null) add(file.name.isEmpty() ? "From a file" : file.name, file.colours);
                else if (bm != null) new PaletteMaker(s, this, bm).open();
                else ui.toast("Samut can't read that file: use a picture, .swatches, .ase or .gpl");
            });
        }, "orbit-palette").start();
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
