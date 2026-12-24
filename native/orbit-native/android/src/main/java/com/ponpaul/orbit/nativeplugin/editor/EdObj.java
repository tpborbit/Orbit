package com.ponpaul.orbit.nativeplugin.editor;

import android.graphics.Path;
import android.graphics.RectF;
import com.ponpaul.orbit.nativeplugin.ink.Ink;
import com.ponpaul.orbit.nativeplugin.ink.PF;
import java.security.SecureRandom;
import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.List;
import java.util.Locale;
import java.util.TimeZone;
import org.json.JSONArray;
import org.json.JSONObject;

/** one item of the notebook (the web app's CanvasObject), with the stroke's outline kept ready */
final class EdObj {
    JSONObject j;
    String id, owner, type;
    double x, y, w, h, rot, z;
    boolean locked;
    // strokes
    double[] pts;
    String tool = "pen", color = "#1d1d1f";
    double size = 2, opacity = 1;
    boolean pressure;
    private Path path;
    int version;
    /** what TextDraw laid out last */
    Object drawn;
    /** when it was made (ms), once asked */
    long created;

    static EdObj from(JSONObject o) {
        EdObj e = new EdObj();
        e.j = o;
        e.id = o.optString("id");
        e.owner = o.optString("ownerId");
        e.type = o.optString("type");
        e.x = o.optDouble("x", 0); e.y = o.optDouble("y", 0);
        e.w = o.optDouble("width", 0); e.h = o.optDouble("height", 0);
        e.rot = o.optDouble("rotation", 0); e.z = o.optDouble("z", 0);
        e.locked = o.optBoolean("locked", false);
        if (e.isStroke()) {
            JSONObject d = o.optJSONObject("data");
            if (d != null) {
                e.tool = d.optString("tool", "pen");
                e.color = d.optString("color", "#1d1d1f");
                e.size = d.optDouble("size", 2);
                e.opacity = d.optDouble("opacity", Ink.preset(e.tool).opacity);
                e.pressure = d.optBoolean("pressure", false);
                JSONArray a = d.optJSONArray("points");
                int n = a == null ? 0 : a.length();
                e.pts = new double[n];
                for (int i = 0; i < n; i++) e.pts[i] = a.optDouble(i, 0);
            } else e.pts = new double[0];
        }
        return e;
    }

    boolean isStroke() { return "stroke".equals(type); }

    /** the stroke's outline in its own coordinates */
    Path path() {
        if (path == null && pts != null) {
            double[] p = pts.length == 3 ? new double[]{pts[0], pts[1], pts[2], pts[0] + 0.1, pts[1] + 0.1, pts[2]} : pts;
            path = toPath(Ink.outline(p, tool, size, pressure, true));
        }
        return path;
    }

    /** outline → closed path, with the web's quadratic smoothing (SVG "Q … T") */
    static Path toPath(List<PF.V> v) {
        Path path = new Path();
        int len = v.size();
        if (len == 0) return path;
        if (len < 4) { path.addOval(new RectF((float) v.get(0).x - 0.5f, (float) v.get(0).y - 0.5f, (float) v.get(0).x + 0.5f, (float) v.get(0).y + 0.5f), Path.Direction.CW); return path; }
        path.moveTo((float) v.get(0).x, (float) v.get(0).y);
        double cx = v.get(1).x, cy = v.get(1).y;
        double curX = (v.get(1).x + v.get(2).x) / 2, curY = (v.get(1).y + v.get(2).y) / 2;
        path.quadTo((float) cx, (float) cy, (float) curX, (float) curY);
        for (int i = 2; i < len - 1; i++) {
            double tx = (v.get(i).x + v.get(i + 1).x) / 2, ty = (v.get(i).y + v.get(i + 1).y) / 2;
            cx = 2 * curX - cx; cy = 2 * curY - cy;
            path.quadTo((float) cx, (float) cy, (float) tx, (float) ty);
            curX = tx; curY = ty;
        }
        path.close();
        return path;
    }

    RectF bounds() { return new RectF((float) x, (float) y, (float) (x + w), (float) (y + h)); }

