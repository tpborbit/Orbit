package com.ponpaul.orbit.nativeplugin.editor;

import java.util.HashMap;
import java.util.Map;

/** the calculator's sums: + − × ÷ ^ √ % ! brackets, sin cos tan (and back), ln log exp, π e, Ans, memories, x */
final class CalcMath {
    static final class Bad extends RuntimeException { Bad(String m) { super(m); } }
    private final String t;
    private int i;
    final boolean degrees;
    final Map<String, Double> vars;
    private CalcMath(String t, boolean deg, Map<String, Double> v) { this.t = t; degrees = deg; vars = v; }

    static double eval(String s, boolean degrees, Map<String, Double> vars) {
        String x = s.replace(" ", "").replace("×", "*").replace("÷", "/").replace("−", "-").replace("·", "*").replace("π", "pi").replace("√", "sqrt").replace("²", "^2").replace("³", "^3").replace("⁻¹", "^-1").replace(",", "");
        // (brackets left open are closed at the end, as a hand calculator does)
        int open = 0;
        for (char c : x.toCharArray()) { if (c == '(') open++; if (c == ')') open--; }
        StringBuilder b = new StringBuilder(x);
        for (; open > 0; open--) b.append(')');
        CalcMath m = new CalcMath(b.toString(), degrees, vars == null ? new HashMap<>() : vars);
        if (m.t.isEmpty()) throw new Bad("Nothing to work out");
        double v = m.sum();
        if (m.i < m.t.length()) throw new Bad("Check “" + m.t.charAt(m.i) + "”");
        if (Double.isNaN(v) || Double.isInfinite(v)) throw new Bad("Math error");
        return v;
    }
    private boolean at(char c) { return i < t.length() && t.charAt(i) == c; }
    private boolean take(char c) { if (at(c)) { i++; return true; } return false; }
    private double sum() { double v = product(); for (;;) { if (take('+')) v += product(); else if (take('-')) v -= product(); else return v; } }
    private double product() {
        double v = unary();
        for (;;) {
            if (take('*')) v *= unary();
            else if (take('/')) { double d = unary(); if (d == 0) throw new Bad("Can't divide by 0"); v /= d; }
            // 2π, 3(4+1), 2sin30
            else if (i < t.length() && (Character.isLetter(t.charAt(i)) || t.charAt(i) == '(' )) v *= power();
            else return v;
        }
    }
    private double unary() { if (take('-')) return -unary(); if (take('+')) return unary(); return power(); }
    private double power() {
        double v = post();
        if (take('^')) { double e = unary(); v = Math.pow(v, e); }
        return v;
    }
    private double post() {
        double v = atom();
        for (;;) {
            if (take('!')) { if (v < 0 || v != Math.rint(v) || v > 170) throw new Bad("! needs a whole number up to 170"); double f = 1; for (int k = 2; k <= v; k++) f *= k; v = f; }
            else if (take('%')) v /= 100;
            else return v;
        }
    }
    private double atom() {
        if (take('(')) { double v = sum(); if (!take(')')) throw new Bad("Missing )"); return v; }
        int st = i;
        while (i < t.length() && (Character.isDigit(t.charAt(i)) || t.charAt(i) == '.')) i++;
        if (i > st) {
            // 1.2E-3
            if (i < t.length() && t.charAt(i) == 'E') { int k = i + 1; if (k < t.length() && (t.charAt(k) == '-' || t.charAt(k) == '+')) k++; int d = k; while (k < t.length() && Character.isDigit(t.charAt(k))) k++; if (k > d) i = k; }
            try { return Double.parseDouble(t.substring(st, i)); } catch (Exception e) { throw new Bad("Check " + t.substring(st, i)); }
        }
        while (i < t.length() && Character.isLetter(t.charAt(i))) i++;
        String w = t.substring(st, i);
        if (w.isEmpty()) throw new Bad(i < t.length() ? "Check “" + t.charAt(i) + "”" : "Not finished");
        String[] fs = {"asinh", "acosh", "atanh", "asin", "acos", "atan", "sinh", "cosh", "tanh", "sqrt", "cbrt", "sin", "cos", "tan", "log", "exp", "abs", "ln"};
        for (String f : fs) if (w.startsWith(f)) {
            i = st + f.length();
            double pw = Double.NaN;
            if (take('^')) pw = unary();
            double x = at('(') ? atom() : unary();
            double v = call(f, x);
            return Double.isNaN(pw) ? v : Math.pow(v, pw);
        }
        if (w.startsWith("pi")) { i = st + 2; return Math.PI; }
        if (w.startsWith("Ans")) { i = st + 3; return vars.getOrDefault("Ans", 0.0); }
        String one = w.substring(0, 1);
        i = st + 1;
        if (vars.containsKey(one)) return vars.get(one);
        if (one.equals("e")) return Math.E;
        throw new Bad("“" + w + "” isn't known");
    }
    private double call(String f, double x) {
        double r = degrees ? Math.toRadians(x) : x;
        double back = degrees ? 180 / Math.PI : 1;
        switch (f) {
            case "sin": return clean(Math.sin(r));
            case "cos": return clean(Math.cos(r));
            case "tan": if (Math.abs(Math.cos(r)) < 1e-12) throw new Bad("tan has no value here"); return clean(Math.tan(r));
            case "asin": return Math.asin(x) * back;
            case "acos": return Math.acos(x) * back;
            case "atan": return Math.atan(x) * back;
            case "sinh": return Math.sinh(x);
            case "cosh": return Math.cosh(x);
            case "tanh": return Math.tanh(x);
            case "asinh": return Math.log(x + Math.sqrt(x * x + 1));
            case "acosh": return Math.log(x + Math.sqrt(x * x - 1));
            case "atanh": return 0.5 * Math.log((1 + x) / (1 - x));
            case "sqrt": if (x < 0) throw new Bad("√ of a number below 0"); return Math.sqrt(x);
            case "cbrt": return Math.cbrt(x);
            case "log": if (x <= 0) throw new Bad("log needs a number above 0"); return Math.log10(x);
            case "ln": if (x <= 0) throw new Bad("ln needs a number above 0"); return Math.log(x);
            case "exp": return Math.exp(x);
            default: return Math.abs(x);
        }
    }
    private static double clean(double v) { double r = Math.rint(v * 1e14) / 1e14; return Math.abs(r) < 1e-14 ? 0 : r; }

