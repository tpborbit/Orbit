package com.ponpaul.orbit.nativeplugin.editor;

import android.graphics.RectF;
import android.text.Editable;
import android.text.TextWatcher;
import android.view.Gravity;
import android.view.View;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import org.json.JSONArray;
import org.json.JSONObject;

/** search this notebook (typed words, the PDF's words, comments, handwriting once read) or every notebook */
final class SearchPanel {
    private final EditorScreen s;
    private final Ui ui;
    private LinearLayout box, list;
    private EditText field;
    private TextView count;
    private boolean all, ink;
    static final class Hit { String page, text, kind, doc, what; int number; RectF r; }
    /** only some kinds of result: all, handwriting, typed, PDF, pictures (kept for next time, like the iPad) */
    private static int only;
    private static final String[] KINDS = {"All", "Handwriting", "Typed", "PDF", "Pictures"};
    private final List<Hit> hits = new ArrayList<>();
    private int at = -1;
    /** what the handwriting on a page says (read once, again after it changes) */
    private static final Map<String, String> read = new HashMap<>();
    /** the words in each picture, by its file */
    private static final Map<String, String> pictured = new HashMap<>();
    private static String file(EdObj o) { return "image".equals(o.type) ? o.data().optString("fileId") : ""; }
    SearchPanel(EditorScreen s) { this.s = s; ui = s.ui; }

    boolean close() {
        if (box == null) return false;
        ui.keyboard(field, false);
        s.removeView(box);
        box = null;
        s.pages.marks.clear();
        s.pages.markNow = null;
        s.pages.all();
        return true;
    }
    void pageChanged() {}

    void open() {
        if (box != null) { ui.keyboard(field, true); return; }
        box = ui.col();
        box.setBackground(ui.round(ui.panel, 18, true));
        box.setElevation(ui.px(14));
        box.setClickable(true);
        box.setClipToOutline(true);
        LinearLayout r = ui.row();
        r.setPadding(ui.px(10), ui.px(10), ui.px(4), ui.px(4));
        field = ui.field("Search", "");
        field.setContentDescription("Search words");
        field.setImeOptions(android.view.inputmethod.EditorInfo.IME_ACTION_SEARCH);
        r.addView(field, ui.grow(46));
        count = ui.text("", 13, ui.soft);
        count.setPadding(ui.px(10), 0, ui.px(4), 0);
        r.addView(count);
        r.addView(ui.icon("chevron-up", "Previous result", 19, ui.ink, () -> step(-1)), ui.size(38, 44));
        r.addView(ui.icon("chevron-down", "Next result", 19, ui.ink, () -> step(1)), ui.size(38, 44));
        r.addView(ui.icon("x", "Close search", 19, ui.ink, this::close), ui.size(40, 44));
        box.addView(r);
        LinearLayout w = ui.row();
        w.setPadding(ui.px(10), 0, ui.px(10), ui.px(6));
        w.addView(ui.segments(new String[] {"This notebook", "All notebooks"}, 0, i -> { all = i == 1; go(); }), ui.grow(-2));
        box.addView(w);
        LinearLayout kw = ui.row();
        kw.setPadding(ui.px(10), 0, ui.px(10), ui.px(6));
        kw.addView(ui.segments(KINDS, only, i -> { only = i; fill(false); mark(); }), ui.grow(-2));
        box.addView(kw);
        list = ui.col();
        list.setPadding(ui.px(6), 0, ui.px(6), ui.px(8));
        box.addView(ui.scroll(list), new LinearLayout.LayoutParams(-1, 0, 1));
        s.addView(box);
        place(false);
        field.addTextChangedListener(new TextWatcher() {
            @Override public void beforeTextChanged(CharSequence a, int b, int c, int d) {}
            @Override public void onTextChanged(CharSequence a, int b, int c, int d) {}
            @Override public void afterTextChanged(Editable e) { s.removeCallbacks(later); s.postDelayed(later, 280); }
        });
        field.setOnEditorActionListener((v, a, k) -> { if (hits.isEmpty()) go(); else step(1); return true; });
        ui.keyboard(field, true);
    }
    private final Runnable later = this::go;
    private void place(boolean results) {
        if (box == null) return;
        int h = Math.min(ui.px(results ? 460 : 148), s.getHeight() - s.topBarBottom() - s.keyboardOrNav() - ui.px(24));
        FrameLayout.LayoutParams p = new FrameLayout.LayoutParams(ui.phone() ? -1 : ui.px(430), Math.max(ui.px(148), h), Gravity.TOP | Gravity.RIGHT);
        p.setMargins(ui.px(8), s.topBarBottom() + ui.px(8), ui.px(ui.phone() ? 8 : 12), 0);
        box.setLayoutParams(p);
    }
    private String q() { return field == null ? "" : field.getText().toString().trim(); }

