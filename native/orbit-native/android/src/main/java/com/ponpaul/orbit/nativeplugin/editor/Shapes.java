package com.ponpaul.orbit.nativeplugin.editor;

import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.DashPathEffect;
import android.graphics.Matrix;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.Point;
import android.graphics.RectF;
import android.graphics.Region;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import org.json.JSONArray;
import org.json.JSONObject;

/** shapes, tapes, underlines and connectors: drawing them (as the web and the iPad do), making them, finding them */
final class Shapes {
    private Shapes() {}

    // MARK: inverted notebooks (Invert.swift / context.ts invertColor)

    private static final Map<String, String> INV = new HashMap<>();
    /** the notebook's paper is dark: black shows as light */
    static boolean darkPaper;
    /** the colour to draw a colour with, on this page */
    static String tone(String c, boolean inverted) { return inverted ? invert(c) : darkPaper && (c.equalsIgnoreCase("#1d1d1f") || c.equalsIgnoreCase("#000000")) ? "#f2f2f2" : c; }
    static String invert(String c) {
        String hit = INV.get(c);
        if (hit != null) return hit;
        int col = NotebookView.parseColor(c, 1);
        double[] s = {Color.red(col), Color.green(col), Color.blue(col)}, v = {255 - s[0], 255 - s[1], 255 - s[2]};
        boolean wasDark = lum(s) < 0.5;
        if (!ok(v, wasDark)) {
            double lo = 0, hi = 1;
            for (int i = 0; i < 16; i++) { double mid = (lo + hi) / 2; if (ok(toward(v, wasDark ? 255 : 0, mid), wasDark)) hi = mid; else lo = mid; }
            v = toward(v, wasDark ? 255 : 0, hi);
        }
        String out = String.format("#%02x%02x%02x", Math.round(v[0]), Math.round(v[1]), Math.round(v[2]));
        if (Color.alpha(col) < 255) out += String.format("%02x", Color.alpha(col));
        INV.put(c, out);
        return out;
    }
    private static double lum(double[] x) { return (0.299 * x[0] + 0.587 * x[1] + 0.114 * x[2]) / 255; }
    private static double[] toward(double[] x, double to, double t) { return new double[] {x[0] + (to - x[0]) * t, x[1] + (to - x[1]) * t, x[2] + (to - x[2]) * t}; }
    private static boolean ok(double[] x, boolean wasDark) { return wasDark ? lum(x) >= 0.62 : lum(x) <= 0.38; }

    // MARK: drawing

    static double[] points(JSONObject d) {
        JSONArray a = d.optJSONArray("points");
        if (a == null) return null;
        double[] p = new double[a.length()];
        for (int i = 0; i < p.length; i++) p[i] = a.optDouble(i, 0);
        return p;
    }

    private static Path lines(double[] p, boolean close) {
        Path q = new Path();
        for (int i = 0; i + 1 < p.length; i += 2) if (i == 0) q.moveTo((float) p[0], (float) p[1]); else q.lineTo((float) p[i], (float) p[i + 1]);
        if (close) q.close();
        return q;
    }

    /** one shape, at its place on the page */
    static void draw(Canvas c, EdObj o, boolean invert) {
        JSONObject d = o.data();
        c.save();
        c.translate((float) o.x, (float) o.y);
        if (o.rot != 0) c.rotate((float) o.rot);
        drawData(c, d, o.w, o.h, invert);
        c.restore();
    }

