package com.ponpaul.orbit.nativeplugin.editor;

import android.annotation.SuppressLint;
import android.content.SharedPreferences;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.RectF;
import android.view.Gravity;
import android.view.HapticFeedbackConstants;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewConfiguration;
import android.view.ViewGroup;
import android.widget.FrameLayout;
import android.widget.HorizontalScrollView;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import org.json.JSONArray;
import org.json.JSONObject;

/** the tool bar: your tools in your order, then the colours, sizes and settings of the one in use, then undo / redo.
 *  Drag it by its grip to any side of the screen, or shrink it to a button that floats wherever you put it. */
@SuppressLint("ViewConstructor")
final class ToolBar extends FrameLayout {
    private final EditorScreen s;
    private final Ui ui;
    private final EdConfig cfg;
    String side;
    boolean mini;
    private final SharedPreferences prefs;
    /** two rows: tools, and what the tool in use can do (narrow screens) */
    private boolean two;
    private View undo, redo;
    private LinearLayout tools;
    /** what the tool in use can do */
    LinearLayout opts;
    private ViewGroup toolScroll, optScroll;
    private int toolAt, optAt;
    private String optsFor = "";

    static final String[][] ALL = {{"select", "Select", "lasso"}, {"hand", "Pan", "hand"}, {"pen", "Pen", "pen-tool"}, {"pencil", "Pencil", "pencil"}, {"highlighter", "Highlighter", "highlighter"}, {"eraser", "Eraser", "eraser"},
        {"text", "Text", "type"}, {"shape", "Shapes", "shapes"}, {"underline", "Underline", "underline"}, {"tape", "Washi tape", "bandage"}, {"laser", "Laser pointer", "wand-sparkles"}, {"record", "Record audio", "mic"},
        {"image", "Image", "image-plus"}, {"sticker", "Stickers & GIFs", "sticker"}, {"ruler", "Ruler", "ruler"}, {"insert", "Insert", "plus"}, {"connector", "Connector", "spline"}};
    /** tools that can't be taken off the toolbar */
    static boolean stays(String k) { return k.equals("pen") || k.equals("eraser") || k.equals("select"); }
    static String[] info(String k) { for (String[] a : ALL) if (a[0].equals(k)) return a; return null; }

    ToolBar(EditorScreen s) {
        super(s.getContext());
        this.s = s; ui = s.ui; cfg = s.cfg;
        prefs = getContext().getSharedPreferences("orbit", 0);
        side = cfg.toolbarSide;
        mini = prefs.getBoolean("bar-mini", false);
        setClipChildren(false);
        setClipToPadding(false);
    }

    boolean vertical() { return side.equals("left") || side.equals("right"); }

    /** the tools in use, in order */
    List<String> items() {
        List<String> l = new ArrayList<>();
        for (int i = 0; i < cfg.toolbar.length(); i++) if (info(cfg.toolbar.optString(i)) != null) l.add(cfg.toolbar.optString(i));
        if (l.isEmpty()) for (String[] a : ALL) l.add(a[0]);
        // tools that came later: beside the shapes, once
        if (!prefs.getBoolean("bar-added-1", false)) {
            int at = l.indexOf("shape") + 1;
            for (String k : new String[] {"tape", "underline"}) if (!l.contains(k)) l.add(at > 0 ? at : l.size(), k);
            save(l);
            prefs.edit().putBoolean("bar-added-1", true).apply();
        }
        return l;
    }
    void save(List<String> l) { cfg.toolbar = new JSONArray(l); }

    // MARK: building

