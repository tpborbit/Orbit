package com.ponpaul.orbit.nativeplugin.ink;

import java.util.ArrayList;
import java.util.Collections;
import java.util.List;

/** Port of the iPad's Ink.swift (= the web's ink.ts + geometry.ts smoothing). Points are flat
 *  [x, y, pressure, x, y, pressure, …] like the saved strokes. Pure Java: tested against the golden outlines. */
public final class Ink {
    private Ink() {}

    public static final class Preset {
        public final double thinning, smoothing, streamline, opacity, taperStart, taperEnd;
        Preset(double th, double sm, double st, double op, double ts, double te) { thinning = th; smoothing = sm; streamline = st; opacity = op; taperStart = ts; taperEnd = te; }
    }

    public static Preset preset(String tool) {
        switch (tool == null ? "pen" : tool) {
            case "fountain": return new Preset(0.72, 0.62, 0.28, 1, 0, 10);
            case "ballpoint": return new Preset(0.08, 0.45, 0.2, 1, 0, 0);
            case "brush": return new Preset(0.9, 0.7, 0.35, 0.96, 30, 55);
            case "pencil": return new Preset(0.3, 0.5, 0.2, 1, 0, 0);
            case "highlighter": return new Preset(0, 0.6, 0.6, 0.35, 0, 0);
            default: return new Preset(0.55, 0.55, 0.25, 1, 0, 0);
        }
    }

    static final double NIB = 40 * Math.PI / 180, K = 16;

    public static double step(double size) { return Math.min(2.5, Math.max(0.6, size * 0.3)); }

    public static double[] smoothAlong(double[] values, double[] points, double sigma) {
        int n = values.length;
        if (n < 3 || sigma <= 0) return values.clone();
        double[] s = new double[n];
        for (int i = 1; i < n; i++) s[i] = s[i - 1] + Math.hypot(points[i * 3] - points[i * 3 - 3], points[i * 3 + 1] - points[i * 3 - 2]);
        double[] out = new double[n];
        double reach = sigma * 2.5;
        int lo = 0, hi = 0;
        for (int i = 0; i < n; i++) {
            while (s[i] - s[lo] > reach) lo++;
            while (hi + 1 < n && s[hi + 1] - s[i] <= reach) hi++;
            double sum = 0, wsum = 0;
            for (int j = lo; j <= hi; j++) {
                double d = (s[j] - s[i]) / sigma, w = Math.exp(-0.5 * d * d);
                sum += values[j] * w;
                wsum += w;
            }
            out[i] = wsum != 0 ? sum / wsum : values[i];
        }
        return out;
    }

    static double[] nibFactor(double[] points, double span) {
        int n = points.length / 3;
        double[] s = new double[n];
        for (int i = 1; i < n; i++) s[i] = s[i - 1] + Math.hypot(points[i * 3] - points[i * 3 - 3], points[i * 3 + 1] - points[i * 3 - 2]);
        double[] out = new double[n];
        int a = 0, b = 0;
        for (int i = 0; i < n; i++) {
            while (a < i && s[i] - s[a + 1] >= span / 2) a++;
            while (b < n - 1 && s[b] - s[i] < span / 2) b++;
            double dx = points[b * 3] - points[a * 3], dy = points[b * 3 + 1] - points[a * 3 + 1];
            out[i] = dx != 0 || dy != 0 ? Math.abs(Math.sin(Math.atan2(dy, dx) - NIB)) : 0.6;
        }
        return out;
    }