    static void drawData(Canvas c, JSONObject d, double w, double h, boolean invert) {
        String kind = d.optString("kind", "rect");
        double op = d.optDouble("opacity", 1), sw = d.optDouble("strokeWidth", 2);
        boolean inv = invert && op > 0.6;
        String stroke = d.optString("stroke", ""), fill = d.optString("fill", "");
        Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
        RectF r = new RectF(0, 0, (float) w, (float) h);
        if (kind.equals("tape")) {
            // study tape: covers what's under it; revealed, a faint outline of where it was
            int col = NotebookView.parseColor(!fill.isEmpty() ? fill : !stroke.isEmpty() ? stroke : "#ff9f0a", 1);
            float rad = Math.min(4, Math.min(r.width(), r.height()) / 2);
            if (d.optBoolean("revealed", false)) {
                p.setColor(col); p.setAlpha(36);
                c.drawRoundRect(r, rad, rad, p);
                p.setStyle(Paint.Style.STROKE); p.setStrokeWidth(1.2f); p.setAlpha(255); p.setPathEffect(new DashPathEffect(new float[] {5, 4}, 0));
                c.drawRoundRect(r, rad, rad, p);
            } else {
                p.setColor(Color.argb(30, 0, 0, 0));
                c.drawRoundRect(r.left, r.top + 1.2f, r.right, r.bottom + 1.8f, rad, rad, p);
                p.setColor(col);
                c.drawRoundRect(r, rad, rad, p);
            }
            return;
        }
        double[] pts = points(d);
        Path path;
        boolean open = false;
        switch (kind) {
            case "ellipse": path = new Path(); path.addOval(r, Path.Direction.CW); break;
            case "polygon": path = pts != null ? lines(pts, true) : new Path(); break;
            case "line": case "arrow": path = lines(pts != null && pts.length >= 4 ? pts : new double[] {0, 0, w, h}, false); open = true; break;
            default: { path = new Path(); float rad = (float) Math.max(0, Math.min(d.optDouble("radius", 6), Math.min(w, h) / 2)); path.addRoundRect(r, rad, rad, Path.Direction.CW); }
        }
        if (!fill.isEmpty() && !open && !fill.equals("transparent")) {
            p.setStyle(Paint.Style.FILL);
            p.setColor(NotebookView.parseColor(inv ? invert(fill) : fill, op));
            c.drawPath(path, p);
        }
        if (stroke.isEmpty() || sw <= 0) return;
        p.setStyle(Paint.Style.STROKE);
        p.setStrokeWidth((float) sw);
        p.setStrokeCap(Paint.Cap.ROUND);
        p.setStrokeJoin(Paint.Join.ROUND);
        int col = NotebookView.parseColor(tone(stroke, inv), op);
        p.setColor(col);
        String ds = d.optString("dash", "");
        if (d.optBoolean("dotted", false) || ds.equals("dotted")) p.setPathEffect(new DashPathEffect(new float[] {0.01f, (float) sw * 2}, 0));
        else if (d.optBoolean("dash", false) || ds.equals("dashed")) { p.setPathEffect(new DashPathEffect(new float[] {(float) sw * 3, (float) (sw * 2.2)}, 0)); p.setStrokeCap(Paint.Cap.BUTT); }
        c.drawPath(path, p);
        if (kind.equals("arrow")) {
            double[] q = pts != null && pts.length >= 4 ? pts : new double[] {0, 0, w, h};
            int n = q.length;
            head(c, q[n - 4], q[n - 3], q[n - 2], q[n - 1], 8 + sw * 2, col, sw);
        }
    }

    private static void head(Canvas c, double ax, double ay, double bx, double by, double len, int col, double sw) {
        double a = Math.atan2(by - ay, bx - ax);
        Path h = new Path();
        h.moveTo((float) bx, (float) by);
        h.lineTo((float) (bx - len * Math.cos(a) + len / 2 * Math.sin(a)), (float) (by - len * Math.sin(a) - len / 2 * Math.cos(a)));
        h.lineTo((float) (bx - len * Math.cos(a) - len / 2 * Math.sin(a)), (float) (by - len * Math.sin(a) + len / 2 * Math.cos(a)));
        h.close();
        Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
        p.setColor(col);
        p.setStyle(Paint.Style.FILL_AND_STROKE);
        p.setStrokeJoin(Paint.Join.ROUND);
        p.setStrokeWidth((float) sw);
        c.drawPath(h, p);
    }

