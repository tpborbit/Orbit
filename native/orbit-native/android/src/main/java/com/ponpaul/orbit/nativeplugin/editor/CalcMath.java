package com.ponpaul.orbit.nativeplugin.editor;

import java.math.BigDecimal;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.TreeSet;

/** the calculator's sums: a port of EditorCalcMath.swift and EditorCalcPharmacy.swift (the same sums, the same words) */
final class CalcMath {
    private CalcMath() {}

    enum Why { SYNTAX, MATH, DIMENSION, ARGUMENT }
    static final class Err extends RuntimeException {
        final Why why;
        Err(Why w) { super(w == Why.SYNTAX ? "Syntax ERROR" : w == Why.MATH ? "Math ERROR" : w == Why.DIMENSION ? "Dimension ERROR" : "Argument ERROR", null, false, false); why = w; }
    }
    static Err syntax() { return new Err(Why.SYNTAX); }
    static Err math() { return new Err(Why.MATH); }
    static Err dim() { return new Err(Why.DIMENSION); }
    static Err argument() { return new Err(Why.ARGUMENT); }

    // MARK: numbers

    /** a complex number (real numbers are ones with im == 0) */
    static final class Cx {
        final double re, im;
        Cx(double re) { this(re, 0); }
        Cx(double re, double im) { this.re = re; this.im = im; }
        boolean isReal() { return Math.abs(im) <= 1e-12 * Math.max(1, Math.abs(re)); }
        double abs() { return Math.hypot(re, im); }
        double arg() { return Math.atan2(im, re); }
        Cx conj() { return new Cx(re, -im); }
        Cx add(Cx b) { return new Cx(re + b.re, im + b.im); }
        Cx sub(Cx b) { return new Cx(re - b.re, im - b.im); }
        Cx mul(Cx b) { return new Cx(re * b.re - im * b.im, re * b.im + im * b.re); }
        Cx div(Cx b) { double d = b.re * b.re + b.im * b.im; return new Cx((re * b.re + im * b.im) / d, (im * b.re - re * b.im) / d); }
        static Cx polar(double r, double t) { return new Cx(r * Math.cos(t), r * Math.sin(t)); }
        Cx pow(Cx e) {
            if (re == 0 && im == 0) return e.re > 0 ? new Cx(0) : new Cx(Double.NaN);
            double l = Math.log(abs()), t = arg();
            return polar(Math.exp(e.re * l - e.im * t), e.im * l + e.re * t);
        }
        Cx sqrt() { return im == 0 && re >= 0 ? new Cx(Math.sqrt(re)) : polar(Math.sqrt(abs()), arg() / 2); }
    }

    /** what a sum can give: a number, a matrix or a vector */
    static final class CVal {
        final Cx s;
        final double[][] m;
        final double[] v;
        private CVal(Cx s, double[][] m, double[] v) { this.s = s; this.m = m; this.v = v; }
        static CVal s(Cx c) { return new CVal(c, null, null); }
        static CVal s(double d) { return s(new Cx(d)); }
        static CVal m(double[][] m) { return new CVal(null, m, null); }
        static CVal v(double[] v) { return new CVal(null, null, v); }
        Double real() { return s != null && s.isReal() ? s.re : null; }
    }

    // MARK: settings

    static final class Setup {
        int angle = 0;          // 0 Deg, 1 Rad, 2 Gra
        boolean exact = true;   // answers as fractions / roots / π (else decimals)
        Integer fix, sci;       // Fix 0–9 decimals, Sci 1–10 significant figures
        int norm = 2;
        boolean mixed, polar, freq, eqComplex, tableG, engSymbol, commaDecimal, digitSep;
        String save() { return angle + ";" + exact + ";" + fix + ";" + sci + ";" + norm + ";" + mixed + ";" + polar + ";" + freq + ";" + eqComplex + ";" + tableG + ";" + engSymbol + ";" + commaDecimal + ";" + digitSep; }
        static Setup load(String t) {
            Setup s = new Setup();
            try {
                String[] a = t.split(";");
                s.angle = Integer.parseInt(a[0]); s.exact = a[1].equals("true");
                s.fix = a[2].equals("null") ? null : Integer.valueOf(a[2]); s.sci = a[3].equals("null") ? null : Integer.valueOf(a[3]);
                s.norm = Integer.parseInt(a[4]);
                boolean[] b = new boolean[8];
                for (int i = 0; i < 8; i++) b[i] = a[5 + i].equals("true");
                s.mixed = b[0]; s.polar = b[1]; s.freq = b[2]; s.eqComplex = b[3]; s.tableG = b[4]; s.engSymbol = b[5]; s.commaDecimal = b[6]; s.digitSep = b[7];
            } catch (Exception ignored) { return new Setup(); }
            return s;
        }
    }

    // MARK: constants and conversions

    static final class Constant { final String group, symbol, name; final double value; Constant(String g, String s, String n, double v) { group = g; symbol = s; name = n; value = v; } }
    static final class Conversion { final String group, label; final double factor, offset; Conversion(String g, String l, double f, double o) { group = g; label = l; factor = f; offset = o; } }
    static final List<Constant> CONSTANTS = new ArrayList<>();
    static final List<Conversion> CONVERSIONS = new ArrayList<>();
    private static void group(String g, Object... a) { for (int i = 0; i < a.length; i += 3) CONSTANTS.add(new Constant(g, (String) a[i], (String) a[i + 1], ((Number) a[i + 2]).doubleValue())); }
    private static void pairs(String g, Object... a) {
        for (int i = 0; i < a.length; i += 3) {
            double f = (Double) a[i + 2];
            CONVERSIONS.add(new Conversion(g, a[i] + "▸" + a[i + 1], f, 0));
            CONVERSIONS.add(new Conversion(g, a[i + 1] + "▸" + a[i], 1 / f, 0));
        }
    }
    static {
        group("Universal", "h", "Planck constant", 6.62607015e-34, "ħ", "Reduced Planck constant", 1.054571817e-34, "c₀", "Speed of light in vacuum", 299792458, "ε₀", "Electric constant", 8.8541878128e-12, "μ₀", "Magnetic constant", 1.25663706212e-6, "Z₀", "Impedance of vacuum", 376.730313668, "G", "Newtonian gravitation", 6.67430e-11, "lP", "Planck length", 1.616255e-35, "tP", "Planck time", 5.391247e-44);
        group("Electromagnetic", "μN", "Nuclear magneton", 5.0507837461e-27, "μB", "Bohr magneton", 9.2740100783e-24, "e", "Elementary charge", 1.602176634e-19, "Φ₀", "Magnetic flux quantum", 2.067833848e-15, "G₀", "Conductance quantum", 7.748091729e-5, "KJ", "Josephson constant", 4.835978484e14, "RK", "von Klitzing constant", 25812.80745);
        group("Atomic & nuclear", "mp", "Proton mass", 1.67262192369e-27, "mn", "Neutron mass", 1.67492749804e-27, "me", "Electron mass", 9.1093837015e-31, "mμ", "Muon mass", 1.883531627e-28, "a₀", "Bohr radius", 5.29177210903e-11, "α", "Fine-structure constant", 7.2973525693e-3, "re", "Classical electron radius", 2.8179403262e-15, "λc", "Compton wavelength", 2.42631023867e-12, "γp", "Proton gyromagnetic ratio", 2.6752218744e8, "λcp", "Proton Compton wavelength", 1.32140985539e-15, "λcn", "Neutron Compton wavelength", 1.31959090581e-15, "R∞", "Rydberg constant", 10973731.568160, "μp", "Proton magnetic moment", 1.41060679736e-26, "μe", "Electron magnetic moment", -9.2847647043e-24, "μn", "Neutron magnetic moment", -9.6623651e-27, "μμ", "Muon magnetic moment", -4.49044830e-26, "mτ", "Tau mass", 3.16754e-27, "Eh", "Hartree energy", 4.3597447222071e-18, "σe", "Thomson cross section", 6.6524587321e-29);
        group("Physico-chemical", "u", "Atomic mass constant", 1.66053906660e-27, "F", "Faraday constant", 96485.33212, "NA", "Avogadro constant", 6.02214076e23, "k", "Boltzmann constant", 1.380649e-23, "Vm", "Molar volume (273.15 K, 100 kPa)", 22.71095464e-3, "R", "Molar gas constant", 8.314462618, "C₁", "First radiation constant", 3.741771852e-16, "C₂", "Second radiation constant", 1.438776877e-2, "σ", "Stefan–Boltzmann constant", 5.670374419e-8);
        group("Adopted values", "g", "Standard gravity", 9.80665, "atm", "Standard atmosphere", 101325, "RK-90", "von Klitzing (1990)", 25812.807, "KJ-90", "Josephson (1990)", 4.835979e14);
        group("Other", "t", "Celsius temperature", 273.15);
        pairs("Length", "in", "cm", 2.54, "ft", "m", 0.3048, "yd", "m", 0.9144, "mile", "km", 1.609344, "n mile", "m", 1852.0, "pc", "km", 3.0856775814913673e13);
        pairs("Area", "acre", "m²", 4046.8564224);
        pairs("Volume", "gal (US)", "L", 3.785411784, "gal (UK)", "L", 4.54609);
        pairs("Mass", "oz", "g", 28.349523125, "lb", "kg", 0.45359237);
        pairs("Velocity", "km/h", "m/s", 1 / 3.6);
        pairs("Pressure", "atm", "Pa", 101325.0, "mmHg", "Pa", 133.322387415, "kgf/cm²", "Pa", 98066.5, "lbf/in²", "kPa", 6.894757293168);
        pairs("Energy", "kgf·m", "J", 9.80665, "cal", "J", 4.184);
        pairs("Power", "hp", "kW", 0.745699872);
        CONVERSIONS.add(new Conversion("Temperature", "°F▸°C", 5.0 / 9, -32 * 5.0 / 9));
        CONVERSIONS.add(new Conversion("Temperature", "°C▸°F", 9.0 / 5, 32));
    }