    void build() {
        if (toolScroll != null) toolAt = vertical() ? toolScroll.getScrollY() : toolScroll.getScrollX();
        String now = s.pages.tool + side + two;
        if (optScroll != null) optAt = now.equals(optsFor) ? vertical() ? optScroll.getScrollY() : optScroll.getScrollX() : 0;
        optsFor = now;
        removeAllViews();
        setTranslationX(0); setTranslationY(0);
        if (mini) { buildMini(); return; }
        boolean v = vertical(), ph = ui.phone();
        int avail = s.getWidth() > 0 ? s.getWidth() : getResources().getDisplayMetrics().widthPixels;
        List<String> list = items();
        // tools a little closer together when that keeps everything on one line; else two rows
        float room = (avail / ui.dp - 24 - 600) / Math.max(1, list.size()), cell = ph ? 42 : v ? 44 : Math.max(38, Math.min(46, room));
        two = !v && room < 38;
        if (two && !ph) cell = 46;
        tools = strip(v); opts = strip(v);
        for (String k : list) tools.addView(tool(k), cell(cell, 44));
        int seen = cfg.options.optInt("toolbarVisibleTools", 0);
        int window = seen > 0 && seen < list.size() ? ui.px(cell) * Math.max(3, seen) : 0;
        new ToolOptions(s, this).fill(opts, v);
        View grip = grip(v);
        LinearLayout end = strip(v);
        undo = ui.icon("undo-2", "Undo", () -> { s.undo(); });
        redo = ui.icon("redo-2", "Redo", () -> { s.redo(); });
        View set = ui.icon("sliders-horizontal", "Toolbar settings", null);
        set.setOnClickListener(x -> new BarSettings(s, this).open(set));
        end.addView(undo, cell(ph ? 40 : 42, 44));
        end.addView(redo, cell(ph ? 40 : 42, 44));
        end.addView(set, cell(ph ? 40 : 42, 44));
        if (two) {
            LinearLayout col = ui.col();
            LinearLayout a = row(grip, toolScroll = scroll(tools, false), null), b = row(null, optScroll = scroll(opts, false), end);
            // the row nearest the page: colours
            boolean top = side.equals("top");
            col.addView(top ? a : b, new LinearLayout.LayoutParams(-1, ui.px(48)));
            col.addView(top ? b : a, ui.m(new LinearLayout.LayoutParams(-1, ui.px(48)), 0, 6, 0, 0));
            col.setClipChildren(false);
            if (window > 0) narrow(toolScroll, window, false);
            addView(col, new LayoutParams(-1, -2));
        } else {
            LinearLayout in = strip(v);
            if (window > 0) in.addView(scroll(tools, v), v ? new LinearLayout.LayoutParams(-1, window) : new LinearLayout.LayoutParams(window, -1));
            else in.addView(tools);
            in.addView(line(v));
            in.addView(opts);
            optScroll = null;
            LinearLayout one = row(grip, toolScroll = scroll(in, v), end);
            addView(one, v ? new LayoutParams(ui.px(54), -1) : new LayoutParams(-1, ui.px(52)));
        }
        Chrome.paint(this, s.chrome.toolbarInk(), ui.ink);
        toolScroll.post(() -> { if (toolScroll == null) return; if (vertical()) toolScroll.scrollTo(0, toolAt); else toolScroll.scrollTo(toolAt, 0); if (optScroll != null) optScroll.scrollTo(optAt, 0); });
        updateUndo();
    }

    /** only so many tools in view: the rest scroll inside */
    private void narrow(View scroll, int width, boolean v) {
        LinearLayout.LayoutParams p = (LinearLayout.LayoutParams) scroll.getLayoutParams();
        p.width = width; p.weight = 0;
        LinearLayout row = (LinearLayout) scroll.getParent();
        row.addView(new View(getContext()), row.indexOfChild(scroll) + 1, new LinearLayout.LayoutParams(0, 1, 1));
    }
    private LinearLayout strip(boolean v) {
        LinearLayout l = v ? ui.col() : ui.row();
        l.setGravity(v ? Gravity.CENTER_HORIZONTAL : Gravity.CENTER_VERTICAL);
        return l;
    }
    LinearLayout.LayoutParams cell(double along, double across) { return vertical() ? ui.size(across, along) : ui.size(along, across); }
    View line(boolean v) {
        FrameLayout f = new FrameLayout(getContext());
        View x = new View(getContext());
        x.setBackgroundColor(ui.line);
        f.addView(x, v ? new LayoutParams(ui.px(28), Math.max(1, ui.px(1)), Gravity.CENTER) : new LayoutParams(Math.max(1, ui.px(1)), ui.px(28), Gravity.CENTER));
        f.setLayoutParams(v ? ui.size(44, 17) : ui.size(17, 44));
        return f;
    }

