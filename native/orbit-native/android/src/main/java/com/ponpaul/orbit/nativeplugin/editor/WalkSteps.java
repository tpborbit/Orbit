package com.ponpaul.orbit.nativeplugin.editor;

import android.graphics.RectF;
import android.view.View;
import android.view.ViewGroup;
import android.widget.TextView;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashSet;
import java.util.List;
import java.util.Objects;
import java.util.Set;
import java.util.function.BooleanSupplier;
import java.util.function.Function;
import java.util.function.Supplier;

/** where each step inside a notebook points and what it waits for (ShellWalkNoteSteps.swift, ShellWalkToolSteps.swift
 *  and the writing tour of ShellWalkSteps.swift) */
final class WalkSteps {
    private final EditorScreen s;
    private final Walk w;
    private final List<Walk.Step> out = new ArrayList<>();

    private WalkSteps(EditorScreen s, Walk w) { this.s = s; this.w = w; }

    static List<Walk.Step> of(EditorScreen s, String tour, Walk w) {
        WalkSteps x = new WalkSteps(s, w);
        switch (tour) {
            case "main": x.main(); break;
            case "editor": x.writing(); break;
            case "pens": x.pens(); break;
            case "tools": x.tools(); break;
            case "tape": x.tape(); break;
            case "handwrite": x.handwrite(); break;
            case "notefocus": x.noteFocus(); break;
            case "calculator": x.calculator(); break;
            default: break;
        }
        return x.out;
    }

    // MARK: shared

    private Walk.Step step(String id) { Walk.Step st = new Walk.Step(id); out.add(st); return st; }
    private Walk.Step bye(String id) { Walk.Step st = step(id); st.plain = true; return st; }
    /** a first card to read */
    private void intro(String id) {
        Walk.Step st = bye(id);
        st.nextWord = Walk.ui(s.getContext(), "start");
        st.before = () -> { closeOver(); s.pages.clearSelection(); };
    }
    private void closeOver() { s.typing.finish(); s.ui.closeAll(); }
    private boolean over() { return !s.ui.open.isEmpty(); }
    /** the panel or menu on top */
    private View card() { return over() ? s.ui.open.get(s.ui.open.size() - 1).card : null; }
    private Supplier<RectF> cardRect() { return () -> w.rect(card()); }
    private boolean panel(String label) { return over() && w.view(label) != null; }
    private boolean tool(String t) { return t.equals(s.pages.tool); }
    private boolean pen() { return ToolBar.isPen(s.pages.tool); }
    private void holdPen() { closeOver(); s.pages.clearSelection(); s.setTool(s.cfg.penType); }
    private void soon(String key) { s.postDelayed(() -> w.bring(w.view(key)), 250); }
    private View button(String k) { View v = w.view("tool:" + k); return v != null ? v : s.bar; }

    /** done when this value isn't what it was as the step began */
    private static BooleanSupplier changes(Supplier<Object> value) {
        Object[] was = {null};
        return () -> {
            Object now = value.get();
            if (now == null) return false;
            if (was[0] == null) was[0] = now;
            return !Objects.equals(was[0], now);
        };
    }