    /** the line between two joined items, or null */
    static double[] connector(EdObj o, Map<String, EdObj> objs) {
        EdObj a = objs.get(o.data().optString("fromId")), b = objs.get(o.data().optString("toId"));
        if (a == null || b == null) return null;
        RectF ra = a.pageBounds(), rb = b.pageBounds();
        double[] p = edge(ra, rb.centerX(), rb.centerY()), q = edge(rb, ra.centerX(), ra.centerY());
        return new double[] {p[0], p[1], q[0], q[1]};
    }
    private static double[] edge(RectF r, double tx, double ty) {
        double cx = r.centerX(), cy = r.centerY(), dx = tx - cx, dy = ty - cy;
        if (dx == 0 && dy == 0) return new double[] {cx, cy};
        double s = Math.min(dx != 0 ? r.width() / 2 / Math.abs(dx) : 1e9, dy != 0 ? r.height() / 2 / Math.abs(dy) : 1e9);
        return new double[] {cx + dx * s, cy + dy * s};
    }
    static void drawConnector(Canvas c, EdObj o, Map<String, EdObj> objs, boolean invert) {
        double[] l = connector(o, objs);
        if (l == null) return;
        String hex = o.data().optString("color", "#1d1d1f");
        int col = NotebookView.parseColor(tone(hex, invert), 1);
        Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
        p.setStyle(Paint.Style.STROKE); p.setStrokeWidth(2); p.setStrokeCap(Paint.Cap.ROUND); p.setColor(col);
        c.drawLine((float) l[0], (float) l[1], (float) l[2], (float) l[3], p);
        if (o.data().optBoolean("arrow", true)) head(c, l[0], l[1], l[2], l[3], 10, col, 2);
    }

    // MARK: making shapes

    static EdObj make(String owner, double z, double x, double y, double w, double h, JSONObject data) {
        try {
            JSONObject o = new JSONObject();
            String now = EdObj.isoNow();
            o.put("id", EdObj.newId()); o.put("ownerId", owner); o.put("type", "shape");
            o.put("x", x); o.put("y", y); o.put("width", Math.max(2, w)); o.put("height", Math.max(2, h)); o.put("rotation", 0);
            o.put("z", z); o.put("locked", false); o.put("data", data);
            o.put("createdAt", now); o.put("updatedAt", now);
            return EdObj.from(o);
        } catch (Exception e) { throw new RuntimeException(e); }
    }

    /** a shape from page points (line, arrow, polygon) */
    static EdObj fromPoints(String owner, double z, String kind, double[] p, JSONObject d) throws Exception {
        double x0 = 1e9, y0 = 1e9, x1 = -1e9, y1 = -1e9;
        for (int i = 0; i + 1 < p.length; i += 2) { x0 = Math.min(x0, p[i]); x1 = Math.max(x1, p[i]); y0 = Math.min(y0, p[i + 1]); y1 = Math.max(y1, p[i + 1]); }
        JSONArray a = new JSONArray();
        for (int i = 0; i + 1 < p.length; i += 2) { a.put(EdObj.round(p[i] - x0)); a.put(EdObj.round(p[i + 1] - y0)); }
        d.put("kind", kind);
        d.put("points", a);
        return make(owner, z, x0, y0, x1 - x0, y1 - y0, d);
    }

    /** the shape tool's data for a kind (line style, fill, width, corners) */
    static JSONObject toolData(EdConfig cfg, String kind, double w, double h) throws Exception {
        JSONObject d = new JSONObject();
        boolean open = kind.equals("line") || kind.equals("arrow");
        d.put("kind", kind);
        d.put("stroke", cfg.shape.optString("stroke", "#1d1d1f"));
        d.put("fill", open ? "" : cfg.shape.optString("fill", ""));
        d.put("strokeWidth", cfg.shape.optDouble("strokeWidth", 2));
        double op = cfg.shape.optDouble("opacity", 1);
        if (op < 1) d.put("opacity", op);
        String ls = cfg.shape.optString("lineStyle", "solid");
        if (ls.equals("dashed")) d.put("dash", true);
        if (ls.equals("dotted")) d.put("dotted", true);
        if (kind.equals("rect")) d.put("radius", cfg.shape.optDouble("radius", 6));
        return d;
    }

    /** the kinds in the Shapes panel: key, name */
    static final String[][] KINDS = {{"rect", "Box"}, {"rounded", "Rounded box"}, {"ellipse", "Oval"}, {"triangle", "Triangle"}, {"diamond", "Diamond"}, {"hexagon", "Hexagon"}, {"star", "Star"}, {"line", "Line"}, {"arrow", "Arrow"}, {"double", "Two-way arrow"}, {"callout", "Speech bubble"}, {"bracket", "Bracket"}};

