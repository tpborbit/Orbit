package com.ponpaul.orbit.nativeplugin.editor;

import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.Typeface;
import android.text.TextUtils;
import android.view.Gravity;
import android.view.View;
import android.widget.FrameLayout;
import android.widget.HorizontalScrollView;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/** the calculator's grid modes (EditorCalcModes.swift): statistics, distribution, spreadsheet, table, equations,
 *  inequalities, ratio, pharmacy, and filling in a matrix or vector; their graphs too */
final class CalcForms {
    private final Calculator c;
    private final Ui ui;
    final ScrollView view;
    private final HorizontalScrollView side;
    private final LinearLayout content;

    // what the grids hold: kept while the app is open, like a real calculator until it's switched off
    private static final Map<String, String> cells = new HashMap<>();
    private static int statType, distType = 1, eqType, ineqDegree, ineqKind = 1, ratioType, pharmType;
    private static boolean pharmFemale;
    String selected;
    private String error;
    private final List<List<List<String>>> grids = new ArrayList<>();
    private View selectedView;
    private Calculator.Mode lastMode;

    static final String[] DIST = {"Normal PD", "Normal CD", "Inverse Normal", "Binomial PD", "Binomial CD", "Poisson PD", "Poisson CD"};
    static final String[][][] DIST_IN = {
        {{"x", "0"}, {"σ", "1"}, {"μ", "0"}},
        {{"Lower", "−1ᴇ99"}, {"Upper", "0"}, {"σ", "1"}, {"μ", "0"}},
        {{"Area (left)", "0.5"}, {"σ", "1"}, {"μ", "0"}},
        {{"x", "0"}, {"N", "10"}, {"p", "0.5"}},
        {{"Lower", "0"}, {"Upper", "5"}, {"N", "10"}, {"p", "0.5"}},
        {{"x", "0"}, {"μ", "1"}},
        {{"Lower", "0"}, {"Upper", "2"}, {"μ", "1"}},
    };
    static final String[] EQ = {"Simultaneous · 2 unknowns", "Simultaneous · 3 unknowns", "Simultaneous · 4 unknowns", "Polynomial · ax²+bx+c", "Polynomial · ax³+bx²+cx+d", "Polynomial · ax⁴+bx³+cx²+dx+e"};
    static final String[] INEQ = {">", "<", "≥", "≤"};
    private static final int NAVY = Color.rgb(47, 62, 82), INK = Color.rgb(26, 26, 26), BLUE = Color.rgb(47, 140, 255);

    CalcForms(Calculator c) {
        this.c = c;
        ui = c.ui;
        view = new ScrollView(c.s.getContext());
        view.setVerticalScrollBarEnabled(false);
        view.setContentDescription("Calculator data");
        side = new HorizontalScrollView(c.s.getContext());
        side.setHorizontalScrollBarEnabled(false);
        content = ui.col();
        content.setPadding(ui.px(8), ui.px(4), ui.px(8), ui.px(6));
        side.addView(content);
        view.addView(side);
    }

    void reset() {
        cells.clear();
        selected = null; error = null;
        statType = 0; distType = 1; eqType = 0; ineqDegree = 0; ineqKind = 1; ratioType = 0; pharmType = 0; pharmFemale = false;
    }
    void ensureSelection(Calculator.Mode m) {
        error = null;
        switch (m) {
            case STATISTICS: selected = "s:0:0"; break;
            case DISTRIBUTION: selected = "d:0"; break;
            case SPREADSHEET: selected = "x:0:0"; break;
            case TABLE: selected = "t:f"; break;
            case EQUATION: selected = "e:0:0"; break;
            case INEQUALITY: selected = "i:0"; break;
            case RATIO: selected = "r:0"; break;
            case PHARMACY: selected = "p:0"; break;
            default: selected = null;
        }
    }

    // MARK: values

    private CalcMath.Setup setup() { return c.setup; }
    private Double number(String t) {
        try { return c.env.run(t).real(); } catch (RuntimeException e) { return null; }
    }
    private Double value(String id) {
        String t = cells.get(id);
        return t == null || t.isEmpty() ? null : number(t);
    }
    private double value(String id, double or) { Double v = value(id); return v == null ? or : v; }
    private String f(double v) { return CalcMath.number(v, setup(), false); }
    private String fx(double v) { return CalcMath.number(v, setup(), setup().exact); }
    private static String plain(String t) { return t == null ? "" : t.replace(CalcMath.WJ, ""); }

    /** spreadsheet values (cells may use other cells) */
    private Double sheet(String id, int depth) {
        String t = cells.get(id);
        if (depth >= 40 || t == null || t.isEmpty()) return null;
        CalcMath.Env e = c.env.copy();
        e.cell = (r, col) -> sheet("x:" + r + ":" + col, depth + 1);
        try { return e.run(t).real(); } catch (RuntimeException x) { return null; }
    }

    private String shown(String id, boolean sel) {
        if (sel && !c.formBuffer.isEmpty()) return Calculator.shownExpr(c.formBuffer, c.formBuffer.size());
        if (id.startsWith("st:")) {
            String[] p = id.split(":");
            String n = c.editingStore;
            if (n == null) return "";
            int r = Integer.parseInt(p[1]), k = Integer.parseInt(p[2]);
            double[][] m = c.env.mats.get(n);
            if (m != null && r < m.length && k < m[r].length) return f(m[r][k]);
            double[] v = c.env.vcts.get(n);
            return v != null && k < v.length ? f(v[k]) : "";
        }
        if (id.startsWith("x:")) { Double v = sheet(id, 0); return v != null ? f(v) : cells.containsKey(id) ? "ERROR" : ""; }
        if (id.equals("t:f") || id.equals("t:g")) return plain(cells.get(id));
        String t = cells.get(id);
        if (t == null || t.isEmpty()) return "";
        Double v = value(id);
        return v == null ? "ERROR" : f(v);
    }

    private void select(String id) {
        if (!c.formBuffer.isEmpty()) commit(false);
        selected = id;
        error = null;
        c.refreshScreen();
    }

    // MARK: keys

    void key(String l) {
        switch (l) {
            case "MENU": c.showMenu(true); break;
            case "SETUP": c.openSetup(); break;
            case "OPTN": c.openOptions(); break;
            case "AC":
                if (c.formBuffer.isEmpty() && c.editingStore != null) { c.editingStore = null; c.formBuffer.clear(); c.refreshAll(); }
                c.formBuffer.clear();
                error = null;
                break;
            case "DEL": case "INS":
                if (!c.formBuffer.isEmpty()) c.formBuffer.remove(c.formBuffer.size() - 1);
                else if (selected != null && !selected.startsWith("st:")) cells.remove(selected);
                break;
            case "=": commit(true); break;
            case "◀": case "▶": case "▲": case "▼":
                if (!c.formBuffer.isEmpty()) commit(false);
                move(l);
                break;
            case "CALC": case "SOLVE": case "S⇔D": case "a b/c": case "ENG": case "←": case "°′″": case "FACT": case "M+": case "M−": case "STO": case "RCL": case "hyp": break;
            case "CONST": c.openConstants(); break;
            case "CONV": c.openConversions(); break;
            case "RESET": c.openReset(); break;
            case "MATRIX": c.switchMode(Calculator.Mode.MATRIX); break;
            case "VECTOR": c.switchMode(Calculator.Mode.VECTOR); break;
            case "STAT": c.switchMode(Calculator.Mode.STATISTICS); break;
            case "DIST": c.switchMode(Calculator.Mode.DISTRIBUTION); break;
            case "CMPLX": c.switchMode(Calculator.Mode.COMPLEX); break;
            case "TABLE": c.switchMode(Calculator.Mode.TABLE); break;
            default: {
                String t = Calculator.insertion(l);
                if (t != null) { c.formBuffer.add(t); error = null; }
            }
        }
    }