    // MARK: reading a sum

    /** marks a constant or a conversion (invisible) */
    static final String WJ = "\u2060";
    static final class Node {
        final String kind, op;
        double num;
        Node a, b;
        List<Node> args;
        int[] range;
        Node(String kind, String op) { this.kind = kind; this.op = op; }
        static Node num(double v) { Node n = new Node("num", ""); n.num = v; return n; }
        static Node bin(String op, Node a, Node b) { Node n = new Node("bin", op); n.a = a; n.b = b; return n; }
        static Node one(String kind, String op, Node a) { Node n = new Node(kind, op); n.a = a; return n; }
    }
    static final List<String> VARS = Arrays.asList("A", "B", "C", "D", "E", "F", "M", "X", "Y");
    static final String[] FUNCS = {"sinh⁻¹", "cosh⁻¹", "tanh⁻¹", "sin⁻¹", "cos⁻¹", "tan⁻¹", "sinh", "cosh", "tanh", "sin", "cos", "tan", "ln", "log", "√", "∛",
        "Abs", "∫", "d/dx", "Σ", "Pol", "Rec", "RanInt", "Rnd", "GCD", "LCM", "Intg", "Int", "Arg", "Conjg", "ReP", "ImP",
        "det", "Trn", "Identity", "UnitV", "Angle", "Sum", "Mean", "Min", "Max", "e^", "10^"};
    static final String[] NAMES = {"MatAns", "MatA", "MatB", "MatC", "MatD", "VctAns", "VctA", "VctB", "VctC", "VctD", "Ans", "PreAns", "Ran#", "π", "e"};
    static boolean digit(char c) { return c >= '0' && c <= '9'; }

    static final class Parser {
        private final String s;
        private int i, deep;
        private final boolean cells;
        Parser(String s) { this(s, false); }
        Parser(String s, boolean cells) { this.s = s; this.cells = cells; }

        Node parse() {
            Node n = expr();
            // a missing ")" at the end is fine, like a real calculator; anything else left over isn't
            while (i < s.length() && s.charAt(i) == ')') i++;
            if (i < s.length()) throw syntax();
            return n;
        }
        private boolean peek(String t) { return s.startsWith(t, i); }
        private boolean eat(String t) { if (peek(t)) { i += t.length(); return true; } return false; }
        private char at() { return i < s.length() ? s.charAt(i) : 0; }

        private Node expr() {
            if (++deep > 120) throw syntax();
            Node v = term();
            while (i < s.length()) {
                if (eat("+")) v = Node.bin("+", v, term()); else if (eat("−") || eat("-")) v = Node.bin("-", v, term()); else break;
            }
            deep--;
            return v;
        }
        private boolean startsValue() {
            if (i >= s.length()) return false;
            char c = s.charAt(i);
            if (digit(c) || c == '.' || c == '(' || c == 'i' || c == WJ.charAt(0)) return true;
            for (String n : NAMES) if (peek(n)) return true;
            for (String f : FUNCS) if (peek(f + "(")) return true;
            return VARS.contains(String.valueOf(c));
        }
        private Node term() {
            Node v = unary();
            while (i < s.length()) {
                if (eat("×")) v = Node.bin("*", v, unary());
                else if (eat("÷")) v = Node.bin("/", v, unary());
                else if (eat("•")) v = Node.bin("dot", v, unary());
                else if (eat("ᴘ")) v = Node.bin("P", v, unary());
                else if (eat("ᴄ")) v = Node.bin("C", v, unary());
                else if (eat("∠")) v = Node.bin("∠", v, unary());
                else if (startsValue()) v = Node.bin("*", v, power());
                else break;
            }
            return v;
        }
        private Node unary() {
            if (++deep > 120) throw syntax();
            Node n = eat("−") || eat("-") || eat("(−)") ? Node.one("neg", "", unary()) : eat("+") ? unary() : power();
            deep--;
            return n;
        }
        private Node power() {
            Node base = postfix();
            if (eat("^(") || eat("^")) { Node e = expr(); eat(")"); return Node.bin("^", base, e); }
            if (eat("ˣ√(")) { Node y = expr(); eat(")"); return Node.bin("root", base, y); }
            return base;
        }
        private Node postfix() {
            Node v = primary();
            loop: while (i < s.length()) {
                for (String p : new String[] {"²", "³", "⁻¹", "!", "%", "ʳ", "ᵍ"}) if (eat(p)) { v = Node.one("post", p, v); continue loop; }
                if (at() == WJ.charAt(0)) for (Conversion c : CONVERSIONS) if (eat(WJ + c.label + WJ)) { v = Node.one("post", "conv:" + c.label, v); continue loop; }
                break;
            }
            return v;
        }
        private double number() {
            int start = i;
            while (i < s.length() && (digit(s.charAt(i)) || s.charAt(i) == '.')) i++;
            double v = parseDouble(s.substring(start, i));
            if (eat("ᴇ")) {
                boolean neg = eat("−") || eat("-") || eat("(−)");
                int es = i;
                while (i < s.length() && digit(s.charAt(i))) i++;
                double e = parseDouble(s.substring(es, i));
                return v * Math.pow(10, neg ? -e : e);
            }
            return v;
        }
        private static double parseDouble(String t) { try { return Double.parseDouble(t); } catch (Exception e) { throw syntax(); } }
        private boolean numberNext() { return i < s.length() && (digit(s.charAt(i)) || s.charAt(i) == '.'); }

        private Node primary() {
            if (i >= s.length()) throw syntax();
            char c = s.charAt(i);
            if (digit(c) || c == '.') {
                double a = number();
                // fractions: 2⌟3, mixed 1⌟5⌟12
                if (eat("⌟")) {
                    double b = number();
                    if (eat("⌟")) { double d = number(); return Node.bin("+", Node.num(a), Node.bin("/", Node.num(b), Node.num(d))); }
                    return Node.bin("/", Node.num(a), Node.num(b));
                }
                // degrees, minutes, seconds
                if (eat("°")) {
                    double deg = a;
                    if (numberNext()) { double m = number(); eat("°"); deg += m / 60; if (numberNext()) { double sec = number(); eat("°"); deg += sec / 3600; } }
                    return Node.one("post", "°", Node.num(deg));
                }
                return Node.num(a);
            }
            if (eat("(")) { Node v = expr(); eat(")"); return v; }
            if (c == WJ.charAt(0)) {
                for (Constant k : CONSTANTS) if (eat(WJ + k.symbol + WJ)) return Node.num(k.value);
                throw syntax();
            }
            if (eat("i")) return new Node("imag", "");
            // spreadsheet cells A1–E45 (and ranges A1:A5)
            if (cells) {
                int[] rc = cellAhead();
                if (rc != null) {
                    if (eat(":")) { int[] rc2 = cellAhead(); if (rc2 != null) { Node n = new Node("range", ""); n.range = new int[] {rc[0], rc[1], rc2[0], rc2[1]}; return n; } }
                    Node n = new Node("cell", ""); n.range = rc; return n;
                }
            }
            for (String f : FUNCS) if (peek(f + "(")) {
                i += f.length() + 1;
                Node n = new Node("call", f);
                n.args = new ArrayList<>();
                if (!peek(")")) { n.args.add(expr()); while (eat(",")) n.args.add(expr()); }
                eat(")");
                return n;
            }
            for (String n : NAMES) if (eat(n)) return new Node("name", n);
            for (String v : VARS) if (eat(v)) return new Node("name", v);
            throw syntax();
        }
        private int[] cellAhead() {
            if (i >= s.length()) return null;
            int col = "ABCDE".indexOf(s.charAt(i));
            if (col < 0) return null;
            int j = i + 1;
            StringBuilder d = new StringBuilder();
            while (j < s.length() && digit(s.charAt(j)) && d.length() < 4) d.append(s.charAt(j++));
            if (d.length() == 0) return null;
            int r = Integer.parseInt(d.toString());
            if (r < 1 || r > 45) return null;
            i = j;
            return new int[] {r - 1, col};
        }
    }

    // MARK: working a sum out

    interface Cells { Double at(int row, int col); }
    static final class Env {
        Setup setup = new Setup();
        boolean complexMode;
        CVal ans = CVal.s(0), preAns = CVal.s(0);
        final Map<String, Cx> vars = new HashMap<>();
        final Map<String, double[][]> mats = new HashMap<>();
        final Map<String, double[]> vcts = new HashMap<>();
        Cells cell;
        Env copy() { Env e = new Env(); e.setup = setup; e.complexMode = complexMode; e.ans = ans; e.preAns = preAns; e.vars.putAll(vars); e.mats.putAll(mats); e.vcts.putAll(vcts); e.cell = cell; return e; }

