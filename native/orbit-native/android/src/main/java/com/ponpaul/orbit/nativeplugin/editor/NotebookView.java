package com.ponpaul.orbit.nativeplugin.editor;

import android.annotation.SuppressLint;
import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.RectF;
import android.os.Handler;
import android.os.Looper;
import android.view.GestureDetector;
import android.view.MotionEvent;
import android.view.ScaleGestureDetector;
import android.view.View;
import android.widget.OverScroller;
import com.ponpaul.orbit.nativeplugin.OrbitPdf;
import com.ponpaul.orbit.nativeplugin.ink.Ink;
import java.io.File;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;

/** the notebook's pages in a column: drawing them (paper, template, PDF, ink, the web's pictures of other items),
 *  writing and erasing with the stylus (or a finger), scrolling and zooming — the iPad editor's page area */
@SuppressLint("ViewConstructor")
final class NotebookView extends View {
    interface Listener { void pageChanged(int index); void changed(); void stylusSeen(); }

    final EdConfig cfg;
    final EdModel model;
    Listener listener;
    /** the tool in use: an ink kind, "eraser" or "hand" */
    String tool = "pen";
    /** space the bars take at the top (px): pages scroll under them */
    float topInset = 0;

    private final float density;
    private float fit = 1, zoom = 1, offX, offY;
    private double contentW = 595, contentH = 842;
    static final double GAP = 22;
    private boolean laidOut;
    private int current = -1;

    // the web's pictures of items it draws (text, shapes, pictures, cards…)
    static final class Snap { Bitmap bmp; RectF r; }
    final Map<String, Snap> snaps = new HashMap<>();

    // PDF page images
    private final Map<String, Bitmap> pdf = new LinkedHashMap<String, Bitmap>(8, 0.75f, true) {
        @Override protected boolean removeEldestEntry(Map.Entry<String, Bitmap> e) { return size() > 8; }
    };
    private final Map<String, Double> pdfScale = new HashMap<>();
    private final Set<String> pdfLoading = new HashSet<>();

    // each page's ink, drawn once into a picture (redrawn when it changes or the zoom settles)
    private final Map<String, Bitmap> cache = new LinkedHashMap<String, Bitmap>(6, 0.75f, true) {
        @Override protected boolean removeEldestEntry(Map.Entry<String, Bitmap> e) { if (size() > 5) { e.getValue().recycle(); return true; } return false; }
    };
    private final Map<String, Float> cacheScale = new HashMap<>();
    private final Set<String> dirty = new HashSet<>();