    private void commit(boolean advance) {
        String id = selected;
        if (id == null) return;
        String text = String.join("", c.formBuffer);
        if (!text.isEmpty()) {
            if (id.startsWith("st:") && c.editingStore != null) {
                Double v = number(text);
                if (v == null) { error = "Syntax ERROR"; return; }
                String[] p = id.split(":");
                int r = Integer.parseInt(p[1]), k = Integer.parseInt(p[2]);
                double[][] m = c.env.mats.get(c.editingStore);
                if (m != null && r < m.length && k < m[r].length) m[r][k] = v;
                double[] vv = c.env.vcts.get(c.editingStore);
                if (vv != null && k < vv.length) vv[k] = v;
            } else if (id.equals("t:f") || id.equals("t:g") || id.startsWith("x:")) {
                // formulas: kept as typed (checked they read)
                try { new CalcMath.Parser(text, id.startsWith("x:")).parse(); } catch (RuntimeException e) { error = "Syntax ERROR"; return; }
                cells.put(id, text);
            } else {
                if (number(text) == null) { error = "Syntax ERROR"; return; }
                cells.put(id, text);
            }
            c.formBuffer.clear();
            error = null;
        }
        // in data tables "=" goes down a column; elsewhere along the row
        if (advance) move(c.mode == Calculator.Mode.STATISTICS || c.mode == Calculator.Mode.SPREADSHEET ? "▼" : "next");
    }

    private static String at(List<List<String>> g, int r, int k) {
        return r >= 0 && r < g.size() && k >= 0 && k < g.get(r).size() && !g.get(r).get(k).isEmpty() ? g.get(r).get(k) : null;
    }
    private void move(String dir) {
        String sel = selected;
        if (sel == null) return;
        // the grids as they are now (a new row may have opened)
        items();
        for (int gi = 0; gi < grids.size(); gi++) {
            List<List<String>> g = grids.get(gi);
            for (int r = 0; r < g.size(); r++) {
                int k = g.get(r).indexOf(sel);
                if (k < 0) continue;
                String next;
                String after = gi + 1 < grids.size() ? grids.get(gi + 1).get(0).get(0) : null;
                String before = gi > 0 ? grids.get(gi - 1).get(grids.get(gi - 1).size() - 1).get(0) : null;
                switch (dir) {
                    case "◀": next = at(g, r, k - 1); break;
                    case "▶": next = at(g, r, k + 1); break;
                    case "▲": next = at(g, r - 1, k); if (next == null) next = before; break;
                    case "▼": next = at(g, r + 1, k); if (next == null) next = after; break;
                    default:
                        next = at(g, r, k + 1);
                        if (next == null) next = at(g, r + 1, 0);
                        if (next == null) next = after;
                }
                if (next != null) selected = next;
                return;
            }
        }
    }

    // MARK: what each grid mode shows

    private static final class Part {
        final String kind;
        String text;
        String[] options;
        int sel;
        java.util.function.IntConsumer pick;
        String[] cols, rows;
        List<List<String>> ids;
        List<String[]> out;
        Bitmap image;
        Part(String kind) { this.kind = kind; }
    }
    private static Part text(String t) { Part p = new Part("text"); p.text = t; return p; }
    private static Part image(Bitmap b) { Part p = new Part("image"); p.image = b; return p; }
    private Part choice(String[] options, int sel, java.util.function.IntConsumer pick) { Part p = new Part("choice"); p.options = options; p.sel = sel; p.pick = pick; return p; }
    private Part segments(String[] options, int sel, java.util.function.IntConsumer pick) { Part p = new Part("segments"); p.options = options; p.sel = sel; p.pick = pick; return p; }
    private Part grid(String[] cols, String[] rows, List<List<String>> ids) {
        Part p = new Part("grid"); p.cols = cols; p.rows = rows; p.ids = ids;
        grids.add(ids);
        return p;
    }
    private static List<List<String>> row(String prefix, int n) {
        List<String> l = new ArrayList<>();
        for (int i = 0; i < n; i++) l.add(prefix + i);
        return Collections.singletonList(l);
    }
    private static List<List<String>> column(String... ids) {
        List<List<String>> l = new ArrayList<>();
        for (String i : ids) l.add(Collections.singletonList(i));
        return l;
    }
    private static String[] numbers(int n) { String[] a = new String[n]; for (int i = 0; i < n; i++) a[i] = String.valueOf(i + 1); return a; }

    private List<Part> items() {
        grids.clear();
        List<Part> l = new ArrayList<>();
        Part entry = new Part("entry");
        String name = selected == null ? "" : cellName(selected);
        String typed = !c.formBuffer.isEmpty() ? Calculator.shownExpr(c.formBuffer, c.formBuffer.size()) : plain(cells.get(selected));
        entry.text = error != null ? error : name + " = " + typed;
        l.add(entry);
        if (c.editingStore != null) { store(l, c.editingStore); return l; }
        switch (c.mode) {
            case STATISTICS: statistics(l); break;
            case DISTRIBUTION: distribution(l); break;
            case SPREADSHEET: {
                List<List<String>> ids = new ArrayList<>();
                for (int r = 0; r < 45; r++) ids.add(row("x:" + r + ":", 5).get(0));
                l.add(grid(new String[] {"A", "B", "C", "D", "E"}, numbers(45), ids));
                break;
            }
            case TABLE: table(l); break;
            case EQUATION: equation(l); break;
            case INEQUALITY: inequality(l); break;
            case RATIO: ratio(l); break;
            case PHARMACY: pharmacy(l); break;
            default:
        }
        return l;
    }

