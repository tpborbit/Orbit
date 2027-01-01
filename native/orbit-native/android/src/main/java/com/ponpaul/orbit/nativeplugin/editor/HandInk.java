package com.ponpaul.orbit.nativeplugin.editor;

import android.view.View;
import android.widget.LinearLayout;
import android.widget.Switch;
import android.widget.TextView;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import org.json.JSONArray;
import org.json.JSONObject;

/**
 * "My handwriting" in the notebook (the iPad's EditorHandwriting.swift and EditorTypedInk.swift): the Text tool's
 * option, what a closed box sends to be written, and typed handwriting opened again as words. The web app writes the
 * ink (editor command `handwrite`); the ink keeps its text box on a few strokes (`data.typed`), so it can be opened.
 */
final class HandInk {
    private final EditorScreen s;
    private final Ui ui;
    HandInk(EditorScreen s) { this.s = s; ui = s.ui; }

    // MARK: settings (kept with the Text tool's, as the iPad keeps them)

    /** the handwritings made: [{ id, name, isDefault, learned }] */
    JSONArray list() {
        JSONArray a = s.cfg.raw.optJSONArray("handwritings");
        return a == null ? new JSONArray() : a;
    }
    private JSONObject find(String id) {
        JSONArray a = list();
        for (int i = 0; i < a.length(); i++) if (a.optJSONObject(i).optString("id").equals(id)) return a.optJSONObject(i);
        return null;
    }
    private JSONObject usual() {
        JSONArray a = list();
        for (int i = 0; i < a.length(); i++) if (a.optJSONObject(i).optBoolean("isDefault")) return a.optJSONObject(i);
        return a.optJSONObject(0);
    }
    /** the handwriting the Text tool writes in (null: ordinary text) */
    String id() {
        String h = s.cfg.text.optString("handwriting", "");
        return h.isEmpty() ? null : h;
    }
    void id(String v) { ToolOptions.put(s.cfg.text, "handwriting", v == null ? "" : v); s.typing.liveSync(); }
    double space() { return s.cfg.text.optDouble("hwSpace", 0); }
    double mess() { return s.cfg.text.optDouble("hwMess", 0.35); }
    boolean lines() { return s.cfg.text.optBoolean("hwLines", true); }

    /** on: the one used last, else the default */
    void turn(boolean on) {
        if (!on) { id(null); return; }
        String last = s.prefs.getString("orbit-hw-last", "");
        JSONObject h = find(last) != null ? find(last) : usual();
        if (h == null) return;
        s.prefs.edit().putString("orbit-hw-last", h.optString("id")).apply();
        id(h.optString("id"));
    }

    /** this box becomes ink when it closes */
    boolean writes(EdObj o) { return id() != null && "text".equals(o.type) && "text".equals(o.data().optString("variant", "text")); }

    // MARK: how words are written

    /** everything but the letters that decides how words are written */
    static final class Look {
        int seed;
        double mess, space;
        boolean lines, wrap;
        Look(int seed, double mess, double space, boolean lines, boolean wrap) { this.seed = seed; this.mess = mess; this.space = space; this.lines = lines; this.wrap = wrap; }
        static Look of(JSONObject d) {
            return d == null || !d.has("seed") ? null : new Look(d.optInt("seed", 1), d.optDouble("mess", 0.35), d.optDouble("space", 0), d.optBoolean("lines", true), d.optBoolean("wrap", false));
        }
        JSONObject json() {
            try { return new JSONObject().put("seed", seed).put("mess", mess).put("space", space).put("lines", lines).put("wrap", wrap); }
            catch (Exception e) { return new JSONObject(); }
        }
        boolean same(Look o) { return o != null && seed == o.seed && mess == o.mess && space == o.space && lines == o.lines && wrap == o.wrap; }
    }
    static int seed(String t) {
        int n = 0;
        for (int i = 0; i < t.length();) {
            int c = t.codePointAt(i);
            n = (n * 31 + c) & 0x7fffffff;
            i += Character.charCount(c);
        }
        return n;
    }
    private Look now(int seed, boolean wrap) { return new Look(seed, mess(), space(), lines(), wrap); }
    /** how a box is written while it's typed in and when it closes: opened ink keeps its letters' shapes */
    Look liveLook(String boxId) { return now(open != null && open.boxId.equals(boxId) ? open.look.seed : seed(boxId), true); }

