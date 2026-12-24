package com.ponpaul.orbit.nativeplugin.editor;

import android.annotation.SuppressLint;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.Path;
import android.text.InputType;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.ScaleGestureDetector;
import android.view.View;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.GridLayout;
import android.widget.LinearLayout;
import android.widget.TextView;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import org.json.JSONArray;

/** a calculator over the page (drag it by its title): sums, pharmacy sums, a graph and a table of values; any answer
 *  goes onto the page with one tap */
final class Calculator {
    private final EditorScreen s;
    private final Ui ui;
    private static View open;
    private LinearLayout box, body;
    private TextView out;
    private EditText in;
    private int tab;
    private boolean second;
    private static final Map<String, Double> vars = new HashMap<>();
    private static final List<String[]> past = new ArrayList<>();
    Calculator(EditorScreen s) { this.s = s; ui = s.ui; }
    private boolean deg() { return s.prefs.getBoolean("calc-deg", true); }

    void open() {
        if (open != null) { ((android.view.ViewGroup) open.getParent()).removeView(open); open = null; }
        box = ui.col();
        box.setBackground(ui.round(ui.dark ? Color.rgb(36, 36, 38) : Color.WHITE, 20, true));
        box.setClipToOutline(true);
        box.setElevation(ui.px(18));
        box.setClickable(true);
        LinearLayout h = ui.row();
        h.setPadding(ui.px(14), ui.px(4), ui.px(4), 0);
        View grip = ui.icon("grip-horizontal", "Move the calculator", 18, ui.soft, null);
        h.addView(grip, ui.size(36, 42));
        TextView t = ui.text("Calculator", 16, ui.ink);
        t.setTypeface(Ui.MEDIUM);
        h.addView(t, ui.grow(-2));
        FrameLayout hist = ui.icon("history", "Past answers", 18, ui.ink, null);
        hist.setOnClickListener(v -> history(hist));
        h.addView(hist, ui.size(42, 42));
        h.addView(ui.icon("x", "Close calculator", 18, ui.ink, this::close), ui.size(42, 42));
        box.addView(h);
        LinearLayout tabs = ui.col();
        tabs.setPadding(ui.px(12), 0, ui.px(12), ui.px(4));
        tabs.addView(ui.segments(new String[] {"Sums", "Pharmacy", "Graph", "Table"}, 0, i -> { tab = i; fill(); }));
        box.addView(tabs);
        body = ui.col();
        body.setPadding(ui.px(12), ui.px(4), ui.px(12), ui.px(12));
        box.addView(body);
        FrameLayout.LayoutParams p = new FrameLayout.LayoutParams(Math.min(s.getWidth() - ui.px(16), ui.px(348)), -2, Gravity.TOP | Gravity.LEFT);
        p.leftMargin = Math.max(ui.px(8), s.getWidth() - p.width - ui.px(16));
        p.topMargin = (int) s.pages.topInset + ui.px(10);
        s.addView(box, p);
        open = box;
        drag(h, p);
        fill();
        box.setAlpha(0);
        box.animate().alpha(1).setDuration(150).start();
        box.post(() -> { if (box.getBottom() > s.getHeight() - s.navBottom - ui.px(4)) { p.topMargin = Math.max(s.topInsetPx + ui.px(4), s.getHeight() - s.navBottom - box.getHeight() - ui.px(8)); box.setLayoutParams(p); } });
    }
    static boolean closeOpen() { if (open == null) return false; ((android.view.ViewGroup) open.getParent()).removeView(open); open = null; return true; }
    private void close() { s.removeView(box); open = null; }
    @SuppressLint("ClickableViewAccessibility")
    private void drag(View h, FrameLayout.LayoutParams p) {
        float[] o = new float[4];
        View.OnTouchListener l = (v, e) -> {
            if (e.getActionMasked() == MotionEvent.ACTION_DOWN) { o[0] = e.getRawX(); o[1] = e.getRawY(); o[2] = p.leftMargin; o[3] = p.topMargin; }
            else if (e.getActionMasked() == MotionEvent.ACTION_MOVE) { p.leftMargin = (int) Math.max(-box.getWidth() * 0.4f, Math.min(s.getWidth() - box.getWidth() * 0.5f, o[2] + e.getRawX() - o[0])); p.topMargin = (int) Math.max(s.topInsetPx, Math.min(s.getHeight() - ui.px(80), o[3] + e.getRawY() - o[1])); box.setLayoutParams(p); }
            return true;
        };
        h.setOnTouchListener(l);
        ((android.view.ViewGroup) h).getChildAt(0).setOnTouchListener(l);
    }