        double toRad() { return setup.angle == 0 ? Math.PI / 180 : setup.angle == 1 ? 1 : Math.PI / 200; }
        CVal run(String t) { return eval(new Parser(t, cell != null).parse(), null); }
        double real(Node n, Double x) { Double r = eval(n, x).real(); if (r == null) throw math(); return r; }

        CVal eval(Node n, Double x) {
            switch (n.kind) {
                case "num": return CVal.s(n.num);
                case "imag": if (!complexMode) throw syntax(); return CVal.s(new Cx(0, 1));
                case "name": return name(n.op, x);
                case "cell": { Double v = cell == null ? null : cell.at(n.range[0], n.range[1]); return CVal.s(v == null ? 0 : v); }
                case "range": throw syntax();
                case "neg": return mul(CVal.s(-1), eval(n.a, x));
                case "bin": return bin(n, x);
                case "post": return post(n.op, eval(n.a, x));
                default: return call(n.op, n.args, x);
            }
        }
        private CVal name(String k, Double x) {
            switch (k) {
                case "π": return CVal.s(Math.PI);
                case "e": return CVal.s(Math.E);
                case "Ans": return ans;
                case "PreAns": return preAns;
                case "Ran#": return CVal.s((int) (Math.random() * 1000) / 1000.0);
                case "X": if (x != null) return CVal.s(x); return CVal.s(vars.getOrDefault("X", new Cx(0)));
                case "MatAns": if (ans.m != null) return ans; throw math();
                case "VctAns": if (ans.v != null) return ans; throw math();
                default:
                    if (k.startsWith("Mat")) { double[][] m = mats.get(k); if (m == null) throw dim(); return CVal.m(m); }
                    if (k.startsWith("Vct")) { double[] v = vcts.get(k); if (v == null) throw dim(); return CVal.v(v); }
                    return CVal.s(vars.getOrDefault(k, new Cx(0)));
            }
        }
        private CVal bin(Node n, Double x) {
            CVal l = eval(n.a, x), r = eval(n.b, x);
            switch (n.op) {
                case "dot": {
                    if (l.v == null || r.v == null || l.v.length != r.v.length) throw dim();
                    return CVal.s(dot(l.v, r.v));
                }
                case "+": return add(l, r, 1);
                case "-": return add(l, r, -1);
                case "*": return mul(l, r);
                case "/": if (r.s == null || r.s.abs() == 0) throw math(); return mul(l, CVal.s(new Cx(1).div(r.s)));
                case "^": {
                    Double e = r.real();
                    if (l.m != null && e != null && e == Math.rint(e)) { if (Math.abs(e) > 100) throw math(); return CVal.m(matPow(l.m, e.intValue())); }
                    if (l.s == null || r.s == null) throw math();
                    Cx p = l.s, q = r.s;
                    if (p.isReal() && q.isReal()) {
                        if (p.re < 0 && q.re != Math.rint(q.re)) {
                            // (−8)^(1/3) = −2 for odd roots
                            double inv = 1 / q.re;
                            if (inv == Math.rint(inv) && ((long) inv) % 2 != 0) return CVal.s(-Math.pow(-p.re, q.re));
                            if (complexMode) return CVal.s(p.pow(q));
                            throw math();
                        }
                        double v = Math.pow(p.re, q.re);
                        if (Double.isNaN(v)) throw math();
                        return CVal.s(v);
                    }
                    return CVal.s(p.pow(q));
                }
                case "root": {
                    Double k = l.real(), y = r.real();
                    if (k == null || y == null || k == 0) throw math();
                    if (y < 0 && k == Math.rint(k) && k.longValue() % 2 != 0) return CVal.s(-Math.pow(-y, 1 / k));
                    double v = Math.pow(y, 1 / k);
                    if (Double.isNaN(v)) throw math();
                    return CVal.s(v);
                }
                case "P": { Double a = l.real(), b = r.real(); if (a == null || b == null) throw math(); return CVal.s(perm(a, b)); }
                case "C": { Double a = l.real(), b = r.real(); if (a == null || b == null) throw math(); return CVal.s(comb(a, b)); }
                case "∠": { Double a = l.real(), t = r.real(); if (a == null || t == null) throw math(); return CVal.s(Cx.polar(a, t * toRad())); }
                default: throw syntax();
            }
        }
        private CVal post(String op, CVal v) {
            switch (op) {
                case "²": return mul(v, v);
                case "³": return mul(mul(v, v), v);
                case "⁻¹": if (v.m != null) return CVal.m(inverse(v.m)); if (v.s == null || v.s.abs() == 0) throw math(); return CVal.s(new Cx(1).div(v.s));
                case "%": return mul(v, CVal.s(0.01));
                default:
            }
            Double r = v.real();
            if (r == null) throw math();
            switch (op) {
                case "!": return CVal.s(fact(r));
                case "°": return CVal.s(r * (Math.PI / 180) / toRad());
                case "ʳ": return CVal.s(r / toRad());
                case "ᵍ": return CVal.s(r * (Math.PI / 200) / toRad());
                default:
                    for (Conversion c : CONVERSIONS) if (op.equals("conv:" + c.label)) return CVal.s(r * c.factor + c.offset);
                    throw syntax();
            }
        }
        private CVal add(CVal a, CVal b, double sign) {
            if (a.s != null && b.s != null) return CVal.s(sign > 0 ? a.s.add(b.s) : a.s.sub(b.s));
            if (a.m != null && b.m != null) {
                if (a.m.length != b.m.length || a.m[0].length != b.m[0].length) throw dim();
                double[][] o = new double[a.m.length][a.m[0].length];
                for (int i = 0; i < o.length; i++) for (int j = 0; j < o[0].length; j++) o[i][j] = a.m[i][j] + sign * b.m[i][j];
                return CVal.m(o);
            }
            if (a.v != null && b.v != null) {
                if (a.v.length != b.v.length) throw dim();
                double[] o = new double[a.v.length];
                for (int i = 0; i < o.length; i++) o[i] = a.v[i] + sign * b.v[i];
                return CVal.v(o);
            }
            throw dim();
        }
        private CVal mul(CVal a, CVal b) {
            if (a.s != null && b.s != null) return CVal.s(a.s.mul(b.s));
            CVal num = a.s != null ? a : b.s != null ? b : null, other = a.s != null ? b : a;
            if (num != null) {
                if (!num.s.isReal()) throw math();
                double k = num.s.re;
                if (other.m != null) { double[][] o = new double[other.m.length][]; for (int i = 0; i < o.length; i++) { o[i] = other.m[i].clone(); for (int j = 0; j < o[i].length; j++) o[i][j] *= k; } return CVal.m(o); }
                double[] o = other.v.clone(); for (int i = 0; i < o.length; i++) o[i] *= k; return CVal.v(o);
            }
            if (a.m != null && b.m != null) return CVal.m(matMul(a.m, b.m));
            if (a.v != null && b.v != null) {
                // × between vectors: the cross product
                double[] p = a.v, q = b.v;
                if (p.length != 3 || q.length != 3) { if (p.length == 2 && q.length == 2) return CVal.v(new double[] {0, 0, p[0] * q[1] - p[1] * q[0]}); throw dim(); }
                return CVal.v(new double[] {p[1] * q[2] - p[2] * q[1], p[2] * q[0] - p[0] * q[2], p[0] * q[1] - p[1] * q[0]});
            }
            throw dim();
        }
        private static double dot(double[] a, double[] b) { double s = 0; for (int i = 0; i < a.length; i++) s += a[i] * b[i]; return s; }