    private ViewGroup scroll(LinearLayout in, boolean v) {
        ViewGroup sc;
        if (v) {
            ScrollView x = new ScrollView(getContext());
            x.setVerticalScrollBarEnabled(false);
            x.setVerticalFadingEdgeEnabled(true);
            sc = x;
        } else {
            HorizontalScrollView x = new HorizontalScrollView(getContext());
            x.setHorizontalScrollBarEnabled(false);
            x.setHorizontalFadingEdgeEnabled(true);
            sc = x;
        }
        // more past the edge: it fades out there
        sc.setFadingEdgeLength(ui.px(26));
        sc.setOverScrollMode(OVER_SCROLL_NEVER);
        sc.addView(in, v ? new LayoutParams(-1, -2) : new LayoutParams(-2, -1));
        return sc;
    }

    private LinearLayout row(View grip, View scroll, View end) {
        boolean v = vertical();
        LinearLayout l = strip(v);
        Integer fill = s.chrome.toolbarFill();
        l.setBackground(ui.round(fill != null ? fill : 0, 18, fill != null));
        l.setElevation(fill != null ? ui.px(5) : 0);
        l.setClipToOutline(true);
        l.setClickable(true);
        if (grip != null) l.addView(grip, v ? ui.size(-1, 26) : ui.size(26, -1)); else l.addView(new View(getContext()), cell(8, 8));
        l.addView(scroll, v ? new LinearLayout.LayoutParams(-1, -2, 1) : new LinearLayout.LayoutParams(0, -1, 1));
        if (end != null) { l.addView(line(v)); l.addView(end); }
        l.addView(new View(getContext()), cell(6, 6));
        return l;
    }

    private View tool(String k) {
        String[] a = info(k);
        String t = s.pages.tool, icon = a[2], name = a[1];
        boolean on = isOn(k);
        if (k.equals("select") && s.pages.boxSelect()) icon = "square-dashed-mouse-pointer";
        if (k.equals("pen")) icon = WriteText.on(getContext()) ? "text-cursor-input" : penIcon(cfg.penType);
        if (k.equals("pen") && WriteText.on(getContext())) name = "Pen: Write to text";
        if (k.equals("record") && s.recording) icon = "square-stop";
        FrameLayout f = ui.icon(icon, name + (on && !k.equals("hand") ? " (tap again for options)" : ""), 21, k.equals("record") && s.recording ? ui.red : ui.ink, null);
        if (k.equals("record") && s.recording) ((Icon) f.getChildAt(0).getBackground()).keep = true;
        ui.lit(f, on);
        f.setSelected(on);
        f.setTag(k);
        // the pen's colour under its icon
        EdConfig.InkOpt o = on ? cfg.ink.get(t) : null;
        if (o != null) {
            View c = new View(getContext());
            c.setBackground(ui.round(NotebookView.parseColor(o.color, 1), 2, false));
            f.addView(c, ui2(16, 3));
        }
        f.setOnClickListener(v -> tap(k, v));
        hold(k, f);
        return f;
    }
    private LayoutParams ui2(double w, double h) { LayoutParams p = new LayoutParams(ui.px(w), ui.px(h), Gravity.BOTTOM | Gravity.CENTER_HORIZONTAL); p.bottomMargin = ui.px(4); return p; }

