package com.ponpaul.orbit.nativeplugin.editor;

import android.graphics.Canvas;
import android.graphics.Path;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashSet;
import java.util.List;
import java.util.Set;
import org.json.JSONArray;
import org.json.JSONObject;

/** the Underline tool: the geometry of the twelve styles (OrbitInk's Underline.swift) and the shapes they are saved as
 *  (the iPad's EditorUnderline): ordinary shapes, grouped, each noting the line it was made from in data.ul */
final class Underline {
    static final class Part {
        String kind = "line";
        double[] pts, box;
        boolean filled, dash, dotted, curve;
        double dashScale = 1, sw, opacity = 1;
    }

    static boolean hasHeight(String s) { return is(s, "double", "wavy", "swoosh", "diamond", "ring", "star", "marker", "arrow", "bracket"); }
    static boolean hasSpacing(String s) { return is(s, "wavy", "dashed", "dotted", "ring"); }
    private static boolean is(String s, String... in) { for (String k : in) if (k.equals(s)) return true; return false; }
    static String title(String style) { for (String[] a : Shapes.UNDERLINES) if (a[0].equals(style)) return a[1]; return "Straight"; }
    static boolean known(String style) { for (String[] a : Shapes.UNDERLINES) if (a[0].equals(style)) return true; return false; }

    private static double sized(double base, double k, double limit) { return k <= 1 ? base * k : Math.min(base * k, Math.max(base, limit)); }

    private static Part line(double sw, double... pts) { Part p = new Part(); p.pts = pts; p.sw = sw; return p; }
    private static Part polygon(double... pts) { Part p = new Part(); p.kind = "polygon"; p.pts = pts; p.filled = true; p.sw = 0.8; return p; }
    private static Part ellipse(double sw, double bx, double by, double d, boolean filled) { Part p = new Part(); p.kind = "ellipse"; p.box = new double[] {bx, by, d, d}; p.filled = filled; p.sw = sw; return p; }

    /** the parts of an underline from where the drag started to where it is now, level with the start */
    static List<Part> parts(String style, double start, double end, double y, double sw, double height, double spacing) {
        double x0 = Math.min(start, end), x1 = Math.max(start, end), dir = end < start ? -1 : 1, length = Math.max(8, x1 - x0), cx = x0 + length / 2;
        List<Part> o = new ArrayList<>();
        switch (style) {
            case "double": {
                double usual = Math.max(3, sw * 1.6), g = Math.max(Math.min(usual, sw + 1), usual * height);
                o.add(line(sw, x0, y - g / 2, x1, y - g / 2));
                o.add(line(sw, x0, y + g / 2, x1, y + g / 2));
                break;
            }
            case "wavy": {
                double amp = Math.max(2.2, sw * 1.2) * height, wl = Math.max(9, sw * 5) * spacing, span = Math.abs(end - start), step = wl / 16;
                List<Double> pts = new ArrayList<>();
                double u = 0;
                for (int k = 1; u < span - step * 0.25; k++) { pts.add(start + dir * u); pts.add(y - amp * Math.sin(u / wl * 2 * Math.PI)); u = k * step; }
                pts.add(end);
                pts.add(y - amp * Math.sin(span / wl * 2 * Math.PI));
                double[] a = new double[pts.size()];
                for (int i = 0; i < a.length; i++) a[i] = pts.get(i);
                Part w = line(sw, a);
                w.curve = true;
                o.add(w);
                break;
            }
            case "dashed": case "dotted": {
                Part p = line(sw, start, y, end, y);
                p.dash = style.equals("dashed");
                p.dotted = style.equals("dotted");
                p.dashScale = spacing;
                o.add(p);
                break;
            }
            case "swoosh": {
                double amp = Math.max(3, sw * 1.6) * height;
                double[] a = new double[58];
                for (int i = 0; i <= 28; i++) {
                    double t = i / 28.0, u = 1 - t;
                    a[i * 2] = x0 + (x1 - x0) * t;
                    a[i * 2 + 1] = y + 6 * amp * u * t * (t - u);
                }
                Part p = line(sw, a);
                p.curve = true;
                o.add(p);
                break;
            }
            case "diamond": {
                double d = sized(Math.max(8, sw * 3.6), height, length / 4);
                o.add(line(sw, x0 + d * 2, y, x1 - d * 2, y));
                for (double c : new double[] {x0 + d, x1 - d}) o.add(polygon(c - d, y, c, y - d * 0.45, c + d, y, c, y + d * 0.45));
                break;
            }
            case "ring": {
                double r = sized(Math.max(5.5, sw * 2.6), height, length / 4), gap = r + sized(Math.max(3, sw), spacing, length / 6);
                o.add(line(sw, x0, y, cx - gap, y));
                o.add(line(sw, cx + gap, y, x1, y));
                o.add(ellipse(sw, cx - r, y - r, r * 2, false));
                o.add(ellipse(sw, cx - r / 3, y - r / 3, r / 1.5, true));
                break;
            }
            case "star": {
                double big = sized(Math.max(8, sw * 4), height, length / 3), k = big * 0.28, d = Math.max(2.4, sw * 1.1);
                o.add(line(sw, x0 + d * 2, y, x1 - d * 2, y));
                o.add(polygon(cx, y - big, cx + k, y - k, cx + big, y, cx + k, y + k, cx, y + big, cx - k, y + k, cx - big, y, cx - k, y - k));
                o.add(ellipse(sw, x0, y - d, d * 2, true));
                o.add(ellipse(sw, x1 - d * 2, y - d, d * 2, true));
                break;
            }
            case "marker": {
                Part p = line(Math.max(8, sw * 4) * height, x0, y, x1, y);
                p.opacity = 0.4;
                o.add(p);
                break;
            }
            case "arrow": {
                double h = sized(Math.max(7, sw * 3.4), height, length / 2);
                o.add(line(sw, x0, y, x1 - h, y));
                o.add(polygon(x1, y, x1 - h * 1.4, y - h * 0.6, x1 - h * 1.1, y, x1 - h * 1.4, y + h * 0.6));
                break;
            }
            case "bracket": {
                double h = Math.max(6, sw * 3) * height;
                o.add(line(sw, x0, y - h, x0, y, x1, y, x1, y - h));
                break;
            }
            default: o.add(line(sw, x0, y, x1, y));
        }
        return o;
    }