    private static final JSONObject NONE = new JSONObject();
    JSONObject data() { JSONObject d = j.optJSONObject("data"); return d != null ? d : NONE; }
    String layer() { return data().optString("layer", ""); }
    String group() { return j.isNull("groupId") ? "" : j.optString("groupId", ""); }
    JSONObject link() { JSONObject l = j.optJSONObject("link"); return l != null && l.length() > 0 ? l : null; }

    /** items turn about their top-left corner: a point of the item on the page, and back */
    double[] toPage(double lx, double ly) {
        if (rot == 0) return new double[] {x + lx, y + ly};
        double a = Math.toRadians(rot), c = Math.cos(a), s = Math.sin(a);
        return new double[] {x + lx * c - ly * s, y + lx * s + ly * c};
    }
    double[] local(double px, double py) {
        double dx = px - x, dy = py - y;
        if (rot == 0) return new double[] {dx, dy};
        double a = Math.toRadians(-rot), c = Math.cos(a), s = Math.sin(a);
        return new double[] {dx * c - dy * s, dx * s + dy * c};
    }
    /** the upright box round the item as it lies on the page */
    RectF pageBounds() {
        if (rot == 0) return bounds();
        float x0 = Float.MAX_VALUE, y0 = Float.MAX_VALUE, x1 = -Float.MAX_VALUE, y1 = -Float.MAX_VALUE;
        for (double[] q : new double[][] {toPage(0, 0), toPage(w, 0), toPage(w, h), toPage(0, h)}) {
            x0 = Math.min(x0, (float) q[0]); x1 = Math.max(x1, (float) q[0]); y0 = Math.min(y0, (float) q[1]); y1 = Math.max(y1, (float) q[1]);
        }
        return new RectF(x0, y0, x1, y1);
    }

    /** a copy to change (its numbers and data are its own; long lists are shared until replaced) */
    EdObj dup() {
        EdObj n = new EdObj();
        n.id = id; n.owner = owner; n.type = type; n.x = x; n.y = y; n.w = w; n.h = h; n.rot = rot; n.z = z; n.locked = locked;
        n.pts = pts; n.tool = tool; n.color = color; n.size = size; n.opacity = opacity; n.pressure = pressure; n.path = path; n.version = version;
        n.j = shallow(j);
        JSONObject d = j.optJSONObject("data");
        try { if (d != null) n.j.put("data", shallow(d)); } catch (Exception ignored) {}
        return n;
    }
    static JSONObject shallow(JSONObject o) {
        JSONObject n = new JSONObject();
        java.util.Iterator<String> k = o.keys();
        while (k.hasNext()) { String s = k.next(); try { n.put(s, o.opt(s)); } catch (Exception ignored) {} }
        return n;
    }
    interface Edit { void on(JSONObject data) throws Exception; }
    /** a changed copy: new data, new time */
    EdObj with(Edit f) {
        EdObj n = dup();
        try {
            if (n.j.optJSONObject("data") == null) n.j.put("data", new JSONObject());
            f.on(n.j.getJSONObject("data"));
        } catch (Exception ignored) {}
        if (n.isStroke()) { n.color = n.data().optString("color", n.color); n.size = n.data().optDouble("size", n.size); n.opacity = n.data().optDouble("opacity", n.opacity); n.tool = n.data().optString("tool", n.tool); }
        n.touch();
        return n;
    }
    EdObj named(String newId) { id = newId; try { j.put("id", newId); j.put("createdAt", isoNow()); } catch (Exception ignored) {} return this; }
    void setOwner(String o) { owner = o; try { j.put("ownerId", o); } catch (Exception ignored) {} }
    void set(String key, Object v) { try { if (v == null) j.remove(key); else j.put(key, v); if (key.equals("locked")) locked = Boolean.TRUE.equals(v); } catch (Exception ignored) {} }