    /** returns the shaped [x,y,p] triples; simulate written to sim[0] */
    static double[][] shapeInput(double[] points, String tool, boolean pressure, double rawSize, boolean[] sim) {
        int n = points.length / 3;
        double[][] input = new double[n][];
        double size = Math.max(0.5, rawSize != 0 ? rawSize : 2);
        switch (tool) {
            case "fountain":
            case "pen": {
                double[] width = new double[n];
                for (int i = 0; i < n; i++) width[i] = pressure ? points[i * 3 + 2] : 0.6;
                if (tool.equals("fountain")) {
                    double[] dir = nibFactor(points, Math.max(1.5, size * 2));
                    for (int i = 0; i < n; i++) width[i] = Math.min(1, Math.max(0.05, width[i] * (0.5 + 0.8 * dir[i])));
                }
                width = smoothAlong(width, points, Math.max(0.6, size * 0.9));
                for (int i = 0; i < n; i++) input[i] = new double[]{points[i * 3], points[i * 3 + 1], width[i]};
                sim[0] = tool.equals("pen") && !pressure;
                return input;
            }
            case "ballpoint":
                for (int i = 0; i < n; i++) input[i] = new double[]{points[i * 3], points[i * 3 + 1], pressure ? 0.45 + 0.12 * points[i * 3 + 2] : 0.5};
                sim[0] = false;
                return input;
            case "brush": {
                double[] w = new double[n];
                for (int i = 0; i < n; i++) w[i] = pressure ? Math.pow(points[i * 3 + 2], 0.8) : 0.5;
                w = smoothAlong(w, points, Math.max(0.6, size * 0.6));
                for (int i = 0; i < n; i++) input[i] = new double[]{points[i * 3], points[i * 3 + 1], w[i]};
                sim[0] = !pressure;
                return input;
            }
            default:
                for (int i = 0; i < n; i++) input[i] = new double[]{points[i * 3], points[i * 3 + 1], points[i * 3 + 2]};
                sim[0] = !pressure && !tool.equals("highlighter");
                return input;
        }
    }

    /** outline polygon of a stroke (same as the web's strokeOutline), as flat x,y pairs */
    public static List<PF.V> outline(double[] points, String tool, double size, boolean pressure, boolean complete) {
        if (tool == null) tool = "pen";
        if (tool.equals("highlighter")) return highlighterOutline(points, size);
        Preset p = preset(tool);
        boolean[] sim = {false};
        double[][] input = shapeInput(points, tool, pressure, size, sim);
        List<PF.In> scaled = new ArrayList<>(input.length);
        for (double[] q : input) scaled.add(new PF.In(q[0] * K, q[1] * K, q[2]));
        List<PF.SP> sp = PF.strokePoints(scaled, p.streamline, 1e-6, complete);
        if (sp.isEmpty()) return new ArrayList<>();
        PF.Options o = new PF.Options();
        o.size = size * K; o.thinning = p.thinning; o.smoothing = p.smoothing; o.simulate = sim[0];
        o.taperStart = p.taperStart * K; o.taperEnd = p.taperEnd * K; o.last = complete;
        List<PF.V> out = PF.outline(sp, o);
        for (PF.V v : out) { v.x /= K; v.y /= K; }
        return out;
    }