    private String cellName(String id) {
        String[] p = id.split(":");
        switch (p[0]) {
            case "s": return new String[] {"x", "y", "Freq"}[Integer.parseInt(p[2])] + (Integer.parseInt(p[1]) + 1);
            case "d": { int i = Integer.parseInt(p[1]); return i < DIST_IN[distType].length ? DIST_IN[distType][i][0] : ""; }
            case "x": return "" + "ABCDE".charAt(Integer.parseInt(p[2])) + (Integer.parseInt(p[1]) + 1);
            case "t": return p[1].equals("f") ? "f(x)" : p[1].equals("g") ? "g(x)" : p[1].equals("start") ? "Start" : p[1].equals("end") ? "End" : "Step";
            case "e": {
                int last = eqType < 3 ? eqType + 2 : -1, k = Integer.parseInt(p[2]);
                return "row " + (Integer.parseInt(p[1]) + 1) + ", " + coefName(k, last);
            }
            case "i": return coefName(Integer.parseInt(p[1]), -1);
            case "r": return new String[] {"A", "B", ratioType == 0 ? "D" : "C"}[Math.min(2, Integer.parseInt(p[1]))];
            case "p": { int i = Integer.parseInt(p[1]); String[] cs = CalcMath.PHARM_IN[pharmType]; return i < cs.length ? cs[i] : ""; }
            case "est": return "x";
            case "st": return "(" + (Integer.parseInt(p[1]) + 1) + ", " + (Integer.parseInt(p[2]) + 1) + ")";
            default: return "";
        }
    }
    private static String coefName(int k, int last) { return k == last ? "c (=)" : "" + "abcde".charAt(Math.min(4, k)); }

    // statistics
    private int statRows() {
        int n = 0;
        while (n < 160 && cells.containsKey("s:" + n + ":0")) n++;
        return n;
    }
    private List<double[]> statData() {
        List<double[]> l = new ArrayList<>();
        for (int r = 0; r < statRows(); r++) {
            Double x = value("s:" + r + ":0");
            if (x != null) l.add(new double[] {x, value("s:" + r + ":1", 0), setup().freq ? value("s:" + r + ":2", 1) : 1});
        }
        return l;
    }
    private CalcMath.Stats stats(int type) {
        try { return CalcMath.stats(statData(), type); } catch (RuntimeException e) { return null; }
    }
    private void statistics(List<Part> l) {
        int type = statType;
        l.add(choice(CalcMath.REGRESSIONS, type, i -> { statType = i; c.refreshScreen(); }));
        List<String> cols = new ArrayList<>(Arrays.asList("x"));
        if (type > 0) cols.add("y");
        if (setup().freq) cols.add("Freq");
        int n = Math.min(160, statRows() + 1);
        List<List<String>> ids = new ArrayList<>();
        for (int r = 0; r < n; r++) {
            List<String> row = new ArrayList<>();
            for (String col : cols) row.add("s:" + r + ":" + (col.equals("x") ? 0 : col.equals("y") ? 1 : 2));
            ids.add(row);
        }
        l.add(grid(cols.toArray(new String[0]), numbers(n), ids));
        l.add(text(statText()));
        if (type > 0) {
            Bitmap img = graph();
            if (img != null) l.add(image(img));
            l.add(grid(new String[] {"x for ŷ"}, new String[0], column("est:x")));
            Double x = value("est:x");
            CalcMath.Stats s = stats(type);
            if (x != null && s != null) l.add(text("ŷ = " + f(CalcMath.estimateY(s, type, x))));
        }
    }
    private String statText() {
        int type = statType;
        CalcMath.Stats s = stats(type);
        if (s == null) return statRows() == 0 ? "Type the data: a number, then =" : "Math ERROR";
        List<String> l = new ArrayList<>(Arrays.asList("n = " + f(s.n), "x̄ = " + f(s.meanX), "Σx = " + f(s.sumX) + "   Σx² = " + f(s.sumX2),
            "σx = " + f(s.sxPop) + "   σ²x = " + f(s.sxPop * s.sxPop), "sx = " + f(s.sx) + "   s²x = " + f(s.sx * s.sx),
            "min = " + f(s.minX) + "   max = " + f(s.maxX), "Q1 = " + f(s.q1) + "   Med = " + f(s.med) + "   Q3 = " + f(s.q3)));
        if (type > 0) {
            l.addAll(Arrays.asList("ȳ = " + f(s.meanY) + "   Σy = " + f(s.sumY), "Σy² = " + f(s.sumY2) + "   Σxy = " + f(s.sumXY), "σy = " + f(s.syPop) + "   sy = " + f(s.sy),
                "", CalcMath.REGRESSIONS[type], "a = " + f(s.a), "b = " + f(s.b)));
            if (type == 2) l.add("c = " + f(s.c));
            if (s.r != null) l.add("r = " + f(s.r));
        }
        return String.join("\n", l);
    }

    // distribution
    private void distribution(List<Part> l) {
        int t = distType, n = DIST_IN[t].length;
        l.add(choice(DIST, t, i -> { distType = i; selected = "d:0"; c.refreshScreen(); }));
        String[] names = new String[n];
        String[] ids = new String[n];
        for (int i = 0; i < n; i++) { names[i] = DIST_IN[t][i][0]; ids[i] = "d:" + i; }
        l.add(grid(new String[] {""}, names, column(ids)));
        l.add(text(distText()));
        Bitmap img = graph();
        if (img != null) l.add(image(img));
    }
    private Double distParam(int i) {
        Double v = value("d:" + i);
        if (v != null) return v;
        return i < DIST_IN[distType].length ? number(DIST_IN[distType][i][1]) : null;
    }
    private double[] distParams() {
        double[] p = new double[4];
        for (int i = 0; i < 4; i++) { Double v = distParam(i); p[i] = v == null ? 0 : v; }
        return p;
    }
    private String distText() {
        double[] p = distParams();
        String n = "P";
        double v;
        try {
            switch (distType) {
                case 0: if (!(p[1] > 0)) return "Math ERROR"; n = "p"; v = CalcMath.normalPD(p[0], p[1], p[2]); break;
                case 1: if (!(p[2] > 0)) return "Math ERROR"; v = CalcMath.normalCD(p[0], p[1], p[2], p[3]); break;
                case 2: n = "xInv"; v = CalcMath.inverseNormal(p[0], p[1], p[2]); break;
                case 3: v = CalcMath.binomialPD(p[0], p[1], p[2]); break;
                case 4: v = CalcMath.binomialCD(p[0], p[1], p[2], p[3]); break;
                case 5: v = CalcMath.poissonPD(p[0], p[1]); break;
                default: v = CalcMath.poissonCD(p[0], p[1], p[2]);
            }
        } catch (RuntimeException e) { return "Math ERROR"; }
        return n + " = " + CalcMath.decimal(v, new CalcMath.Setup());
    }