    /** tap a tool to take it in hand */
    private void pick(String id, String key, BooleanSupplier on, Runnable to) {
        Walk.Step st = step(id);
        st.find = w.at("tool:" + key);
        st.done = on;
        st.act = to;
        st.before = () -> { closeOver(); w.bring(w.view("tool:" + key)); };
        st.skip = on;
    }
    /** something to read, about a button */
    private Walk.Step read(String id, String... keys) {
        Walk.Step st = step(id);
        st.find = w.at(keys);
        st.before = () -> { closeOver(); w.bring(w.view(keys[0])); };
        return st;
    }
    /** something to look at, or try, in a panel that is open */
    private Walk.Step look(String id, String... keys) {
        Walk.Step st = step(id);
        st.find = keys.length == 1 ? w.at(keys[0]) : w.all(keys);
        st.before = () -> s.postDelayed(() -> w.bring(w.view(keys[0])), 250);
        st.skip = () -> !over();
        return st;
    }
    /** about the panel that just opened */
    private Walk.Step about(String id) {
        Walk.Step st = step(id);
        st.find = cardRect();
        st.skip = () -> !over();
        return st;
    }
    /** tap a tool's button (again) to open its panel */
    private Walk.Step panelStep(String id, String key, Runnable hold, BooleanSupplier shown, Runnable act) {
        Walk.Step st = step(id);
        st.find = w.at(key);
        st.before = () -> { closeOver(); s.pages.clearSelection(); hold.run(); soon(key); };
        st.done = shown;
        st.act = act;
        return st;
    }
    /** the writing part of the page, with room left for the card */
    private RectF paper() {
        if (over() || s.getWidth() == 0) return null;
        float top = s.topBarBottom() + (s.bar.side.equals("top") && !s.bar.mini && !s.full ? s.bar.size() : 0) + s.ui.px(10);
        float x = s.ui.px(14) + (s.bar.side.equals("left") && !s.bar.mini ? s.bar.size() : 0);
        float right = s.getWidth() - s.ui.px(14) - (s.bar.side.equals("right") && !s.bar.mini ? s.bar.size() : 0);
        return new RectF(x, top, right, top + Math.max(s.ui.px(140), s.getHeight() - s.keyboardOrNav() - top - s.ui.px(270)));
    }
    /** Tap a button that opens a menu, then a line in it: the light goes off as soon as the menu opens */
    private Walk.Step menuStep(String id, String key) {
        Walk.Step st = step(id);
        st.find = () -> over() ? null : w.rect(w.view(key));
        st.patient = true;
        st.before = this::closeOver;
        return st;
    }

    // MARK: the main tour (the part inside the new notebook)

    private void main() {
        int[] mark = {-1};
        Walk.Step a = step("write");
        a.find = this::paper;
        a.before = () -> { mark[0] = s.model.undoCount(); s.setTool(s.cfg.penType); };
        a.done = () -> s.model.undoCount() > mark[0];
        a.patient = true;
        Walk.Step u = step("undo");
        u.find = this::paper;
        u.skip = () -> !s.model.canUndo();
        u.done = s.model::canRedo;
        Walk.Step b = step("back");
        b.find = w.at("Back");
        b.done = () -> false;
        b.act = () -> s.close("back");
    }

    // MARK: writing

    private void writing() {
        boolean[] ready = {false};
        Walk.Step a = step("ed-pen");
        a.find = w.at("tool:pen");
        a.before = () -> { closeOver(); s.pages.clearSelection(); s.setTool(s.cfg.penType); ready[0] = true; };
        a.done = () -> ready[0] && over();
        a.act = () -> new ToolPanels(s).pen(button("pen"), s.cfg.penType);
        a.patient = true;
        about("ed-types");
        Walk.Step c = step("ed-colour");
        c.find = () -> over() ? null : w.shown(s.bar.opts);
        c.before = this::holdPen;
        pick("ed-high", "highlighter", () -> tool("highlighter"), () -> s.setTool("highlighter"));
        pick("ed-erase", "eraser", () -> tool("eraser"), () -> s.setTool("eraser"));
        pick("ed-select", "select", () -> tool("lasso"), () -> s.setTool("lasso"));
        pick("ed-text", "text", () -> tool("text"), () -> s.setTool("text"));
        pick("ed-shape", "shape", () -> tool("shape"), () -> s.setTool("shape"));
        read("ed-tape", "tool:tape");
        read("ed-insert", "tool:insert");
        Walk.Step p = step("ed-pages");
        p.find = w.at("Pages");
        p.skip = () -> s.pagesPanel != null || s.cfg.board;
        p.done = () -> s.pagesPanel != null;
        p.act = () -> { if (s.pagesPanel == null) s.togglePages(); };
        Walk.Step l = step("ed-list");
        l.find = () -> s.pagesPanel == null ? null : w.rect(s.pagesPanel.view());
        l.skip = () -> s.pagesPanel == null;
        Walk.Step f = read("ed-search", "Search");
        f.before = () -> { closeOver(); if (s.pagesPanel != null) s.pagesPanel.close(); };
        // (a phone: Search is in ⋯)
        f.skip = s.ui::phone;
        read("ed-more", "More").before = () -> { closeOver(); if (s.pagesPanel != null && !s.pagesPanel.docked()) s.pagesPanel.close(); };
        read("ed-move", "Move the toolbar*");
        read("ed-calc", "More");
        Walk.Step z = bye("ed-bye");
        z.before = this::holdPen;
    }