    public static List<PF.V> highlighterOutline(double[] points, double size) {
        List<double[]> xy = new ArrayList<>();
        for (int i = 0; i + 1 < points.length; i += 3) {
            if (!xy.isEmpty()) {
                double[] l = xy.get(xy.size() - 1);
                if (Math.hypot(points[i] - l[0], points[i + 1] - l[1]) < 0.3) continue;
            }
            xy.add(new double[]{points[i], points[i + 1]});
        }
        double h = Math.max(0.5, size) / 2;
        List<PF.V> res = new ArrayList<>();
        if (xy.size() < 2) {
            double x = xy.isEmpty() ? (points.length > 0 ? points[0] : 0) : xy.get(0)[0];
            double y = xy.isEmpty() ? (points.length > 1 ? points[1] : 0) : xy.get(0)[1];
            for (int k = 0; k < 16; k++) { double a = k / 16.0 * 2 * Math.PI; res.add(new PF.V(x + Math.cos(a) * h, y + Math.sin(a) * h)); }
            return res;
        }
        List<double[]> c = xy;
        for (int pass = 0; pass < 2; pass++) {
            List<double[]> prev = c, next = new ArrayList<>(prev);
            for (int k = 1; k < prev.size() - 1; k++)
                next.set(k, new double[]{(prev.get(k - 1)[0] + 2 * prev.get(k)[0] + prev.get(k + 1)[0]) / 4, (prev.get(k - 1)[1] + 2 * prev.get(k)[1] + prev.get(k + 1)[1]) / 4});
            c = next;
        }
        int n = c.size();
        List<PF.V> left = new ArrayList<>(), right = new ArrayList<>();
        for (int k = 0; k < n; k++) {
            double[] a = c.get(Math.max(0, k - 1)), b = c.get(Math.min(n - 1, k + 1));
            double l = Math.hypot(b[0] - a[0], b[1] - a[1]);
            if (l == 0) l = 1;
            double dx = (b[0] - a[0]) / l, dy = (b[1] - a[1]) / l;
            left.add(new PF.V(c.get(k)[0] - dy * h, c.get(k)[1] + dx * h));
            right.add(new PF.V(c.get(k)[0] + dy * h, c.get(k)[1] - dx * h));
        }
        double aEnd = Math.atan2(left.get(n - 1).y - c.get(n - 1)[1], left.get(n - 1).x - c.get(n - 1)[0]);
        double aStart = Math.atan2(left.get(0).y - c.get(0)[1], left.get(0).x - c.get(0)[0]) + Math.PI;
        res.addAll(left);
        cap(res, c.get(n - 1)[0], c.get(n - 1)[1], aEnd, h);
        Collections.reverse(right);
        res.addAll(right);
        cap(res, c.get(0)[0], c.get(0)[1], aStart, h);
        return res;
    }

    static void cap(List<PF.V> out, double cx, double cy, double from, double h) {
        int steps = 8;
        for (int k = 0; k < steps - 1; k++) {
            double a = from - Math.PI * (k + 1) / steps;
            out.add(new PF.V(cx + Math.cos(a) * h, cy + Math.sin(a) * h));
        }
    }

    // MARK: smoothing while writing

    public static double[] resample(double[] points, double step) {
        if (points.length < 6) return points;
        DoubleList out = new DoubleList(points.length * 2);
        out.add(points[0], points[1], points[2]);
        for (int i = 3; i < points.length; i += 3) {
            double x0 = out.get(out.size() - 3), y0 = out.get(out.size() - 2), p0 = out.get(out.size() - 1);
            double x1 = points[i], y1 = points[i + 1], p1 = points[i + 2];
            double d = Math.hypot(x1 - x0, y1 - y0);
            if (d > step) {
                int n = (int) Math.ceil(d / step);
                for (int k = 1; k < n; k++) { double t = (double) k / n; out.add(x0 + (x1 - x0) * t, y0 + (y1 - y0) * t, p0 + (p1 - p0) * t); }
            }
            out.add(x1, y1, p1);
        }
        return out.toArray();
    }

    static void denoise(List<double[]> P, double sigma) {
        int n = P.size();
        if (n < 3 || !(sigma > 0)) return;
        double[] S = new double[n];
        for (int i = 1; i < n; i++) S[i] = S[i - 1] + Math.hypot(P.get(i)[0] - P.get(i - 1)[0], P.get(i)[1] - P.get(i - 1)[1]);
        double total = S[n - 1];
        List<double[]> src = new ArrayList<>();
        for (double[] q : P) src.add(q.clone());
        for (int i = 1; i < n - 1; i++) {
            double r = Math.min(2.5 * sigma, Math.min(S[i], total - S[i]));
            if (r <= 0) continue;
            double wx = 0, wy = 0, wp = 0, w = 0;
            for (int j = i; j >= 0 && S[i] - S[j] <= r; j--) {
                double k = Math.exp(-0.5 * Math.pow((S[i] - S[j]) / sigma, 2));
                wx += k * src.get(j)[0]; wy += k * src.get(j)[1]; wp += k * src.get(j)[2]; w += k;
            }
            for (int j = i + 1; j < n && S[j] - S[i] <= r; j++) {
                double k = Math.exp(-0.5 * Math.pow((S[j] - S[i]) / sigma, 2));
                wx += k * src.get(j)[0]; wy += k * src.get(j)[1]; wp += k * src.get(j)[2]; w += k;
            }
            P.get(i)[0] = wx / w; P.get(i)[1] = wy / w; P.get(i)[2] = wp / w;
        }
    }

