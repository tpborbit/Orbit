package com.ponpaul.orbit.nativeplugin.editor;

import android.annotation.SuppressLint;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.RectF;
import android.view.GestureDetector;
import android.view.Gravity;
import android.view.HapticFeedbackConstants;
import android.view.MotionEvent;
import android.view.View;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.OverScroller;
import android.widget.TextView;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import org.json.JSONArray;

/** the pages: a list beside the notebook, or all of them in a grid. Tap to go there, hold and drag to move one,
 *  Select for several at once (copy, flag, export, delete), ＋ for new ones */
final class PagesPanel {
    private final EditorScreen s;
    private final Ui ui;
    private LinearLayout box, head, foot;
    private Grid grid;
    private LinearLayout tabs;
    private PagesLists lists;
    /** 0 Pages, 1 Open, 2 Contents (shown between them, when a PDF has one) */
    private int tab;
    private boolean wide, selecting, flagged;
    private final Set<String> chosen = new LinkedHashSet<>();

    PagesPanel(EditorScreen s) { this.s = s; ui = s.ui; }

    /** beside the pages (they move over) rather than on top of them */
    boolean docked() { return !wide && !ui.phone() && s.getWidth() / ui.dp >= 900; }
    int width() { return ui.px(178); }
    View view() { return box; }

    void open() {
        box = ui.col();
        box.setBackground(ui.round(ui.dark ? Color.rgb(32, 32, 35) : Color.WHITE, 16, true));
        box.setElevation(ui.px(8));
        box.setClipToOutline(true);
        box.setClickable(true);
        head = ui.row();
        foot = ui.row();
        grid = new Grid();
        lists = new PagesLists(s, this);
        tabs = ui.col();
        tabs.setPadding(ui.px(8), ui.px(8), ui.px(8), 0);
        if (!s.cfg.board) box.addView(tabs, ui.size(-1, -2));
        box.addView(head, ui.size(-1, 48));
        box.addView(grid, new LinearLayout.LayoutParams(-1, 0, 1));
        box.addView(lists, new LinearLayout.LayoutParams(-1, 0, 1));
        box.addView(foot, ui.size(-1, 50));
        s.addView(box, s.indexOfChild(s.bar) + 1);
        lists.askContents();
        show(0);
        s.layoutBars();
        box.setTranslationX(-ui.px(40)); box.setAlpha(0);
        box.animate().translationX(0).alpha(1).setDuration(190).setInterpolator(Ui.EASE).start();
        box.post(() -> grid.reveal(s.pages.currentPage()));
        s.pages.onPdf.add(fresh);
    }
    private final Runnable fresh = () -> { if (grid != null) grid.redrawMissing(); };

