package com.ponpaul.orbit.nativeplugin.editor;

import android.content.SharedPreferences;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.RectF;
import android.graphics.drawable.GradientDrawable;
import android.net.Uri;
import android.util.Base64;
import android.view.Gravity;
import android.view.View;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;
import java.io.ByteArrayOutputStream;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.function.Consumer;
import org.json.JSONArray;
import org.json.JSONObject;

/** washi tape as the iPad has it: the Customise panel, a photo as the pattern, My tapes, cover / reveal all */
final class Tape {
    private final EditorScreen s;
    private final Ui ui;
    private final EdConfig cfg;
    Tape(EditorScreen s) { this.s = s; ui = s.ui; cfg = s.cfg; }

    static final String[] COLOURS = {"#ffffff", "#fff6c9", "#ffe39a", "#f9c6d6", "#e58fb3", "#cfe8ff", "#7cc4e8", "#d9f0cf", "#7bbf6a", "#e6dcff", "#8e7cc3", "#f3efe6", "#c9ccd2", "#e04557", "#f5a623", "#5b6470", "#1f2430"};

    // MARK: My tapes (kept on this device)

    private SharedPreferences prefs() { return s.getContext().getSharedPreferences("orbit", 0); }
    List<Washi> mine() {
        List<Washi> l = new ArrayList<>();
        try {
            JSONArray a = new JSONArray(prefs().getString("orbit-my-tapes", "[]"));
            for (int i = 0; i < a.length(); i++) l.add(new Washi(a.getJSONObject(i)));
        } catch (Exception ignored) {}
        return l;
    }
    private void keep(List<Washi> l) {
        JSONArray a = new JSONArray();
        for (Washi w : l) a.put(w.json());
        prefs().edit().putString("orbit-my-tapes", a.toString()).apply();
    }
    void save(Washi w) { List<Washi> l = mine(); l.add(new Washi(w.json())); keep(l); ui.toast("Saved to My tapes"); }
    void remove(int i) { List<Washi> l = mine(); if (i >= 0 && i < l.size()) l.remove(i); keep(l); }

    /** a small picture of a tape */
    View thumb(Washi w, String seed) {
        View v = ui.drawn(c -> {
            float k = ui.dp, width = Ui.vw / k - 8, h = (float) Math.max(8, Math.min(Ui.vh / k - 8, w.width));
            c.save();
            c.scale(k, k);
            c.translate(4, (Ui.vh / k - h) / 2);
            w.draw(c, width, h, seed);
            c.restore();
        });
        return v;
    }

    /** the bar's picture of the tape in use: tap for My tapes */
    void myTapes(View anchor) {
        LinearLayout c = ui.col();
        Ui.Pop[] pop = new Ui.Pop[1];
        TextView head = ui.head("My tapes");
        head.setPadding(ui.px(14), ui.px(8), ui.px(14), ui.px(4));
        c.addView(head);
        List<Washi> mine = mine();
        for (int i = 0; i < mine.size(); i++) {
            final Washi w = mine.get(i);
            View t = thumb(w, "m" + i);
            t.setBackground(ui.ripple(null, 10));
            t.setContentDescription("My tape " + (i + 1));
            t.setOnClickListener(v -> { pop[0].close(); s.pages.setWashiStyle(w); s.rebuild(); });
            c.addView(t, ui.size(-1, 48));
        }
        c.addView(ui.menuRow(new Ui.Item("plus", "Save this tape", () -> save(s.pages.washiStyle())), () -> pop[0].close()));
        if (!mine.isEmpty()) c.addView(ui.menuRow(new Ui.Item("trash-2", "Remove", () -> {
            List<Ui.Item> l = new ArrayList<>();
            for (int i = 0; i < mine.size(); i++) { final int k = i; l.add(new Ui.Item("trash-2", "My tape " + (i + 1), () -> remove(k)).danger()); }
            ui.menu(anchor, "Remove", l, 240);
        }), () -> pop[0].close()));
        pop[0] = ui.pop(c, anchor, 270, 6);
    }

    // MARK: cover all / reveal all