    private void fill() {
        body.removeAllViews();
        switch (tab) { case 1: pharmacy(0); break; case 2: graph(); break; case 3: table(); break; default: sums(); }
    }

    // MARK: sums

    private void sums() {
        in = new EditText(s.getContext());
        in.setTextSize(22);
        in.setTextColor(ui.ink);
        in.setHint("0");
        in.setHintTextColor(ui.soft);
        in.setBackground(null);
        in.setSingleLine(true);
        in.setShowSoftInputOnFocus(false);
        in.setGravity(Gravity.END | Gravity.CENTER_VERTICAL);
        in.setPadding(ui.px(4), 0, ui.px(4), 0);
        in.setContentDescription("Sum");
        out = ui.text("", 30, ui.ink);
        out.setGravity(Gravity.END);
        out.setSingleLine(true);
        out.setPadding(ui.px(4), 0, ui.px(4), ui.px(6));
        out.setContentDescription("Answer");
        body.addView(in, ui.size(-1, 40));
        body.addView(out, Ui.full());
        in.addTextChangedListener(new android.text.TextWatcher() {
            @Override public void beforeTextChanged(CharSequence a, int b, int c, int d) {}
            @Override public void onTextChanged(CharSequence a, int b, int c, int d) {}
            @Override public void afterTextChanged(android.text.Editable e) { preview(); }
        });
        LinearLayout tools = ui.row();
        tools.addView(ui.chip(deg() ? "Deg" : "Rad", false, () -> { s.prefs.edit().putBoolean("calc-deg", !deg()).apply(); String t = in.getText().toString(); fill(); in.setText(t); in.setSelection(t.length()); }), ui.m(ui.size(-2, 32), 0, 0, 6, 0));
        tools.addView(ui.chip("2nd", second, () -> { second = !second; String t = in.getText().toString(); fill(); in.setText(t); in.setSelection(t.length()); }), ui.m(ui.size(-2, 32), 0, 0, 6, 0));
        tools.addView(new View(s.getContext()), ui.grow(1));
        tools.addView(ui.chip("To page", false, this::toPage), ui.size(-2, 32));
        body.addView(tools, ui.m(Ui.full(), 0, 0, 0, 8));
        String[][] k = {second ? new String[] {"asin", "acos", "atan", "x³", "∛"} : new String[] {"sin", "cos", "tan", "x²", "√"}, second ? new String[] {"exp", "10ˣ", "e", "x⁻¹", "!"} : new String[] {"ln", "log", "π", "^", "%"},
            {"7", "8", "9", "⌫", "AC"}, {"4", "5", "6", "×", "÷"}, {"1", "2", "3", "+", "−"}, {"0", ".", "(", ")", "="}, {"Ans", "×10ˣ", "◀", "▶", "Copy"}};
        for (String[] r : k) {
            LinearLayout l = ui.row();
            for (String x : r) {
                boolean fn = !x.matches("[0-9.]"), eq = x.equals("=");
                TextView b = ui.text(x, x.length() > 3 ? 14 : 18, eq ? ui.onAccent : x.equals("AC") || x.equals("⌫") ? ui.red : ui.ink);
                b.setGravity(Gravity.CENTER);
                b.setBackground(ui.ripple(ui.round(eq ? ui.accent : fn ? ui.fill : ui.dark ? Color.rgb(78, 78, 82) : Color.rgb(228, 230, 234), 12, false), 12));
                b.setContentDescription(x.equals("⌫") ? "Delete" : x.equals("AC") ? "Clear" : x.equals("=") ? "Equals" : x);
                b.setOnClickListener(v -> key(x));
                l.addView(b, ui.m(ui.grow(42), 2.5, 2.5, 2.5, 2.5));
            }
            body.addView(l);
        }
        in.requestFocus();
        preview();
    }
    void key(String x) {
        int a = Math.max(0, in.getSelectionStart());
        android.text.Editable e = in.getText();
        switch (x) {
            case "AC": e.clear(); return;
            case "⌫": if (a > 0) { int n = 1; for (String f : new String[] {"asin(", "acos(", "atan(", "sin(", "cos(", "tan(", "log(", "exp(", "ln(", "√(", "Ans", "×10^"}) if (e.subSequence(0, a).toString().endsWith(f)) { n = f.length(); break; } e.delete(a - n, a); } return;
            case "=": done(); return;
            case "◀": in.setSelection(Math.max(0, a - 1)); return;
            case "▶": in.setSelection(Math.min(e.length(), a + 1)); return;
            case "Copy": if (out.getText().length() > 0) s.clip.text(out.getText().toString()); return;
            default:
        }
        String t = x;
        if (x.matches("a?(sin|cos|tan)|ln|log|exp")) t = x + "(";
        if (x.equals("√")) t = "√(";
        if (x.equals("∛")) t = "cbrt(";
        if (x.equals("x²")) t = "^2";
        if (x.equals("x³")) t = "^3";
        if (x.equals("x⁻¹")) t = "^-1";
        if (x.equals("10ˣ")) t = "10^";
        if (x.equals("×10ˣ")) t = "×10^";
        // carrying on from an answer
        if (e.length() == 0 && t.matches("[+×÷−^!%].*") && !t.equals("−") && vars.containsKey("Ans")) t = "Ans" + t;
        e.insert(a, t);
    }
    private void preview() {
        String t = in.getText().toString();
        if (t.isEmpty()) { out.setText(""); return; }
        try { out.setText(CalcMath.show(CalcMath.eval(t, deg(), vars))); out.setTextColor(ui.soft); } catch (Exception e) { out.setText(""); }
    }
    private void done() {
        String t = in.getText().toString();
        try {
            double v = CalcMath.eval(t, deg(), vars);
            vars.put("Ans", v);
            past.add(0, new String[] {t, CalcMath.show(v)});
            while (past.size() > 60) past.remove(past.size() - 1);
            out.setText(CalcMath.show(v));
            out.setTextColor(ui.ink);
            in.selectAll();
        } catch (Exception e) { out.setText(""); ui.toast(e.getMessage() == null ? "Check the sum" : e.getMessage()); }
    }
    private void toPage() {
        String t = in.getText().toString(), o = out.getText().toString();
        if (o.isEmpty()) { ui.toast("Work something out first"); return; }
        s.typing.insert(t + " = " + o);
    }
    private void history(View at) {
        List<Ui.Item> l = new ArrayList<>();
        if (past.isEmpty()) l.add(new Ui.Item(null, "No answers yet", null).off(true));
        for (String[] p : past.subList(0, Math.min(20, past.size()))) l.add(new Ui.Item(null, p[1], () -> { if (tab != 0) return; in.getText().insert(Math.max(0, in.getSelectionStart()), p[1]); }).sub(p[0]));
        if (!past.isEmpty()) { l.add(Ui.LINE); l.add(new Ui.Item("trash-2", "Clear", past::clear).danger()); }
        ui.menu(at, "Past answers", l, 260);
    }