    private void go() {
        if (box == null) return;
        hits.clear();
        at = -1;
        String q = q().toLowerCase();
        s.pages.marks.clear();
        s.pages.markNow = null;
        if (q.isEmpty()) { fill(false); s.pages.all(); return; }
        if (all) { s.cmd("search-all", "q", q()); fill(true); return; }
        for (int i = 0; i < s.cfg.pages.size(); i++) {
            EdConfig.Page p = s.cfg.pages.get(i);
            for (EdObj o : s.model.on(p.owner)) {
                String t = "text".equals(o.type) || "comment".equals(o.type) ? words(o) : "";
                if (t.toLowerCase().contains(q)) add(p, i, t, "comment".equals(o.type) ? "Comment" : "Typed", o.pageBounds(), q);
                String in = pictured.get(file(o));
                if (in != null && in.toLowerCase().contains(q)) { add(p, i, in, "Picture", o.pageBounds(), q); hits.get(hits.size() - 1).what = "pic"; }
            }
            String w = read.get(key(p));
            if (w != null && w.toLowerCase().contains(q)) { RectF b = null; for (EdObj o : s.model.on(p.owner)) if (o.isStroke()) { if (b == null) b = o.pageBounds(); else b.union(o.pageBounds()); } add(p, i, w, "Handwriting", b, q); }
        }
        s.cmd("search", "q", q());
        fill(true);
        mark();
    }
    private String key(EdConfig.Page p) { int n = 0; long v = 0; for (EdObj o : s.model.on(p.owner)) if (o.isStroke()) { n++; v += o.id.hashCode(); } return n == 0 ? "" : p.id + ":" + n + ":" + v; }
    private static String words(EdObj o) {
        JSONArray it = o.data().optJSONArray("items");
        StringBuilder b = new StringBuilder(o.data().optString("text"));
        for (int i = 0; it != null && i < it.length(); i++) b.append(' ').append(it.optJSONObject(i).optString("text"));
        return b.append(' ').append(o.data().optString("quote")).toString().trim();
    }
    private void add(EdConfig.Page p, int i, String t, String kind, RectF r, String q) {
        Hit h = new Hit();
        h.page = p.id; h.number = i + 1; h.kind = kind; h.r = r;
        int k = Math.max(0, t.toLowerCase().indexOf(q) - 30);
        h.text = (k > 0 ? "…" : "") + t.substring(k, Math.min(t.length(), k + 110)).replace('\n', ' ');
        hits.add(h);
    }
    /** the PDF's words, found by the web app */
    void found(JSONObject o) {
        if (box == null || all || !o.optString("q").equals(q())) return;
        JSONArray a = o.optJSONArray("hits");
        for (int i = 0; a != null && i < a.length(); i++) {
            JSONObject h = a.optJSONObject(i);
            JSONArray r = h.optJSONArray("rects");
            for (int k = 0; r != null && k < r.length(); k++) {
                JSONObject b = r.optJSONObject(k);
                Hit x = new Hit();
                x.page = h.optString("pageId"); x.kind = "PDF"; x.text = h.optString("snippet");
                for (int n = 0; n < s.cfg.pages.size(); n++) if (s.cfg.pages.get(n).id.equals(x.page)) x.number = n + 1;
                x.r = new RectF((float) b.optDouble("x"), (float) b.optDouble("y"), (float) (b.optDouble("x") + b.optDouble("width")), (float) (b.optDouble("y") + b.optDouble("height")));
                hits.add(x);
            }
        }
        hits.sort((x, y) -> x.number != y.number ? x.number - y.number : Float.compare(x.r == null ? 0 : x.r.top, y.r == null ? 0 : y.r.top));
        fill(false);
        mark();
    }
    void foundAll(JSONObject o) {
        if (box == null || !all || !o.optString("q").equals(q())) return;
        hits.clear();
        JSONArray a = o.optJSONArray("hits");
        for (int i = 0; a != null && i < a.length(); i++) {
            JSONObject h = a.optJSONObject(i);
            Hit x = new Hit();
            x.doc = h.optString("docId"); x.page = h.optString("pageId"); x.number = h.optInt("page");
            x.kind = h.optString("title");
            x.what = h.optString("kind");
            x.text = h.optString("snippet");
            hits.add(x);
        }
        fill(!o.optBoolean("done", true));
    }
    private static boolean shown(Hit h) {
        String k = h.what != null ? h.what : h.kind;
        switch (only) {
            case 1: return k.equals("Handwriting") || k.equals("ink");
            case 2: return k.equals("Typed") || k.equals("Comment") || k.equals("text") || k.equals("title");
            case 3: return k.equals("PDF") || k.equals("pdf") || k.equals("scan");
            case 4: return k.equals("pic");
            default: return true;
        }
    }
    private List<Hit> visible() { List<Hit> l = new ArrayList<>(); for (Hit h : hits) if (shown(h)) l.add(h); return l; }
    private void mark() {
        s.pages.marks.clear();
        for (Hit h : visible()) if (h.r != null) s.pages.marks.computeIfAbsent(h.page, k -> new ArrayList<>()).add(h.r);
        s.pages.all();
    }
    private void step(int d) { int n = visible().size(); if (n == 0) return; to((at + d + n) % n); }
    private void to(int i) {
        at = i;
        List<Hit> l = visible();
        Hit h = l.get(i);
        if (h.doc != null && !h.doc.equals(s.cfg.docId)) { s.close("open:" + h.doc + (h.page.isEmpty() ? "" : "#" + h.page)); return; }
        s.pages.markNow = h.r;
        s.pages.markPage = h.page;
        if (h.r != null) s.pages.show(h.page, h.r); else for (int k = 0; k < s.cfg.pages.size(); k++) if (s.cfg.pages.get(k).id.equals(h.page)) s.pages.goTo(k, true);
        s.pages.all();
        count.setText((at + 1) + " / " + l.size());
        ui.keyboard(field, false);
    }