        private CVal call(String f, List<Node> args, Double x) {
            java.util.function.IntConsumer need = n -> { if (args.size() < n) throw argument(); };
            switch (f) {
                case "∫": { need.accept(3); double a = real(args.get(1), x), b = real(args.get(2), x); return CVal.s(integrate(v -> real(args.get(0), v), a, b)); }
                case "d/dx": { need.accept(2); double at = real(args.get(1), x); return CVal.s(derivative(v -> real(args.get(0), v), at)); }
                case "Σ": {
                    need.accept(3);
                    double a = real(args.get(1), x), b = real(args.get(2), x);
                    if (a != Math.rint(a) || b != Math.rint(b) || b < a || b - a > 1_000_000) throw math();
                    double sum = 0;
                    for (double k = a; k <= b; k++) sum += real(args.get(0), k);
                    return CVal.s(sum);
                }
                case "log":
                    if (args.size() >= 2) { double base = real(args.get(0), x), v = real(args.get(1), x); if (base <= 0 || base == 1 || v <= 0) throw math(); return CVal.s(Math.log(v) / Math.log(base)); }
                    break;
                case "Abs": {
                    need.accept(1);
                    CVal v = eval(args.get(0), x);
                    if (v.s != null) return CVal.s(v.s.abs());
                    if (v.v != null) return CVal.s(Math.sqrt(dot(v.v, v.v)));
                    return CVal.s(Math.abs(det(v.m)));
                }
                case "Arg": case "Conjg": case "ReP": case "ImP": {
                    need.accept(1);
                    Cx c = eval(args.get(0), x).s;
                    if (c == null) throw math();
                    return f.equals("Arg") ? CVal.s(c.arg() / toRad()) : f.equals("Conjg") ? CVal.s(c.conj()) : CVal.s(f.equals("ReP") ? c.re : c.im);
                }
                case "√": {
                    need.accept(1);
                    Cx c = eval(args.get(0), x).s;
                    if (c == null) throw math();
                    if (c.isReal() && c.re >= 0) return CVal.s(Math.sqrt(c.re));
                    if (complexMode) return CVal.s(c.sqrt());
                    throw math();
                }
                case "e^": {
                    need.accept(1);
                    Cx c = eval(args.get(0), x).s;
                    if (c == null) throw math();
                    return c.isReal() ? CVal.s(Math.exp(c.re)) : CVal.s(Cx.polar(Math.exp(c.re), c.im));
                }
                case "10^": need.accept(1); return CVal.s(Math.pow(10, real(args.get(0), x)));
                case "det": case "Trn": {
                    need.accept(1);
                    double[][] m = eval(args.get(0), x).m;
                    if (m == null) throw math();
                    return f.equals("det") ? CVal.s(det(m)) : CVal.m(trn(m));
                }
                case "Identity": {
                    need.accept(1);
                    double n = real(args.get(0), x);
                    if (n < 1 || n > 4 || n != Math.rint(n)) throw math();
                    double[][] m = new double[(int) n][(int) n];
                    for (int i = 0; i < n; i++) m[i][i] = 1;
                    return CVal.m(m);
                }
                case "UnitV": {
                    need.accept(1);
                    double[] v = eval(args.get(0), x).v;
                    if (v == null) throw math();
                    double l = Math.sqrt(dot(v, v));
                    if (l <= 0) throw math();
                    double[] o = v.clone();
                    for (int i = 0; i < o.length; i++) o[i] /= l;
                    return CVal.v(o);
                }
                case "Angle": {
                    need.accept(2);
                    double[] p = eval(args.get(0), x).v, q = eval(args.get(1), x).v;
                    if (p == null || q == null || p.length != q.length) throw dim();
                    double l = Math.sqrt(dot(p, p)) * Math.sqrt(dot(q, q));
                    if (l <= 0) throw math();
                    return CVal.s(Math.acos(Math.max(-1, Math.min(1, dot(p, q) / l))) / toRad());
                }
                case "Sum": case "Mean": case "Min": case "Max": {
                    need.accept(1);
                    List<Double> vals = new ArrayList<>();
                    for (Node a : args) {
                        if (a.kind.equals("range")) {
                            int[] r = a.range;
                            for (int rr = Math.min(r[0], r[2]); rr <= Math.max(r[0], r[2]); rr++) for (int cc = Math.min(r[1], r[3]); cc <= Math.max(r[1], r[3]); cc++) { Double v = cell == null ? null : cell.at(rr, cc); if (v != null) vals.add(v); }
                        } else vals.add(real(a, x));
                    }
                    if (vals.isEmpty()) throw math();
                    double sum = 0, lo = vals.get(0), hi = lo;
                    for (double v : vals) { sum += v; lo = Math.min(lo, v); hi = Math.max(hi, v); }
                    return CVal.s(f.equals("Sum") ? sum : f.equals("Mean") ? sum / vals.size() : f.equals("Min") ? lo : hi);
                }
                default:
            }
            // everything else takes real numbers
            double[] xs = new double[args.size()];
            for (int i = 0; i < xs.length; i++) xs[i] = real(args.get(i), x);
            if (xs.length == 0) throw argument();
            double a = xs[0], v, to = toRad();
            switch (f) {
                case "sin": v = Math.sin(a * to); break;
                case "cos": v = Math.cos(a * to); break;
                case "tan": if (Math.abs(Math.cos(a * to)) < 1e-15) throw math(); v = Math.tan(a * to); break;
                case "sin⁻¹": if (Math.abs(a) > 1) throw math(); v = Math.asin(a) / to; break;
                case "cos⁻¹": if (Math.abs(a) > 1) throw math(); v = Math.acos(a) / to; break;
                case "tan⁻¹": v = Math.atan(a) / to; break;
                case "sinh": v = Math.sinh(a); break;
                case "cosh": v = Math.cosh(a); break;
                case "tanh": v = Math.tanh(a); break;
                case "sinh⁻¹": v = Math.signum(a) * Math.log(Math.abs(a) + Math.sqrt(a * a + 1)); break;
                case "cosh⁻¹": if (a < 1) throw math(); v = Math.log(a + Math.sqrt(a * a - 1)); break;
                case "tanh⁻¹": if (Math.abs(a) >= 1) throw math(); v = 0.5 * Math.log((1 + a) / (1 - a)); break;
                case "ln": if (a <= 0) throw math(); v = Math.log(a); break;
                case "log": if (a <= 0) throw math(); v = Math.log10(a); break;
                case "∛": v = Math.cbrt(a); break;
                case "Pol": if (xs.length < 2) throw argument(); return CVal.v(new double[] {Math.hypot(a, xs[1]), Math.atan2(xs[1], a) / to});
                case "Rec": if (xs.length < 2) throw argument(); return CVal.v(new double[] {a * Math.cos(xs[1] * to), a * Math.sin(xs[1] * to)});
                case "RanInt": if (xs.length < 2 || a != Math.rint(a) || xs[1] != Math.rint(xs[1]) || xs[1] < a) throw math(); v = Math.floor(a + Math.random() * (xs[1] - a + 1)); break;
                case "Rnd": try { v = Double.parseDouble(decimal(a, setup)); } catch (Exception e) { v = a; } break;
                case "GCD": case "LCM": {
                    if (xs.length < 2) throw math();
                    for (double y : xs) if (y != Math.rint(y) || Math.abs(y) >= 1e15) throw math();
                    long g = Math.abs((long) a), l = g;
                    for (int i = 1; i < xs.length; i++) {
                        long yy = Math.abs((long) xs[i]), gg = gcd(l, yy);
                        l = gg == 0 ? 0 : l / gg * yy;
                        g = gcd(g, yy);
                    }
                    v = f.equals("GCD") ? g : l;
                    break;
                }
                case "Int": v = a < 0 ? -Math.floor(-a) : Math.floor(a); break;
                case "Intg": v = Math.floor(a); break;
                default: throw syntax();
            }
            if (Math.abs(v) < 1e-13) v = 0;
            if (Double.isNaN(v) || Double.isInfinite(v)) throw math();
            return CVal.s(v);
        }
    }

    // MARK: maths

    static long gcd(long a, long b) { return b == 0 ? Math.abs(a) : gcd(b, a % b); }
    static double fact(double n) {
        if (n < 0 || n > 170 || n != Math.rint(n)) throw math();
        double r = 1;
        for (double k = 2; k <= n; k++) r *= k;
        return r;
    }
    static double perm(double n, double r) {
        if (n != Math.rint(n) || r != Math.rint(r) || n < 0 || r < 0 || r > n || r > 10_000) throw math();
        double v = 1;
        for (double k = n - r + 1; k <= n; k++) { v *= k; if (Double.isInfinite(v)) throw math(); }
        return v;
    }
    static double comb(double n, double r) { return perm(n, r) / fact(r); }