    private String pageIdOf(String owner) {
        for (EdConfig.Page p : s.cfg.pages) if (p.owner.equals(owner)) return p.id;
        return owner.substring(owner.indexOf(':') + 1);
    }

    /** the question for the ink of the words so far (live.ts) */
    JSONObject liveCommand(EdObj o, String text, Look look) throws Exception {
        double size = o.data().optDouble("fontSize", 20);
        JSONObject box = TextDraw.place(o.data(), o.w).put("wrap", look.wrap).put("lines", new JSONArray());
        return new JSONObject().put("cmd", "handwriteLive").put("pageId", pageIdOf(o.owner)).put("x", o.x).put("y", o.y).put("width", Math.max(40, o.w)).put("text", text).put("size", size)
            .put("color", "#1d1d1f").put("tool", "ballpoint").put("handwritingId", id()).put("messiness", look.mess).put("spacing", look.space / 100)
            .put("fitLines", look.lines && o.rot == 0).put("lineHeight", size * 1.35).put("seed", look.seed).put("box", box);
    }

    static JSONObject record(EdObj b, String hid, Look look) throws Exception {
        return new JSONObject().put("x", b.x).put("y", b.y).put("w", b.w).put("h", b.h).put("d", b.data()).put("hw", hid).put("look", look.json());
    }

    // MARK: writing

    /** ink on its way: request → what it takes the place of */
    private static final class Waiting {
        final List<String> gone = new ArrayList<>();
        EdObj box;
        double turn;
        Runnable done;
        boolean reopened;
    }
    private final Map<String, Waiting> waiting = new LinkedHashMap<>();
    boolean busy() { return !waiting.isEmpty(); }

    /** writes `box`'s words as ink: the box (and `replacing`, older ink) go in the same moment, only when the ink is here */
    private String write(EdObj box, String hid, List<EdObj> replacing, Look look, Runnable done) {
        String rid = EdObj.newId();
        try {
            JSONObject d = box.data();
            double size = d.optDouble("fontSize", 20);
            Waiting w = new Waiting();
            w.box = box;
            w.turn = box.rot;
            w.done = done;
            w.gone.add(box.id);
            for (EdObj o : replacing) w.gone.add(o.id);
            JSONObject c = new JSONObject().put("cmd", "handwrite").put("requestId", rid).put("pageId", pageIdOf(box.owner)).put("x", box.x).put("y", box.y)
                .put("width", Math.max(40, box.w)).put("text", d.optString("text")).put("size", size).put("color", d.optString("color", "#1d1d1f")).put("tool", "ballpoint")
                .put("handwritingId", hid).put("messiness", look.mess).put("spacing", look.space / 100).put("fitLines", look.lines && box.rot == 0)
                .put("lineHeight", size * 1.35).put("seed", look.seed).put("box", TextDraw.place(d, box.w).put("wrap", look.wrap))
                .put("replaceIds", new JSONArray(w.gone)).put("typed", record(box, hid, look));
            String layer = (replacing.isEmpty() ? box : replacing.get(0)).layer();
            if (!layer.isEmpty()) c.put("layer", layer);
            waiting.put(rid, w);
            s.send(c);
            // no answer: everything stays as it was
            s.postDelayed(() -> fail(rid), 20_000);
        } catch (Exception e) {
            if (done != null) done.run();
        }
        return rid;
    }

    /** a text box just closed with My handwriting on: it becomes ink (the box stays if anything goes wrong) */
    void boxClosed(EdObj o, Runnable done) {
        if (!writes(o) || o.data().optString("text").trim().isEmpty()) { if (done != null) done.run(); return; }
        write(o, id(), new ArrayList<>(), liveLook(o.id), done);
    }