    // MARK: pharmacy

    private boolean female;
    private void pharmacy(int k) {
        body.removeAllViews();
        body.addView(ui.segments(CalcMath.PHARM, k, this::pharmacy), ui.m(Ui.full(), 0, 4, 0, 0));
        String[] n = CalcMath.PHARM_IN[k];
        EditText[] f = new EditText[n.length];
        TextView r = ui.text(CalcMath.PHARM_HINT[k], 17, ui.ink);
        r.setPadding(ui.px(4), ui.px(12), ui.px(4), ui.px(8));
        r.setLineSpacing(0, 1.2f);
        Runnable go = () -> {
            Double[] v = new Double[4];
            for (int i = 0; i < f.length; i++) try { v[i] = CalcMath.eval(f[i].getText().toString(), true, vars); } catch (Exception e) { v[i] = null; }
            String o = CalcMath.pharmacy(k, v, female);
            r.setText(o == null ? CalcMath.PHARM_HINT[k] : o);
            r.setTextColor(o == null ? ui.soft : ui.ink);
            r.setTextSize(o == null ? 13.5f : 18);
        };
        if (k == 3) body.addView(ui.segments(new String[] {"Male", "Female"}, female ? 1 : 0, i -> { female = i == 1; go.run(); }), ui.m(Ui.full(), 0, 8, 0, 0));
        for (int i = 0; i < n.length; i++) {
            LinearLayout l = ui.row();
            l.addView(ui.text(n[i], 15, ui.ink), ui.grow(-2));
            f[i] = ui.field("", "");
            f[i].setContentDescription(n[i]);
            f[i].setInputType(InputType.TYPE_CLASS_NUMBER | InputType.TYPE_NUMBER_FLAG_DECIMAL);
            f[i].addTextChangedListener(new android.text.TextWatcher() {
                @Override public void beforeTextChanged(CharSequence a, int b, int c, int d) {}
                @Override public void onTextChanged(CharSequence a, int b, int c, int d) {}
                @Override public void afterTextChanged(android.text.Editable e) { go.run(); }
            });
            l.addView(f[i], ui.size(130, 42));
            body.addView(l, ui.m(Ui.full(), 0, 7, 0, 0));
        }
        body.addView(r);
        body.addView(ui.button("To page", false, () -> {
            StringBuilder b = new StringBuilder(CalcMath.PHARM[k]).append(k == 3 ? female ? " (female)" : " (male)" : "").append(": ");
            for (int i = 0; i < n.length; i++) if (f[i].getText().length() > 0) b.append(i > 0 ? ", " : "").append(n[i]).append(" ").append(f[i].getText());
            s.typing.insert(b + "\n" + r.getText());
        }), Ui.full());
        TextView w = ui.hint("Check every dose against your reference before using it.");
        body.addView(w);
        go.run();
    }