    // table
    private void table(List<Part> l) {
        List<String> rows = new ArrayList<>(Arrays.asList("f(x)")), ids = new ArrayList<>(Arrays.asList("t:f"));
        if (setup().tableG) { rows.add("g(x)"); ids.add("t:g"); }
        rows.addAll(Arrays.asList("Start", "End", "Step"));
        ids.addAll(Arrays.asList("t:start", "t:end", "t:step"));
        l.add(grid(new String[] {"use X"}, rows.toArray(new String[0]), column(ids.toArray(new String[0]))));
        List<String[]> out = tableRows();
        if (out.size() > 1) {
            Part p = new Part("output");
            p.out = out;
            l.add(p);
            Bitmap img = graph();
            if (img != null) l.add(image(img));
        } else l.add(text("Type f(x) with ALPHA X, then Start, End and Step"));
    }
    private interface Curve { Double at(double x); }
    private List<Curve> tableFunctions() {
        List<Curve> l = new ArrayList<>();
        for (String id : setup().tableG ? new String[] {"t:f", "t:g"} : new String[] {"t:f"}) {
            String t = cells.get(id);
            if (t == null || t.isEmpty()) continue;
            try {
                CalcMath.Node n = new CalcMath.Parser(t).parse();
                CalcMath.Env e = c.env.copy();
                l.add(x -> { try { return e.real(n, x); } catch (RuntimeException z) { return null; } });
            } catch (RuntimeException ignored) {}
        }
        return l;
    }
    /** the heading row, then a row per x (just the heading when there's nothing) */
    private List<String[]> tableRows() {
        List<String[]> out = new ArrayList<>();
        List<Curve> fs = tableFunctions();
        double a = value("t:start", 1), b = value("t:end", 5), st = value("t:step", 1);
        out.add(Arrays.copyOf(new String[] {"x", "f(x)", "g(x)"}, fs.size() + 1));
        if (fs.isEmpty() || !(st > 0) || !(b >= a)) return out;
        int limit = setup().tableG ? 30 : 45;
        for (double x = a; x <= b + st * 1e-9 && out.size() <= limit; x += st) {
            String[] r = new String[fs.size() + 1];
            r[0] = f(x);
            for (int i = 0; i < fs.size(); i++) { Double y = fs.get(i).at(x); r[i + 1] = y == null ? "ERROR" : f(y); }
            out.add(r);
        }
        return out;
    }

    // equation
    private void equation(List<Part> l) {
        int t = eqType;
        l.add(choice(EQ, t, i -> { eqType = i; selected = "e:0:0"; c.refreshScreen(); }));
        if (t < 3) {
            int n = t + 2;
            String[] cols = new String[n + 1];
            for (int i = 0; i < n; i++) cols[i] = "" + "abcd".charAt(i);
            cols[n] = "=";
            List<List<String>> ids = new ArrayList<>();
            for (int r = 0; r < n; r++) ids.add(row("e:" + r + ":", n + 1).get(0));
            l.add(grid(cols, numbers(n), ids));
        } else {
            int deg = t - 1;
            String[] cols = new String[deg + 1];
            for (int i = 0; i <= deg; i++) cols[i] = "" + "abcde".charAt(i);
            l.add(grid(cols, new String[0], row("e:0:", deg + 1)));
        }
        l.add(text(equationText()));
    }
    private static String sub(int n) {
        StringBuilder b = new StringBuilder();
        for (char ch : String.valueOf(n).toCharArray()) b.append("₀₁₂₃₄₅₆₇₈₉".charAt(ch - '0'));
        return b.toString();
    }
    private String equationText() {
        int t = eqType;
        if (t < 3) {
            int n = t + 2;
            double[][] rows = new double[n][n + 1];
            for (int r = 0; r < n; r++) for (int k = 0; k <= n; k++) rows[r][k] = value("e:" + r + ":" + k, 0);
            double[] sol = CalcMath.simultaneous(rows);
            if (sol == null) return "No unique solution";
            List<String> l = new ArrayList<>();
            for (int i = 0; i < sol.length; i++) l.add("xyzt".charAt(i) + " = " + fx(sol[i]));
            return String.join("\n", l);
        }
        int deg = t - 1;
        double[] coef = new double[deg + 1];
        for (int i = 0; i <= deg; i++) coef[i] = value("e:0:" + i, 0);
        if (coef[0] == 0) return "a can't be 0";
        List<CalcMath.Cx> roots = CalcMath.polyRoots(coef);
        if (roots == null) return "Math ERROR";
        List<String> l = new ArrayList<>();
        boolean complex = false;
        for (int k = 0; k < roots.size(); k++) {
            CalcMath.Cx r = roots.get(k);
            if (r.im == 0) l.add("x" + sub(k + 1) + " = " + fx(r.re));
            else if (setup().eqComplex) l.add("x" + sub(k + 1) + " = " + CalcMath.show(CalcMath.CVal.s(r), setup(), setup().exact));
            else complex = true;
        }
        if (complex) l.add("(other roots are complex — SETUP › Equation · complex roots)");
        if (deg == 2) {
            double xv = -coef[1] / (2 * coef[0]), yv = coef[2] - coef[1] * coef[1] / (4 * coef[0]);
            l.add((coef[0] > 0 ? "min" : "max") + " at x = " + fx(xv) + ", y = " + fx(yv));
        }
        return String.join("\n", l);
    }

    // inequality
    private void inequality(List<Part> l) {
        int deg = ineqDegree + 2;
        l.add(segments(new String[] {"ax²+…", "ax³+…", "ax⁴+…"}, ineqDegree, i -> { ineqDegree = i; c.refreshScreen(); }));
        l.add(segments(new String[] {"… > 0", "… < 0", "… ≥ 0", "… ≤ 0"}, ineqKind, i -> { ineqKind = i; c.refreshScreen(); }));
        String[] cols = new String[deg + 1];
        for (int i = 0; i <= deg; i++) cols[i] = "" + "abcde".charAt(i);
        l.add(grid(cols, new String[0], row("i:", deg + 1)));
        l.add(text(inequalityText()));
    }
    private String inequalityText() {
        double[] coef = new double[ineqDegree + 3];
        for (int i = 0; i < coef.length; i++) coef[i] = value("i:" + i, 0);
        if (coef[0] == 0) return "a can't be 0";
        return CalcMath.inequality(coef, INEQ[ineqKind], this::fx);
    }

    // ratio
    private void ratio(List<Part> l) {
        int t = ratioType;
        l.add(segments(new String[] {"A : B = X : D", "A : B = C : X"}, t, i -> { ratioType = i; c.refreshScreen(); }));
        l.add(grid(new String[] {"A", "B", t == 0 ? "D" : "C"}, new String[0], row("r:", 3)));
        l.add(text(ratioText()));
    }
    private String ratioText() {
        Double a = value("r:0"), b = value("r:1"), k = value("r:2");
        if (a == null || b == null || k == null) return "Type A, B and " + (ratioType == 0 ? "D" : "C");
        if (ratioType == 0) return b == 0 ? "Math ERROR" : "X = " + fx(a * k / b);
        return a == 0 ? "Math ERROR" : "X = " + fx(b * k / a);
    }