    // MARK: smooth curves

    /** cubic Béziers through the points: c1x, c1y, c2x, c2y, x, y for each segment after the first point */
    static double[] bezier(double[] p) {
        int n = p.length / 2;
        if (n < 2) return new double[0];
        double[][] t = new double[n][];
        for (int i = 0; i < n; i++) {
            int a = Math.max(0, i - 1), b = Math.min(n - 1, i + 1);
            t[i] = unit(p[b * 2] - p[a * 2], p[b * 2 + 1] - p[a * 2 + 1]);
        }
        if (n > 2) {
            double[] f = unit(p[2] - p[0], p[3] - p[1]);
            t[0] = unit(2 * f[0] - t[1][0], 2 * f[1] - t[1][1]);
            double[] l = unit(p[(n - 1) * 2] - p[(n - 2) * 2], p[(n - 1) * 2 + 1] - p[(n - 2) * 2 + 1]);
            t[n - 1] = unit(2 * l[0] - t[n - 2][0], 2 * l[1] - t[n - 2][1]);
        }
        double[] out = new double[(n - 1) * 6];
        for (int i = 0; i < n - 1; i++) {
            double ax = p[i * 2], ay = p[i * 2 + 1], bx = p[i * 2 + 2], by = p[i * 2 + 3], h = Math.hypot(bx - ax, by - ay) / 3;
            double[] v = {ax + t[i][0] * h, ay + t[i][1] * h, bx - t[i + 1][0] * h, by - t[i + 1][1] * h, bx, by};
            System.arraycopy(v, 0, out, i * 6, 6);
        }
        return out;
    }
    private static double[] unit(double x, double y) { double l = Math.hypot(x, y); return l > 0 ? new double[] {x / l, y / l} : new double[] {0, 0}; }

    static Path smooth(double[] p) {
        Path path = new Path();
        path.moveTo((float) p[0], (float) p[1]);
        double[] c = bezier(p);
        for (int i = 0; i + 5 < c.length; i += 6) path.cubicTo((float) c[i], (float) c[i + 1], (float) c[i + 2], (float) c[i + 3], (float) c[i + 4], (float) c[i + 5]);
        return path;
    }