    interface Fn { double at(double x); }
    private static final double[] XGK = {0.991455371120812639, 0.949107912342758525, 0.864864423359769073, 0.741531185599394440, 0.586087235467691130, 0.405845151377397167, 0.207784955007898468, 0};
    private static final double[] WGK = {0.022935322010529225, 0.063092092629978553, 0.104790010322250184, 0.140653259715525919, 0.169004726639267903, 0.190350578064785410, 0.204432940075298892, 0.209482141084727828};
    private static final double[] WG = {0.129484966168869693, 0.279705391489276668, 0.381830050505118945, 0.417959183673469388};
    /** ∫ from a to b: adaptive Gauss–Kronrod (15 points) */
    static double integrate(Fn f, double a, double b) {
        if (a == b) return 0;
        double v = rec(f, a, b, 0, new int[1]);
        if (Double.isNaN(v) || Double.isInfinite(v)) throw math();
        return v;
    }
    private static double rec(Fn f, double lo, double hi, int depth, int[] evals) {
        double c = (lo + hi) / 2, h = (hi - lo) / 2, fc = f.at(c), k = fc * WGK[7], g = fc * WG[3];
        for (int j = 0; j < 7; j++) {
            double dx = h * XGK[j], s = f.at(c - dx) + f.at(c + dx);
            k += WGK[j] * s;
            if (j % 2 == 1) g += WG[j / 2] * s;
        }
        evals[0] += 15;
        double v = k * h, err = Math.abs((k - g) * h);
        if (err < 1e-11 * Math.max(1, Math.abs(v)) || depth > 18 || evals[0] > 200_000 || Double.isNaN(v)) return v;
        return rec(f, lo, c, depth + 1, evals) + rec(f, c, hi, depth + 1, evals);
    }
    /** d/dx at a point (central differences, Richardson) */
    static double derivative(Fn f, double x) {
        double h = 1e-2 * Math.max(1, Math.abs(x));
        double[][] t = new double[6][];
        for (int i = 0; i < 6; i++) {
            double[] row = new double[i + 1];
            row[0] = (f.at(x + h) - f.at(x - h)) / (2 * h);
            for (int j = 0; j < i; j++) { double p = Math.pow(4, j + 1); row[j + 1] = (p * row[j] - t[i - 1][j]) / (p - 1); }
            t[i] = row;
            h /= 2;
        }
        double v = t[5][5];
        if (Double.isNaN(v) || Double.isInfinite(v)) throw math();
        return Math.abs(v) < 1e-10 ? 0 : v;
    }
    private static boolean fine(double v) { return !Double.isNaN(v) && !Double.isInfinite(v); }
    private static Double tryAt(Fn f, double x) { try { double v = f.at(x); return fine(v) ? v : null; } catch (Err e) { return null; } }
    /** SOLVE: a root of f near a guess (Newton, then a widening search with bisection) */
    static double solve(Fn f, double guess) {
        double x = guess;
        for (int n = 0; n < 80; n++) {
            double y = f.at(x);
            if (Math.abs(y) < 1e-14) return clean(x);
            double h = 1e-6 * Math.max(1, Math.abs(x)), d = (f.at(x + h) - f.at(x - h)) / (2 * h);
            if (d == 0 || !fine(d)) break;
            double nx = x - y / d;
            if (!fine(nx)) break;
            if (Math.abs(nx - x) < 1e-13 * Math.max(1, Math.abs(x))) { x = nx; double fx = Math.abs(f.at(x)); if (fx < 1e-8 * Math.max(1, Math.abs(y)) || fx < 1e-9) return clean(x); break; }
            x = nx;
        }
        Double here = tryAt(f, x);
        if (here != null && Math.abs(here) < 1e-9) return clean(x);
        // look for a change of sign around the guess, then halve the gap
        double step = Math.max(1, Math.abs(guess)) * 0.01, lo = guess, flo = f.at(lo);
        for (int n = 0; n < 60; n++) {
            for (double hi : new double[] {guess + step, guess - step}) {
                Double fhi = tryAt(f, hi);
                if (fhi != null && fine(flo) && fhi * flo <= 0) {
                    double a = lo, b = hi, fa = flo;
                    for (int k = 0; k < 200; k++) {
                        double m = (a + b) / 2, fm = f.at(m);
                        if (fm == 0 || Math.abs(b - a) < 1e-14 * Math.max(1, Math.abs(m))) return clean(m);
                        if (fa * fm < 0) b = m; else { a = m; fa = fm; }
                    }
                    return clean((a + b) / 2);
                }
            }
            step *= 1.6;
        }
        throw math();
    }
    static double clean(double x) { return Math.abs(x - Math.rint(x)) < 1e-10 ? Math.rint(x) + 0.0 : x; }

    /** n linear equations in n unknowns: rows of [a1 … an, c] */
    static double[] simultaneous(double[][] rows) {
        int n = rows.length;
        double[][] m = new double[n][];
        for (int i = 0; i < n; i++) m[i] = rows[i].clone();
        for (int c = 0; c < n; c++) {
            int p = c;
            for (int r = c + 1; r < n; r++) if (Math.abs(m[r][c]) > Math.abs(m[p][c])) p = r;
            if (!(Math.abs(m[p][c]) > 1e-12)) return null;
            double[] t = m[c]; m[c] = m[p]; m[p] = t;
            for (int r = 0; r < n; r++) if (r != c) { double k = m[r][c] / m[c][c]; for (int j = c; j <= n; j++) m[r][j] -= k * m[c][j]; }
        }
        double[] o = new double[n];
        for (int i = 0; i < n; i++) o[i] = clean(m[i][n] / m[i][i]);
        return o;
    }

    /** the roots of a polynomial (highest power first), complex too */
    static List<Cx> polyRoots(double[] coef) {
        int from = 0;
        while (from < coef.length && coef[from] == 0) from++;
        double[] c = Arrays.copyOfRange(coef, from, coef.length);
        int n = c.length - 1;
        if (n < 1) return null;
        if (n == 1) return Arrays.asList(new Cx(-c[1] / c[0]));
        if (n == 2) {
            double a = c[0], b = c[1], cc = c[2], d = b * b - 4 * a * cc;
            if (d >= 0) {
                double q = -0.5 * (b + (b >= 0 ? 1 : -1) * Math.sqrt(d)), r1 = q / a, r2 = q == 0 ? 0 : cc / q;
                return Arrays.asList(new Cx(clean(Math.max(r1, r2))), new Cx(clean(Math.min(r1, r2))));
            }
            return Arrays.asList(new Cx(-b / (2 * a), Math.sqrt(-d) / (2 * a)), new Cx(-b / (2 * a), -Math.sqrt(-d) / (2 * a)));
        }
        // Durand–Kerner
        double lead = c[0];
        Cx[] mon = new Cx[c.length], roots = new Cx[n];
        for (int i = 0; i < c.length; i++) mon[i] = new Cx(c[i] / lead);
        for (int i = 0; i < n; i++) roots[i] = Cx.polar(1, 0.4 + 2 * Math.PI * i / n).mul(new Cx(1 + Math.abs(c[n] / lead)));
        for (int it = 0; it < 500; it++) {
            double change = 0;
            for (int i = 0; i < n; i++) {
                Cx d = new Cx(1);
                for (int j = 0; j < n; j++) if (j != i) d = d.mul(roots[i].sub(roots[j]));
                if (d.abs() == 0) d = new Cx(1e-12);
                Cx p = new Cx(0);
                for (Cx k : mon) p = p.mul(roots[i]).add(k);
                Cx nr = roots[i].sub(p.div(d));
                change = Math.max(change, nr.sub(roots[i]).abs());
                roots[i] = nr;
            }
            if (change < 1e-15) break;
        }
        List<Cx> out = new ArrayList<>();
        for (Cx r : roots) out.add(new Cx(clean(r.re), Math.abs(r.im) < 1e-9 * Math.max(1, Math.abs(r.re)) ? 0 : r.im));
        out.sort((a, b) -> {
            int k = Integer.compare(a.im == 0 ? 0 : 1, b.im == 0 ? 0 : 1);
            if (k != 0) return k;
            k = Double.compare(b.re, a.re);
            return k != 0 ? k : Double.compare(b.im, a.im);
        });
        return out;
    }

    /** a polynomial inequality: the x where it holds, as words like "2 < x < 3" */
    static String inequality(double[] coef, String kind, java.util.function.DoubleFunction<String> format) {
        TreeSet<Double> set = new TreeSet<>();
        List<Cx> all = polyRoots(coef);
        if (all != null) for (Cx r : all) if (r.im == 0) set.add(r.re + 0.0);
        List<Double> roots = new ArrayList<>(set);
        boolean strict = kind.equals(">") || kind.equals("<");
        java.util.function.DoublePredicate holds = x -> {
            double v = 0;
            for (double k : coef) v = v * x + k;
            return kind.equals(">") ? v > 0 : kind.equals("<") ? v < 0 : kind.equals("≥") ? v >= 0 : v <= 0;
        };
        if (roots.isEmpty()) return holds.test(0) ? "All real numbers" : "No solution";
        List<Double> pts = new ArrayList<>(roots);
        pts.add(0, Double.NEGATIVE_INFINITY);
        pts.add(Double.POSITIVE_INFINITY);
        List<double[]> parts = new ArrayList<>();
        for (int k = 0; k < pts.size() - 1; k++) {
            double a = pts.get(k), b = pts.get(k + 1);
            double mid = Double.isInfinite(a) ? b - 1 : Double.isInfinite(b) ? a + 1 : (a + b) / 2;
            if (holds.test(mid)) {
                double[] last = parts.isEmpty() ? null : parts.get(parts.size() - 1);
                if (last != null && last[1] == a && !strict) last[1] = b; else parts.add(new double[] {a, b});
            }
        }
        String op = strict ? "<" : "≤";
        List<String> words = new ArrayList<>();
        for (double[] p : parts) {
            boolean lo = Double.isInfinite(p[0]), hi = Double.isInfinite(p[1]);
            words.add(lo && hi ? "All real numbers" : lo ? "x " + op + " " + format.apply(p[1]) : hi ? format.apply(p[0]) + " " + op + " x" : format.apply(p[0]) + " " + op + " x " + op + " " + format.apply(p[1]));
        }
        // ≥ / ≤ also hold where it touches 0
        if (!strict) for (double r : roots) {
            boolean in = false;
            for (double[] p : parts) if (p[0] <= r && r <= p[1]) in = true;
            if (!in) words.add("x = " + format.apply(r));
        }
        return words.isEmpty() ? "No solution" : String.join(",  ", words);
    }

    // MARK: statistics

    static final class Stats {
        double n, meanX, sumX, sumX2, sx, sxPop, meanY, sumY, sumY2, sumXY, sy, syPop, minX, q1, med, q3, maxX, a, b, c;
        Double r;
    }
    static final String[] REGRESSIONS = {"1-Variable", "y=a+bx", "y=a+bx+cx²", "y=a+b·ln x", "y=a·e^(bx)", "y=a·b^x", "y=a·x^b", "y=a+b/x"};

