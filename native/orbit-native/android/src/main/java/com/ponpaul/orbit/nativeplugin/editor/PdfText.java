package com.ponpaul.orbit.nativeplugin.editor;

import android.content.Intent;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.RectF;
import android.net.Uri;
import android.view.MotionEvent;
import android.view.View;
import android.widget.LinearLayout;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import org.json.JSONArray;
import org.json.JSONObject;

/** a PDF's own words: hold one to choose it, drag the ends for more, then highlight, underline, copy, look it up,
 *  translate, comment or make a flash card. The web app reads the words (page-words); they're kept per page. */
final class PdfText implements NotebookView.Overlay {
    private final EditorScreen s;
    private final Ui ui;
    static final class Run { String t; float x, y, w, h; int at; }
    static final class Words { final List<Run> runs = new ArrayList<>(); String text = ""; }
    private final Map<String, Words> kept = new HashMap<>();
    private EdConfig.Page page;
    private int a = -1, b = -1, grab;
    private double wx, wy;
    private Runnable otherwise;
    private String waiting;
    /** All Pages: every page's words are chosen together */
    private List<EdConfig.Page> many;
    private final java.util.Set<String> wanted = new java.util.HashSet<>();
    private View bar;
    private final Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);

    PdfText(EditorScreen s) { this.s = s; ui = s.ui; }
    boolean has() { return page != null && b > a && a >= 0; }

    void words(JSONObject o) {
        Words w = new Words();
        JSONArray r = o.optJSONArray("runs");
        StringBuilder t = new StringBuilder();
        Run last = null;
        for (int i = 0; r != null && i < r.length(); i++) {
            JSONObject q = r.optJSONObject(i);
            Run n = new Run();
            n.t = q.optString("t"); n.x = (float) q.optDouble("x"); n.y = (float) q.optDouble("y"); n.w = (float) q.optDouble("w"); n.h = (float) q.optDouble("h");
            if (n.t.isEmpty()) continue;
            if (last != null) { boolean same = Math.abs(n.y - last.y) < Math.max(n.h, last.h) * 0.5; if (!same) t.append('\n'); else if (n.x - (last.x + last.w) > n.h * 0.16 && !last.t.endsWith(" ") && !n.t.startsWith(" ")) t.append(' '); }
            n.at = t.length();
            t.append(n.t);
            w.runs.add(n);
            last = n;
        }
        w.text = t.toString();
        String id = o.optString("pageId");
        kept.put(id, w);
        if (wanted.remove(id) && wanted.isEmpty()) chooseAll();
        if (id.equals(waiting)) { waiting = null; for (EdConfig.Page q : s.cfg.pages) if (q.id.equals(id)) choose(q); }
    }

    /** the PDF's own words inside a circled area */
    String within(EdConfig.Page q, android.graphics.RectF box) {
        Words w = kept.get(q.id);
        StringBuilder t = new StringBuilder();
        Run last = null;
        for (int i = 0; w != null && i < w.runs.size(); i++) {
            Run n = w.runs.get(i);
            if (!box.contains(n.x + n.w / 2, n.y + n.h / 2)) continue;
            if (last != null) t.append(Math.abs(n.y - last.y) < n.h * 0.5 ? " " : "\n");
            t.append(n.t);
            last = n;
        }
        return t.toString().trim();
    }

    // MARK: PDF forms (EditorForms.swift): fields lightly tinted; a tap types into one (an ordinary text box made to
    // its size, so it saves, syncs, searches and exports like any text), ticks a box or picks from its list

    private final Map<String, JSONArray> fields = new HashMap<>();
    private NotebookView.Overlay tint;
    void fields(JSONObject o) {
        for (java.util.Iterator<String> k = o.keys(); k.hasNext();) { String id = k.next(); fields.put(id, o.optJSONArray(id)); }
        if (tint == null) {
            final Paint t = new Paint(Paint.ANTI_ALIAS_FLAG);
            tint = new NotebookView.Overlay() {
                @Override public boolean touch(MotionEvent e) { return false; }
                @Override public void draw(Canvas c) {
                    for (EdConfig.Page q : s.cfg.pages) {
                        JSONArray l = fields.get(q.id);
                        for (int i = 0; l != null && i < l.length(); i++) {
                            RectF r = s.pages.toScreen(q, rect(l.optJSONObject(i)));
                            t.setStyle(Paint.Style.FILL); t.setColor(Color.argb(20, 0, 122, 255)); c.drawRoundRect(r, 4, 4, t);
                            t.setStyle(Paint.Style.STROKE); t.setStrokeWidth(1); t.setColor(Color.argb(90, 0, 122, 255)); c.drawRoundRect(r, 4, 4, t);
                        }
                    }
                }
            };
            s.pages.overlays.add(0, tint);
        }
        s.pages.invalidate();
    }
    private static RectF rect(JSONObject f) { float x = (float) f.optDouble("x"), y = (float) f.optDouble("y"); return new RectF(x, y, x + (float) f.optDouble("width"), y + (float) f.optDouble("height")); }
    private JSONObject fieldAt(EdConfig.Page q, double x, double y) {
        JSONArray l = fields.get(q.id);
        for (int i = 0; l != null && i < l.length(); i++) { RectF r = rect(l.optJSONObject(i)); r.inset(-2, -2); if (r.contains((float) x, (float) y)) return l.optJSONObject(i); }
        return null;
    }
    private EdObj value(EdConfig.Page q, String name) {
        for (EdObj o : s.model.on(q.owner)) if ("text".equals(o.type) && name.equals(o.data().optString("formField"))) return o;
        return null;
    }
    /** the field's words as a text box of its size */
    private EdObj put(EdConfig.Page q, JSONObject f, String text, String align) {
        EdObj was = value(q, f.optString("name"));
        if (was != null) { EdObj n = was.with(d -> d.put("text", text)); s.pages.one(n); return n; }
        RectF r = rect(f);
        boolean many = f.optBoolean("multiline");
        double fs = many ? 12 : Math.max(8, Math.min(16, r.height() * 0.62));
        try {
            JSONObject d = new JSONObject().put("variant", "text").put("text", text).put("fontSize", fs).put("color", "#1d1d1f").put("fill", "").put("align", align).put("bold", false).put("formField", f.optString("name"));
            String now = EdObj.isoNow();
            EdObj o = EdObj.from(new JSONObject().put("id", EdObj.newId()).put("ownerId", q.owner).put("type", "text").put("x", r.left).put("y", r.top + (many ? 0 : Math.max(0, r.height() - fs * 1.3 - 4) / 2))
                .put("width", r.width()).put("height", many ? r.height() : fs * 1.3 + 4).put("rotation", 0).put("z", s.model.nextZ(q.owner)).put("locked", false).put("data", d).put("createdAt", now).put("updatedAt", now));
            s.pages.one(o);
            return o;
        } catch (Exception e) { return null; }
    }
    private void clearValue(EdObj o) { Map<String, EdObj> ch = new LinkedHashMap<>(); ch.put(o.id, null); s.model.commit(ch); }
    void fill(String pageId, JSONObject f) {
        EdConfig.Page q = null;
        for (EdConfig.Page x : s.cfg.pages) if (x.id.equals(pageId)) q = x;
        if (q == null) return;
        String kind = f.optString("kind"), name = f.optString("name");
        EdConfig.Page on = q;
        if (kind.equals("check")) {
            EdObj o = value(q, name);
            if (o != null) { clearValue(o); return; }
            // a radio button: the others in its group are cleared
            int hash = name.indexOf('#');
            if (hash >= 0) for (EdObj x : new ArrayList<>(s.model.on(q.owner))) if (x.data().optString("formField").startsWith(name.substring(0, hash + 1))) clearValue(x);
            put(q, f, "✓", "center");
        } else if (kind.equals("choice") && f.optJSONArray("options") != null && f.optJSONArray("options").length() > 0) {
            List<Ui.Item> l = new ArrayList<>();
            JSONArray o = f.optJSONArray("options");
            for (int i = 0; i < o.length(); i++) { String v = o.optString(i); l.add(new Ui.Item(null, v, () -> put(on, f, v, "left"))); }
            EdObj was = value(q, name);
            if (was != null) l.add(new Ui.Item("x", "Clear", () -> clearValue(was)).danger());
            RectF at = s.pages.toScreen(q, rect(f));
            s.ui.menuAt(at.left, at.bottom, null, l);
        } else {
            EdObj o = value(q, name);
            if (o == null) o = put(q, f, "", "left");
            if (o != null) s.typing.start(q, o.x, o.y, o);
        }
    }

    // links inside the PDF (planners, contents pages)
    private final Map<String, JSONArray> links = new HashMap<>();
    void links(JSONObject o) { for (java.util.Iterator<String> k = o.keys(); k.hasNext();) { String id = k.next(); links.put(id, o.optJSONArray(id)); } }
    private final Runnable ask = this::askLinks;
    private final java.util.Set<String> asked = new java.util.HashSet<>();
    void pageShown() { s.removeCallbacks(ask); s.postDelayed(ask, 500); }
    private void askLinks() { EdConfig.Page q = s.page(); if ("pdf".equals(q.kind) && asked.add(q.id)) { s.cmd("page-links", "pageId", q.id); if (!kept.containsKey(q.id)) s.cmd("page-words", "pageId", q.id); } }
    JSONObject linkAt(EdConfig.Page q, double x, double y) {
        JSONObject f = fieldAt(q, x, y);
        if (f != null) try { return new JSONObject().put("field", f).put("pageId", q.id); } catch (Exception ignored) {}
        JSONArray l = links.get(q.id);
        for (int i = 0; l != null && i < l.length(); i++) { JSONObject o = l.optJSONObject(i); if (x >= o.optDouble("x") && y >= o.optDouble("y") && x <= o.optDouble("x") + o.optDouble("w") && y <= o.optDouble("y") + o.optDouble("h")) return o; }
        return null;
    }

    /** held on a PDF page: the word there, or whatever else a long press does */
    void hold(EdConfig.Page q, double x, double y, Runnable other) {
        clear();
        wx = x; wy = y; otherwise = other;
        if (kept.containsKey(q.id)) { choose(q); return; }
        waiting = q.id;
        s.cmd("page-words", "pageId", q.id);
        // no answer (an old page, no text): the menu
        s.postDelayed(() -> { if (q.id.equals(waiting)) { waiting = null; other.run(); } }, 1800);
    }
    private void choose(EdConfig.Page q) {
        Words w = kept.get(q.id);
        int at = w == null ? -1 : charAt(w, wx, wy, 6);
        if (at < 0) { if (otherwise != null) otherwise.run(); return; }
        java.text.BreakIterator it = java.text.BreakIterator.getWordInstance(new java.util.Locale("th"));
        it.setText(w.text);
        int e = it.following(Math.min(at, w.text.length() - 1)), st = it.previous();
        page = q;
        a = st; b = e;
        while (b > a && Character.isWhitespace(w.text.charAt(b - 1))) b--;
        s.pages.overlays.add(this);
        s.pages.invalidate();
        showBar();
    }
    private int charAt(Words w, double x, double y, double tol) {
        Run best = null;
        double bd = 1e9;
        for (Run r : w.runs) {
            double dx = x < r.x ? r.x - x : x > r.x + r.w ? x - r.x - r.w : 0, dy = y < r.y ? r.y - y : y > r.y + r.h ? y - r.y - r.h : 0, d = dx + dy * 2.5;
            if (d < bd) { bd = d; best = r; }
        }
        if (best == null || tol > 0 && bd > tol) return -1;
        double f = (x - best.x) / Math.max(1, best.w);
        int i = 0;
        while (i < best.t.length() - 1 && part(best, i + 1) <= f) i++;
        return best.at + i;
    }
    /** how far along a run its first n letters reach (0…1): letters are not equally wide */
    private static final Paint WIDE = new Paint();
    static { WIDE.setTextSize(100); }
    private static float part(Run r, int n) {
        if (n <= 0) return 0;
        if (n >= r.t.length()) return 1;
        float all = WIDE.measureText(r.t);
        return all <= 0 ? (float) n / r.t.length() : WIDE.measureText(r.t, 0, n) / all;
    }
    /** the chosen words as boxes, one for each line */
    void allPages() {
        clear();
        for (EdConfig.Page q : s.cfg.pages) if ("pdf".equals(q.kind) && !kept.containsKey(q.id)) { wanted.add(q.id); s.cmd("page-words", "pageId", q.id); }
        if (wanted.isEmpty()) chooseAll();
        else { ui.toast("Selecting…"); s.postDelayed(() -> { if (!wanted.isEmpty()) { wanted.clear(); chooseAll(); } }, 6000); }
    }
    private void chooseAll() {
        List<EdConfig.Page> l = new ArrayList<>();
        for (EdConfig.Page q : s.cfg.pages) { Words w = kept.get(q.id); if (w != null && !w.text.trim().isEmpty()) l.add(q); }
        if (l.isEmpty()) { ui.toast("No selectable text in this PDF"); return; }
        clear();
        many = l;
        s.pages.overlays.add(this);
        s.pages.invalidate();
        showAllBar();
        ui.toast("Selected the text of " + l.size() + (l.size() == 1 ? " page" : " pages"));
    }
    private void showAllBar() {
        LinearLayout l = ui.row();
        l.setPadding(ui.px(6), 0, ui.px(6), 0);
        l.setBackground(ui.round(ui.panel, 16, true));
        l.setElevation(ui.px(9));
        l.setClickable(true);
        l.addView(ui.icon("copy", "Copy", this::copy), ui.size(48, 48));
        l.addView(ui.icon("highlighter", "Highlight", () -> markAll("#ffcc00", false)), ui.size(48, 48));
        l.addView(ui.icon("underline", "Underline", () -> markAll("#ff3b30", true)), ui.size(48, 48));
        l.addView(ui.icon("share", "Share…", () -> share(text())), ui.size(48, 48));
        l.addView(ui.icon("x", "Deselect", this::clear), ui.size(48, 48));
        bar = l;
        android.widget.FrameLayout.LayoutParams q = new android.widget.FrameLayout.LayoutParams(-2, ui.px(48), android.view.Gravity.TOP | android.view.Gravity.CENTER_HORIZONTAL);
        q.topMargin = (int) s.pages.topInset + ui.px(8);
        s.addView(l, q);
    }
    private void markAll(String colour, boolean under) {
        Map<String, EdObj> ch = new LinkedHashMap<>();
        for (EdConfig.Page q : many) marks(ch, q, rectsOf(kept.get(q.id), 0, kept.get(q.id).text.length()), colour, under);
        s.model.commit(ch);
        clear();
    }

    List<RectF> rects() {
        Words w = page == null ? null : kept.get(page.id);
        return w == null ? new ArrayList<>() : rectsOf(w, a, b);
    }
    private List<RectF> rectsOf(Words w, int a, int b) {
        List<RectF> l = new ArrayList<>();
        for (Run r : w.runs) {
            int st = Math.max(a, r.at), e = Math.min(b, r.at + r.t.length());
            if (st >= e) continue;
            float x0 = r.x + r.w * part(r, st - r.at), x1 = r.x + r.w * part(r, e - r.at);
            RectF q = l.isEmpty() ? null : l.get(l.size() - 1);
            if (q != null && Math.abs(q.centerY() - (r.y + r.h / 2)) < r.h * 0.5 && x0 - q.right < r.h * 1.2 && x0 >= q.left - 1) q.union(x0, r.y, x1, r.y + r.h);
            else l.add(new RectF(x0, r.y, x1, r.y + r.h));
        }
        return l;
    }
    String text() {
        if (many != null) { StringBuilder all = new StringBuilder(); for (EdConfig.Page q : many) all.append(all.length() > 0 ? "\n\n" : "").append(kept.get(q.id).text); return all.toString(); }
        Words w = page == null ? null : kept.get(page.id); return w == null || !has() ? "" : w.text.substring(a, Math.min(b, w.text.length())).replace('\n', ' ').trim(); }

    void clear() {
        if (bar != null) { s.removeView(bar); bar = null; }
        waiting = null;
        if (many != null) { many = null; s.pages.overlays.remove(this); s.pages.invalidate(); }
        if (page == null) return;
        page = null;
        a = b = -1;
        s.pages.overlays.remove(this);
        s.pages.invalidate();
    }

    @Override public void draw(Canvas c) {
        if (many != null) {
            p.setStyle(Paint.Style.FILL);
            p.setColor(Color.argb(70, 41, 120, 255));
            for (EdConfig.Page q : many) for (RectF r : rectsOf(kept.get(q.id), 0, kept.get(q.id).text.length())) c.drawRect(s.pages.toScreen(q, r), p);
            return;
        }
        if (!has()) return;
        List<RectF> l = rects();
        p.setStyle(Paint.Style.FILL);
        p.setColor(Color.argb(70, 41, 120, 255));
        for (RectF r : l) c.drawRect(s.pages.toScreen(page, r), p);
        if (l.isEmpty()) return;
        p.setColor(NotebookView.BLUE);
        RectF f = s.pages.toScreen(page, l.get(0)), e = s.pages.toScreen(page, l.get(l.size() - 1));
        float w = ui.px(1.2), r = ui.px(7);
        c.drawRect(f.left - w, f.top, f.left + w, f.bottom, p);
        c.drawCircle(f.left, f.top - r, r, p);
        c.drawRect(e.right - w, e.top, e.right + w, e.bottom, p);
        c.drawCircle(e.right, e.bottom + r, r, p);
    }
    @Override public boolean touch(MotionEvent e) {
        if (!has()) return false;
        int act = e.getActionMasked();
        List<RectF> l = rects();
        if (act == MotionEvent.ACTION_DOWN) {
            if (l.isEmpty()) { clear(); return false; }
            RectF f = s.pages.toScreen(page, l.get(0)), g = s.pages.toScreen(page, l.get(l.size() - 1));
            double d0 = Math.hypot(e.getX() - f.left, e.getY() - f.top), d1 = Math.hypot(e.getX() - g.right, e.getY() - g.bottom);
            grab = Math.min(d0, d1) > ui.px(36) ? 0 : d0 < d1 ? 1 : 2;
            if (grab > 0) { if (bar != null) bar.setVisibility(View.GONE); return true; }
            // a touch elsewhere: let go of the words (a scroll keeps them)
            tapX = e.getX(); tapY = e.getY();
            if (e.getToolType(0) != MotionEvent.TOOL_TYPE_FINGER && s.cfg.isInk(s.pages.tool)) { clear(); return false; }
            s.pages.postDelayed(() -> { if (grab == 0 && !s.pages.isPressed() && page != null && Math.abs(s.pages.toScreen(page, 0, 0)[1] - f0) < 2) clear(); }, 260);
            f0 = s.pages.toScreen(page, 0, 0)[1];
            return false;
        }
        if (grab > 0 && act == MotionEvent.ACTION_MOVE) {
            float[] o = s.pages.toScreen(page, 0, 0);
            float k = s.pages.scale();
            int at = charAt(kept.get(page.id), (e.getX() - o[0]) / k, (e.getY() - o[1]) / k + (grab == 1 ? 6 : -6), 0);
            if (grab == 1) a = Math.min(at, b - 1); else b = Math.max(at + 1, a + 1);
            s.pages.invalidate();
        }
        if (act == MotionEvent.ACTION_UP || act == MotionEvent.ACTION_CANCEL) { grab = 0; showBar(); }
        return true;
    }
    private float tapX, tapY, f0;

    void follow() { if (bar != null && has()) place(); }
    private void place() {
        List<RectF> l = rects();
        if (l.isEmpty() || bar == null) return;
        RectF r = s.pages.toScreen(page, l.get(0)), e = s.pages.toScreen(page, l.get(l.size() - 1));
        int h = ui.px(48), w = Math.min(s.getWidth() - ui.px(16), bar.getMeasuredWidth());
        android.widget.FrameLayout.LayoutParams q = new android.widget.FrameLayout.LayoutParams(-2, h, android.view.Gravity.TOP | android.view.Gravity.LEFT);
        float y = r.top - h - ui.px(26);
        if (y < s.pages.topInset + ui.px(6)) y = Math.min(s.getHeight() - s.pages.bottomInset - h - ui.px(8), e.bottom + ui.px(26));
        q.topMargin = (int) y;
        q.leftMargin = (int) Math.max(ui.px(8), Math.min(s.getWidth() - w - ui.px(8), (r.left + e.right) / 2 - w / 2f));
        bar.setLayoutParams(q);
    }
    private void showBar() {
        if (bar != null) s.removeView(bar);
        LinearLayout l = ui.row();
        l.setPadding(ui.px(6), 0, ui.px(6), 0);
        l.setBackground(ui.round(ui.panel, 16, true));
        l.setElevation(ui.px(9));
        l.setClickable(true);
        for (String c : new String[] {"#ffcc00", "#34c759", "#5ac8fa", "#ff6482"}) l.addView(ui.dot(c, 22, false, "Highlight " + c, () -> mark(c, false)), ui.size(34, 44));
        l.addView(ui.icon("underline", "Underline", () -> mark("#ff3b30", true)), ui.size(42, 44));
        l.addView(ui.icon("copy", "Copy", this::copy), ui.size(42, 44));
        l.addView(ui.icon("search", "Look up", this::lookUp), ui.size(42, 44));
        l.addView(ui.icon("graduation-cap", "Flash card", this::card), ui.size(42, 44));
        View m = ui.icon("ellipsis", "More", null);
        m.setOnClickListener(v -> {
            List<Ui.Item> i = new ArrayList<>();
            i.add(new Ui.Item("languages", "Translate", this::translate));
            i.add(new Ui.Item("volume-2", "Read aloud", () -> Speak.say(s, text())));
            i.add(new Ui.Item("message-square-plus", "Comment", () -> { List<RectF> r = rects(); EdConfig.Page q = page; String t = text(); mark("#ffcc00", false); s.selection.addComment(q, r.get(r.size() - 1).right + 14, r.get(0).top, t); }));
            i.add(new Ui.Item("type", "Copy into a text box", () -> { List<RectF> r = rects(); EdConfig.Page q = page; String t = text(); clear(); s.typing.put(q, r.get(0).left, r.get(r.size() - 1).bottom + 24, t); }));
            i.add(new Ui.Item("text-select", "Select All", () -> { a = 0; b = kept.get(page.id).text.length(); s.pages.invalidate(); showBar(); }));
            i.add(new Ui.Item("files", "All Pages", this::allPages));
            i.add(new Ui.Item("share", "Share…", () -> share(text())));
            ui.menu(m, null, i, 250);
        });
        l.addView(m, ui.size(42, 44));
        bar = l;
        s.addView(l, new android.widget.FrameLayout.LayoutParams(-2, ui.px(48)));
        l.measure(View.MeasureSpec.makeMeasureSpec(s.getWidth(), View.MeasureSpec.AT_MOST), View.MeasureSpec.makeMeasureSpec(ui.px(48), View.MeasureSpec.EXACTLY));
        place();
    }

    void copy() { s.clip.text(text()); clear(); }
    /** the words marked: highlighter-wide lines, or lines under them; together one item */
    private void mark(String colour, boolean under) {
        Map<String, EdObj> ch = new LinkedHashMap<>();
        marks(ch, page, rects(), colour, under);
        s.model.commit(ch);
        clear();
    }
    private void marks(Map<String, EdObj> ch, EdConfig.Page q, List<RectF> l, String colour, boolean under) {
        String g = EdObj.newId();
        double z = s.model.nextZ(q.owner);
        for (RectF r : l) try {
            JSONObject d = new JSONObject();
            EdObj o;
            if (under) { d.put("stroke", colour); d.put("fill", ""); d.put("strokeWidth", 1.6); o = Shapes.fromPoints(q.owner, z++, "line", new double[] {r.left, r.bottom + 1.5, r.right, r.bottom + 1.5}, d); }
            else { d.put("kind", "rect"); d.put("stroke", ""); d.put("fill", colour); d.put("strokeWidth", 0); d.put("radius", 2); d.put("opacity", 0.38); o = Shapes.make(q.owner, z++, r.left - 1, r.top - 0.5, r.width() + 2, r.height() + 1, d); }
            if (l.size() > 1) o.set("groupId", g);
            ch.put(o.id, o);
        } catch (Exception ignored) {}
    }
    private void card() {
        String t = text();
        clear();
        LinearLayout c = ui.col();
        c.setPadding(ui.px(20), 0, ui.px(20), ui.px(18));
        android.widget.EditText f = ui.field("Question", t), k = ui.field("Answer", "");
        c.addView(ui.head("Question"));
        c.addView(f);
        c.addView(ui.head("Answer"));
        c.addView(k);
        c.addView(ui.button("Swap", false, () -> { String x = f.getText().toString(); f.setText(k.getText()); k.setText(x); }), ui.m(Ui.full(), 0, 12, 0, 8));
        Ui.Pop[] pop = new Ui.Pop[1];
        c.addView(ui.button("Add flash card", true, () -> { if (f.getText().toString().trim().isEmpty() || k.getText().toString().trim().isEmpty()) { ui.toast("Type both sides"); return; } s.cmd("card-add", "front", f.getText().toString().trim(), "back", k.getText().toString().trim()); pop[0].close(); }), Ui.full());
        pop[0] = ui.sheet("Flash card", c, 440, 0);
        ui.keyboard(k, true);
    }

    // MARK: look up (LookUp.java); translate: the translate app, else the web

    void lookUp() { lookUp(s, text()); }
    static void lookUp(EditorScreen s, String t) { LookUp.open(s, t); }
    void translate() { translate(s, text()); }
    static void translate(EditorScreen s, String t) {
        boolean th = t.matches("(?s).*[\\u0E00-\\u0E7F].*");
        try { s.getContext().startActivity(new Intent(Intent.ACTION_PROCESS_TEXT).setType("text/plain").putExtra(Intent.EXTRA_PROCESS_TEXT, t).putExtra(Intent.EXTRA_PROCESS_TEXT_READONLY, true).setPackage("com.google.android.apps.translate")); }
        catch (Exception e) { s.openUrl("https://translate.google.com/?sl=auto&tl=" + (th ? "en" : "th") + "&text=" + Uri.encode(t.length() > 1500 ? t.substring(0, 1500) : t)); }
    }
    private void share(String t) { try { s.getContext().startActivity(Intent.createChooser(new Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, t), "Share")); } catch (Exception ignored) {} }
}