    /** hold a pen for its settings; hold any other tool (and drag) to move the whole toolbar */
    @SuppressLint("ClickableViewAccessibility")
    private void hold(String k, View f) {
        if (k.equals("pen") || k.equals("pencil") || k.equals("highlighter")) {
            f.setOnLongClickListener(v -> {
                v.performHapticFeedback(HapticFeedbackConstants.LONG_PRESS);
                String t = k.equals("pen") ? cfg.penType : k;
                if (!s.pages.tool.equals(t)) s.setTool(t);
                View now = findToolButton(k);
                new ToolPanels(s).pen(now != null ? now : this, t);
                return true;
            });
            return;
        }
        Drag drag = new Drag(false);
        boolean[] held = {false};
        f.setOnLongClickListener(v -> { held[0] = true; v.performHapticFeedback(HapticFeedbackConstants.LONG_PRESS); v.getParent().requestDisallowInterceptTouchEvent(true); return true; });
        f.setOnTouchListener((v, e) -> {
            if (e.getActionMasked() == MotionEvent.ACTION_DOWN) { held[0] = false; drag.down(e); return false; }
            if (!held[0]) return false;
            if (e.getActionMasked() == MotionEvent.ACTION_MOVE) drag.moveTo(v, e);
            else if (e.getActionMasked() == MotionEvent.ACTION_UP || e.getActionMasked() == MotionEvent.ACTION_CANCEL) { drag.end(v, e); v.setPressed(false); return true; }
            return false;
        });
    }
    private View findToolButton(String k) {
        if (tools == null) return null;
        for (int i = 0; i < tools.getChildCount(); i++) {
            View c = tools.getChildAt(i);
            String d = String.valueOf(c.getContentDescription());
            String[] a = info(k);
            if (a != null && (d.equals(a[1]) || d.startsWith(a[1] + " ("))) return c;
        }
        return null;
    }

    static String penIcon(String pen) {
        switch (pen) { case "brush": return "paintbrush"; case "pen": return "pen-line"; case "ballpoint": return "pencil-line"; default: return "pen-tool"; }
    }
    static boolean isPen(String t) { return Arrays.asList(EdConfig.PENS).contains(t); }

    boolean isOn(String k) {
        String t = s.pages.tool;
        switch (k) {
            case "select": return t.equals("lasso");
            case "pen": return isPen(t);
            case "ruler": return s.pages.ruler != null;
            case "record": return s.recording;
            default: return t.equals(k);
        }
    }

    void tap(String k, View v) {
        ToolPanels p = new ToolPanels(s);
        boolean on = isOn(k);
        switch (k) {
            case "image": s.pictures.menu(v); return;
            case "sticker": s.openStickers(); return;
            case "insert": s.openInsert(v); return;
            case "record": s.toggleRecording(); return;
            case "ruler": s.toggleRuler(); return;
            case "select": if (on) p.select(v); else s.setTool("lasso"); return;
            case "pen": if (on) p.pen(v, cfg.penType); else s.setTool(cfg.penType); return;
            case "pencil": case "highlighter": if (on) p.pen(v, k); else s.setTool(k); return;
            case "eraser": if (on) p.eraser(v); else s.setTool(k); return;
            case "text": if (on) p.text(v); else s.setTool(k); return;
            case "shape": if (on) p.shape(v); else s.setTool(k); return;
            case "underline": if (on) p.underline(v); else s.setTool(k); return;
            case "tape": if (on) p.tape(v); else s.setTool(k); return;
            case "laser": if (on) p.laser(v); else s.setTool(k); return;
            case "connector": if (on) p.connector(v); else { s.setTool(k); s.hintOnce("connector", "Tap one item, then another, to join them"); } return;
            default: s.setTool(k);
        }
    }

    void updateUndo() {
        if (undo == null) return;
        undo.setAlpha(s.model.canUndo() ? 1f : 0.28f);
        redo.setAlpha(s.model.canRedo() ? 1f : 0.28f);
    }

    // MARK: its place