    // pharmacy
    private void pharmacy(List<Part> l) {
        int t = pharmType;
        l.add(segments(CalcMath.PHARM, t, i -> { pharmType = i; selected = "p:0"; c.refreshScreen(); }));
        if (t == 3) l.add(segments(new String[] {"Male", "Female"}, pharmFemale ? 1 : 0, i -> { pharmFemale = i == 1; c.refreshScreen(); }));
        l.add(grid(CalcMath.PHARM_IN[t], new String[0], row("p:", CalcMath.PHARM_IN[t].length)));
        l.add(text(pharmacyText() + "\n\nFor studying only. Check every dose with a professional source."));
    }
    private String pharmacyText() {
        Double[] v = new Double[4];
        for (int i = 0; i < 4; i++) v[i] = value("p:" + i);
        List<CalcMath.Line> r = CalcMath.pharmacy(pharmType, v, pharmFemale);
        if (r == null) return CalcMath.PHARM_HINT[pharmType];
        List<String> l = new ArrayList<>();
        for (CalcMath.Line x : r) l.add((x.name + " = " + f(x.value) + " " + x.unit).trim());
        return String.join("\n", l);
    }

    // a matrix or vector being filled in
    private void store(List<Part> l, String n) {
        if (n.startsWith("Mat")) {
            double[][] m = c.env.mats.get(n);
            if (m == null) m = new double[1][1];
            int rows = m.length, cols = m[0].length;
            l.add(segments(new String[] {"1 row", "2", "3", "4"}, rows - 1, i -> resize(n, i + 1, cols)));
            l.add(segments(new String[] {"1 col", "2", "3", "4"}, cols - 1, i -> resize(n, rows, i + 1)));
            List<List<String>> ids = new ArrayList<>();
            for (int r = 0; r < rows; r++) ids.add(row("st:" + r + ":", cols).get(0));
            l.add(grid(numbers(cols), numbers(rows), ids));
        } else {
            double[] v = c.env.vcts.get(n);
            if (v == null) v = new double[2];
            int len = v.length;
            l.add(segments(new String[] {"2D", "3D"}, len == 3 ? 1 : 0, i -> {
                double[] old = c.env.vcts.get(n);
                c.env.vcts.put(n, Arrays.copyOf(old == null ? new double[2] : old, i + 2));
                c.refreshScreen();
            }));
            l.add(grid(Arrays.copyOf(new String[] {"x", "y", "z"}, len), new String[0], row("st:0:", len)));
        }
        l.add(text("AC when done · OPTN to use " + n + " in a sum"));
    }
    private void resize(String n, int rows, int cols) {
        double[][] m = c.env.mats.get(n);
        double[][] o = new double[rows][cols];
        if (m != null) for (int r = 0; r < Math.min(rows, m.length); r++) for (int k = 0; k < Math.min(cols, m[r].length); k++) o[r][k] = m[r][k];
        c.env.mats.put(n, o);
        selected = "st:0:0";
        c.refreshScreen();
    }

    // MARK: drawing the screen

    private TextView small(String t, double size, int color, boolean bold) {
        TextView v = ui.text(t, size, color);
        if (bold) v.setTypeface(Ui.MEDIUM);
        v.setIncludeFontPadding(false);
        return v;
    }

    /** width: the calculator screen's width in pixels */
    void render(int width) {
        int keepY = view.getScrollY(), keepX = side.getScrollX(), w = width - ui.px(16);
        content.removeAllViews();
        selectedView = null;
        for (Part p : items()) {
            switch (p.kind) {
                case "entry": {
                    TextView t = small("  " + p.text, 14, INK, true);
                    t.setTypeface(Typeface.MONOSPACE, Typeface.BOLD);
                    t.setSingleLine(true);
                    t.setEllipsize(TextUtils.TruncateAt.START);
                    t.setGravity(Gravity.CENTER_VERTICAL);
                    t.setBackground(ui.round(Color.argb(140, 255, 255, 255), 7, false));
                    t.setContentDescription("Entry");
                    content.addView(t, ui.m(new LinearLayout.LayoutParams(w, ui.px(26)), 0, 0, 0, 6));
                    break;
                }
                case "choice": {
                    TextView t = small(p.options[p.sel] + "  ▾", 14, Color.WHITE, true);
                    t.setSingleLine(true);
                    t.setGravity(Gravity.CENTER_VERTICAL);
                    t.setPadding(ui.px(10), 0, ui.px(10), 0);
                    t.setBackground(ui.ripple(ui.round(NAVY, 8, false), 8));
                    t.setContentDescription(p.options[p.sel]);
                    t.setOnClickListener(v -> {
                        List<Ui.Item> l = new ArrayList<>();
                        for (int i = 0; i < p.options.length; i++) { int k = i; l.add(new Ui.Item(null, p.options[i], () -> p.pick.accept(k)).on(i == p.sel)); }
                        ui.menu(t, null, l, 290);
                    });
                    content.addView(t, ui.m(new LinearLayout.LayoutParams(w, ui.px(36)), 0, 0, 0, 6));
                    break;
                }
                case "segments": {
                    LinearLayout seg = ui.row();
                    seg.setBackground(ui.round(Color.argb(26, 0, 0, 0), 9, false));
                    seg.setPadding(ui.px(2), ui.px(2), ui.px(2), ui.px(2));
                    for (int i = 0; i < p.options.length; i++) {
                        int k = i;
                        TextView t = small(p.options[i], 12.5, INK, i == p.sel);
                        t.setGravity(Gravity.CENTER);
                        t.setSingleLine(true);
                        if (i == p.sel) t.setBackground(ui.round(Color.WHITE, 7, false));
                        t.setContentDescription(p.options[i]);
                        t.setOnClickListener(v -> p.pick.accept(k));
                        seg.addView(t, new LinearLayout.LayoutParams(0, -1, 1));
                    }
                    content.addView(seg, ui.m(new LinearLayout.LayoutParams(w, ui.px(32)), 0, 0, 0, 6));
                    break;
                }
                case "grid": {
                    int rowW = p.rows.length == 0 ? 0 : ui.px(p.cols.length == 1 && p.cols[0].isEmpty() || p.cols[0].equals("use X") ? 62 : 30);
                    int colW = Math.max(ui.px(62), (w - rowW) / Math.max(1, p.cols.length));
                    LinearLayout head = ui.row();
                    head.addView(new View(c.s.getContext()), new LinearLayout.LayoutParams(rowW, 1));
                    for (String col : p.cols) { TextView t = small(col, 11, NAVY, true); t.setGravity(Gravity.CENTER); t.setSingleLine(true); head.addView(t, new LinearLayout.LayoutParams(colW, ui.px(20))); }
                    content.addView(head);
                    for (int r = 0; r < p.ids.size(); r++) {
                        LinearLayout line = ui.row();
                        if (rowW > 0) {
                            TextView t = small(r < p.rows.length ? p.rows[r] : "", 11, Color.rgb(89, 89, 89), true);
                            t.setGravity(Gravity.END | Gravity.CENTER_VERTICAL);
                            t.setSingleLine(true);
                            t.setPadding(0, 0, ui.px(4), 0);
                            line.addView(t, new LinearLayout.LayoutParams(rowW, ui.px(30)));
                        }
                        for (String id : p.ids.get(r)) {
                            boolean sel = id.equals(selected);
                            TextView t = small(shown(id, sel), 14, INK, sel);
                            t.setGravity(Gravity.END | Gravity.CENTER_VERTICAL);
                            t.setSingleLine(true);
                            t.setPadding(ui.px(4), 0, ui.px(4), 0);
                            android.graphics.drawable.GradientDrawable g = ui.round(sel ? Color.WHITE : Color.argb(102, 255, 255, 255), 4, false);
                            g.setStroke(ui.px(sel ? 2 : 0.5), sel ? BLUE : Color.argb(38, 0, 0, 0));
                            t.setBackground(g);
                            t.setContentDescription("Cell " + cellName(id));
                            t.setOnClickListener(v -> select(id));
                            LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(colW - ui.px(2), ui.px(30));
                            lp.setMargins(ui.px(1), 0, ui.px(1), ui.px(2));
                            line.addView(t, lp);
                            if (sel) selectedView = t;
                        }
                        content.addView(line);
                    }
                    break;
                }
                case "output": {
                    int colW = Math.max(ui.px(70), w / Math.max(1, p.out.get(0).length));
                    for (int r = 0; r < p.out.size(); r++) {
                        LinearLayout line = ui.row();
                        for (int k = 0; k < p.out.get(r).length; k++) {
                            TextView t = small(p.out.get(r)[k], r == 0 ? 11 : 13, r == 0 ? NAVY : INK, r == 0 || k == 0);
                            t.setGravity(r == 0 ? Gravity.CENTER : Gravity.END | Gravity.CENTER_VERTICAL);
                            t.setSingleLine(true);
                            t.setPadding(ui.px(3), 0, ui.px(3), 0);
                            if (r > 0) t.setBackgroundColor(Color.argb(k == 0 ? 51 : 115, 255, 255, 255));
                            LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(colW - ui.px(2), ui.px(24));
                            lp.setMargins(ui.px(1), 0, ui.px(1), ui.px(1));
                            line.addView(t, lp);
                        }
                        content.addView(line);
                    }
                    break;
                }
                case "text": {
                    TextView t = small(p.text, 14, INK, true);
                    t.setPadding(ui.px(6), ui.px(6), ui.px(6), ui.px(6));
                    t.setLineSpacing(0, 1.1f);
                    content.addView(t, new LinearLayout.LayoutParams(w, -2));
                    break;
                }
                default: {
                    ImageView v = new ImageView(c.s.getContext());
                    v.setImageBitmap(p.image);
                    v.setScaleType(ImageView.ScaleType.FIT_CENTER);
                    v.setContentDescription("Graph");
                    content.addView(v, ui.m(new LinearLayout.LayoutParams(w, Math.min(ui.px(150), w * p.image.getHeight() / Math.max(1, p.image.getWidth()))), 0, 0, 0, 8));
                }
            }
        }
        // the same place as before, then the selected cell in view
        boolean same = lastMode == c.mode;
        lastMode = c.mode;
        View sel = selectedView;
        view.post(() -> {
            side.scrollTo(same ? keepX : 0, 0);
            view.scrollTo(0, same ? keepY : 0);
            if (sel != null && sel.getParent() != null) {
                android.graphics.Rect r = new android.graphics.Rect(0, -ui.px(30), sel.getWidth(), sel.getHeight() + ui.px(30));
                sel.requestRectangleOnScreen(r, true);
            }
        });
    }