    private static double median(List<Double> l, int from, int to) {
        int k = to - from;
        if (k <= 0) return 0;
        return k % 2 == 1 ? l.get(from + k / 2) : (l.get(from + k / 2 - 1) + l.get(from + k / 2)) / 2;
    }
    /** rows of (x, y, freq) */
    static Stats stats(List<double[]> rows, int type) {
        List<double[]> data = new ArrayList<>();
        for (double[] d : rows) if (d[2] > 0) data.add(d);
        if (data.isEmpty()) throw math();
        Stats s = new Stats();
        for (double[] d : data) { s.n += d[2]; s.sumX += d[0] * d[2]; s.sumX2 += d[0] * d[0] * d[2]; }
        s.meanX = s.sumX / s.n;
        double varX = Math.max(0, s.sumX2 / s.n - s.meanX * s.meanX);
        s.sxPop = Math.sqrt(varX);
        s.sx = s.n > 1 ? Math.sqrt(varX * s.n / (s.n - 1)) : 0;
        // quartiles: medians of the lower and upper halves
        List<Double> xs = new ArrayList<>();
        for (double[] d : data) for (int i = 0; i < (int) Math.min(d[2], 100_000) && xs.size() < 400_000; i++) xs.add(d[0]);
        java.util.Collections.sort(xs);
        int n = xs.size(), half = n / 2;
        s.minX = n > 0 ? xs.get(0) : 0;
        s.maxX = n > 0 ? xs.get(n - 1) : 0;
        s.med = median(xs, 0, n);
        s.q1 = n > 1 ? median(xs, 0, half) : s.med;
        s.q3 = n > 1 ? median(xs, n - half, n) : s.med;
        if (type <= 0) return s;
        for (double[] d : data) { s.sumY += d[1] * d[2]; s.sumY2 += d[1] * d[1] * d[2]; s.sumXY += d[0] * d[1] * d[2]; }
        s.meanY = s.sumY / s.n;
        double varY = Math.max(0, s.sumY2 / s.n - s.meanY * s.meanY);
        s.syPop = Math.sqrt(varY);
        s.sy = s.n > 1 ? Math.sqrt(varY * s.n / (s.n - 1)) : 0;
        if (type == 2) {
            double[][] m = new double[3][4];
            for (double[] d : data) {
                double[] p = {1, d[0], d[0] * d[0]};
                for (int r = 0; r < 3; r++) { for (int c = 0; c < 3; c++) m[r][c] += d[2] * p[r] * p[c]; m[r][3] += d[2] * p[r] * d[1]; }
            }
            double[] abc = simultaneous(m);
            if (abc == null) throw math();
            s.a = abc[0]; s.b = abc[1]; s.c = abc[2];
            return s;
        }
        boolean logX = type == 3 || type == 6, logY = type == 4 || type == 5 || type == 6;
        double sw = 0, su = 0, sv = 0, suu = 0, svv = 0, suv = 0;
        for (double[] d : data) {
            if (logX && d[0] <= 0 || logY && d[1] <= 0 || type == 7 && d[0] == 0) throw math();
            double u = logX ? Math.log(d[0]) : type == 7 ? 1 / d[0] : d[0], v = logY ? Math.log(d[1]) : d[1], w = d[2];
            sw += w; su += u * w; sv += v * w; suu += u * u * w; svv += v * v * w; suv += u * v * w;
        }
        double sxx = suu - su * su / sw, syy = svv - sv * sv / sw, sxy = suv - su * sv / sw;
        if (sxx == 0) throw math();
        double b = sxy / sxx, a = (sv - b * su) / sw;
        s.r = syy > 0 ? sxy / Math.sqrt(sxx * syy) : null;
        s.a = logY ? Math.exp(a) : a;
        s.b = type == 5 ? Math.exp(b) : b;
        return s;
    }
    /** ŷ for an x on the fitted curve */
    static double estimateY(Stats s, int type, double x) {
        switch (type) {
            case 1: return s.a + s.b * x;
            case 2: return s.a + s.b * x + s.c * x * x;
            case 3: return s.a + s.b * Math.log(x);
            case 4: return s.a * Math.exp(s.b * x);
            case 5: return s.a * Math.pow(s.b, x);
            case 6: return s.a * Math.pow(x, s.b);
            default: return s.a + s.b / x;
        }
    }

    // MARK: distributions

    static double normalPD(double x, double s, double m) { return Math.exp(-Math.pow((x - m) / s, 2) / 2) / (s * Math.sqrt(2 * Math.PI)); }
    /** the complementary error function, to about 1e-15 */
    static double erfc(double x) {
        if (x < 0) return 2 - erfc(-x);
        if (x < 2) {
            double t = x, sum = x;
            for (int n = 1; n < 80; n++) { t *= -x * x / n; sum += t / (2 * n + 1); }
            return 1 - sum * 2 / Math.sqrt(Math.PI);
        }
        if (x > 27) return 0;
        double f = 0;
        for (int n = 90; n >= 1; n--) f = n / 2.0 / (x + f);
        return Math.exp(-x * x) / Math.sqrt(Math.PI) / (x + f);
    }
    static double phi(double z) { return 0.5 * erfc(-z / Math.sqrt(2)); }
    static double normalCD(double lo, double hi, double s, double m) { return phi((hi - m) / s) - phi((lo - m) / s); }
    /** the x with this much area to its left */
    static double inverseNormal(double p, double s, double m) {
        if (!(p > 0 && p < 1 && s > 0)) throw math();
        double[] a = {-3.969683028665376e+01, 2.209460984245205e+02, -2.759285104469687e+02, 1.383577518672690e+02, -3.066479806614716e+01, 2.506628277459239e+00};
        double[] b = {-5.447609879822406e+01, 1.615858368580409e+02, -1.556989798598866e+02, 6.680131188771972e+01, -1.328068155288572e+01};
        double[] c = {-7.784894002430293e-03, -3.223964580411365e-01, -2.400758277161838e+00, -2.549732539343734e+00, 4.374664141464968e+00, 2.938163982698783e+00};
        double[] d = {7.784695709041462e-03, 3.224671290700398e-01, 2.445134137142996e+00, 3.754408661907416e+00};
        double z;
        if (p < 0.02425 || p > 1 - 0.02425) {
            double q = Math.sqrt(-2 * Math.log(p < 0.5 ? p : 1 - p));
            z = (((((c[0] * q + c[1]) * q + c[2]) * q + c[3]) * q + c[4]) * q + c[5]) / ((((d[0] * q + d[1]) * q + d[2]) * q + d[3]) * q + 1);
            if (p > 0.5) z = -z;
        } else {
            double q = p - 0.5, r = q * q;
            z = (((((a[0] * r + a[1]) * r + a[2]) * r + a[3]) * r + a[4]) * r + a[5]) * q / (((((b[0] * r + b[1]) * r + b[2]) * r + b[3]) * r + b[4]) * r + 1);
        }
        for (int i = 0; i < 2; i++) z -= (phi(z) - p) / (Math.exp(-z * z / 2) / Math.sqrt(2 * Math.PI));
        return m + s * z;
    }
    /** ln Γ(x), x > 0 (Lanczos) */
    static double lgamma(double x) {
        double[] g = {0.99999999999980993, 676.5203681218851, -1259.1392167224028, 771.32342877765313, -176.61502916214059, 12.507343278686905, -0.13857109526572012, 9.9843695780195716e-6, 1.5056327351493116e-7};
        double z = x - 1, a = g[0], t = z + 7.5;
        for (int i = 1; i < 9; i++) a += g[i] / (z + i);
        return 0.5 * Math.log(2 * Math.PI) + (z + 0.5) * Math.log(t) - t + Math.log(a);
    }
    static double binomialPD(double k, double n, double p) {
        if (!(n >= 0 && n == Math.rint(n) && p >= 0 && p <= 1)) throw math();
        if (!(k >= 0 && k <= n && k == Math.rint(k))) return 0;
        if (p == 0) return k == 0 ? 1 : 0;
        if (p == 1) return k == n ? 1 : 0;
        return Math.exp(lgamma(n + 1) - lgamma(k + 1) - lgamma(n - k + 1) + k * Math.log(p) + (n - k) * Math.log(1 - p));
    }
    static double binomialCD(double lo, double hi, double n, double p) {
        double s = 0, top = Math.min(n, Math.floor(hi));
        if (top - Math.max(0, Math.ceil(lo)) > 200_000) throw math();
        for (double k = Math.max(0, Math.ceil(lo)); k <= top; k++) s += binomialPD(k, n, p);
        return Math.min(1, s);
    }
    static double poissonPD(double k, double mu) {
        if (!(mu > 0)) throw math();
        if (!(k >= 0 && k == Math.rint(k))) return 0;
        return Math.exp(k * Math.log(mu) - mu - lgamma(k + 1));
    }
    static double poissonCD(double lo, double hi, double mu) {
        double s = 0;
        for (double k = Math.max(0, Math.ceil(lo)); k <= Math.floor(hi) && k < 100_000; k++) s += poissonPD(k, mu);
        return Math.min(1, s);
    }
    /** prime factors (FACT) */
    static String factor(double v) {
        if (!(v == Math.rint(v) && v >= 2 && v < 1e10)) return null;
        long n = (long) v;
        List<String> parts = new ArrayList<>();
        for (long p = 2; p * p <= n; p += p == 2 ? 1 : 2) {
            int k = 0;
            while (n % p == 0) { n /= p; k++; }
            if (k > 0) parts.add(k > 1 ? p + sup(k) : "" + p);
        }
        if (n > 1) parts.add("" + n);
        return String.join("×", parts);
    }