    /** polygon points of a named shape in a w × h box, or null for the ones that aren't polygons */
    static double[] polygon(String kind, double w, double h) {
        switch (kind) {
            case "triangle": return new double[] {w / 2, 0, w, h, 0, h};
            case "diamond": return new double[] {w / 2, 0, w, h / 2, w / 2, h, 0, h / 2};
            case "hexagon": return new double[] {w * 0.25, 0, w * 0.75, 0, w, h / 2, w * 0.75, h, w * 0.25, h, 0, h / 2};
            case "star": {
                double[] p = new double[20];
                for (int i = 0; i < 10; i++) {
                    double a = -Math.PI / 2 + i * Math.PI / 5, k = i % 2 == 0 ? 0.5 : 0.2;
                    p[i * 2] = w / 2 + Math.cos(a) * w * k; p[i * 2 + 1] = h / 2 + Math.sin(a) * h * k;
                }
                return p;
            }
            case "callout": return new double[] {0, 0, w, 0, w, h * 0.74, w * 0.42, h * 0.74, w * 0.22, h, w * 0.24, h * 0.74, 0, h * 0.74};
            default: return null;
        }
    }

    /** what the shape tool makes from a drag a → b */
    static EdObj tool(EdConfig cfg, String owner, double z, double ax, double ay, double bx, double by) throws Exception {
        String kind = cfg.shape.optString("kind", "rect");
        double x = Math.min(ax, bx), y = Math.min(ay, by), w = Math.max(2, Math.abs(bx - ax)), h = Math.max(2, Math.abs(by - ay));
        switch (kind) {
            case "line": case "arrow": return fromPoints(owner, z, kind, new double[] {ax, ay, bx, by}, toolData(cfg, kind, w, h));
            case "double": {
                // both ends pointed: one polygon outline of a line with two heads
                double a = Math.atan2(by - ay, bx - ax), l = 9 + cfg.shape.optDouble("strokeWidth", 2) * 2;
                double[] p = {ax + l * Math.cos(a - 0.45), ay + l * Math.sin(a - 0.45), ax, ay, ax + l * Math.cos(a + 0.45), ay + l * Math.sin(a + 0.45), ax, ay, bx, by,
                    bx - l * Math.cos(a - 0.45), by - l * Math.sin(a - 0.45), bx, by, bx - l * Math.cos(a + 0.45), by - l * Math.sin(a + 0.45)};
                return fromPoints(owner, z, "line", p, toolData(cfg, "line", w, h));
            }
            case "bracket": {
                boolean tall = h >= w;
                double[] p = tall ? new double[] {x + w, y, x, y, x, y + h, x + w, y + h} : new double[] {x, y + h, x, y, x + w, y, x + w, y + h};
                return fromPoints(owner, z, "line", p, toolData(cfg, "line", w, h));
            }
            case "rounded": { JSONObject d = toolData(cfg, "rect", w, h); d.put("radius", Math.round(Math.min(w, h) * 0.25)); return make(owner, z, x, y, w, h, d); }
            default: {
                double[] p = polygon(kind, w, h);
                if (p != null) { for (int i = 0; i < p.length; i += 2) { p[i] += x; p[i + 1] += y; } return fromPoints(owner, z, "polygon", p, toolData(cfg, "polygon", w, h)); }
                return make(owner, z, x, y, w, h, toolData(cfg, kind, w, h));
            }
        }
    }

    // MARK: underlines (the iPad's twelve styles)

    static final String[][] UNDERLINES = {{"straight", "Straight"}, {"double", "Double"}, {"wavy", "Wavy"}, {"dashed", "Dashed"}, {"dotted", "Dotted"}, {"swoosh", "Swoosh"}, {"diamond", "Diamond ends"}, {"ring", "Ring centre"}, {"star", "Star centre"}, {"marker", "Marker band"}, {"arrow", "Arrow"}, {"bracket", "Bracket"}};
    static final class Part { String kind; double[] pts; RectF rect; boolean filled, dash, dotted; double sw = -1, opacity = 1; }
    private static Part ln(double a, double b, double y) { Part p = new Part(); p.kind = "line"; p.pts = new double[] {a, y, b, y}; return p; }
    private static Part poly(double... q) { Part p = new Part(); p.kind = "polygon"; p.pts = q; p.filled = true; return p; }
    private static Part oval(double cx, double cy, double r, boolean filled) { Part p = new Part(); p.kind = "ellipse"; p.rect = new RectF((float) (cx - r), (float) (cy - r), (float) (cx + r), (float) (cy + r)); p.filled = filled; return p; }