    private void fill(boolean busy) {
        list.removeAllViews();
        List<Hit> l = visible();
        at = -1;
        count.setText(q().isEmpty() ? "" : l.isEmpty() ? (busy ? "…" : "0") : "" + l.size());
        place(!q().isEmpty());
        if (q().isEmpty()) return;
        if (l.isEmpty() && !busy) { TextView t = ui.hint("No match for “" + q() + "”"); t.setPadding(ui.px(12), ui.px(10), ui.px(12), ui.px(10)); list.addView(t); }
        if (!all && !ink) {
            boolean unread = false;
            for (EdConfig.Page p : s.cfg.pages) { String k = key(p); if (!k.isEmpty() && !read.containsKey(k)) unread = true; }
            boolean pics = !unreadPictures().isEmpty();
            if (unread || pics) list.addView(ui.menuRow(new Ui.Item("scan-text", unread ? "Search my handwriting too" : "Search pictures too", this::readInk).sub(unread ? "Reads this notebook's writing" + (pics ? " and pictures" : "") + " on the device" : "Reads the words in this notebook's pictures (not Thai)"), null));
        }
        for (int i = 0; i < Math.min(120, l.size()); i++) {
            Hit h = l.get(i);
            final int k = i;
            list.addView(ui.menuRow(new Ui.Item(null, h.text, () -> to(k)).sub(h.kind + (h.number > 0 ? " · page " + h.number : "")), null));
        }
    }
    private List<String> unreadPictures() {
        List<String> l = new ArrayList<>();
        for (EdConfig.Page p : s.cfg.pages) for (EdObj o : s.model.on(p.owner)) { String f = file(o); if (!f.isEmpty() && !pictured.containsKey(f) && !l.contains(f)) l.add(f); }
        return l;
    }
    private void readInk() {
        ink = true;
        ui.toast("Reading this notebook…");
        pictures(unreadPictures(), 0);
    }
    /** the pictures first (no download needed), then the writing */
    private void pictures(List<String> files, int i) {
        if (i >= files.size()) { next(0); return; }
        s.pictures.words(files.get(i), t -> { pictured.put(files.get(i), t); pictures(files, i + 1); });
    }
    private void next(int i) {
        if (i >= s.cfg.pages.size()) { ink = false; go(); return; }
        EdConfig.Page p = s.cfg.pages.get(i);
        String k = key(p);
        if (k.isEmpty() || read.containsKey(k)) { next(i + 1); return; }
        // Thai and English both, so either is found
        HandRead.readBoth(s, HandRead.lines(s.model.on(p.owner)), t -> { read.put(k, t); next(i + 1); }, no -> { ink = false; ui.toast(no); });
    }
    void typeForTest(String t) { field.setText(t); }
}