    void all(View anchor, boolean reveal) {
        if (cfg.pages.size() < 2) { here(reveal); return; }
        List<Ui.Item> l = new ArrayList<>();
        l.add(new Ui.Item("file", "This page", () -> here(reveal)));
        l.add(new Ui.Item("files", "Every page", () -> everywhere(reveal)));
        ui.menu(anchor, reveal ? "Reveal all" : "Cover all", l, 230);
    }
    private void here(boolean reveal) {
        int n = s.pages.tapeAll(s.page(), reveal);
        if (n == 0) ui.toast(reveal ? "Nothing covered on this page" : "Nothing to cover on this page");
        else ui.toast((reveal ? "Revealed " : "Covered ") + n);
    }
    void everywhere(boolean reveal) {
        Map<String, EdObj> ch = new LinkedHashMap<>();
        int pages = 0;
        for (EdConfig.Page p : cfg.pages) {
            int before = ch.size();
            for (EdObj o : s.model.on(p.owner)) if (NotebookView.isTape(o) && !s.model.lockedLayers.contains(o.layer()) && o.data().optBoolean("revealed") != reveal) ch.put(o.id, o.with(d -> d.put("revealed", reveal)));
            if (ch.size() > before) pages++;
        }
        if (ch.isEmpty()) { ui.toast(reveal ? "Nothing covered in this notebook" : "Nothing to cover in this notebook"); return; }
        s.model.commit(ch);
        s.pages.invalidate();
        ui.toast((reveal ? "Revealed " : "Covered ") + ch.size() + " on " + pages + (pages == 1 ? " page" : " pages"), "Undo", s::undo);
    }

    // MARK: Customise

