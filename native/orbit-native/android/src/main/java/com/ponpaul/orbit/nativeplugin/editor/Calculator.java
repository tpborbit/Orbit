package com.ponpaul.orbit.nativeplugin.editor;

import android.annotation.SuppressLint;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.Typeface;
import android.text.SpannableStringBuilder;
import android.text.Spanned;
import android.text.TextUtils;
import android.text.style.ForegroundColorSpan;
import android.text.style.RelativeSizeSpan;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewGroup;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import org.json.JSONArray;
import org.json.JSONObject;

/** the calculator over the page: a port of EditorCalculator.swift — the same twelve modes and Pharmacy, the same keys
 *  (SHIFT, ALPHA, SETUP, OPTN), drag it by its top, fold it into a pill, resize it from the corner, and put answers,
 *  working, tables and graphs on the page. The grid modes are in CalcForms. */
final class Calculator {
    enum Mode {
        CALCULATE("Calculate", "1", "+−×÷"), COMPLEX("Complex", "2", "i"), BASE_N("Base-N", "3", "0101"), MATRIX("Matrix", "4", "[ ]"),
        VECTOR("Vector", "5", "→"), STATISTICS("Statistics", "6", "x̄"), DISTRIBUTION("Distribution", "7", "∿"), SPREADSHEET("Spreadsheet", "8", "▦"),
        TABLE("Table", "9", "f(x)"), EQUATION("Equation/Func", "A", "x="), INEQUALITY("Inequality", "B", "<"), RATIO("Ratio", "C", "a:b"), PHARMACY("Pharmacy", "D", "℞");
        final String title, key, glyph;
        Mode(String t, String k, String g) { title = t; key = k; glyph = g; }
        boolean isForm() { return ordinal() >= STATISTICS.ordinal(); }
    }
    enum Kind { SHIFT, ALPHA, NAV, INPUT, OP, DEL, CLEAR, EQUALS }
    static final class Key {
        final String main, shift, alpha;
        final Kind kind;
        Key(String m, String s, String a, Kind k) { main = m; shift = s; alpha = a; kind = k; }
    }
    private static Key k(String m) { return new Key(m, null, null, Kind.INPUT); }
    private static Key k(String m, String s) { return new Key(m, s, null, Kind.INPUT); }
    private static Key k(String m, String s, String a) { return new Key(m, s, a, Kind.INPUT); }
    private static Key k(String m, String s, String a, Kind kind) { return new Key(m, s, a, kind); }
    private static Key k(String m, Kind kind) { return new Key(m, null, null, kind); }

    static final Key[][] FUNC_KEYS = {
        {k("SHIFT", Kind.SHIFT), k("ALPHA", Kind.ALPHA), k("◀", Kind.NAV), k("▶", Kind.NAV), k("MENU", "SETUP", null, Kind.NAV), k("OPTN", Kind.NAV)},
        {k("CALC", "SOLVE", "="), k("∫", "d/dx"), k("x⁻¹", "x!"), k("log□", "Σ"), k("□/□", "□□/□"), k("√", "∛")},
        {k("x²", "x³"), k("xʸ", "ˣ√"), k("log", "10ˣ"), k("ln", "eˣ"), k("(−)", "∠", "A"), k("°′″", "FACT", "B")},
        {k("hyp", "Abs", "C"), k("sin", "sin⁻¹", "D"), k("cos", "cos⁻¹", "E"), k("tan", "tan⁻¹", "F"), k("STO", "RCL"), k("ENG", "←", "i")},
        {k("(", "%"), k(")", ",", "X"), k("S⇔D", "a b/c", "Y"), k("M+", "M−", "M"), k("▲", Kind.NAV), k("▼", Kind.NAV)},
    };
    static final Key[][] BASE_KEYS = {
        FUNC_KEYS[0],
        {k("DEC"), k("HEX"), k("BIN"), k("OCT"), k("("), k(")")},
        {k("A"), k("B"), k("C"), k("D"), k("E"), k("F")},
        {k("and"), k("or"), k("xor"), k("xnor"), k("Not"), k("Neg")},
        {k("STO", "RCL"), k("Ans"), k("(−)"), k("▲", Kind.NAV), k("▼", Kind.NAV), k("AC", Kind.CLEAR)},
    };
    static final Key[][] NUM_KEYS = {
        {k("7", "CONST"), k("8", "CONV"), k("9", "RESET"), k("DEL", "INS", null, Kind.DEL), k("AC", Kind.CLEAR)},
        {k("4", "MATRIX"), k("5", "VECTOR"), k("6", "STAT"), k("×", "nPr", null, Kind.OP), k("÷", "nCr", null, Kind.OP)},
        {k("1", "DIST"), k("2", "CMPLX"), k("3", "TABLE"), k("+", "Pol", null, Kind.OP), k("−", "Rec", null, Kind.OP)},
        {k("0", "Rnd"), k(".", "Ran#", "RanInt"), k("×10ˣ", "π", "e"), k("Ans", "DRG▸"), k("=", Kind.EQUALS)},
    };

    private static final int PAPER = Color.rgb(233, 234, 223), INK = Color.rgb(26, 26, 26), NAVY = Color.rgb(47, 62, 82), CREAM = Color.rgb(240, 236, 228);

    final EditorScreen s;
    final Ui ui;
    private static Calculator open;
    Mode mode;
    CalcMath.Setup setup;
    final CalcMath.Env env = new CalcMath.Env();
    final CalcForms forms;
    private boolean shift, alphaOn, hyp, storing, justEvaluated, minimized;
    private final List<String> tokens = new ArrayList<>();
    private int cursor;
    private CalcMath.CVal result;
    private boolean resultExact = true, showDMS, showFact;
    private Integer engShift;
    private String resultNote, hint, errorText;
    private final List<String[]> history = new ArrayList<>();
    private Integer historyAt;
    private int base, baseAns;
    /** CALC / SOLVE asking for a value */
    private static final class Prompt { String name; List<String> rest; boolean solve; }
    private Prompt prompt;
    private final List<String> promptTokens = new ArrayList<>();
    private List<String> calcExpr = new ArrayList<>();
    /** grid modes: what's being typed, and the matrix or vector being filled in */
    final List<String> formBuffer = new ArrayList<>();
    String editingStore;

    FrameLayout box;
    private FrameLayout panel, head, screen, funcGrid, numGrid;
    private ViewGroup pages;
    private TextView title, flags, expr, res, note, pill;
    private View handle, grip, dots, menu;
    private FrameLayout toPage, minButton, closeButton;
    private final List<Object[]> keyViews = new ArrayList<>();
    private Boolean builtBase;
    private int page = 1;
    private float scroll;
    private int fx, fy, fw, fh;
    private boolean pagesScroll;

    Calculator(EditorScreen s) { this.s = s; ui = s.ui; forms = new CalcForms(this); }

    // MARK: opening and closing

    /** ⋯ → Calculator: opens it; again brings it back from the pill, or closes it */
    void open() {
        if (open != null && open.s == s && open.box.getParent() != null) {
            if (open.minimized) open.setMinimized(false); else closeOpen();
            return;
        }
        closeOpen();
        open = this;
        load();
        build();
        s.addView(box, new FrameLayout.LayoutParams(1, 1));
        int W = s.getWidth(), H = s.getHeight(), w = ui.px(360), h = ui.px(580);
        fx = W - ui.px(376); fy = (int) s.pages.topInset + ui.px(10); fw = w; fh = h;
        String saved = s.prefs.getString("calc-frame", "");
        String[] p = saved.split(",");
        if (p.length == 4) try { fx = Integer.parseInt(p[0]); fy = Integer.parseInt(p[1]); fw = Integer.parseInt(p[2]); fh = Integer.parseInt(p[3]); } catch (Exception ignored) {}
        minimized = false;
        refreshAll();
        keepInside();
        if (s.prefs.getBoolean("calc-min", false)) setMinimized(true);
        box.setAlpha(0); box.setScaleX(0.92f); box.setScaleY(0.92f);
        box.animate().alpha(1).scaleX(1).scaleY(1).setDuration(180).start();
        Walk.arrived(s, "calculator");
    }
    static boolean closeOpen() {
        if (open == null) return false;
        Calculator c = open;
        open = null;
        if (c.box == null || c.box.getParent() == null) return false;
        ((ViewGroup) c.box.getParent()).removeView(c.box);
        return true;
    }
    static Calculator current() { return open; }

