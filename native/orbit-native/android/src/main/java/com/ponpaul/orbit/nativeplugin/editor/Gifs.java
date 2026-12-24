package com.ponpaul.orbit.nativeplugin.editor;

import android.graphics.Canvas;
import android.graphics.ImageDecoder;
import android.graphics.Path;
import android.graphics.RectF;
import android.graphics.drawable.AnimatedImageDrawable;
import android.graphics.drawable.Drawable;
import android.os.Build;
import android.os.SystemClock;
import java.nio.ByteBuffer;
import java.util.HashMap;
import java.util.HashSet;
import java.util.Map;
import java.util.Set;
import java.util.function.Consumer;
import org.json.JSONArray;
import org.json.JSONObject;

/** moving pictures on the page: they play over their still while the page rests (Android 9 or newer) */
final class Gifs implements Drawable.Callback {
    /** asks the web app for a picture's own file */
    Consumer<String> ask;
    private final NotebookView v;
    private final Map<String, Drawable> all = new HashMap<>();
    private final Set<String> asked = new HashSet<>();
    private boolean still;
    Gifs(NotebookView v) { this.v = v; }

    /** a file arrived (false: not one of ours) */
    boolean file(String id, byte[] d) {
        if (!asked.contains(id) || all.containsKey(id) || Build.VERSION.SDK_INT < 28) return false;
        new Thread(() -> {
            try {
                Drawable g = ImageDecoder.decodeDrawable(ImageDecoder.createSource(ByteBuffer.wrap(d)), (dec, info, src) -> {
                    int most = Math.max(info.getSize().getWidth(), info.getSize().getHeight());
                    if (most > 900) dec.setTargetSampleSize((int) Math.ceil(most / 900.0));
                });
                v.post(() -> {
                    if (!(g instanceof AnimatedImageDrawable) || !v.isAttachedToWindow()) return;
                    all.put(id, g);
                    g.setCallback(this);
                    if (!still) ((AnimatedImageDrawable) g).start();
                    v.invalidate();
                });
            } catch (Throwable ignored) {}
        }).start();
        return true;
    }

    /** the moving pictures of one page, and what lies above them again */
    void draw(Canvas c, EdConfig.Page p) {
        if (Build.VERSION.SDK_INT < 28 || still) return;
        Set<RectF> over = null;
        for (EdObj o : v.model.on(p.owner)) {
            boolean drawn = false;
            if ("image".equals(o.type) && !v.moving(o.id)) {
                NotebookView.Snap n = v.snaps.get(o.id);
                String id = o.data().optString("fileId");
                if (n != null && n.animated && !id.isEmpty()) {
                    Drawable g = all.get(id);
                    if (g != null) { one(c, o, g); drawn = true; if (over == null) over = new HashSet<>(); over.add(o.pageBounds()); }
                    else if (asked.size() < 24 && asked.add(id) && ask != null) ask.accept(id);
                }
            }
            if (!drawn && over != null && !v.moving(o.id)) for (RectF r : over) if (RectF.intersects(r, o.pageBounds())) { v.drawItem(c, o); break; }
        }
    }
    private void one(Canvas c, EdObj o, Drawable g) {
        JSONObject d = o.data(), cr = d.optJSONObject("crop");
        double nw = d.optDouble("naturalWidth", g.getIntrinsicWidth()), nh = d.optDouble("naturalHeight", g.getIntrinsicHeight());
        double x = cr != null ? cr.optDouble("x") : 0, y = cr != null ? cr.optDouble("y") : 0, w = cr != null ? cr.optDouble("width", nw) : nw, h = cr != null ? cr.optDouble("height", nh) : nh;
        c.save();
        c.translate((float) o.x, (float) o.y);
        c.rotate((float) o.rot);
        c.scale((float) (o.w / w), (float) (o.h / h));
        c.translate((float) -x, (float) -y);
        c.clipRect((float) x, (float) y, (float) (x + w), (float) (y + h));
        JSONArray cl = d.optJSONArray("clip");
        if (cl != null && cl.length() > 5) {
            Path q = new Path();
            for (int i = 0; i + 1 < cl.length(); i += 2) { if (i == 0) q.moveTo((float) cl.optDouble(i), (float) cl.optDouble(i + 1)); else q.lineTo((float) cl.optDouble(i), (float) cl.optDouble(i + 1)); }
            c.clipPath(q);
        }
        g.setBounds(0, 0, (int) Math.round(nw), (int) Math.round(nh));
        g.setAlpha((int) Math.round(255 * Math.max(0, Math.min(1, d.optDouble("opacity", 1)))));
        g.draw(c);
        c.restore();
    }

    /** the notebook closed, or went out of sight */
    void still(boolean on) {
        still = on;
        if (Build.VERSION.SDK_INT >= 28) for (Drawable g : all.values()) if (on) ((AnimatedImageDrawable) g).stop(); else ((AnimatedImageDrawable) g).start();
        if (!on) v.invalidate();
    }

    @Override public void invalidateDrawable(Drawable g) { v.postInvalidateOnAnimation(); }
    @Override public void scheduleDrawable(Drawable g, Runnable r, long when) { v.postDelayed(r, Math.max(0, when - SystemClock.uptimeMillis())); }
    @Override public void unscheduleDrawable(Drawable g, Runnable r) { v.removeCallbacks(r); }
}