    /** parts, pattern or photo, colours, edges, ends, width, opacity, stickers */
    void panel(View anchor, Washi st, Consumer<Washi> save) {
        LinearLayout c = ui.col();
        View preview = ui.drawn(cv -> {
            float k = ui.dp, w = Ui.vw / k, h = Ui.vh / k;
            cv.save();
            cv.scale(k, k);
            Paint line = new Paint();
            line.setColor(ui.line);
            line.setStrokeWidth(1);
            for (float y = 14; y < h; y += 14) cv.drawLine(8, y, w - 8, y, line);
            float th = (float) Math.min(h - 8, st.width);
            cv.translate(12, (h - th) / 2);
            int a = cv.saveLayerAlpha(0, 0, w - 24, th, (int) (255 * st.opacity));
            st.draw(cv, w - 24, th, "preview");
            cv.restoreToCount(a);
            cv.restore();
        });
        preview.setContentDescription("Preview");
        preview.setBackground(ui.round(ui.dark ? 0xff2c2c2e : 0xffffffff, 12, true));
        c.addView(preview, ui.size(-1, 70));
        LinearLayout look = ui.col();
        c.addView(look);
        boolean[] bottom = {false};
        Runnable changed = () -> { save.accept(st); preview.invalidate(); };
        Runnable[] fill = new Runnable[1];
        fill[0] = () -> {
            look.removeAllViews();
            Runnable again = () -> { changed.run(); fill[0].run(); };
            List<Washi> mine = mine();
            if (!mine.isEmpty()) {
                look.addView(ui.head("My tapes · hold to remove"));
                Ui.Flow f = ui.flow(6);
                for (int i = 0; i < mine.size(); i++) {
                    final int k = i;
                    final Washi w = mine.get(i);
                    View t = thumb(w, "m" + i);
                    t.setBackground(ui.ripple(ui.round(ui.fill, 8, false), 8));
                    t.setContentDescription("My tape " + (i + 1));
                    t.setOnClickListener(v -> { copy(w, st); if (st.bottom == null) bottom[0] = false; again.run(); });
                    t.setOnLongClickListener(v -> {
                        List<Ui.Item> l = new ArrayList<>();
                        l.add(new Ui.Item("trash-2", "Remove", () -> { remove(k); fill[0].run(); }).danger());
                        ui.menu(t, "My tape " + (k + 1), l, 220);
                        return true;
                    });
                    f.put(t, ui.px(104), ui.px(44));
                }
                look.addView(f);
            }
            look.addView(ui.head("Parts"));
            look.addView(ui.segments(new String[] {"One part", "Two parts"}, st.bottom == null ? 0 : 1, k -> {
                if (k == 1 && st.bottom == null) {
                    st.bottom = new Washi.Part(st.top.json());
                    st.bottom.pattern = "plain";
                    st.bottom.base = "#cfe8ff";
                    if (st.edgeBottom.equals("straight")) st.edgeBottom = "scallop";
                    bottom[0] = true;
                }
                if (k == 0) { st.bottom = null; bottom[0] = false; }
                again.run();
            }));
            if (st.bottom != null) {
                look.addView(ui.segments(new String[] {"Top part", "Bottom part"}, bottom[0] ? 1 : 0, k -> { bottom[0] = k == 1; fill[0].run(); }), ui.m(Ui.full(), 0, 8, 0, 0));
                double[] sp = {0.35, 0.5, 0.65};
                int at = st.split < 0.42 ? 0 : st.split > 0.58 ? 2 : 1;
                look.addView(ui.segments(new String[] {"Top takes ⅓", "½", "⅔"}, at, k -> { st.split = sp[k]; changed.run(); }), ui.m(Ui.full(), 0, 8, 0, 0));
            }
            Washi.Part p = bottom[0] && st.bottom != null ? st.bottom : st.top;
            look.addView(ui.head("Pattern"));
            Ui.Flow f = ui.flow(6);
            for (String[] a : Washi.PATTERNS) {
                View t = ui.drawn(cv -> {
                    Washi.Part q = new Washi.Part();
                    q.pattern = a[0]; q.base = p.base; q.ink = p.ink;
                    float k = Ui.vw / 44f;
                    cv.save(); cv.scale(k, k);
                    Washi.drawPattern(cv, q, new RectF(0, 0, 44, Ui.vh / k));
                    cv.restore();
                });
                f.put(tile(t, a[0].equals(p.pattern), "Pattern " + a[1], v -> { p.pattern = a[0]; again.run(); }), ui.px(58), ui.px(42));
            }
            View photo;
            if (p.tile != null) photo = ui.drawn(cv -> { Washi.Part q = new Washi.Part(); q.pattern = "photo"; q.tile = p.tile; Washi.drawPattern(cv, q, new RectF(0, 0, Ui.vw, Ui.vh)); });
            else {
                FrameLayout add = ui.icon("image-plus", null, 20, ui.accent, null);
                add.setBackground(null);
                photo = add;
            }
            f.put(tile(photo, "photo".equals(p.pattern), "From a photo", v -> {
                // a tap on the photo in use picks another
                if (p.tile != null && !"photo".equals(p.pattern)) { p.pattern = "photo"; again.run(); }
                else pickPhoto(t -> { p.pattern = "photo"; p.tile = t; again.run(); });
            }), ui.px(58), ui.px(42));
            look.addView(f);
            colours(look, "Base colour", p.base, x -> { p.base = x; again.run(); });
            if (!"photo".equals(p.pattern)) colours(look, "Pattern colour", p.ink, x -> { p.ink = x; again.run(); });
            for (int i = 0; i < 2; i++) {
                boolean top = i == 0;
                look.addView(ui.head(top ? "Top edge" : "Bottom edge"));
                Ui.Flow ef = ui.flow(6);
                for (String[] e : Washi.EDGES) {
                    Washi w = new Washi();
                    w.top.pattern = "plain"; w.top.base = ui.dark ? "#8e8e93" : "#9fc3e6"; w.ends = "straight";
                    if (top) w.edgeTop = e[0]; else w.edgeBottom = e[0];
                    String name = e[0].equals("small") ? "Small scallop" : e[1];
                    f(ef, thumbAt(w, 18), name.equals("Small scallop") ? "Small" : name, (top ? st.edgeTop : st.edgeBottom).equals(e[0]), (top ? "Top edge " : "Bottom edge ") + name, v -> { if (top) st.edgeTop = e[0]; else st.edgeBottom = e[0]; again.run(); });
                }
                look.addView(ef);
            }
            look.addView(ui.head("Ends"));
            int ni = 1;
            for (int i = 0; i < Washi.ENDS.length; i++) if (Washi.ENDS[i][0].equals(st.ends)) ni = i;
            look.addView(ui.segments(new String[] {"Straight", "Zigzag", "Torn"}, ni, k -> { st.ends = Washi.ENDS[k][0]; changed.run(); }));
            widthRows(look, st, changed);
            opacityRows(look, st, changed);
            look.addView(ui.head("Stickers on the tape"));
            String[] sk = {"none", "few", "many"};
            look.addView(ui.segments(new String[] {"None", "A few", "Many"}, Math.max(0, java.util.Arrays.asList(sk).indexOf(st.stickers)), k -> { st.stickers = sk[k]; changed.run(); }));
            look.addView(ui.button("Save to My tapes", true, () -> { save(st); fill[0].run(); }), ui.m(Ui.full(), 0, 16, 0, 0));
        };
        fill[0].run();
        ui.pop(c, anchor, 380);
    }

