package com.ponpaul.orbit.nativeplugin.editor;

import android.content.Context;
import android.content.SharedPreferences;
import android.graphics.Paint;
import android.graphics.Rect;
import android.graphics.RectF;
import android.text.Layout;
import java.text.BreakIterator;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import org.json.JSONArray;
import org.json.JSONObject;

/**
 * Handwriting into typed text, in place (the iPad's EditorWriteText.swift and EditorWriteInto.swift): the Write to text
 * pen, lasso › Convert to text, and writing into a selected text box (a zig-zag over words removes them). The writing is
 * read on the device (HandRead). Each change is one step: Undo brings the ink back.
 */
final class WriteText {
    private final EditorScreen s;
    private final Ui ui;
    WriteText(EditorScreen s) { this.s = s; ui = s.ui; }

    static SharedPreferences prefs(Context c) { return c.getSharedPreferences("orbit", 0); }
    /** the Write to text pen is in use */
    static boolean on(Context c) { return prefs(c).getBoolean("orbit-wtt", false); }
    static void set(Context c, boolean v) { prefs(c).edit().putBoolean("orbit-wtt", v).apply(); }
    /** the font the writing turns into (null: the Text tool's) */
    static String font(Context c) { return prefs(c).getString("orbit-wtt-font", null); }
    static void font(Context c, String f) { if (f == null) prefs(c).edit().remove("orbit-wtt-font").apply(); else prefs(c).edit().putString("orbit-wtt-font", f).apply(); }
    static boolean intoBoxes(Context c) { return prefs(c).getBoolean("orbit-write-into-boxes", true); }
    static void intoBoxes(Context c, boolean v) { prefs(c).edit().putBoolean("orbit-write-into-boxes", v).apply(); }

    // MARK: the pen's queue

    private final List<String> batch = new ArrayList<>();
    private EdConfig.Page page;
    /** the box the queued writing goes into (null: a new text box) */
    private String target;
    private final Runnable later = this::flush;

    /** the pen is down again: what's written isn't finished */
    void penDown() { s.removeCallbacks(later); }
    void queue(String id, EdConfig.Page p, String box) {
        if (!batch.isEmpty() && (page != p || !String.valueOf(box).equals(String.valueOf(target)))) flush();
        page = p;
        target = box;
        batch.add(id);
        s.removeCallbacks(later);
        s.postDelayed(later, 1300);
    }
    void flush() {
        s.removeCallbacks(later);
        if (batch.isEmpty()) return;
        // still writing: wait
        if (s.pages.penIsDown()) { s.postDelayed(later, 800); return; }
        List<String> ids = new ArrayList<>(batch);
        String box = target;
        batch.clear();
        target = null;
        if (box != null) into(ids, page, box); else replace(ids, page, true);
    }

    private List<EdObj> here(List<String> ids) {
        List<EdObj> l = new ArrayList<>();
        for (String i : ids) { EdObj o = s.model.objs.get(i); if (o != null) l.add(o); }
        return l;
    }
    private static RectF union(List<EdObj> l) { RectF b = null; for (EdObj o : l) if (b == null) b = new RectF(o.pageBounds()); else b.union(o.pageBounds()); return b; }

    // MARK: writing → a text box where it was

    /** lasso › Convert to text */
    void convert(List<EdObj> items) {
        EdConfig.Page p = s.pages.selPage;
        List<String> ids = new ArrayList<>();
        for (EdObj o : items) if (o.isStroke() && !"highlighter".equals(o.tool) && !s.model.fixed(o)) ids.add(o.id);
        if (ids.isEmpty()) { ui.toast("Select handwriting first"); return; }
        s.pages.clearSelection();
        replace(ids, p, false);
    }

    /** the writing is swapped for a text box where it was, about its size and in its colour */
    void replace(List<String> ids, EdConfig.Page p, boolean quiet) {
        List<EdObj> items = here(ids);
        if (items.isEmpty() || p == null) return;
        List<List<EdObj>> lines = HandRead.lines(items);
        if (lines.isEmpty()) return;
        if (!quiet) ui.toast("Reading your handwriting…");
        HandRead.read(s, lines, read -> {
            String text = read.trim();
            // erased or changed meanwhile: leave it
            List<EdObj> still = here(ids);
            if (still.size() != items.size()) return;
            if (text.isEmpty()) { ui.toast(quiet ? "Couldn't read that writing · it stays as ink" : "No writing recognised"); return; }
            try { put(still, p, text, quiet); } catch (Exception ignored) {}
        }, ui::toast);
    }