    // what the walkthrough asks and does (WalkSteps.java)
    boolean shownOn(EditorScreen e) { return s == e && box != null && box.getParent() == e; }
    View box() { return box; }
    View menuView() { return menu; }
    boolean isMinimized() { return minimized; }
    boolean evaluated() { return justEvaluated; }
    boolean shifted() { return shift; }
    int left() { return fx; }
    int top() { return fy; }
    int wide() { return fw; }
    int high() { return fh; }
    void walkPlain() { shift = false; alphaOn = false; showMenu(false); refreshAll(); }
    void walkReady() {
        if (minimized) setMinimized(false);
        showMenu(false);
        if (mode != Mode.CALCULATE) switchMode(Mode.CALCULATE);
        press(new Key("AC", null, null, Kind.CLEAR));
        // (a phone: at the bottom, so the card fits above it and hides nothing)
        if (ui.phone()) { fy = s.getHeight(); keepInside(); }
    }
    /** an answer on the screen (worked out again if there's none) */
    void walkAnswer() {
        showMenu(false);
        if (minimized) setMinimized(false);
        if (mode != Mode.CALCULATE) switchMode(Mode.CALCULATE);
        if (result == null || errorText != null) {
            setTokens(java.util.Arrays.asList("7", "×", "8"));
            evaluate();
            refreshScreen();
        }
    }
    void walkPut() { String a = shownResult(); if (a != null) toPageText(a); }
    void walkMove() { fx += fx > ui.px(80) ? -ui.px(40) : ui.px(40); fy += fy > ui.px(160) ? -ui.px(40) : ui.px(40); keepInside(); saveFrame(); }
    void walkGrow() { fh += fh > ui.px(420) ? -ui.px(30) : ui.px(30); keepInside(); saveFrame(); }

    private void load() {
        setup = CalcMath.Setup.load(s.prefs.getString("calc-setup", ""));
        mode = Mode.values()[Math.max(0, Math.min(Mode.values().length - 1, s.prefs.getInt("calc-mode", 0)))];
        env.setup = setup;
        env.complexMode = mode == Mode.COMPLEX;
        try {
            JSONObject v = new JSONObject(s.prefs.getString("calc-vars", "{}"));
            for (java.util.Iterator<String> i = v.keys(); i.hasNext(); ) { String n = i.next(); JSONArray a = v.getJSONArray(n); env.vars.put(n, new CalcMath.Cx(a.optDouble(0, 0), a.optDouble(1, 0))); }
            JSONArray h = new JSONArray(s.prefs.getString("calc-history", "[]"));
            for (int i = 0; i < h.length(); i++) history.add(new String[] {h.getJSONArray(i).getString(0), h.getJSONArray(i).getString(1)});
        } catch (Exception ignored) {}
        forms.ensureSelection(mode);
    }
    void saveSetup() { s.prefs.edit().putString("calc-setup", setup.save()).apply(); }
    private void saveVars() {
        try {
            JSONObject o = new JSONObject();
            for (java.util.Map.Entry<String, CalcMath.Cx> e : env.vars.entrySet()) o.put(e.getKey(), new JSONArray().put(e.getValue().re).put(e.getValue().im));
            s.prefs.edit().putString("calc-vars", o.toString()).apply();
        } catch (Exception ignored) {}
    }
    private void saveHistory() {
        JSONArray a = new JSONArray();
        for (String[] h : history) a.put(new JSONArray().put(h[0]).put(h[1]));
        s.prefs.edit().putString("calc-history", a.toString()).apply();
    }
    private void saveFrame() { s.prefs.edit().putString("calc-frame", fx + "," + fy + "," + fw + "," + fh).apply(); }

    // MARK: building

    private TextView label(double size, int color, boolean bold) {
        TextView t = ui.text("", size, color);
        if (bold) t.setTypeface(Ui.MEDIUM);
        t.setIncludeFontPadding(false);
        return t;
    }

    @SuppressLint("ClickableViewAccessibility")
    private void build() {
        box = new FrameLayout(s.getContext());
        box.setElevation(ui.px(18));
        box.setClipToOutline(true);
        box.setClickable(true);
        android.graphics.drawable.GradientDrawable bg = ui.round(Color.argb(247, 28, 28, 31), 22, false);
        bg.setStroke(Math.max(1, ui.px(0.5)), Color.argb(46, 255, 255, 255));
        box.setBackground(bg);
        panel = new FrameLayout(s.getContext());
        box.addView(panel, new FrameLayout.LayoutParams(-1, -1));

        head = new FrameLayout(s.getContext());
        handle = new View(s.getContext());
        handle.setBackground(ui.round(Color.argb(90, 255, 255, 255), 3, false));
        handle.setContentDescription("Move the calculator");
        title = label(13, Color.argb(178, 255, 255, 255), true);
        title.setSingleLine(true);
        head.addView(handle);
        head.addView(title);
        toPage = ui.icon("download", "Put on page", 16, Color.WHITE, null);
        toPage.setOnClickListener(v -> putMenu(toPage));
        minButton = ui.icon("minus", "Minimise calculator", 16, Color.WHITE, () -> setMinimized(true));
        closeButton = ui.icon("x", "Close calculator", 16, Color.WHITE, Calculator::closeOpen);
        head.addView(toPage);
        head.addView(minButton);
        head.addView(closeButton);
        panel.addView(head);
        head.setOnTouchListener(mover(null));
        handle.setOnTouchListener(mover(null));

        screen = new FrameLayout(s.getContext());
        screen.setBackground(ui.round(PAPER, 12, false));
        screen.setClipToOutline(true);
        flags = label(10.5, Color.argb(190, 38, 38, 38), true);
        flags.setSingleLine(true);
        expr = label(18, INK, false);
        expr.setTypeface(Typeface.MONOSPACE);
        expr.setMaxLines(2);
        expr.setEllipsize(TextUtils.TruncateAt.START);
        expr.setContentDescription("Sum");
        res = label(30, Color.rgb(13, 13, 13), true);
        res.setGravity(Gravity.END | Gravity.BOTTOM);
        res.setAutoSizeTextTypeUniformWithConfiguration(11, 30, 1, TypedValue.COMPLEX_UNIT_SP);
        res.setContentDescription("Answer");
        note = label(11, Color.argb(204, 51, 51, 51), true);
        note.setGravity(Gravity.END);
        note.setSingleLine(true);
        screen.addView(flags);
        screen.addView(expr);
        screen.addView(res);
        screen.addView(note);
        screen.addView(forms.view);
        panel.addView(screen);

        pages = new Pager();
        funcGrid = new FrameLayout(s.getContext());
        numGrid = new FrameLayout(s.getContext());
        pages.addView(funcGrid);
        pages.addView(numGrid);
        panel.addView(pages);
        dots = ui.drawn(c -> {
            Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
            for (int i = 0; i < 2; i++) { p.setColor(Color.argb(i == page ? 230 : 80, 255, 255, 255)); c.drawCircle(Ui.vw / 2f + (i == 0 ? -ui.px(7) : ui.px(7)), Ui.vh / 2f, ui.px(3.5), p); }
        });
        panel.addView(dots);

        grip = ui.drawn(c -> {
            Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
            p.setColor(Color.argb(128, 255, 255, 255)); p.setStrokeWidth(ui.px(1.6)); p.setStrokeCap(Paint.Cap.ROUND);
            float w = Ui.vw, h = Ui.vh;
            c.drawLine(w - ui.px(6), h - ui.px(16), w - ui.px(16), h - ui.px(6), p);
            c.drawLine(w - ui.px(6), h - ui.px(10), w - ui.px(10), h - ui.px(6), p);
        });
        grip.setContentDescription("Resize calculator");
        float[] o = new float[4];
        grip.setOnTouchListener((v, e) -> {
            if (e.getActionMasked() == MotionEvent.ACTION_DOWN) { o[0] = e.getRawX(); o[1] = e.getRawY(); o[2] = fw; o[3] = fh; }
            else if (e.getActionMasked() == MotionEvent.ACTION_MOVE) {
                fw = (int) Math.max(ui.px(270), Math.min(s.getWidth() - fx - ui.px(8), o[2] + e.getRawX() - o[0]));
                fh = (int) Math.max(ui.px(380), Math.min(s.getHeight() - s.navBottom - fy - ui.px(8), o[3] + e.getRawY() - o[1]));
                applyFrame();
                layoutParts();
            } else if (e.getActionMasked() == MotionEvent.ACTION_UP) saveFrame();
            return true;
        });
        panel.addView(grip);

        pill = ui.text("Calculator", 15, Color.WHITE);
        pill.setTypeface(Ui.MEDIUM);
        pill.setGravity(Gravity.CENTER);
        pill.setSingleLine(true);
        pill.setPadding(ui.px(16), 0, ui.px(16), 0);
        pill.setContentDescription("Show calculator");
        pill.setVisibility(View.GONE);
        pill.setOnTouchListener(mover(() -> setMinimized(false)));
        pill.setOnClickListener(v -> setMinimized(false));
        box.addView(pill, new FrameLayout.LayoutParams(-1, -1));
        builtBase = null;
    }