    void place() {
        if (box == null) return;
        FrameLayout.LayoutParams p = new FrameLayout.LayoutParams(wide || ui.phone() ? -1 : width(), -1, Gravity.LEFT);
        int g = ui.px(8);
        boolean left = !wide && s.bar.side.equals("left") && !s.bar.mini;
        p.setMargins(g + (left ? s.bar.size() : 0), s.topBarBottom() + g + (s.bar.side.equals("top") && !s.full ? s.bar.size() : 0), wide || ui.phone() ? g : 0, s.navBottom + g + (s.bar.side.equals("bottom") && !s.full ? s.bar.size() : 0));
        box.setLayoutParams(p);
    }
    void close() {
        LinearLayout b = box;
        s.pagesPanel = null;
        s.pages.onPdf.remove(fresh);
        s.layoutBars();
        b.animate().translationX(-ui.px(40)).alpha(0).setDuration(130).withEndAction(() -> s.removeView(b)).start();
    }
    void reload() { chosen.retainAll(ids()); grid.thumbs.clear(); grid.layoutCells(); lists.askContents(); show(tab); }
    void contentsChanged() { show(tab); }
    private void show(int t) {
        boolean has = lists.hasContents();
        tab = t == 2 && !has ? 0 : t;
        if (tab != 0) selecting = false;
        tabs.removeAllViews();
        int open = s.cfg.openDocs.length();
        String o = open > 1 ? "Open " + open : "Open";
        int[] at = has ? new int[] {0, 2, 1} : new int[] {0, 1};
        String[] names = has ? new String[] {"Pages", "Contents", o} : new String[] {"Pages", o};
        int on = 0;
        for (int i = 0; i < at.length; i++) if (at[i] == tab) on = i;
        tabs.addView(ui.segments(names, on, i -> show(at[i])), ui.size(-1, 36));
        grid.setVisibility(tab == 0 ? View.VISIBLE : View.GONE);
        lists.setVisibility(tab == 0 ? View.GONE : View.VISIBLE);
        foot.setVisibility(tab == 0 ? View.VISIBLE : View.GONE);
        if (tab != 0) lists.show(tab);
        heads();
    }
    private List<String> ids() { List<String> l = new ArrayList<>(); for (EdConfig.Page p : s.cfg.pages) l.add(p.id); return l; }
    void pageChanged() { grid.reveal(s.pages.currentPage()); grid.invalidate(); if (tab == 2) lists.post(() -> { if (tab == 2) lists.show(2); }); }
    private void again() { if (s.pagesPanel == this) { grid.thumbs.remove(s.page().id); grid.invalidate(); } }
    private final Runnable late = this::again;
    void changed() { s.removeCallbacks(late); s.postDelayed(late, 900); }

    private void heads() {
        head.removeAllViews();
        foot.removeAllViews();
        boolean narrow = !wide && !ui.phone();
        TextView t = ui.text(tab == 1 ? "Open" : tab == 2 ? "Contents" : selecting ? (chosen.isEmpty() ? "Choose" : "" + chosen.size()) : flagged ? "Flagged" : "Pages", 16, ui.ink);
        t.setTypeface(Ui.MEDIUM);
        t.setPadding(ui.px(14), 0, 0, 0);
        head.addView(t, ui.grow(-2));
        if (selecting) {
            if (!narrow) head.addView(ui.chip("All", false, () -> { if (chosen.size() == ids().size()) chosen.clear(); else chosen.addAll(ids()); heads(); grid.invalidate(); }), ui.m(ui.size(-2, 34), 0, 0, 6, 0));
            head.addView(ui.chip("Done", true, () -> { selecting = false; chosen.clear(); heads(); grid.invalidate(); }), ui.m(ui.size(-2, 34), 0, 0, 8, 0));
        } else if (tab != 0) {
            head.addView(ui.icon("x", "Close pages", 18, ui.ink, this::close), ui.size(38, 44));
        } else {
            if (!ui.phone()) head.addView(ui.icon(wide ? "panel-left" : "layout-grid", wide ? "Beside the page" : "All pages", 18, ui.ink, () -> { wide = !wide; s.layoutBars(); heads(); grid.post(() -> { grid.layoutCells(); grid.reveal(s.pages.currentPage()); }); }), ui.size(38, 44));
            View f = ui.icon("flag", "Flagged pages only", 18, flagged ? ui.accent : ui.ink, () -> { flagged = !flagged; heads(); grid.layoutCells(); });
            head.addView(f, ui.size(34, 44));
            head.addView(ui.icon("x", "Close pages", 18, ui.ink, this::close), ui.size(38, 44));
        }
        if (selecting) {
            boolean none = chosen.isEmpty();
            String[][] a = {{"copy", "Copy pages"}, {"flag", "Flag pages"}, {"share", "Export pages"}, {"trash-2", "Delete pages"}};
            for (String[] k : a) {
                View b = ui.icon(k[0], k[1], 19, k[0].equals("trash-2") ? ui.red : ui.ink, () -> { if (!chosen.isEmpty()) act(k[0]); });
                if (none) b.setAlpha(0.35f);
                foot.addView(b, ui.grow(46));
            }
        } else {
            View add = ui.icon("plus", "Add pages", 20, ui.ink, null);
            add.setOnClickListener(v -> new AddPages(s).open());
            foot.addView(add, ui.grow(46));
            foot.addView(ui.icon("circle-check", "Choose pages", 19, ui.ink, () -> { selecting = true; heads(); grid.invalidate(); }), ui.grow(46));
            View m = ui.icon("ellipsis", "This page", 19, ui.ink, null);
            m.setOnClickListener(v -> menu(s.pages.currentPage(), m));
            foot.addView(m, ui.grow(46));
        }
    }
    private JSONArray picked() { JSONArray a = new JSONArray(); for (String i : ids()) if (chosen.contains(i)) a.put(i); return a; }
    private void act(String k) {
        JSONArray l = picked();
        switch (k) {
            case "copy": s.cmd("pages-copy", "pageIds", l); break;
            case "flag": s.cmd("pages-flag", "pageIds", l); break;
            case "share": ExportSheet.open(s, l); return;
            default: if (l.length() >= s.cfg.pages.size()) { ui.toast("A notebook keeps at least one page"); return; } s.cmd("pages-delete", "pageIds", l);
        }
        selecting = false;
        chosen.clear();
        heads();
        grid.invalidate();
    }