    private void put(List<EdObj> still, EdConfig.Page p, String text, boolean quiet) throws Exception {
        String[] lines = text.split("\n");
        int n = Math.max(1, lines.length);
        JSONObject t = s.cfg.text;
        String font = font(s.getContext()) != null ? font(s.getContext()) : t.optString("font", "sans");
        boolean bold = t.optBoolean("bold");
        double pen = 0;
        Map<String, Integer> colours = new HashMap<>();
        for (EdObj o : still) { pen = Math.max(pen, o.size); colours.merge(o.color, 1, Integer::sum); }
        String colour = java.util.Collections.max(colours.entrySet(), Map.Entry.comparingByValue()).getKey();
        RectF b = union(still);
        // as tall as the writing: this font's letters measured, to match the ink's height line for line
        double inkH = Math.max(8, b.height() - pen), perLine = inkH / (n + 0.3 * (n - 1));
        Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG | Paint.SUBPIXEL_TEXT_FLAG);
        paint.setTypeface(TextDraw.face(font, bold, false));
        paint.setTextSize(100);
        Rect r = new Rect();
        double glyph = 0, widest = 0, top = 0;
        int m = 0;
        for (String line : lines) {
            if (line.trim().isEmpty()) continue;
            paint.getTextBounds(line, 0, line.length(), r);
            if (r.height() > 1) { glyph += r.height(); m++; if (m == 1) top = -r.top; }
            widest = Math.max(widest, paint.measureText(line));
        }
        double size = m > 0 ? 100 * perLine / (glyph / m) : perLine / 0.72;
        double room = p.w - b.left - 12;
        if (widest * size / 100 > room && widest > 0) size = room * 100 / widest;
        size = Math.min(240, Math.max(10, Math.round(size)));
        double pad = TextDraw.pad("text"), width = Math.min(Math.max(60, widest * size / 100 + pad * 2 + 12), Math.max(60, p.w - b.left));
        JSONObject d = new JSONObject().put("variant", "text").put("text", text).put("fontSize", size).put("color", colour).put("fill", "").put("align", "left").put("bold", bold).put("font", font);
        if (t.optBoolean("italic")) d.put("italic", true);
        if (t.optBoolean("underline")) d.put("underline", true);
        String layer = still.get(0).layer();
        if (!layer.isEmpty()) d.put("layer", layer);
        double baseline = TextDraw.place(d, width).optDouble("firstBaseline");
        // the letters' tops line up with the writing's top
        double y = b.top + pen / 2 - (baseline - top * size / 100);
        EdObj made = s.item(p, "text", Math.max(0, b.left - pad), Math.max(0, y), width, TextDraw.height(d, width), d);
        Map<String, EdObj> ch = new LinkedHashMap<>();
        for (EdObj o : still) ch.put(o.id, null);
        ch.put(made.id, made);
        s.model.commit(ch);
        if (!quiet) ui.toast("Converted to text · Undo brings the writing back");
    }

    // MARK: writing into a text box

    /** the text box a stroke starting at this point is written on (plain kinds; not a checklist, not locked, not turned) */
    boolean takes(EdObj o, double x, double y) {
        if (o == null || !"text".equals(o.type) || s.model.fixed(o) || Math.abs(o.rot) >= 0.5 || "checklist".equals(o.data().optString("variant"))) return false;
        double h = Math.max(o.h, TextDraw.height(o.data(), o.w));
        return x >= o.x - 4 && x <= o.x + o.w + 4 && y >= o.y - 4 && y <= o.y + h + 4;
    }

    /** a zig-zag across words: the same scribble that erases ink, lying flat (cursive letters don't count) */
    static boolean isScratch(EdObj o, double zoom) {
        if (o.pts == null || !Scratch.isScribble(o.pts, zoom)) return false;
        RectF b = o.pageBounds();
        return b.width() > 14 && b.height() < b.width() * 1.2;
    }

    private static boolean thai(String t, int i) { return i >= 0 && i < t.length() && t.charAt(i) >= 0x0E00 && t.charAt(i) <= 0x0E7F; }
    /** where words start and end (Thai has no spaces: its words come from the dictionary) */
    private static boolean wordEdge(String t, int i) {
        if (i <= 0 || i >= t.length()) return true;
        if (Character.isWhitespace(t.charAt(i - 1)) || Character.isWhitespace(t.charAt(i))) return true;
        if (!thai(t, i - 1) && !thai(t, i)) return false;
        BreakIterator b = BreakIterator.getWordInstance(new java.util.Locale("th"));
        b.setText(t);
        return b.isBoundary(i);
    }

    /** new text and styled parts after replacing from..to with `insert` (styles after it move along) */
    private EdObj edited(EdObj o, int from, int to, String insert) {
        EdObj n = o.dup();
        try {
            JSONObject d = EdObj.shallow(o.data());
            n.j.put("data", d);
            String text = d.optString("text");
            d.put("text", text.substring(0, from) + insert + text.substring(to));
            JSONArray was = d.optJSONArray("spans"), spans = new JSONArray();
            int delta = insert.length() - (to - from);
            for (int i = 0; was != null && i < was.length(); i++) {
                JSONObject sp = new JSONObject(was.getJSONObject(i).toString());
                int a = sp.optInt("s"), e = sp.optInt("e");
                if (a >= to) { a += delta; e += delta; } else if (e > from) e = Math.max(a, e + delta);
                if (e > a) spans.put(sp.put("s", a).put("e", e));
            }
            if (was != null) d.put("spans", spans);
        } catch (Exception ignored) {}
        n.h = Math.max(n.h, TextDraw.height(n.data(), n.w));
        n.touch();
        return n;
    }

    /** the ink into the box (or, for a zig-zag, the words under it out of the box) */
    void into(List<String> ids, EdConfig.Page p, String boxId) {
        EdObj box = s.model.objs.get(boxId);
        List<EdObj> items = here(ids);
        if (box == null || items.isEmpty()) return;
        double pad = TextDraw.pad(box.data().optString("variant", "text")), k = TextDraw.K;
        String text = box.data().optString("text");
        Layout l = TextDraw.layout(box.data(), text, Math.max(10, box.w - pad * 2), false);
        RectF local = union(items);
        local.offset((float) -(box.x + pad), (float) -(box.y + pad));
        if (items.size() == 1 && isScratch(items.get(0), s.pages.scale() / s.getResources().getDisplayMetrics().density)) {
            int from = -1, to = -1;
            for (int i = 0; i < l.getLineCount(); i++) {
                if (l.getLineBottom(i) / k < local.top || l.getLineTop(i) / k > local.bottom) continue;
                if (local.left > l.getLineRight(i) / k || local.right < l.getLineLeft(i) / k) continue;
                int a = l.getOffsetForHorizontal(i, (float) (local.left * k)), b = l.getOffsetForHorizontal(i, (float) (local.right * k));
                from = from < 0 ? Math.min(a, b) : Math.min(from, Math.min(a, b));
                to = Math.max(to, Math.max(a, b));
            }
            if (from < 0 || to <= from) return;
            to = Math.min(to, text.length());
            // whole words, and one space with them
            while (from > 0 && !wordEdge(text, from)) from--;
            while (to < text.length() && !wordEdge(text, to)) to++;
            if (to < text.length() && text.charAt(to) == ' ') to++;
            Map<String, EdObj> ch = new LinkedHashMap<>();
            for (EdObj o : items) ch.put(o.id, null);
            EdObj n = edited(box, from, to, "");
            ch.put(n.id, n);
            s.model.commit(ch);
            return;
        }
        List<List<EdObj>> lines = HandRead.lines(items);
        if (lines.isEmpty()) return;
        HandRead.read(s, lines, read -> {
            String words = read.replace('\n', ' ').trim();
            List<EdObj> still = here(ids);
            EdObj now = s.model.objs.get(boxId);
            if (still.size() != items.size() || now == null) return;
            if (words.isEmpty()) { ui.toast("Couldn't read that writing · it stays as ink"); return; }
            String t = now.data().optString("text");
            Layout ly = TextDraw.layout(now.data(), t, Math.max(10, now.w - pad * 2), false);
            float used = 0, height = 0;
            for (int i = 0; i < ly.getLineCount() && !t.isEmpty(); i++) { used = Math.max(used, ly.getLineRight(i) / (float) k); height = ly.getLineBottom(i) / (float) k; }
            // where it was written: below the text → at the end; otherwise at the nearest word gap
            int at;
            String lead = "", trail = "";
            if (t.isEmpty()) at = 0;
            else if (local.centerY() > height + 4) {
                at = t.length();
                lead = local.left < used * 0.4 ? "\n" : thai(t, at - 1) && thai(words, 0) ? "" : " ";
            } else {
                int line = ly.getLineForVertical((int) (local.centerY() * k));
                at = Math.min(t.length(), ly.getOffsetForHorizontal(line, (float) (local.left * k)));
                while (at < t.length() && !wordEdge(t, at)) at++;
                if (at > 0 && !Character.isWhitespace(t.charAt(at - 1)) && !(thai(t, at - 1) && thai(words, 0))) lead = " ";
                if (at < t.length() && !Character.isWhitespace(t.charAt(at)) && !(thai(t, at) && thai(words, words.length() - 1))) trail = " ";
            }
            Map<String, EdObj> ch = new LinkedHashMap<>();
            for (EdObj o : still) ch.put(o.id, null);
            EdObj n = edited(now, at, at, lead + words + trail);
            ch.put(n.id, n);
            s.model.commit(ch);
            ui.toast("Added “" + (words.length() > 30 ? words.substring(0, 30) + "…" : words) + "” · Undo puts the ink back");
        }, ui::toast);
    }
}