    /** a wavy line as it used to be stored (even samples of a sine): {height, wave length}, or null */
    static double[] sampledWave(double[] p) {
        int n = p.length / 2;
        if (n < 9 || p.length % 2 != 0) return null;
        double dx = p[2] - p[0], y0 = p[1], d1 = p[3] - y0;
        if (Math.abs(dx) < 0.0001 || Math.abs(d1) < 0.05) return null;
        double c = (p[5] - y0) / (2 * d1);
        if (!(c > 0.3 && c < 0.99)) return null;
        double theta = Math.acos(c), amp = Math.abs(d1) / Math.sin(theta);
        for (int i = 1; i < n - 1; i++) {
            if (Math.abs((p[(i + 1) * 2] - p[i * 2]) - dx) > Math.abs(dx) * 0.001) return null;
            double r = (p[(i + 1) * 2 + 1] - y0) + (p[(i - 1) * 2 + 1] - y0) - 2 * c * (p[i * 2 + 1] - y0);
            if (Math.abs(r) > amp * 0.01) return null;
        }
        return new double[] {amp, 2 * Math.PI * Math.abs(dx) / theta};
    }
    /** a swoosh as it used to be stored: its height, or 0 */
    static double sampledSwoosh(double[] p) {
        if (p.length != 58) return 0;
        double y0 = p[1], dx = p[2] - p[0], amp = (p[15] - y0) / swooshAt(7);
        if (Math.abs(dx) < 0.0001 || !(amp > 0.5)) return 0;
        for (int i = 1; i <= 28; i++) {
            if (Math.abs((p[i * 2] - p[i * 2 - 2]) - dx) > Math.abs(dx) * 0.001) return 0;
            if (Math.abs(p[i * 2 + 1] - y0 - amp * swooshAt(i)) > amp * 0.01) return 0;
        }
        return amp;
    }
    private static double swooshAt(int i) { double t = i / 28.0; return 6 * (1 - t) * t * (t - (1 - t)); }
    static boolean isCurve(double[] p, boolean flagged) { return p != null && p.length >= 6 && (flagged || sampledWave(p) != null || sampledSwoosh(p) > 0); }

    // MARK: settings (cfg.shape, the iPad's keys)

    /** height and spacing remembered for a style (1 = its own look) */
    static double[] adjust(EdConfig cfg, String style) {
        JSONObject all = cfg.shape.optJSONObject("ulAdjust");
        JSONArray v = all == null ? null : all.optJSONArray(style);
        return v != null && v.length() == 2 ? new double[] {v.optDouble(0, 1), v.optDouble(1, 1)} : new double[] {1, 1};
    }
    static void setAdjust(EdConfig cfg, String style, double height, double spacing) {
        try {
            JSONObject all = cfg.shape.optJSONObject("ulAdjust");
            if (all == null) cfg.shape.put("ulAdjust", all = new JSONObject());
            if (height == 1 && spacing == 1) all.remove(style); else all.put(style, new JSONArray().put(height).put(spacing));
        } catch (Exception ignored) {}
    }
    static String style(EdConfig cfg) { String s = cfg.shape.optString("underline", "straight"); return known(s) ? s : "straight"; }

    // MARK: drawing a look (bar, tiles, preview, while dragging)

    static void draw(Canvas c, String style, double start, double end, double y, double sw, double height, double spacing, String colour, boolean invert) {
        for (Part p : parts(style, start, end, y, sw, height, spacing)) {
            Made m = made(p, colour, 0, 0, 0, start, y, end, y, null);
            c.save();
            c.translate((float) m.x, (float) m.y);
            Shapes.drawData(c, m.data, m.w, m.h, invert);
            c.restore();
        }
    }

    private static final class Made { double x, y, w, h; JSONObject data; }