    static double tj(double[] a, double[] b) { return Math.sqrt(Math.max(1e-6, Math.hypot(b[0] - a[0], b[1] - a[1]))); }

    /** de-jitter, calm tremor, then a centripetal Catmull–Rom spline (the web's smoothInk) */
    public static double[] smooth(double[] points, double step, double minDist) {
        int n0 = points.length / 3;
        if (n0 < 2) return points;
        List<double[]> P = new ArrayList<>();
        P.add(new double[]{points[0], points[1], points[2]});
        for (int i = 1; i < n0; i++) {
            double[] q = {points[i * 3], points[i * 3 + 1], points[i * 3 + 2]};
            double[] l = P.get(P.size() - 1);
            if (Math.hypot(q[0] - l[0], q[1] - l[1]) >= minDist || i == n0 - 1) P.add(q); else l[2] = Math.max(l[2], q[2]);
        }
        if (P.size() < 3) {
            DoubleList f = new DoubleList(P.size() * 3);
            for (double[] q : P) f.add(q[0], q[1], q[2]);
            return resample(f.toArray(), step);
        }
        denoise(P, minDist * 2);
        DoubleList out = new DoubleList(points.length * 2);
        out.add(P.get(0)[0], P.get(0)[1], P.get(0)[2]);
        for (int i = 0; i < P.size() - 1; i++) {
            double[] p1 = P.get(i), p2 = P.get(i + 1);
            double[] p0 = i > 0 ? P.get(i - 1) : new double[]{2 * p1[0] - p2[0], 2 * p1[1] - p2[1], p1[2]};
            double[] p3 = i + 2 < P.size() ? P.get(i + 2) : new double[]{2 * p2[0] - p1[0], 2 * p2[1] - p1[1], p2[2]};
            double d = Math.hypot(p2[0] - p1[0], p2[1] - p1[1]);
            int segs = Math.max(1, (int) Math.ceil(d / step));
            double t1 = tj(p0, p1), t2 = t1 + tj(p1, p2), t3 = t2 + tj(p2, p3);
            for (int k = 1; k <= segs; k++) {
                double t = t1 + (t2 - t1) * k / segs;
                double[] pt = new double[2];
                for (int c = 0; c < 2; c++) {
                    double A1 = (t1 - t) / t1 * p0[c] + t / t1 * p1[c];
                    double A2 = (t2 - t) / (t2 - t1) * p1[c] + (t - t1) / (t2 - t1) * p2[c];
                    double A3 = (t3 - t) / (t3 - t2) * p2[c] + (t - t2) / (t3 - t2) * p3[c];
                    double B1 = (t2 - t) / t2 * A1 + t / t2 * A2;
                    double B2 = (t3 - t) / (t3 - t1) * A2 + (t - t1) / (t3 - t1) * A3;
                    pt[c] = (t2 - t) / (t2 - t1) * B1 + (t - t1) / (t2 - t1) * B2;
                }
                double pr = p1[2] + (p2[2] - p1[2]) * k / segs;
                out.add(Double.isFinite(pt[0]) ? pt[0] : p2[0], Double.isFinite(pt[1]) ? pt[1] : p2[1], pr);
            }
        }
        return out.toArray();
    }

