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
    interface Listener { void pageChanged(int index); void changed(); void stylusSeen(); void selection(RectF screen); void textTap(EdConfig.Page page, double x, double y, EdObj existing); }

    final EdConfig cfg;
    final EdModel model;
    Listener listener;
    /** the tool in use: an ink kind, "eraser" or "hand" */
    String tool = "pen";
    /** space the bars take at the top (px): pages scroll under them */
    float topInset = 0;
    /** space the bars take at the bottom (phone) */
    float bottomInset = 0;

    // the laser pointer: a glowing line (or dot) that's never saved and fades after the pen lifts
    private final ArrayList<float[]> laserPts = new ArrayList<>();
    private boolean lasering;
    private long laserUp;
    private final Paint laserPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    static final long LASER_FADE = 700;
    String laserColour() { return getContext().getSharedPreferences("orbit", 0).getString("orbit-laser-colour", "#ff2d55"); }
    String laserLook() { return getContext().getSharedPreferences("orbit", 0).getString("orbit-laser-look", "line"); }
    void setLaser(String colour, String look) {
        android.content.SharedPreferences.Editor ed = getContext().getSharedPreferences("orbit", 0).edit();
        if (colour != null) ed.putString("orbit-laser-colour", colour);
        if (look != null) ed.putString("orbit-laser-look", look);
        ed.apply();
    }
    /** the self-test: how many points the laser shows now */
    int laserShown() { return laserPts.size(); }

    private void drawLaser(Canvas c) {
        if (laserPts.isEmpty()) return;
        float a = 1;
        if (!lasering) {
            a = 1 - (android.os.SystemClock.uptimeMillis() - laserUp) / (float) LASER_FADE;
            if (a <= 0) { laserPts.clear(); return; }
        }
        int col = parseColor(laserColour(), 1);
        laserPaint.setStrokeCap(Paint.Cap.ROUND);
        laserPaint.setStrokeJoin(Paint.Join.ROUND);
        if ("dot".equals(laserLook())) {
            float[] q = laserPts.get(laserPts.size() - 1);
            laserPaint.setStyle(Paint.Style.FILL);
            laserPaint.setColor(col);
            laserPaint.setAlpha((int) (70 * a));
            c.drawCircle(q[0], q[1], 14 * density, laserPaint);
            laserPaint.setAlpha((int) (255 * a));
            c.drawCircle(q[0], q[1], 6 * density, laserPaint);
            laserPaint.setColor(Color.WHITE);
            laserPaint.setAlpha((int) (230 * a));
            c.drawCircle(q[0], q[1], 2.5f * density, laserPaint);
        } else {
            Path path = new Path();
            float[] f = laserPts.get(0);
            path.moveTo(f[0], f[1]);
            for (int i = 1; i < laserPts.size(); i++) {
                float[] p0 = laserPts.get(i - 1), p1 = laserPts.get(i);
                path.quadTo(p0[0], p0[1], (p0[0] + p1[0]) / 2, (p0[1] + p1[1]) / 2);
            }
            float[] l = laserPts.get(laserPts.size() - 1);
            path.lineTo(l[0], l[1]);
            laserPaint.setStyle(Paint.Style.STROKE);
            laserPaint.setColor(col);
            laserPaint.setAlpha((int) (60 * a));
            laserPaint.setStrokeWidth(14 * density);
            c.drawPath(path, laserPaint);
            laserPaint.setAlpha((int) (255 * a));
            laserPaint.setStrokeWidth(4 * density);
            c.drawPath(path, laserPaint);
            laserPaint.setColor(Color.WHITE);
            laserPaint.setAlpha((int) (200 * a));
            laserPaint.setStrokeWidth(1.4f * density);
            c.drawPath(path, laserPaint);
        }
        if (!lasering) postInvalidateOnAnimation();
    }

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

    // the lasso: the loop being drawn, what's selected, and dragging it (move, or one of the 8 dots)
    private final Ink.DoubleList lasso = new Ink.DoubleList(256);
    private boolean lassoing, selDragging;
    final List<String> sel = new ArrayList<>();
    EdConfig.Page selPage;
    private RectF selBox;
    private int selHandle = -1; // -1 move, 0..7 dots: tl, t, tr, r, br, b, bl, l
    private double selSX, selSY;
    private final Map<String, EdObj> selOrig = new HashMap<>();
    // shapes being drawn (page coordinates) and the text box being typed in (hidden while typing)
    private double shX0, shY0, shX1, shY1;
    private boolean shaping;
    String hideId;
    private float tapX, tapY;
    private boolean tapping;
    private RectF selOrigBox;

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
        float margin = (w / density < 600 ? 10 : 16) * density;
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
        float maxY = topInset + 12 * density, minY = Math.min(maxY, h - ch - 80 * density - bottomInset);
        return new float[]{minX, maxX, minY, maxY};
    }

    /** the bars moved: keep the pages inside the new limits */
    void insetsChanged() { if (laidOut) { clamp(); invalidate(); } }

    private void clamp() {
        float[] r = range();
        offX = Math.max(r[0], Math.min(r[1], offX));
        offY = Math.max(r[2], Math.min(r[3], offY));
    }

    void goTo(int i, boolean animate) {
        if (i < 0 || i >= cfg.pages.size()) return;
        // (a fling still going would carry the page away again)
        scroller.forceFinished(true);
        float target = (float) (topInset + 12 * density - cfg.pages.get(i).top * scale());
        if (animate) { scroller.startScroll((int) offX, (int) offY, 0, (int) (target - offY), 350); postInvalidateOnAnimation(); }
        else { offY = target; clamp(); invalidate(); }
    }

    int currentPage() { return Math.max(0, current); }

    /** (self-test) the first page's top is on screen */
    boolean currentPageTopVisible() { computeScroll(); return offY > 0 && offY < getHeight() / 2f; }

    /** the page under a point of the screen, and the point on it */
    /** the page in the middle of the screen, and the middle of what shows of it (page units) */
    EdConfig.Page centrePage(double[] out) {
        EdConfig.Page p = pageAt(getWidth() / 2f, getHeight() / 2f, out);
        if (p == null && !cfg.pages.isEmpty()) {
            p = cfg.pages.get(currentPage());
            out[0] = p.w / 2; out[1] = p.h / 2;
        }
        if (p != null) {
            out[0] = Math.max(p.w * 0.2, Math.min(p.w * 0.8, out[0]));
            out[1] = Math.max(p.h * 0.15, Math.min(p.h * 0.85, out[1]));
        }
        return p;
    }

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
        drawLassoAndSelection(c, s);
        drawLaser(c);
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
            case "cornell": {
                // Cornell notes, the same numbers as src/canvas/cornell.ts: title line y 72, cue column at 30 % of
                // the width, summary line at 80 % of the height (on the 24 pt rule), ruled lines every 24 pt
                double top = 72, cue = Math.round(w * 0.3), sum = 24 * Math.round(h * 0.8 / 24);
                for (double y = top + 24; y < sum; y += step) c.drawLine((float) (cue + 8), (float) y, (float) (w - 24), (float) y, line);
                for (double y = sum + 24; y < h - 24; y += step) c.drawLine(24, (float) y, (float) (w - 24), (float) y, line);
                line.setStrokeWidth(1.25f);
                line.setColor(dark ? Color.argb(71, 255, 255, 255) : Color.argb(97, 30, 60, 120));
                c.drawLine(24, (float) top, (float) (w - 24), (float) top, line);
                c.drawLine((float) cue, (float) top, (float) cue, (float) sum, line);
                c.drawLine(24, (float) sum, (float) (w - 24), (float) sum, line);
                line.setStrokeWidth(0.75f);
                break;
            }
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
                if (o.id.equals(hideId)) continue;
                if (isWashi(o)) { Washi.drawItem(c, o); continue; }
                Snap sn = snaps.get(o.id);
                if (sn != null && sn.bmp != null && !sn.bmp.isRecycled() && !staleSnaps.contains(o.id)) c.drawBitmap(sn.bmp, null, sn.r, bmpPaint);
                else if ("shape".equals(o.type)) drawShape(c, o);
                else if (sn != null && sn.bmp != null && !sn.bmp.isRecycled()) c.drawBitmap(sn.bmp, null, sn.r, bmpPaint);
            }
        }
    }

    static boolean isWashi(EdObj o) {
        if (!"shape".equals(o.type)) return false;
        org.json.JSONObject d = o.j.optJSONObject("data");
        return d != null && "washi".equals(d.optString("kind"));
    }

    /** the washi style chosen in the Tape panel */
    Washi washiStyle() { return new Washi(cfg.shape.optJSONObject("washi")); }
    void setWashiStyle(Washi w) { try { cfg.shape.put("washi", w.json()); } catch (Exception ignored) {} }

    /** a laid washi tape: along the drag at any angle, as wide as chosen (the iPad's addWashi) */
    private void addWashi(EdConfig.Page page, double ax, double ay, double bx, double by) {
        Washi st = washiStyle();
        double dx = bx - ax, dy = by - ay;
        if (Math.hypot(dx, dy) < 12) { dx = 160; dy = 0; }
        double len = Math.hypot(dx, dy);
        double ang = Math.toDegrees(Math.atan2(dy, dx));
        double w = st.width;
        // items turn about their top-left corner: put that corner so the tape's middle line runs from a to b
        double rot = Math.abs(ang) < 2 ? 0 : ang;
        double th = Math.toRadians(rot);
        double ox = ax + Math.sin(th) * w / 2, oy = ay - Math.cos(th) * w / 2;
        try {
            String id = EdObj.newId();
            org.json.JSONObject d = new org.json.JSONObject();
            d.put("kind", "washi"); d.put("stroke", ""); d.put("fill", ""); d.put("strokeWidth", 0); d.put("revealed", false);
            d.put("washi", st.json()); d.put("base", st.top.base); d.put("opacity", st.opacity);
            String png = st.previewPng((float) len, (float) w, id);
            if (png.length() < 400_000) d.put("preview", png);
            org.json.JSONObject o = new org.json.JSONObject();
            String now = EdObj.isoNow();
            o.put("id", id); o.put("ownerId", page.owner); o.put("type", "shape");
            o.put("x", ox); o.put("y", oy); o.put("width", len); o.put("height", w); o.put("rotation", rot);
            o.put("z", model.nextZ(page.owner)); o.put("locked", false); o.put("data", d);
            o.put("createdAt", now); o.put("updatedAt", now);
            EdObj e = EdObj.from(o);
            Map<String, EdObj> ch = new HashMap<>();
            ch.put(e.id, e);
            model.commit(ch);
        } catch (Exception ignored) {}
        invalidate();
    }

    /** items changed here whose picture from the web is now out of date (shapes draw themselves meanwhile) */
    final Set<String> staleSnaps = new HashSet<>();

    /** a small picture of a page (the page sidebar) */
    Bitmap thumb(EdConfig.Page p, int widthPx) {
        float k = (float) (widthPx / p.w);
        int h = Math.max(1, (int) Math.round(p.h * k));
        Bitmap b = Bitmap.createBitmap(widthPx, h, Bitmap.Config.ARGB_8888);
        Canvas c = new Canvas(b);
        c.drawColor(paperColor());
        c.scale(k, k);
        drawTemplate(c, p);
        if ("pdf".equals(p.kind) && p.fileId != null) {
            Bitmap pb = pdf.get(p.fileId + ":" + p.index);
            if (pb != null && !pb.isRecycled()) c.drawBitmap(pb, null, new RectF(0, 0, (float) p.w, (float) p.h), bmpPaint);
            else if (!pdfLoading.contains(p.fileId + ":" + p.index)) loadPdf(p.fileId + ":" + p.index, p.fileId, p.index, 0.5);
        }
        drawItems(c, p);
        return b;
    }

    void setSnaps(Map<String, Snap> add) {
        snaps.putAll(add);
        staleSnaps.removeAll(add.keySet());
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

    // MARK: shapes and text

    static Path shapePath(String kind, double x, double y, double w, double h, double ax, double ay, double bx, double by, double radius) {
        Path p = new Path();
        RectF r = new RectF((float) x, (float) y, (float) (x + w), (float) (y + h));
        switch (kind) {
            case "ellipse": p.addOval(r, Path.Direction.CW); break;
            case "line": p.moveTo((float) ax, (float) ay); p.lineTo((float) bx, (float) by); break;
            case "arrow": {
                p.moveTo((float) ax, (float) ay); p.lineTo((float) bx, (float) by);
                double a = Math.atan2(by - ay, bx - ax), hl = 14;
                p.moveTo((float) (bx - hl * Math.cos(a - 0.45)), (float) (by - hl * Math.sin(a - 0.45)));
                p.lineTo((float) bx, (float) by);
                p.lineTo((float) (bx - hl * Math.cos(a + 0.45)), (float) (by - hl * Math.sin(a + 0.45)));
                break;
            }
            case "triangle": p.moveTo(r.centerX(), r.top); p.lineTo(r.right, r.bottom); p.lineTo(r.left, r.bottom); p.close(); break;
            case "rounded": { float rad = Math.min(r.width(), r.height()) * 0.25f; p.addRoundRect(r, rad, rad, Path.Direction.CW); break; }
            default: { float rad = (float) Math.min(radius, Math.min(w, h) / 2); p.addRoundRect(r, rad, rad, Path.Direction.CW); }
        }
        return p;
    }

    private void finishShape() {
        if (selPage == null) return;
        if ("tape".equals(tool)) { addWashi(selPage, shX0, shY0, shX1, shY1); return; }
        String kind = cfg.shape.optString("kind", "rect");
        boolean isLine = kind.equals("line") || kind.equals("arrow");
        double ax = shX0, ay = shY0, bx = shX1, by = shY1;
        if (Math.hypot(bx - ax, by - ay) * scale() < 8 * density) { bx = ax + 160; by = ay + (isLine ? 0 : 110); }
        double x = Math.min(ax, bx), y = Math.min(ay, by), w = Math.max(2, Math.abs(bx - ax)), h = Math.max(2, Math.abs(by - ay));
        try {
            org.json.JSONObject d = new org.json.JSONObject();
            d.put("kind", kind);
            d.put("stroke", cfg.shape.optString("stroke", "#1d1d1f"));
            d.put("fill", isLine ? "" : cfg.shape.optString("fill", ""));
            d.put("strokeWidth", cfg.shape.optDouble("strokeWidth", 2));
            if (isLine) d.put("points", new org.json.JSONArray(new double[]{ax - x, ay - y, bx - x, by - y}));
            if (kind.equals("rect")) d.put("radius", cfg.shape.optDouble("radius", 6));
            if (kind.equals("rounded")) { d.put("kind", "rect"); d.put("radius", Math.round(Math.min(w, h) * 0.25)); }
            if (kind.equals("triangle")) { d.put("kind", "polygon"); d.put("points", new org.json.JSONArray(new double[]{w / 2, 0, w, h, 0, h})); }
            String ls = cfg.shape.optString("lineStyle", "solid");
            if (!ls.equals("solid")) d.put("dash", ls);
            org.json.JSONObject o = new org.json.JSONObject();
            String now = EdObj.isoNow();
            o.put("id", EdObj.newId()); o.put("ownerId", selPage.owner); o.put("type", "shape");
            o.put("x", x); o.put("y", y); o.put("width", w); o.put("height", h); o.put("rotation", 0);
            o.put("z", model.nextZ(selPage.owner)); o.put("locked", false); o.put("data", d);
            o.put("createdAt", now); o.put("updatedAt", now);
            EdObj e = EdObj.from(o);
            Map<String, EdObj> ch = new HashMap<>();
            ch.put(e.id, e);
            model.commit(ch);
        } catch (Exception ignored) {}
        invalidate();
    }

    /** a shape drawn here until the web's picture of it arrives */
    private void drawShape(Canvas c, EdObj o) {
        org.json.JSONObject d = o.j.optJSONObject("data");
        if (d == null) return;
        String kind = d.optString("kind", "rect");
        if (kind.equals("tape") || kind.equals("washi") || kind.equals("underline")) return;
        c.save();
        c.translate((float) o.x, (float) o.y);
        if (o.rot != 0) c.rotate((float) o.rot, (float) (o.w / 2), (float) (o.h / 2));
        Path p;
        org.json.JSONArray pts = d.optJSONArray("points");
        if (kind.equals("polygon") && pts != null && pts.length() >= 4) {
            p = new Path();
            p.moveTo((float) pts.optDouble(0), (float) pts.optDouble(1));
            for (int i = 2; i + 1 < pts.length(); i += 2) p.lineTo((float) pts.optDouble(i), (float) pts.optDouble(i + 1));
            p.close();
        } else if ((kind.equals("line") || kind.equals("arrow")) && pts != null && pts.length() >= 4) {
            p = shapePath(kind, 0, 0, o.w, o.h, pts.optDouble(0), pts.optDouble(1), pts.optDouble(2), pts.optDouble(3), 0);
        } else p = shapePath(kind, 0, 0, o.w, o.h, 0, 0, o.w, o.h, d.optDouble("radius", 6));
        String fill = d.optString("fill", "");
        if (!fill.isEmpty()) { paint.setStyle(Paint.Style.FILL); paint.setColor(parseColor(fill, 1)); c.drawPath(p, paint); }
        line.setStyle(Paint.Style.STROKE);
        line.setStrokeWidth((float) d.optDouble("strokeWidth", 2));
        line.setColor(parseColor(d.optString("stroke", "#1d1d1f"), 1));
        line.setStrokeCap(Paint.Cap.ROUND);
        line.setStrokeJoin(Paint.Join.ROUND);
        if (d.optDouble("strokeWidth", 2) > 0 && !d.optString("stroke", "").isEmpty()) c.drawPath(p, line);
        c.restore();
    }

    private void textTapAt(float sx, float sy) {
        EdConfig.Page p = pageAt(sx, sy, pt);
        if (p == null || listener == null) return;
        EdObj hit = null;
        List<EdObj> list = model.on(p.owner);
        for (int i = list.size() - 1; i >= 0; i--) {
            EdObj o = list.get(i);
            if ("text".equals(o.type) && !o.locked && o.bounds().contains((float) pt[0], (float) pt[1])) { hit = o; break; }
        }
        listener.textTap(p, pt[0], pt[1], hit);
    }

    /** a point of a page on the screen */
    float[] toScreen(EdConfig.Page p, double x, double y) {
        float s = scale();
        return new float[]{(float) (offX + (p.left + x) * s), (float) (offY + (p.top + y) * s)};
    }

    // MARK: the lasso and the selection frame

    private final Paint dash = new Paint(Paint.ANTI_ALIAS_FLAG);

    private void drawLassoAndSelection(Canvas c, float s) {
        int blue = Color.rgb(41, 120, 255);
        if (shaping && selPage != null) {
            c.save();
            c.translate((float) (offX + selPage.left * s), (float) (offY + selPage.top * s));
            c.scale(s, s);
            if ("tape".equals(tool)) {
                // the tape itself along the drag
                Washi st = washiStyle();
                double len = Math.max(1, Math.hypot(shX1 - shX0, shY1 - shY0));
                c.translate((float) shX0, (float) shY0);
                c.rotate((float) Math.toDegrees(Math.atan2(shY1 - shY0, shX1 - shX0)));
                c.translate(0, (float) (-st.width / 2));
                int a = c.saveLayerAlpha(0, 0, (float) len, (float) st.width, (int) (255 * st.opacity));
                st.draw(c, (float) len, (float) st.width, "preview");
                c.restoreToCount(a);
                c.restore();
            } else {
            String kind = cfg.shape.optString("kind", "rect");
            double x = Math.min(shX0, shX1), y = Math.min(shY0, shY1), w = Math.abs(shX1 - shX0), h = Math.abs(shY1 - shY0);
            line.setStyle(Paint.Style.STROKE);
            line.setStrokeWidth((float) cfg.shape.optDouble("strokeWidth", 2));
            line.setColor(parseColor(cfg.shape.optString("stroke", "#1d1d1f"), 1));
            c.drawPath(shapePath(kind, x, y, w, h, shX0, shY0, shX1, shY1, cfg.shape.optDouble("radius", 6)), line);
            c.restore();
            }
        }
        dash.setStyle(Paint.Style.STROKE);
        dash.setStrokeWidth(1.5f * density);
        dash.setColor(blue);
        dash.setPathEffect(new android.graphics.DashPathEffect(new float[]{6 * density, 4 * density}, 0));
        if (lassoing && lasso.size() >= 6 && selPage != null) {
            Path p = new Path();
            for (int i = 0; i < lasso.size(); i += 3) {
                float x = (float) (offX + (selPage.left + lasso.get(i)) * s), y = (float) (offY + (selPage.top + lasso.get(i + 1)) * s);
                if (i == 0) p.moveTo(x, y); else p.lineTo(x, y);
            }
            c.drawPath(p, dash);
        }
        if (selBox == null || selPage == null || sel.isEmpty()) return;
        RectF r = screenBox();
        c.drawRect(r, dash);
        paint.setStyle(Paint.Style.FILL);
        for (float[] h : handles(r)) {
            paint.setColor(Color.WHITE);
            c.drawCircle(h[0], h[1], 8.5f * density, paint);
            paint.setColor(blue);
            c.drawCircle(h[0], h[1], 6.5f * density, paint);
        }
    }

    RectF screenBox() {
        float s = scale();
        return new RectF((float) (offX + (selPage.left + selBox.left) * s), (float) (offY + (selPage.top + selBox.top) * s),
                (float) (offX + (selPage.left + selBox.right) * s), (float) (offY + (selPage.top + selBox.bottom) * s));
    }

    private static float[][] handles(RectF r) {
        float mx = r.centerX(), my = r.centerY();
        return new float[][]{{r.left, r.top}, {mx, r.top}, {r.right, r.top}, {r.right, my}, {r.right, r.bottom}, {mx, r.bottom}, {r.left, r.bottom}, {r.left, my}};
    }

    void clearSelection() {
        sel.clear();
        selBox = null;
        if (listener != null) listener.selection(null);
        invalidate();
    }

    private void lassoDown(float x, float y) {
        if (selBox != null && selPage != null && !sel.isEmpty()) {
            RectF r = screenBox();
            float[][] hs = handles(r);
            selHandle = -2;
            for (int k = 0; k < 8; k++) if (Math.hypot(x - hs[k][0], y - hs[k][1]) < 22 * density) { selHandle = k; break; }
            RectF in = new RectF(r);
            in.inset(-12 * density, -12 * density);
            if (selHandle == -2 && in.contains(x, y)) selHandle = -1;
            if (selHandle != -2) {
                selDragging = true;
                selSX = x; selSY = y;
                selOrig.clear();
                for (String id : sel) { EdObj o = model.objs.get(id); if (o != null) selOrig.put(id, copy(o)); }
                selOrigBox = new RectF(selBox);
                model.beginGesture();
                if (listener != null) listener.selection(null);
                return;
            }
        }
        clearSelection();
        selPage = pageAt(x, y, pt);
        if (selPage == null) return;
        lassoing = true;
        lasso.clear();
        lasso.add(pt[0], pt[1], 0);
    }

    static EdObj copy(EdObj o) {
        try { return EdObj.from(new org.json.JSONObject(o.json().toString())); } catch (Exception e) { return o; }
    }

    private void lassoMove(float x, float y) {
        float s = scale();
        if (lassoing && selPage != null) {
            lasso.add((x - offX) / s - selPage.left, (y - offY) / s - selPage.top, 0);
            invalidate();
            return;
        }
        if (!selDragging) return;
        double dx = (x - selSX) / s, dy = (y - selSY) / s;
        RectF b = new RectF(selOrigBox);
        if (selHandle == -1) b.offset((float) dx, (float) dy);
        else {
            boolean l = selHandle == 0 || selHandle == 6 || selHandle == 7, r = selHandle == 2 || selHandle == 3 || selHandle == 4;
            boolean t = selHandle == 0 || selHandle == 1 || selHandle == 2, bo = selHandle == 4 || selHandle == 5 || selHandle == 6;
            if (l) b.left = Math.min(b.right - 8, b.left + (float) dx);
            if (r) b.right = Math.max(b.left + 8, b.right + (float) dx);
            if (t) b.top = Math.min(b.bottom - 8, b.top + (float) dy);
            if (bo) b.bottom = Math.max(b.top + 8, b.bottom + (float) dy);
        }
        Map<String, EdObj> ch = new LinkedHashMap<>();
        double sx = selOrigBox.width() > 0 ? b.width() / selOrigBox.width() : 1, sy = selOrigBox.height() > 0 ? b.height() / selOrigBox.height() : 1;
        for (Map.Entry<String, EdObj> en : selOrig.entrySet()) {
            EdObj o = copy(en.getValue());
            o.x = b.left + (en.getValue().x - selOrigBox.left) * sx;
            o.y = b.top + (en.getValue().y - selOrigBox.top) * sy;
            o.w = en.getValue().w * sx;
            o.h = en.getValue().h * sy;
            if (o.isStroke() && (sx != 1 || sy != 1)) {
                double[] p = en.getValue().pts.clone();
                for (int i = 0; i + 1 < p.length; i += 3) { p[i] *= sx; p[i + 1] *= sy; }
                o.pts = p;
            }
            o.touch();
            ch.put(o.id, o);
            // the web's picture of the item moves with it until it draws it again
            Snap sn = snaps.get(o.id);
            Snap so = snapOrig.get(o.id);
            if (sn != null) {
                if (so == null) { so = new Snap(); so.r = new RectF(sn.r); so.bmp = sn.bmp; snapOrig.put(o.id, so); }
                sn.r = new RectF((float) (b.left + (so.r.left - selOrigBox.left) * sx), (float) (b.top + (so.r.top - selOrigBox.top) * sy),
                        (float) (b.left + (so.r.right - selOrigBox.left) * sx), (float) (b.top + (so.r.bottom - selOrigBox.top) * sy));
            }
        }
        model.commit(ch);
        selBox = b;
        invalidate();
    }
    private final Map<String, Snap> snapOrig = new HashMap<>();

    private void lassoUp() {
        if (selDragging) {
            selDragging = false;
            snapOrig.clear();
            model.endGesture();
            if (listener != null && selBox != null) listener.selection(screenBox());
            return;
        }
        if (!lassoing || selPage == null) return;
        lassoing = false;
        double[] poly = lasso.toArray();
        lasso.clear();
        sel.clear();
        RectF box = null;
        for (EdObj o : model.on(selPage.owner)) {
            if (o.locked) continue;
            boolean in;
            if (o.isStroke()) {
                int inside = 0, n = 0;
                for (int i = 0; i + 1 < o.pts.length; i += 3) { n++; if (inPoly(poly, o.pts[i] + o.x, o.pts[i + 1] + o.y)) inside++; }
                in = n > 0 && inside * 2 >= n;
            } else in = inPoly(poly, o.x + o.w / 2, o.y + o.h / 2);
            if (!in) continue;
            sel.add(o.id);
            RectF b = o.bounds();
            if (box == null) box = b; else box.union(b);
        }
        selBox = box;
        if (listener != null) listener.selection(box == null ? null : screenBox());
        invalidate();
    }

    static boolean inPoly(double[] p, double x, double y) {
        boolean c = false;
        int n = p.length / 3;
        for (int i = 0, j = n - 1; i < n; j = i++) {
            double xi = p[i * 3], yi = p[i * 3 + 1], xj = p[j * 3], yj = p[j * 3 + 1];
            if ((yi > y) != (yj > y) && x < (xj - xi) * (y - yi) / (yj - yi + 1e-9) + xi) c = !c;
        }
        return c;
    }

    void deleteSelection() {
        Map<String, EdObj> ch = new LinkedHashMap<>();
        for (String id : sel) ch.put(id, null);
        model.commit(ch);
        clearSelection();
    }

    void duplicateSelection() {
        Map<String, EdObj> ch = new LinkedHashMap<>();
        List<String> next = new ArrayList<>();
        double z = selPage != null ? model.nextZ(selPage.owner) : 1;
        for (String id : sel) {
            EdObj o = model.objs.get(id);
            if (o == null) continue;
            EdObj n = copy(o);
            n.id = EdObj.newId();
            try { n.j.put("id", n.id); n.j.put("createdAt", EdObj.isoNow()); } catch (Exception ignored) {}
            n.x += 20; n.y += 20; n.z = z++;
            n.touch();
            ch.put(n.id, n);
            next.add(n.id);
        }
        model.commit(ch);
        sel.clear();
        sel.addAll(next);
        if (selBox != null) selBox.offset(20, 20);
        if (listener != null && selBox != null) listener.selection(screenBox());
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
            if ("lasso".equals(tool) && (drawsWith(e, 0) || e.getToolType(0) == MotionEvent.TOOL_TYPE_FINGER) && e.getPointerCount() == 1) {
                drawPointer = e.getPointerId(0);
                lassoDown(e.getX(0), e.getY(0));
                return true;
            }
            if ("laser".equals(tool) && drawsWith(e, 0)) {
                drawPointer = e.getPointerId(0);
                lasering = true;
                laserPts.clear();
                laserPts.add(new float[] { e.getX(0), e.getY(0) });
                invalidate();
                return true;
            }
            if ("text".equals(tool) && e.getPointerCount() == 1) {
                tapping = true;
                tapX = e.getX(); tapY = e.getY();
                drawPointer = e.getPointerId(0);
                return true;
            }
            if (("shape".equals(tool) || "tape".equals(tool)) && drawsWith(e, 0)) {
                drawPointer = e.getPointerId(0);
                selPage = pageAt(e.getX(0), e.getY(0), pt);
                if (selPage != null) { shaping = true; shX0 = shX1 = pt[0]; shY0 = shY1 = pt[1]; }
                return true;
            }
            if (!"hand".equals(tool) && drawsWith(e, 0)) {
                boolean eraser = "eraser".equals(tool) || tt == MotionEvent.TOOL_TYPE_ERASER || (e.getButtonState() & MotionEvent.BUTTON_STYLUS_PRIMARY) != 0;
                drawPointer = e.getPointerId(0);
                if (eraser) startErase(e); else startStroke(e);
                return true;
            }
        }
        if (lasering) {
            int i = e.findPointerIndex(drawPointer);
            if (act == MotionEvent.ACTION_MOVE && i >= 0) {
                for (int h = 0; h < e.getHistorySize(); h++) laserPts.add(new float[] { e.getHistoricalX(i, h), e.getHistoricalY(i, h) });
                laserPts.add(new float[] { e.getX(i), e.getY(i) });
                // a long line keeps only its last part
                while (laserPts.size() > 600) laserPts.remove(0);
                invalidate();
                return true;
            }
            if (act == MotionEvent.ACTION_UP || act == MotionEvent.ACTION_CANCEL || (act == MotionEvent.ACTION_POINTER_UP && e.getPointerId(e.getActionIndex()) == drawPointer)) {
                lasering = false;
                laserUp = android.os.SystemClock.uptimeMillis();
                invalidate();
                return true;
            }
            return true;
        }
        if (tapping) {
            if (act == MotionEvent.ACTION_MOVE && Math.hypot(e.getX() - tapX, e.getY() - tapY) > 12 * density) { tapping = false; navigating = true; }
            else if (act == MotionEvent.ACTION_UP) { tapping = false; textTapAt(tapX, tapY); return true; }
            else if (act == MotionEvent.ACTION_POINTER_DOWN || act == MotionEvent.ACTION_CANCEL) tapping = false;
            else return true;
        }
        if (shaping) {
            int i = e.findPointerIndex(drawPointer);
            if (act == MotionEvent.ACTION_MOVE && i >= 0 && selPage != null) {
                float s = scale();
                shX1 = (e.getX(i) - offX) / s - selPage.left;
                shY1 = (e.getY(i) - offY) / s - selPage.top;
                invalidate();
                return true;
            }
            if (act == MotionEvent.ACTION_UP) { shaping = false; finishShape(); return true; }
            if (act == MotionEvent.ACTION_CANCEL || act == MotionEvent.ACTION_POINTER_DOWN) { shaping = false; invalidate(); }
            else return true;
        }
        if (lassoing || selDragging) {
            int i = e.findPointerIndex(drawPointer);
            if (act == MotionEvent.ACTION_MOVE && i >= 0) { lassoMove(e.getX(i), e.getY(i)); return true; }
            if (act == MotionEvent.ACTION_UP || act == MotionEvent.ACTION_CANCEL) { lassoUp(); return true; }
            if (act == MotionEvent.ACTION_POINTER_DOWN) { lassoing = false; selDragging = false; lasso.clear(); invalidate(); }
            else return true;
        }
        if (drawing || erasing) {
            int di = e.findPointerIndex(drawPointer);
            boolean penDrawing = di >= 0 && (e.getToolType(di) == MotionEvent.TOOL_TYPE_STYLUS || e.getToolType(di) == MotionEvent.TOOL_TYPE_ERASER);
            if (act == MotionEvent.ACTION_POINTER_DOWN && penDrawing && e.getToolType(e.getActionIndex()) == MotionEvent.TOOL_TYPE_FINGER) {
                // a palm or finger touching while the S Pen writes: ignored (the pen keeps writing)
                return true;
            }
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
        // palm first, then the S Pen: the pen writes (the palm's scroll stops)
        if (act == MotionEvent.ACTION_POINTER_DOWN && !drawing && !erasing) {
            int ai = e.getActionIndex();
            int tt = e.getToolType(ai);
            boolean pen = tt == MotionEvent.TOOL_TYPE_STYLUS || tt == MotionEvent.TOOL_TYPE_ERASER;
            if (pen && (cfg.isInk(tool) || "eraser".equals(tool))) {
                scroller.forceFinished(true);
                drawPointer = e.getPointerId(ai);
                boolean eraser = "eraser".equals(tool) || tt == MotionEvent.TOOL_TYPE_ERASER;
                if (eraser) { erasing = true; eraseLastX = Double.NaN; model.beginGesture(); moveErase(e, ai); }
                else startStroke(e, ai);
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

    private void startStroke(MotionEvent e) { startStroke(e, 0); }
    private void startStroke(MotionEvent e, int i) {
        livePage = pageAt(e.getX(i), e.getY(i), pt);
        if (livePage == null) return;
        drawing = true;
        live.clear();
        live.add(pt[0], pt[1], pressureOf(e, i, -1));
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

    /** scratch-outs so far (the self-test counts them) */
    int scratched;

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
        // a scribble over ink: that ink is erased (scribble and all), one undo step
        if (Scratch.on(getContext()) && Scratch.isScribble(pts, scale() / density)) {
            java.util.List<String> hits = Scratch.targets(model, pts, page.owner, size);
            if (!hits.isEmpty()) {
                Map<String, EdObj> gone = new HashMap<>();
                for (String id : hits) gone.put(id, null);
                model.commit(gone);
                performHapticFeedback(android.view.HapticFeedbackConstants.CONTEXT_CLICK);
                scratched++;
                invalidate();
                return;
            }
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
