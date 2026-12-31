package com.ponpaul.orbit.nativeplugin.editor;

import android.annotation.SuppressLint;
import android.app.Activity;
import android.content.SharedPreferences;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Color;
import android.graphics.RectF;
import android.net.Uri;
import android.util.Base64;
import android.view.DragEvent;
import android.view.Gravity;
import android.view.KeyEvent;
import android.view.View;
import android.view.ViewGroup;
import android.widget.FrameLayout;
import android.widget.HorizontalScrollView;
import android.widget.LinearLayout;
import android.widget.TextView;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.Iterator;
import java.util.List;
import java.util.Map;
import org.json.JSONArray;
import org.json.JSONObject;

/** the notebook editor, laid out like the iPad's: the top row (back, pages, open notebooks, search, page counter, ⋯),
 *  the tool bar on the side you like, and the pages underneath. The parts live in their own files. */
@SuppressLint("ViewConstructor")
public final class EditorScreen extends FrameLayout {
    /** leaving Orbit: the last strokes are saved now, not 350 ms later (Android may stop the app meanwhile) */
    public void saveNow() { if (typing != null) typing.keep(); model.flush(true); }

    public interface Host {
        void save(String json);
        void command(JSONObject cmd);
        void closed(String reason, String pageId, JSONObject tools);
    }

    final EdConfig cfg;
    final EdModel model = new EdModel();
    final NotebookView pages;
    final Ui ui;
    final Chrome chrome;
    final Host host;
    final Clip clip;
    final Pictures pictures;
    final Selection selection;
    final Typing typing;
    final SearchPanel search;
    final Recordings recordings;
    final PdfText pdfText;
    final SharedPreferences prefs;
    ToolBar bar;
    private final FrameLayout top;
    private LinearLayout topRow;
    private TextView counter, recTime, timerText;
    private View timerPill, recPill, searchBtn, fullBtn;
    PagesPanel pagesPanel;
    final StudyPlayer study;
    int topInsetPx, navBottom, imeBottom, leftInsetPx, rightInsetPx;
    boolean full;
    private boolean closedOnce;
    EditorSelfTest test;
    public static void setSelfTest(boolean on) { EditorSelfTest.on = on; }