    /** drag by the top (or the pill; a tap there opens it) */
    private View.OnTouchListener mover(Runnable tap) {
        float[] o = new float[5];
        return (v, e) -> {
            if (e.getActionMasked() == MotionEvent.ACTION_DOWN) { o[0] = e.getRawX(); o[1] = e.getRawY(); o[2] = fx; o[3] = fy; o[4] = 0; }
            else if (e.getActionMasked() == MotionEvent.ACTION_MOVE) {
                if (Math.hypot(e.getRawX() - o[0], e.getRawY() - o[1]) > ui.px(6)) o[4] = 1;
                if (o[4] == 1) { fx = (int) (o[2] + e.getRawX() - o[0]); fy = (int) (o[3] + e.getRawY() - o[1]); applyFrame(); }
            } else if (e.getActionMasked() == MotionEvent.ACTION_UP) {
                if (o[4] == 0 && tap != null) tap.run(); else { keepInside(); saveFrame(); }
            }
            return true;
        };
    }

    private int boxW() { return minimized ? pillWidth() : fw; }
    private int boxH() { return minimized ? ui.px(48) : fh; }
    private int pillWidth() { return (int) Math.min(ui.px(240), Math.max(ui.px(120), pill.getPaint().measureText(pill.getText().toString()) + ui.px(48))); }
    private void applyFrame() {
        FrameLayout.LayoutParams p = (FrameLayout.LayoutParams) box.getLayoutParams();
        p.width = boxW(); p.height = boxH(); p.leftMargin = fx; p.topMargin = fy; p.gravity = Gravity.TOP | Gravity.LEFT;
        box.setLayoutParams(p);
    }
    void keepInside() {
        int m = ui.px(6), W = s.getWidth(), top = s.topInsetPx + m, bottom = s.getHeight() - s.navBottom - m;
        if (fw > W - m * 2) fw = W - m * 2;
        if (fh > bottom - top) fh = Math.max(ui.px(380), bottom - top);
        fx = Math.max(m, Math.min(fx, W - m - boxW()));
        fy = Math.max(top, Math.min(fy, bottom - boxH()));
        applyFrame();
        layoutParts();
    }

    void setMinimized(boolean on) {
        int cx = fx + boxW() / 2, cy = fy + boxH() / 2;
        minimized = on;
        panel.setVisibility(on ? View.GONE : View.VISIBLE);
        pill.setVisibility(on ? View.VISIBLE : View.GONE);
        refreshScreen();
        fx = cx - boxW() / 2; fy = cy - boxH() / 2;
        keepInside();
        s.prefs.edit().putBoolean("calc-min", on).apply();
    }

    private static void place(View v, int x, int y, int w, int h) {
        FrameLayout.LayoutParams p = new FrameLayout.LayoutParams(Math.max(0, w), Math.max(0, h), Gravity.TOP | Gravity.LEFT);
        p.leftMargin = x; p.topMargin = y;
        v.setLayoutParams(p);
    }

    /** where everything goes for the size it is now (layoutSubviews on the iPad) */
    private void layoutParts() {
        if (minimized || box == null) return;
        int w = fw, h = fh;
        boolean formMode = mode.isForm() || editingStore != null;
        place(head, 0, 0, w, ui.px(44));
        place(handle, w / 2 - ui.px(18), ui.px(6), ui.px(36), ui.px(5));
        place(title, ui.px(16), ui.px(17), w - ui.px(176), ui.px(20));
        place(toPage, w - ui.px(148), 0, ui.px(48), ui.px(44));
        place(minButton, w - ui.px(100), 0, ui.px(48), ui.px(44));
        place(closeButton, w - ui.px(52), 0, ui.px(48), ui.px(44));
        int sh = formMode ? Math.max(ui.px(190), Math.min((int) (h * 0.46), h - ui.px(296))) : Math.min(ui.px(150), Math.max(ui.px(100), (int) (h * 0.22)));
        int sw = w - ui.px(24);
        place(screen, ui.px(12), ui.px(46), sw, sh);
        place(flags, ui.px(10), ui.px(5), sw - ui.px(20), ui.px(14));
        place(expr, ui.px(10), ui.px(21), sw - ui.px(20), ui.px(44));
        place(res, ui.px(10), ui.px(62), sw - ui.px(20), sh - ui.px(80));
        place(note, ui.px(10), sh - ui.px(16), sw - ui.px(20), ui.px(14));
        place(forms.view, 0, ui.px(20), sw, sh - ui.px(20));
        if (menu != null) place(menu, ui.px(12), ui.px(46), sw, h - ui.px(58));
        boolean wide = w >= ui.px(600);
        int top = ui.px(46) + sh + ui.px(10);
        int rows = keys().length, nrows = NUM_KEYS.length;
        // tall enough for both key pages at once (every key at least 34 high): no swiping between them
        int keyH = (h - top - ui.px(38) - ui.px(6) * (rows + nrows - 2)) / (rows + nrows);
        boolean tall = !wide && !formMode && keyH >= ui.px(34);
        int bottom = ui.px(wide || tall ? 22 : 30);
        int pw = w - ui.px(24), ph = h - top - bottom;
        place(pages, ui.px(12), top, pw, ph);
        dots.setVisibility(wide || tall ? View.GONE : View.VISIBLE);
        place(dots, ui.px(40), h - ui.px(28), w - ui.px(80), ui.px(20));
        place(grip, w - ui.px(36), h - ui.px(36), ui.px(36), ui.px(36));
        pagesScroll = false;
        int funcW, funcH, numW, numH;
        if (wide) {
            funcW = (pw - ui.px(10)) * 6 / 11; funcH = ph; numW = pw - funcW - ui.px(10); numH = ph;
            place(funcGrid, 0, 0, funcW, funcH);
            place(numGrid, funcW + ui.px(10), 0, numW, numH);
        } else if (tall) {
            funcW = numW = pw;
            funcH = (ph - ui.px(10)) * rows / (rows + nrows); numH = ph - funcH - ui.px(10);
            place(funcGrid, 0, 0, funcW, funcH);
            place(numGrid, 0, funcH + ui.px(10), numW, numH);
        } else {
            funcW = numW = pw; funcH = numH = ph;
            place(funcGrid, 0, 0, pw, ph);
            place(numGrid, pw, 0, pw, ph);
            pagesScroll = true;
        }
        pages.scrollTo(pagesScroll ? page * pw : 0, 0);
        layoutGrid(funcGrid, funcW, funcH, rows, 6);
        layoutGrid(numGrid, numW, numH, nrows, 5);
        refreshKeys(funcW / 6 - ui.px(6), funcH / Math.max(1, rows) - ui.px(6));
        if (formMode) forms.render(sw);
    }

    private void layoutGrid(FrameLayout g, int w, int h, int rows, int cols) {
        int gap = ui.px(6);
        double kw = (w - gap * (cols - 1)) / (double) cols, kh = (h - gap * (rows - 1)) / (double) rows;
        for (int i = 0; i < g.getChildCount(); i++) {
            int r = i / cols, c = i % cols;
            place(g.getChildAt(i), (int) (c * (kw + gap)), (int) (r * (kh + gap)), (int) kw, (int) kh);
        }
    }

    /** two pages of keys side by side: swipe between them */
    private final class Pager extends FrameLayout {
        private float dx, dy, start;
        private boolean dragging;
        Pager() { super(s.getContext()); setContentDescription("Calculator keys"); }
        @Override public boolean onInterceptTouchEvent(MotionEvent e) {
            if (!pagesScroll) return false;
            if (e.getActionMasked() == MotionEvent.ACTION_DOWN) { dx = e.getX(); dy = e.getY(); start = page * getWidth(); dragging = false; }
            else if (e.getActionMasked() == MotionEvent.ACTION_MOVE && Math.abs(e.getX() - dx) > ui.px(12) && Math.abs(e.getX() - dx) > Math.abs(e.getY() - dy) * 1.3f) dragging = true;
            return dragging;
        }
        @SuppressLint("ClickableViewAccessibility")
        @Override public boolean onTouchEvent(MotionEvent e) {
            if (!pagesScroll) return false;
            if (e.getActionMasked() == MotionEvent.ACTION_MOVE) scrollTo((int) Math.max(0, Math.min(getWidth(), start - (e.getX() - dx))), 0);
            else if (e.getActionMasked() == MotionEvent.ACTION_UP || e.getActionMasked() == MotionEvent.ACTION_CANCEL) {
                float moved = dx - e.getX();
                if (Math.abs(moved) > getWidth() * 0.18f) page = moved > 0 ? 1 : 0;
                scrollTo(page * getWidth(), 0);
                dots.invalidate();
            }
            return true;
        }
    }