    /** one part as a shape: turned about (px, py), with what it was made from noted as fractions of its box */
    private static Made made(Part s, String colour, double turn, double px, double py, double ax, double ay, double bx, double by, JSONObject note) {
        Made m = new Made();
        double cos = Math.cos(turn), sin = Math.sin(turn);
        try {
            JSONObject d = new JSONObject();
            d.put("kind", s.kind); d.put("stroke", colour); d.put("fill", s.filled ? colour : ""); d.put("strokeWidth", s.sw);
            if (s.dash) d.put("dash", true);
            if (s.dotted) d.put("dotted", true);
            if ((s.dash || s.dotted) && s.dashScale != 1) d.put("dashScale", s.dashScale);
            if (s.curve) d.put("curve", true);
            if (s.opacity != 1) d.put("opacity", s.opacity);
            double boxW, boxH;
            if (s.kind.equals("ellipse")) {
                double cx = s.box[0] + s.box[2] / 2, cy = s.box[1] + s.box[3] / 2;
                double rx = px + (cx - px) * cos - (cy - py) * sin, ry = py + (cx - px) * sin + (cy - py) * cos;
                m.x = rx - s.box[2] / 2; m.y = ry - s.box[3] / 2; m.w = s.box[2]; m.h = s.box[3];
                boxW = Math.max(2, m.w); boxH = Math.max(2, m.h);
            } else {
                double[] q = new double[s.pts.length];
                double x0 = 1e9, y0 = 1e9, x1 = -1e9, y1 = -1e9;
                for (int i = 0; i + 1 < q.length; i += 2) {
                    q[i] = px + (s.pts[i] - px) * cos - (s.pts[i + 1] - py) * sin;
                    q[i + 1] = py + (s.pts[i] - px) * sin + (s.pts[i + 1] - py) * cos;
                    x0 = Math.min(x0, q[i]); x1 = Math.max(x1, q[i]); y0 = Math.min(y0, q[i + 1]); y1 = Math.max(y1, q[i + 1]);
                }
                JSONArray a = new JSONArray();
                for (int i = 0; i + 1 < q.length; i += 2) { a.put(EdObj.round(q[i] - x0)); a.put(EdObj.round(q[i + 1] - y0)); }
                d.put("points", a);
                m.x = x0; m.y = y0; m.w = x1 - x0; m.h = y1 - y0;
                boxW = m.w; boxH = m.h;
            }
            if (note != null) {
                JSONObject ul = new JSONObject(note.toString());
                double bw = boxW > 0.01 ? boxW : 1, bh = boxH > 0.01 ? boxH : 1;
                ul.put("a", new JSONArray().put((ax - m.x) / bw).put((ay - m.y) / bh));
                ul.put("b", new JSONArray().put((bx - m.x) / bw).put((by - m.y) / bh));
                d.put("ul", ul);
            }
            m.data = d;
        } catch (Exception e) { throw new RuntimeException(e); }
        return m;
    }

    private static JSONObject note(String id, String style, double h, double s, double sw, int n) {
        try { return new JSONObject().put("id", id).put("style", style).put("h", h).put("s", s).put("sw", sw).put("n", n); }
        catch (Exception e) { throw new RuntimeException(e); }
    }

    /** the items of a new underline from x = start to x = end at height y, in the tool's style */
    static List<EdObj> make(EdConfig cfg, String owner, double z, double start, double end, double y) {
        String style = style(cfg), colour = cfg.shape.optString("stroke", "#1d1d1f");
        double[] adj = adjust(cfg, style);
        double sw = cfg.underlineWidth();
        List<Part> parts = parts(style, start, end, y, sw, adj[0], adj[1]);
        String uid = EdObj.newId();
        JSONObject note = note(uid, style, adj[0], adj[1], sw, parts.size());
        List<EdObj> out = new ArrayList<>();
        for (Part p : parts) {
            Made m = made(p, colour, 0, 0, 0, start, y, end, y, note);
            EdObj o = Shapes.make(owner, z++, m.x, m.y, m.w, m.h, m.data);
            if (parts.size() > 1) o.set("groupId", uid);
            out.add(o);
        }
        return out;
    }

    // MARK: changing underlines already drawn

    /** one underline on the page, as much as is needed to make it again in another style */
    static final class Look {
        List<EdObj> parts;
        String id, style, colour;
        double height, spacing, width, ax, ay, bx, by;
        boolean adopted;
    }