    private static void copy(Washi from, Washi to) {
        Washi w = new Washi(from.json());
        to.top = w.top; to.bottom = w.bottom; to.split = w.split; to.edgeTop = w.edgeTop; to.edgeBottom = w.edgeBottom;
        to.ends = w.ends; to.width = w.width; to.opacity = w.opacity; to.stickers = w.stickers;
    }

    private View thumbAt(Washi w, double height) {
        return ui.drawn(c -> {
            float k = ui.dp, width = Ui.vw / k - 8;
            c.save(); c.scale(k, k); c.translate(4, (float) (Ui.vh / k - height) / 2);
            w.draw(c, width, (float) height, "edge");
            c.restore();
        });
    }

    private View tile(View in, boolean on, String label, View.OnClickListener tap) {
        FrameLayout box = new FrameLayout(s.getContext());
        GradientDrawable g = ui.round(ui.fill, 9, false);
        if (on) g.setStroke(ui.px(2.4), ui.accent);
        box.setBackground(g);
        in.setClickable(false);
        in.setContentDescription(null);
        box.addView(in, new FrameLayout.LayoutParams(ui.px(48), ui.px(32), Gravity.CENTER));
        box.setContentDescription(label);
        box.setSelected(on);
        box.setOnClickListener(tap);
        return box;
    }
    private void f(Ui.Flow flow, View picture, String name, boolean on, String label, View.OnClickListener tap) {
        LinearLayout t = ui.col();
        t.setGravity(Gravity.CENTER);
        t.addView(picture, ui.size(-1, 28));
        TextView n = ui.text(name, 11, ui.soft);
        n.setGravity(Gravity.CENTER);
        t.addView(n);
        GradientDrawable g = ui.round(ui.fill, 10, false);
        if (on) g.setStroke(ui.px(2.4), ui.accent);
        t.setBackground(g);
        t.setContentDescription(label);
        t.setSelected(on);
        t.setOnClickListener(tap);
        flow.put(t, ui.px(98), ui.px(50));
    }

    private void colours(LinearLayout into, String title, String now, Consumer<String> pick) {
        into.addView(ui.head(title));
        Ui.Flow f = ui.flow(2);
        for (String x : COLOURS) f.put(ui.dot(x, 26, x.equalsIgnoreCase(now), title + " " + x, () -> pick.accept(x)), ui.px(36), ui.px(36));
        FrameLayout any = ui.icon("palette", "Any colour, " + title.toLowerCase(java.util.Locale.ROOT), 20, ui.ink, null);
        any.setOnClickListener(v -> new ColorPanel(s, "ink").open(any, now, -1, pick::accept));
        f.put(any, ui.px(36), ui.px(36));
        into.addView(f);
    }