    // MARK: OPTN in grid modes

    private static void clear(String prefix) { cells.keySet().removeIf(k -> k.startsWith(prefix)); }

    List<Calculator.Section> options() {
        List<Calculator.Section> l = new ArrayList<>();
        switch (c.mode) {
            case STATISTICS: {
                Calculator.Section type = new Calculator.Section("Type");
                for (int i = 0; i < CalcMath.REGRESSIONS.length; i++) { int k = i; type.add(CalcMath.REGRESSIONS[i], i == statType ? "✓" : "", () -> { statType = k; c.refreshAll(); }); }
                l.add(type);
                l.add(new Calculator.Section("Data").add("Frequency column", setup().freq ? "on" : "off", () -> { setup().freq = !setup().freq; c.saveSetup(); c.refreshAll(); })
                    .add("Clear all data", "", () -> { clear("s:"); selected = "s:0:0"; c.refreshAll(); }));
                break;
            }
            case DISTRIBUTION: {
                Calculator.Section type = new Calculator.Section("Type");
                for (int i = 0; i < DIST.length; i++) { int k = i; type.add(DIST[i], i == distType ? "✓" : "", () -> { distType = k; selected = "d:0"; c.refreshAll(); }); }
                l.add(type);
                break;
            }
            case SPREADSHEET: {
                l.add(new Calculator.Section("Functions").add("Sum", "Sum(A1:A5)", () -> c.insertFromPanel("Sum(")).add("Mean", "Mean(A1:A5)", () -> c.insertFromPanel("Mean("))
                    .add("Min", "", () -> c.insertFromPanel("Min(")).add("Max", "", () -> c.insertFromPanel("Max(")).add(":", "range", () -> c.insertFromPanel(":")));
                Calculator.Section cs = new Calculator.Section("Cells");
                for (String n : new String[] {"A", "B", "C", "D", "E"}) cs.add(n, "", () -> c.insertFromPanel(n));
                cs.add("Clear all", "", () -> { clear("x:"); c.refreshAll(); });
                l.add(cs);
                break;
            }
            case TABLE:
                l.add(new Calculator.Section("Table").add("f(x) only", setup().tableG ? "" : "✓", () -> { setup().tableG = false; c.saveSetup(); c.refreshAll(); })
                    .add("f(x) and g(x)", setup().tableG ? "✓" : "", () -> { setup().tableG = true; c.saveSetup(); c.refreshAll(); }));
                l.add(new Calculator.Section("Type").add("X", "", () -> c.insertFromPanel("X")));
                break;
            case EQUATION: {
                Calculator.Section type = new Calculator.Section("Type");
                for (int i = 0; i < EQ.length; i++) { int k = i; type.add(EQ[i], i == eqType ? "✓" : "", () -> { eqType = k; selected = "e:0:0"; c.refreshAll(); }); }
                l.add(type);
                break;
            }
            default:
                l.add(new Calculator.Section("").add("Clear", "", () -> { clear(c.mode == Calculator.Mode.INEQUALITY ? "i:" : c.mode == Calculator.Mode.PHARMACY ? "p:" : "r:"); c.refreshAll(); }));
        }
        return l;
    }

    // MARK: for the page

    private static String poly(double[] coef, java.util.function.DoubleFunction<String> f) {
        int deg = coef.length - 1;
        List<String> l = new ArrayList<>();
        for (int k = 0; k <= deg; k++) l.add(f.apply(coef[k]) + (deg - k > 1 ? "x" + CalcMath.sup(deg - k) : deg - k == 1 ? "x" : ""));
        return String.join(" + ", l).replace("+ −", "− ");
    }