    // MARK: graph

    private static String fx = "x^2−3", gx = "";
    private void graph() {
        Plot p = new Plot();
        String[] cur = {fx, gx};
        for (int i = 0; i < 2; i++) {
            final int k = i;
            LinearLayout l = ui.row();
            TextView n = ui.text(i == 0 ? "y =" : "y₂ =", 16, i == 0 ? Color.rgb(10, 132, 255) : Color.rgb(255, 69, 58));
            l.addView(n, ui.size(42, -2));
            EditText f = ui.field(i == 0 ? "x^2−3" : "sin(x)", cur[i]);
            f.setContentDescription(i == 0 ? "First graph" : "Second graph");
            f.addTextChangedListener(new android.text.TextWatcher() {
                @Override public void beforeTextChanged(CharSequence a, int b, int c, int d) {}
                @Override public void onTextChanged(CharSequence a, int b, int c, int d) {}
                @Override public void afterTextChanged(android.text.Editable e) { if (k == 0) fx = e.toString(); else gx = e.toString(); p.invalidate(); }
            });
            l.addView(f, ui.grow(42));
            body.addView(l, ui.m(Ui.full(), 0, 6, 0, 0));
        }
        body.addView(p, ui.m(ui.size(-1, 280), 0, 8, 0, 0));
        LinearLayout r = ui.row();
        r.addView(ui.button("Reset view", false, () -> { p.cx = p.cy = 0; p.span = 10; p.invalidate(); }), ui.grow(-2));
        r.addView(ui.button("To page", false, () -> { android.graphics.Bitmap b = android.graphics.Bitmap.createBitmap(p.getWidth(), p.getHeight(), android.graphics.Bitmap.Config.ARGB_8888); Canvas c = new Canvas(b); p.paper = true; p.draw(c); p.paper = false; double[] at = new double[2]; EdConfig.Page q = s.pages.centrePage(at); s.pictures.store(b, q, at[0], at[1], Math.min(300, q.w * 0.6)); }), ui.m(ui.grow(-2), 10, 0, 0, 0));
        body.addView(r, ui.m(Ui.full(), 0, 8, 0, 0));
    }
    @SuppressLint("ViewConstructor")
    private final class Plot extends View {
        double cx = 0, cy = 0, span = 10;
        boolean paper;
        private float lx, ly, tx = -1;
        private final Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final ScaleGestureDetector z = new ScaleGestureDetector(s.getContext(), new ScaleGestureDetector.SimpleOnScaleGestureListener() { @Override public boolean onScale(ScaleGestureDetector d) { span = Math.max(0.02, Math.min(5000, span / d.getScaleFactor())); invalidate(); return true; } });
        Plot() { super(s.getContext()); setContentDescription("Graph: drag to move, pinch to zoom, tap for a value"); }
        private double step() { double r = span / 5, m = Math.pow(10, Math.floor(Math.log10(r))); return r / m > 5 ? m * 10 : r / m > 2 ? m * 5 : r / m > 1 ? m * 2 : m; }
        @Override protected void onDraw(Canvas c) {
            float W = getWidth(), H = getHeight();
            double k = W / (span * 2);
            int ink = paper ? Color.rgb(29, 29, 31) : ui.ink;
            p.setStyle(Paint.Style.FILL);
            p.setColor(paper ? Color.WHITE : ui.fill);
            c.drawRoundRect(0, 0, W, H, ui.px(12), ui.px(12), p);
            p.setTextSize(ui.px(10));
            double st = step();
            for (double x = Math.ceil((cx - span) / st) * st; x <= cx + span; x += st) {
                float sx = (float) (W / 2 + (x - cx) * k);
                p.setColor(ink); p.setAlpha(Math.abs(x) < st / 100 ? 160 : 26); p.setStrokeWidth(ui.px(1)); c.drawLine(sx, 0, sx, H, p);
                p.setAlpha(130); if (Math.abs(x) > st / 100) c.drawText(CalcMath.show(Math.round(x / st) * st), sx + 3, (float) Math.max(ui.px(10), Math.min(H - 4, H / 2 + cy * k + ui.px(11))), p);
            }
            double sy0 = H / 2 / k;
            for (double y = Math.ceil((cy - sy0) / st) * st; y <= cy + sy0; y += st) {
                float sy = (float) (H / 2 - (y - cy) * k);
                p.setColor(ink); p.setAlpha(Math.abs(y) < st / 100 ? 160 : 26); c.drawLine(0, sy, W, sy, p);
                p.setAlpha(130); if (Math.abs(y) > st / 100) c.drawText(CalcMath.show(Math.round(y / st) * st), (float) Math.max(3, Math.min(W - ui.px(24), W / 2 - cx * k + 4)), sy - 3, p);
            }
            Map<String, Double> v = new HashMap<>(vars);
            String[] f = {fx, gx};
            int[] col = {Color.rgb(10, 132, 255), Color.rgb(255, 69, 58)};
            for (int i = 0; i < 2; i++) {
                if (f[i].trim().isEmpty()) continue;
                Path q = new Path();
                boolean pen = false;
                double last = 0;
                for (float sx = 0; sx <= W; sx += 1.5f) {
                    double x = cx + (sx - W / 2) / k, y;
                    v.put("x", x);
                    try { y = CalcMath.eval(f[i], false, v); } catch (Exception e) { pen = false; continue; }
                    float sy = (float) (H / 2 - (y - cy) * k);
                    // a jump (tan, 1/x) isn't joined
                    if (pen && Math.abs(sy - last) > H * 1.5) pen = false;
                    float yy = Math.max(-H * 3, Math.min(H * 4, sy));
                    if (pen) q.lineTo(sx, yy); else q.moveTo(sx, yy);
                    pen = true; last = sy;
                }
                p.setStyle(Paint.Style.STROKE); p.setStrokeWidth(ui.px(2.4)); p.setColor(col[i]);
                c.save(); c.clipRect(0, 0, W, H); c.drawPath(q, p); c.restore();
                p.setStyle(Paint.Style.FILL);
                if (tx >= 0 && !paper) {
                    double x = cx + (tx - W / 2) / k;
                    v.put("x", x);
                    try { double y = CalcMath.eval(f[i], false, v); float sy = (float) (H / 2 - (y - cy) * k); c.drawCircle(tx, sy, ui.px(5), p); p.setTextSize(ui.px(12)); c.drawText("(" + CalcMath.show(Math.round(x * 1000) / 1000.0) + ", " + CalcMath.show(Math.round(y * 1000) / 1000.0) + ")", Math.min(W - ui.px(110), tx + ui.px(8)), Math.max(ui.px(14), Math.min(H - 6, sy - ui.px(8))), p); p.setTextSize(ui.px(10)); } catch (Exception ignored) {}
                }
            }
        }
        @SuppressLint("ClickableViewAccessibility")
        @Override public boolean onTouchEvent(MotionEvent e) {
            getParent().requestDisallowInterceptTouchEvent(true);
            z.onTouchEvent(e);
            double k = getWidth() / (span * 2);
            if (e.getActionMasked() == MotionEvent.ACTION_DOWN) { lx = e.getX(); ly = e.getY(); tx = -1; }
            else if (e.getActionMasked() == MotionEvent.ACTION_MOVE && e.getPointerCount() == 1 && !z.isInProgress()) { cx -= (e.getX() - lx) / k; cy += (e.getY() - ly) / k; lx = e.getX(); ly = e.getY(); }
            else if (e.getActionMasked() == MotionEvent.ACTION_UP && e.getEventTime() - e.getDownTime() < 220) tx = e.getX();
            else if (e.getActionMasked() == MotionEvent.ACTION_POINTER_UP) { lx = e.getX(e.getActionIndex() == 0 ? 1 : 0); ly = e.getY(e.getActionIndex() == 0 ? 1 : 0); }
            invalidate();
            return true;
        }
    }