    /** named widths, a slider that is finer where tapes are narrow, and ± 2 */
    private void widthRows(LinearLayout into, Washi st, Runnable changed) {
        LinearLayout h = ui.row();
        h.addView(ui.head("Width"), ui.grow(-2));
        TextView value = ui.text(Math.round(st.width) + " pt", 13, ui.soft);
        value.setPadding(0, ui.px(12), 0, ui.px(6));
        h.addView(value);
        into.addView(h);
        LinearLayout row = ui.row();
        Ui.Slide slide = new Ui.Slide(ui, Math.sqrt(Math.max(0, st.width - 2) / 398), 0, 1, null);
        slide.setContentDescription("Width");
        Runnable show = () -> { value.setText(Math.round(st.width) + " pt"); changed.run(); };
        int at = -1;
        for (int i = 0; i < Washi.WIDTHS.length; i++) if (Math.abs(Washi.WIDTHS[i] - st.width) < 0.5) at = i;
        into.addView(ui.segments(new String[] {"Thin", "Medium", "Wide", "Extra wide"}, at, k -> { st.width = Washi.WIDTHS[k]; slide.set(Math.sqrt((st.width - 2) / 398)); show.run(); }));
        slide.changed = x -> { st.width = Math.round(2 + x * x * 398); show.run(); };
        java.util.function.IntConsumer nudge = d -> { st.width = Math.max(2, Math.min(400, Math.round(st.width) + d)); slide.set(Math.sqrt((st.width - 2) / 398)); show.run(); };
        row.addView(ui.icon("minus", "Narrower", () -> nudge.accept(-2)), ui.size(44, 44));
        row.addView(slide, ui.grow(-2));
        row.addView(ui.icon("plus", "Wider", () -> nudge.accept(2)), ui.size(44, 44));
        into.addView(row);
    }
    private void opacityRows(LinearLayout into, Washi st, Runnable changed) {
        LinearLayout h = ui.row();
        h.addView(ui.head("Opacity"), ui.grow(-2));
        TextView value = ui.text(Ui.percent(st.opacity), 13, ui.soft);
        value.setPadding(0, ui.px(12), 0, ui.px(6));
        h.addView(value);
        into.addView(h);
        LinearLayout row = ui.row();
        Ui.Slide slide = new Ui.Slide(ui, st.opacity, 0.1, 1, null);
        slide.setContentDescription("Opacity");
        Runnable show = () -> { value.setText(Ui.percent(st.opacity)); changed.run(); };
        slide.changed = x -> { st.opacity = Math.round(x * 100) / 100.0; show.run(); };
        java.util.function.IntConsumer nudge = d -> { st.opacity = Math.max(10, Math.min(100, Math.round(st.opacity * 100) + d)) / 100.0; slide.set(st.opacity); show.run(); };
        row.addView(ui.icon("minus", "Less opaque", () -> nudge.accept(-5)), ui.size(44, 44));
        row.addView(slide, ui.grow(-2));
        row.addView(ui.icon("plus", "More opaque", () -> nudge.accept(5)), ui.size(44, 44));
        into.addView(row);
    }

    // MARK: a photo as the pattern

    private void pickPhoto(Consumer<String> then) {
        s.pictures.pick(u -> s.pictures.read(u, (d, type) -> {
            Bitmap b = BitmapFactory.decodeByteArray(d, 0, d.length);
            String t = b == null ? null : tileOf(b);
            if (t == null) ui.toast("That photo couldn’t be used"); else then.accept(t);
        }));
    }

    static final int TILE_LIMIT = 350_000;
    /** a photo cut to a strip: 320 px high and up to 2048 wide, smaller only if needed to stay under the limit */
    static String tileOf(Bitmap photo) {
        int pw = photo.getWidth(), ph = photo.getHeight();
        if (pw <= 0 || ph <= 0) return null;
        boolean clear = seeThrough(photo);
        for (int target : new int[] {320, 256, 192, 144, 96, 64}) {
            int h = Math.min(target, ph);
            int full = (int) Math.max(8, Math.round((double) pw * h / ph));
            // a very long photo is cut at both sides, not squeezed
            int w = (int) Math.min(full, Math.round(target * 6.4));
            Bitmap small = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888);
            Canvas c = new Canvas(small);
            if (!clear) c.drawColor(0xffffffff);
            float x = (w - full) / 2f;
            c.drawBitmap(photo, null, new RectF(x, 0, x + full, h), new Paint(Paint.FILTER_BITMAP_FLAG | Paint.ANTI_ALIAS_FLAG));
            for (int q : clear ? new int[] {100} : new int[] {85, 72, 60}) {
                ByteArrayOutputStream out = new ByteArrayOutputStream();
                small.compress(clear ? Bitmap.CompressFormat.PNG : Bitmap.CompressFormat.JPEG, q, out);
                String t = Base64.encodeToString(out.toByteArray(), Base64.NO_WRAP);
                if (t.length() <= TILE_LIMIT) return t;
            }
        }
        return null;
    }
    /** does the picture really have see-through parts (not only an alpha channel) */
    private static boolean seeThrough(Bitmap b) {
        if (!b.hasAlpha()) return false;
        Bitmap s = Bitmap.createScaledBitmap(b, 256, 256, true);
        int[] px = new int[256 * 256];
        s.getPixels(px, 0, 256, 0, 0, 256, 256);
        for (int p : px) if ((p >>> 24) < 250) return true;
        return false;
    }
}