    /** where it sits, and how much room it takes from the pages */
    void place() {
        LayoutParams lp;
        int top = s.topBarBottom(), g = ui.px(ui.phone() ? 8 : 12);
        if (mini) {
            lp = new LayoutParams(ui.px(56), ui.px(56), Gravity.TOP | Gravity.START);
            int W = s.getWidth(), H = s.getHeight();
            lp.leftMargin = (int) (prefs.getFloat("bar-mini-x", 0.93f) * Math.max(0, W - ui.px(56)));
            lp.topMargin = Math.max(top, (int) (prefs.getFloat("bar-mini-y", 0.2f) * Math.max(0, H - ui.px(56))));
        } else if (vertical()) {
            // as tall as its tools need, in the middle of the room between the top row and the bottom
            int room = Math.max(ui.px(200), s.getHeight() - top - s.navBottom - ui.px(16));
            measure(MeasureSpec.makeMeasureSpec(ui.px(54), MeasureSpec.EXACTLY), MeasureSpec.makeMeasureSpec(0, MeasureSpec.UNSPECIFIED));
            int h = Math.min(room, getMeasuredHeight());
            lp = new LayoutParams(ui.px(54), h, (side.equals("left") ? Gravity.LEFT : Gravity.RIGHT) | Gravity.TOP);
            lp.setMargins(ui.px(8) + s.leftInsetPx, top + ui.px(8) + Math.max(0, (room - h) / 2), ui.px(8) + s.rightInsetPx, 0);
        } else {
            lp = new LayoutParams(-1, -2, side.equals("top") ? Gravity.TOP : Gravity.BOTTOM);
            lp.setMargins(g, top + ui.px(8), g, s.navBottom + ui.px(8));
        }
        setLayoutParams(lp);
    }
    int size() { return mini ? 0 : vertical() ? ui.px(62) : two ? ui.px(102 + 8) : ui.px(52 + 8); }

    void move(String to) {
        side = to;
        mini = false;
        cfg.toolbarSide = to;
        prefs.edit().putBoolean("bar-moved", true).putBoolean("bar-mini", false).apply();
        s.cmd("toolbar-side", "side", to);
        s.layoutBars();
        appear();
    }
    void shrink(boolean on) {
        mini = on;
        prefs.edit().putBoolean("bar-mini", on).apply();
        s.layoutBars();
        appear();
    }
    private void appear() {
        setAlpha(0.2f); setScaleX(0.96f); setScaleY(0.96f);
        animate().alpha(1).scaleX(1).scaleY(1).setDuration(200).setInterpolator(Ui.EASE).start();
    }

    // MARK: the grip: drag to a side, tap for the choices

    private Hint hintView;
    private View grip(boolean v) {
        View h = new View(getContext()) {
            final Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
            @Override protected void onDraw(Canvas c) {
                p.setColor(Chrome.alpha(s.chrome.toolbarInk(), 0.55));
                float cx = getWidth() / 2f, cy = getHeight() / 2f, d = ui.px(5), r = ui.px(1.6);
                for (int i = -1; i <= 1; i++) for (int j = 0; j < 2; j++) { float a = i * d * 1.25f, b = (j - 0.5f) * d * 1.2f; if (v) c.drawCircle(cx + a, cy + b, r, p); else c.drawCircle(cx + b, cy + a, r, p); }
            }
        };
        h.setContentDescription("Move the toolbar (drag, or tap for places)");
        h.setOnTouchListener(new Drag(false));
        h.setOnClickListener(x -> placesMenu(h));
        return h;
    }
    void placesMenu(View at) {
        List<Ui.Item> l = new ArrayList<>();
        for (String[] a : new String[][] {{"top", "Top", "panel-top"}, {"bottom", "Bottom", "panel-bottom"}, {"left", "Left", "panel-left"}, {"right", "Right", "panel-right"}})
            l.add(new Ui.Item(a[2], a[1], () -> move(a[0])).on(!mini && side.equals(a[0])));
        l.add(Ui.LINE);
        l.add(new Ui.Item("minimize-2", "Minimise toolbar", () -> shrink(true)));
        l.add(new Ui.Item("sliders-horizontal", "Customise…", () -> new BarSettings(s, this).open(at)));
        ui.menu(at, "Toolbar", l, 260);
    }