    private Key[][] keys() { return mode == Mode.BASE_N ? BASE_KEYS : FUNC_KEYS; }

    private void buildKeys() {
        boolean isBase = mode == Mode.BASE_N;
        if (builtBase != null && builtBase == isBase) return;
        builtBase = isBase;
        funcGrid.removeAllViews();
        numGrid.removeAllViews();
        keyViews.clear();
        for (Key[] row : keys()) for (Key key : row) funcGrid.addView(makeKey(key));
        for (Key[] row : NUM_KEYS) for (Key key : row) numGrid.addView(makeKey(key));
    }
    private View makeKey(Key key) {
        TextView t = ui.text(key.main, 16, Color.WHITE);
        t.setGravity(Gravity.CENTER);
        t.setMaxLines(2);
        t.setIncludeFontPadding(false);
        t.setLineSpacing(0, 0.95f);
        t.setOnClickListener(v -> press(key));
        keyViews.add(new Object[] {t, key});
        return t;
    }

    private int keyColor(Key key) {
        switch (key.kind) {
            case SHIFT: return shift ? Color.rgb(255, 149, 0) : Color.rgb(140, 82, 20);
            case ALPHA: return alphaOn ? Color.rgb(255, 59, 48) : Color.rgb(128, 31, 31);
            case EQUALS: return Color.rgb(47, 111, 214);
            case DEL: case CLEAR: return Color.rgb(194, 64, 13);
            case OP: return Color.rgb(92, 92, 92);
            case NAV: return key.main.equals("MENU") ? CREAM : Color.rgb(56, 56, 56);
            default:
                if (key.main.equals("hyp") && hyp) return Color.rgb(115, 115, 115);
                if (mode == Mode.BASE_N && CalcMath.BASES.indexOf(key.main) == base) return CREAM;
                return key.main.matches("[0-9.]") ? Color.rgb(77, 77, 77) : Color.rgb(46, 46, 46);
        }
    }

    /** what a key does right now (SHIFT / ALPHA / mode) */
    String label(Key key) {
        if (hyp && (key.main.equals("sin") || key.main.equals("cos") || key.main.equals("tan")) && !alphaOn) return key.main + (shift ? "h⁻¹" : "h");
        if (shift && key.shift != null) return key.shift;
        if (alphaOn && key.alpha != null) return key.alpha;
        if (mode == Mode.COMPLEX && key.main.equals("ENG")) return "i";
        return key.main;
    }