    /** a point of the page within r of the stroke's line */
    boolean hit(double px, double py, double r) {
        if (pts == null) return false;
        double[] q = local(px, py);
        double lx = q[0], ly = q[1], rr = r + size / 2;
        if (lx < -rr || ly < -rr || lx > w + rr || ly > h + rr) return false;
        for (int i = 0; i + 1 < pts.length; i += 3) {
            if (Math.hypot(pts[i] - lx, pts[i + 1] - ly) <= rr) return true;
            if (i + 4 < pts.length && segDist(lx, ly, pts[i], pts[i + 1], pts[i + 3], pts[i + 4]) <= rr) return true;
        }
        return false;
    }

    static double segDist(double px, double py, double ax, double ay, double bx, double by) {
        double dx = bx - ax, dy = by - ay, l2 = dx * dx + dy * dy;
        double t = l2 == 0 ? 0 : Math.max(0, Math.min(1, ((px - ax) * dx + (py - ay) * dy) / l2));
        return Math.hypot(px - (ax + t * dx), py - (ay + t * dy));
    }

    /** JSON for the web app, with this editor's changes written back */
    JSONObject json() {
        try {
            JSONObject o = new JSONObject(j.toString());
            o.put("x", x); o.put("y", y); o.put("width", w); o.put("height", h); o.put("rotation", rot); o.put("z", z);
            if (isStroke()) {
                JSONObject d = o.optJSONObject("data");
                if (d == null) d = new JSONObject();
                JSONArray a = new JSONArray();
                for (double v : pts) a.put(round(v));
                d.put("points", a);
                d.put("color", color);
                d.put("size", size);
                d.put("opacity", opacity);
                o.put("data", d);
            }
            return o;
        } catch (Exception e) {
            return j;
        }
    }

    static double round(double v) { return Math.round(v * 1000) / 1000.0; }

    static EdObj newStroke(String owner, double z, double[] abs, String tool, String color, double size, boolean pressure) {
        double[][] rel = new double[1][];
        double[] g = Ink.geometry(abs, size, rel);
        try {
            JSONObject o = new JSONObject();
            String now = isoNow();
            o.put("id", newId()); o.put("ownerId", owner); o.put("type", "stroke");
            o.put("x", g[0]); o.put("y", g[1]); o.put("width", g[2]); o.put("height", g[3]);
            o.put("rotation", 0); o.put("z", z); o.put("locked", false);
            JSONObject d = new JSONObject();
            d.put("tool", tool); d.put("color", color); d.put("size", size); d.put("opacity", Ink.preset(tool).opacity);
            JSONArray a = new JSONArray();
            for (double v : rel[0]) a.put(round(v));
            d.put("points", a); d.put("pressure", pressure);
            o.put("data", d);
            o.put("createdAt", now); o.put("updatedAt", now);
            return from(o);
        } catch (Exception e) {
            throw new RuntimeException(e);
        }
    }

    /** a copy with new points (a piece left by the partial eraser) */
    EdObj piece(double[] absPts) {
        EdObj n = newStroke(owner, z, absPts, tool, color, size, pressure);
        try { n.j.getJSONObject("data").put("opacity", opacity); if (!layer().isEmpty()) n.j.getJSONObject("data").put("layer", layer()); } catch (Exception ignored) {}
        n.opacity = opacity;
        return n;
    }

    void touch() {
        try { j.put("updatedAt", isoNow()); } catch (Exception ignored) {}
        version++;
        path = null;
        drawn = null;
    }
    /** a new time only: the stroke's outline is as it was (moved, undone, reordered) */
    void stamp() { Path p = path; touch(); path = p; }
    String updatedAt() { return j.optString("updatedAt", ""); }

    private static final String ALPHABET = "useandom-26T198340PX75pxJACKVERYMINDBUSHWOLF_GQZbfghjklqvwyzrict";
    private static final SecureRandom RNG = new SecureRandom();
    static String newId() {
        StringBuilder b = new StringBuilder();
        for (int i = 0; i < 12; i++) b.append(ALPHABET.charAt(RNG.nextInt(64)));
        return b.toString();
    }
    static String isoNow() {
        SimpleDateFormat f = new SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", Locale.US);
        f.setTimeZone(TimeZone.getTimeZone("UTC"));
        return f.format(new Date());
    }
}