    // MARK: every pen setting

    private void pens() {
        intro("pn-hello");
        Walk.Step o = panelStep("pn-open", "tool:pen", () -> s.setTool(s.cfg.penType), () -> panel("Stabilization"), () -> new ToolPanels(s).pen(button("pen"), s.cfg.penType));
        o.patient = true;
        look("pn-types", "Fountain pen", "Ballpoint pen", "Brush pen");
        look("pn-scratch", "Scratch to erase");
        Walk.Step t = look("pn-stab", "Stabilization");
        t.done = changes(() -> s.cfg.options.optDouble("stabilization", 0));
        look("pn-fav", "Save this pen as a favourite", "Favourite pen 1", "Favourite pen 5", "text:Favourites");
        Walk.Step c = step("pn-colour");
        c.find = () -> over() ? null : w.shown(s.bar.opts);
        c.before = this::holdPen;
        c.done = changes(this::inkColour);
        c.patient = true;
        Walk.Step e = step("pn-edit");
        e.find = () -> over() ? null : w.shown(w.view("Colour " + inkColour()));
        e.before = () -> { holdPen(); s.postDelayed(() -> w.bring(w.view("Colour " + inkColour())), 250); };
        e.done = () -> panel("Palettes");
        e.act = () -> { View v = w.view("Colour " + inkColour()); if (v != null) v.performClick(); };
        look("pn-tabs", "Colours", "Custom", "Palettes");
        Walk.Step sets = look("pn-palettes", "New palette");
        sets.before = () -> {
            View tab = w.view("Palettes");
            if (tab != null) tab.performClick();
            s.postDelayed(() -> w.bring(w.view("New palette")), 350);
        };
        read("pn-plus", "Add colour").before = () -> { holdPen(); soon("Add colour"); };
        Walk.Step z = step("pn-size");
        z.find = () -> over() ? null : w.shown(sizeDot());
        z.before = () -> { holdPen(); s.postDelayed(() -> w.bring(sizeDot()), 250); };
        z.done = this::over;
        z.act = () -> { View v = sizeDot(); if (v != null) v.performClick(); };
        Walk.Step d = about("pn-thick");
        d.done = changes(() -> over() && inkOpt() != null ? inkOpt().size : null);
        Walk.Step end = bye("pn-bye");
        end.before = this::holdPen;
    }
    private EdConfig.InkOpt inkOpt() { return s.cfg.ink.get(s.cfg.penType); }
    private String inkColour() { return inkOpt() == null ? "" : inkOpt().color; }
    /** the lit size dot on the bar */
    private View sizeDot() {
        for (int i = 1; i <= 3; i++) {
            String key = "Size " + i + "*";
            View v = w.view(key);
            if (v != null && String.valueOf(v.getContentDescription()).contains("tap to change")) return v;
        }
        return null;
    }

    // MARK: the other tools