    // MARK: matrices

    static double[][] matMul(double[][] a, double[][] b) {
        int ac = a[0].length;
        if (ac != b.length) throw dim();
        double[][] o = new double[a.length][b[0].length];
        for (int i = 0; i < a.length; i++) for (int j = 0; j < b[0].length; j++) for (int k = 0; k < ac; k++) o[i][j] += a[i][k] * b[k][j];
        return o;
    }
    static double[][] trn(double[][] a) {
        double[][] o = new double[a[0].length][a.length];
        for (int i = 0; i < a.length; i++) for (int j = 0; j < a[0].length; j++) o[j][i] = a[i][j];
        return o;
    }
    private static boolean square(double[][] a) { for (double[] r : a) if (r.length != a.length) return false; return a.length > 0; }
    static double det(double[][] a) {
        if (!square(a)) throw dim();
        int n = a.length;
        double[][] m = new double[n][];
        for (int i = 0; i < n; i++) m[i] = a[i].clone();
        double d = 1;
        for (int c = 0; c < n; c++) {
            int p = c;
            for (int r = c + 1; r < n; r++) if (Math.abs(m[r][c]) > Math.abs(m[p][c])) p = r;
            if (Math.abs(m[p][c]) < 1e-14) return 0;
            if (p != c) { double[] t = m[p]; m[p] = m[c]; m[c] = t; d = -d; }
            d *= m[c][c];
            for (int r = c + 1; r < n; r++) { double k = m[r][c] / m[c][c]; for (int j = c; j < n; j++) m[r][j] -= k * m[c][j]; }
        }
        return clean(d);
    }
    static double[][] inverse(double[][] a) {
        if (!square(a)) throw dim();
        int n = a.length;
        double[][] m = new double[n][2 * n];
        for (int i = 0; i < n; i++) { System.arraycopy(a[i], 0, m[i], 0, n); m[i][n + i] = 1; }
        for (int c = 0; c < n; c++) {
            int p = c;
            for (int r = c + 1; r < n; r++) if (Math.abs(m[r][c]) > Math.abs(m[p][c])) p = r;
            if (!(Math.abs(m[p][c]) > 1e-14)) throw math();
            double[] t = m[p]; m[p] = m[c]; m[c] = t;
            double k = m[c][c];
            for (int j = 0; j < 2 * n; j++) m[c][j] /= k;
            for (int r = 0; r < n; r++) if (r != c) { double f = m[r][c]; for (int j = 0; j < 2 * n; j++) m[r][j] -= f * m[c][j]; }
        }
        double[][] o = new double[n][n];
        for (int i = 0; i < n; i++) for (int j = 0; j < n; j++) o[i][j] = clean(m[i][n + j]);
        return o;
    }
    static double[][] matPow(double[][] a, int e) {
        if (e < 0) return matPow(inverse(a), -e);
        if (!square(a)) throw dim();
        double[][] r = new double[a.length][a.length];
        for (int i = 0; i < a.length; i++) r[i][i] = 1;
        for (int i = 0; i < e; i++) r = matMul(r, a);
        return r;
    }

    // MARK: showing answers

    static String sup(int n) {
        StringBuilder b = new StringBuilder();
        for (char c : String.valueOf(n).toCharArray()) b.append(c == '-' ? '⁻' : "⁰¹²³⁴⁵⁶⁷⁸⁹".charAt(c - '0'));
        return b.toString();
    }
    private static String zeros(String t) { if (t.contains(".")) t = t.replaceAll("0+$", "").replaceAll("\\.$", ""); return t; }
    /** 12, 0.5, 3.141592654, 1.5×10¹² — up to 10 significant figures (or Fix / Sci) */
    static String decimal(double v, Setup st) {
        if (Double.isNaN(v)) return "Math ERROR";
        if (v == 0) return "0";
        double a = Math.abs(v);
        if (st.fix != null && a < 1e10) return String.format(Locale.US, "%." + st.fix + "f", v);
        if (st.sci != null) return sci(v, st.sci);
        if (a >= (st.norm == 1 ? 1e-2 : 1e-9) && a < 1e10) {
            // ten significant figures, as %.10g
            BigDecimal d = new BigDecimal(v).round(new java.math.MathContext(10));
            return zeros(d.toPlainString());
        }
        return sci(v, 10);
    }
    static String sci(double v, int digits) {
        if (v == 0) return "0";
        int e = (int) Math.floor(Math.log10(Math.abs(v)));
        String f = "%." + Math.max(0, digits - 1) + "f";
        String m = String.format(Locale.US, f, v / Math.pow(10, e));
        if (Math.abs(Double.parseDouble(m)) >= 10) { e++; m = String.format(Locale.US, f, v / Math.pow(10, e)); }
        if (digits == 10) m = zeros(m);
        return m + "×10" + sup(e);
    }
    /** engineering: the power of ten a multiple of 3 (shift moves it by 3) */
    static String eng(double v, int shift, boolean symbols) {
        if (v == 0) return "0";
        int e = (int) Math.floor(Math.floor(Math.log10(Math.abs(v))) / 3) * 3 + shift * 3;
        String m = zeros(new BigDecimal(v / Math.pow(10, e)).round(new java.math.MathContext(9)).toPlainString());
        String p = e == 12 ? "T" : e == 9 ? "G" : e == 6 ? "M" : e == 3 ? "k" : e == -3 ? "m" : e == -6 ? "μ" : e == -9 ? "n" : e == -12 ? "p" : e == -15 ? "f" : null;
        if (symbols && p != null) return m + " " + p;
        return e == 0 ? m : m + "×10" + sup(e);
    }
    /** degrees, minutes, seconds */
    static String dms(double v) {
        double a = Math.abs(v), d = Math.floor(a);
        a = (a - d) * 60;
        double m = Math.floor(a), s = (a - m) * 60;
        String ss = String.format(Locale.US, "%.2f", s);
        if (ss.endsWith(".00")) ss = ss.substring(0, ss.length() - 3);
        return (v < 0 ? "−" : "") + (long) d + "°" + (long) m + "′" + ss + "″";
    }
    /** the exact form: a fraction, a root or a multiple of π, when the answer is one */
    static String exact(double v, boolean mixed) {
        if (!fine(v) || v == Math.rint(v)) return null;
        long[] pq = fraction(v, 9999);
        if (pq != null) return frac(pq[0], pq[1], mixed);
        // a√b / c
        long[] sq = fraction(v * v, 999);
        if (sq != null && sq[0] < 1_000_000) {
            long p = sq[0], q = sq[1], inner = p * q, outer = 1;
            for (long f = 2; f * f <= inner; f++) while (inner % (f * f) == 0) { inner /= f * f; outer *= f; }
            if (inner > 1) {
                long g = gcd(outer, q), o = outer / g, d = q / g;
                String top = (o == 1 ? "" : "" + o) + "√" + inner;
                return (v < 0 ? "−" : "") + (d == 1 ? top : top + "/" + d);
            }
        }
        // kπ / n
        long[] pi = fraction(v / Math.PI, 99);
        if (pi == null && Math.abs(v / Math.PI - Math.rint(v / Math.PI)) < 1e-10 && Math.rint(v / Math.PI) != 0) pi = new long[] {(long) Math.rint(v / Math.PI), 1};
        if (pi != null && Math.abs(pi[0]) < 1000) {
            long p = pi[0], q = pi[1];
            String k = Math.abs(p) == 1 ? "" : "" + Math.abs(p);
            return (p < 0 ? "−" : "") + (q == 1 ? k + "π" : k + "π/" + q);
        }
        return null;
    }
    static String frac(long p, long q, boolean mixed) {
        String sign = p < 0 ? "−" : "";
        long a = Math.abs(p);
        if (mixed && a > q) return sign + (a / q) + " " + (a % q) + "/" + q;
        return sign + a + "/" + q;
    }
    static long[] fraction(double v, int maxDen) {
        if (!(Math.abs(v) < 1e10)) return null;
        long h0 = 0, h1 = 1, k0 = 1, k1 = 0;
        double x = Math.abs(v);
        for (int i = 0; i < 30; i++) {
            double a = Math.floor(x);
            if (!(a < 1e10)) break;
            long h2 = (long) a * h1 + h0, k2 = (long) a * k1 + k0;
            if (k2 > maxDen) break;
            h0 = h1; h1 = h2; k0 = k1; k1 = k2;
            if (Math.abs((double) h1 / k1 - Math.abs(v)) < 1e-10 * Math.max(1, Math.abs(v))) return k1 == 1 ? null : new long[] {v < 0 ? -h1 : h1, k1};
            double f = x - a;
            if (f < 1e-14) break;
            x = 1 / f;
        }
        return null;
    }
    /** a whole answer the way the screen shows it */
    static String show(CVal val, Setup st, boolean exact) {
        if (val.s != null) {
            Cx c = val.s;
            if (c.isReal()) return number(c.re, st, exact);
            if (st.polar) return number(c.abs(), st, exact) + "∠" + number(c.arg() * (st.angle == 0 ? 180 / Math.PI : st.angle == 2 ? 200 / Math.PI : 1), st, exact);
            String re = Math.abs(c.re) < 1e-13 ? "" : number(c.re, st, exact);
            String im = Math.abs(Math.abs(c.im) - 1) < 1e-13 ? "" : number(Math.abs(c.im), st, exact);
            if (re.isEmpty()) return (c.im < 0 ? "−" : "") + im + "i";
            return re + (c.im < 0 ? " − " : " + ") + im + "i";
        }
        if (val.m != null) {
            List<String> rows = new ArrayList<>();
            for (double[] r : val.m) rows.add(list(r, st, exact));
            return String.join("\n", rows);
        }
        return list(val.v, st, exact);
    }
    private static String list(double[] v, Setup st, boolean exact) {
        List<String> l = new ArrayList<>();
        for (double d : v) l.add(number(d, st, exact));
        return "[" + String.join(", ", l) + "]";
    }
    static String number(double v, Setup st, boolean exact) {
        String s = null;
        if (exact && st.fix == null && st.sci == null) s = exact(v, st.mixed);
        if (s == null) s = decimal(v, st);
        if (v < 0 && s.startsWith("-")) s = "−" + s.substring(1);
        if (st.digitSep && !s.contains("×") && !s.contains("/")) {
            String[] parts = s.split("\\.", 2);
            String whole = parts[0];
            boolean neg = whole.startsWith("−");
            if (neg) whole = whole.substring(1);
            if (whole.length() > 3 && whole.matches("\\d+")) {
                StringBuilder o = new StringBuilder();
                for (int k = 0; k < whole.length(); k++) { if (k > 0 && (whole.length() - k) % 3 == 0) o.append(st.commaDecimal ? '.' : ','); o.append(whole.charAt(k)); }
                whole = o.toString();
            }
            s = (neg ? "−" : "") + whole + (parts.length > 1 ? (st.commaDecimal ? "," : ".") + parts[1] : "");
        }
        if (st.commaDecimal && !st.digitSep) s = s.replace('.', ',');
        return s;
    }
    static String latex(String s) {
        String t = s.replace(WJ, "");
        String[][] map = {{"×10", "\\times10^"}, {"×", "\\times "}, {"÷", "\\div "}, {"−", "-"}, {"π", "\\pi "}, {"√", "\\sqrt"}, {"∫", "\\int"}, {"Σ", "\\sum"}, {"²", "^{2}"}, {"³", "^{3}"}, {"⁻¹", "^{-1}"}, {"∠", "\\angle "}, {"°", "^\\circ"}, {"ᴇ", "\\times10^"}};
        for (String[] m : map) t = t.replace(m[0], m[1]);
        return t;
    }