    // MARK: a table of values

    private void table() {
        LinearLayout l = ui.row();
        l.addView(ui.text("y =", 16, ui.ink), ui.size(38, -2));
        EditText f = ui.field("x^2", fx);
        f.setContentDescription("Formula with x");
        l.addView(f, ui.grow(42));
        body.addView(l, ui.m(Ui.full(), 0, 6, 0, 0));
        LinearLayout r = ui.row();
        EditText[] n = new EditText[3];
        String[] h = {"From", "To", "Step"}, d = {"-3", "3", "1"};
        for (int i = 0; i < 3; i++) { LinearLayout c = ui.col(); c.addView(ui.hint(h[i])); n[i] = ui.field("", d[i]); n[i].setContentDescription(h[i]); c.addView(n[i], ui.size(-1, 42)); r.addView(c, ui.m(ui.grow(-2), i == 0 ? 0 : 6, 0, 0, 0)); }
        body.addView(r);
        LinearLayout g = ui.col();
        Runnable go = () -> {
            g.removeAllViews();
            fx = f.getText().toString();
            try {
                double a = CalcMath.eval(n[0].getText().toString(), true, vars), b = CalcMath.eval(n[1].getText().toString(), true, vars), st = Math.abs(CalcMath.eval(n[2].getText().toString(), true, vars));
                if (st == 0 || (b - a) / st > 200) { g.addView(ui.hint("That's too many rows")); return; }
                Map<String, Double> v = new HashMap<>(vars);
                for (double x = a; x <= b + st * 1e-9; x += st) {
                    double xx = Math.round(x * 1e9) / 1e9;
                    v.put("x", xx);
                    String y;
                    try { y = CalcMath.show(CalcMath.eval(fx, deg(), v)); } catch (Exception e) { y = "–"; }
                    LinearLayout q = ui.row();
                    q.setMinimumHeight(ui.px(30));
                    TextView p = ui.text(CalcMath.show(xx), 15, ui.soft), z = ui.text(y, 15, ui.ink);
                    p.setGravity(Gravity.CENTER); z.setGravity(Gravity.CENTER);
                    q.addView(p, ui.grow(-2)); q.addView(z, ui.grow(-2));
                    g.addView(q);
                }
            } catch (Exception e) { g.addView(ui.hint("Fill in the formula, from, to and step")); }
        };
        body.addView(ui.button("Work it out", true, go), ui.m(Ui.full(), 0, 8, 0, 6));
        View sc = ui.scroll(g);
        body.addView(sc, ui.size(-1, 190));
        body.addView(ui.button("To page", false, () -> { StringBuilder b = new StringBuilder("y = " + fx); for (int i = 0; i < g.getChildCount(); i++) if (g.getChildAt(i) instanceof LinearLayout) { LinearLayout q = (LinearLayout) g.getChildAt(i); b.append("\n").append(((TextView) q.getChildAt(0)).getText()).append("  →  ").append(((TextView) q.getChildAt(1)).getText()); } s.typing.insert(b.toString()); }), ui.m(Ui.full(), 0, 6, 0, 0));
        go.run();
    }
}