    public static EditorScreen open(Activity a, JSONObject config, Host host) {
        EdConfig cfg = EdConfig.parse(config);
        EditorScreen s = new EditorScreen(a, cfg, host);
        JSONArray objs = config.optJSONArray("objects");
        if (objs != null) s.model.load(objs);
        s.model.applyLayers(cfg.layers);
        ViewGroup root = a.findViewById(android.R.id.content);
        root.addView(s, new LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.MATCH_PARENT));
        s.setAlpha(0);
        s.animate().alpha(1).setDuration(160).start();
        s.cmd("focus-state");
        s.cmd("recordings");
        if (EditorSelfTest.on) { s.test = new EditorSelfTest(s); s.post(s.test::run); }
        return s;
    }

    private EditorScreen(Activity a, EdConfig cfg, Host host) {
        super(a);
        this.cfg = cfg;
        this.host = host;
        prefs = a.getSharedPreferences("orbit", 0);
        ui = new Ui(this, cfg);
        chrome = new Chrome(ui, cfg);
        setBackgroundColor(ui.desk);
        setClickable(true);
        OrbitShell.systemBars(a, ui.desk, ui.desk, cfg.dark);
        pages = new NotebookView(a, cfg, model);
        pages.gifs.ask = id -> cmd("image-file", "fileId", id, "raw", true);
        clip = new Clip(this);
        pictures = new Pictures(this);
        selection = new Selection(this);
        typing = new Typing(this);
        search = new SearchPanel(this);
        recordings = new Recordings(this);
        study = new StudyPlayer(this);
        pdfText = new PdfText(this);
        addView(pages, new LayoutParams(-1, -1));
        model.saver = (put, del) -> {
            try {
                JSONObject o = new JSONObject();
                o.put("put", put);
                o.put("del", del);
                host.save(o.toString());
                if (test != null) test.saved();
            } catch (Exception ignored) {}
        };
        model.onPages = (c, token) -> { try { host.command(new JSONObject().put("cmd", c).put("token", token)); } catch (Exception ignored) {} };
        String t = cfg.tool;
        pages.tool = cfg.isInk(t) || java.util.Arrays.asList("eraser", "lasso", "text", "shape", "hand", "underline", "tape").contains(t) ? t : cfg.penType;
        pages.canAddPages = !cfg.board;
        pages.listener = new NotebookView.Listener() {
            @Override public void pageChanged(int i) { updateCounter(); pdfText.pageShown(); if (pagesPanel != null) pagesPanel.pageChanged(); }
            @Override public void changed() { if (bar != null) bar.updateUndo(); if (pagesPanel != null) pagesPanel.changed(); }
            @Override public void stylusSeen() { typing.penDown(); }
            @Override public void selection(RectF r) { selection.show(r); }
            @Override public void area(EdConfig.Page p, RectF box) { selection.area(p, box); }
            @Override public void textTap(EdConfig.Page p, double x, double y, EdObj o) { typing.start(p, x, y, o); }
            @Override public void longPress(EdConfig.Page p, double x, double y, EdObj hit, float sx, float sy) { selection.heldAt(p, x, y, hit, sx, sy); }
            @Override public void send(String c, Object... kv) {
                switch (c) {
                    case "tap-undo": if (model.canUndo()) { undo(); ui.toast("Undo"); } return;
                    case "tap-redo": if (model.canRedo()) { redo(); ui.toast("Redo"); } return;
                    case "tap-ink": recordings.jumpTo((long) kv[1]); return;
                    case "drew-shape": setTool(cfg.penType); return;
                    case "erased": if (prefs.getBoolean("eraser-back", false) && pages.tool.equals("eraser")) setTool(cfg.penType); return;
                    default: cmd(c, kv);
                }
            }
            @Override public JSONObject linkAt(EdConfig.Page p, double x, double y) { return pdfText.linkAt(p, x, y); }
            @Override public void openLink(JSONObject l) { EditorScreen.this.openLink(l); }
            @Override public void openItem(EdObj o) { selection.comment(o); }
            @Override public void message(String m) { ui.toast(m); }
            @Override public void moved() { typing.follow(); selection.follow(); pdfText.follow(); }
        };
        top = new FrameLayout(a);
        addView(top, new LayoutParams(-1, -2, Gravity.TOP));
        buildTop();
        bar = new ToolBar(this);
        bar.build();
        addView(bar);
        bar.place();
        setOnApplyWindowInsetsListener((v, ins) -> {
            topInsetPx = ins.getSystemWindowInsetTop();
            leftInsetPx = ins.getSystemWindowInsetLeft();
            rightInsetPx = ins.getSystemWindowInsetRight();
            int b = ins.getSystemWindowInsetBottom(), ime = 0;
            if (android.os.Build.VERSION.SDK_INT >= 30) {
                ime = ins.getInsets(android.view.WindowInsets.Type.ime()).bottom;
                b = ins.getInsets(android.view.WindowInsets.Type.systemBars()).bottom;
            } else if (b > ui.px(150)) { ime = b; b = ui.px(24); }
            boolean moved = ime != imeBottom;
            navBottom = b;
            imeBottom = ime;
            layoutBars();
            if (moved) typing.keyboard(ime);
            return ins;
        });
        setOnDragListener((v, e) -> dropped(e));
        requestApplyInsets();
    }

    int keyboardOrNav() { return Math.max(navBottom, imeBottom); }
    int topBarBottom() { return full ? topInsetPx : topInsetPx + ui.px(56); }

    @Override protected void onSizeChanged(int w, int h, int ow, int oh) {
        super.onSizeChanged(w, h, ow, oh);
        if (w != ow) post(() -> { buildTop(); layoutBars(); ui.closeAll(); });
        // (some keyboards make the window shorter instead of covering it)
        else post(() -> { layoutBars(); typing.keyboard(imeBottom); });
    }

    /** the bars in their places, and the pages between them */
    void layoutBars() {
        if (bar == null) return;
        top.setPadding(leftInsetPx, topInsetPx, rightInsetPx, 0);
        top.setVisibility(full ? GONE : VISIBLE);
        bar.setVisibility(full && !bar.mini || typing.on() && !bar.mini && (ui.phone() || getHeight() - imeBottom < ui.px(620)) ? GONE : VISIBLE);
        bar.build();
        bar.place();
        float was = pages.topInset;
        int k = full ? 0 : bar.size();
        String s = bar.side;
        pages.topInset = topBarBottom() + (s.equals("top") ? k : 0);
        pages.bottomInset = navBottom + (s.equals("bottom") ? k : 0);
        pages.leftInset = s.equals("left") ? k : 0;
        pages.rightInset = s.equals("right") ? k : 0;
        if (pagesPanel != null && pagesPanel.docked()) pages.leftInset += pagesPanel.width();
        pages.insetsChanged(pages.topInset - was);
        if (pagesPanel != null) pagesPanel.place();
        selection.follow();
        recordings.place();
        study.place();
    }
    /** the tool bar again (another tool, colour, size) */
    void rebuild() { if (bar != null) { bar.build(); bar.place(); } }

    void setTool(String t) {
        typing.finish();
        pdfText.clear();
        pages.tool = t;
        pages.connectFrom = null;
        selection.closeArea();
        if (!"lasso".equals(t)) { pages.clearSelection(); selection.stickerWanted = false; }
        pages.clearLaser();
        cfg.tool = t;
        rebuild();
    }
    void undo() { typing.finish(); pages.clearSelection(); model.undo(); }
    void redo() { typing.finish(); pages.clearSelection(); model.redo(); }
    void toggleRuler() { if (rulerKept == null) rulerKept = new Ruler(pages, ui); rulerKept.toggle(); rebuild(); }
    private Ruler rulerKept;

    // MARK: the top row

    /** a group of buttons on the top bar, in its own colours ("bar:nav"…) */
    private LinearLayout capsule(String key) {
        LinearLayout l = ui.row();
        l.setTag(key);
        l.setBackground(ui.round(chrome.headerFill(key), 20, true));
        l.setPadding(ui.px(2), 0, ui.px(2), 0);
        return l;
    }

    void buildTop() {
        top.removeAllViews();
        boolean ph = ui.phone();
        LinearLayout r = ui.row();
        topRow = r;
        r.setPadding(ui.px(ph ? 8 : 12), ui.px(8), ui.px(ph ? 8 : 12), 0);
        LinearLayout a = capsule("bar:nav");
        a.addView(ui.icon("chevron-left", "Back", () -> close("back")), ui.size(42, 40));
        if (!cfg.board) a.addView(ui.icon("panel-left", "Pages", this::togglePages), ui.size(42, 40));
        r.addView(a, ui.size(-2, 40));
        r.addView(tabs(ph), ui.m(ui.grow(40), ph ? 6 : 10, 0, ph ? 6 : 10, 0));
        // the focus timer, while it runs
        LinearLayout tp = capsule("bar:view");
        tp.addView(ui.icon("timer", "Focus timer", 18, ui.ink, () -> new FocusPanel(this).open(timerPill)), ui.size(36, 40));
        timerText = ui.text("", 14, ui.ink);
        timerText.setPadding(0, 0, ui.px(12), 0);
        timerText.setOnClickListener(v -> new FocusPanel(this).open(timerPill));
        tp.addView(timerText);
        timerPill = tp;
        r.addView(tp, ui.m(ui.size(-2, 40), 0, 0, 8, 0));
        // recording: how long, and stop
        LinearLayout rc = capsule("rec");
        rc.setTag(null);
        rc.setBackground(ui.round(ui.red, 20, false));
        rc.addView(ui.icon("square-stop", "Stop recording", 18, Color.WHITE, this::toggleRecording), ui.size(36, 40));
        recTime = ui.text("0:00", 14, Color.WHITE);
        recTime.setPadding(0, 0, ui.px(12), 0);
        rc.addView(recTime);
        recPill = rc;
        r.addView(rc, ui.m(ui.size(-2, 40), 0, 0, 8, 0));
        if (!ph) {
            LinearLayout b = capsule("bar:view");
            searchBtn = ui.icon("search", "Search", this::openSearch);
            b.addView(searchBtn, ui.size(42, 40));
            fullBtn = ui.icon("maximize", "Full screen", () -> setFull(true));
            b.addView(fullBtn, ui.size(42, 40));
            r.addView(b, ui.m(ui.size(-2, 40), 0, 0, 8, 0));
        }
        counter = ui.text("", 15, ui.ink);
        counter.setGravity(Gravity.CENTER);
        counter.setContentDescription("Page");
        counter.setOnClickListener(v -> goToPage());
        if (!cfg.board) {
            LinearLayout c = capsule("bar:pages");
            if (!ph) c.addView(ui.icon("chevron-left", "Previous page", 18, ui.ink, () -> pages.goTo(pages.currentPage() - 1, true)), ui.size(34, 40));
            counter.setPadding(ui.px(ph ? 12 : 4), 0, ui.px(ph ? 12 : 4), 0);
            c.addView(counter, ui.size(-2, 40));
            if (!ph) c.addView(ui.icon("chevron-right", "Next page", 18, ui.ink, () -> pages.goTo(pages.currentPage() + 1, true)), ui.size(34, 40));
            r.addView(c, ui.m(ui.size(-2, 40), 0, 0, 8, 0));
        }
        LinearLayout d = capsule("bar:more");
        FrameLayout more = ui.icon("ellipsis", "More", null);
        more.setOnClickListener(v -> new MoreMenu(this).open(more));
        d.addView(more, ui.size(42, 40));
        r.addView(d, ui.size(-2, 40));
        for (int i = 0; i < r.getChildCount(); i++) if (r.getChildAt(i).getTag() instanceof String) Chrome.paint(r.getChildAt(i), chrome.headerInk((String) r.getChildAt(i).getTag()), ui.ink);
        top.addView(r, new LayoutParams(-1, ui.px(48)));
        updateCounter();
        showRecording();
        showTimer();
    }

    /** the notebooks you have open, side by side (this one's name: tap to rename) */
    private View tabs(boolean ph) {
        LinearLayout r = ui.row();
        int others = 0;
        if (!ph) for (int i = 0; i < cfg.openDocs.length(); i++) if (!cfg.openDocs.optJSONObject(i).optString("id").equals(cfg.docId)) others++;
        if (others == 0) {
            TextView t = tab(cfg.title.isEmpty() ? "Untitled" : cfg.title, true, null);
            t.setBackground(ui.round(chrome.tabFill(true, cfg.docId, openIndex()), 12, true));
            t.setTextColor(chrome.tabInk(true, cfg.docId, openIndex()));
            t.setOnClickListener(v -> rename());
            r.addView(t, ui.grow(40));
            return r;
        }
        View on = null;
        for (int i = 0; i < cfg.openDocs.length(); i++) {
            JSONObject o = cfg.openDocs.optJSONObject(i);
            String id = o.optString("id");
            boolean me = id.equals(cfg.docId);
            LinearLayout b = ui.row();
            int fill = chrome.tabFill(me, id, i), ink = chrome.tabInk(me, id, i);
            b.setBackground(me ? ui.round(fill, 12, true) : ui.ripple(ui.round(fill, 12, false), 12));
            String col = o.optString("color", "");
            if (!col.isEmpty()) { View dot = new View(getContext()); dot.setBackground(ui.circle(NotebookView.parseColor(col, 1))); b.addView(dot, ui.m(ui.size(9, 9), 12, 0, 0, 0)); }
            TextView t = tab(me ? cfg.title : o.optString("title"), me, null);
            t.setBackground(null);
            t.setMaxWidth(ui.px(me ? 260 : 170));
            t.setOnClickListener(v -> { if (me) rename(); else close("open:" + id); });
            t.setContentDescription(me ? "Rename " + cfg.title : "Open " + o.optString("title"));
            b.addView(t, ui.size(-2, 40));
            if (!me) b.addView(ui.icon("x", "Close " + o.optString("title"), 14, ui.soft, () -> {
                cmd("close-open-doc", "id", id);
                JSONArray n = new JSONArray();
                for (int k = 0; k < cfg.openDocs.length(); k++) if (!cfg.openDocs.optJSONObject(k).optString("id").equals(id)) n.put(cfg.openDocs.optJSONObject(k));
                cfg.openDocs = n;
                buildTop();
            }), ui.size(32, 40));
            Chrome.paint(b, ink, me ? ui.ink : ui.soft);
            t.setTextColor(ink);
            t.setBackground(null);
            r.addView(b, ui.m(ui.size(-2, 40), 0, 0, 6, 0));
            if (me) on = b;
        }
        HorizontalScrollView h = new HorizontalScrollView(getContext());
        h.setHorizontalScrollBarEnabled(false);
        h.setHorizontalFadingEdgeEnabled(true);
        h.setFadingEdgeLength(ui.px(20));
        h.addView(r);
        final View me = on;
        if (me != null) h.post(() -> h.scrollTo(Math.max(0, me.getLeft() - ui.px(60)), 0));
        return h;
    }
    /** where this notebook is among the open ones (its paper tab colour) */
    private int openIndex() {
        for (int i = 0; i < cfg.openDocs.length(); i++) if (cfg.openDocs.optJSONObject(i).optString("id").equals(cfg.docId)) return i;
        return 0;
    }
    private TextView tab(String s, boolean me, Runnable tap) {
        TextView t = ui.text(s, 15, me ? ui.ink : ui.soft);
        if (me) t.setTypeface(Ui.MEDIUM);
        t.setSingleLine(true);
        t.setEllipsize(android.text.TextUtils.TruncateAt.END);
        t.setGravity(Gravity.CENTER_VERTICAL);
        t.setPadding(ui.px(14), 0, ui.px(me ? 14 : 4), 0);
        t.setBackground(ui.round(ui.panel, 12, true));
        return t;
    }

    void rename() {
        ui.ask("Rename notebook", null, "Name", cfg.title, "Save", n -> {
            if (n.trim().isEmpty()) return;
            cfg.title = n.trim();
            cmd("rename", "title", cfg.title);
            buildTop();
        });
    }

    void updateCounter() {
        if (counter != null) counter.setText((pages.currentPage() + 1) + " / " + cfg.pages.size());
        search.pageChanged();
    }

    void setFull(boolean on) {
        full = on;
        if (exitFull != null) { removeView(exitFull); exitFull = null; }
        if (on) {
            FrameLayout f = ui.icon("minimize", "Leave full screen", 20, ui.ink, () -> setFull(false));
            f.setBackground(ui.circle(ui.panel));
            f.setElevation(ui.px(6));
            LayoutParams p = new LayoutParams(ui.px(46), ui.px(46), Gravity.TOP | Gravity.RIGHT);
            p.setMargins(0, topInsetPx + ui.px(10), ui.px(12), 0);
            addView(f, p);
            exitFull = f;
        }
        layoutBars();
    }
    private View exitFull;

    // MARK: moving about

    String pageId() { int i = pages.currentPage(); return i < cfg.pages.size() ? cfg.pages.get(i).id : null; }
    EdConfig.Page page() { return cfg.pages.get(pages.currentPage()); }

    void togglePages() {
        if (pagesPanel != null) { pagesPanel.close(); return; }
        pagesPanel = new PagesPanel(this);
        pagesPanel.open();
    }
    void goToPage() {
        ui.ask("Go to page", "1 – " + cfg.pages.size(), "Page number", "", "Go", n -> { try { int i = Integer.parseInt(n.trim()) - 1; pages.goTo(Math.max(0, Math.min(cfg.pages.size() - 1, i)), true); } catch (Exception e) { ui.toast("Type a page number"); } });
    }
    void openSearch() { search.open(); }

    void openLink(JSONObject l) {
        String pid = l.optString("pageId"), url = l.optString("url");
        if (!pid.isEmpty()) { for (int i = 0; i < cfg.pages.size(); i++) if (cfg.pages.get(i).id.equals(pid)) { pages.goTo(i, true); return; } ui.toast("That page isn't in this notebook any more"); return; }
        openUrl(url);
    }
    void openUrl(String url) {
        if (url == null || url.isEmpty()) return;
        try { getContext().startActivity(new android.content.Intent(android.content.Intent.ACTION_VIEW, Uri.parse(url))); } catch (Exception e) { ui.toast("Nothing can open that link"); }
    }

    void selectAll() { int n = pages.selectAll(page()); if (n == 0) ui.toast("Nothing on this page yet"); else if (!pages.tool.equals("lasso")) { pages.tool = cfg.tool = "lasso"; rebuild(); } }
    void tapes(boolean open) { int n = pages.tapeAll(page(), open); ui.toast(n == 0 ? (open ? "Nothing covered on this page" : "Nothing to cover on this page") : open ? "Revealed " + n : "Covered " + n); }
    void clearPage(boolean inkOnly) { pages.clearSelection(); int n = pages.clearPage(page(), inkOnly); if (n == 0) ui.toast("Nothing to clear on this page"); else ui.toast(n == 1 ? "1 item cleared" : n + " items cleared", "Undo", this::undo); }
    void hintOnce(String key, String text) { if (prefs.getBoolean("hint-" + key, false)) return; prefs.edit().putBoolean("hint-" + key, true).apply(); ui.toast(text); }

    // MARK: talking to the web app

    void cmd(String name, Object... kv) {
        try {
            model.flush();
            JSONObject o = new JSONObject();
            o.put("cmd", name);
            o.put("pageId", pageId());
            for (int i = 0; i + 1 < kv.length; i += 2) o.put((String) kv[i], kv[i + 1]);
            host.command(o);
        } catch (Exception ignored) {}
    }
    void send(JSONObject o) { model.flush(); host.command(o); }

    // MARK: putting things on the page

    StickerPanel openStickers() {
        StickerPanel sp = new StickerPanel(getContext(), ui.dp, ui.ink, ui.panel, ui.accent, ui.line, this::send, () -> pictures.pick(pictures::sticker));
        sp.placeAt = c -> {
            double[] at = new double[2];
            EdConfig.Page p = pages.centrePage(at);
            if (p == null) return;
            try { c.put("pageId", p.id); c.put("ownerId", p.owner); c.put("x", at[0]); c.put("y", at[1]); } catch (Exception ignored) {}
        };
        // circle it on the page, and it asks
        sp.fromPage = () -> { pages.clearSelection(); setTool("lasso"); selection.stickerWanted = true; ui.toast("Circle a drawing or a picture"); };
        sp.show();
        return sp;
    }

    void openInsert(View anchor) {
        List<Ui.Item> l = new ArrayList<>();
        l.add(new Ui.Item("image-plus", "Photo or picture", () -> pictures.pick(pictures::add)));
        l.add(new Ui.Item("camera", "Take a photo", pictures::camera));
        if (!cfg.board) l.add(new Ui.Item("file-scan", "Scan pages", pictures::scan));
        l.add(new Ui.Item("sticker", "Stickers & GIFs", this::openStickers));
        l.add(Ui.LINE);
        l.add(new Ui.Item("square-check-big", "Task card", () -> openRef("task")));
        l.add(new Ui.Item("folder-kanban", "Project card", () -> openRef("project")));
        l.add(new Ui.Item("target", "Goal card", () -> openRef("goal")));
        l.add(new Ui.Item("notebook-text", "Note card", () -> openRef("note")));
        l.add(Ui.LINE);
        l.add(new Ui.Item("calendar-days", "Calendar", () -> insertItem("calendar", new JSONObject())));
        l.add(new Ui.Item("timer", "Focus timer", () -> insertItem("focus", new JSONObject())));
        l.add(new Ui.Item("repeat", "Habit tracker", () -> insertItem("habits", new JSONObject())));
        l.add(Ui.LINE);
        l.add(new Ui.Item("message-square-plus", "Comment", () -> { double[] at = new double[2]; EdConfig.Page p = pages.centrePage(at); selection.addComment(p, at[0], at[1], null); }));
        l.add(new Ui.Item("signature", "Signature", () -> new Signature(this).open()));
        l.add(new Ui.Item("calendar", "Today's date", () -> typing.insert(java.text.DateFormat.getDateInstance(java.text.DateFormat.LONG).format(new java.util.Date()))));
        l.add(new Ui.Item("calculator", "Calculator", () -> new Calculator(this).open()));
        ui.menu(anchor, "Insert", l, 290);
    }

    /** cards and widgets, the iPad's sizes */
    static final Map<String, double[]> ITEM_SIZES = new HashMap<>();
    static {
        ITEM_SIZES.put("task", new double[] {300, 92}); ITEM_SIZES.put("project", new double[] {300, 128});
        ITEM_SIZES.put("goal", new double[] {300, 120}); ITEM_SIZES.put("note", new double[] {280, 180});
        ITEM_SIZES.put("calendar", new double[] {320, 300}); ITEM_SIZES.put("focus", new double[] {280, 140}); ITEM_SIZES.put("habits", new double[] {300, 220});
    }

    /** an item in the middle of the page in view (the web app draws its picture once it's saved) */
    String insertItem(String kind, JSONObject data) {
        double[] at = new double[2];
        EdConfig.Page p = pages.centrePage(at);
        if (p == null) return null;
        double[] wh = ITEM_SIZES.containsKey(kind) ? ITEM_SIZES.get(kind) : new double[] {300, 120};
        EdObj e = item(p, kind, Math.max(0, Math.min(p.w - wh[0], at[0] - wh[0] / 2)), Math.max(0, at[1] - wh[1] / 2), wh[0], wh[1], data);
        pages.one(e);
        model.flush();
        return e.id;
    }
    EdObj item(EdConfig.Page p, String type, double x, double y, double w, double h, JSONObject data) {
        try {
            JSONObject o = new JSONObject();
            String now = EdObj.isoNow();
            o.put("id", EdObj.newId()); o.put("ownerId", p.owner); o.put("type", type);
            o.put("x", x); o.put("y", y); o.put("width", w); o.put("height", h); o.put("rotation", 0);
            o.put("z", model.nextZ(p.owner)); o.put("locked", false); o.put("data", data);
            o.put("createdAt", now); o.put("updatedAt", now);
            return EdObj.from(o);
        } catch (Exception e) { throw new RuntimeException(e); }
    }
    void placeRef(String kind, String refId) { try { insertItem(kind, new JSONObject().put("refId", refId)); } catch (Exception ignored) {} }

    RefPicker openRef(String kind) {
        RefPicker rp = new RefPicker(getContext(), kind, ui.dp, ui.ink, ui.panel, ui.accent, o -> {
            try { o.put("pageId", pageId()); } catch (Exception ignored) {}
            send(o);
        }, id -> placeRef(kind, id));
        rp.show();
        return rp;
    }

    /** a picture or text dragged in from another app */
    private boolean dropped(DragEvent e) {
        if (e.getAction() == DragEvent.ACTION_DRAG_STARTED) return e.getClipDescription() != null && (e.getClipDescription().hasMimeType("image/*") || e.getClipDescription().hasMimeType("text/*"));
        if (e.getAction() != DragEvent.ACTION_DROP) return true;
        double[] at = new double[2];
        EdConfig.Page p = pages.pageAt(e.getX(), e.getY(), at);
        if (p == null || e.getClipData() == null) return false;
        if (getContext() instanceof Activity) ((Activity) getContext()).requestDragAndDropPermissions(e);
        for (int i = 0; i < e.getClipData().getItemCount(); i++) {
            android.content.ClipData.Item it = e.getClipData().getItemAt(i);
            if (it.getUri() != null) pictures.addAt(it.getUri(), p, at[0], at[1] + i * 30);
            else if (it.getText() != null) typing.put(p, at[0], at[1], it.getText().toString());
        }
        return true;
    }

    // MARK: recording

    boolean recording;
    private long recSince;
    private final Runnable recTick = new Runnable() {
        @Override public void run() {
            if (!recording) return;
            recTime.setText(Recordings.clock(Math.max(0, System.currentTimeMillis() - recSince)));
            postDelayed(this, 1000);
        }
    };
    void toggleRecordingForTest() { toggleRecording(); }
    void toggleRecording() {
        if (recording) { cmd("record-stop"); recording = false; showRecording(); rebuild(); ui.toast("Recording saved", "Open", recordings::open); }
        else cmd("record-start");
    }
    private void showRecording() {
        if (recPill == null) return;
        removeCallbacks(recTick);
        recPill.setVisibility(recording ? VISIBLE : GONE);
        if (recording) recTick.run();
    }

    // MARK: the focus timer

    JSONObject focus;
    private long focusAt;
    private final Runnable focusTick = new Runnable() { @Override public void run() { showTimer(); } };
    /** what's left (or how long, without a limit) */
    long focusMs() {
        if (focus == null) return 0;
        boolean run = "running".equals(focus.optString("status"));
        long gone = run ? System.currentTimeMillis() - focus.optLong("at", focusAt) : 0;
        if (focus.optLong("plannedMs", 0) <= 0) return focus.optLong("elapsedMs") + gone;
        return Math.max(0, focus.optLong("remainingMs") - gone);
    }
    void showTimer() {
        if (timerPill == null) return;
        removeCallbacks(focusTick);
        String st = focus == null ? "" : focus.optString("status");
        boolean on = st.equals("running") || st.equals("paused");
        timerPill.setVisibility(on ? VISIBLE : GONE);
        if (!on) return;
        timerText.setText(Recordings.clock(focusMs()) + (st.equals("paused") ? " ❚❚" : ""));
        if (st.equals("running")) postDelayed(focusTick, 1000);
    }

    // MARK: from the web app

    /** pictures of items, new page lists, items added elsewhere, exported files… */
    public void applyExtras(JSONObject d) {
        JSONArray ps = d.optJSONArray("pages");
        if (ps != null) {
            typing.finish();
            pages.clearSelection();
            try {
                JSONObject fake = EdObj.shallow(cfg.raw);
                fake.put("pages", ps);
                fake.remove("objects");
                EdConfig n = EdConfig.parse(fake);
                cfg.pages.clear();
                cfg.pages.addAll(n.pages);
            } catch (Exception ignored) {}
            pages.pagesChanged();
            updateCounter();
            if (pagesPanel != null) pagesPanel.reload();
        }
        if (d.optJSONArray("objects") != null) model.applyRemote(d.optJSONArray("objects"), null);
        JSONArray added = d.optJSONArray("added");
        if (added != null) {
            // something you just put there: selected, and undo takes it away again
            model.applyAdded(added, d.has("handwriting") ? selection.handwritten.remove(d.optString("handwriting")) : null);
            List<String> ids = new ArrayList<>();
            for (int i = 0; i < added.length(); i++) ids.add(added.optJSONObject(i).optString("id"));
            EdConfig.Page p = added.length() == 0 ? null : pages.pageOf(added.optJSONObject(0).optString("ownerId"));
            if (p != null && ids.size() < 20 && !d.has("handwriting")) pages.select(p, ids);
        }
        JSONObject rem = d.optJSONObject("remote");
        if (rem != null) model.applyRemote(rem.optJSONArray("put"), rem.optJSONArray("del"));
        JSONObject gone = d.optJSONObject("removed");
        if (gone != null) {
            String token = gone.optString("token");
            model.addPageStep(token);
            int n = gone.optInt("count", 1);
            ui.toast(n == 1 ? "Page deleted" : n + " pages deleted", "Undo", this::undo);
        }
        if (d.has("pageClip")) { cfg.pageClip = d.optInt("pageClip"); ui.toast(cfg.pageClip == 1 ? "Page copied. Paste it in any notebook" : cfg.pageClip + " pages copied. Paste them in any notebook"); }
        String go = d.optString("focus", "");
        if (d.opt("focus") instanceof JSONObject) { focus = d.optJSONObject("focus"); focusAt = System.currentTimeMillis(); showTimer(); study.update(focus.optJSONObject("study")); FocusPanel.refresh(this); }
        else if (!go.isEmpty()) for (int i = 0; i < cfg.pages.size(); i++) if (cfg.pages.get(i).id.equals(go)) { final int k = i; post(() -> pages.goTo(k, true)); }
        JSONObject rec = d.optJSONObject("recording");
        if (rec != null) {
            boolean on = "recording".equals(rec.optString("status"));
            if (on && !recording) recSince = rec.optLong("startedAt", 0) > 0 ? rec.optLong("startedAt") : System.currentTimeMillis();
            recording = on;
            showRecording();
            rebuild();
            if (test != null) test.recordingSeen(rec.optString("status"));
        }
        if (d.optJSONArray("recordings") != null) recordings.list(d.optJSONArray("recordings"));
        if (d.has("playback")) recordings.playback(d.optJSONObject("playback"));
        if (d.optJSONObject("transcript") != null) recordings.transcript(d.optJSONObject("transcript"));
        if (d.optJSONObject("search") != null) search.found(d.optJSONObject("search"));
        if (d.optJSONObject("searchAll") != null) search.foundAll(d.optJSONObject("searchAll"));
        if (d.optJSONObject("stored") != null) pictures.stored(d.optJSONObject("stored"));
        if (d.optJSONObject("imageFile") != null) pictures.file(d.optJSONObject("imageFile"));
        if (d.optJSONObject("rendered") != null) Present.rendered(d.optJSONObject("rendered"));
        if (d.optJSONObject("pageWords") != null) pdfText.words(d.optJSONObject("pageWords"));
        if (d.optJSONObject("links") != null) pdfText.links(d.optJSONObject("links"));
        if (d.has("exportProgress")) ExportSheet.progress(this, d.optDouble("exportProgress"));
        String next = d.optString("openDoc", "");
        if (!next.isEmpty() && !next.equals(cfg.docId)) { close("open:" + next); return; }
        String tst = d.optString("toast", "");
        if (!tst.isEmpty()) ui.toast(tst.replace("iPad", "tablet"));
        if (StickerPanel.open != null && (d.has("stickerPacks") || d.has("stickers") || d.has("giphy"))) { final StickerPanel sp = StickerPanel.open; post(() -> sp.onData(d)); }
        JSONObject refs = d.optJSONObject("refs");
        if (refs != null && RefPicker.open != null) { final RefPicker rp = RefPicker.open; post(() -> rp.onRefs(refs)); }
        JSONObject made = d.optJSONObject("refCreated");
        if (made != null) {
            final RefPicker rp = RefPicker.open;
            post(() -> { if (rp != null && rp.kind.equals(made.optString("kind"))) rp.created(made.optString("id")); else placeRef(made.optString("kind"), made.optString("id")); });
        }
        if (d.optJSONObject("incoming") != null) incoming(d.optJSONObject("incoming"));
        JSONObject snaps = d.optJSONObject("snaps");
        if (snaps != null) new Thread(() -> {
            Map<String, NotebookView.Snap> out = new HashMap<>();
            Iterator<String> it = snaps.keys();
            while (it.hasNext()) {
                String id = it.next();
                JSONObject s = snaps.optJSONObject(id);
                if (s == null) continue;
                try {
                    byte[] b = Base64.decode(s.optString("png"), Base64.DEFAULT);
                    Bitmap bmp = BitmapFactory.decodeByteArray(b, 0, b.length);
                    if (bmp == null) continue;
                    NotebookView.Snap x = new NotebookView.Snap();
                    x.bmp = bmp;
                    x.at = s.optString("updatedAt");
                    x.animated = s.optBoolean("animated");
                    float sx = (float) s.optDouble("x"), sy = (float) s.optDouble("y");
                    x.r = new RectF(sx, sy, sx + (float) s.optDouble("w"), sy + (float) s.optDouble("h"));
                    out.put(id, x);
                } catch (Throwable ignored) {}
            }
            post(() -> pages.setSnaps(out));
        }, "orbit-snaps").start();
        if (d.optJSONObject("exported") != null) ExportSheet.exported(this, d.optJSONObject("exported"));
    }

    /** files opened from another app while a notebook is open */
    private void incoming(JSONObject o) {
        JSONArray n = o.optJSONArray("names");
        int k = o.optInt("count", 1);
        LinearLayout c = ui.col();
        c.setPadding(ui.px(14), 0, ui.px(14), ui.px(14));
        TextView t = ui.text(k == 1 && n != null ? n.optString(0) : k + " files", 15, ui.soft);
        t.setPadding(ui.px(8), 0, 0, ui.px(8));
        c.addView(t);
        Ui.Pop[] p = new Ui.Pop[1];
        boolean[] answered = {false};
        String[][] w = {{"after", "After this page", "file-plus"}, {"before", "Before this page", "file-plus"}, {"end", "At the end", "file-down"}};
        for (String[] a : w) c.addView(ui.menuRow(new Ui.Item(a[2], a[1], () -> { answered[0] = true; p[0].close(); cmd("incoming", "action", "here", "where", a[0]); }), null));
        c.addView(ui.menuRow(new Ui.Item("notebook", "Open as a new notebook", () -> { answered[0] = true; p[0].close(); cmd("incoming", "action", "new"); close("back"); }), null));
        p[0] = ui.sheet("Import to Samut", c, 400, 0);
        p[0].onClose = () -> { if (!answered[0]) cmd("incoming", "action", "cancel"); };
    }

    // MARK: keyboard shortcuts

    @Override public boolean dispatchKeyEvent(KeyEvent e) {
        if (e.getAction() == KeyEvent.ACTION_DOWN && !typing.on() && ui.open.isEmpty() && shortcut(e)) return true;
        return super.dispatchKeyEvent(e);
    }
    private boolean shortcut(KeyEvent e) {
        boolean c = e.isCtrlPressed(), sh = e.isShiftPressed();
        int k = e.getKeyCode();
        if (c) switch (k) {
            case KeyEvent.KEYCODE_Z: if (sh) redo(); else undo(); return true;
            case KeyEvent.KEYCODE_Y: redo(); return true;
            case KeyEvent.KEYCODE_C: if (pages.sel.isEmpty()) { if (pdfText.has()) pdfText.copy(); } else clip.copy(); return true;
            case KeyEvent.KEYCODE_X: clip.cut(); return true;
            case KeyEvent.KEYCODE_V: clip.paste(null, 0, 0); return true;
            case KeyEvent.KEYCODE_D: pages.duplicateSelection(); return true;
            case KeyEvent.KEYCODE_A: selectAll(); return true;
            case KeyEvent.KEYCODE_F: openSearch(); return true;
            case KeyEvent.KEYCODE_G: goToPage(); return true;
            case KeyEvent.KEYCODE_P: ExportSheet.open(this); return true;
            case KeyEvent.KEYCODE_EQUALS: case KeyEvent.KEYCODE_PLUS: pages.zoomBy(1.25f); return true;
            case KeyEvent.KEYCODE_MINUS: pages.zoomBy(0.8f); return true;
            case KeyEvent.KEYCODE_0: pages.fitWidth(); return true;
            default: return false;
        }
        if (e.isAltPressed() || e.isMetaPressed()) return false;
        switch (k) {
            case KeyEvent.KEYCODE_FORWARD_DEL: case KeyEvent.KEYCODE_DEL: if (pages.sel.isEmpty()) return false; pages.deleteSelection(); return true;
            case KeyEvent.KEYCODE_ESCAPE: if (full) setFull(false); else pages.clearSelection(); return true;
            case KeyEvent.KEYCODE_PAGE_DOWN: pages.goTo(pages.currentPage() + 1, true); return true;
            case KeyEvent.KEYCODE_PAGE_UP: pages.goTo(pages.currentPage() - 1, true); return true;
            case KeyEvent.KEYCODE_MOVE_HOME: pages.goTo(0, true); return true;
            case KeyEvent.KEYCODE_MOVE_END: pages.goTo(cfg.pages.size() - 1, true); return true;
            case KeyEvent.KEYCODE_P: setTool(cfg.penType); return true;
            case KeyEvent.KEYCODE_H: setTool("highlighter"); return true;
            case KeyEvent.KEYCODE_E: setTool("eraser"); return true;
            case KeyEvent.KEYCODE_L: case KeyEvent.KEYCODE_V: setTool("lasso"); return true;
            case KeyEvent.KEYCODE_T: setTool("text"); return true;
            case KeyEvent.KEYCODE_S: setTool("shape"); return true;
            case KeyEvent.KEYCODE_SPACE: setTool("hand"); return true;
            default: return false;
        }
    }

    // MARK: closing

    /** Android's back gesture: what's open closes first, then the notebook */
    public void back() {
        if (Present.close(this)) return;
        if (ui.closeTop()) return;
        if (typing.on()) { typing.finish(); return; }
        if (search.close()) return;
        if (pdfText.has()) { pdfText.clear(); return; }
        if (!pages.sel.isEmpty()) { pages.clearSelection(); return; }
        if (selection.closeArea()) return;
        if (pagesPanel != null) { pagesPanel.close(); return; }
        if (full) { setFull(false); return; }
        close("back");
    }

    /** back: save, tell the web app, and go */
    /** another app is in front */
    public void outOfSight() { study.pause(); }
    public void close(String reason) {
        if (closedOnce) return;
        study.close();
        typing.finish();
        ui.closeAll();
        closedOnce = true;
        model.endGesture();
        model.flush(true);
        cmd("remember-page");
        recordings.stop();
        host.closed(reason, pageId(), cfg.toolsJSON());
        if (OrbitShell.current != null) OrbitShell.current.post(OrbitShell.current::systemBars);
        ViewGroup p = (ViewGroup) getParent();
        if (p == null) return;
        if (reason.startsWith("open:") || !isLaidOut()) p.removeView(this);
        else animate().alpha(0).setDuration(130).withEndAction(() -> p.removeView(this)).start();
    }

    public boolean isOpen() { return !closedOnce; }
    void toast(String s) { ui.toast(s); }
    /** self-test: type into the box being edited and finish */
    void typeForTest(String t) { typing.type(t); typing.finish(); }
    StickerPanel stickersForTest() { return openStickers(); }
    void addPicture(Uri u) { pictures.add(u); }
}