    private static double[] nums(JSONObject d, String key) {
        JSONArray a = d.optJSONArray(key);
        double[] out = new double[a == null ? 0 : a.length()];
        for (int i = 0; i < out.length; i++) out[i] = a.optDouble(i, 0);
        return out;
    }

    /** a noted point of an underline, back on the page */
    private static double[] point(EdObj o, double[] f) {
        double[] pts = nums(o.data(), "points");
        double minX = 0, minY = 0, w = o.w, h = o.h;
        if (pts.length >= 2) {
            double x0 = 1e9, y0 = 1e9, x1 = -1e9, y1 = -1e9;
            for (int i = 0; i + 1 < pts.length; i += 2) { x0 = Math.min(x0, pts[i]); x1 = Math.max(x1, pts[i]); y0 = Math.min(y0, pts[i + 1]); y1 = Math.max(y1, pts[i + 1]); }
            minX = x0; minY = y0; w = x1 - x0; h = y1 - y0;
        }
        return o.toPage(minX + f[0] * (w > 0.01 ? w : 1), minY + f[1] * (h > 0.01 ? h : 1));
    }

    /** the underlines among items (each with all its parts, though only one was picked); locked ones are left out */
    static List<Look> looks(List<EdObj> items, List<EdObj> page) {
        List<Look> out = new ArrayList<>();
        Set<String> seen = new HashSet<>();
        for (EdObj o : items) {
            if (!"shape".equals(o.type)) continue;
            Look look = null;
            JSONObject ul = o.data().optJSONObject("ul");
            if (ul != null && !ul.optString("id").isEmpty()) {
                String uid = ul.optString("id");
                List<EdObj> parts = new ArrayList<>();
                if (ul.optInt("n", 1) > 1) {
                    for (EdObj p : page) { JSONObject u = p.data().optJSONObject("ul"); if (u != null && uid.equals(u.optString("id")) && p.group().equals(o.group())) parts.add(p); }
                } else parts.add(o);
                EdObj base = o;
                for (EdObj p : parts) if ("line".equals(p.data().optString("kind"))) { base = p; break; }
                JSONObject note = base.data().optJSONObject("ul");
                if (note == null) note = ul;
                double[] a = nums(note, "a"), b = nums(note, "b");
                String style = note.optString("style");
                if (a.length == 2 && b.length == 2 && known(style)) {
                    look = new Look();
                    look.parts = parts; look.id = uid; look.style = style;
                    look.height = note.optDouble("h", 1); look.spacing = note.optDouble("s", 1); look.width = note.optDouble("sw", 3);
                    look.colour = base.data().optString("stroke", "#1d1d1f");
                    double[] pa = point(base, a), pb = point(base, b);
                    look.ax = pa[0]; look.ay = pa[1]; look.bx = pb[0]; look.by = pb[1];
                }
            } else look = adopted(o, page);
            if (look == null) continue;
            boolean skip = false;
            for (EdObj p : look.parts) if (p.locked || seen.contains(p.id)) skip = true;
            if (skip) continue;
            for (EdObj p : look.parts) seen.add(p.id);
            out.add(look);
        }
        return out;
    }