    /** the selection menu's "Turn into my handwriting": typed boxes written in the person's handwriting */
    void turnInto(List<EdObj> items) {
        JSONObject def = usual();
        String hid = id() != null ? id() : def == null ? null : def.optString("id");
        if (hid == null) { ui.toast("Make your handwriting first: Settings › My handwriting"); return; }
        boolean any = false;
        for (EdObj o : items) if ("text".equals(o.type) && !o.data().optString("text").trim().isEmpty()) {
            write(o, hid, new ArrayList<>(), now(seed(o.id), false), null);
            any = true;
        }
        if (any) ui.toast("Writing it in your hand…");
    }

    /** the strokes of a request, just before its answer. False: not one of ours */
    boolean added(String rid, JSONArray put) {
        Waiting w = waiting.get(rid);
        if (w == null) return false;
        List<String> gone = new ArrayList<>(w.gone);
        if (w.reopened) {
            s.model.closeWords();
            open = null;
            gone.remove(w.box.id);
        }
        // turned words: the ink turns with them
        if (w.turn != 0) for (int i = 0; i < put.length(); i++) turnInk(put.optJSONObject(i), w.turn, w.box.x, w.box.y);
        s.model.applyAdded(put, String.join(",", gone));
        if (w.turn != 0) for (int i = 0; i < put.length(); i++) s.model.resave(put.optJSONObject(i).optString("id"));
        finish(rid);
        return true;
    }
    static void turnInk(JSONObject o, double deg, double px, double py) {
        try {
            double a = Math.toRadians(deg), x = o.optDouble("x"), y = o.optDouble("y"), w = o.optDouble("width"), h = o.optDouble("height");
            double cx = x + w / 2 - px, cy = y + h / 2 - py;
            o.put("x", px + cx * Math.cos(a) - cy * Math.sin(a) - w / 2).put("y", py + cx * Math.sin(a) + cy * Math.cos(a) - h / 2).put("rotation", o.optDouble("rotation") + deg);
        } catch (Exception ignored) {}
    }
    /** an answer: { requestId, ok } */
    void answer(JSONObject h) {
        String rid = h.optString("requestId");
        if (!waiting.containsKey(rid)) return;
        if (!h.optBoolean("ok")) fail(rid);
    }
    private void fail(String rid) {
        Waiting w = waiting.get(rid);
        if (w == null) return;
        if (w.reopened) {
            // not written: the ink as it was, nothing lost
            String words = w.box.data().optString("text");
            s.model.closeWords();
            open = null;
            ui.toast("Couldn’t write that; your handwriting is unchanged", "Copy words", () -> s.clip.text(words));
        }
        finish(rid);
    }
    private void finish(String rid) {
        Waiting w = waiting.remove(rid);
        if (w != null && w.done != null) w.done.run();
        s.pages.all();
    }

    // MARK: typed handwriting opened again

    static final class Open {
        String boxId;
        List<EdObj> old;
        String before, hand, tool;
        Look look;
        Object[] settings;
    }
    Open open;