    String resultText() {
        String n = c.editingStore;
        if (n != null) {
            double[][] m = c.env.mats.get(n);
            if (m != null) return n + " =\n" + CalcMath.show(CalcMath.CVal.m(m), setup(), setup().exact);
            double[] v = c.env.vcts.get(n);
            return v == null ? "" : n + " = " + CalcMath.show(CalcMath.CVal.v(v), setup(), setup().exact);
        }
        switch (c.mode) {
            case STATISTICS: return statRows() == 0 ? "" : statText();
            case DISTRIBUTION: {
                List<String> given = new ArrayList<>();
                for (int i = 0; i < DIST_IN[distType].length; i++) { Double v = distParam(i); given.add(DIST_IN[distType][i][0] + " = " + (v == null ? "" : f(v))); }
                return DIST[distType] + ": " + String.join(", ", given) + "\n" + distText();
            }
            case SPREADSHEET: {
                List<String> lines = new ArrayList<>();
                for (int r = 0; r < 45; r++) {
                    String[] vals = new String[5];
                    boolean any = false;
                    for (int k = 0; k < 5; k++) { Double v = sheet("x:" + r + ":" + k, 0); vals[k] = v == null ? "" : f(v); any |= v != null; }
                    if (any) lines.add((r + 1) + "\t" + String.join("\t", vals));
                }
                return lines.isEmpty() ? "" : "\tA\tB\tC\tD\tE\n" + String.join("\n", lines);
            }
            case TABLE: {
                List<String[]> rows = tableRows();
                if (rows.size() < 2) return "";
                StringBuilder b = new StringBuilder("f(x) = " + plain(cells.get("t:f")));
                if (setup().tableG) b.append("\ng(x) = ").append(plain(cells.get("t:g")));
                for (String[] r : rows) b.append("\n").append(String.join("\t", r));
                return b.toString();
            }
            case EQUATION: {
                int t = eqType;
                if (t < 3) {
                    int u = t + 2;
                    List<String> given = new ArrayList<>();
                    for (int r = 0; r < u; r++) {
                        List<String> terms = new ArrayList<>();
                        for (int k = 0; k < u; k++) terms.add(f(value("e:" + r + ":" + k, 0)) + "xyzt".charAt(k));
                        given.add(String.join(" + ", terms) + " = " + f(value("e:" + r + ":" + u, 0)));
                    }
                    return String.join("\n", given).replace("+ −", "− ") + "\n" + equationText();
                }
                double[] coef = new double[t];
                for (int i = 0; i < t; i++) coef[i] = value("e:0:" + i, 0);
                return poly(coef, this::f) + " = 0\n" + equationText();
            }
            case INEQUALITY: {
                double[] coef = new double[ineqDegree + 3];
                for (int i = 0; i < coef.length; i++) coef[i] = value("i:" + i, 0);
                return poly(coef, this::f) + " " + INEQ[ineqKind] + " 0\n" + inequalityText();
            }
            case RATIO: {
                Double a = value("r:0"), b = value("r:1"), k = value("r:2");
                if (a == null || b == null || k == null) return "";
                return (ratioType == 0 ? f(a) + " : " + f(b) + " = X : " + f(k) : f(a) + " : " + f(b) + " = " + f(k) + " : X") + "\n" + ratioText();
            }
            case PHARMACY: {
                List<String> given = new ArrayList<>();
                String[] cols = CalcMath.PHARM_IN[pharmType];
                for (int i = 0; i < cols.length; i++) { Double v = value("p:" + i); if (v != null) given.add(cols[i] + " " + f(v)); }
                return CalcMath.PHARM[pharmType] + (pharmType == 3 ? pharmFemale ? " (female)" : " (male)" : "") + ": " + String.join(", ", given) + "\n" + pharmacyText();
            }
            default: return "";
        }
    }

    Bitmap graph() {
        switch (c.mode) {
            case TABLE: {
                List<Curve> fs = tableFunctions();
                double a = value("t:start", 1), b = value("t:end", 5);
                return fs.isEmpty() || !(b > a) ? null : plot(fs, a, b, new ArrayList<>(), null);
            }
            case STATISTICS: {
                int t = statType;
                List<double[]> data = statData();
                CalcMath.Stats s = stats(t);
                if (t <= 0 || data.size() < 2 || s == null) return null;
                double lo = data.get(0)[0], hi = lo;
                for (double[] d : data) { lo = Math.min(lo, d[0]); hi = Math.max(hi, d[0]); }
                if (!(hi > lo)) return null;
                double pad = (hi - lo) * 0.08;
                return plot(Collections.singletonList(x -> CalcMath.estimateY(s, t, x)), lo - pad, hi + pad, data, null);
            }
            case DISTRIBUTION: {
                int t = distType;
                double[] p = distParams();
                if (t <= 2) {
                    double sigma = t == 1 ? p[2] : p[1], mu = t == 1 ? p[3] : p[2];
                    if (!(sigma > 0)) return null;
                    double[] shade = null;
                    if (t == 1) shade = new double[] {Math.max(p[0], mu - 4 * sigma), Math.min(p[1], mu + 4 * sigma)};
                    else if (t == 2) { try { shade = new double[] {mu - 4 * sigma, CalcMath.inverseNormal(p[0], sigma, mu)}; } catch (RuntimeException ignored) {} }
                    else shade = new double[] {p[0], p[0]};
                    return plot(Collections.singletonList(x -> CalcMath.normalPD(x, sigma, mu)), mu - 4 * sigma, mu + 4 * sigma, new ArrayList<>(), shade);
                }
                List<double[]> bars = new ArrayList<>();
                double lo, hi;
                try {
                    if (t <= 4) {
                        double n = t == 3 ? p[1] : p[2], pr = t == 3 ? p[2] : p[3];
                        if (!(n >= 0 && n <= 200)) return null;
                        for (double k = 0; k <= n; k++) bars.add(new double[] {k, CalcMath.binomialPD(k, n, pr)});
                        lo = t == 3 ? p[0] : Math.min(p[0], p[1]); hi = t == 3 ? p[0] : Math.max(p[0], p[1]);
                    } else {
                        double mu = t == 5 ? p[1] : p[2];
                        if (!(mu > 0 && mu < 200)) return null;
                        for (double k = 0; k <= Math.max(10, mu * 3); k++) bars.add(new double[] {k, CalcMath.poissonPD(k, mu)});
                        lo = t == 5 ? p[0] : Math.min(p[0], p[1]); hi = t == 5 ? p[0] : Math.max(p[0], p[1]);
                    }
                } catch (RuntimeException e) { return null; }
                return bars(bars, lo, hi);
            }
            default: return null;
        }
    }

    // MARK: graphs

    private static final int CURVE_BLUE = Color.rgb(47, 111, 214), ORANGE = Color.rgb(224, 122, 31);
    private static String shortNumber(double v) {
        if (v == 0) return "0";
        if (Math.abs(v) >= 1e5 || Math.abs(v) < 1e-3) return String.format(java.util.Locale.US, "%.1e", v);
        String s = new java.math.BigDecimal(v).round(new java.math.MathContext(3)).toPlainString();
        if (s.contains(".")) s = s.replaceAll("0+$", "").replaceAll("\\.$", "");
        return s;
    }