    static List<Part> underline(String style, double x0, double x1, double y, double sw) {
        List<Part> o = new ArrayList<>();
        double L = Math.max(8, x1 - x0), cx = x0 + L / 2;
        switch (style) {
            case "double": { double g = Math.max(3, sw * 1.6); o.add(ln(x0, x1, y - g / 2)); o.add(ln(x0, x1, y + g / 2)); break; }
            case "wavy": {
                double amp = Math.max(2.2, sw * 1.2), wl = Math.max(9, sw * 5);
                int n = Math.max(8, (int) (L / wl * 10));
                Part p = new Part(); p.kind = "line"; p.pts = new double[(n + 1) * 2];
                for (int i = 0; i <= n; i++) { double x = x0 + L * i / n; p.pts[i * 2] = x; p.pts[i * 2 + 1] = y - amp * Math.sin((x - x0) / wl * 2 * Math.PI); }
                o.add(p); break;
            }
            case "dashed": { Part p = ln(x0, x1, y); p.dash = true; o.add(p); break; }
            case "dotted": { Part p = ln(x0, x1, y); p.dotted = true; o.add(p); break; }
            case "swoosh": {
                double amp = Math.max(3, sw * 1.6);
                Part p = new Part(); p.kind = "line"; p.pts = new double[58];
                for (int i = 0; i <= 28; i++) {
                    double t = i / 28.0, u = 1 - t;
                    p.pts[i * 2] = u * u * u * x0 + 3 * u * u * t * (x0 + L / 3) + 3 * u * t * t * (x0 + 2 * L / 3) + t * t * t * x1;
                    p.pts[i * 2 + 1] = u * u * u * y + 3 * u * u * t * (y - amp * 2) + 3 * u * t * t * (y + amp * 2) + t * t * t * y;
                }
                o.add(p); break;
            }
            case "diamond": {
                double s = Math.max(8, sw * 3.6);
                o.add(ln(x0 + s * 2, x1 - s * 2, y));
                for (double c : new double[] {x0 + s, x1 - s}) o.add(poly(c - s, y, c, y - s * 0.45, c + s, y, c, y + s * 0.45));
                break;
            }
            case "ring": { double r = Math.max(5.5, sw * 2.6), gap = r + Math.max(3, sw); o.add(ln(x0, cx - gap, y)); o.add(ln(cx + gap, x1, y)); o.add(oval(cx, y, r, false)); o.add(oval(cx, y, r / 3, true)); break; }
            case "star": {
                double s = Math.max(8, sw * 4), k = s * 0.28, d = Math.max(2.4, sw * 1.1);
                o.add(ln(x0 + d * 2, x1 - d * 2, y));
                o.add(poly(cx, y - s, cx + k, y - k, cx + s, y, cx + k, y + k, cx, y + s, cx - k, y + k, cx - s, y, cx - k, y - k));
                o.add(oval(x0 + d, y, d, true)); o.add(oval(x1 - d, y, d, true)); break;
            }
            case "marker": { Part p = ln(x0, x1, y); p.sw = Math.max(8, sw * 4); p.opacity = 0.4; o.add(p); break; }
            case "arrow": { double h = Math.max(7, sw * 3.4); o.add(ln(x0, x1 - h, y)); o.add(poly(x1, y, x1 - h * 1.4, y - h * 0.6, x1 - h * 1.1, y, x1 - h * 1.4, y + h * 0.6)); break; }
            case "bracket": { double h = Math.max(6, sw * 3); Part p = new Part(); p.kind = "line"; p.pts = new double[] {x0, y - h, x0, y, x1, y, x1, y - h}; o.add(p); break; }
            default: o.add(ln(x0, x1, y));
        }
        return o;
    }
    static JSONObject partData(Part p, String colour, double sw) throws Exception {
        JSONObject d = new JSONObject();
        d.put("kind", p.kind); d.put("stroke", colour); d.put("fill", p.filled ? colour : ""); d.put("strokeWidth", p.sw > 0 ? p.sw : p.kind.equals("polygon") ? 0.8 : sw);
        if (p.dash) d.put("dash", true);
        if (p.dotted) d.put("dotted", true);
        if (p.opacity < 1) d.put("opacity", p.opacity);
        return d;
    }
    static void drawUnderline(Canvas c, String style, double x0, double x1, double y, double sw, String colour, boolean invert) {
        try {
            for (Part p : underline(style, x0, x1, y, sw)) {
                JSONObject d = partData(p, colour, sw);
                c.save();
                if (p.rect != null) { c.translate(p.rect.left, p.rect.top); drawData(c, d, p.rect.width(), p.rect.height(), invert); }
                else { JSONArray a = new JSONArray(); for (double v : p.pts) a.put(v); d.put("points", a); drawData(c, d, 1, 1, invert); }
                c.restore();
            }
        } catch (Exception ignored) {}
    }
    static List<EdObj> makeUnderline(String owner, double z, String style, double x0, double x1, double y, double sw, String colour) throws Exception {
        List<EdObj> out = new ArrayList<>();
        List<Part> parts = underline(style, x0, x1, y, sw);
        String gid = parts.size() > 1 ? EdObj.newId() : null;
        for (Part p : parts) {
            JSONObject d = partData(p, colour, sw);
            EdObj o = p.rect != null ? make(owner, z++, p.rect.left, p.rect.top, p.rect.width(), p.rect.height(), d) : fromPoints(owner, z++, p.kind, p.pts, d);
            if (gid != null) o.j.put("groupId", gid);
            out.add(o);
        }
        return out;
    }