    private static final class Info { JSONObject box; String hw; Look look; }
    private static Info info(List<EdObj> ink) {
        for (EdObj o : ink) {
            if (!o.isStroke()) continue;
            JSONObject data = o.data(), t = data.optJSONObject("typed");
            if (t == null) continue;
            JSONObject d = t.optJSONObject("d");
            JSONArray b = t.optJSONArray("b");
            if (d == null || b == null || b.length() != 4 || t.optInt("n") != o.pts.length || b.optDouble(2) <= 0 || b.optDouble(3) <= 0) continue;
            double sx = o.w / b.optDouble(2), sy = o.h / b.optDouble(3);
            if (!(sx > 0.02 && sy > 0.02 && sx < 50 && sy < 50)) continue;
            try {
                JSONObject dd = new JSONObject(d.toString()).put("fontSize", Math.round(d.optDouble("fontSize", 20) * sy * 10) / 10.0).put("color", o.color);
                // from the stroke's corner to the box's (turned ink: turned the same way)
                double dx = (t.optDouble("x") - b.optDouble(0)) * sx, dy = (t.optDouble("y") - b.optDouble(1)) * sy, a = Math.toRadians(o.rot);
                Info i = new Info();
                i.box = new JSONObject().put("x", o.x + dx * Math.cos(a) - dy * Math.sin(a)).put("y", o.y + dx * Math.sin(a) + dy * Math.cos(a))
                    .put("width", Math.max(20, t.optDouble("w", 200) * sx)).put("height", t.optDouble("h", 30) * sy).put("rotation", o.rot).put("data", dd);
                i.hw = t.optString("hw");
                i.look = Look.of(t.optJSONObject("look"));
                return i;
            } catch (Exception e) { return null; }
        }
        return null;
    }
    static boolean typed(List<EdObj> items) { return info(items) != null; }

    /** each typed handwriting among these items, whole: its strokes (also on the next page) and the letters it shows
     *  in the plain font, and nothing else */
    List<List<EdObj>> pieces(List<EdObj> items) {
        List<List<EdObj>> out = new ArrayList<>();
        java.util.Set<String> used = new java.util.HashSet<>();
        for (EdObj o : items) {
            if (!o.isStroke() || used.contains(o.id) || info(java.util.Collections.singletonList(o)) == null) continue;
            List<EdObj> from = items;
            if (!o.group().isEmpty()) {
                from = new ArrayList<>();
                for (EdObj k : s.model.objs.values()) if (o.group().equals(k.group())) from.add(k);
                from.sort((a, b) -> Double.compare(a.z, b.z));
            }
            List<EdObj> piece = new ArrayList<>();
            for (EdObj x : from) if ((x.isStroke() || ("text".equals(x.type) && !x.group().isEmpty())) && !used.contains(x.id) && !x.locked
                    // (written in one go: the web app gives all strokes of a call the same time)
                    && Math.abs(NotebookView.createdAt(x) - NotebookView.createdAt(o)) < 2500) piece.add(x);
            if (piece.isEmpty()) continue;
            for (EdObj x : piece) used.add(x.id);
            out.add(piece);
        }
        return out;
    }

    /** the typed handwriting under a point (its strokes, or between them); null: none */
    List<String> at(EdConfig.Page p, double x, double y) {
        java.util.Set<String> seen = new java.util.HashSet<>();
        List<EdObj> on = s.model.on(p.owner);
        for (int i = on.size() - 1; i >= 0; i--) {
            EdObj o = on.get(i);
            // a text box on top of it comes first
            if ("text".equals(o.type) && !o.locked && o.group().isEmpty() && o.pageBounds().contains((float) x, (float) y)) return null;
            if (!o.isStroke() || s.model.fixed(o) || o.group().isEmpty() || !seen.add(o.group())) continue;
            List<EdObj> here = new ArrayList<>();
            android.graphics.RectF area = null;
            for (EdObj k : on) if (o.group().equals(k.group())) {
                here.add(k);
                if (area == null) area = new android.graphics.RectF(k.pageBounds()); else area.union(k.pageBounds());
            }
            if (info(here) == null || area == null) continue;
            area.inset(-8, -8);
            if (!area.contains((float) x, (float) y)) continue;
            List<String> ids = new ArrayList<>();
            for (EdObj k : here) ids.add(k.id);
            return ids;
        }
        return null;
    }

    /** the handwriting these words were written in, if it's still there, else the one used now */
    private String handFor(String hw) {
        if (find(hw) != null) return hw;
        if (id() != null && find(id()) != null) return id();
        JSONObject d = usual();
        return d == null ? null : d.optString("id");
    }