    private void tools() {
        intro("ts-hello");
        Walk.Step line = step("ts-high");
        line.find = w.at("Straight highlights");
        line.before = () -> { closeOver(); s.pages.clearSelection(); s.setTool("highlighter"); soon("Straight highlights"); };
        line.done = changes(() -> s.cfg.highlighterStraight);
        ToolPanels t = new ToolPanels(s);
        panelStep("ts-erase", "tool:eraser", () -> s.setTool("eraser"), this::over, () -> t.eraser(button("eraser")));
        about("ts-erase-how");
        panelStep("ts-shape", "tool:shape", () -> s.setTool("shape"), this::over, () -> t.shape(button("shape")));
        about("ts-shape-how");
        panelStep("ts-under", "Underline style", () -> s.setTool("underline"), this::over, () -> t.underline(w.view("Underline style")));
        about("ts-under-how");
        panelStep("ts-laser", "tool:laser", () -> s.setTool("laser"), this::over, () -> t.laser(button("laser")));
        about("ts-laser-how");
        panelStep("ts-text", "tool:text", () -> s.setTool("text"), this::over, () -> t.text(button("text")));
        about("ts-text-how");
        panelStep("ts-bar", "Toolbar settings", () -> s.setTool(s.cfg.penType), () -> panel("Minimise toolbar"), this::openBarSettings);
        about("ts-bar-how");
        Walk.Step end = bye("ts-bye");
        end.before = this::holdPen;
    }
    private void openBarSettings() { new BarSettings(s, s.bar).open(w.view("Toolbar settings")); }

    // MARK: a tape of your own

    private static final Set<String> TAPE_HEADS = new HashSet<>(Arrays.asList("Parts", "Pattern", "Base colour", "Pattern colour", "Top edge", "Bottom edge", "Ends", "Stickers", "Width", "Opacity"));
    private static boolean heads(View v, String text) {
        if (v instanceof TextView) return text == null ? TAPE_HEADS.contains(((TextView) v).getText().toString()) : text.contentEquals(((TextView) v).getText());
        if (v instanceof ViewGroup) { ViewGroup g = (ViewGroup) v; for (int i = 0; i < g.getChildCount(); i++) if (heads(g.getChildAt(i), text)) return true; }
        return false;
    }
    /** a part of the tape panel: its heading and what is under it, up to the next heading */
    private List<View> part(String heading) {
        List<View> l = new ArrayList<>();
        View t = w.view("text:" + heading);
        if (t == null) return l;
        while (t.getParent() instanceof ViewGroup && !(t.getParent() instanceof android.widget.LinearLayout && ((ViewGroup) t.getParent()).getChildCount() > 5)) t = (View) t.getParent();
        if (!(t.getParent() instanceof ViewGroup)) return l;
        ViewGroup g = (ViewGroup) t.getParent();
        l.add(t);
        for (int i = g.indexOfChild(t) + 1; i < g.getChildCount(); i++) {
            View v = g.getChildAt(i);
            // (the button that keeps the tape isn't part of the last heading)
            if (heads(v, null) || v instanceof TextView && "Save to My tapes".contentEquals(((TextView) v).getText())) break;
            l.add(v);
        }
        return l;
    }
    private Walk.Step tapePart(String id, Function<Washi, Object> value, String... headings) {
        Walk.Step st = step(id);
        st.find = () -> {
            RectF u = null;
            for (String h : headings) for (View v : part(h)) {
                RectF r = w.rect(v);
                if (r == null) continue;
                if (u == null) u = r; else u.union(r);
            }
            if (u == null && !part(headings[0]).isEmpty()) w.bring(part(headings[0]).get(0));
            return u;
        };
        st.before = () -> s.postDelayed(() -> { List<View> p = part(headings[0]); if (!p.isEmpty()) w.bring(p.get(0)); }, 250);
        st.skip = () -> !over();
        if (value != null) st.done = changes(() -> value.apply(s.pages.washiStyle()));
        return st;
    }
    private int tapeCount() {
        int n = 0;
        for (EdConfig.Page p : s.cfg.pages) for (EdObj o : s.model.on(p.owner)) if (NotebookView.isTape(o)) n++;
        return n;
    }

