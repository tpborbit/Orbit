package com.ponpaul.orbit.nativeplugin.editor;

import android.view.View;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import org.json.JSONArray;
import org.json.JSONObject;

/** ⋯ : everything for the notebook and the page */
final class MoreMenu {
    private final EditorScreen s;
    private final Ui ui;
    MoreMenu(EditorScreen s) { this.s = s; ui = s.ui; }

    /** the iPad's order and words (updatePageMenu), then what only Android has */
    void open(View at) {
        List<Ui.Item> l = new ArrayList<>();
        boolean board = s.cfg.board;
        boolean saved = !s.model.unsaved();
        l.add(new Ui.Item(saved ? "check" : "history", saved ? "All changes saved" : "Saving…", null).off(true));
        int i = s.pages.currentPage(), n = s.cfg.pages.size();
        // a phone has no room for these in the top bar
        if (ui.phone() && !board) {
            l.add(Ui.LINE);
            l.add(new Ui.Item("chevron-left", "Previous page", () -> s.pages.goTo(i - 1, true)).off(i <= 0));
            l.add(new Ui.Item("chevron-right", "Next page", () -> s.pages.goTo(i + 1, true)).off(i >= n - 1));
            l.add(new Ui.Item("hash", "Go to page…", s::goToPage));
        }
        if (ui.phone() || board) {
            l.add(Ui.LINE);
            l.add(new Ui.Item("search", "Search", s::openSearch));
            l.add(new Ui.Item("zoom-in", "Zoom in", () -> s.pages.zoomBy(1.25f)));
            l.add(new Ui.Item("zoom-out", "Zoom out", () -> s.pages.zoomBy(0.8f)));
            l.add(new Ui.Item("scan", "Fit page", s.pages::fitPage));
        }
        l.add(Ui.LINE);
        if (!board) {
            l.add(new Ui.Item("share", "Export / Share…", () -> ExportSheet.open(s)));
            l.add(new Ui.Item("layers", "Layers…", () -> layers(at)));
            l.add(new Ui.Item("square", "Around the pages", () -> around(at)));
        }
        l.add(new Ui.Item("timer", "Focus", () -> new FocusPanel(s).open(at)));
        l.add(new Ui.Item("calculator", "Calculator", () -> new Calculator(s).open()));
        if (!board) {
            l.add(new Ui.Item("presentation", "Present", () -> Present.open(s)));
            l.add(Ui.LINE);
            l.add(new Ui.Item("eye-off", "Hide a colour", () -> hide(at)));
            if (!s.pages.quiz.isEmpty()) l.add(new Ui.Item("eye", "Show all colours", () -> { s.pages.quiz.clear(); s.pages.quizOpen.clear(); s.pages.all(); }));
            l.add(new Ui.Item("contrast", "Invert colours", this::invert).on(s.cfg.invert));
            l.add(new Ui.Item("file-plus", "Add pages…", () -> new AddPages(s).open()));
            l.add(new Ui.Item("history", "Version history…", () -> s.close("versions")));
            l.add(new Ui.Item("notebook-text", "Make a handout", () -> handout(at)));
            EdConfig.Page p = s.cfg.pages.get(i);
            l.add(new Ui.Item("copy", "Copy page", () -> s.cmd("pages-copy", "pageIds", new JSONArray().put(p.id))));
            int clip = s.cfg.pageClip;
            l.add(new Ui.Item("clipboard-paste", clip > 1 ? "Paste " + clip + " pages after this one" : "Paste page after this one", () -> s.cmd("pages-paste")).off(clip == 0));
            l.add(new Ui.Item("files", "Duplicate page", () -> s.cmd("page-duplicate")));
            l.add(new Ui.Item("rotate-cw", "Rotate page", () -> s.cmd("page-rotate")));
            l.add(new Ui.Item("flag", p.flagged ? "Unflag page" : "Flag page", () -> s.cmd("page-flag")));
            l.add(new Ui.Item("history", "Review this page later", () -> s.cmd("review-page")));
            l.add(new Ui.Item("highlighter", "Flashcards from highlights", () -> s.cmd("cards-from-highlights")));
            l.add(new Ui.Item("arrow-up", "Move page up", () -> s.cmd("page-move", "to", i - 1)).off(i <= 0));
            l.add(new Ui.Item("arrow-down", "Move page down", () -> s.cmd("page-move", "to", i + 1)).off(i >= n - 1));
            l.add(new Ui.Item("trash-2", "Delete page", () -> {
                int on = s.model.on(p.owner).size();
                ui.confirm("Remove page " + (i + 1) + "?", (on > 0 ? "Its " + on + " item" + (on == 1 ? "" : "s") + " will be deleted. " : "") + "The original PDF file is not changed.", "Remove page", true, () -> s.cmd("page-delete", "pageId", p.id));
            }).danger().off(n < 2));
        }
        l.add(Ui.LINE);
        l.add(new Ui.Item("maximize", s.full ? "Leave full screen" : "Full screen", () -> s.setFull(!s.full)));
        l.add(new Ui.Item("mic", "Recordings…", s.recordings::open));
        l.add(new Ui.Item("bandage", "Cover all tapes", () -> s.tapes(false)));
        l.add(new Ui.Item("eye", "Peek at all tapes", () -> s.tapes(true)));
        l.add(new Ui.Item("pencil", "Rename…", s::rename));
        l.add(new Ui.Item("sliders-horizontal", "Toolbar settings…", () -> new BarSettings(s, s.bar).open(at)));
        if (!board) l.add(new Ui.Item("app-window", "Open in the classic editor", () -> s.close("classic")));
        l.add(new Ui.Item("keyboard", "Shortcuts and gestures", this::help));
        if (!board) l.add(new Ui.Item("circle-help", Walk.ui(s.getContext(), "showMeHow"), () -> Walk.menu(s, at)));
        ui.menu(at, board ? s.cfg.title : "Page " + (i + 1), l, 296);
    }