    /** opens the words: a text box stands in for the ink while you type (the saved page keeps the ink until you're done) */
    boolean open(List<String> ids) {
        if (open != null || busy()) { ui.toast("Still writing…"); return false; }
        s.typing.finish();
        List<EdObj> picked = new ArrayList<>();
        for (String i : ids) if (s.model.objs.containsKey(i)) picked.add(s.model.objs.get(i));
        List<List<EdObj>> ps = pieces(picked);
        if (ps.isEmpty()) return false;
        List<EdObj> old = ps.get(0);
        Info t = info(old);
        EdObj carrier = null;
        for (EdObj o : old) if (o.isStroke() && info(java.util.Collections.singletonList(o)) != null) { carrier = o; break; }
        if (t == null || carrier == null) return false;
        String hand = handFor(t.hw);
        if (hand == null) { ui.toast("Make your handwriting first: Settings › My handwriting"); return false; }
        EdConfig.Page page = s.pages.pageOf(carrier.owner);
        if (page == null) return false;
        if (!"text".equals(s.pages.tool)) s.setTool("text");
        s.pages.clearSelection();
        try {
            String bid = EdObj.newId(), made = EdObj.isoNow();
            JSONObject raw = t.box.put("id", bid).put("ownerId", carrier.owner).put("type", "text").put("z", s.model.nextZ(carrier.owner)).put("locked", false).put("createdAt", made).put("updatedAt", made);
            EdObj box = EdObj.from(raw);
            Open e = new Open();
            e.boxId = bid;
            e.old = old;
            e.before = box.data().toString();
            e.hand = hand;
            e.tool = id();
            e.settings = new Object[] {s.cfg.text.opt("hwMess"), s.cfg.text.opt("hwSpace"), s.cfg.text.opt("hwLines")};
            if (t.look != null) {
                ToolOptions.put(s.cfg.text, "hwMess", t.look.mess);
                ToolOptions.put(s.cfg.text, "hwSpace", t.look.space);
                ToolOptions.put(s.cfg.text, "hwLines", t.look.lines);
            }
            e.look = now(t.look != null ? t.look.seed : seed(bid), true);
            open = e;
            ToolOptions.put(s.cfg.text, "handwriting", hand);
            s.model.openWords(box, old);
            s.typing.start(page, 0, 0, box);
            return true;
        } catch (Exception ex) {
            giveBack();
            return false;
        }
    }

    /** the Text tool writes the way it did before the words were opened */
    private void giveBack() {
        Open e = open;
        if (e == null) return;
        String[] k = {"hwMess", "hwSpace", "hwLines"};
        for (int i = 0; i < 3; i++) if (e.settings[i] == null) s.cfg.text.remove(k[i]); else ToolOptions.put(s.cfg.text, k[i], e.settings[i]);
        ToolOptions.put(s.cfg.text, "handwriting", e.tool == null ? "" : e.tool);
    }

    /** done typing: unchanged → the same ink; changed → written again; emptied → gone; My handwriting off → plain text */
    void closed(EdObj n, boolean empty, Runnable done) {
        Open e = open;
        String hid = id();
        Look look = liveLook(n.id);
        giveBack();
        Map<String, EdObj> gone = new HashMap<>();
        for (EdObj o : e.old) gone.put(o.id, null);
        if (empty) {
            s.model.closeWords();
            open = null;
            s.model.commit(gone);
            done.run();
            return;
        }
        boolean same = true;
        try {
            JSONObject was = new JSONObject(e.before);
            for (String k : new String[] {"text", "font", "fontSize", "color", "align", "bold", "italic"})
                if (!(k.equals("fontSize") ? Math.abs(n.data().optDouble(k) - was.optDouble(k)) < 0.05 : String.valueOf(n.data().opt(k)).equals(String.valueOf(was.opt(k))))) same = false;
        } catch (Exception ex) { same = false; }
        if (same && e.hand.equals(hid) && look.same(e.look)) {
            s.model.closeWords();
            open = null;
            done.run();
            return;
        }
        if (hid == null) {
            s.model.closeWords();
            open = null;
            gone.put(n.id, n);
            s.model.commit(gone);
            done.run();
            return;
        }
        s.model.swapQuietly(n);
        String rid = write(n, hid, e.old, look, done);
        if (waiting.containsKey(rid)) waiting.get(rid).reopened = true;
    }

