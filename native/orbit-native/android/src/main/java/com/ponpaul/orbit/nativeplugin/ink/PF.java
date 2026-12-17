package com.ponpaul.orbit.nativeplugin.ink;

import java.util.ArrayList;
import java.util.Collections;
import java.util.List;

/** Port of perfect-freehand 1.2.3 (getStrokePoints + getStrokeOutlinePoints), line-for-line with the iPad's
 *  PerfectFreehand.swift and the web's freehand.ts, so strokes look identical on every device (golden tests). */
public final class PF {
    private PF() {}
    static final double RATE = 0.275, FIXED_PI = Math.PI + 0.0001, START_CAP = 13, END_CAP = 29, CORNER_CAP = 13,
            END_NOISE = 3, MIN_STREAMLINE_T = 0.15, STREAMLINE_T_RANGE = 0.85, MIN_RADIUS = 0.01,
            DEFAULT_FIRST_PRESSURE = 0.25, DEFAULT_PRESSURE = 0.5;

    public static final class V {
        public double x, y;
        public V(double x, double y) { this.x = x; this.y = y; }
        @Override public boolean equals(Object o) { return o instanceof V && ((V) o).x == x && ((V) o).y == y; }
        @Override public int hashCode() { return Double.hashCode(x) * 31 + Double.hashCode(y); }
    }
    static V add(V a, V b) { return new V(a.x + b.x, a.y + b.y); }
    static V sub(V a, V b) { return new V(a.x - b.x, a.y - b.y); }
    static V mul(V a, double n) { return new V(a.x * n, a.y * n); }
    static V neg(V a) { return new V(-a.x, -a.y); }
    static V per(V a) { return new V(a.y, -a.x); }
    static double dpr(V a, V b) { return a.x * b.x + a.y * b.y; }
    static double vlen(V a) { return Math.hypot(a.x, a.y); }
    static V uni(V a) { double l = vlen(a); return new V(a.x / l, a.y / l); }
    static double dist(V a, V b) { return Math.hypot(a.y - b.y, a.x - b.x); }
    static double dist2(V a, V b) { double dx = a.x - b.x, dy = a.y - b.y; return dx * dx + dy * dy; }
    static V lrp(V a, V b, double t) { return add(a, mul(sub(b, a), t)); }
    static V prj(V a, V b, double c) { return add(a, mul(b, c)); }
    static V rotAround(V a, V c, double r) {
        double s = Math.sin(r), co = Math.cos(r), px = a.x - c.x, py = a.y - c.y;
        return new V(px * co - py * s + c.x, px * s + py * co + c.y);
    }

    static final class SP { V point; double pressure; V vector; double distance, running;
        SP(V p, double pr, V v, double d, double r) { point = p; pressure = pr; vector = v; distance = d; running = r; } }
    /** input point: x, y and a pressure (NaN = none) */
    static final class In { double x, y, p; In(double x, double y, double p) { this.x = x; this.y = y; this.p = p; } }

    static double valid(double p, double def) { return !Double.isNaN(p) && p >= 0 ? p : def; }

    static List<SP> strokePoints(List<In> input, double streamline, double size, boolean complete) {
        List<SP> out = new ArrayList<>();
        if (input.isEmpty()) return out;
        double t = MIN_STREAMLINE_T + (1 - streamline) * STREAMLINE_T_RANGE;
        List<In> pts = new ArrayList<>(input);
        if (pts.size() == 2) {
            In last = pts.get(1);
            In first = pts.get(0);
            pts.clear();
            pts.add(first);
            for (int i = 1; i < 5; i++) {
                V q = lrp(new V(first.x, first.y), new V(last.x, last.y), i / 4.0);
                pts.add(new In(q.x, q.y, Double.NaN));
            }
        }
        if (pts.size() == 1) pts.add(new In(pts.get(0).x + 1, pts.get(0).y + 1, pts.get(0).p));
        out.add(new SP(new V(pts.get(0).x, pts.get(0).y), valid(pts.get(0).p, DEFAULT_FIRST_PRESSURE), new V(1, 1), 0, 0));
        boolean reached = false;
        double running = 0;
        SP prev = out.get(0);
        int maxI = pts.size() - 1;
        for (int i = 1; i < pts.size(); i++) {
            In q = pts.get(i);
            V point = (complete && i == maxI) ? new V(q.x, q.y) : lrp(prev.point, new V(q.x, q.y), t);
            if (point.equals(prev.point)) continue;
            double d = dist(point, prev.point);
            running += d;
            if (i < maxI && !reached) {
                if (running < size) continue;
                reached = true;
            }
            prev = new SP(point, valid(q.p, DEFAULT_PRESSURE), uni(sub(prev.point, point)), d, running);
            out.add(prev);
        }
        out.get(0).vector = out.size() > 1 ? out.get(1).vector : new V(0, 0);
        return out;
    }

    static double simulatePressure(double prev, double distance, double size) {
        double sp = Math.min(1, distance / size), rp = Math.min(1, 1 - sp);
        return Math.min(1, prev + (rp - prev) * (sp * RATE));
    }
    static double radius(double size, double thinning, double pressure) { return size * (0.5 - thinning * (0.5 - pressure)); }

    static final class Options { double size, thinning, smoothing, taperStart, taperEnd; boolean simulate, last; }

    static double startEase(double t) { return t * (2 - t); }
    static double endEase(double t) { double u = t - 1; return u * u * u + 1; }