    static final String[][] DESK_LIGHT = {{"#f6f6f6", "Light grey"}, {"#ffffff", "White"}, {"#f3efe6", "Warm paper"}, {"#dbdbdb", "Grey"}, {"#121217", "Dark"}};
    static final String[][] DESK_DARK = {{"#121217", "Dark"}, {"#000000", "Black"}, {"#2a2a2e", "Charcoal"}, {"#3a3a40", "Slate"}, {"#f6f6f6", "Light grey"}};

    /** the colour around the pages: one for the light theme, one for the dark */
    void around(View at) {
        List<Ui.Item> l = new ArrayList<>();
        l.add(new Ui.Item("sun", "Light theme", () -> desk(at, false)));
        l.add(new Ui.Item("moon", "Dark theme", () -> desk(at, true)));
        ui.menu(at, "Around the pages", l, 250);
    }
    private void desk(View at, boolean dark) {
        String now = s.prefs.getString(dark ? "desk-dark" : "desk-light", dark ? "#121217" : "#f6f6f6");
        List<Ui.Item> l = new ArrayList<>();
        for (String[] c : dark ? DESK_DARK : DESK_LIGHT) l.add(new Ui.Item("square", c[1], () -> s.setDesk(c[0], dark)).color(NotebookView.parseColor(c[0], 1)).on(c[0].equalsIgnoreCase(now)));
        l.add(new Ui.Item("palette", "Custom colour…", () -> new ColorPanel(s, "ink").open(at, now, -1, hex -> s.setDesk(hex, dark))));
        ui.menu(at, dark ? "Around the pages · dark theme" : "Around the pages · light theme", l, 270);
    }

    /** the slides made smaller, with ruled lines for notes: a new notebook */
    void handout(View at) {
        List<Ui.Item> l = new ArrayList<>();
        String[] t = {"1 slide, lines below", "2 slides, lines beside", "3 slides, lines beside"};
        for (int i = 0; i < 3; i++) { int per = i + 1; l.add(new Ui.Item("notebook-text", t[i], () -> { s.model.flush(); s.cmd("handout", "per", per); })); }
        ui.menu(at, "On each handout page", l, 280);
    }

    void view(View at) {
        List<Ui.Item> l = new ArrayList<>();
        l.add(new Ui.Item("zoom-in", "Zoom in", () -> s.pages.zoomBy(1.25f)));
        l.add(new Ui.Item("zoom-out", "Zoom out", () -> s.pages.zoomBy(0.8f)));
        l.add(new Ui.Item("move-horizontal", "Fit the width", s.pages::fitWidth));
        l.add(new Ui.Item("scan", "Whole page", s.pages::fitPage));
        if (!s.cfg.board) l.add(new Ui.Item("hash", "Go to page…", s::goToPage));
        ui.menu(at, "View  " + Math.round(s.pages.zoom() * 100) + "%", l, 240);
    }