    /** one page's menu */
    void menu(int i, View at) {
        List<Ui.Item> l = items(s, i);
        if (at != null) ui.menu(at, "Page " + (i + 1), l, 270);
    }
    /** ••• on a page: the iPad's page menu, then what else can be done here */
    static List<Ui.Item> items(EditorScreen s, int i) {
        EdConfig.Page p = s.cfg.pages.get(i);
        int n = s.cfg.pages.size();
        List<Ui.Item> l = new ArrayList<>();
        l.add(new Ui.Item("copy", "Copy page", () -> s.cmd("pages-copy", "pageIds", new JSONArray().put(p.id))));
        l.add(new Ui.Item("files", "Duplicate", () -> s.cmd("page-duplicate", "pageId", p.id)));
        l.add(new Ui.Item("rotate-cw", "Rotate", () -> s.cmd("page-rotate", "pageId", p.id)));
        if (!"pdf".equals(p.kind)) l.add(new Ui.Item("layout-template", "Change template", () -> paper(s, p)));
        l.add(Ui.LINE);
        l.add(new Ui.Item("flag", p.flagged ? "Unflag" : "Flag", () -> s.cmd("page-flag", "pageId", p.id)));
        l.add(new Ui.Item("history", "Review later", () -> s.cmd("review-page", "pageId", p.id)));
        l.add(new Ui.Item("share", "Export page…", () -> ExportSheet.open(s, new JSONArray().put(p.id))));
        l.add(Ui.LINE);
        l.add(new Ui.Item("trash-2", "Delete page", () -> {
            int on = s.model.on(p.owner).size();
            s.ui.confirm("Remove page " + (i + 1) + "?", (on > 0 ? "Its " + on + " item" + (on == 1 ? "" : "s") + " will be deleted. " : "") + "The original PDF file is not changed.", "Remove page", true, () -> s.cmd("page-delete", "pageId", p.id));
        }).danger().off(n < 2));
        l.add(Ui.LINE);
        l.add(new Ui.Item("file-plus", "Add pages…", () -> { s.pages.goTo(i, false); s.post(() -> new AddPages(s).open()); }));
        l.add(new Ui.Item("clipboard-paste", "Paste page after this one", () -> s.cmd("pages-paste", "pageId", p.id)).off(s.cfg.pageClip == 0));
        l.add(new Ui.Item("arrow-up", "Move page up", () -> s.cmd("page-move", "pageId", p.id, "to", i - 1)).off(i == 0));
        l.add(new Ui.Item("arrow-down", "Move page down", () -> s.cmd("page-move", "pageId", p.id, "to", i + 1)).off(i >= n - 1));
        l.add(new Ui.Item("eraser", "Clear page", () -> { s.pages.goTo(i, false); s.post(() -> s.clearPage(false)); }));
        return l;
    }
    static void paper(EditorScreen s, EdConfig.Page p) {
        LinearLayout c = s.ui.col();
        c.setPadding(s.ui.px(20), 0, s.ui.px(20), s.ui.px(20));
        Ui.Pop[] pop = new Ui.Pop[1];
        c.addView(AddPages.papers(s, p.template, false, k -> { pop[0].close(); s.cmd("page-template", "pageId", p.id, "template", k); }));
        pop[0] = s.ui.sheet("Paper for this page", c, 460, 0);
    }