    // MARK: Base-N (whole numbers, 32-bit)

    static final List<String> BASES = Arrays.asList("DEC", "HEX", "BIN", "OCT");
    static final int[] RADIX = {10, 16, 2, 8};
    static int baseRun(String text, int base, int ans) {
        BaseParser p = new BaseParser(text, RADIX[base], ans);
        int v = p.expr();
        while (p.i < text.length() && text.charAt(p.i) == ')') p.i++;
        if (p.i < text.length()) throw syntax();
        return v;
    }
    static String baseShow(int v, int base) {
        switch (base) {
            case 0: return String.valueOf(v);
            case 1: return Integer.toHexString(v).toUpperCase(Locale.US);
            case 2: { String b = Integer.toBinaryString(v); while (b.length() < 16) b = "0" + b; return b; }
            default: return Integer.toOctalString(v);
        }
    }
    private static final class BaseParser {
        final String s;
        final int radix, ans;
        int i, deep;
        BaseParser(String s, int radix, int ans) { this.s = s; this.radix = radix; this.ans = ans; }
        boolean eat(String t) { if (s.startsWith(t, i)) { i += t.length(); return true; } return false; }
        int expr() {
            if (++deep > 120) throw syntax();
            // or, xor, xnor lowest, then and, then + −, then × ÷
            int v = and();
            for (;;) {
                if (eat(" xnor ")) v = ~(v ^ and());
                else if (eat(" xor ")) v ^= and();
                else if (eat(" or ")) v |= and();
                else { deep--; return v; }
            }
        }
        int and() { int v = sum(); while (eat(" and ")) v &= sum(); return v; }
        int sum() { int v = prod(); for (;;) { if (eat("+")) v += prod(); else if (eat("−") || eat("-")) v -= prod(); else return v; } }
        int prod() {
            int v = unary();
            for (;;) {
                if (eat("×")) v *= unary();
                else if (eat("÷")) { int d = unary(); if (d == 0) throw math(); v /= d; }
                else return v;
            }
        }
        int unary() {
            if (++deep > 240) throw syntax();
            int v = one();
            deep--;
            return v;
        }
        int one() {
            if (eat("−") || eat("-") || eat("(−)")) return -unary();
            if (eat("Not(")) { int v = expr(); eat(")"); return ~v; }
            if (eat("Neg(")) { int v = expr(); eat(")"); return -v; }
            if (eat("(")) { int v = expr(); eat(")"); return v; }
            if (eat("Ans")) return ans;
            // a number in this base, or with its own mark (d h b o)
            int r = radix;
            if (i + 1 < s.length() && "dhbo".indexOf(s.charAt(i)) >= 0 && Character.digit(s.charAt(i + 1), 16) >= 0) { r = new int[] {10, 16, 2, 8}["dhbo".indexOf(s.charAt(i))]; i++; }
            int st = i;
            while (i < s.length() && s.charAt(i) < 128 && Character.digit(s.charAt(i), r) >= 0) i++;
            if (i == st) throw syntax();
            try {
                long u = Long.parseLong(s.substring(st, i), r);
                if (u > 0xffffffffL) throw syntax();
                return (int) u;
            } catch (NumberFormatException e) { throw syntax(); }
        }
    }

    // MARK: pharmacy (CalcPharmacy in EditorCalcPharmacy.swift: the same sums)

    static final String[] PHARM = {"Dose", "Drip", "Dilute", "CrCl", "BSA"};
    static final String[][] PHARM_IN = {{"Weight kg", "mg/kg", "Doses/day", "mg/mL"}, {"Volume mL", "Time h", "Drops/mL"}, {"C1", "V1", "C2", "V2"}, {"Age", "Weight kg", "SCr mg/dL"}, {"Height cm", "Weight kg"}};
    static final String[] PHARM_HINT = {"Type the weight and the mg/kg (doses a day and mg/mL if you want them)", "Type the volume and the time (drops per mL for drops a minute: 20 for most sets, 60 for micro-drip)", "Fill three of C1, V1, C2, V2 and leave the one you want empty", "Type age, weight and serum creatinine (mg/dL)", "Type height and weight"};
    static final class Line { final String name, unit; final double value; Line(String n, double v, String u) { name = n; value = v; unit = u; } }
    /** the answer's lines, or null while something needed is missing */
    static List<Line> pharmacy(int k, Double[] v, boolean female) {
        List<Line> o = new ArrayList<>();
        switch (k) {
            case 0: {
                if (v[0] == null || v[1] == null) return null;
                double dose = v[0] * v[1];
                o.add(new Line("Dose", dose, "mg"));
                if (v[2] != null && v[2] > 0) o.add(new Line("Per day", dose * v[2], "mg"));
                if (v[3] != null && v[3] > 0) o.add(new Line("Volume", dose / v[3], "mL"));
                return o;
            }
            case 1:
                if (v[0] == null || v[1] == null || v[1] <= 0) return null;
                o.add(new Line("Rate", v[0] / v[1], "mL/h"));
                if (v[2] != null && v[2] > 0) o.add(new Line("Drops", v[0] * v[2] / (v[1] * 60), "gtt/min"));
                return o;
            case 2: {
                int e = -1, n = 0;
                for (int i = 0; i < 4; i++) if (v[i] == null) { e = i; n++; }
                if (n != 1) return null;
                double c1 = v[0] == null ? 0 : v[0], v1 = v[1] == null ? 0 : v[1], c2 = v[2] == null ? 0 : v[2], v2 = v[3] == null ? 0 : v[3];
                double by = e == 0 ? v1 : e == 1 ? c1 : e == 2 ? v2 : c2;
                if (by == 0) return null;
                double x = e < 2 ? c2 * v2 / by : c1 * v1 / by;
                o.add(new Line(PHARM_IN[2][e], x, ""));
                if (e == 3) o.add(new Line("Add diluent", x - v1, ""));
                return o;
            }
            case 3: if (v[0] == null || v[1] == null || v[2] == null || v[2] <= 0) return null; o.add(new Line("CrCl", (140 - v[0]) * v[1] / (72 * v[2]) * (female ? 0.85 : 1), "mL/min")); return o;
            default:
                if (v[0] == null || v[1] == null || v[0] <= 0 || v[1] <= 0) return null;
                o.add(new Line("BSA", Math.sqrt(v[0] * v[1] / 3600), "m²"));
                o.add(new Line("BMI", v[1] / (v[0] / 100 * (v[0] / 100)), "kg/m²"));
                return o;
        }
    }
    /** the letters a sum uses, in keyboard order */
    static List<String> usedVars(String t) {
        for (String f : FUNCS) t = t.replace(f, " ");
        for (String n : NAMES) t = t.replace(n, " ");
        LinkedHashSet<String> l = new LinkedHashSet<>();
        for (String v : VARS) if (t.contains(v)) l.add(v);
        return new ArrayList<>(l);
    }
}