    /** 12 figures at most, without a tail of zeros; very big or small ones as ×10ⁿ */
    static String show(double v) {
        if (v == 0) return "0";
        double a = Math.abs(v);
        if (a >= 1e12 || a < 1e-7) {
            String[] p = String.format(java.util.Locale.US, "%.9e", v).split("e");
            return trim(p[0]) + "×10^" + Integer.parseInt(p[1]);
        }
        java.math.BigDecimal d = new java.math.BigDecimal(v).round(new java.math.MathContext(12));
        return d.stripTrailingZeros().toPlainString();
    }
    private static String trim(String s) { return s.contains(".") ? s.replaceAll("0+$", "").replaceAll("\\.$", "") : s; }

    // MARK: pharmacy (CalcPharmacy in EditorCalcPharmacy.swift: the same sums)

    static final String[] PHARM = {"Dose", "Drip", "Dilute", "CrCl", "BSA"};
    static final String[][] PHARM_IN = {{"Weight kg", "mg/kg", "Doses/day", "mg/mL"}, {"Volume mL", "Time h", "Drops/mL"}, {"C1", "V1", "C2", "V2"}, {"Age", "Weight kg", "SCr mg/dL"}, {"Height cm", "Weight kg"}};
    static final String[] PHARM_HINT = {"Type the weight and the mg/kg (doses a day and mg/mL if you want them)", "Type the volume and the time (drops per mL for drops a minute: 20 for most sets, 60 for micro-drip)", "Fill three of C1, V1, C2, V2 and leave the one you want empty", "Type age, weight and serum creatinine (mg/dL)", "Type height and weight"};
    /** the answer in lines, or null while something needed is missing */
    static String pharmacy(int k, Double[] v, boolean female) {
        StringBuilder o = new StringBuilder();
        switch (k) {
            case 0: {
                if (v[0] == null || v[1] == null) return null;
                double dose = v[0] * v[1];
                line(o, "Dose", dose, "mg");
                if (v[2] != null && v[2] > 0) line(o, "Per day", dose * v[2], "mg");
                if (v[3] != null && v[3] > 0) line(o, "Volume", dose / v[3], "mL");
                return o.toString();
            }
            case 1:
                if (v[0] == null || v[1] == null || v[1] <= 0) return null;
                line(o, "Rate", v[0] / v[1], "mL/h");
                if (v[2] != null && v[2] > 0) line(o, "Drops", v[0] * v[2] / (v[1] * 60), "gtt/min");
                return o.toString();
            case 2: {
                int e = -1, n = 0;
                for (int i = 0; i < 4; i++) if (v[i] == null) { e = i; n++; }
                if (n != 1) return null;
                double c1 = v[0] == null ? 0 : v[0], v1 = v[1] == null ? 0 : v[1], c2 = v[2] == null ? 0 : v[2], v2 = v[3] == null ? 0 : v[3];
                double by = e == 0 ? v1 : e == 1 ? c1 : e == 2 ? v2 : c2;
                if (by == 0) return null;
                double x = e < 2 ? c2 * v2 / by : c1 * v1 / by;
                line(o, new String[] {"C1", "V1", "C2", "V2"}[e], x, "");
                if (e == 3) line(o, "Add diluent", x - v1, "");
                return o.toString();
            }
            case 3: if (v[0] == null || v[1] == null || v[2] == null || v[2] <= 0) return null; line(o, "CrCl", (140 - v[0]) * v[1] / (72 * v[2]) * (female ? 0.85 : 1), "mL/min"); return o.toString();
            default: if (v[0] == null || v[1] == null || v[0] <= 0 || v[1] <= 0) return null; line(o, "BSA", Math.sqrt(v[0] * v[1] / 3600), "m²"); line(o, "BMI", v[1] / (v[0] / 100 * (v[0] / 100)), "kg/m²"); return o.toString();
        }
    }
    private static void line(StringBuilder o, String n, double v, String u) { if (o.length() > 0) o.append('\n'); o.append(n).append(" = ").append(show(Math.round(v * 10000) / 10000.0)).append(u.isEmpty() ? "" : " " + u); }
}