    // MARK: the Text panel's "My handwriting" (the iPad's TextPanel)

    /** the row in the panel: "Make my handwriting…", or its name (opens its settings) and the switch */
    View row(Runnable close, Runnable settings) {
        LinearLayout r = ui.row();
        boolean none = list().length() == 0;
        TextView b = ui.button(none ? "Make my handwriting…" : "My handwriting ›", false, () -> {
            if (none) { close.run(); s.close("go:/settings?section=handwriting&new=1"); return; }
            if (id() == null) turn(true);
            settings.run();
        });
        r.addView(b, ui.grow(48));
        if (!none) {
            Switch sw = new Switch(s.getContext());
            sw.setChecked(id() != null);
            sw.setContentDescription("My handwriting");
            sw.setOnClickListener(v -> turn(sw.isChecked()));
            r.addView(sw, ui.m(ui.size(-2, 48), 8, 0, 0, 0));
        }
        return r;
    }

    View settings(Runnable back, Runnable close, Runnable refresh) {
        LinearLayout c = ui.col();
        LinearLayout h = ui.row();
        h.addView(ui.icon("chevron-left", "Back to the Text panel", 20, ui.ink, back), ui.size(48, 48));
        h.addView(ui.head("My handwriting"), ui.grow(-2));
        c.addView(h);
        JSONObject cur = id() == null || find(id()) == null ? usual() : find(id());
        if (cur == null) return c;
        String hid = cur.optString("id");
        TextView which = ui.chip("Handwriting: " + cur.optString("name") + (list().length() > 1 ? " ▾" : ""), false, null);
        which.setContentDescription("Which handwriting");
        which.setOnClickListener(v -> {
            List<Ui.Item> l = new ArrayList<>();
            for (int i = 0; i < list().length(); i++) {
                JSONObject x = list().optJSONObject(i);
                l.add(new Ui.Item(null, x.optString("name"), () -> { id(x.optString("id")); s.prefs.edit().putString("orbit-hw-last", x.optString("id")).apply(); refresh.run(); }).on(x.optString("id").equals(hid)));
            }
            ui.menu(which, null, l, 240);
        });
        c.addView(which, ui.size(-2, 40));
        c.addView(ui.slider("Letter spacing", space(), -10, 30, v -> Math.round(v) == 0 ? "Natural" : (v > 0 ? "+" : "") + Math.round(v), v -> { ToolOptions.put(s.cfg.text, "hwSpace", Math.round(v)); s.typing.liveSync(); }), Ui.full());
        c.addView(ui.slider("Messiness", mess(), 0, 1, Ui::percent, v -> { ToolOptions.put(s.cfg.text, "hwMess", Math.round(v * 100) / 100.0); s.typing.liveSync(); }), Ui.full());
        c.addView(ui.toggle("Sit on the page’s lines", null, lines(), v -> { ToolOptions.put(s.cfg.text, "hwLines", v); s.typing.liveSync(); }));
        boolean learned = cur.optBoolean("learned");
        c.addView(ui.button(learned ? "Learn from my words again" : "Learn from my words", false, () -> { close.run(); s.close("go:/settings?section=handwriting&hw=" + hid + "&learn=1"); }), ui.m(Ui.full(), 0, 8, 0, 0));
        if (learned) {
            c.addView(ui.hint("Samut learned your spacing from the words you wrote."));
            c.addView(ui.button("Use the normal spacing instead", false, () -> {
                s.cmd("handwriting-reset", "id", hid);
                try { cur.put("learned", false); } catch (Exception ignored) {}
                refresh.run();
            }));
        } else c.addView(ui.hint("Write a few short lines and Samut copies how your letters sit together."));
        c.addView(ui.button("Edit letters…", false, () -> { close.run(); s.close("go:/settings?section=handwriting&hw=" + hid); }), ui.m(Ui.full(), 0, 8, 0, 0));
        return c;
    }
}