    // writing
    private final Ink.DoubleList live = new Ink.DoubleList(512);
    private EdConfig.Page livePage;
    private Path livePath;
    private boolean drawing, erasing, navigating;
    private double eraseLastX = Double.NaN, eraseLastY;
    private float eraserX = -1, eraserY;
    private int drawPointer = -1;

    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG), line = new Paint(Paint.ANTI_ALIAS_FLAG), shadow = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint bmpPaint = new Paint(Paint.FILTER_BITMAP_FLAG | Paint.ANTI_ALIAS_FLAG);
    private final ScaleGestureDetector scaler;
    private final GestureDetector gestures;
    private final OverScroller scroller;
    private final Handler main = new Handler(Looper.getMainLooper());
    private final Runnable settle = () -> { gesturing = false; invalidate(); };
    private boolean gesturing;

    NotebookView(Context c, EdConfig cfg, EdModel model) {
        super(c);
        this.cfg = cfg;
        this.model = model;
        density = c.getResources().getDisplayMetrics().density;
        setLayerType(LAYER_TYPE_HARDWARE, null);
        scroller = new OverScroller(c);
        scaler = new ScaleGestureDetector(c, new ScaleGestureDetector.SimpleOnScaleGestureListener() {
            @Override public boolean onScale(ScaleGestureDetector d) {
                float nz = Math.max(0.5f, Math.min(5f, zoom * d.getScaleFactor()));
                float k = nz / zoom;
                offX = d.getFocusX() - (d.getFocusX() - offX) * k;
                offY = d.getFocusY() - (d.getFocusY() - offY) * k;
                zoom = nz;
                gesturing = true;
                clamp();
                invalidate();
                return true;
            }
            @Override public void onScaleEnd(ScaleGestureDetector d) { main.removeCallbacks(settle); main.postDelayed(settle, 250); }
        });
        gestures = new GestureDetector(c, new GestureDetector.SimpleOnGestureListener() {
            @Override public boolean onDown(MotionEvent e) { scroller.forceFinished(true); return true; }
            @Override public boolean onScroll(MotionEvent e1, MotionEvent e2, float dx, float dy) {
                offX -= dx; offY -= dy;
                gesturing = true;
                clamp();
                invalidate();
                return true;
            }
            @Override public boolean onFling(MotionEvent e1, MotionEvent e2, float vx, float vy) {
                float[] r = range();
                scroller.fling((int) offX, (int) offY, (int) vx, (int) vy, (int) r[0], (int) r[1], (int) r[2], (int) r[3]);
                postInvalidateOnAnimation();
                return true;
            }
            @Override public boolean onDoubleTap(MotionEvent e) {
                // double-tap: back to fitting the width, or zoom in on that spot
                float nz = zoom > 1.2f ? 1f : 2f, k = nz / zoom;
                offX = e.getX() - (e.getX() - offX) * k;
                offY = e.getY() - (e.getY() - offY) * k;
                zoom = nz;
                clamp();
                invalidate();
                return true;
            }
        });
        model.onChange = () -> { for (EdConfig.Page p : cfg.pages) dirty.add(p.owner); invalidate(); if (listener != null) listener.changed(); };
    }

    // MARK: layout

    void layoutPages() {
        double maxW = 0, y = 0;
        for (EdConfig.Page p : cfg.pages) maxW = Math.max(maxW, p.w);
        for (EdConfig.Page p : cfg.pages) { p.top = y; p.left = (maxW - p.w) / 2; y += p.h + GAP; }
        contentW = Math.max(1, maxW);
        contentH = Math.max(1, y - GAP);
    }

    float scale() { return fit * zoom; }

    @Override protected void onSizeChanged(int w, int h, int ow, int oh) {
        super.onSizeChanged(w, h, ow, oh);
        layoutPages();
        float oldFit = fit;
        // the page fits the width, with a margin like the iPad's (at most a comfortable reading width)
        float margin = 16 * density;
        fit = (float) ((Math.min(w, 1100 * density) - margin * 2) / contentW);
        if (!laidOut) {
            laidOut = true;
            offX = (float) ((w - contentW * scale()) / 2);
            offY = topInset + 12 * density;
            int start = 0;
            if (cfg.startPageId != null) for (int i = 0; i < cfg.pages.size(); i++) if (cfg.pages.get(i).id.equals(cfg.startPageId)) start = i;
            if (start > 0) goTo(start, false);
        } else if (oldFit > 0) {
            offY = (float) (offY * (fit / oldFit));
        }
        clamp();
        dirty.addAll(cache.keySet());
    }

    /** scroll limits: minX, maxX, minY, maxY */
    private float[] range() {
        float s = scale(), w = getWidth(), h = getHeight();
        float cw = (float) (contentW * s), ch = (float) (contentH * s);
        float minX, maxX;
        if (cw <= w) { minX = maxX = (w - cw) / 2; } else { minX = w - cw - 12 * density; maxX = 12 * density; }
        float maxY = topInset + 12 * density, minY = Math.min(maxY, h - ch - 80 * density);
        return new float[]{minX, maxX, minY, maxY};
    }

    private void clamp() {
        float[] r = range();
        offX = Math.max(r[0], Math.min(r[1], offX));
        offY = Math.max(r[2], Math.min(r[3], offY));
    }

    void goTo(int i, boolean animate) {
        if (i < 0 || i >= cfg.pages.size()) return;
        float target = (float) (topInset + 12 * density - cfg.pages.get(i).top * scale());
        if (animate) { scroller.startScroll((int) offX, (int) offY, 0, (int) (target - offY), 350); postInvalidateOnAnimation(); }
        else { offY = target; clamp(); invalidate(); }
    }

    int currentPage() { return Math.max(0, current); }

    /** the page under a point of the screen, and the point on it */
    private EdConfig.Page pageAt(float sx, float sy, double[] out) {
        float s = scale();
        double x = (sx - offX) / s, y = (sy - offY) / s;
        EdConfig.Page best = null;
        double bestD = Double.MAX_VALUE;
        for (EdConfig.Page p : cfg.pages) {
            double dy = y < p.top ? p.top - y : y > p.top + p.h ? y - p.top - p.h : 0;
            if (dy < bestD) { bestD = dy; best = p; }
            if (dy == 0) break;
        }
        if (best != null && out != null) { out[0] = x - best.left; out[1] = y - best.top; }
        return best;
    }

    // MARK: drawing

    @Override public void computeScroll() {
        if (scroller.computeScrollOffset()) {
            offX = scroller.getCurrX(); offY = scroller.getCurrY();
            clamp();
            postInvalidateOnAnimation();
        }
    }

    int paperColor() {
        if ("dark".equals(cfg.paper)) return Color.rgb(28, 29, 33);
        if ("cream".equals(cfg.paper)) return Color.rgb(251, 246, 233);
        return Color.WHITE;
    }

    @Override protected void onDraw(Canvas c) {
        float s = scale();
        int vis = -1;
        float mid = topInset + (getHeight() - topInset) / 3f;
        for (int i = 0; i < cfg.pages.size(); i++) {
            EdConfig.Page p = cfg.pages.get(i);
            float l = (float) (offX + p.left * s), t = (float) (offY + p.top * s), r = (float) (l + p.w * s), b = (float) (t + p.h * s);
            if (vis < 0 && b > mid) vis = i;
            if (b < 0 || t > getHeight()) continue;
            // shadow + paper
            shadow.setColor(Color.argb(cfg.dark ? 70 : 34, 0, 0, 0));
            c.drawRoundRect(l, t + 2 * density, r, b + 3 * density, 2 * density, 2 * density, shadow);
            paint.setStyle(Paint.Style.FILL);
            paint.setColor(paperColor());
            c.drawRect(l, t, r, b, paint);
            c.save();
            c.clipRect(l, t, r, b);
            c.translate(l, t);
            c.scale(s, s);
            drawTemplate(c, p);
            drawPdf(c, p, s);
            c.restore();
            drawInk(c, p, l, t, s);
            if (livePage == p && livePath != null) {
                c.save();
                c.clipRect(l, t, r, b);
                c.translate(l, t);
                c.scale(s, s);
                inkPaint(liveTool(), liveColor(), Ink.preset(liveTool()).opacity);
                c.drawPath(livePath, paint);
                c.restore();
            }
        }
        if (erasing && eraserX >= 0) {
            line.setStyle(Paint.Style.STROKE);
            line.setStrokeWidth(1.2f * density);
            line.setColor(Color.argb(220, 120, 120, 120));
            float rr = (float) (cfg.eraserSize / 2 * density);
            paint.setColor(Color.argb(60, 255, 255, 255));
            c.drawCircle(eraserX, eraserY, rr, paint);
            c.drawCircle(eraserX, eraserY, rr, line);
        }
        if (vis != current && vis >= 0) { current = vis; if (listener != null) listener.pageChanged(vis); }
    }

    private void drawTemplate(Canvas c, EdConfig.Page p) {
        if (!"template".equals(p.kind)) return;
        boolean dark = "dark".equals(cfg.paper) || cfg.invert;
        double w = p.w, h = p.h, step = 24;
        line.setStyle(Paint.Style.STROKE);
        line.setStrokeWidth(0.75f);
        line.setColor(dark ? Color.argb(31, 255, 255, 255) : Color.argb(41, 30, 60, 120));
        switch (p.template) {
            case "lined":
                for (double y = 72; y < h - 24; y += step) c.drawLine(36, (float) y, (float) (w - 36), (float) y, line);
                break;
            case "grid":
                for (double y = step; y < h; y += step) c.drawLine(0, (float) y, (float) w, (float) y, line);
                for (double x = step; x < w; x += step) c.drawLine((float) x, 0, (float) x, (float) h, line);
                break;
            case "dotted":
                paint.setColor(dark ? Color.argb(64, 255, 255, 255) : Color.argb(71, 30, 40, 80));
                for (double x = step; x < w; x += step) for (double y = step; y < h; y += step) c.drawCircle((float) x, (float) y, 0.9f, paint);
                break;
            default:
                break;
        }
    }

    private void drawPdf(Canvas c, EdConfig.Page p, float s) {
        if (!"pdf".equals(p.kind) || p.fileId == null) return;
        String key = p.fileId + ":" + p.index;
        Bitmap b = pdf.get(key);
        // the page at the size it shows (×1.5 for sharpness when zoomed), redrawn when the zoom settles
        double want = Math.min(4, Math.max(1, s * 1.25));
        Double have = pdfScale.get(key);
        if ((b == null || have == null || (!gesturing && Math.abs(have - want) / want > 0.35)) && !pdfLoading.contains(key)) loadPdf(key, p.fileId, p.index, want);
        if (b != null && !b.isRecycled()) c.drawBitmap(b, null, new RectF(0, 0, (float) p.w, (float) p.h), bmpPaint);
    }

    private void loadPdf(String key, String fileId, int index, double scale) {
        pdfLoading.add(key);
        final Context ctx = getContext().getApplicationContext();
        OrbitPdf.QUEUE.execute(() -> {
            Bitmap bmp = null;
            try {
                Object[] r = OrbitPdf.render(ctx, fileId, index, scale);
                bmp = BitmapFactory.decodeFile(((File) r[0]).getPath());
            } catch (Throwable ignored) {}
            final Bitmap out = bmp;
            main.post(() -> {
                pdfLoading.remove(key);
                if (out != null) { pdf.put(key, out); pdfScale.put(key, scale); invalidate(); }
            });
        });
    }

    String liveTool() { return "eraser".equals(tool) || "hand".equals(tool) ? "pen" : tool; }
    String liveColor() { EdConfig.InkOpt o = cfg.ink.get(liveTool()); return o != null ? o.color : "#1d1d1f"; }

    static int parseColor(String hex, double opacity) {
        int col;
        try {
            String h = hex.startsWith("#") ? hex.substring(1) : hex;
            if (h.length() == 3) h = "" + h.charAt(0) + h.charAt(0) + h.charAt(1) + h.charAt(1) + h.charAt(2) + h.charAt(2);
            long v = Long.parseLong(h.length() >= 6 ? h.substring(0, 6) : "1d1d1f", 16);
            int a = h.length() >= 8 ? Integer.parseInt(h.substring(6, 8), 16) : 255;
            col = Color.argb((int) Math.round(a * opacity), (int) (v >> 16) & 255, (int) (v >> 8) & 255, (int) v & 255);
        } catch (Exception e) {
            col = Color.argb((int) Math.round(255 * opacity), 29, 29, 31);
        }
        return col;
    }

    private void inkPaint(String tool, String color, double opacity) {
        paint.setStyle(Paint.Style.FILL);
        // dark paper / inverted notebooks: black ink shows white (like the iPad's Invert)
        String c = color;
        if (("dark".equals(cfg.paper) || cfg.invert) && (c.equalsIgnoreCase("#1d1d1f") || c.equalsIgnoreCase("#000000"))) c = "#f2f2f2";
        paint.setColor(parseColor(c, "pencil".equals(tool) ? Math.min(1, opacity) * 0.88 : opacity));
    }

    /** a page's ink and items: from its picture while zooming, drawn afresh when it changed or the zoom settled */
    private void drawInk(Canvas c, EdConfig.Page p, float l, float t, float s) {
        Bitmap b = cache.get(p.owner);
        Float bs = cacheScale.get(p.owner);
        boolean stale = b == null || dirty.contains(p.owner) || bs == null || (!gesturing && Math.abs(bs - s) / s > 0.02f);
        // a picture never bigger than ~2 screens (very high zoom draws straight)
        boolean tooBig = p.w * s * p.h * s > 12_000_000;
        if (stale && !tooBig && !(gesturing && b != null && !dirty.contains(p.owner))) {
            if (b != null) { cache.remove(p.owner); b.recycle(); }
            int bw = Math.max(1, (int) Math.ceil(p.w * s)), bh = Math.max(1, (int) Math.ceil(p.h * s));
            try {
                b = Bitmap.createBitmap(bw, bh, Bitmap.Config.ARGB_8888);
                Canvas bc = new Canvas(b);
                bc.scale(s, s);
                drawItems(bc, p);
                cache.put(p.owner, b);
                cacheScale.put(p.owner, s);
                dirty.remove(p.owner);
                bs = s;
            } catch (OutOfMemoryError oom) {
                b = null;
                tooBig = true;
            }
        }
        if (b != null && !tooBig && bs != null) {
            c.drawBitmap(b, null, new RectF(l, t, (float) (l + p.w * s), (float) (t + p.h * s)), bmpPaint);
        } else {
            c.save();
            c.clipRect(l, t, (float) (l + p.w * s), (float) (t + p.h * s));
            c.translate(l, t);
            c.scale(s, s);
            drawItems(c, p);
            c.restore();
        }
    }

    private void drawItems(Canvas c, EdConfig.Page p) {
        for (EdObj o : model.on(p.owner)) {
            if (o.isStroke()) {
                c.save();
                c.translate((float) o.x, (float) o.y);
                if (o.rot != 0) c.rotate((float) o.rot, (float) (o.w / 2), (float) (o.h / 2));
                inkPaint(o.tool, o.color, o.opacity);
                c.drawPath(o.path(), paint);
                c.restore();
            } else {
                Snap sn = snaps.get(o.id);
                if (sn != null && sn.bmp != null && !sn.bmp.isRecycled()) c.drawBitmap(sn.bmp, null, sn.r, bmpPaint);
            }
        }
    }

    void setSnaps(Map<String, Snap> add) {
        snaps.putAll(add);
        dirty.addAll(cache.keySet());
        for (EdConfig.Page p : cfg.pages) dirty.add(p.owner);
        invalidate();
    }

    void pagesChanged() {
        layoutPages();
        cache.clear();
        dirty.clear();
        clamp();
        invalidate();
    }

    // MARK: touches

    private boolean drawsWith(MotionEvent e, int i) {
        int t = e.getToolType(i);
        if (t == MotionEvent.TOOL_TYPE_STYLUS || t == MotionEvent.TOOL_TYPE_ERASER) return true;
        if (t == MotionEvent.TOOL_TYPE_MOUSE) return true;
        return "finger-draw".equals(cfg.inputMode);
    }

    @SuppressLint("ClickableViewAccessibility")
    @Override public boolean onTouchEvent(MotionEvent e) {
        int act = e.getActionMasked();
        if (act == MotionEvent.ACTION_DOWN) {
            navigating = false;
            int tt = e.getToolType(0);
            if (tt == MotionEvent.TOOL_TYPE_STYLUS || tt == MotionEvent.TOOL_TYPE_ERASER) { if (listener != null) listener.stylusSeen(); }
            if (!"hand".equals(tool) && drawsWith(e, 0)) {
                boolean eraser = "eraser".equals(tool) || tt == MotionEvent.TOOL_TYPE_ERASER || (e.getButtonState() & MotionEvent.BUTTON_STYLUS_PRIMARY) != 0;
                drawPointer = e.getPointerId(0);
                if (eraser) startErase(e); else startStroke(e);
                return true;
            }
        }
        if (drawing || erasing) {
            if (act == MotionEvent.ACTION_POINTER_DOWN && e.getToolType(e.getActionIndex()) == MotionEvent.TOOL_TYPE_FINGER && drawing && live.size() < 30) {
                // a second finger soon after a finger started: that was a pinch, not writing
                cancelStroke();
                navigating = true;
            } else {
                int i = e.findPointerIndex(drawPointer);
                if (act == MotionEvent.ACTION_MOVE && i >= 0) {
                    if (drawing) moveStroke(e, i); else moveErase(e, i);
                    return true;
                }
                if (act == MotionEvent.ACTION_UP || act == MotionEvent.ACTION_CANCEL || (act == MotionEvent.ACTION_POINTER_UP && e.getPointerId(e.getActionIndex()) == drawPointer)) {
                    if (drawing) { if (act == MotionEvent.ACTION_CANCEL) cancelStroke(); else endStroke(); }
                    else endErase();
                    return true;
                }
                return true;
            }
        }
        navigating = true;
        scaler.onTouchEvent(e);
        if (!scaler.isInProgress()) gestures.onTouchEvent(e);
        if (act == MotionEvent.ACTION_UP || act == MotionEvent.ACTION_CANCEL) { main.removeCallbacks(settle); main.postDelayed(settle, 200); }
        return true;
    }

    private double[] pt = new double[2];

    private double pressureOf(MotionEvent e, int i, int h) {
        float p = h < 0 ? e.getPressure(i) : e.getHistoricalPressure(i, h);
        int t = e.getToolType(i);
        if (t != MotionEvent.TOOL_TYPE_STYLUS && t != MotionEvent.TOOL_TYPE_ERASER) return 0.5;
        return Math.max(0.05, Math.min(1, p));
    }

    private void startStroke(MotionEvent e) {
        livePage = pageAt(e.getX(0), e.getY(0), pt);
        if (livePage == null) return;
        drawing = true;
        live.clear();
        live.add(pt[0], pt[1], pressureOf(e, 0, -1));
        rebuildLive();
    }

    private void moveStroke(MotionEvent e, int i) {
        float s = scale();
        for (int h = 0; h < e.getHistorySize(); h++) addLive((e.getHistoricalX(i, h) - offX) / s, (e.getHistoricalY(i, h) - offY) / s, pressureOf(e, i, h));
        addLive((e.getX(i) - offX) / s, (e.getY(i) - offY) / s, pressureOf(e, i, -1));
        rebuildLive();
    }

    private void addLive(double x, double y, double p) {
        double px = x - livePage.left, py = y - livePage.top;
        int n = live.size();
        if (n >= 3 && Math.hypot(px - live.get(n - 3), py - live.get(n - 2)) < 0.25) return;
        live.add(px, py, p);
    }

    private boolean stylusStroke() { return true; }

    private void rebuildLive() {
        String t = liveTool();
        EdConfig.InkOpt o = cfg.ink.get(t);
        double size = o != null ? o.size : 2;
        double[] pts = live.toArray();
        if (pts.length == 3) pts = new double[]{pts[0], pts[1], pts[2], pts[0] + 0.1, pts[1] + 0.1, pts[2]};
        livePath = EdObj.toPath(Ink.outline(pts, t, size, true, false));
        invalidate();
    }

    private void cancelStroke() {
        drawing = false;
        live.clear();
        livePath = null;
        livePage = null;
        invalidate();
    }

    private void endStroke() {
        drawing = false;
        EdConfig.Page page = livePage;
        double[] raw = live.toArray();
        livePath = null;
        livePage = null;
        if (page == null || raw.length < 3) { invalidate(); return; }
        String t = liveTool();
        EdConfig.InkOpt o = cfg.ink.get(t);
        double size = o != null ? o.size : 2;
        String color = o != null ? o.color : "#1d1d1f";
        boolean stylus = true;
        double[] pts = Ink.smooth(raw, Ink.step(size), 0.4);
        pts = Ink.steadyLiftOff(pts);
        if ("highlighter".equals(t) && cfg.highlighterStraight) {
            double[] st = Ink.straighten(pts, scale() / density);
            if (st != null) pts = st;
        }
        // back to page coordinates
        EdObj s = EdObj.newStroke(page.owner, model.nextZ(page.owner), pts, t, color, size, stylus);
        Map<String, EdObj> ch = new HashMap<>();
        ch.put(s.id, s);
        model.commit(ch);
    }

    // erasing

    private void startErase(MotionEvent e) {
        erasing = true;
        eraseLastX = Double.NaN;
        model.beginGesture();
        moveErase(e, 0);
    }

    private void moveErase(MotionEvent e, int i) {
        eraserX = e.getX(i);
        eraserY = e.getY(i);
        EdConfig.Page p = pageAt(eraserX, eraserY, pt);
        if (p == null) return;
        double r = cfg.eraserSize / 2 * density / scale();
        double x = pt[0], y = pt[1];
        List<double[]> samples = new ArrayList<>();
        if (!Double.isNaN(eraseLastX)) {
            double d = Math.hypot(x - eraseLastX, y - eraseLastY);
            int steps = Math.max(1, (int) Math.ceil(d / (r * 0.6)));
            for (int k = 1; k <= steps; k++) samples.add(new double[]{eraseLastX + (x - eraseLastX) * k / steps, eraseLastY + (y - eraseLastY) * k / steps});
        } else samples.add(new double[]{x, y});
        eraseLastX = x;
        eraseLastY = y;
        Map<String, EdObj> ch = new LinkedHashMap<>();
        for (double[] s : samples) {
            for (EdObj o : new ArrayList<>(model.on(p.owner))) {
                if (o.locked || !o.isStroke() || ch.containsKey(o.id)) continue;
                String only = cfg.eraserOnly;
                boolean marker = "highlighter".equals(o.tool), pencil = "pencil".equals(o.tool);
                if ("shapes".equals(only) || "text".equals(only) || "pictures".equals(only)) continue;
                if ("pen".equals(only) && (marker || pencil) || "highlighter".equals(only) && !marker || "pencil".equals(only) && !pencil) continue;
                if (!o.hit(s[0], s[1], r)) continue;
                if ("partial".equals(cfg.eraserMode)) {
                    ch.put(o.id, null);
                    for (double[] run : split(o, s[0], s[1], r)) { EdObj n = o.piece(run); ch.put(n.id, n); }
                } else ch.put(o.id, null);
            }
            if (!ch.isEmpty()) { model.commit(ch); ch = new LinkedHashMap<>(); }
        }
        invalidate();
    }

    /** the parts of a stroke outside the eraser circle (page coordinates) */
    private static List<double[]> split(EdObj o, double cx, double cy, double r) {
        List<double[]> runs = new ArrayList<>();
        Ink.DoubleList cur = new Ink.DoubleList(64);
        double rr = r + o.size / 2;
        for (int i = 0; i + 2 < o.pts.length; i += 3) {
            double x = o.pts[i] + o.x, y = o.pts[i + 1] + o.y;
            if (Math.hypot(x - cx, y - cy) <= rr) {
                if (cur.size() >= 6) runs.add(cur.toArray());
                cur = new Ink.DoubleList(64);
            } else cur.add(x, y, o.pts[i + 2]);
        }
        if (cur.size() >= 6) runs.add(cur.toArray());
        return runs;
    }

    private void endErase() {
        erasing = false;
        eraserX = -1;
        model.endGesture();
        invalidate();
    }
}
