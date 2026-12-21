package com.ponpaul.orbit.nativeplugin.editor;

import android.content.Context;
import android.graphics.RectF;

import java.util.ArrayList;
import java.util.List;

/** Scratch to erase (on by default, as on iPad): scribble back and forth over ink with any pen and the ink it
 *  crosses is erased, scribble and all. One Undo brings it back. Off: tap the pen again › Scratch to erase. */
final class Scratch {
    private Scratch() {}

    static boolean on(Context c) {
        return c.getSharedPreferences("orbit", Context.MODE_PRIVATE).getBoolean("orbit-scratch-erase", true);
    }

    static void set(Context c, boolean v) {
        c.getSharedPreferences("orbit", Context.MODE_PRIVATE).edit().putBoolean("orbit-scratch-erase", v).apply();
    }

    /** a scribble: 4+ legs going back and forth along one line (any direction), packed tightly.
     *  pts: x, y, pressure triples (page units); zoom: screen pixels per page unit ÷ density */
    static boolean isScribble(double[] pts, double zoom) {
        if (pts.length < 18) return false;
        // even out the points (a few screen points apart) so slow writing doesn't count jitter as turns
        double gap = 3 / Math.max(0.1, zoom);
        List<double[]> path = new ArrayList<>();
        path.add(new double[] { pts[0], pts[1] });
        for (int i = 3; i + 1 < pts.length; i += 3) {
            double[] l = path.get(path.size() - 1);
            if (Math.hypot(pts[i] - l[0], pts[i + 1] - l[1]) >= gap) path.add(new double[] { pts[i], pts[i + 1] });
        }
        if (path.size() < 6) return false;
        double length = 0, minX = Double.MAX_VALUE, maxX = -Double.MAX_VALUE, minY = Double.MAX_VALUE, maxY = -Double.MAX_VALUE;
        for (int k = 0; k < path.size(); k++) {
            double[] p = path.get(k);
            minX = Math.min(minX, p[0]); maxX = Math.max(maxX, p[0]); minY = Math.min(minY, p[1]); maxY = Math.max(maxY, p[1]);
            if (k > 0) length += Math.hypot(p[0] - path.get(k - 1)[0], p[1] - path.get(k - 1)[1]);
        }
        double diag = Math.hypot(maxX - minX, maxY - minY);
        if (diag * zoom <= 12) return false;
        // sharp corners: the line before and after a point run opposite ways (more than ~125°)
        int run = 3;
        List<Integer> cuts = new ArrayList<>();
        cuts.add(0);
        int k = run;
        while (k + run < path.size()) {
            double[] a = path.get(k - run), b = path.get(k), c = path.get(k + run);
            double d1x = b[0] - a[0], d1y = b[1] - a[1], d2x = c[0] - b[0], d2y = c[1] - b[1];
            double l1 = Math.hypot(d1x, d1y), l2 = Math.hypot(d2x, d2y);
            if (l1 > 0.0001 && l2 > 0.0001 && (d1x * d2x + d1y * d2y) / (l1 * l2) < -0.57) { cuts.add(k); k += run; continue; }
            k++;
        }
        cuts.add(path.size() - 1);
        // back and forth along one line: each leg runs opposite to the one before (letters like m or loops don't)
        int back = 0;
        for (int j = 1; j < Math.max(1, cuts.size() - 1); j++) {
            double[] p0 = path.get(cuts.get(j - 1)), p1 = path.get(cuts.get(j)), p2 = path.get(cuts.get(j + 1));
            double ax = p1[0] - p0[0], ay = p1[1] - p0[1], bx = p2[0] - p1[0], by = p2[1] - p1[1];
            double la = Math.hypot(ax, ay), lb = Math.hypot(bx, by);
            if (la > 0.0001 && lb > 0.0001 && (ax * bx + ay * by) / (la * lb) < -0.7) back++;
        }
        return back >= 3 && length >= diag * 2.6;
    }

    /** what a scribble crosses on its page (strokes and drawn shapes, not locked ones) */
    static List<String> targets(EdModel model, double[] pts, String owner, double width) {
        double r = Math.max(2, width / 2);
        List<String> hits = new ArrayList<>();
        List<EdObj> items = new ArrayList<>();
        for (EdObj o : model.on(owner)) if (!o.locked && (o.isStroke() || "shape".equals(o.type))) items.add(o);
        for (int i = 0; i + 1 < pts.length; i += 3) {
            for (EdObj o : items) {
                if (hits.contains(o.id)) continue;
                boolean hit;
                if (o.isStroke()) hit = o.hit(pts[i], pts[i + 1], r);
                else { RectF b = o.bounds(); b.inset((float) -r, (float) -r); hit = b.contains((float) pts[i], (float) pts[i + 1]); }
                if (hit) hits.add(o.id);
            }
        }
        return hits;
    }
}