    // MARK: hold still at the end of a stroke → a clean shape (recognize.ts)

    static final class Found { String kind; double[] p; /** rect / ellipse: x y w h · line: 4 numbers · polygon: points */ }
    private static double dist(double[] a, double[] b) { return Math.hypot(a[0] - b[0], a[1] - b[1]); }
    private static List<double[]> rdp(List<double[]> pts, double eps) {
        if (pts.size() < 3) return new ArrayList<>(pts);
        double max = 0; int idx = 0;
        double[] a = pts.get(0), b = pts.get(pts.size() - 1);
        double dx = b[0] - a[0], dy = b[1] - a[1], l = Math.hypot(dx, dy);
        for (int i = 1; i < pts.size() - 1; i++) {
            double[] p = pts.get(i);
            double d = l == 0 ? dist(p, a) : Math.abs(dy * p[0] - dx * p[1] + b[0] * a[1] - b[1] * a[0]) / l;
            if (d > max) { max = d; idx = i; }
        }
        List<double[]> out = new ArrayList<>();
        if (max <= eps) { out.add(a); out.add(b); return out; }
        List<double[]> x = rdp(pts.subList(0, idx + 1), eps), y = rdp(pts.subList(idx, pts.size()), eps);
        out.addAll(x.subList(0, x.size() - 1));
        out.addAll(y);
        return out;
    }
    private static double angle(double[] a, double[] b, double[] c) {
        double x1 = a[0] - b[0], y1 = a[1] - b[1], x2 = c[0] - b[0], y2 = c[1] - b[1], m = Math.hypot(x1, y1) * Math.hypot(x2, y2);
        return Math.toDegrees(Math.acos(Math.max(-1, Math.min(1, (x1 * x2 + y1 * y2) / (m == 0 ? 1 : m)))));
    }
    static Found recognise(double[] flat) {
        List<double[]> pts = new ArrayList<>();
        for (int i = 0; i + 1 < flat.length; i += 3) pts.add(new double[] {flat[i], flat[i + 1]});
        if (pts.size() < 4) return null;
        double L = 0, x0 = 1e9, y0 = 1e9, x1 = -1e9, y1 = -1e9;
        for (int i = 0; i < pts.size(); i++) {
            double[] p = pts.get(i);
            if (i > 0) L += dist(pts.get(i - 1), p);
            x0 = Math.min(x0, p[0]); x1 = Math.max(x1, p[0]); y0 = Math.min(y0, p[1]); y1 = Math.max(y1, p[1]);
        }
        double w = x1 - x0, h = y1 - y0, diag = Math.hypot(w, h);
        if (diag < 12) return null;
        double[] s = pts.get(0), e = pts.get(pts.size() - 1);
        double D = dist(s, e);
        Found f = new Found();
        if (D / L > 0.9) { f.kind = "line"; f.p = new double[] {s[0], s[1], e[0], e[1]}; return f; }
        if (!(D < Math.max(0.22 * diag, 14) && L > diag * 1.6)) return null;
        List<double[]> ring = new ArrayList<>(pts);
        ring.add(s);
        List<double[]> raw = rdp(ring, Math.max(4, 0.07 * diag)), simple = new ArrayList<>();
        if (dist(raw.get(0), raw.get(raw.size() - 1)) < 1e-6) raw = raw.subList(0, raw.size() - 1);
        for (int i = 0; i < raw.size(); i++) if (i == 0 || dist(raw.get(i), raw.get(i - 1)) > 0.12 * diag) simple.add(raw.get(i));
        double cx = x0 + w / 2, cy = y0 + h / 2, dev = 0;
        for (double[] p : pts) dev += Math.abs(Math.hypot((p[0] - cx) / Math.max(w / 2, 1), (p[1] - cy) / Math.max(h / 2, 1)) - 1);
        dev /= pts.size();
        int n = simple.size();
        boolean polygon = n == 3;
        if (n == 4) {
            boolean right = true;
            for (int i = 0; i < 4; i++) if (Math.abs(angle(simple.get((i + 3) % 4), simple.get(i), simple.get((i + 1) % 4)) - 90) >= 28) right = false;
            double tilt = Math.abs(Math.toDegrees(Math.atan2(simple.get(1)[1] - simple.get(0)[1], simple.get(1)[0] - simple.get(0)[0])) % 90);
            if (right && (tilt < 14 || tilt > 76)) { f.kind = "rect"; f.p = new double[] {x0, y0, w, h}; return f; }
            if (dev > 0.12) polygon = true;
        }
        if (!polygon && dev >= 0.16 && n >= 5 && n <= 8) polygon = true;
        if (polygon) {
            f.kind = "polygon"; f.p = new double[n * 2];
            for (int i = 0; i < n; i++) { f.p[i * 2] = simple.get(i)[0]; f.p[i * 2 + 1] = simple.get(i)[1]; }
        } else { f.kind = "ellipse"; f.p = new double[] {x0, y0, w, h}; }
        return f;
    }
    /** corners, middles and centres of the shapes on a page: line ends snap to them */
    static double[] snap(double x, double y, List<EdObj> objs, double tol) {
        double[] best = {x, y};
        double bd = tol;
        for (EdObj o : objs) {
            if (!"shape".equals(o.type)) continue;
            String k = o.data().optString("kind");
            double[] pts = points(o.data());
            List<double[]> a = new ArrayList<>();
            if ((k.equals("line") || k.equals("arrow") || k.equals("polygon")) && pts != null && o.rot == 0) for (int i = 0; i + 1 < pts.length; i += 2) a.add(new double[] {o.x + pts[i], o.y + pts[i + 1]});
            else { RectF b = o.pageBounds(); for (float px : new float[] {b.left, b.centerX(), b.right}) for (float py : new float[] {b.top, b.centerY(), b.bottom}) a.add(new double[] {px, py}); }
            for (double[] p : a) { double d = Math.hypot(p[0] - x, p[1] - y); if (d <= bd) { bd = d; best = p; } }
        }
        return best;
    }