    private void tape() {
        intro("tp-hello");
        Walk.Step t = step("tp-tool");
        t.find = w.at("tool:tape");
        t.before = () -> { holdPen(); soon("tool:tape"); };
        t.done = () -> tool("tape");
        t.act = () -> s.setTool("tape");
        t.patient = true;
        panelStep("tp-open", "Customise washi", () -> s.setTool("tape"), () -> panel("text:Pattern"), () -> new ToolPanels(s).tape(w.view("Customise washi") != null ? w.view("Customise washi") : s.bar));
        tapePart("tp-pattern", st -> st.json().toString(), "Pattern");
        tapePart("tp-colour", null, "Base colour", "Pattern colour");
        tapePart("tp-edge", null, "Top edge", "Bottom edge", "Ends");
        tapePart("tp-width", null, "Width", "Opacity");
        tapePart("tp-parts", null, "Parts");
        Walk.Step save = step("tp-save");
        save.find = () -> { View v = w.view("text:Save to My tapes"); return v == null ? null : w.shown(v); };
        save.before = () -> s.postDelayed(() -> w.bring(w.view("text:Save to My tapes")), 250);
        save.skip = () -> !over();
        save.done = changes(() -> new Tape(s).mine().size());
        Walk.Step mine = read("tp-mine", "My tapes");
        mine.before = () -> { closeOver(); s.setTool("tape"); soon("My tapes"); };
        int[] count = {0};
        Walk.Step lay = step("tp-lay");
        lay.find = this::paper;
        lay.before = () -> { closeOver(); s.setTool("tape"); count[0] = tapeCount(); };
        lay.done = () -> tapeCount() > count[0];
        lay.act = () -> s.pages.addWashi(s.page(), 90, 150, 330, 150);
        lay.patient = true;
        Walk.Step end = bye("tp-bye");
        end.before = () -> { closeOver(); s.pages.clearSelection(); };
    }

    // MARK: text to handwriting

    /** typed boxes with words in them, on any page */
    private List<EdObj> typedBoxes() {
        List<EdObj> l = new ArrayList<>();
        for (EdConfig.Page p : s.cfg.pages) for (EdObj o : s.model.on(p.owner))
            if ("text".equals(o.type) && "text".equals(o.data().optString("variant", "text")) && !o.data().optString("text").trim().isEmpty()) l.add(o);
        return l;
    }

    private EdConfig.Page pageOf(EdObj o) {
        for (EdConfig.Page p : s.cfg.pages) if (p.owner.equals(o.owner)) return p;
        return s.page();
    }

    private void handwrite() {
        Set<String> were = new HashSet<>();
        String[] box = {null};
        boolean[] asked = {false};
        // the words typed in this tour
        Supplier<EdObj> mine = () -> {
            if (box[0] != null && s.model.objs.containsKey(box[0])) return s.model.objs.get(box[0]);
            if (!asked[0]) return null;
            for (EdObj o : typedBoxes()) if (!were.contains(o.id)) { box[0] = o.id; return o; }
            return null;
        };
        Runnable remember = () -> { if (!asked[0]) { asked[0] = true; for (EdObj o : typedBoxes()) were.add(o.id); } };

        intro("hw-hello");
        Walk.Step t = step("hw-text");
        t.find = w.at("tool:text");
        t.before = () -> { closeOver(); soon("tool:text"); };
        t.done = () -> tool("text");
        t.act = () -> s.setTool("text");
        t.patient = true;

        Walk.Step type = step("hw-type");
        type.find = () -> {
            RectF r = paper();
            if (r != null) r.bottom = Math.min(r.bottom, r.top + s.ui.px(200));
            return r;
        };
        type.before = () -> { closeOver(); s.pages.clearSelection(); s.setTool("text"); remember.run(); };
        type.done = () -> !s.typing.on() && mine.get() != null;
        type.act = () -> {
            if (s.typing.on()) s.typing.finish();
            if (mine.get() == null) { s.typing.insert(Walk.ui(s.getContext(), "sample")); s.typing.finish(); }
        };
        type.patient = true;

        Walk.Step sel = step("hw-select");
        sel.find = () -> {
            EdObj o = mine.get();
            if (o == null || over()) return null;
            float[] a = s.pages.toScreen(pageOf(o), o.x, o.y), b = s.pages.toScreen(pageOf(o), o.x + o.w, o.y + o.h);
            return new RectF(a[0], a[1], b[0], b[1]);
        };
        sel.before = () -> { closeOver(); s.setTool("text"); };
        sel.skip = () -> !w.hands || mine.get() == null;
        sel.done = () -> mine.get() != null && s.pages.sel.contains(mine.get().id);
        sel.act = () -> { EdObj o = mine.get(); if (o != null) s.pages.select(pageOf(o), java.util.Collections.singletonList(o.id)); };
        sel.patient = true;

        Walk.Step turn = step("hw-turn");
        turn.find = () -> over() ? null : w.rect(w.view("More for the selection"));
        turn.patient = true;
        turn.skip = () -> !w.hands || mine.get() == null;
        turn.done = () -> box[0] != null && !s.model.objs.containsKey(box[0]);
        turn.act = () -> {
            EdObj o = mine.get();
            if (o != null) { EdConfig.Page p = pageOf(o); s.pages.clearSelection(); s.selection.toHandwriting(java.util.Collections.singletonList(o), p); }
        };

        Walk.Step later = bye("hw-later");
        later.before = this::closeOver;
        later.skip = () -> w.hands;
        Walk.Step end = bye("hw-bye");
        end.before = () -> { closeOver(); s.pages.clearSelection(); };
    }