    private void refreshKeys(int keyW, int keyH) {
        double kh = Math.max(26, keyH / ui.dp), kw = Math.max(24, keyW / ui.dp);
        double big = Math.min(19, Math.max(9, Math.min(kh * 0.36, kw * 0.27)));
        keySize = big;
        paintKeys();
    }
    private double keySize = 16;
    private void paintKeys() {
        for (Object[] o : keyViews) {
            TextView t = (TextView) o[0];
            Key key = (Key) o[1];
            String now = label(key);
            int ink = key.main.equals("MENU") || mode == Mode.BASE_N && CalcMath.BASES.indexOf(key.main) == base ? NAVY : Color.WHITE;
            SpannableStringBuilder b = new SpannableStringBuilder();
            if (key.shift != null || key.alpha != null) {
                float small = (float) (Math.max(7.5, keySize * 0.48) / keySize);
                if (key.shift != null) span(b, key.shift, small, shift ? Color.rgb(255, 149, 0) : Color.argb(220, 255, 158, 64));
                if (key.alpha != null) span(b, (key.shift != null ? "  " : "") + key.alpha, small, alphaOn ? Color.rgb(255, 59, 48) : Color.argb(230, 255, 110, 110));
                b.append("\n");
            }
            span(b, now, now.length() > 4 ? 0.8f : 1f, ink);
            t.setTextSize(TypedValue.COMPLEX_UNIT_DIP, (float) keySize);
            t.setTypeface(Ui.MEDIUM);
            t.setText(b);
            t.setBackground(ui.ripple(ui.round(keyColor(key), 10, false), 10));
            t.setContentDescription(now);
        }
    }
    private static void span(SpannableStringBuilder b, String text, float size, int color) {
        int a = b.length();
        b.append(text);
        b.setSpan(new RelativeSizeSpan(size), a, b.length(), Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
        b.setSpan(new ForegroundColorSpan(color), a, b.length(), Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
    }

    // MARK: the screen

    void refreshAll() {
        env.setup = setup;
        buildKeys();
        refreshScreen();
        if (!minimized) layoutParts();
    }

    /** the sum with a caret where you're typing */
    static String shownExpr(List<String> t, Integer caret) {
        List<String> parts = new ArrayList<>();
        for (String x : t) parts.add(x.replace(CalcMath.WJ, ""));
        if (caret != null) parts.add(Math.max(0, Math.min(parts.size(), caret)), "│");
        return String.join("", parts);
    }

    void refreshScreen() {
        title.setText(mode == Mode.BASE_N ? "Base-N · " + CalcMath.BASES.get(base) : editingStore != null ? mode.title + " · " + editingStore : mode.title);
        List<String> f = new ArrayList<>();
        if (shift) f.add("S");
        if (alphaOn) f.add("A");
        if (hyp) f.add("hyp");
        if (storing) f.add("STO");
        f.add(new String[] {"D", "R", "G"}[setup.angle]);
        if (mode != Mode.BASE_N) f.add(setup.exact ? "Math" : "Decimal");
        if (setup.fix != null) f.add("FIX" + setup.fix);
        if (setup.sci != null) f.add("SCI" + setup.sci);
        flags.setText(String.join("  ", f));
        boolean formMode = mode.isForm() || editingStore != null;
        forms.view.setVisibility(formMode ? View.VISIBLE : View.GONE);
        expr.setVisibility(formMode ? View.GONE : View.VISIBLE);
        res.setVisibility(formMode ? View.GONE : View.VISIBLE);
        note.setVisibility(formMode ? View.GONE : View.VISIBLE);
        if (formMode) {
            if (!minimized && screen.getLayoutParams() != null && screen.getLayoutParams().width > 0) forms.render(screen.getLayoutParams().width);
            pill.setText(mode.title);
            return;
        }
        if (prompt != null) expr.setText(prompt.solve ? "Solve for " + prompt.name + "\n" + prompt.name + "? " + shownExpr(promptTokens, promptTokens.size()) : prompt.name + "? " + shownExpr(promptTokens, promptTokens.size()));
        else expr.setText(tokens.isEmpty() ? "│" : shownExpr(tokens, justEvaluated ? null : cursor));
        note.setText(resultNote == null ? "" : resultNote);
        if (errorText != null) { res.setText(errorText); res.setTextColor(Color.rgb(153, 26, 13)); }
        else if (hint != null && !justEvaluated) { res.setText(hint); res.setTextColor(Color.rgb(89, 89, 89)); }
        else { String r = shownResult(); res.setText(r == null ? "0" : r); res.setTextColor(Color.rgb(13, 13, 13)); }
        pill.setText(errorText == null && res.getText().length() > 0 ? res.getText() : "Calculator");
    }

    /** the answer as the screen shows it (exact / decimal, ENG, °′″, FACT) */
    String shownResult() {
        if (mode == Mode.BASE_N) return result == null && tokens.isEmpty() ? "0" : CalcMath.baseShow(baseAns, base);
        if (result == null) return null;
        Double re = result.real();
        if (re != null) {
            if (showFact) { String f = CalcMath.factor(re); if (f != null) return f; }
            if (showDMS) return CalcMath.dms(re);
            if (engShift != null) return CalcMath.eng(re, engShift, setup.engSymbol);
        }
        return CalcMath.show(result, setup, setup.exact && resultExact);
    }

    // MARK: pressing keys

    void press(Key key) {
        String l = label(key);
        boolean wasShift = shift, wasAlpha = alphaOn;
        shift = false;
        alphaOn = false;
        try {
            if (key.kind == Kind.SHIFT) { shift = !wasShift; return; }
            if (key.kind == Kind.ALPHA) { alphaOn = !wasAlpha; return; }
            act(l);
        } finally {
            if (open == this) { refreshScreen(); paintKeys(); }
        }
    }

    private void act(String l) {
        if (mode.isForm() || editingStore != null) { forms.key(l); return; }
        if (mode == Mode.BASE_N) { baseKey(l); return; }
        // giving values to CALC / SOLVE
        if (prompt != null) {
            switch (l) {
                case "=": answerPrompt(); break;
                case "AC": prompt = null; promptTokens.clear(); break;
                case "DEL": if (!promptTokens.isEmpty()) promptTokens.remove(promptTokens.size() - 1); break;
                default: { String t = insertion(l); if (t != null) promptTokens.add(t); }
            }
            return;
        }
        switch (l) {
            case "MENU": showMenu(true); break;
            case "SETUP": openSetup(); break;
            case "OPTN": openOptions(); break;
            case "◀": if (justEvaluated) { justEvaluated = false; cursor = tokens.size(); } else cursor = Math.max(0, cursor - 1); break;
            case "▶": if (justEvaluated) { justEvaluated = false; cursor = 0; } else cursor = Math.min(tokens.size(), cursor + 1); break;
            case "▲": case "▼": browseHistory(l.equals("▲")); break;
            case "DEL": case "INS":
                if (justEvaluated) { justEvaluated = false; cursor = tokens.size(); }
                else if (cursor > 0) { tokens.remove(cursor - 1); cursor--; }
                hint = null; errorText = null; liveResult();
                break;
            case "AC":
                tokens.clear(); cursor = 0; result = null; resultNote = null; hint = null; errorText = null; justEvaluated = false; historyAt = null;
                engShift = null; showDMS = false; showFact = false; storing = false; hyp = false;
                break;
            case "=": evaluate(); break;
            case "hyp": hyp = !hyp; break;
            case "STO": storing = !storing; break;
            case "RCL": openRecall(); break;
            case "CALC": startCalc(); break;
            case "SOLVE": startSolve(); break;
            case "S⇔D": if (justEvaluated || result != null) { resultExact = !resultExact; engShift = null; showDMS = false; showFact = false; } break;
            case "a b/c": setup.mixed = !setup.mixed; saveSetup(); break;
            case "ENG": if (result != null && (justEvaluated || tokens.isEmpty())) engShift = (engShift == null ? -1 : engShift) + 1; else insert("ᴇ"); break;
            case "←": if (result != null) engShift = (engShift == null ? 1 : engShift) - 1; break;
            case "°′″": if (justEvaluated && result != null) { showDMS = !showDMS; showFact = false; engShift = null; } else insert("°"); break;
            case "FACT": if (result != null) { showFact = !showFact; showDMS = false; engShift = null; } break;
            case "M+": case "M−": {
                if (!justEvaluated && !tokens.isEmpty()) evaluate();
                if (result != null && result.s != null && errorText == null) {
                    CalcMath.Cx m = env.vars.getOrDefault("M", new CalcMath.Cx(0));
                    env.vars.put("M", l.equals("M+") ? m.add(result.s) : m.sub(result.s));
                    saveVars();
                    resultNote = "M = " + CalcMath.show(CalcMath.CVal.s(env.vars.get("M")), setup, setup.exact);
                }
                break;
            }
            case "CONST": openConstants(); break;
            case "CONV": openConversions(); break;
            case "RESET": openReset(); break;
            case "DRG▸": openAngleMarks(); break;
            case "MATRIX": switchMode(Mode.MATRIX); break;
            case "VECTOR": switchMode(Mode.VECTOR); break;
            case "STAT": switchMode(Mode.STATISTICS); break;
            case "DIST": switchMode(Mode.DISTRIBUTION); break;
            case "CMPLX": switchMode(Mode.COMPLEX); break;
            case "TABLE": switchMode(Mode.TABLE); break;
            default: {
                if (storing && CalcMath.VARS.contains(l)) {
                    CalcMath.CVal v = result != null ? result : env.ans;
                    if (v.s != null) {
                        env.vars.put(l, v.s);
                        saveVars();
                        resultNote = l + " = " + CalcMath.show(CalcMath.CVal.s(v.s), setup, setup.exact);
                    }
                    storing = false;
                    return;
                }
                storing = false;
                String t = insertion(l);
                if (t == null) return;
                if (justEvaluated) {
                    // after =, an operator carries on from the answer; anything else starts afresh
                    tokens.clear();
                    if (continues(t)) tokens.add("Ans");
                    cursor = tokens.size();
                    justEvaluated = false;
                    resultNote = null;
                }
                insert(t);
                if (t.matches("(sin|cos|tan)(h|⁻¹|h⁻¹)?\\(")) hyp = false;
                hint = templateHint(t);
                liveResult();
            }
        }
    }

    private void insert(String t) {
        cursor = Math.max(0, Math.min(tokens.size(), cursor));
        tokens.add(cursor, t);
        cursor++;
        errorText = null;
        historyAt = null;
    }

    static boolean continues(String t) { return Arrays.asList("+", "−", "×", "÷", "²", "³", "^(", "⁻¹", "!", "%", "ᴘ", "ᴄ", "ˣ√(", "ᴇ", "•").contains(t); }

    static String templateHint(String t) {
        switch (t) {
            case "∫(": return "∫( f(X) , from , to )";
            case "d/dx(": return "d/dx( f(X) , at X = )";
            case "Σ(": return "Σ( f(X) , X from , to )";
            case "Pol(": return "Pol( x , y )";
            case "Rec(": return "Rec( r , θ )";
            case "RanInt(": return "RanInt( from , to )";
            case "⌟": return "a ⌟ b  (a over b)";
            default: return null;
        }
    }

    /** what a key types into the sum */
    static String insertion(String l) {
        switch (l) {
            case "sin": case "cos": case "tan": case "sin⁻¹": case "cos⁻¹": case "tan⁻¹": case "ln": case "log":
            case "sinh": case "cosh": case "tanh": case "sinh⁻¹": case "cosh⁻¹": case "tanh⁻¹": return l + "(";
            case "log□": return "log(";
            case "√": return "√(";
            case "∛": return "∛(";
            case "Abs": return "Abs(";
            case "eˣ": return "e^(";
            case "10ˣ": return "10^(";
            case "x²": return "²";
            case "x³": return "³";
            case "xʸ": return "^(";
            case "ˣ√": return "ˣ√(";
            case "x⁻¹": return "⁻¹";
            case "x!": return "!";
            case "nPr": return "ᴘ";
            case "nCr": return "ᴄ";
            case "×10ˣ": return "ᴇ";
            case "(−)": return "−";
            case "∫": return "∫(";
            case "d/dx": return "d/dx(";
            case "Σ": return "Σ(";
            case "□/□": case "□□/□": return "⌟";
            case "Pol": case "Rec": case "Rnd": case "RanInt": return l + "(";
            case "Ran#": case "π": case "e": case "Ans": case "i": case "∠": case "%": case ",": case "=": case "(": case ")": case "+": case "−": case "×": case "÷": case ".": return l;
            default:
                if (l.length() == 1 && CalcMath.digit(l.charAt(0))) return l;
                if (CalcMath.VARS.contains(l) || l.startsWith("Mat") || l.startsWith("Vct")) return l;
                return null;
        }
    }

    String exprForTest() { return exprText(); }
    private String exprText() { return String.join("", tokens); }

    /** the answer so far, while you type (no error until =) */
    private void liveResult() {
        String t = exprText();
        if (t.contains("=") || t.contains("Ran")) return;
        try {
            CalcMath.CVal v = env.run(t);
            if (v.s != null && !Double.isInfinite(v.s.abs()) && !Double.isNaN(v.s.abs())) { result = v; resultExact = true; engShift = null; showDMS = false; showFact = false; resultNote = null; }
        } catch (RuntimeException ignored) {}
    }

    private void evaluate() {
        if (tokens.isEmpty()) return;
        hint = null;
        if (exprText().contains("=")) { startCalc(); return; }
        try {
            env.complexMode = mode == Mode.COMPLEX;
            CalcMath.CVal v = env.run(exprText());
            if (v.s != null && !v.s.isReal() && mode != Mode.COMPLEX) throw CalcMath.math();
            accept(v);
        } catch (CalcMath.Err e) { showError(e); }
        catch (RuntimeException e) { showError(CalcMath.math()); }
    }

    private void accept(CalcMath.CVal v) {
        env.preAns = env.ans;
        env.ans = v;
        result = v;
        resultExact = true;
        engShift = null;
        showDMS = false;
        showFact = false;
        errorText = null;
        justEvaluated = true;
        resultNote = null;
        // Pol / Rec give two numbers
        if (v.v != null && v.v.length == 2 && (tokens.contains("Pol(") || tokens.contains("Rec("))) {
            boolean pol = tokens.contains("Pol(");
            env.vars.put("X", new CalcMath.Cx(v.v[0]));
            env.vars.put("Y", new CalcMath.Cx(v.v[1]));
            saveVars();
            result = CalcMath.CVal.s(v.v[0]);
            resultNote = (pol ? "r = X,  θ = Y = " : "x = X,  y = Y = ") + CalcMath.number(v.v[1], setup, false);
        }
        if (v.m != null) env.mats.put("MatAns", v.m);
        if (v.v != null) env.vcts.put("VctAns", v.v);
        String text = exprText(), shown = shownResult();
        history.removeIf(h -> h[0].equals(text));
        history.add(0, new String[] {text, shown == null ? "" : shown});
        while (history.size() > 40) history.remove(history.size() - 1);
        saveHistory();
        historyAt = null;
    }

    private void showError(CalcMath.Err e) { errorText = e.getMessage(); justEvaluated = false; }

    private void setTokens(List<String> t) { tokens.clear(); tokens.addAll(t); cursor = tokens.size(); }

    private void browseHistory(boolean up) {
        if (history.isEmpty()) return;
        int next = up ? (historyAt == null ? 0 : historyAt + 1) : (historyAt == null ? -1 : historyAt - 1);
        if (next < 0) { historyAt = null; return; }
        historyAt = Math.min(history.size() - 1, next);
        // the old sum comes back to edit
        setTokens(splitTokens(history.get(historyAt)[0]));
        justEvaluated = false;
        hint = null;
        errorText = null;
        liveResult();
    }

    /** a sum's text into pieces the caret steps over (functions and names stay whole) */
    static List<String> splitTokens(String t) {
        List<String> whole = new ArrayList<>();
        for (String f : CalcMath.FUNCS) whole.add(f + "(");
        whole.addAll(Arrays.asList(CalcMath.NAMES));
        whole.addAll(Arrays.asList("^(", "ˣ√(", "⁻¹"));
        whole.sort((a, b) -> b.length() - a.length());
        List<String> out = new ArrayList<>();
        int i = 0;
        next: while (i < t.length()) {
            if (t.charAt(i) == CalcMath.WJ.charAt(0)) {
                int end = t.indexOf(CalcMath.WJ.charAt(0), i + 1);
                if (end > 0) { out.add(t.substring(i, end + 1)); i = end + 1; continue; }
            }
            for (String w : whole) if (t.startsWith(w, i)) { out.add(w); i += w.length(); continue next; }
            out.add(String.valueOf(t.charAt(i++)));
        }
        return out;
    }

    // MARK: CALC and SOLVE

    private String decimal(double v) { return CalcMath.decimal(v, setup); }
    private double held(String n) { CalcMath.Cx c = env.vars.get(n); return c == null ? 0 : c.re; }
    private void ask(String name, List<String> rest, boolean solve) {
        prompt = new Prompt();
        prompt.name = name; prompt.rest = rest; prompt.solve = solve;
        promptTokens.clear();
        promptTokens.addAll(splitTokens(decimal(held(name))));
    }

    private void startCalc() {
        if (tokens.isEmpty()) return;
        calcExpr = new ArrayList<>(tokens);
        List<String> vs = CalcMath.usedVars(exprText());
        // y = … : y gets the answer, so it isn't asked for
        int eq = exprText().indexOf('=');
        if (eq >= 0 && CalcMath.VARS.contains(exprText().substring(0, eq))) vs.remove(exprText().substring(0, eq));
        if (vs.isEmpty()) { finishCalc(); return; }
        ask(vs.get(0), new ArrayList<>(vs.subList(1, vs.size())), false);
    }

    private void startSolve() {
        if (tokens.isEmpty()) return;
        calcExpr = new ArrayList<>(tokens);
        List<String> vs = CalcMath.usedVars(exprText());
        ask(vs.contains("X") || vs.isEmpty() ? "X" : vs.get(0), new ArrayList<>(), true);
    }

    private void answerPrompt() {
        Prompt p = prompt;
        if (p == null) return;
        String text = String.join("", promptTokens);
        double v;
        try {
            Double r = env.run(text.isEmpty() ? "0" : text).real();
            if (r == null) throw CalcMath.math();
            v = r;
        } catch (RuntimeException e) { errorText = "Syntax ERROR"; return; }
        if (p.solve) {
            prompt = null;
            promptTokens.clear();
            solve(p.name, v);
            return;
        }
        env.vars.put(p.name, new CalcMath.Cx(v));
        saveVars();
        if (!p.rest.isEmpty()) ask(p.rest.get(0), new ArrayList<>(p.rest.subList(1, p.rest.size())), false);
        else { prompt = null; promptTokens.clear(); finishCalc(); }
    }

    private void finishCalc() {
        String text = String.join("", calcExpr);
        try {
            int eq = text.indexOf('=');
            if (eq >= 0) {
                String lhs = text.substring(0, eq), rhs = text.substring(eq + 1);
                if (CalcMath.VARS.contains(lhs)) {
                    CalcMath.CVal v = env.run(rhs);
                    if (v.s != null) { env.vars.put(lhs, v.s); saveVars(); }
                    accept(v);
                    resultNote = lhs + " =";
                } else {
                    Double a = env.run(lhs).real(), b = env.run(rhs).real();
                    if (a == null || b == null) throw CalcMath.math();
                    accept(CalcMath.CVal.s(a - b));
                    resultNote = "L − R";
                }
            } else accept(env.run(text));
        } catch (CalcMath.Err e) { showError(e); }
        catch (RuntimeException e) { showError(CalcMath.math()); }
        setTokens(calcExpr);
    }

    private void solve(String name, double guess) {
        String text = String.join("", calcExpr), lhs = text, rhs = "0";
        int eq = text.indexOf('=');
        if (eq >= 0) { lhs = text.substring(0, eq); rhs = text.substring(eq + 1); }
        try {
            CalcMath.Node nl = new CalcMath.Parser(lhs).parse(), nr = new CalcMath.Parser(rhs).parse();
            CalcMath.Env e = env.copy();
            CalcMath.Fn f = x -> {
                e.vars.put(name, new CalcMath.Cx(x));
                Double at = name.equals("X") ? (Double) x : null;
                return e.real(nl, at) - e.real(nr, at);
            };
            double root = CalcMath.solve(f, guess);
            env.vars.put(name, new CalcMath.Cx(root));
            saveVars();
            double lr;
            try { lr = f.at(root); } catch (RuntimeException x) { lr = 0; }
            accept(CalcMath.CVal.s(root));
            resultNote = name + " =   L−R = " + decimal(Math.abs(lr) < 1e-12 ? 0 : lr);
        } catch (RuntimeException e) { errorText = "Can't Solve"; }
        setTokens(calcExpr);
    }

    // MARK: Base-N

    private void baseKey(String l) {
        switch (l) {
            case "MENU": showMenu(true); break;
            case "SETUP": openSetup(); break;
            case "OPTN": openOptions(); break;
            case "DEC": case "HEX": case "BIN": case "OCT": base = CalcMath.BASES.indexOf(l); break;
            case "AC": tokens.clear(); cursor = 0; result = null; errorText = null; justEvaluated = false; resultNote = null; break;
            case "DEL": if (cursor > 0) { tokens.remove(cursor - 1); cursor--; } break;
            case "◀": cursor = Math.max(0, cursor - 1); break;
            case "▶": cursor = Math.min(tokens.size(), cursor + 1); break;
            case "▲": case "▼": browseHistory(l.equals("▲")); break;
            case "=":
                try {
                    baseAns = CalcMath.baseRun(exprText(), base, baseAns);
                    result = CalcMath.CVal.s(baseAns);
                    errorText = null;
                    justEvaluated = true;
                    List<String> other = new ArrayList<>();
                    for (int i = 0; i < 4; i++) if (i != base) other.add(CalcMath.BASES.get(i) + " " + CalcMath.baseShow(baseAns, i));
                    resultNote = String.join("   ", other);
                } catch (RuntimeException e) { errorText = "Math ERROR"; }
                break;
            default: {
                int d = "0123456789ABCDEF".indexOf(l);
                String t = null;
                if (l.length() == 1 && d >= 0) t = d < CalcMath.RADIX[base] ? l : null;
                else if (Arrays.asList("and", "or", "xor", "xnor").contains(l)) t = " " + l + " ";
                else if (l.equals("Not") || l.equals("Neg")) t = l + "(";
                else if (Arrays.asList("+", "−", "×", "÷", "(", ")", "Ans").contains(l)) t = l;
                else if (l.equals("(−)")) t = "−";
                if (t == null) return;
                if (justEvaluated) { tokens.clear(); if (continues(t) || t.startsWith(" ")) tokens.add("Ans"); cursor = tokens.size(); justEvaluated = false; }
                insert(t);
            }
        }
    }

    // MARK: MENU

    void showMenu(boolean on) {
        if (menu != null) { panel.removeView(menu); menu = null; }
        if (!on) return;
        LinearLayout m = ui.col();
        m.setBackground(ui.round(Color.argb(250, 20, 20, 20), 14, false));
        m.setClickable(true);
        m.setPadding(ui.px(6), 0, ui.px(6), ui.px(6));
        LinearLayout h = ui.row();
        TextView t = ui.text("MENU", 12, Color.argb(153, 255, 255, 255));
        t.setTypeface(Ui.MEDIUM);
        t.setPadding(ui.px(8), 0, 0, 0);
        h.addView(t, ui.grow(-2));
        h.addView(ui.icon("x", "Close menu", 16, Color.argb(178, 255, 255, 255), () -> showMenu(false)), ui.size(44, 36));
        m.addView(h);
        Mode[] all = Mode.values();
        LinearLayout row = null;
        for (int i = 0; i < 15; i++) {
            if (i % 3 == 0) { row = ui.row(); m.addView(row, new LinearLayout.LayoutParams(-1, 0, 1)); }
            if (i >= all.length) { row.addView(new View(s.getContext()), ui.m(new LinearLayout.LayoutParams(0, -1, 1), 3, 3, 3, 3)); continue; }
            Mode x = all[i];
            boolean on2 = x == mode;
            LinearLayout b = ui.col();
            b.setGravity(Gravity.CENTER);
            b.setBackground(ui.ripple(ui.round(on2 ? CREAM : Color.rgb(51, 51, 51), 10, false), 10));
            TextView g = ui.text(x.glyph, 17, on2 ? NAVY : Color.WHITE), n = ui.text(x.key + ". " + x.title, 11, on2 ? NAVY : Color.WHITE);
            g.setTypeface(Ui.MEDIUM); n.setTypeface(Ui.MEDIUM);
            g.setGravity(Gravity.CENTER); n.setGravity(Gravity.CENTER);
            g.setIncludeFontPadding(false);
            b.addView(g);
            b.addView(n);
            b.setContentDescription(x.title);
            b.setOnClickListener(v -> switchMode(x));
            row.addView(b, ui.m(new LinearLayout.LayoutParams(0, -1, 1), 3, 3, 3, 3));
        }
        menu = m;
        panel.addView(menu);
        layoutParts();
    }

    void switchMode(Mode m) {
        showMenu(false);
        mode = m;
        s.prefs.edit().putInt("calc-mode", m.ordinal()).apply();
        tokens.clear(); cursor = 0; result = null; resultNote = null; hint = null; errorText = null; justEvaluated = false; prompt = null;
        formBuffer.clear();
        editingStore = null;
        env.complexMode = m == Mode.COMPLEX;
        builtBase = null;
        forms.ensureSelection(m);
        // number keys first in grid modes
        if (m.isForm()) page = 1;
        refreshAll();
    }

    // MARK: panels

    /** a list to pick from (constants, conversions, memories, OPTN): sections of rows */
    static final class Section {
        final String title;
        final List<Ui.Item> rows = new ArrayList<>();
        Section(String t) { title = t; }
        Section add(String name, String sub, Runnable run) { rows.add(new Ui.Item(null, name, run).sub(sub)); return this; }
    }

    private void list(String name, List<Section> sections) {
        LinearLayout l = ui.col();
        l.setPadding(ui.px(8), 0, ui.px(8), ui.px(12));
        Ui.Pop[] p = new Ui.Pop[1];
        int rows = 0;
        for (Section sec : sections) {
            if (!sec.title.isEmpty()) { TextView h = ui.head(sec.title); h.setPadding(ui.px(14), ui.px(10), ui.px(14), ui.px(4)); l.addView(h); }
            for (Ui.Item it : sec.rows) { l.addView(ui.menuRow(it, () -> p[0].close())); rows++; }
        }
        p[0] = ui.sheet(name, ui.scroll(l), 340, Math.min(560, rows * 46 + sections.size() * 34 + 90));
    }

    void insertFromPanel(String t) {
        if (mode.isForm() || editingStore != null) formBuffer.add(t);
        else {
            if (justEvaluated) { tokens.clear(); cursor = 0; justEvaluated = false; }
            insert(t);
            liveResult();
        }
        refreshScreen();
        paintKeys();
    }

    private Runnable ins(String t) { return () -> insertFromPanel(t); }
    private static String wj(String t) { return CalcMath.WJ + t + CalcMath.WJ; }

    void openConstants() {
        List<Section> l = new ArrayList<>();
        Section cur = null;
        for (CalcMath.Constant c : CalcMath.CONSTANTS) {
            if (cur == null || !cur.title.equals(c.group)) l.add(cur = new Section(c.group));
            cur.add(c.symbol + "   " + c.name, CalcMath.decimal(c.value, new CalcMath.Setup()), ins(wj(c.symbol)));
        }
        list("Constants", l);
    }

    void openConversions() {
        List<Section> l = new ArrayList<>();
        Section cur = null;
        for (CalcMath.Conversion c : CalcMath.CONVERSIONS) {
            if (cur == null || !cur.title.equals(c.group)) l.add(cur = new Section(c.group));
            cur.add(c.label, "", ins(wj(c.label)));
        }
        list("Conversions", l);
    }

    private void openAngleMarks() {
        list("Angle", Arrays.asList(new Section("Mark a number as").add("° degrees", "", ins("°")).add("ʳ radians", "", ins("ʳ")).add("ᵍ grads", "", ins("ᵍ"))));
    }

    private void openRecall() {
        Section v = new Section("Tap to use");
        for (String n : CalcMath.VARS) v.add(n, CalcMath.show(CalcMath.CVal.s(env.vars.getOrDefault(n, new CalcMath.Cx(0))), setup, setup.exact), ins(n));
        list("Memories", Arrays.asList(v));
    }

    void openReset() {
        list("Reset", Arrays.asList(new Section("")
            .add("Setup", "settings back to start", () -> { setup = new CalcMath.Setup(); saveSetup(); refreshAll(); })
            .add("Memory", "A–F, M, X, Y and Ans", () -> { env.vars.clear(); env.ans = CalcMath.CVal.s(0); saveVars(); refreshAll(); })
            .add("Initialize all", "settings, memories, history, data", () -> {
                setup = new CalcMath.Setup(); saveSetup();
                env.setup = setup; env.vars.clear(); env.ans = CalcMath.CVal.s(0); env.mats.clear(); env.vcts.clear();
                saveVars(); history.clear(); saveHistory();
                forms.reset();
                switchMode(Mode.CALCULATE);
            })));
    }

    private void choose(LinearLayout l, String name, String[] options, int selected, java.util.function.IntConsumer pick) {
        if (name != null) l.addView(ui.head(name));
        LinearLayout seg = ui.segments(options, selected, i -> { pick.accept(i); saveSetup(); refreshAll(); });
        l.addView(seg, ui.m(Ui.full(), 0, name == null ? 6 : 0, 0, 0));
    }

    void openSetup() {
        LinearLayout l = ui.col();
        l.setPadding(ui.px(18), 0, ui.px(18), ui.px(18));
        choose(l, "Input / Output", new String[] {"Math (fractions, √, π)", "Decimal"}, setup.exact ? 0 : 1, i -> setup.exact = i == 0);
        choose(l, "Angle unit", new String[] {"Degree", "Radian", "Gradian"}, setup.angle, i -> setup.angle = i);
        choose(l, "Number format", new String[] {"Norm 1", "Norm 2", "Fix", "Sci"}, setup.fix != null ? 2 : setup.sci != null ? 3 : setup.norm - 1, i -> {
            setup.fix = i == 2 ? (setup.fix == null ? 2 : setup.fix) : null;
            setup.sci = i == 3 ? (setup.sci == null ? 4 : setup.sci) : null;
            if (i < 2) setup.norm = i + 1;
        });
        choose(l, null, new String[] {"0", "1", "2", "3", "4", "5", "6", "7", "8", "9"}, setup.fix != null ? setup.fix : setup.sci != null ? setup.sci % 10 : -1, i -> {
            if (setup.sci != null) setup.sci = i == 0 ? 10 : i; else setup.fix = i;
        });
        choose(l, "Fraction result", new String[] {"d/c (17/12)", "a b/c (1 5/12)"}, setup.mixed ? 1 : 0, i -> setup.mixed = i == 1);
        choose(l, "Complex result", new String[] {"a+bi", "r∠θ"}, setup.polar ? 1 : 0, i -> setup.polar = i == 1);
        choose(l, "Engineer symbol", new String[] {"Off", "On (k, M, m, μ …)"}, setup.engSymbol ? 1 : 0, i -> setup.engSymbol = i == 1);
        choose(l, "Statistics · frequency column", new String[] {"Off", "On"}, setup.freq ? 1 : 0, i -> setup.freq = i == 1);
        choose(l, "Equation · complex roots", new String[] {"Off", "On"}, setup.eqComplex ? 1 : 0, i -> setup.eqComplex = i == 1);
        choose(l, "Table", new String[] {"f(x)", "f(x), g(x)"}, setup.tableG ? 1 : 0, i -> setup.tableG = i == 1);
        choose(l, "Decimal mark · digit separator", new String[] {"Dot", "Comma"}, setup.commaDecimal ? 1 : 0, i -> setup.commaDecimal = i == 1);
        choose(l, null, new String[] {"No separator", "1,234,567"}, setup.digitSep ? 1 : 0, i -> setup.digitSep = i == 1);
        ui.sheet("Setup", ui.scroll(l), 380, 640);
    }

    /** OPTN: each mode's extra functions */
    void openOptions() {
        List<Section> l = new ArrayList<>();
        switch (mode) {
            case COMPLEX:
                l.add(new Section("Complex").add("Argument", "Arg(", ins("Arg(")).add("Conjugate", "Conjg(", ins("Conjg(")).add("Real part", "ReP(", ins("ReP("))
                    .add("Imaginary part", "ImP(", ins("ImP(")).add("i", "", ins("i")).add("∠ (polar entry)", "", ins("∠")));
                l.add(new Section("Show answers as").add("r∠θ", "", () -> { setup.polar = true; saveSetup(); refreshAll(); }).add("a+bi", "", () -> { setup.polar = false; saveSetup(); refreshAll(); }));
                break;
            case MATRIX: {
                Section def = new Section("Define / edit"), use = new Section("Use");
                for (String n : new String[] {"MatA", "MatB", "MatC", "MatD"}) { double[][] m = env.mats.get(n); def.add(n, m == null ? "empty" : m.length + "×" + m[0].length, () -> editStore(n)); }
                for (String n : new String[] {"MatA", "MatB", "MatC", "MatD", "MatAns"}) use.add(n, "", ins(n));
                l.add(def); l.add(use);
                l.add(new Section("Functions").add("Determinant", "det(", ins("det(")).add("Transpose", "Trn(", ins("Trn(")).add("Identity", "Identity(", ins("Identity(")).add("Inverse", "⁻¹", ins("⁻¹")));
                break;
            }
            case VECTOR: {
                Section def = new Section("Define / edit"), use = new Section("Use");
                for (String n : new String[] {"VctA", "VctB", "VctC", "VctD"}) { double[] v = env.vcts.get(n); def.add(n, v == null ? "empty" : v.length + "D", () -> editStore(n)); }
                for (String n : new String[] {"VctA", "VctB", "VctC", "VctD", "VctAns"}) use.add(n, "", ins(n));
                l.add(def); l.add(use);
                l.add(new Section("Functions").add("Dot product", "•", ins("•")).add("Cross product", "×", ins("×")).add("Angle", "Angle(", ins("Angle("))
                    .add("Unit vector", "UnitV(", ins("UnitV(")).add("Length", "Abs(", ins("Abs(")));
                break;
            }
            case BASE_N:
                l.add(new Section("Logic").add("and", "", ins(" and ")).add("or", "", ins(" or ")).add("xor", "", ins(" xor ")).add("xnor", "", ins(" xnor ")).add("Not", "", ins("Not(")).add("Neg", "", ins("Neg(")));
                l.add(new Section("Mark a number").add("decimal d", "", ins("d")).add("hex h", "", ins("h")).add("binary b", "", ins("b")).add("octal o", "", ins("o")));
                break;
            case CALCULATE: {
                Section h = new Section("Hyperbolic");
                for (String f : new String[] {"sinh", "cosh", "tanh", "sinh⁻¹", "cosh⁻¹", "tanh⁻¹"}) h.add(f, "", ins(f + "("));
                l.add(h);
                l.add(new Section("Numbers").add("GCD", "GCD(a, b)", ins("GCD(")).add("LCM", "LCM(a, b)", ins("LCM(")).add("Int", "whole part", ins("Int(")).add("Intg", "floor", ins("Intg("))
                    .add("RanInt", "RanInt(a, b)", ins("RanInt(")).add("Ran#", "0 – 0.999", ins("Ran#")));
                l.add(new Section("Probability").add("nPr", "", ins("ᴘ")).add("nCr", "", ins("ᴄ")).add("x!", "", ins("!")));
                l.add(new Section("Angle marks").add("°", "", ins("°")).add("ʳ", "", ins("ʳ")).add("ᵍ", "", ins("ᵍ")));
                l.add(new Section("Earlier answers").add("Ans", "", ins("Ans")).add("PreAns", "the one before", ins("PreAns")));
                break;
            }
            default: l = forms.options();
        }
        list("OPTN", l);
    }

    private void editStore(String name) {
        editingStore = name;
        if (name.startsWith("Mat") && !env.mats.containsKey(name)) env.mats.put(name, new double[2][2]);
        if (name.startsWith("Vct") && !env.vcts.containsKey(name)) env.vcts.put(name, new double[2]);
        forms.selected = "st:0:0";
        formBuffer.clear();
        page = 1;
        refreshAll();
    }

    // MARK: putting answers on the page

    private void toPageText(String text) {
        s.typing.insert(text);
        ui.toast("Put on the page");
    }

    void putMenu(View at) {
        List<Ui.Item> items = new ArrayList<>();
        if (mode.isForm() || editingStore != null) {
            String text = forms.resultText();
            if (!text.isEmpty()) {
                items.add(new Ui.Item("text-cursor-input", "Put results on page", () -> toPageText(text)));
                items.add(new Ui.Item("copy", "Copy results", () -> s.clip.text(text)));
            }
            android.graphics.Bitmap img = forms.graph();
            if (img != null) items.add(new Ui.Item("image-down", "Put graph on page", () -> {
                double[] p = new double[2];
                EdConfig.Page q = s.pages.centrePage(p);
                if (q != null) s.pictures.store(img, q, p[0], p[1], Math.min(360, q.w * 0.6));
            }));
            if (items.isEmpty()) items.add(new Ui.Item(null, "Nothing to put on the page yet", null).off(true));
        } else {
            String shown = shownResult();
            String answer = errorText == null && shown != null ? shown : "", sum = shownExpr(tokens, null);
            if (answer.isEmpty()) items.add(new Ui.Item(null, "Work out a sum first", null).off(true));
            else {
                String extra = resultNote == null ? "" : "\n" + resultNote;
                items.add(new Ui.Item("text-cursor-input", "Put answer on page", () -> toPageText(answer)));
                if (!sum.isEmpty()) items.add(new Ui.Item("equal", "Put working on page", () -> toPageText(sum + " = " + answer + extra)).sub(sum + " = " + answer));
                items.add(Ui.LINE);
                items.add(new Ui.Item("copy", "Copy answer", () -> s.clip.text(answer)));
                items.add(new Ui.Item("square-function", "Copy as LaTeX", () -> s.clip.text(CalcMath.latex(sum.isEmpty() ? answer : sum + " = " + answer))));
                if (!history.isEmpty()) items.add(new Ui.Item("clock", "History", () -> historyMenu(at)));
            }
        }
        ui.menu(at, null, items, 260);
    }

    private void historyMenu(View at) {
        List<Ui.Item> l = new ArrayList<>();
        for (String[] h : history.subList(0, Math.min(12, history.size()))) l.add(new Ui.Item(null, h[1], () -> {
            setTokens(splitTokens(h[0]));
            justEvaluated = false;
            evaluate();
            refreshScreen();
        }).sub(h[0].replace(CalcMath.WJ, "")));
        ui.menu(at, "History", l, 260);
    }
}