    private final class Drag implements OnTouchListener {
        final boolean floating;
        float x0, y0;
        boolean moving, held;
        private Runnable press;
        Drag(boolean floating) { this.floating = floating; }
        void down(MotionEvent e) { x0 = e.getRawX(); y0 = e.getRawY(); moving = false; held = false; }
        void moveTo(View v, MotionEvent e) {
            float dx = e.getRawX() - x0, dy = e.getRawY() - y0;
            if (!moving && Math.hypot(dx, dy) > ViewConfiguration.get(getContext()).getScaledTouchSlop()) {
                moving = true;
                if (press != null) v.removeCallbacks(press);
                if (!floating) { hintView = new Hint(); s.addView(hintView, s.indexOfChild(ToolBar.this), new LayoutParams(-1, -1)); animate().alpha(0.85f).scaleX(0.97f).scaleY(0.97f).setDuration(120).start(); }
            }
            if (moving) {
                setTranslationX(dx); setTranslationY(dy);
                if (hintView != null) hintView.at(near(e));
            }
        }
        void end(View v, MotionEvent e) {
            if (press != null) v.removeCallbacks(press);
            if (hintView != null) { s.removeView(hintView); hintView = null; }
            if (!moving) return;
            moving = false;
            if (floating) {
                float W = Math.max(1, s.getWidth() - getWidth()), H = Math.max(1, s.getHeight() - getHeight());
                prefs.edit().putFloat("bar-mini-x", Math.max(0, Math.min(1, getX() / W))).putFloat("bar-mini-y", Math.max(0, Math.min(1, getY() / H))).apply();
                setTranslationX(0); setTranslationY(0);
                place();
            } else {
                performHapticFeedback(HapticFeedbackConstants.CONTEXT_CLICK);
                move(near(e));
            }
        }
        @SuppressLint("ClickableViewAccessibility")
        @Override public boolean onTouch(View v, MotionEvent e) {
            switch (e.getActionMasked()) {
                case MotionEvent.ACTION_DOWN:
                    down(e);
                    v.getParent().requestDisallowInterceptTouchEvent(true);
                    // the floating button: hold it to switch tools
                    if (floating) v.postDelayed(press = () -> { held = true; v.performHapticFeedback(HapticFeedbackConstants.LONG_PRESS); v.performLongClick(); }, ViewConfiguration.getLongPressTimeout());
                    return true;
                case MotionEvent.ACTION_MOVE: if (!held) moveTo(v, e); return true;
                case MotionEvent.ACTION_UP: case MotionEvent.ACTION_CANCEL: {
                    boolean tap = !moving && !held && e.getActionMasked() == MotionEvent.ACTION_UP;
                    end(v, e);
                    if (tap) v.performClick();
                    return true;
                }
                default: return true;
            }
        }
        private String near(MotionEvent e) {
            int[] o = new int[2];
            s.getLocationOnScreen(o);
            return nearest((e.getRawX() - o[0]) / s.getWidth(), (e.getRawY() - o[1]) / s.getHeight());
        }
    }
    /** the side of the screen nearest a point (0…1 across and down) */
    static String nearest(float x, float y) {
        float[] d = {y, 1 - y, x, 1 - x};
        String[] n = {"top", "bottom", "left", "right"};
        int k = 0;
        for (int i = 1; i < 4; i++) if (d[i] < d[k]) k = i;
        return n[k];
    }