    // MARK: the lasso: what its loop touches (EditorLassoArea.swift)

    static final class Area {
        final Path path;
        final RectF b = new RectF();
        private final Region in = new Region();
        private final Map<Integer, Region> bands = new HashMap<>();
        static final float K = 8;
        private final double px, py;
        /** flat x, y, pressure points of the loop */
        Area(double[] poly) {
            path = new Path();
            for (int i = 0; i + 1 < poly.length; i += 3) if (i == 0) path.moveTo((float) poly[0] * K, (float) poly[1] * K); else path.lineTo((float) poly[i] * K, (float) poly[i + 1] * K);
            path.close();
            path.computeBounds(b, true);
            Region clip = new Region((int) b.left - 400, (int) b.top - 400, (int) b.right + 400, (int) b.bottom + 400);
            in.setPath(path, clip);
            b.set(b.left / K, b.top / K, b.right / K, b.bottom / K);
            px = poly[0]; py = poly[1];
        }
        private boolean holds(double x, double y, double thick) {
            int ix = (int) Math.round(x * K), iy = (int) Math.round(y * K);
            if (in.contains(ix, iy)) return true;
            int k = (int) Math.round(thick);
            if (k < 1 || x < b.left - k || x > b.right + k || y < b.top - k || y > b.bottom + k) return false;
            Region r = bands.get(k);
            if (r == null) {
                Paint p = new Paint();
                p.setStyle(Paint.Style.STROKE); p.setStrokeWidth(k * K); p.setStrokeCap(Paint.Cap.ROUND); p.setStrokeJoin(Paint.Join.ROUND);
                Path out = new Path();
                p.getFillPath(path, out);
                r = new Region();
                r.setPath(out, new Region((int) ((b.left - k) * K) - 9, (int) ((b.top - k) * K) - 9, (int) ((b.right + k) * K) + 9, (int) ((b.bottom + k) * K) + 9));
                bands.put(k, r);
            }
            return r.contains(ix, iy);
        }
        /** 0 no · 1 it touches the loop · 2 the loop is wholly on it */
        int meets(EdObj o) {
            JSONObject d = o.data();
            String kind = "shape".equals(o.type) ? d.optString("kind", "rect") : "";
            double thick = o.isStroke() ? o.size : "shape".equals(o.type) ? d.optDouble("strokeWidth", 2) : 0;
            RectF pb = o.pageBounds();
            pb.inset((float) -(thick + 2), (float) -(thick + 2));
            if (!RectF.intersects(pb, b)) return 0;
            double[] ln;
            boolean solid = true;
            if (o.isStroke()) {
                ln = new double[o.pts.length / 3 * 2];
                for (int i = 0; i * 2 + 1 < ln.length; i++) { ln[i * 2] = o.pts[i * 3]; ln[i * 2 + 1] = o.pts[i * 3 + 1]; }
                solid = false;
            } else {
                double[] raw = "shape".equals(o.type) ? points(d) : null;
                if (raw != null && raw.length >= 4) {
                    ln = raw;
                    if (kind.equals("polygon")) { ln = java.util.Arrays.copyOf(raw, raw.length + 2); ln[raw.length] = raw[0]; ln[raw.length + 1] = raw[1]; }
                } else if (kind.equals("ellipse")) {
                    ln = new double[98];
                    for (int i = 0; i <= 48; i++) { double a = i / 48.0 * 2 * Math.PI; ln[i * 2] = o.w / 2 + o.w / 2 * Math.cos(a); ln[i * 2 + 1] = o.h / 2 + o.h / 2 * Math.sin(a); }
                } else ln = new double[] {0, 0, o.w, 0, o.w, o.h, 0, o.h, 0, 0};
                if ("shape".equals(o.type) && !kind.equals("tape") && !kind.equals("washi")) { String f = d.optString("fill", ""); solid = !f.isEmpty() && !f.equals("transparent") && !kind.equals("line") && !kind.equals("arrow"); }
            }
            if (ln.length < 2) return 0;
            double[] last = o.toPage(ln[0], ln[1]);
            if (holds(last[0], last[1], thick)) return 1;
            for (int i = 2; i + 1 < ln.length; i += 2) {
                double[] p = o.toPage(ln[i], ln[i + 1]);
                int n = Math.max(1, Math.min(400, (int) Math.ceil(Math.hypot(p[0] - last[0], p[1] - last[1]) / 2)));
                for (int k = 1; k <= n; k++) { double f = (double) k / n; if (holds(last[0] + (p[0] - last[0]) * f, last[1] + (p[1] - last[1]) * f, thick)) return 1; }
                last = p;
            }
            if (!solid) return 0;
            double[] q = o.local(px, py);
            boolean c = false;
            int n = ln.length / 2;
            for (int i = 0, j = n - 1; i < n; j = i++) if ((ln[i * 2 + 1] > q[1]) != (ln[j * 2 + 1] > q[1]) && q[0] < (ln[j * 2] - ln[i * 2]) * (q[1] - ln[i * 2 + 1]) / (ln[j * 2 + 1] - ln[i * 2 + 1] + 1e-12) + ln[i * 2]) c = !c;
            return c ? 2 : 0;
        }
    }
}