    void invert() {
        s.cfg.invert = !s.cfg.invert;
        s.cmd("invert", "on", s.cfg.invert);
        for (EdObj o : s.model.objs.values()) o.drawn = null;
        s.pages.all();
        if (s.pagesPanel != null) s.pagesPanel.reload();
    }

    /** covers everything in the colours you choose, word by word; tap a cover to look */
    void hide(View at) {
        Map<String, Integer> n = new LinkedHashMap<>();
        for (EdConfig.Page p : s.cfg.pages) for (EdObj o : s.model.on(p.owner)) if (!"highlighter".equals(o.tool)) { String h = NotebookView.hue(o); if (h.length() == 7) n.merge(h, 1, Integer::sum); }
        if (n.isEmpty()) { ui.toast("Write something in colour first"); return; }
        List<String> cs = new ArrayList<>(n.keySet());
        cs.sort((a, b) -> n.get(b) - n.get(a));
        LinearLayout c = ui.col();
        c.addView(ui.head("Hide these colours"));
        Ui.Flow f = ui.flow(4);
        Set<String> pick = new LinkedHashSet<>();
        for (String h : cs.subList(0, Math.min(24, cs.size()))) {
            FrameLayout b = new FrameLayout(s.getContext());
            b.addView(ui.dot(h, 28, false, "", null), new FrameLayout.LayoutParams(ui.px(42), ui.px(42)));
            b.setContentDescription("Hide " + h);
            b.setOnClickListener(v -> { if (!pick.remove(h)) pick.add(h); b.setBackground(pick.contains(h) ? ui.round(ui.wash(0.3), 14, false) : null); s.pages.quiz.clear(); s.pages.quiz.addAll(pick); s.pages.quizOpen.clear(); s.pages.all(); });
            f.put(b, ui.px(44), ui.px(44));
        }
        c.addView(f);
        c.addView(ui.hint("Tap a cover on the page to look, tap again to cover it. Nothing in the notebook changes."));
        ui.pop(c, at, 310);
    }

    // MARK: layers

    void layers(View at) {
        LinearLayout c = ui.col();
        c.setPadding(ui.px(16), 0, ui.px(16), ui.px(18));
        LinearLayout list = ui.col();
        Runnable[] fill = new Runnable[1];
        fill[0] = () -> {
            list.removeAllViews();
            int n = s.cfg.layers.length();
            // top first
            BarSettings.Reorder r = new BarSettings.Reorder(ui, (from, to) -> { List<JSONObject> l = all(); java.util.Collections.reverse(l); l.add(to, l.remove(from)); java.util.Collections.reverse(l); store(l); fill[0].run(); });
            for (int i = n - 1; i >= 0; i--) r.row(row(s.cfg.layers.optJSONObject(i), fill[0]));
            list.addView(r.view);
            list.addView(row(null, fill[0]));
        };
        fill[0].run();
        c.addView(list);
        c.addView(ui.button("New layer", false, () -> {
            try { JSONObject o = new JSONObject().put("id", EdObj.newId()).put("name", "Layer " + (s.cfg.layers.length() + 2)); List<JSONObject> l = all(); l.add(o); s.model.currentLayer = o.optString("id"); store(l); } catch (Exception ignored) {}
            fill[0].run();
        }), ui.m(Ui.full(), 0, 12, 0, 6));
        c.addView(ui.hint("New writing goes on the ticked layer. Hidden layers aren't shown or exported."));
        ui.sheet("Layers", ui.scroll(c), 420, 0);
    }
    private List<JSONObject> all() { List<JSONObject> l = new ArrayList<>(); for (int i = 0; i < s.cfg.layers.length(); i++) l.add(s.cfg.layers.optJSONObject(i)); return l; }
    private void store(List<JSONObject> l) {
        s.cfg.layers = new JSONArray(l);
        s.model.applyLayers(s.cfg.layers);
        s.pages.clearSelection();
        s.cmd("layers", "layers", s.cfg.layers);
    }
    private LinearLayout row(JSONObject o, Runnable again) {
        String id = o == null ? "" : o.optString("id"), name = o == null ? "Layer 1" : o.optString("name", "Layer");
        boolean hid = s.model.hidden.contains(id), lock = s.model.lockedLayers.contains(id), on = s.model.currentLayer.equals(id);
        LinearLayout r = ui.row();
        r.setMinimumHeight(ui.px(50));
        View k = new View(s.getContext());
        if (on) k.setBackground(new Icon("check", ui.px(18), ui.accent));
        r.addView(k, ui.m(ui.size(18, 18), 4, 0, 12, 0));
        android.widget.TextView t = ui.text(name, 16, hid ? ui.soft : ui.ink);
        t.setGravity(android.view.Gravity.CENTER_VERTICAL);
        t.setMinHeight(ui.px(48));
        t.setContentDescription("Write on " + name);
        t.setOnClickListener(v -> { s.model.currentLayer = id; again.run(); });
        r.addView(t, ui.grow(-2));
        java.util.function.Consumer<String> flip = key -> {
            if (o == null) { Set<String> set = key.equals("hidden") ? s.model.hidden : s.model.lockedLayers; if (!set.remove("")) set.add(""); store(all()); }
            else { try { o.put(key, !o.optBoolean(key)); } catch (Exception ignored) {} store(all()); }
            again.run();
        };
        r.addView(ui.icon(lock ? "lock" : "lock-open", (lock ? "Unlock " : "Lock ") + name, 18, lock ? ui.accent : ui.ink, () -> flip.accept("locked")), ui.size(40, 44));
        r.addView(ui.icon(hid ? "eye-off" : "eye", (hid ? "Show " : "Hide ") + name, 18, hid ? ui.soft : ui.ink, () -> flip.accept("hidden")), ui.size(40, 44));
        if (o != null) {
            FrameLayout m = ui.icon("ellipsis", "More for " + name, 18, ui.ink, null);
            m.setOnClickListener(v -> {
                List<Ui.Item> l = new ArrayList<>();
                l.add(new Ui.Item("pencil", "Rename…", () -> ui.ask("Rename layer", null, "Name", name, "Save", n -> { if (n.trim().isEmpty()) return; ToolOptions.put(o, "name", n.trim()); store(all()); again.run(); })));
                l.add(new Ui.Item("trash-2", "Delete (keep its writing)", () -> {
                    Map<String, EdObj> ch = new LinkedHashMap<>();
                    for (EdObj x : s.model.objs.values()) if (x.layer().equals(id)) ch.put(x.id, x.with(d -> d.remove("layer")));
                    if (s.model.currentLayer.equals(id)) s.model.currentLayer = "";
                    List<JSONObject> ls = all();
                    ls.removeIf(q -> q.optString("id").equals(id));
                    s.model.commit(ch);
                    store(ls);
                    again.run();
                }).danger());
                ui.menu(m, null, l, 250);
            });
            r.addView(m, ui.size(40, 44));
        } else r.addView(new View(s.getContext()), ui.size(80, 44));
        return r;
    }