    // MARK: staying focused

    private String focusStatus() { return s.focus == null ? "idle" : s.focus.optString("status", "idle"); }

    private void noteFocus() {
        intro("fc-hello");
        Walk.Step set = step("fc-tools");
        set.find = w.at("Toolbar settings");
        set.before = () -> { closeOver(); soon("Toolbar settings"); };
        set.skip = () -> s.bar.mini;
        set.done = () -> panel("Minimise toolbar");
        set.act = this::openBarSettings;
        set.patient = true;
        Walk.Step hide = step("fc-min");
        hide.find = () -> w.shown(w.view("Minimise toolbar"));
        hide.skip = () -> s.bar.mini || !over();
        hide.done = () -> s.bar.mini;
        hide.act = () -> { closeOver(); s.bar.shrink(true); };
        Walk.Step round = step("fc-round");
        round.find = () -> over() ? null : w.rect(w.view("Show the toolbar"));
        round.before = this::closeOver;
        round.skip = () -> !s.bar.mini;
        round.done = () -> !s.bar.mini;
        round.act = () -> s.bar.shrink(false);
        round.patient = true;
        Walk.Step present = menuStep("fc-present", "More");
        present.done = () -> Present.on(s);
        present.act = () -> Present.open(s);
        Walk.Step leave = step("fc-present-end");
        leave.find = w.at("Stop presenting");
        leave.skip = () -> !Present.on(s);
        leave.done = () -> !Present.on(s);
        leave.act = () -> Present.close(s);
        leave.patient = true;
        Walk.Step timer = menuStep("fc-timer", "More");
        timer.done = () -> FocusPanel.on(s);
        timer.act = () -> new FocusPanel(s).open(w.view("More"));
        Walk.Step start = step("fc-start");
        start.find = () -> { View v = w.view("text:Start"); return v == null ? null : w.shown(v); };
        start.skip = () -> !FocusPanel.on(s) || !"idle".equals(focusStatus());
        start.done = () -> !"idle".equals(focusStatus());
        // (Next never starts a timer for you)
        Walk.Step close = about("fc-close");
        close.skip = () -> !FocusPanel.on(s);
        close.done = () -> !FocusPanel.on(s);
        close.act = this::closeOver;
        Walk.Step pill = read("fc-pill", "Focus timer");
        pill.skip = () -> "idle".equals(focusStatus());
        Walk.Step insert = read("fc-card", "tool:insert");
        insert.before = () -> { closeOver(); soon("tool:insert"); };
        Walk.Step end = bye("fc-bye");
        end.before = this::closeOver;
    }

    // MARK: the calculator

    private Calculator calc() { Calculator c = Calculator.current(); return c != null && c.shownOn(s) ? c : null; }