    /** a plain line, an old wavy, swoosh or double underline: read back from its points */
    private static Look adopted(EdObj o, List<EdObj> page) {
        JSONObject d = o.data();
        double[] pts = nums(d, "points");
        double sw = d.optDouble("strokeWidth", 2);
        String colour = d.optString("stroke", "");
        if (!"line".equals(d.optString("kind")) || pts.length < 4 || pts.length % 2 != 0 || sw <= 0 || colour.isEmpty()) return null;
        Look k = new Look();
        k.parts = new ArrayList<>();
        k.parts.add(o);
        k.style = d.optBoolean("dotted") ? "dotted" : d.optBoolean("dash") ? "dashed" : "straight";
        k.height = 1; k.spacing = 1; k.width = sw; k.colour = colour; k.adopted = true; k.id = EdObj.newId();
        double[] a = o.toPage(pts[0], pts[1]), b = o.toPage(pts[pts.length - 2], pts[1]);
        double[] wave = sampledWave(pts);
        double swoosh = wave == null ? sampledSwoosh(pts) : 0;
        if (wave != null) {
            k.style = "wavy";
            k.height = wave[0] / Math.max(2.2, sw * 1.2);
            k.spacing = wave[1] / Math.max(9, sw * 5);
        } else if (swoosh > 0) {
            k.style = "swoosh";
            k.height = swoosh / Math.max(3, sw * 1.6);
        } else if (pts.length == 4) {
            b = o.toPage(pts[2], pts[3]);
            if (!o.group().isEmpty()) {
                // only a double line: other groups are not taken apart
                List<EdObj> group = new ArrayList<>();
                for (EdObj p : page) if (p.group().equals(o.group())) group.add(p);
                if (group.size() != 2) return null;
                EdObj other = group.get(0).id.equals(o.id) ? group.get(1) : group.get(0);
                if (other.data().optJSONObject("ul") != null || !"line".equals(other.data().optString("kind")) || Math.abs(other.x - o.x) >= 0.5 || Math.abs(other.w - o.w) >= 0.5 || nums(other.data(), "points").length != 4) return null;
                k.parts = group;
                k.style = "double";
                k.height = Math.abs(other.y - o.y) / Math.max(3, sw * 1.6);
                double shift = (other.y - o.y) / 2;
                a[1] += shift; b[1] += shift;
            }
        } else return null;
        k.ax = a[0]; k.ay = a[1]; k.bx = b[0]; k.by = b[1];
        return k;
    }

    /** the parts of a look made again: changes go into put (by id), parts no longer needed into gone; returns the new ids */
    static List<String> remake(Look old, Look now, List<EdObj> put, List<String> gone) {
        List<EdObj> parts = new ArrayList<>(old.parts);
        Collections.sort(parts, (p, q) -> Double.compare(p.z, q.z));
        EdObj first = parts.get(0);
        double dx = now.bx - now.ax, dy = now.by - now.ay, length = Math.hypot(dx, dy);
        // made level from the start, then turned to the line's own slant (never upside down)
        double dir = dx < 0 ? -1 : 1, turn = Math.atan2(dy * dir, dx * dir);
        List<Part> shapes = parts(now.style, now.ax, now.ax + dir * length, now.ay, now.width, now.height, now.spacing);
        JSONObject note = note(now.id, now.style, now.height, now.spacing, now.width, shapes.size());
        String group = !first.group().isEmpty() ? first.group() : shapes.size() > 1 ? now.id : null;
        List<String> ids = new ArrayList<>();
        for (int i = 0; i < shapes.size(); i++) {
            EdObj source = i < parts.size() ? parts.get(i) : first;
            Made m = made(shapes.get(i), now.colour, turn, now.ax, now.ay, now.ax, now.ay, now.bx, now.by, note);
            try {
                if (source.data().has("layer")) m.data.put("layer", source.data().get("layer"));
                // see-through as it was set (the marker band has its own)
                if (!old.style.equals("marker") && !now.style.equals("marker") && first.data().has("opacity")) m.data.put("opacity", first.data().get("opacity"));
            } catch (Exception ignored) {}
            EdObj n = source.dup();
            if (i >= parts.size()) n.named(EdObj.newId());
            n.x = m.x; n.y = m.y; n.w = Math.max(2, m.w); n.h = Math.max(2, m.h); n.rot = 0;
            n.z = i < parts.size() ? source.z : parts.get(parts.size() - 1).z + 0.001 * i;
            n.set("x", n.x); n.set("y", n.y); n.set("width", n.w); n.set("height", n.h); n.set("rotation", 0); n.set("z", n.z);
            n.set("data", m.data);
            if (group != null) n.set("groupId", group);
            n.touch();
            put.add(n);
            ids.add(n.id);
        }
        for (int i = shapes.size(); i < parts.size(); i++) gone.add(parts.get(i).id);
        return ids;
    }

    static Look copy(Look l) {
        Look n = new Look();
        n.parts = l.parts; n.id = l.id; n.style = l.style; n.colour = l.colour; n.height = l.height; n.spacing = l.spacing; n.width = l.width;
        n.ax = l.ax; n.ay = l.ay; n.bx = l.bx; n.by = l.by; n.adopted = l.adopted;
        return n;
    }
}