    private void help() {
        LinearLayout c = ui.col();
        c.setPadding(ui.px(20), 0, ui.px(20), ui.px(20));
        String[][] a = {{"Gestures", ""}, {"Two fingers tap", "Undo"}, {"Three fingers tap", "Redo"}, {"Hold the page", "Paste, type, comment"}, {"Hold an item", "Its menu"}, {"Double tap", "Zoom in, or type in a text box"}, {"Hold still after a line", "A clean shape"}, {"Scribble over ink", "Erase it"}, {"S Pen button", "Erase while it's held"},
            {"Keyboard", ""}, {"Ctrl Z / Ctrl Shift Z", "Undo / redo"}, {"Ctrl C X V D A", "Copy, cut, paste, duplicate, all"}, {"Ctrl G / Ctrl Shift G", "Group / ungroup"}, {"Ctrl ] / Ctrl [", "Bring to front / send to back"}, {"Delete, Esc, arrows", "Remove, let go, nudge (Shift: 10)"}, {"Ctrl F, Ctrl G, Ctrl P", "Search, go to page (nothing chosen), export"}, {"P N R B I", "Fountain, ballpoint, brush, pencil, highlighter"}, {"E L V T S K H C", "Eraser, lasso, text, shapes, laser, pan, connector"}, {"Ctrl + − 0, Shift 1", "Zoom in, out, fit width, fit page"}, {"Ctrl B I U", "Bold, italic, underline while typing"}};
        for (String[] k : a) {
            if (k[1].isEmpty()) { c.addView(ui.head(k[0])); continue; }
            LinearLayout r = ui.row();
            r.setMinimumHeight(ui.px(36));
            r.addView(ui.text(k[0], 14.5, ui.ink), ui.grow(-2));
            android.widget.TextView v = ui.text(k[1], 14.5, ui.soft);
            v.setGravity(android.view.Gravity.END);
            r.addView(v, ui.grow(-2));
            c.addView(r);
        }
        ui.sheet("Shortcuts and gestures", ui.scroll(c), 480, 0);
    }
}