    public static double[] steadyLiftOff(double[] points) { return steadyLiftOff(points, 8); }
    public static double[] steadyLiftOff(double[] points, int tail) {
        int n = points.length / 3;
        if (n < 4) return points;
        double[] out = points.clone();
        int refEnd = Math.max(1, n - tail), refStart = Math.max(0, refEnd - 6);
        double ref = 0;
        for (int i = refStart; i < refEnd; i++) ref = Math.max(ref, out[i * 3 + 2]);
        if (ref == 0) return out;
        double floor = ref * 0.7;
        for (int i = refEnd; i < n; i++) if (out[i * 3 + 2] < floor) out[i * 3 + 2] = floor;
        return out;
    }

    /** highlighter: a roughly straight swipe becomes a straight line (level within 5°), else null */
    public static double[] straighten(double[] points, double scale) {
        int n = points.length / 3;
        if (n < 2) return null;
        double x0 = points[0], y0 = points[1], x1 = points[(n - 1) * 3], y1 = points[(n - 1) * 3 + 1];
        double L = Math.hypot(x1 - x0, y1 - y0);
        if (L * scale < 14) return null;
        double path = 0, dev = 0, pSum = 0, ySum = 0;
        for (int i = 0; i < n; i++) {
            double x = points[i * 3], y = points[i * 3 + 1];
            pSum += points[i * 3 + 2];
            ySum += y;
            if (i > 0) path += Math.hypot(x - points[(i - 1) * 3], y - points[(i - 1) * 3 + 1]);
            dev = Math.max(dev, Math.abs((x1 - x0) * (y0 - y) - (x0 - x) * (y1 - y0)) / L);
        }
        if (path > L * 1.2) return null;
        if (dev * scale > Math.max(7, 0.1 * L * scale)) return null;
        double p = pSum / n, ay = y0, by = y1;
        double angle = Math.abs(Math.atan2(y1 - y0, x1 - x0));
        if (angle < 5 * Math.PI / 180 || angle > Math.PI - 5 * Math.PI / 180) { ay = ySum / n; by = ay; }
        int steps = Math.max(2, (int) Math.ceil(L / 2));
        DoubleList out = new DoubleList((steps + 1) * 3);
        for (int i = 0; i <= steps; i++) out.add(x0 + (x1 - x0) * i / steps, ay + (by - ay) * i / steps, p);
        return out.toArray();
    }

    /** bounding box (padded by the pen size) and points relative to it: {x, y, w, h} + rel points */
    public static double[] geometry(double[] abs, double size, double[][] relOut) {
        double x1 = Double.POSITIVE_INFINITY, y1 = Double.POSITIVE_INFINITY, x2 = Double.NEGATIVE_INFINITY, y2 = Double.NEGATIVE_INFINITY;
        for (int i = 0; i < abs.length; i += 3) { x1 = Math.min(x1, abs[i]); y1 = Math.min(y1, abs[i + 1]); x2 = Math.max(x2, abs[i]); y2 = Math.max(y2, abs[i + 1]); }
        double bx = x1 - size, by = y1 - size;
        double[] rel = new double[abs.length];
        for (int i = 0; i < abs.length; i += 3) { rel[i] = abs[i] - bx; rel[i + 1] = abs[i + 1] - by; rel[i + 2] = abs[i + 2]; }
        relOut[0] = rel;
        return new double[]{bx, by, x2 - x1 + size * 2, y2 - y1 + size * 2};
    }

    /** a growable double array */
    public static final class DoubleList {
        double[] a; int n;
        public DoubleList(int cap) { a = new double[Math.max(4, cap)]; }
        public void add(double x, double y, double p) { ensure(3); a[n++] = x; a[n++] = y; a[n++] = p; }
        public void add(double v) { ensure(1); a[n++] = v; }
        void ensure(int k) { if (n + k > a.length) a = java.util.Arrays.copyOf(a, Math.max(a.length * 2, n + k)); }
        public double get(int i) { return a[i]; }
        public int size() { return n; }
        public double[] toArray() { return java.util.Arrays.copyOf(a, n); }
        public void clear() { n = 0; }
    }
}