    private void calculator() {
        intro("cc-hello");
        Walk.Step open = menuStep("cc-open", "More");
        open.skip = () -> calc() != null;
        open.done = () -> calc() != null;
        open.act = () -> { if (calc() == null) new Calculator(s).open(); };
        Walk.Step sum = step("cc-sum");
        sum.find = () -> calc() == null || calc().isMinimized() || over() ? null : w.rect(calc().box());
        sum.before = () -> { if (calc() != null) calc().walkReady(); };
        sum.skip = () -> calc() == null;
        sum.done = () -> calc() != null && calc().evaluated();
        sum.act = () -> { if (calc() != null) calc().walkAnswer(); };
        Walk.Step shift = step("cc-shift");
        shift.find = w.at("SHIFT");
        shift.before = () -> { if (calc() != null) calc().walkPlain(); };
        shift.skip = () -> calc() == null;
        shift.done = () -> calc() != null && calc().shifted();
        shift.act = () -> { View v = w.view("SHIFT"); if (v != null) v.performClick(); };
        Walk.Step menu = step("cc-menu");
        menu.find = w.at("MENU");
        menu.before = () -> { if (calc() != null) calc().walkPlain(); };
        menu.skip = () -> calc() == null;
        menu.done = () -> calc() != null && calc().menuView() != null;
        menu.act = () -> { if (calc() != null) calc().showMenu(true); };
        Walk.Step modes = step("cc-modes");
        modes.find = () -> calc() == null || calc().menuView() == null ? null : w.rect(calc().menuView());
        modes.skip = () -> calc() == null || calc().menuView() == null;
        modes.done = () -> calc() == null || calc().menuView() == null;
        modes.act = () -> { if (calc() != null) calc().showMenu(false); };
        int[] from = {0, 0};
        Walk.Step move = step("cc-move");
        move.find = () -> {
            if (calc() == null || calc().isMinimized() || over()) return null;
            RectF r = w.rect(calc().box());
            if (r != null) { r.bottom = r.top + s.ui.px(44); r.right = r.left + Math.max(s.ui.px(80), r.width() - s.ui.px(132)); }
            return r;
        };
        move.before = () -> { if (calc() != null) { calc().showMenu(false); from[0] = calc().left(); from[1] = calc().top(); } };
        move.skip = () -> calc() == null;
        move.done = () -> calc() != null && Math.hypot(calc().left() - from[0], calc().top() - from[1]) > s.ui.px(24);
        move.act = () -> { if (calc() != null) calc().walkMove(); };
        int[] size = {0, 0};
        Walk.Step grow = step("cc-size");
        grow.find = w.at("Resize calculator");
        grow.before = () -> { if (calc() != null) { size[0] = calc().wide(); size[1] = calc().high(); } };
        grow.skip = () -> calc() == null;
        grow.done = () -> calc() != null && Math.abs(calc().wide() - size[0]) + Math.abs(calc().high() - size[1]) > s.ui.px(16);
        grow.act = () -> { if (calc() != null) calc().walkGrow(); };
        int[] texts = {0};
        Walk.Step put = step("cc-page");
        put.find = () -> calc() == null || calc().isMinimized() || over() ? null : w.rect(w.view("Put on page"));
        put.patient = true;
        put.before = () -> { if (calc() != null) calc().walkAnswer(); texts[0] = typedBoxes().size(); };
        put.skip = () -> calc() == null;
        put.done = () -> typedBoxes().size() > texts[0];
        put.act = () -> { if (calc() != null) calc().walkPut(); };
        Walk.Step fold = read("cc-min", "Minimise calculator");
        fold.skip = () -> calc() == null || calc().isMinimized();
        fold.done = () -> calc() != null && calc().isMinimized();
        fold.act = () -> { if (calc() != null) calc().setMinimized(true); };
        Walk.Step pill = read("cc-pill", "Show calculator");
        pill.skip = () -> calc() == null || !calc().isMinimized();
        pill.done = () -> calc() != null && !calc().isMinimized();
        pill.act = () -> { if (calc() != null) calc().setMinimized(false); };
        Walk.Step shut = read("cc-close", "Close calculator");
        shut.skip = () -> calc() == null;
        shut.done = () -> calc() == null;
        shut.act = Calculator::closeOpen;
        Walk.Step end = bye("cc-bye");
        end.before = () -> { closeOver(); Calculator.closeOpen(); };
    }
}