    /** where it would land while it's dragged */
    private final class Hint extends View {
        String to = "";
        final Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
        Hint() { super(s.getContext()); }
        void at(String w) { if (!w.equals(to)) { to = w; performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK); invalidate(); } }
        @Override protected void onDraw(Canvas c) {
            float g = ui.px(12), t = s.topBarBottom() + ui.px(8), b = getHeight() - s.keyboardOrNav() - ui.px(8), k = ui.px(54), W = getWidth();
            RectF r = to.equals("top") ? new RectF(g, t, W - g, t + k) : to.equals("bottom") ? new RectF(g, b - k, W - g, b) : to.equals("left") ? new RectF(g, t + k, g + k, b - k) : new RectF(W - g - k, t + k, W - g, b - k);
            p.setStyle(Paint.Style.FILL); p.setColor(ui.wash(0.22)); c.drawRoundRect(r, ui.px(16), ui.px(16), p);
            p.setStyle(Paint.Style.STROKE); p.setStrokeWidth(ui.px(2)); p.setColor(ui.accent); c.drawRoundRect(r, ui.px(16), ui.px(16), p);
        }
    }

    // MARK: small: one floating button with the tool in use

    private void buildMini() {
        String t = s.pages.tool, icon = "pen-tool";
        for (String[] a : ALL) if (isOn(a[0]) && !a[0].equals("ruler") && !a[0].equals("record")) icon = a[0].equals("pen") ? penIcon(cfg.penType) : a[2];
        EdConfig.InkOpt o = cfg.ink.get(t);
        FrameLayout f = ui.icon(icon, "Show the toolbar", 23, ui.ink, null);
        Integer fill = s.chrome.toolbarFill();
        f.setBackground(ui.circle(fill != null ? fill : ui.panel));
        if (fill != null) ((Icon) f.getChildAt(0).getBackground()).setColor(s.chrome.toolbarInk());
        f.setElevation(ui.px(8));
        if (o != null) { View c = new View(getContext()); c.setBackground(ui.round(NotebookView.parseColor(o.color, 1), 2, false)); LayoutParams p = ui2(18, 4); p.bottomMargin = ui.px(9); f.addView(c, p); }
        f.setOnTouchListener(new Drag(true));
        f.setOnClickListener(v -> shrink(false));
        f.setOnLongClickListener(v -> { miniMenu(f); return true; });
        addView(f, new LayoutParams(ui.px(52), ui.px(52), Gravity.CENTER));
        undo = redo = null;
        toolScroll = optScroll = null;
    }

    /** a small tool picker where the S Pen is */
    void quickTools(float x, float y) {
        List<Ui.Item> l = new ArrayList<>();
        for (String[] a : new String[][] {{cfg.penType, "Pen", penIcon(cfg.penType)}, {"pencil", "Pencil", "pencil"}, {"highlighter", "Highlighter", "highlighter"}, {"eraser", "Eraser", "eraser"}, {"lasso", "Lasso", "lasso"}, {"text", "Text", "type"}, {"hand", "Pan", "hand"}})
            l.add(new Ui.Item(a[2], a[1], () -> s.setTool(a[0])).on(s.pages.tool.equals(a[0])));
        s.ui.menuAt(x, y, "Tool", l);
    }
    private void miniMenu(View at) {
        List<Ui.Item> l = new ArrayList<>();
        String t = s.pages.tool;
        for (String[] a : new String[][] {{cfg.penType, "Pen", penIcon(cfg.penType)}, {"pencil", "Pencil", "pencil"}, {"highlighter", "Highlighter", "highlighter"}, {"eraser", "Eraser", "eraser"}, {"lasso", "Lasso", "lasso"}, {"text", "Text", "type"}, {"hand", "Pan", "hand"}})
            l.add(new Ui.Item(a[2], a[1], () -> s.setTool(a[0])).on(t.equals(a[0])));
        l.add(Ui.LINE);
        l.add(new Ui.Item("maximize-2", "Show the toolbar", () -> shrink(false)));
        ui.menu(at, "Tool", l, 240);
    }
}