    // MARK: the thumbnails

    @SuppressLint("ViewConstructor")
    private final class Grid extends View {
        final LinkedHashMap<String, Bitmap> thumbs = new LinkedHashMap<>(32, 0.75f, true);
        private final List<Integer> show = new ArrayList<>();
        private final Map<Integer, RectF> cells = new HashMap<>();
        private float total, scroll;
        private int dragging = -1, dropAt = -1;
        private float dragX, dragY;
        private final OverScroller sc = new OverScroller(s.getContext());
        private final Paint p = new Paint(Paint.ANTI_ALIAS_FLAG | Paint.FILTER_BITMAP_FLAG);
        private final Set<String> asked = new HashSet<>();
        private final GestureDetector g;

        Grid() {
            super(s.getContext());
            setContentDescription("Pages");
            g = new GestureDetector(s.getContext(), new GestureDetector.SimpleOnGestureListener() {
                @Override public boolean onDown(MotionEvent e) { sc.forceFinished(true); return true; }
                @Override public boolean onScroll(MotionEvent a, MotionEvent b, float dx, float dy) { scroll += dy; clamp(); invalidate(); return true; }
                @Override public boolean onFling(MotionEvent a, MotionEvent b, float vx, float vy) { sc.fling(0, (int) scroll, 0, (int) -vy, 0, 0, 0, (int) Math.max(0, total - getHeight())); postInvalidateOnAnimation(); return true; }
                @Override public boolean onSingleTapUp(MotionEvent e) {
                    int i = at(e.getX(), e.getY());
                    if (i < 0) return true;
                    String id = s.cfg.pages.get(i).id;
                    if (selecting) { if (!chosen.remove(id)) chosen.add(id); heads(); invalidate(); return true; }
                    RectF r = cells.get(i);
                    if (e.getY() + scroll > r.bottom) { menuAt(i); return true; }
                    s.pages.goTo(i, true);
                    if (wide || ui.phone()) close();
                    return true;
                }
                @Override public void onLongPress(MotionEvent e) {
                    int i = at(e.getX(), e.getY());
                    if (i < 0 || flagged) return;
                    performHapticFeedback(HapticFeedbackConstants.LONG_PRESS);
                    dragging = i; dropAt = i; dragX = e.getX(); dragY = e.getY();
                    movedAway = false;
                    getParent().requestDisallowInterceptTouchEvent(true);
                    invalidate();
                }
            });
        }
        android.graphics.RectF cellForTest(int i) { if (i >= cells.size()) return null; android.graphics.RectF r = new android.graphics.RectF(cells.get(i)); r.offset(0, -scroll); return r; }
        private boolean movedAway;
        private void menuAt(int i) {
            int[] a = new int[2], r = new int[2];
            getLocationInWindow(a); s.getLocationInWindow(r);
            RectF c = cells.get(i);
            ui.menuAt(a[0] - r[0] + c.centerX(), a[1] - r[1] + c.bottom - scroll, "Page " + (i + 1), items(s, i));
        }
        int cols() { float w = getWidth() / ui.dp; return Math.max(1, (int) (w / (ui.phone() ? 124 : 176))); }
        void layoutCells() {
            cells.clear();
            show.clear();
            for (int i = 0; i < s.cfg.pages.size(); i++) if (!flagged || s.cfg.pages.get(i).flagged) show.add(i);
            int n = cols();
            float gap = ui.px(14), w = (getWidth() - gap * (n + 1)) / n, y = ui.px(6), rh = 0;
            for (int k = 0; k < show.size(); k++) {
                EdConfig.Page q = s.cfg.pages.get(show.get(k));
                float h = (float) Math.min(w * q.h / q.w, w * 1.6);
                if (k % n == 0 && k > 0) { y += rh + ui.px(26); rh = 0; }
                float x = gap + (k % n) * (w + gap);
                cells.put(show.get(k), new RectF(x, y, x + w, y + h));
                rh = Math.max(rh, h);
            }
            total = y + rh + ui.px(34);
            clamp();
            invalidate();
        }
        @Override protected void onSizeChanged(int w, int h, int ow, int oh) { if (w != ow) thumbs.clear(); layoutCells(); }
        private void clamp() { scroll = Math.max(0, Math.min(Math.max(0, total - getHeight()), scroll)); }
        void reveal(int i) {
            RectF r = cells.get(i);
            if (r == null || dragging >= 0 || getHeight() == 0) return;
            if (r.top < scroll || r.bottom + ui.px(26) > scroll + getHeight()) { scroll = r.centerY() - getHeight() / 2f; clamp(); invalidate(); }
        }
        private int at(float x, float y) { for (int i : show) { RectF r = cells.get(i); if (x >= r.left - ui.px(6) && x <= r.right + ui.px(6) && y + scroll >= r.top && y + scroll <= r.bottom + ui.px(26)) return i; } return -1; }
        void redrawMissing() { asked.clear(); for (EdConfig.Page q : s.cfg.pages) if ("pdf".equals(q.kind) && half.remove(q.id)) thumbs.remove(q.id); invalidate(); }
        private final Set<String> half = new HashSet<>();