    static List<V> outline(List<SP> points, Options o) {
        double size = o.size;
        List<V> res = new ArrayList<>();
        if (points.isEmpty() || size <= 0) return res;
        int n = points.size();
        double totalLength = points.get(n - 1).running;
        double taperStart = o.taperStart, taperEnd = o.taperEnd;
        double minDistance = Math.pow(size * o.smoothing, 2);
        List<V> leftPts = new ArrayList<>(), rightPts = new ArrayList<>();
        double prevPressure = points.get(0).pressure;
        for (int i = 0; i < Math.min(10, n); i++) {
            double pr = points.get(i).pressure;
            if (o.simulate) pr = simulatePressure(prevPressure, points.get(i).distance, size);
            prevPressure = (prevPressure + pr) / 2;
        }
        double[] pres = new double[n];
        double pp = prevPressure;
        for (int i = 0; i < n; i++) {
            double pr = o.simulate ? simulatePressure(pp, points.get(i).distance, size) : points.get(i).pressure;
            pres[i] = pr;
            pp = pr;
        }
        evenEnds(pres);
        double r = radius(size, o.thinning, pres[n - 1]);
        Double firstRadius = null;
        V prevVector = points.get(0).vector;
        V prevLeft = points.get(0).point, prevRight = prevLeft, tempLeft = prevLeft, tempRight = prevRight;
        boolean prevSharp = false;
        for (int i = 0; i < n; i++) {
            double pressure = pres[i];
            SP sp = points.get(i);
            V point = sp.point, vector = sp.vector;
            double running = sp.running;
            boolean isLast = i == n - 1;
            if (!isLast && totalLength - running < END_NOISE) continue;
            r = o.thinning != 0 ? radius(size, o.thinning, pressure) : size / 2;
            if (firstRadius == null) firstRadius = r;
            double ts = running < taperStart ? startEase(running / taperStart) : 1;
            double te = totalLength - running < taperEnd ? endEase((totalLength - running) / taperEnd) : 1;
            r = Math.max(MIN_RADIUS, r * Math.min(ts, te));
            V nextVector = (!isLast ? points.get(i + 1) : sp).vector;
            double nextDpr = !isLast ? dpr(vector, nextVector) : 1.0;
            double prevDpr = dpr(vector, prevVector);
            boolean isSharp = prevDpr < 0 && !prevSharp, isNextSharp = nextDpr < 0;
            if (isSharp || isNextSharp) {
                V off = mul(per(prevVector), r);
                double step = 1 / CORNER_CAP;
                for (double t = 0; t <= 1; t += step) {
                    tempLeft = rotAround(sub(point, off), point, FIXED_PI * t);
                    leftPts.add(tempLeft);
                    tempRight = rotAround(add(point, off), point, FIXED_PI * -t);
                    rightPts.add(tempRight);
                }
                prevLeft = tempLeft;
                prevRight = tempRight;
                if (isNextSharp) prevSharp = true;
                continue;
            }
            prevSharp = false;
            if (isLast) {
                V off = mul(per(vector), r);
                leftPts.add(sub(point, off));
                rightPts.add(add(point, off));
                continue;
            }
            V off = mul(per(lrp(nextVector, vector, nextDpr)), r);
            tempLeft = sub(point, off);
            boolean nearEnd = i <= 3 || i >= n - 4;
            if (nearEnd || dist2(prevLeft, tempLeft) > minDistance) { leftPts.add(tempLeft); prevLeft = tempLeft; }
            tempRight = add(point, off);
            if (nearEnd || dist2(prevRight, tempRight) > minDistance) { rightPts.add(tempRight); prevRight = tempRight; }
            prevVector = vector;
        }
        V firstPoint = points.get(0).point;
        V lastPoint = n > 1 ? points.get(n - 1).point : add(points.get(0).point, new V(1, 1));
        List<V> startCap = new ArrayList<>(), endCap = new ArrayList<>();
        if (n == 1) {
            if (!(taperStart != 0 || taperEnd != 0) || o.last) {
                double fr = firstRadius != null && firstRadius != 0 ? firstRadius : r;
                return dot(firstPoint, fr);
            }
        } else {
            if (taperStart == 0 && !rightPts.isEmpty()) {
                double step = 1 / START_CAP;
                for (double t = step; t <= 1; t += step) startCap.add(rotAround(rightPts.get(0), firstPoint, FIXED_PI * t));
            }
            V direction = per(neg(points.get(n - 1).vector));
            if (taperEnd != 0) endCap.add(lastPoint);
            else {
                V start = prj(lastPoint, direction, r);
                double step = 1 / END_CAP;
                for (double t = step; t < 1; t += step) endCap.add(rotAround(start, lastPoint, FIXED_PI * 3 * t));
            }
        }
        res.addAll(leftPts);
        res.addAll(endCap);
        Collections.reverse(rightPts);
        res.addAll(rightPts);
        res.addAll(startCap);
        return res;
    }

    /** the first and last few pressures take the value of the line just inside them (no knob, no end blob) */
    static void evenEnds(double[] p) {
        int n = p.length;
        int k = Math.min(4, (n - 1) / 3);
        if (k < 1) return;
        double a = 0, b = 0;
        int hiA = Math.min(n, 2 * k);
        for (int i = k; i < hiA; i++) a += p[i];
        a /= (hiA - k);
        int loB = Math.max(0, n - 2 * k);
        for (int i = loB; i < n - k; i++) b += p[i];
        b /= (n - k - loB);
        for (int i = 0; i < k; i++) { p[i] = a; p[n - 1 - i] = b; }
    }

    static List<V> dot(V center, double r) {
        V offset = add(center, new V(1, 1));
        V start = prj(center, uni(per(sub(center, offset))), -r);
        List<V> out = new ArrayList<>();
        double step = 1 / START_CAP;
        for (double t = step; t <= 1; t += step) out.add(rotAround(start, center, FIXED_PI * 2 * t));
        return out;
    }
}