    private static Bitmap plot(List<Curve> fs, double a, double b, List<double[]> points, double[] shade) {
        int W = 600, H = 380, n = 240;
        List<Double[]> samples = new ArrayList<>();
        List<Double> ys = new ArrayList<>();
        for (Curve f : fs) {
            Double[] s = new Double[n + 1];
            for (int i = 0; i <= n; i++) {
                Double y = f.at(a + (b - a) * i / n);
                s[i] = y == null || y.isNaN() || y.isInfinite() ? null : y;
                if (s[i] != null) ys.add(s[i]);
            }
            samples.add(s);
        }
        for (double[] p : points) ys.add(p[1]);
        if (ys.isEmpty()) return null;
        Collections.sort(ys);
        // ignore wild spikes (tan, 1/x)
        double lo = ys.get((int) ((ys.size() - 1) * 0.02)), hi = ys.get((int) ((ys.size() - 1) * 0.98));
        for (double[] p : points) { lo = Math.min(lo, p[1]); hi = Math.max(hi, p[1]); }
        if (lo > 0 && lo < (hi - lo) * 0.5) lo = 0;
        if (hi < 0 && -hi < (hi - lo) * 0.5) hi = 0;
        if (hi - lo < 1e-12) { lo -= 1; hi += 1; }
        double padY = (hi - lo) * 0.08, y0 = lo - padY, y1 = hi + padY;
        Bitmap bmp = Bitmap.createBitmap(W * 2, H * 2, Bitmap.Config.ARGB_8888);
        Canvas g = new Canvas(bmp);
        g.scale(2, 2);
        g.drawColor(Color.WHITE);
        float bx = 54, by = 16, bw = W - 70, bh = H - 48;
        java.util.function.DoubleFunction<Float> px = x -> (float) (bx + (x - a) / (b - a) * bw);
        java.util.function.DoubleFunction<Float> py = y -> (float) (by + bh - (y - y0) / (y1 - y0) * bh);
        Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
        p.setTextSize(12);
        for (int k = 0; k <= 4; k++) {
            double y = y0 + (y1 - y0) * k / 4, x = a + (b - a) * k / 4;
            p.setColor(Color.rgb(230, 230, 230));
            p.setStrokeWidth(1);
            g.drawLine(bx, py.apply(y), bx + bw, py.apply(y), p);
            g.drawLine(px.apply(x), by, px.apply(x), by + bh, p);
            p.setColor(Color.rgb(102, 102, 102));
            g.drawText(shortNumber(y), 4, py.apply(y) + 4, p);
            String t = shortNumber(x);
            float tw = p.measureText(t);
            g.drawText(t, Math.min(W - tw - 4, Math.max(bx, px.apply(x) - tw / 2)), by + bh + 18, p);
        }
        p.setColor(Color.rgb(140, 140, 140));
        p.setStrokeWidth(1.4f);
        if (y0 < 0 && y1 > 0) g.drawLine(bx, py.apply(0), bx + bw, py.apply(0), p);
        if (a < 0 && b > 0) g.drawLine(px.apply(0), by, px.apply(0), by + bh, p);
        g.save();
        g.clipRect(bx, by, bx + bw, by + bh);
        if (shade != null && !fs.isEmpty()) {
            Curve f = fs.get(0);
            if (shade[0] == shade[1]) {
                Double y = f.at(shade[0]);
                p.setColor(ORANGE); p.setStrokeWidth(2);
                g.drawLine(px.apply(shade[0]), py.apply(0), px.apply(shade[0]), py.apply(y == null ? 0 : y), p);
            } else {
                Path q = new Path();
                q.moveTo(px.apply(shade[0]), py.apply(0));
                for (int i = 0; i <= 120; i++) { double x = shade[0] + (shade[1] - shade[0]) * i / 120; Double y = f.at(x); q.lineTo(px.apply(x), py.apply(y == null ? 0 : y)); }
                q.lineTo(px.apply(shade[1]), py.apply(0));
                q.close();
                p.setStyle(Paint.Style.FILL);
                p.setColor(CURVE_BLUE); p.setAlpha(56);
                g.drawPath(q, p);
                p.setAlpha(255);
            }
        }
        for (int k = 0; k < samples.size(); k++) {
            Path q = new Path();
            boolean on = false;
            Double last = null;
            Double[] s = samples.get(k);
            for (int i = 0; i <= n; i++) {
                Double y = s[i];
                if (y == null) { on = false; continue; }
                // a jump across the screen (tan at 90°) breaks the line
                if (last != null && Math.abs(y - last) > (y1 - y0) * 3) on = false;
                float x = px.apply(a + (b - a) * i / n), yy = py.apply(y);
                if (on) q.lineTo(x, yy); else q.moveTo(x, yy);
                on = true;
                last = y;
            }
            p.setStyle(Paint.Style.STROKE); p.setStrokeWidth(3); p.setStrokeJoin(Paint.Join.ROUND);
            p.setColor(k == 0 ? NAVY : ORANGE);
            g.drawPath(q, p);
        }
        p.setStyle(Paint.Style.FILL);
        p.setColor(ORANGE);
        for (double[] d : points) g.drawCircle(px.apply(d[0]), py.apply(d[1]), 5, p);
        g.restore();
        p.setStyle(Paint.Style.STROKE);
        p.setStrokeWidth(1);
        p.setColor(Color.rgb(191, 191, 191));
        g.drawRect(bx, by, bx + bw, by + bh, p);
        return bmp;
    }

    private static Bitmap bars(List<double[]> data, double lo, double hi) {
        double max = 0;
        for (double[] d : data) max = Math.max(max, d[1]);
        if (!(max > 0)) return null;
        int W = 600, H = 300;
        Bitmap bmp = Bitmap.createBitmap(W * 2, H * 2, Bitmap.Config.ARGB_8888);
        Canvas g = new Canvas(bmp);
        g.scale(2, 2);
        g.drawColor(Color.WHITE);
        float bx = 20, by = 16, bw = W - 40, bh = H - 44, w = bw / data.size();
        Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
        p.setTextSize(11);
        int every = Math.max(1, data.size() / 12);
        for (int i = 0; i < data.size(); i++) {
            double x = data.get(i)[0];
            float h = (float) (data.get(i)[1] / max * bh), rad = Math.min(3, w * 0.2f);
            p.setColor(x >= lo && x <= hi ? CURVE_BLUE : Color.rgb(204, 204, 204));
            g.drawRoundRect(bx + i * w + w * 0.12f, by + bh - h, bx + i * w + w * 0.88f, by + bh, rad, rad, p);
            p.setColor(Color.rgb(102, 102, 102));
            if (i % every == 0) g.drawText(String.valueOf((int) x), bx + i * w + w / 2 - 6, by + bh + 17, p);
        }
        return bmp;
    }
}