        @Override public void computeScroll() { if (sc.computeScrollOffset()) { scroll = sc.getCurrY(); clamp(); postInvalidateOnAnimation(); } }
        @Override protected void onDraw(Canvas c) {
            int now = s.pages.currentPage();
            c.save();
            c.translate(0, -scroll);
            for (int i : show) {
                RectF r = cells.get(i);
                if (r.bottom + ui.px(26) < scroll || r.top > scroll + getHeight()) continue;
                if (i == dragging) { p.setColor(ui.wash(0.12)); p.setStyle(Paint.Style.FILL); c.drawRoundRect(r, ui.px(6), ui.px(6), p); continue; }
                cell(c, i, r, i == now);
            }
            if (dragging >= 0 && movedAway && dropAt >= 0) {
                // where it would land
                RectF r = cells.get(Math.min(dropAt, s.cfg.pages.size() - 1));
                p.setColor(ui.accent); p.setStyle(Paint.Style.FILL);
                boolean after = dropAt > dragging || dropAt >= s.cfg.pages.size();
                if (cols() == 1) { float y = after ? r.bottom + ui.px(24) : r.top - ui.px(4); c.drawRoundRect(r.left, y - ui.px(1.5), r.right, y + ui.px(1.5), 4, 4, p); }
                else { float x = after ? r.right + ui.px(7) : r.left - ui.px(7); c.drawRoundRect(x - ui.px(1.5), r.top, x + ui.px(1.5), r.bottom, 4, 4, p); }
            }
            c.restore();
            if (dragging >= 0) {
                RectF r = new RectF(cells.get(dragging));
                r.offsetTo(dragX - r.width() / 2, dragY - r.height() / 2);
                p.setAlpha(255);
                c.saveLayerAlpha(null, 220);
                cell(c, dragging, r, true);
                c.restore();
            }
        }
        private void cell(Canvas c, int i, RectF r, boolean on) {
            EdConfig.Page q = s.cfg.pages.get(i);
            Bitmap b = thumbs.get(q.id);
            p.setStyle(Paint.Style.FILL);
            if (b == null) {
                p.setColor(s.pages.paperColor());
                c.drawRoundRect(r, ui.px(4), ui.px(4), p);
                if (asked.add(q.id)) post(() -> {
                    asked.remove(q.id);
                    if (s.pagesPanel != PagesPanel.this || thumbs.containsKey(q.id)) return;
                    if (!s.pages.pdfReady(q)) half.add(q.id);
                    try { thumbs.put(q.id, s.pages.thumb(q, Math.max(60, Math.min(420, (int) r.width())))); } catch (OutOfMemoryError ignored) { thumbs.clear(); }
                    while (thumbs.size() > 90) thumbs.remove(thumbs.keySet().iterator().next());
                    invalidate();
                });
            } else { p.setColor(Color.BLACK); c.drawBitmap(b, null, r, p); }
            p.setStyle(Paint.Style.STROKE);
            boolean pick = selecting && chosen.contains(q.id);
            p.setStrokeWidth(on || pick ? ui.px(2.6) : Math.max(1, ui.px(0.8)));
            p.setColor(on || pick ? ui.accent : ui.line);
            c.drawRoundRect(r, ui.px(4), ui.px(4), p);
            p.setStyle(Paint.Style.FILL);
            p.setColor(on ? ui.ink : ui.soft);
            p.setTextSize(ui.px(12));
            p.setTypeface(on ? Ui.MEDIUM : null);
            String t = (i + 1) + (selecting ? "" : "  ···");
            c.drawText(t, r.centerX() - p.measureText(t) / 2, r.bottom + ui.px(17), p);
            if (q.flagged) { Icon f = new Icon("flag", ui.px(15), ui.red); f.setBounds((int) r.right - ui.px(22), (int) r.top + ui.px(6), (int) r.right - ui.px(7), (int) r.top + ui.px(21)); f.draw(c); }
            if (selecting) {
                float x = r.left + ui.px(16), y = r.top + ui.px(16);
                p.setColor(pick ? ui.accent : Color.argb(200, 255, 255, 255)); c.drawCircle(x, y, ui.px(10), p);
                p.setStyle(Paint.Style.STROKE); p.setStrokeWidth(ui.px(1.4)); p.setColor(pick ? ui.accent : Color.GRAY); c.drawCircle(x, y, ui.px(10), p);
                if (pick) { Icon k = new Icon("check", ui.px(13), ui.onAccent); k.setBounds((int) x - ui.px(7), (int) y - ui.px(7), (int) x + ui.px(7), (int) y + ui.px(7)); k.draw(c); }
            }
        }
        @SuppressLint("ClickableViewAccessibility")
        @Override public boolean onTouchEvent(MotionEvent e) {
            if (dragging >= 0) {
                int a = e.getActionMasked();
                if (a == MotionEvent.ACTION_MOVE) {
                    if (Math.hypot(e.getX() - dragX, e.getY() - dragY) > ui.px(8)) movedAway = true;
                    if (movedAway) { dragX = e.getX(); dragY = e.getY(); }
                    if (dragY < ui.px(50)) { scroll -= ui.px(9); clamp(); } else if (dragY > getHeight() - ui.px(50)) { scroll += ui.px(9); clamp(); }
                    double best = 1e9;
                    for (int i : show) { RectF r = cells.get(i); double d = Math.hypot(r.centerX() - dragX, r.centerY() - scroll - dragY); if (d < best) { best = d; dropAt = i; } }
                    invalidate();
                } else if (a == MotionEvent.ACTION_UP || a == MotionEvent.ACTION_CANCEL) {
                    int from = dragging, to = dropAt;
                    dragging = -1;
                    if (a == MotionEvent.ACTION_UP) { if (!movedAway) menuAt(from); else if (to != from && to >= 0) s.cmd("page-move", "pageId", s.cfg.pages.get(from).id, "to", to); }
                    invalidate();
                }
                return true;
            }
            return g.onTouchEvent(e);
        }
    }
    void wideForTest() { wide = true; s.layoutBars(); heads(); grid.layoutCells(); }
    /** self-test: where a page's picture is in the list, and how many are chosen */
    View gridForTest() { return grid; }
    float[] cellForTest(int i) { android.graphics.RectF r = grid.cellForTest(i); return r == null ? null : new float[] {r.centerX(), r.centerY()}; }
    int chosenForTest() { return chosen.size(); }
    void selectForTest() { selecting = true; chosen.add(s.cfg.pages.get(0).id); heads(); grid.invalidate(); }
}
