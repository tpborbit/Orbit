package com.ponpaul.orbit.nativeplugin.editor;

import android.annotation.SuppressLint;
import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.ColorMatrix;
import android.graphics.ColorMatrixColorFilter;
import android.graphics.Matrix;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.PorterDuff;
import android.graphics.RectF;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.view.GestureDetector;
import android.view.HapticFeedbackConstants;
import android.view.MotionEvent;
import android.view.ScaleGestureDetector;
import android.view.View;
import android.widget.OverScroller;
import com.ponpaul.orbit.nativeplugin.OrbitPdf;
import com.ponpaul.orbit.nativeplugin.ink.Ink;
import java.io.File;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import org.json.JSONArray;
import org.json.JSONObject;

/** the notebook's pages in a column: drawing them (paper, template, PDF, ink, shapes, text, the web's pictures of the
 *  rest), writing and erasing with the stylus (or a finger), selecting, scrolling and zooming — the iPad's page area */
@SuppressLint("ViewConstructor")
final class NotebookView extends View {
    interface Listener {
        void pageChanged(int index);
        void changed();
        void stylusSeen();
        /** the selection's box on screen (null: nothing selected, or it's being moved) */
        void selection(RectF screen);
        /** the S Pen's button clicked while hovering (once or twice), at this point of the view */
        default void penButton(int clicks, float x, float y) {}
        /** a finger swiped in from the left edge */
        default void edgeSwipe() {}
        /** an area circled with nothing of yours in it (page units) */
        default void area(EdConfig.Page p, RectF box) {}
        void textTap(EdConfig.Page page, double x, double y, EdObj existing);
        /** held still with a finger: the item there (or null), page and screen place */
        void longPress(EdConfig.Page page, double x, double y, EdObj hit, float sx, float sy);
        void send(String cmd, Object... kv);
        void openLink(JSONObject link);
        /** a link of the PDF itself at a place, or null */
        JSONObject linkAt(EdConfig.Page p, double x, double y);
        void openItem(EdObj o);
        void message(String s);
        void moved();
    }
    /** drawn and touched before the page: the ruler, chosen PDF text… */
    interface Overlay { boolean touch(MotionEvent e); void draw(Canvas c); }

    final EdConfig cfg;
    final EdModel model;
    Listener listener;
    final List<Overlay> overlays = new ArrayList<>();
    Ruler ruler;
    /** the tool in use: an ink kind, eraser, hand, lasso, laser, text, shape, underline, tape, connector */
    String tool = "pen";
    /** space the bars take (px): pages scroll under them */
    float topInset = 0, bottomInset = 0, leftInset = 0, rightInset = 0;

    // the laser pointer: a glowing line (or dot) that's never saved and fades after the pen lifts
    private final ArrayList<float[]> laserPts = new ArrayList<>();
    private boolean lasering;
    private long laserUp;
    private final Paint laserPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    static final long LASER_FADE = 700;
    private android.content.SharedPreferences look() { return getContext().getSharedPreferences("orbit", 0); }
    String laserColour() { return look().getString("orbit-laser-colour", "#ff2d55"); }
    /** dot (the red laser) · pointer (an arrow) · spotlight (dims everything but a circle) */
    String laserLook() { String k = look().getString("orbit-laser-look", "dot"); return k.equals("line") ? "dot" : k; }
    /** how thick the dot and its trail are (×), how long the trail lasts (s), the spotlight's darkness and circle */
    float laserNumber(String key, float def) { return look().getFloat("orbit-" + key, def); }
    void laserNumber(String key, double v) { look().edit().putFloat("orbit-" + key, (float) v).apply(); invalidate(); }
    String pointerColour() { return look().getString("orbit-pointer-colour", "grey"); }
    void setPointerColour(String c) { look().edit().putString("orbit-pointer-colour", c).apply(); }
    /** the pointer arrow's colour (for the bar's dot) */
    String pointerHex() {
        String c = pointerColour();
        if (c.equals("white")) return "#ffffff";
        EdConfig.InkOpt o = cfg.ink.get(cfg.penType);
        return c.equals("pen") ? o != null ? o.color : "#1d3a8a" : "#5e6b70";
    }
    String laserMode() { org.json.JSONObject l = cfg.options.optJSONObject("laser"); return l != null ? l.optString("mode", "fade") : "fade"; }
    void setLaser(String colour, String look) {
        android.content.SharedPreferences.Editor ed = look().edit();
        if (colour != null) ed.putString("orbit-laser-colour", colour);
        if (look != null) ed.putString("orbit-laser-look", look);
        ed.apply();
        invalidate();
    }
    /** one point of the laser: where, when, and whether a new line starts there */
    private void laserPoint(float x, float y, boolean start) { laserPts.add(new float[] {x, y, android.os.SystemClock.uptimeMillis() - LASER_T0, start ? 1 : 0}); }
    private static final long LASER_T0 = android.os.SystemClock.uptimeMillis();
    /** the self-test: how many points the laser shows now */
    int laserShown() { return laserPts.size(); }

    void clearLaser() { laserPts.clear(); invalidate(); }
    private void drawLaser(Canvas c) {
        if (laserPts.isEmpty()) return;
        String look = laserLook();
        float[] tip = laserPts.get(laserPts.size() - 1);
        long gone = android.os.SystemClock.uptimeMillis() - laserUp;
        if (look.equals("spotlight") || look.equals("pointer")) {
            // they linger a moment after the pen lifts, then fade
            float wait = look.equals("spotlight") ? 800 : 600, fade = look.equals("spotlight") ? 400 : 350;
            float a = lasering ? 1 : Math.min(1, 1 - (gone - wait) / fade);
            if (a <= 0) { laserPts.clear(); return; }
            if (look.equals("spotlight")) {
                float r = Math.min(getWidth(), getHeight()) * laserNumber("spotlight-size", 0.16f);
                Path dim = new Path();
                dim.setFillType(Path.FillType.EVEN_ODD);
                dim.addRect(0, 0, getWidth(), getHeight(), Path.Direction.CW);
                dim.addCircle(tip[0], tip[1], r, Path.Direction.CW);
                laserPaint.setStyle(Paint.Style.FILL);
                laserPaint.setColor(Color.BLACK);
                laserPaint.setAlpha((int) (255 * laserNumber("spotlight-dark", 0.55f) * a));
                c.drawPath(dim, laserPaint);
            } else drawPointer(c, tip[0] - 2 * density, tip[1] - 2 * density, a);
            if (!lasering) postInvalidateOnAnimation();
            return;
        }
        boolean stay = "stay".equals(laserMode());
        float size = laserNumber("laser-size", 1), trail = laserNumber("laser-trail", 0.7f) * 1000, now = android.os.SystemClock.uptimeMillis() - LASER_T0;
        int from = 0;
        if (!stay) while (from < laserPts.size() && now - laserPts.get(from)[2] > trail) from++;
        int col = parseColor(laserColour(), 1);
        Path path = new Path();
        for (int i = from; i < laserPts.size(); i++) {
            float[] q = laserPts.get(i);
            if (i == from || q[3] == 1) path.moveTo(q[0], q[1]);
            else { float[] p0 = laserPts.get(i - 1); path.quadTo(p0[0], p0[1], (p0[0] + q[0]) / 2, (p0[1] + q[1]) / 2); }
        }
        laserPaint.setStrokeCap(Paint.Cap.ROUND);
        laserPaint.setStrokeJoin(Paint.Join.ROUND);
        if (laserPts.size() - from > 1) {
            laserPaint.setStyle(Paint.Style.STROKE);
            laserPaint.setColor(col); laserPaint.setAlpha(60); laserPaint.setStrokeWidth(14 * density * size); c.drawPath(path, laserPaint);
            laserPaint.setAlpha(255); laserPaint.setStrokeWidth(4 * density * size); c.drawPath(path, laserPaint);
            laserPaint.setColor(Color.WHITE); laserPaint.setAlpha(200); laserPaint.setStrokeWidth(1.4f * density * size); c.drawPath(path, laserPaint);
        }
        // the dot itself, while the pen is down
        if (lasering) {
            laserPaint.setStyle(Paint.Style.FILL);
            laserPaint.setColor(col); laserPaint.setAlpha(70); c.drawCircle(tip[0], tip[1], 13 * density * size, laserPaint);
            laserPaint.setAlpha(255); c.drawCircle(tip[0], tip[1], 6 * density * size, laserPaint);
            laserPaint.setColor(Color.WHITE); laserPaint.setAlpha(230); c.drawCircle(tip[0], tip[1], 2.5f * density * size, laserPaint);
        }
        if (!stay) {
            if (from >= laserPts.size() && !lasering) laserPts.clear();
            else postInvalidateOnAnimation();
        }
    }

    /** the soft arrow with a white edge */
    private void drawPointer(Canvas c, float x, float y, float a) {
        Path p = new Path();
        float d = density;
        p.moveTo(x, y); p.lineTo(x + 30 * d, y + 21 * d); p.lineTo(x + 16 * d, y + 24 * d); p.lineTo(x + 8 * d, y + 37 * d); p.close();
        String which = pointerColour();
        laserPaint.setStrokeJoin(Paint.Join.ROUND);
        laserPaint.setStyle(Paint.Style.FILL);
        laserPaint.setColor(which.equals("grey") ? Color.rgb(94, 107, 112) : parseColor(pointerHex(), 1));
        laserPaint.setAlpha((int) (255 * a));
        laserPaint.setShadowLayer(3 * d, 0, 2 * d, Color.argb((int) (90 * a), 0, 0, 0));
        c.drawPath(p, laserPaint);
        laserPaint.clearShadowLayer();
        laserPaint.setStyle(Paint.Style.STROKE);
        laserPaint.setStrokeWidth(2.5f * d);
        laserPaint.setColor(which.equals("white") ? Color.rgb(64, 64, 64) : Color.WHITE);
        laserPaint.setAlpha((int) (255 * a));
        c.drawPath(p, laserPaint);
    }

    final float density;
    private float fit = 1, zoom = 1, offX, offY;
    private double contentW = 595, contentH = 842;
    static final double GAP = 22;
    private boolean laidOut;
    private int current = -1;

    /** the web's picture of an item it draws, and how the item lay when it was made (it follows the item till a new one comes) */
    static final class Snap { Bitmap bmp; RectF r; String at = ""; double x, y, w, h, rot; boolean placed, animated; }
    final Map<String, Snap> snaps = new HashMap<>();
    final Gifs gifs = new Gifs(this);
    boolean moving(String id) { return lifted.containsKey(id) || id.equals(hideId) || waitingInk.contains(id); }

    // PDF page images (at most ~140 MB of them)
    private final LinkedHashMap<String, Bitmap> pdf = new LinkedHashMap<>(8, 0.75f, true);
    private final Map<String, Double> pdfScale = new HashMap<>();
    private final Set<String> pdfLoading = new HashSet<>();

    /** a page's items drawn once into a picture; a change redraws only the part it touches */
    private static final class Cache { Bitmap b; float s; Canvas c; }
    private final LinkedHashMap<String, Cache> cache = new LinkedHashMap<>(6, 0.75f, true);
    private final Set<String> dirty = new HashSet<>();
    /** zoomed in far: the part on screen, sharp */
    private Bitmap near;
    private float nearX, nearY, nearS = -1;
    private boolean nearDirty = true;

    // writing
    private final Ink.DoubleList live = new Ink.DoubleList(512);
    private EdConfig.Page livePage;
    private Path livePath;
    private boolean drawing, erasing;
    private double eraseLastX = Double.NaN, eraseLastY, steadyX, steadyY;
    private float eraserX = -1, eraserY;
    private int drawPointer = -1;
    // held still at the end of a stroke: the clean shape it becomes
    private Shapes.Found held;
    private double[] heldBase, heldGrab;
    private double heldTurn;
    private float holdX, holdY;
    private final Runnable hold = this::recogniseHeld;

    // selecting: the loop (or box) being drawn, what's selected, and moving it
    private final Ink.DoubleList lasso = new Ink.DoubleList(256);
    private boolean lassoing, selDragging;
    final List<String> sel = new ArrayList<>();
    EdConfig.Page selPage;
    private RectF selBox;
    static final int MOVE = -1, ROTATE = 8;
    private int selHandle = MOVE; // 0..7 dots: tl, t, tr, r, br, b, bl, l · 8 the turning handle
    private double selSX, selSY;
    private float selTurn, downX, downY;
    private boolean selMoved;
    private final Map<String, EdObj> selOrig = new HashMap<>();
    private RectF selOrigBox;
    /** the selected items while they're dragged (stored when you let go) */
    final Map<String, EdObj> lifted = new LinkedHashMap<>();

    // shapes being drawn (page coordinates) and the text box being typed in (hidden while typing)
    private double shX0, shY0, shX1, shY1;
    private boolean shaping;
    String hideId;
    /** text boxes waiting for their ink: hidden while the ink shown as they were typed stays up */
    final java.util.Set<String> waitingInk = new java.util.HashSet<>();
    private float tapX, tapY;
    private boolean tapping;
    /** the connector tool: the first item tapped */
    String connectFrom;

    // recordings: ink written after this moment is faint (0 = not playing)
    long playAt;
    // search: what was found on each page, and the one shown
    final Map<String, List<RectF>> marks = new HashMap<>();
    RectF markNow;
    String markPage;
    /** Hide a colour: covered colours, and the covers tapped open */
    final Set<String> quiz = new HashSet<>();
    final Set<String> quizOpen = new HashSet<>();

    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG), line = new Paint(Paint.ANTI_ALIAS_FLAG), shadow = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint bmpPaint = new Paint(Paint.FILTER_BITMAP_FLAG | Paint.ANTI_ALIAS_FLAG), pdfPaint = new Paint(Paint.FILTER_BITMAP_FLAG);
    private final ScaleGestureDetector scaler;
    private final GestureDetector gestures;
    private final OverScroller scroller;
    private final Handler main = new Handler(Looper.getMainLooper());
    private final Runnable settle = () -> { gesturing = false; invalidate(); if (listener != null) listener.moved(); };
    private boolean gesturing;
    // two or three fingers tapped at once: undo, redo
    private int fingers;
    private long fingersAt;
    private boolean fingersMoved;
    private final float[] fingerX = new float[1], fingerY = new float[1];

    NotebookView(Context c, EdConfig cfg, EdModel model) {
        super(c);
        this.cfg = cfg;
        this.model = model;
        density = c.getResources().getDisplayMetrics().density;
        TextDraw.loadFonts(c);
        Shapes.darkPaper = "dark".equals(cfg.paper);
        setLayerType(LAYER_TYPE_HARDWARE, null);
        setFocusable(true);
        setFocusableInTouchMode(true);
        if (android.os.Build.VERSION.SDK_INT >= 26) setDefaultFocusHighlightEnabled(false);
        scroller = new OverScroller(c);
        scaler = new ScaleGestureDetector(c, new ScaleGestureDetector.SimpleOnScaleGestureListener() {
            @Override public boolean onScale(ScaleGestureDetector d) {
                zoomTo(zoom * d.getScaleFactor(), d.getFocusX(), d.getFocusY());
                gesturing = true;
                return true;
            }
            @Override public void onScaleEnd(ScaleGestureDetector d) { later(); }
        });
        gestures = new GestureDetector(c, new GestureDetector.SimpleOnGestureListener() {
            @Override public boolean onDown(MotionEvent e) { scroller.forceFinished(true); return true; }
            @Override public boolean onScroll(MotionEvent e1, MotionEvent e2, float dx, float dy) {
                offX -= dx; offY -= dy;
                gesturing = true;
                if (listener != null) listener.moved();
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
            private boolean used;
            @Override public boolean onSingleTapUp(MotionEvent e) { used = fingerTap(e.getX(), e.getY(), true); return used; }
            @Override public boolean onSingleTapConfirmed(MotionEvent e) { return used || fingerTap(e.getX(), e.getY(), false); }
            @Override public boolean onDoubleTap(MotionEvent e) {
                // a text box: type in it; else back to the whole width, or in on that spot
                EdConfig.Page p = pageAt(e.getX(), e.getY(), pt);
                EdObj o = p == null ? null : itemAt(p, pt[0], pt[1], false);
                if (o != null && "text".equals(o.type) && !model.fixed(o)) { if (listener != null) { clearSelection(); listener.textTap(p, pt[0], pt[1], o); } return true; }
                if (used) return true;
                zoomTo(zoom > 1.2f ? 1f : 2f, e.getX(), e.getY());
                later();
                return true;
            }
            @Override public void onLongPress(MotionEvent e) { longPressAt(e.getX(), e.getY()); }
        });
        gestures.setIsLongpressEnabled(true);
        model.onChange = this::changed;
    }

    private void later() { main.removeCallbacks(settle); main.postDelayed(settle, 200); }

    /** what changed is redrawn: only its part of the page's picture */
    private void changed(List<EdObj> touched) {
        if (touched == null) { all(); if (listener != null) listener.changed(); return; }
        Map<String, RectF> area = new HashMap<>();
        for (EdObj o : touched) {
            boolean joined = "connector".equals(o.type);
            if (!joined && !o.isStroke()) for (EdObj k : model.on(o.owner)) if ("connector".equals(k.type)) { joined = true; break; }
            if (joined) { dirty.add(o.owner); continue; }
            RectF b = reach(o), a = area.get(o.owner);
            if (a == null) area.put(o.owner, b); else a.union(b);
        }
        for (Map.Entry<String, RectF> a : area.entrySet()) {
            Cache c = cache.get(a.getKey());
            EdConfig.Page p = pageOf(a.getKey());
            if (c == null || p == null || dirty.contains(a.getKey()) || !quiz.isEmpty()) { dirty.add(a.getKey()); continue; }
            patch(c.c, p, a.getValue(), c.s, 0, 0);
        }
        nearDirty = true;
        invalidate();
        if (listener != null) listener.changed();
    }
    /** everything an item may paint */
    private RectF reach(EdObj o) {
        RectF b = o.pageBounds();
        float m = 14 + (float) (o.isStroke() ? o.size : "shape".equals(o.type) ? 8 + o.data().optDouble("strokeWidth", 2) * 3 : 4);
        b.inset(-m, -m);
        return b;
    }
    private void patch(Canvas c, EdConfig.Page p, RectF r, float s, float tx, float ty) {
        c.save();
        c.setMatrix(null);
        c.translate(tx, ty);
        c.scale(s, s);
        c.clipRect(r);
        c.drawColor(0, PorterDuff.Mode.CLEAR);
        drawItems(c, p, r);
        c.restore();
    }
    void all() { for (EdConfig.Page p : cfg.pages) dirty.add(p.owner); nearDirty = true; invalidate(); }
    EdConfig.Page pageOf(String owner) { for (EdConfig.Page p : cfg.pages) if (p.owner.equals(owner)) return p; return null; }

    // MARK: layout

    void layoutPages() {
        double maxW = 0, y = 0;
        for (EdConfig.Page p : cfg.pages) maxW = Math.max(maxW, p.w);
        for (EdConfig.Page p : cfg.pages) { p.top = y; p.left = (maxW - p.w) / 2; y += p.h + GAP; }
        contentW = Math.max(1, maxW);
        contentH = Math.max(1, y - GAP);
    }

    float scale() { return fit * zoom; }
    float zoom() { return zoom; }
    private float minZoom() { return cfg.board ? 0.12f : 0.4f; }
    void zoomTo(float z, float fx, float fy) {
        float nz = Math.max(minZoom(), Math.min(8f, z)), k = nz / zoom;
        offX = fx - (fx - offX) * k;
        offY = fy - (fy - offY) * k;
        zoom = nz;
        clamp();
        invalidate();
    }
    void zoomBy(float k) { zoomTo(zoom * k, getWidth() / 2f, getHeight() / 2f); later(); }
    void fitWidth() { int i = currentPage(); zoom = 1; clamp(); goTo(i, false); later(); }
    void fitPage() {
        int i = currentPage();
        EdConfig.Page p = cfg.pages.get(i);
        zoom = Math.max(minZoom(), (float) ((getHeight() - topInset - bottomInset - 24 * density) / p.h) / fit);
        clamp(); goTo(i, false); later();
    }

    @Override protected void onSizeChanged(int w, int h, int ow, int oh) {
        super.onSizeChanged(w, h, ow, oh);
        // the middle of the left edge is ours (the pages), not the back gesture's
        if (android.os.Build.VERSION.SDK_INT >= 29) setSystemGestureExclusionRects(java.util.Collections.singletonList(new android.graphics.Rect(0, h / 2 - (int) (100 * density), (int) (24 * density), h / 2 + (int) (100 * density))));
        pressureGain = gain(getContext().getSharedPreferences("orbit", 0).getString("orbit-pencil-pressure", "normal"));
        layoutPages();
        refit(ow != w || !laidOut);
    }
    private void refit(boolean widthChanged) {
        float w = getWidth(), oldFit = fit;
        if (w <= 0) return;
        // the page fits the width, with a margin like the iPad's (at most a comfortable reading width)
        float margin = (w / density < 600 ? 10 : 16) * density, room = w - leftInset - rightInset;
        fit = (float) ((Math.min(room, 1100 * density) - margin * 2) / (cfg.board ? Math.min(contentW, 1400) : contentW));
        if (!laidOut) {
            laidOut = true;
            offX = leftInset + (float) ((room - contentW * scale()) / 2);
            offY = topInset + 12 * density;
            int start = 0;
            if (cfg.startPageId != null) for (int i = 0; i < cfg.pages.size(); i++) if (cfg.pages.get(i).id.equals(cfg.startPageId)) start = i;
            if (start > 0) goTo(start, false);
        } else if (oldFit > 0 && Math.abs(oldFit - fit) > 0.001f) {
            float mid = topInset + 12 * density;
            offY = mid - (mid - offY) * (fit / oldFit);
        }
        clamp();
        dirty.addAll(cache.keySet());
        nearDirty = true;
    }

    /** scroll limits: minX, maxX, minY, maxY */
    private float[] range() {
        float s = scale(), l = leftInset, w = getWidth() - leftInset - rightInset, h = getHeight(), g = 12 * density;
        float cw = (float) (contentW * s), ch = (float) (contentH * s), minX, maxX;
        if (cw <= w) minX = maxX = l + (w - cw) / 2; else { minX = l + w - cw - g; maxX = l + g; }
        float maxY = topInset + g, minY = Math.min(maxY, h - ch - 84 * density - bottomInset);
        return new float[] {minX, maxX, minY, maxY};
    }

    /** the bars moved: the page keeps its place under them */
    void insetsChanged(float dTop) {
        if (!laidOut) return;
        offY += dTop;
        refit(true);
        invalidate();
    }

    /** the keyboard's height while typing: the page may go up that much further */
    int typingRoom;
    void nudge(float dy) { offY += dy; clamp(); invalidate(); if (listener != null) listener.moved(); }
    private void clamp() {
        float[] r = range();
        r[2] -= typingRoom;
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
    /** a place on a page into view */
    void show(String pageId, RectF r) {
        for (EdConfig.Page p : cfg.pages) if (p.id.equals(pageId)) {
            float s = scale();
            offY = (float) (getHeight() * 0.38f - (p.top + r.centerY()) * s);
            if (zoom > 1.05f) offX = (float) (getWidth() / 2f - (p.left + r.centerX()) * s);
            scroller.forceFinished(true);
            clamp();
            invalidate();
        }
    }

    /** the page a third of the way down the screen */
    int currentPage() {
        float s = scale(), mid = topInset + (getHeight() - topInset) / 3f;
        for (int i = 0; i < cfg.pages.size(); i++) if (offY + (cfg.pages.get(i).top + cfg.pages.get(i).h) * s > mid) return i;
        return Math.max(0, cfg.pages.size() - 1);
    }

    /** (self-test) the first page's top is on screen */
    boolean currentPageTopVisible() { computeScroll(); return offY > 0 && offY < getHeight() / 2f; }

    /** the page in the middle of the screen, and the middle of what shows of it (page units) */
    EdConfig.Page centrePage(double[] out) {
        float mx = leftInset + (getWidth() - leftInset - rightInset) / 2f, my = topInset + (getHeight() - topInset - bottomInset) / 2f;
        EdConfig.Page p = pageAt(mx, my, out);
        if (p == null && !cfg.pages.isEmpty()) { p = cfg.pages.get(currentPage()); out[0] = p.w / 2; out[1] = p.h / 2; }
        if (p != null) {
            out[0] = Math.max(p.w * 0.1, Math.min(p.w * 0.9, out[0]));
            out[1] = Math.max(p.h * 0.08, Math.min(p.h * 0.92, out[1]));
        }
        return p;
    }

    /** the page under a point of the screen, and the point on it */
    EdConfig.Page pageAt(float sx, float sy, double[] out) {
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

    /** a point of a page on the screen */
    float[] toScreen(EdConfig.Page p, double x, double y) {
        float s = scale();
        return new float[] {(float) (offX + (p.left + x) * s), (float) (offY + (p.top + y) * s)};
    }
    RectF toScreen(EdConfig.Page p, RectF r) {
        float[] a = toScreen(p, r.left, r.top), b = toScreen(p, r.right, r.bottom);
        return new RectF(a[0], a[1], b[0], b[1]);
    }

    // MARK: drawing

    private void drawTemplate(Canvas c, EdConfig.Page p) {
        if (!"template".equals(p.kind)) return;
        boolean dark = "dark".equals(cfg.paper) != cfg.invert;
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

    @Override public void computeScroll() {
        if (scroller.computeScrollOffset()) {
            offX = scroller.getCurrX(); offY = scroller.getCurrY();
            gesturing = true;
            clamp();
            postInvalidateOnAnimation();
            later();
        }
    }

    int paperColor() {
        int c = "dark".equals(cfg.paper) ? Color.rgb(28, 29, 33) : "cream".equals(cfg.paper) ? Color.rgb(251, 246, 233) : Color.WHITE;
        if (!cfg.invert) return c;
        int r = Color.red(c), g = Color.green(c), b = Color.blue(c), k = 255 - Math.max(r, Math.max(g, b)) - Math.min(r, Math.min(g, b));
        return Color.rgb(r + k, g + k, b + k);
    }

    @Override protected void onDraw(Canvas c) {
        float s = scale();
        int vis = -1;
        float mid = topInset + (getHeight() - topInset) / 3f;
        List<EdConfig.Page> shown = new ArrayList<>();
        for (int i = 0; i < cfg.pages.size(); i++) {
            EdConfig.Page p = cfg.pages.get(i);
            float l = (float) (offX + p.left * s), t = (float) (offY + p.top * s), r = (float) (l + p.w * s), b = (float) (t + p.h * s);
            if (vis < 0 && b > mid) vis = i;
            if (b < 0 || t > getHeight()) continue;
            shown.add(p);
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
            drawMarks(c, p);
            c.restore();
            drawInk(c, p, l, t, s);
        }
        // zoomed in far: the sharp part on top once things are still
        if (!gesturing && !shown.isEmpty() && tooBig(shown, s)) drawNear(c, shown, s);
        for (EdConfig.Page p : shown) {
            if (!quiz.isEmpty()) break;
            c.save();
            c.translate((float) (offX + p.left * s), (float) (offY + p.top * s));
            c.scale(s, s);
            c.clipRect(0, 0, (float) p.w, (float) p.h);
            gifs.draw(c, p);
            c.restore();
        }
        for (EdConfig.Page p : shown) drawLive(c, p, s);
        if (vis < 0) vis = cfg.pages.size() - 1;
        drawAddPage(c, s);
        drawSelection(c, s);
        for (Overlay o : overlays) o.draw(c);
        drawLaser(c);
        if (eraserX >= 0 && (erasing || hovering && "eraser".equals(tool))) {
            line.setStyle(Paint.Style.STROKE);
            line.setPathEffect(null);
            line.setStrokeWidth(1.2f * density);
            line.setColor(Color.argb(220, 120, 120, 120));
            float rr = (float) (cfg.eraserSize / 2 * density);
            paint.setStyle(Paint.Style.FILL);
            paint.setColor(Color.argb(60, 255, 255, 255));
            c.drawCircle(eraserX, eraserY, rr, paint);
            c.drawCircle(eraserX, eraserY, rr, line);
        } else if (hovering && cfg.isInk(tool)) {
            // where the pen will write, as thick as it will
            EdConfig.InkOpt o = cfg.ink.get(tool);
            paint.setStyle(Paint.Style.FILL);
            paint.setColor(parseColor(shownColour(tool, liveColor()), "highlighter".equals(tool) ? 0.35 : 0.6));
            c.drawCircle(eraserX, eraserY, (float) Math.max(1.6 * density, (o != null ? o.size : 2) / 2 * s), paint);
        }
        if (vis != current && vis >= 0) { current = vis; if (listener != null) listener.pageChanged(vis); }
    }
    private boolean hovering;

    /** ＋ under the last page */
    private final RectF addPage = new RectF();
    boolean canAddPages = true;
    private void drawAddPage(Canvas c, float s) {
        addPage.setEmpty();
        if (cfg.board || !canAddPages || cfg.pages.isEmpty()) return;
        EdConfig.Page p = cfg.pages.get(cfg.pages.size() - 1);
        float t = (float) (offY + (p.top + p.h) * s) + 14 * density, mx = (float) (offX + (p.left + p.w / 2) * s);
        if (t > getHeight()) return;
        paint.setStyle(Paint.Style.FILL);
        paint.setTextSize(14.5f * density);
        paint.setTypeface(Ui.MEDIUM);
        String txt = "Add page";
        float w = paint.measureText(txt) + 58 * density;
        addPage.set(mx - w / 2, t, mx + w / 2, t + 44 * density);
        paint.setColor(cfg.dark ? Color.rgb(44, 44, 46) : Color.WHITE);
        c.drawRoundRect(addPage, 22 * density, 22 * density, paint);
        int ink = cfg.dark ? Color.rgb(242, 242, 247) : Color.rgb(29, 29, 31);
        line.setPathEffect(null); line.setStyle(Paint.Style.STROKE); line.setStrokeWidth(2 * density); line.setColor(ink); line.setStrokeCap(Paint.Cap.ROUND);
        float px = addPage.left + 24 * density, py = addPage.centerY(), q = 5.5f * density;
        c.drawLine(px - q, py, px + q, py, line);
        c.drawLine(px, py - q, px, py + q, line);
        paint.setColor(ink);
        c.drawText(txt, px + 14 * density, py + 5 * density, paint);
        paint.setTypeface(null);
    }

    private void drawMarks(Canvas c, EdConfig.Page p) {
        List<RectF> l = marks.get(p.id);
        if (l == null) return;
        paint.setStyle(Paint.Style.FILL);
        for (RectF r : l) {
            boolean now = r == markNow || markNow != null && p.id.equals(markPage) && r.equals(markNow);
            paint.setColor(now ? Color.argb(170, 255, 149, 0) : Color.argb(110, 255, 214, 10));
            c.drawRoundRect(r.left - 1.5f, r.top - 1, r.right + 1.5f, r.bottom + 1, 2, 2, paint);
        }
    }

    private void drawLive(Canvas c, EdConfig.Page p, float s) {
        boolean ink = livePage == p && (livePath != null || held != null), up = !lifted.isEmpty() && selPage == p, shape = shaping && selPage == p;
        if (!ink && !up && !shape) return;
        c.save();
        float l = (float) (offX + p.left * s), t = (float) (offY + p.top * s);
        if (!up) c.clipRect(l, t, (float) (l + p.w * s), (float) (t + p.h * s));
        c.translate(l, t);
        c.scale(s, s);
        if (ink) {
            String tl = liveTool();
            if (held != null) drawFound(c, held, tl);
            else { inkPaint(tl, liveColor(), Ink.preset(tl).opacity); c.drawPath(livePath, paint); }
        }
        if (up) {
            Map<String, EdObj> now = null;
            for (EdObj k : model.on(p.owner)) if ("connector".equals(k.type)) {
                if (now == null) { now = new HashMap<>(model.objs); now.putAll(lifted); }
                Shapes.drawConnector(c, k, now, cfg.invert);
            }
            List<EdObj> list = new ArrayList<>(lifted.values());
            list.sort((a, b) -> Double.compare(a.z, b.z));
            for (EdObj o : list) drawItem(c, o);
        }
        if (shape) drawShaping(c);
        c.restore();
    }

    private void drawFound(Canvas c, Shapes.Found f, String tl) {
        EdConfig.InkOpt o = cfg.ink.get(tl);
        double size = o != null ? o.size : 2;
        Path p = new Path();
        if (f.kind.equals("ellipse") || f.kind.equals("rect")) {
            RectF r = new RectF((float) f.p[0], (float) f.p[1], (float) (f.p[0] + f.p[2]), (float) (f.p[1] + f.p[3]));
            if (f.kind.equals("ellipse")) p.addOval(r, Path.Direction.CW); else p.addRoundRect(r, 6, 6, Path.Direction.CW);
        } else {
            for (int i = 0; i + 1 < f.p.length; i += 2) if (i == 0) p.moveTo((float) f.p[0], (float) f.p[1]); else p.lineTo((float) f.p[i], (float) f.p[i + 1]);
            if (f.kind.equals("polygon")) p.close();
        }
        line.setPathEffect(null);
        line.setStyle(Paint.Style.STROKE);
        line.setStrokeWidth((float) Math.max(1, size));
        line.setStrokeCap("highlighter".equals(tl) ? Paint.Cap.BUTT : Paint.Cap.ROUND);
        line.setStrokeJoin(Paint.Join.ROUND);
        line.setColor(parseColor(shownColour(tl, liveColor()), Ink.preset(tl).opacity));
        c.drawPath(p, line);
    }

    private void drawPdf(Canvas c, EdConfig.Page p, float s) {
        if (!"pdf".equals(p.kind) || p.fileId == null) return;
        String key = p.fileId + ":" + p.index;
        Bitmap b = pdf.get(key);
        // the page at the size it shows, redrawn sharper when the zoom settles
        double want = Math.min(4.5, Math.max(1, s * 1.15));
        Double have = pdfScale.get(key);
        if ((b == null || have == null || (!gesturing && Math.abs(have - want) / want > 0.35)) && !pdfLoading.contains(key)) loadPdf(key, p.fileId, p.index, want);
        if (b != null && !b.isRecycled()) {
            pdfPaint.setColorFilter(cfg.invert ? FLIP : null);
            c.drawBitmap(b, null, new RectF(0, 0, (float) p.w, (float) p.h), pdfPaint);
        }
    }
    /** light becomes dark and colours keep their hue */
    private static final ColorMatrixColorFilter FLIP = new ColorMatrixColorFilter(new ColorMatrix(new float[] {
        0.574f, -1.43f, -0.144f, 0, 255, -0.426f, -0.43f, -0.144f, 0, 255, -0.426f, -1.43f, 0.856f, 0, 255, 0, 0, 0, 1, 0}));

    /** a PDF page's picture is ready (thumbnails) */
    final List<Runnable> onPdf = new ArrayList<>();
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
                if (out == null) return;
                pdf.put(key, out);
                pdfScale.put(key, scale);
                long n = 0;
                for (Bitmap b : pdf.values()) n += b.getByteCount();
                java.util.Iterator<Map.Entry<String, Bitmap>> it = pdf.entrySet().iterator();
                while (n > 140_000_000 && it.hasNext()) { Map.Entry<String, Bitmap> e = it.next(); if (e.getKey().equals(key)) continue; n -= e.getValue().getByteCount(); pdfScale.remove(e.getKey()); it.remove(); }
                invalidate();
                for (Runnable r : new ArrayList<>(onPdf)) r.run();
            });
        });
    }

    String liveTool() { return cfg.isInk(tool) ? tool : cfg.penType; }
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


    /** the colour ink shows in: inverted notebooks turn it over (highlighter keeps its own); black shows light on dark paper */
    String shownColour(String tool, String c) {
        if (cfg.invert) return "highlighter".equals(tool) ? c : Shapes.invert(c);
        if ("dark".equals(cfg.paper) && (c.equalsIgnoreCase("#1d1d1f") || c.equalsIgnoreCase("#000000"))) return "#f2f2f2";
        return c;
    }
    private void inkPaint(String tool, String color, double opacity) {
        paint.setStyle(Paint.Style.FILL);
        paint.setColor(parseColor(shownColour(tool, color), "pencil".equals(tool) ? Math.min(1, opacity) * 0.88 : opacity));
    }

    static final double MOST = 9_000_000;
    private float cacheScaleFor(EdConfig.Page p, float s) { return (float) Math.min(s, Math.sqrt(MOST / (p.w * p.h))); }
    private boolean tooBig(List<EdConfig.Page> l, float s) { for (EdConfig.Page p : l) if (cacheScaleFor(p, s) < s * 0.97f) return true; return false; }

    /** a page's items: from its picture, drawn afresh when it changed or the zoom settled */
    private void drawInk(Canvas c, EdConfig.Page p, float l, float t, float s) {
        Cache k = cache.get(p.owner);
        float want = cacheScaleFor(p, s);
        boolean changed = k == null || dirty.contains(p.owner), other = k != null && Math.abs(k.s - want) / want > 0.02f;
        if (changed || other && !gesturing) {
            int bw = Math.max(1, (int) Math.ceil(p.w * want)), bh = Math.max(1, (int) Math.ceil(p.h * want));
            try {
                if (k == null) k = new Cache();
                if (k.b == null || k.b.getWidth() != bw || k.b.getHeight() != bh) k.b = Bitmap.createBitmap(bw, bh, Bitmap.Config.ARGB_8888); else k.b.eraseColor(0);
                k.c = new Canvas(k.b);
                k.s = want;
                k.c.scale(want, want);
                drawItems(k.c, p, null);
                cache.put(p.owner, k);
                dirty.remove(p.owner);
                while (cache.size() > 5) cache.remove(cache.keySet().iterator().next());
            } catch (OutOfMemoryError oom) { cache.clear(); return; }
        }
        c.drawBitmap(k.b, null, new RectF(l, t, (float) (l + k.b.getWidth() / k.s * s), (float) (t + k.b.getHeight() / k.s * s)), bmpPaint);
    }

    private void drawNear(Canvas c, List<EdConfig.Page> shown, float s) {
        int w = getWidth(), h = getHeight();
        try {
            if (near == null || near.getWidth() != w || near.getHeight() != h) { near = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888); nearDirty = true; }
            if (nearDirty || nearX != offX || nearY != offY || nearS != s) {
                near.eraseColor(0);
                Canvas n = new Canvas(near);
                for (EdConfig.Page p : shown) {
                    float l = (float) (offX + p.left * s), t = (float) (offY + p.top * s);
                    n.save();
                    n.clipRect(l, t, (float) (l + p.w * s), (float) (t + p.h * s));
                    n.translate(l, t);
                    n.scale(s, s);
                    // (the page again under it: the softer picture mustn't show round the edges)
                    n.drawColor(paperColor());
                    drawTemplate(n, p);
                    drawPdf(n, p, s);
                    drawMarks(n, p);
                    drawItems(n, p, new RectF(-l / s, -t / s, (w - l) / s, (h - t) / s));
                    n.restore();
                }
                nearX = offX; nearY = offY; nearS = s; nearDirty = false;
            }
            c.drawBitmap(near, 0, 0, null);
        } catch (OutOfMemoryError e) { near = null; }
    }

    /** a page's items, those that reach `in` (null: all) */
    private void drawItems(Canvas c, EdConfig.Page p, RectF in) {
        for (EdObj o : model.on(p.owner)) {
            if (lifted.containsKey(o.id) || o.id.equals(hideId) || waitingInk.contains(o.id)) continue;
            if (in != null && !"connector".equals(o.type) && !RectF.intersects(in, reach(o))) continue;
            if (!quiz.isEmpty() && covered(o)) continue;
            drawItem(c, o);
        }
        if (!quiz.isEmpty()) for (Cover k : covers(p)) {
            if (quizOpen.contains(k.key)) continue;
            paint.setStyle(Paint.Style.FILL);
            paint.setColor(k.colour);
            c.drawRoundRect(k.r, 4, 4, paint);
        }
    }

    void drawItem(Canvas c, EdObj o) {
        switch (o.type) {
            case "stroke": {
                double op = o.opacity;
                if (playAt > 0 && createdAt(o) > playAt) op *= 0.12;
                c.save();
                c.translate((float) o.x, (float) o.y);
                if (o.rot != 0) c.rotate((float) o.rot);
                inkPaint(o.tool, o.color, op);
                c.drawPath(o.path(), paint);
                c.restore();
                return;
            }
            case "shape": if (isWashi(o)) { if (o.data().optBoolean("revealed")) { int a = c.saveLayerAlpha(reach(o), 60); Washi.drawItem(c, o); c.restoreToCount(a); } else Washi.drawItem(c, o); } else Shapes.draw(c, o, cfg.invert); badge(c, o); return;
            case "connector": Shapes.drawConnector(c, o, model.objs, cfg.invert); return;
            case "text": TextDraw.draw(c, o, cfg.invert); badge(c, o); return;
            default: drawSnap(c, o);
        }
    }

    /** the web's picture of an item, placed as the item lies now */
    private void drawSnap(Canvas c, EdObj o) {
        Snap n = snaps.get(o.id);
        if (n == null || n.bmp == null || n.bmp.isRecycled()) {
            paint.setStyle(Paint.Style.FILL);
            paint.setColor(Color.argb(20, 127, 127, 127));
            c.save();
            c.translate((float) o.x, (float) o.y);
            c.rotate((float) o.rot);
            c.drawRoundRect(0, 0, (float) o.w, (float) o.h, 8, 8, paint);
            c.restore();
            return;
        }
        c.save();
        if (n.placed && (n.x != o.x || n.y != o.y || n.w != o.w || n.h != o.h || n.rot != o.rot)) {
            c.translate((float) o.x, (float) o.y);
            c.rotate((float) o.rot);
            c.scale((float) (n.w > 0 ? o.w / n.w : 1), (float) (n.h > 0 ? o.h / n.h : 1));
            c.rotate((float) -n.rot);
            c.translate((float) -n.x, (float) -n.y);
        }
        bmpPaint.setAlpha(255);
        c.drawBitmap(n.bmp, null, n.r, bmpPaint);
        c.restore();
    }

    /** a small mark on items with a link */
    private void badge(Canvas c, EdObj o) {
        if (o.link() == null) return;
        double[] q = o.toPage(o.w, 0);
        paint.setStyle(Paint.Style.FILL);
        paint.setColor(Color.rgb(10, 132, 255));
        c.drawCircle((float) q[0], (float) q[1], 8, paint);
        c.save();
        c.translate((float) q[0] - 5, (float) q[1] - 5);
        Icon ic = new Icon("link-2", 10, Color.WHITE);
        ic.setBounds(0, 0, 10, 10);
        ic.draw(c);
        c.restore();
    }

    static long createdAt(EdObj o) {
        if (o.created == 0) {
            try { o.created = java.time.Instant.parse(o.j.optString("createdAt")).toEpochMilli(); }
            catch (Throwable e) { try { java.text.SimpleDateFormat f = new java.text.SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", java.util.Locale.US); f.setTimeZone(java.util.TimeZone.getTimeZone("UTC")); o.created = f.parse(o.j.optString("createdAt")).getTime(); } catch (Exception x) { o.created = 1; } }
        }
        return o.created;
    }

    // MARK: Hide a colour (EditorColorQuiz.swift)

    static final class Cover { RectF r; int colour; String hex, key; final List<String> ids = new ArrayList<>(); }
    static String hue(EdObj o) {
        String c = o.isStroke() ? o.color : "text".equals(o.type) ? o.data().optString("color") : "shape".equals(o.type) ? o.data().optString("stroke") : "";
        return c.toLowerCase();
    }
    private boolean covered(EdObj o) { return false; }
    List<Cover> covers(EdConfig.Page p) {
        List<Cover> out = new ArrayList<>();
        List<EdObj> l = new ArrayList<>();
        for (EdObj o : model.on(p.owner)) if (quiz.contains(hue(o))) l.add(o);
        l.sort((a, b) -> Float.compare(a.pageBounds().left, b.pageBounds().left));
        for (EdObj o : l) {
            RectF r = o.pageBounds();
            float m = (float) (o.isStroke() ? o.size / 2 + 1.5 : 1);
            r.inset(-m, -m);
            float near = Math.max(9, Math.min(26, r.height() * 0.45f));
            Cover hit = null;
            for (Cover k : out) if (k.hex.equals(hue(o)) && Math.max(r.left - k.r.right, k.r.left - r.right) < near && Math.min(r.bottom, k.r.bottom) - Math.max(r.top, k.r.top) > -4) { hit = k; break; }
            if (hit == null) { hit = new Cover(); hit.r = r; hit.hex = hue(o); hit.colour = parseColor(shownColour("pen", hit.hex), 1); hit.key = o.id; out.add(hit); }
            else hit.r.union(r);
            hit.ids.add(o.id);
        }
        return out;
    }

    static boolean isWashi(EdObj o) { return "shape".equals(o.type) && "washi".equals(o.data().optString("kind")); }
    static boolean isTape(EdObj o) { return "shape".equals(o.type) && ("washi".equals(o.data().optString("kind")) || "tape".equals(o.data().optString("kind"))); }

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
            if (!png.isEmpty()) d.put("preview", png);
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


    /** items whose picture is out of date (kept for the self-test) */
    final Set<String> staleSnaps = new HashSet<>();

    /** a small picture of a page (the page list) */
    Bitmap thumb(EdConfig.Page p, int widthPx) {
        float k = (float) (widthPx / p.w);
        int h = Math.max(1, (int) Math.round(p.h * k));
        Bitmap b = Bitmap.createBitmap(widthPx, h, Bitmap.Config.ARGB_8888);
        Canvas c = new Canvas(b);
        c.drawColor(paperColor());
        c.scale(k, k);
        drawTemplate(c, p);
        if ("pdf".equals(p.kind) && p.fileId != null) {
            String key = p.fileId + ":" + p.index;
            Bitmap pb = pdf.get(key);
            pdfPaint.setColorFilter(cfg.invert ? FLIP : null);
            if (pb != null && !pb.isRecycled()) c.drawBitmap(pb, null, new RectF(0, 0, (float) p.w, (float) p.h), pdfPaint);
            else if (!pdfLoading.contains(key)) loadPdf(key, p.fileId, p.index, 0.6);
        }
        drawItems(c, p, null);
        return b;
    }
    boolean pdfReady(EdConfig.Page p) { return !"pdf".equals(p.kind) || pdf.containsKey(p.fileId + ":" + p.index); }

    /** part of a page as a picture, `k` pixels per unit (screenshots, flash cards) */
    Bitmap picture(EdConfig.Page p, RectF r, float k, boolean onlySelected) {
        Bitmap b = Bitmap.createBitmap(Math.max(1, Math.round(r.width() * k)), Math.max(1, Math.round(r.height() * k)), Bitmap.Config.ARGB_8888);
        Canvas c = new Canvas(b);
        c.scale(k, k);
        c.translate(-r.left, -r.top);
        if (!onlySelected) {
            c.drawColor(paperColor());
            drawTemplate(c, p);
            drawPdf(c, p, k);
            drawItems(c, p, r);
        } else for (EdObj o : model.on(p.owner)) if (sel.contains(o.id)) drawItem(c, o);
        return b;
    }

    /** only these items, on nothing (a sticker of your own) */
    Bitmap alone(RectF r, float k, java.util.Collection<EdObj> items) {
        Bitmap b = Bitmap.createBitmap(Math.max(1, Math.round(r.width() * k)), Math.max(1, Math.round(r.height() * k)), Bitmap.Config.ARGB_8888);
        Canvas c = new Canvas(b);
        c.scale(k, k);
        c.translate(-r.left, -r.top);
        for (EdObj o : items) drawItem(c, o);
        return b;
    }

    void setSnaps(Map<String, Snap> add) {
        for (Map.Entry<String, Snap> e : add.entrySet()) {
            EdObj o = model.objs.get(e.getKey());
            Snap n = e.getValue(), was = snaps.get(e.getKey());
            // a picture of an older version: the one here still follows the item, and a newer one is on its way
            if (o != null && was != null && !n.at.isEmpty() && !n.at.equals(o.updatedAt()) && n.at.compareTo(o.updatedAt()) < 0) continue;
            if (o != null) { n.x = o.x; n.y = o.y; n.w = o.w; n.h = o.h; n.rot = o.rot; n.placed = true; dirty.add(o.owner); }
            snaps.put(e.getKey(), n);
        }
        nearDirty = true;
        invalidate();
    }

    void pagesChanged() {
        layoutPages();
        cache.clear();
        dirty.clear();
        nearDirty = true;
        if (cfg.board) refit(false); else clamp();
        invalidate();
    }

    // MARK: shapes, underlines, tapes, connectors

    /** a line's end, on a shape's corner or middle when it's near (unless turned off) */
    private double[] snapEnd(double x, double y) {
        return cfg.shape.optBoolean("snap", true) ? Shapes.snap(x, y, model.on(selPage.owner), 12 * density / scale()) : new double[] {x, y};
    }
    private double[] squared() {
        double x1 = shX1, y1 = shY1;
        String k = "shape".equals(tool) ? Shapes.kind(cfg) : "";
        if (Shapes.open(k)) {
            double[] b = snapEnd(x1, y1);
            if (b[0] != x1 || b[1] != y1) return b;
            // nearly level or upright: exactly so
            double dx = x1 - shX0, dy = y1 - shY0;
            if (Math.abs(dy) < Math.abs(dx) * 0.035) y1 = shY0; else if (Math.abs(dx) < Math.abs(dy) * 0.035) x1 = shX0;
        } else if (!k.isEmpty()) {
            // nearly as wide as high: a true circle or square
            double w = Math.abs(x1 - shX0), h = Math.abs(y1 - shY0);
            if (w > 14 && Math.abs(w - h) < Math.max(w, h) * 0.05) y1 = shY0 + Math.signum(y1 - shY0) * w;
        }
        return new double[] {x1, y1};
    }

    private void drawShaping(Canvas c) {
        double[] e = squared();
        if ("underline".equals(tool)) {
            double[] adj = Underline.adjust(cfg, Underline.style(cfg));
            if (Math.abs(e[0] - shX0) >= 2) Underline.draw(c, Underline.style(cfg), shX0, e[0], shY0, cfg.underlineWidth(), adj[0], adj[1], cfg.shape.optString("stroke", "#1d1d1f"), cfg.invert);
            return;
        }
        if ("tape".equals(tool)) {
            Washi st = washiStyle();
            double len = Math.max(1, Math.hypot(shX1 - shX0, shY1 - shY0));
            c.translate((float) shX0, (float) shY0);
            c.rotate((float) Math.toDegrees(Math.atan2(shY1 - shY0, shX1 - shX0)));
            c.translate(0, (float) (-st.width / 2));
            int a = c.saveLayerAlpha(0, 0, (float) len, (float) st.width, (int) (255 * st.opacity));
            st.draw(c, (float) len, (float) st.width, "preview");
            c.restoreToCount(a);
            return;
        }
        try { Shapes.draw(c, Shapes.tool(cfg, "", 0, shX0, shY0, e[0], e[1]), cfg.invert); } catch (Exception ignored) {}
    }

    private void finishShape() {
        if (selPage == null) return;
        double[] e = squared();
        double far = Math.hypot(e[0] - shX0, e[1] - shY0) * scale();
        Map<String, EdObj> ch = new LinkedHashMap<>();
        try {
            double z = model.nextZ(selPage.owner);
            if ("tape".equals(tool)) {
                if (far < 8 * density && tapeTap(selPage, shX0, shY0)) { invalidate(); return; }
                addWashi(selPage, shX0, shY0, shX1, shY1);
                return;
            } else if ("underline".equals(tool)) {
                double x0 = Math.min(shX0, e[0]), x1 = Math.max(shX0, e[0]), y = shY0;
                if (x1 - x0 < 12) {
                    // a tap on typed text: under the whole box
                    EdObj box = null;
                    for (EdObj o : model.on(selPage.owner)) if ("text".equals(o.type) && o.rot == 0 && o.bounds().contains((float) shX0, (float) shY0)) box = o;
                    if (box == null) { invalidate(); return; }
                    x0 = box.x + 4; x1 = box.x + box.w - 4; y = box.y + box.h + 2;
                }
                // from where the drag began to where it ended (waves and dashes start there)
                boolean back = e[0] < shX0;
                for (EdObj o : Underline.make(cfg, selPage.owner, z, back ? x1 : x0, back ? x0 : x1, y)) ch.put(o.id, o);
            } else {
                boolean flat = Shapes.open(Shapes.kind(cfg));
                if (far < 8 * density) e = new double[] {shX0 + 160, shY0 + (flat ? 0 : 110)};
                EdObj o = Shapes.tool(cfg, selPage.owner, z, shX0, shY0, e[0], e[1]);
                ch.put(o.id, o);
                // back to the pen after drawing, if chosen
                if ("pen".equals(cfg.shape.optString("after")) && listener != null) post(() -> listener.send("drew-shape"));
            }
        } catch (Exception ignored) {}
        model.commit(ch);
        invalidate();
    }

    /** a tape under the point: peek, or cover again */
    boolean tapeTap(EdConfig.Page p, double x, double y) {
        List<EdObj> l = model.on(p.owner);
        for (int i = l.size() - 1; i >= 0; i--) {
            EdObj o = l.get(i);
            if (!isTape(o) || model.lockedLayers.contains(o.layer()) || !o.pageBounds().contains((float) x, (float) y)) continue;
            one(o.with(d -> d.put("revealed", !d.optBoolean("revealed"))));
            performHapticFeedback(HapticFeedbackConstants.CONTEXT_CLICK);
            return true;
        }
        return false;
    }
    int tapeAll(EdConfig.Page p, boolean revealed) {
        Map<String, EdObj> ch = new LinkedHashMap<>();
        for (EdObj o : model.on(p.owner)) if (isTape(o) && o.data().optBoolean("revealed") != revealed) ch.put(o.id, o.with(d -> d.put("revealed", revealed)));
        model.commit(ch);
        return ch.size();
    }
    void one(EdObj o) { Map<String, EdObj> ch = new HashMap<>(); ch.put(o.id, o); model.commit(ch); }

    private void connectTap(EdConfig.Page p, double x, double y) {
        EdObj hit = itemAt(p, x, y, true);
        if (hit == null) { connectFrom = null; invalidate(); return; }
        EdObj from = connectFrom == null ? null : model.objs.get(connectFrom);
        if (from == null || from == hit || !from.owner.equals(hit.owner)) { connectFrom = hit.id; selPage = p; performHapticFeedback(HapticFeedbackConstants.CONTEXT_CLICK); invalidate(); if (listener != null) listener.changed(); return; }
        try {
            JSONObject d = new JSONObject();
            d.put("fromId", from.id); d.put("toId", hit.id); d.put("color", cfg.shape.optString("stroke", "#1d1d1f")); d.put("arrow", cfg.shape.optBoolean("connectorArrow", true));
            EdObj o = Shapes.make(p.owner, model.nextZ(p.owner), 0, 0, 0, 0, d);
            o.type = "connector"; o.w = 0; o.h = 0;
            o.j.put("type", "connector");
            one(o);
        } catch (Exception ignored) {}
        connectFrom = null;
        invalidate();
    }

    // MARK: finding items

    /** the topmost item under a page point */
    EdObj itemAt(EdConfig.Page p, double x, double y, boolean withInk) {
        List<EdObj> l = model.on(p.owner);
        for (int i = l.size() - 1; i >= 0; i--) {
            EdObj o = l.get(i);
            if ("connector".equals(o.type)) {
                double[] c = Shapes.connector(o, model.objs);
                if (withInk && c != null && EdObj.segDist(x, y, c[0], c[1], c[2], c[3]) < 7) return o;
                continue;
            }
            if (o.isStroke()) { if (withInk && o.hit(x, y, 6)) return o; continue; }
            double[] q = o.local(x, y);
            if (q[0] >= -4 && q[1] >= -4 && q[0] <= o.w + 4 && q[1] <= o.h + 4) return o;
        }
        return null;
    }

    /** a finger (or the hand tool) tapped: links, checkboxes, tapes, items. first: at once; else after no second tap came */
    boolean fingerTap(float sx, float sy, boolean first) {
        if (first && addPage.contains(sx, sy)) { if (listener != null) listener.send("page-add", "template", "same", "where", "end", "pageId", cfg.pages.get(cfg.pages.size() - 1).id); return true; }
        EdConfig.Page p = pageAt(sx, sy, pt);
        if (p == null || listener == null) return false;
        double x = pt[0], y = pt[1];
        if (!quiz.isEmpty()) for (Cover k : covers(p)) if (k.r.contains((float) x, (float) y)) { if (first) { if (!quizOpen.remove(k.key)) quizOpen.add(k.key); dirty.add(p.owner); nearDirty = true; invalidate(); } return true; }
        if (playAt > 0) { EdObj o = itemAt(p, x, y, true); if (o != null && o.isStroke()) { if (first) listener.send("tap-ink", "at", createdAt(o)); return true; } }
        EdObj o = itemAt(p, x, y, false);
        // (a filled form field is still the field: a tap types in it again, or unticks it)
        if (o != null && !o.data().optString("formField").isEmpty()) o = null;
        if (o == null) {
            JSONObject l = listener.linkAt(p, x, y);
            if (l != null) { if (first) listener.openLink(l); return true; }
            if (first) return false;
            if (!sel.isEmpty()) { clearSelection(); return true; }
            return false;
        }
        if (!first) return false;
        if (o.link() != null && !sel.contains(o.id)) { listener.openLink(o.link()); return true; }
        if (isTape(o) && !sel.contains(o.id)) return tapeTap(p, x, y);
        if (cardTap(o, x, y)) { performHapticFeedback(HapticFeedbackConstants.CONTEXT_CLICK); return true; }
        if ("comment".equals(o.type)) { listener.openItem(o); return true; }
        if (model.fixed(o)) return false;
        if (sel.size() == 1 && sel.contains(o.id) && "text".equals(o.type)) { clearSelection(); listener.textTap(p, x, y, o); return true; }
        select(p, withGroup(o));
        return true;
    }

    /** checkboxes on cards and lists */
    private boolean cardTap(EdObj o, double x, double y) {
        double[] l = o.local(x, y);
        if ("task".equals(o.type)) {
            if (Math.hypot(l[0] - 28, l[1] - 30) >= 20 || o.data().optString("refId").isEmpty()) return false;
            listener.send("task-toggle", "refId", o.data().optString("refId"));
            return true;
        }
        if ("habits".equals(o.type)) {
            int row = (int) Math.floor((l[1] - 50) / 32);
            if (row < 0 || Math.hypot(l[0] - 28, l[1] - (50 + row * 32 + 12)) >= 16) return false;
            listener.send("habit-toggle", "row", row);
            return true;
        }
        if ("focus".equals(o.type) && l[0] > o.w - 70) { listener.send("focus-toggle"); return true; }
        if ("text".equals(o.type) && "checklist".equals(o.data().optString("variant"))) {
            JSONArray it = o.data().optJSONArray("items");
            double fs = o.data().optDouble("fontSize", 20);
            int row = (int) Math.floor((l[1] - 10) / (fs * TextDraw.ROW));
            if (it == null || row < 0 || row >= it.length() || l[0] >= 10 + fs * 0.95 + 14) return false;
            one(o.with(d -> {
                JSONArray n = new JSONArray(d.getJSONArray("items").toString());
                n.getJSONObject(row).put("done", !n.getJSONObject(row).optBoolean("done"));
                d.put("items", n);
            }));
            return true;
        }
        return false;
    }

    List<String> withGroup(EdObj o) {
        List<String> ids = new ArrayList<>();
        String g = o.group();
        if (g.isEmpty()) ids.add(o.id);
        else for (EdObj k : model.on(o.owner)) if (g.equals(k.group()) && !model.fixed(k)) ids.add(k.id);
        return ids;
    }

    private void longPressAt(float sx, float sy) {
        EdConfig.Page p = pageAt(sx, sy, pt);
        if (p == null || listener == null || addPage.contains(sx, sy)) return;
        performHapticFeedback(HapticFeedbackConstants.LONG_PRESS);
        listener.longPress(p, pt[0], pt[1], itemAt(p, pt[0], pt[1], true), sx, sy);
    }

    // MARK: the selection

    /** Write to text and writing into text boxes */
    WriteText writeText;
    /** the selected text box this pen stroke started in */
    private String writeInto;
    boolean penIsDown() { return drawing; }
    /** typed handwriting (the Text tool opens its words) */
    HandInk typedInk;
    private boolean openTyped() {
        List<EdObj> l = new ArrayList<>();
        for (String i : sel) if (model.objs.containsKey(i)) l.add(model.objs.get(i));
        return HandInk.typed(l) && typedInk.open(new ArrayList<>(sel));
    }

    void select(EdConfig.Page p, List<String> ids) {
        sel.clear();
        selPage = p;
        for (String id : ids) if (model.objs.containsKey(id) && !sel.contains(id)) sel.add(id);
        refreshSelection();
    }
    /** the frame again (after a change made from its menu) */
    void refreshSelection() {
        RectF box = null;
        for (java.util.Iterator<String> it = sel.iterator(); it.hasNext();) {
            EdObj o = model.objs.get(it.next());
            if (o == null || model.hidden.contains(o.layer())) { it.remove(); continue; }
            RectF b;
            if ("connector".equals(o.type)) { double[] c = Shapes.connector(o, model.objs); if (c == null) continue; b = new RectF((float) Math.min(c[0], c[2]), (float) Math.min(c[1], c[3]), (float) Math.max(c[0], c[2]), (float) Math.max(c[1], c[3])); }
            else b = o.pageBounds();
            if (box == null) box = b; else box.union(b);
        }
        selBox = box;
        selTurn = 0;
        if (listener != null) listener.selection(box == null ? null : screenBox());
        invalidate();
    }
    List<EdObj> selected() {
        List<EdObj> l = new ArrayList<>();
        for (String id : sel) { EdObj o = model.objs.get(id); if (o != null) l.add(o); }
        l.sort((a, b) -> Double.compare(a.z, b.z));
        return l;
    }
    /** everything on the selection's page (to find an underline's other parts) */
    List<EdObj> selectionPageItems() { return selPage == null ? new ArrayList<>() : model.on(selPage.owner); }
    RectF selectionBox() { return selBox == null ? null : new RectF(selBox); }
    int selectAll(EdConfig.Page p) {
        List<String> ids = new ArrayList<>();
        for (EdObj o : model.on(p.owner)) if (!model.fixed(o)) ids.add(o.id);
        select(p, ids);
        return ids.size();
    }

    private final Paint dash = new Paint(Paint.ANTI_ALIAS_FLAG);
    static final int BLUE = Color.rgb(41, 120, 255);

    private void drawSelection(Canvas c, float s) {
        dash.setStyle(Paint.Style.STROKE);
        dash.setStrokeWidth(1.5f * density);
        dash.setColor(BLUE);
        dash.setPathEffect(new android.graphics.DashPathEffect(new float[] {6 * density, 4 * density}, 0));
        EdObj from = connectFrom == null ? null : model.objs.get(connectFrom);
        if (from != null && pageOf(from.owner) != null) { RectF r = toScreen(pageOf(from.owner), from.pageBounds()); r.inset(-5 * density, -5 * density); c.drawRoundRect(r, 8 * density, 8 * density, dash); }
        if (lassoing && lasso.size() >= 6 && selPage != null) {
            Path p = new Path();
            for (int i = 0; i < lasso.size(); i += 3) {
                float[] q = toScreen(selPage, lasso.get(i), lasso.get(i + 1));
                if (i == 0) p.moveTo(q[0], q[1]); else p.lineTo(q[0], q[1]);
            }
            if (boxSelect()) p.close();
            paint.setStyle(Paint.Style.FILL);
            paint.setColor(Color.argb(18, 41, 120, 255));
            c.drawPath(p, paint);
            c.drawPath(p, dash);
        }
        if (selBox == null || selPage == null || sel.isEmpty()) return;
        RectF r = screenBox();
        if (selDragging && selHandle == MOVE && selMoved) {
            // lined up with something: a line through both
            line.setPathEffect(null); line.setStyle(Paint.Style.STROKE); line.setStrokeWidth(1.2f * density); line.setColor(Color.rgb(255, 45, 85));
            if (!Float.isNaN(guideX)) { float[] a = toScreen(selPage, guideX, 0), b = toScreen(selPage, guideX, selPage.h); c.drawLine(a[0], a[1], b[0], b[1], line); }
            if (!Float.isNaN(guideY)) { float[] a = toScreen(selPage, 0, guideY), b = toScreen(selPage, selPage.w, guideY); c.drawLine(a[0], a[1], b[0], b[1], line); }
        }
        c.save();
        if (selTurn != 0) c.rotate(selTurn, r.centerX(), r.centerY());
        c.drawRect(r, dash);
        if (!selDragging || selHandle != MOVE) {
            // the turning handle, above the frame
            float[] t = turnHandle(r);
            dash.setPathEffect(null);
            c.drawLine(r.centerX(), t[1] < r.top ? r.top : r.bottom, t[0], t[1], dash);
            paint.setStyle(Paint.Style.FILL);
            paint.setColor(Color.WHITE);
            c.drawCircle(t[0], t[1], 12 * density, paint);
            c.drawCircle(t[0], t[1], 12 * density, dash);
            Icon ic = new Icon("rotate-cw", 13 * density, BLUE);
            ic.setBounds((int) (t[0] - 7 * density), (int) (t[1] - 7 * density), (int) (t[0] + 7 * density), (int) (t[1] + 7 * density));
            ic.draw(c);
            for (float[] h : handles(r)) {
                paint.setColor(Color.WHITE);
                c.drawCircle(h[0], h[1], 8 * density, paint);
                paint.setColor(BLUE);
                c.drawCircle(h[0], h[1], 6 * density, paint);
            }
        }
        c.restore();
        if (selDragging && selHandle == ROTATE) {
            String a = Math.round(((selTurn % 360) + 540) % 360 - 180) + "°";
            paint.setTextSize(14 * density);
            float w = paint.measureText(a) + 20 * density;
            RectF b = new RectF(r.centerX() - w / 2, r.centerY() - 15 * density, r.centerX() + w / 2, r.centerY() + 15 * density);
            paint.setColor(Color.argb(210, 30, 30, 32));
            c.drawRoundRect(b, 15 * density, 15 * density, paint);
            paint.setColor(Color.WHITE);
            c.drawText(a, b.left + 10 * density, b.centerY() + 5 * density, paint);
        }
    }

    RectF screenBox() { return toScreen(selPage, selBox); }
    private float[] turnHandle(RectF r) {
        float y = r.top - 34 * density;
        if (y < topInset + 14 * density) y = r.bottom + 34 * density;
        return new float[] {r.centerX(), y};
    }

    private static float[][] handles(RectF r) {
        float mx = r.centerX(), my = r.centerY();
        return new float[][] {{r.left, r.top}, {mx, r.top}, {r.right, r.top}, {r.right, my}, {r.right, r.bottom}, {mx, r.bottom}, {r.left, r.bottom}, {r.left, my}};
    }

    void clearSelection() {
        boolean had = selBox != null;
        sel.clear();
        selBox = null;
        lifted.clear();
        if (listener != null && had) listener.selection(null);
        invalidate();
    }

    /** the lasso tool's Box mode (else a freehand loop) */
    boolean boxSelect() { return pref("select-box", false); }
    boolean pref(String k, boolean def) { return getContext().getSharedPreferences("orbit", 0).getBoolean(k, def); }
    // (its own name: as an overload of pref, a plain true or false chose the getter above and nothing was kept)
    void setPref(String k, boolean v) { getContext().getSharedPreferences("orbit", 0).edit().putBoolean(k, v).apply(); }

    /** on the selection's frame, dots or inside: start moving it */
    /** on one of the selection's dots (sizing, turning): not writing */
    private boolean onHandle(float x, float y) {
        if (selBox == null) return false;
        RectF r = screenBox();
        float[] t = turnHandle(r);
        if (Math.hypot(x - t[0], y - t[1]) < 20 * density) return true;
        float reach = Math.max(8 * density, Math.min(14 * density, Math.min(r.width(), r.height()) * 0.3f));
        for (float[] h : handles(r)) if (Math.hypot(x - h[0], y - h[1]) < reach) return true;
        return false;
    }
    private boolean grab(float x, float y) {
        if (selBox == null || selPage == null || sel.isEmpty()) return false;
        RectF r = screenBox();
        float[] t = turnHandle(r);
        int h = -2;
        if (Math.hypot(x - t[0], y - t[1]) < 20 * density) h = ROTATE;
        float[][] hs = handles(r);
        // small frames: the dots reach less, so there's still something to drag
        float reach = Math.max(10 * density, Math.min(22 * density, Math.min(r.width(), r.height()) * 0.45f));
        double best = reach;
        if (h == -2) for (int k = 0; k < 8; k++) { double d = Math.hypot(x - hs[k][0], y - hs[k][1]); if (d < best) { best = d; h = k; } }
        RectF in = new RectF(r);
        in.inset(-10 * density, -10 * density);
        if (h == -2 && in.contains(x, y)) h = MOVE;
        if (h == -2) return false;
        selHandle = h;
        selDragging = true;
        selMoved = false;
        selSX = x; selSY = y;
        downX = x; downY = y;
        selOrig.clear();
        for (String id : sel) { EdObj o = model.objs.get(id); if (o != null && !"connector".equals(o.type)) selOrig.put(id, o); }
        selOrigBox = new RectF(selBox);
        guideXs = null;
        guideX = guideY = Float.NaN;
        if (listener != null) listener.selection(null);
        return true;
    }

    private void lassoDown(float x, float y) {
        if (grab(x, y)) return;
        clearSelection();
        selPage = pageAt(x, y, pt);
        if (selPage == null) return;
        lassoing = true;
        downX = x; downY = y;
        lasso.clear();
        lasso.add(pt[0], pt[1], 0);
    }

    static EdObj copy(EdObj o) { return o.dup(); }

    private void lassoMove(float x, float y) {
        float s = scale();
        if (lassoing && selPage != null) {
            double px = (x - offX) / s - selPage.left, py = (y - offY) / s - selPage.top;
            if (boxSelect()) {
                double x0 = lasso.get(0), y0 = lasso.get(1);
                lasso.clear();
                lasso.add(x0, y0, 0); lasso.add(px, y0, 0); lasso.add(px, py, 0); lasso.add(x0, py, 0);
            } else lasso.add(px, py, 0);
            invalidate();
            return;
        }
        if (!selDragging) return;
        if (!selMoved) {
            if (Math.hypot(x - downX, y - downY) < 4 * density) return;
            selMoved = true;
            // drawn on their own from now on (once out of the page's picture)
            lifted.putAll(selOrig);
            dirty.add(selPage.owner);
            nearDirty = true;
        }
        transform(x, y, s);
        edgeX = x; edgeY = y;
        removeCallbacks(edge);
        if (selHandle == MOVE && (y < topInset + 46 * density || y > getHeight() - bottomInset - 46 * density)) postOnAnimation(edge);
        invalidate();
    }

    static double gridSnap(double v) { return Math.round(v / 24) * 24.0; }

    private void transform(float x, float y, float s) {
        double dx = (x - selSX) / s, dy = (y - selSY) / s;
        RectF b = new RectF(selOrigBox);
        double sx = 1, sy = 1;
        double cx = selOrigBox.centerX(), cy = selOrigBox.centerY();
        if (selHandle == ROTATE) {
            float[] c = toScreen(selPage, cx, cy);
            double a = Math.toDegrees(Math.atan2(y - c[1], x - c[0]) - Math.atan2(selSY - c[1], selSX - c[0]));
            // every 45° catches
            double near = Math.round(a / 45) * 45.0;
            if (Math.abs(a - near) < 3.5) { if (selTurn != (float) near) performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK); a = near; }
            selTurn = (float) a;
        } else if (selHandle == MOVE) {
            double[] g = guide(dx, dy);
            dx = g[0]; dy = g[1];
            // Settings › Snap to grid (24 points, as on iPad): a tap that hardly moves leaves them where they are
            if (cfg.raw != null && cfg.raw.optBoolean("snapToGrid", false)) {
                if (Math.hypot(x - selSX, y - selSY) >= 4 * density) {
                    dx = gridSnap(selOrigBox.left + dx) - selOrigBox.left;
                    dy = gridSnap(selOrigBox.top + dy) - selOrigBox.top;
                } else { dx = 0; dy = 0; }
            }
            b.offset((float) dx, (float) dy);
        } else {
            boolean l = selHandle == 0 || selHandle == 6 || selHandle == 7, r = selHandle == 2 || selHandle == 3 || selHandle == 4;
            boolean t = selHandle == 0 || selHandle == 1 || selHandle == 2, bo = selHandle == 4 || selHandle == 5 || selHandle == 6;
            boolean corner = (l || r) && (t || bo);
            if (corner && keepShape()) {
                // corners keep the shape (words, pictures, ink); sides stretch
                double w0 = Math.max(1, selOrigBox.width()), h0 = Math.max(1, selOrigBox.height());
                double k = Math.max((w0 + (r ? dx : -dx)) / w0, (h0 + (bo ? dy : -dy)) / h0);
                k = Math.max(8 / Math.max(w0, h0), k);
                if (l) b.left = (float) (b.right - w0 * k); else b.right = (float) (b.left + w0 * k);
                if (t) b.top = (float) (b.bottom - h0 * k); else b.bottom = (float) (b.top + h0 * k);
            } else {
                if (l) b.left = Math.min(b.right - 8, b.left + (float) dx);
                if (r) b.right = Math.max(b.left + 8, b.right + (float) dx);
                if (t) b.top = Math.min(b.bottom - 8, b.top + (float) dy);
                if (bo) b.bottom = Math.max(b.top + 8, b.bottom + (float) dy);
            }
            sx = selOrigBox.width() > 0.5 ? b.width() / selOrigBox.width() : 1;
            sy = selOrigBox.height() > 0.5 ? b.height() / selOrigBox.height() : 1;
        }
        double cos = Math.cos(Math.toRadians(selTurn)), sin = Math.sin(Math.toRadians(selTurn));
        lifted.clear();
        for (EdObj from : selOrig.values()) {
            EdObj o = from.dup();
            if (selHandle == ROTATE) {
                double ox = from.x - cx, oy = from.y - cy;
                o.x = cx + ox * cos - oy * sin;
                o.y = cy + ox * sin + oy * cos;
                o.rot = ((from.rot + selTurn) % 360 + 360) % 360;
                if (Math.abs(o.rot - 360) < 0.01) o.rot = 0;
                o.stamp();
            } else if (selHandle == MOVE) { o.x = from.x + dx; o.y = from.y + dy; o.stamp(); }
            else {
                o.x = b.left + (from.x - selOrigBox.left) * sx;
                o.y = b.top + (from.y - selOrigBox.top) * sy;
                // a turned item grows evenly (a stretch would skew it)
                double kx = sx, ky = sy;
                if (from.rot % 180 != 0) { if (from.rot % 90 == 0) { kx = sy; ky = sx; } else kx = ky = Math.sqrt(sx * sy); }
                scale(o, from, kx, ky);
                o.touch();
            }
            lifted.put(o.id, o);
        }
        selBox = b;
    }
    private boolean keepShape() { for (EdObj o : selOrig.values()) if (!"shape".equals(o.type) || isTape(o)) return true; return false; }

    /** an item's insides grown by kx, ky */
    static void scale(EdObj o, EdObj from, double kx, double ky) {
        o.w = from.w * kx;
        o.h = from.h * ky;
        double k = Math.sqrt(kx * ky);
        boolean even = Math.abs(kx - ky) < 0.02 * Math.max(kx, ky);
        try {
            if (o.isStroke()) {
                double[] p = from.pts.clone();
                for (int i = 0; i + 1 < p.length; i += 3) { p[i] *= kx; p[i + 1] *= ky; }
                o.pts = p;
                if (even) o.size = Math.max(0.3, from.size * k);
                return;
            }
            JSONObject d = o.j.optJSONObject("data");
            if (d == null) return;
            double[] pts = "shape".equals(o.type) ? Shapes.points(d) : null;
            if (pts != null) { JSONArray a = new JSONArray(); for (int i = 0; i < pts.length; i++) a.put(EdObj.round(pts[i] * (i % 2 == 0 ? kx : ky))); d.put("points", a); }
            if ("text".equals(o.type)) {
                // corners: bigger words; the sides: a wider box, the words flow again
                if (even && Math.abs(kx - 1) > 0.0001) {
                    double fs = Math.max(4, Math.round(from.data().optDouble("fontSize", 20) * k * 10) / 10.0);
                    d.put("fontSize", fs);
                    JSONArray sp = from.data().optJSONArray("spans");
                    if (sp != null) {
                        JSONArray n = new JSONArray(sp.toString());
                        for (int i = 0; i < n.length(); i++) if (n.getJSONObject(i).has("z")) n.getJSONObject(i).put("z", Math.max(4, Math.round(n.getJSONObject(i).optDouble("z") * k * 10) / 10.0));
                        d.put("spans", n);
                    }
                }
                o.w = Math.max(24, o.w);
                o.h = Math.max(o.h, TextDraw.height(d, o.w));
                if (!"sticky".equals(d.optString("variant")) && !"callout".equals(d.optString("variant"))) o.h = TextDraw.height(d, o.w);
            }
        } catch (Exception ignored) {}
    }

    /** lines up with the page's middle and other items' edges as it's dragged */
    private float guideX = Float.NaN, guideY = Float.NaN;
    private double[] guide(double dx, double dy) {
        guideX = guideY = Float.NaN;
        if (!pref("guides", true) || selPage == null) return new double[] {dx, dy};
        if (guideXs == null) {
            List<Float> xs = new ArrayList<>(), ys = new ArrayList<>();
            xs.add((float) selPage.w / 2);
            ys.add((float) selPage.h / 2);
            int n = 0;
            for (EdObj o : model.on(selPage.owner)) {
                if (o.isStroke() || "connector".equals(o.type) || selOrig.containsKey(o.id) || ++n > 80) continue;
                RectF b = o.pageBounds();
                xs.add(b.left); xs.add(b.centerX()); xs.add(b.right);
                ys.add(b.top); ys.add(b.centerY()); ys.add(b.bottom);
            }
            guideXs = xs; guideYs = ys;
        }
        double tol = 5 * density / scale(), bx = tol, by = tol, ox = dx, oy = dy;
        RectF b = selOrigBox;
        for (float g : guideXs) for (float e : new float[] {b.left, b.centerX(), b.right}) { double d = g - (e + ox); if (Math.abs(d) < bx) { bx = Math.abs(d); dx = ox + d; guideX = g; } }
        for (float g : guideYs) for (float e : new float[] {b.top, b.centerY(), b.bottom}) { double d = g - (e + oy); if (Math.abs(d) < by) { by = Math.abs(d); dy = oy + d; guideY = g; } }
        String now = guideX + "|" + guideY;
        if (!now.equals(guideWas) && !now.equals("NaN|NaN")) performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK);
        guideWas = now;
        return new double[] {dx, dy};
    }
    private List<Float> guideXs, guideYs;
    private String guideWas = "";

    /** dragged to the top or bottom of the screen: the pages scroll along */
    private float edgeX, edgeY;
    private final Runnable edge = new Runnable() {
        @Override public void run() {
            if (!selDragging || !selMoved || selHandle != MOVE) return;
            float t = topInset + 46 * density, b = getHeight() - bottomInset - 46 * density, v = edgeY < t ? Math.min(1, (t - edgeY) / (46 * density)) : edgeY > b ? -Math.min(1, (edgeY - b) / (46 * density)) : 0;
            if (v == 0) return;
            float was = offY;
            offY += v * 11 * density;
            clamp();
            if (offY == was) return; // (the end of the notebook)
            selSY += offY - was;
            transform(edgeX, edgeY, scale());
            invalidate();
            postOnAnimation(this);
        }
    };

    private void lassoUp(float x, float y) {
        if (selDragging) {
            selDragging = false;
            removeCallbacks(edge);
            if (!selMoved) {
                lifted.clear();
                // a tap on the only thing selected: type in it, else its menu again
                EdObj o = sel.size() == 1 ? model.objs.get(sel.get(0)) : null;
                if (selHandle == MOVE && typedInk != null && "text".equals(tool) && openTyped()) return;
                if (selHandle == MOVE && o != null && "text".equals(o.type) && listener != null) { EdConfig.Page p = selPage; clearSelection(); listener.textTap(p, 0, 0, o); return; }
                if (listener != null && selBox != null) listener.selection(screenBox());
                return;
            }
            Map<String, EdObj> ch = new LinkedHashMap<>();
            // dropped on another page: it belongs there now
            EdConfig.Page to = selHandle == MOVE ? pageAt((screenBox().left + screenBox().right) / 2, (screenBox().top + screenBox().bottom) / 2, pt) : selPage;
            double mx = 0, my = 0, z = 0;
            if (to != null && to != selPage) { mx = selPage.left - to.left; my = selPage.top - to.top; z = model.nextZ(to.owner); }
            for (EdObj o : lifted.values()) {
                if (to != null && to != selPage) { o.x += mx; o.y += my; o.z = z++; o.setOwner(to.owner); }
                ch.put(o.id, o);
            }
            lifted.clear();
            if (to != null) { dirty.add(selPage.owner); selPage = to; }
            dirty.add(selPage.owner);
            model.commit(ch);
            refreshSelection();
            return;
        }
        if (!lassoing || selPage == null) return;
        lassoing = false;
        double[] poly = lasso.toArray();
        lasso.clear();
        // a tap: the item there
        double far = 0;
        for (int i = 0; i + 1 < poly.length; i += 3) far = Math.max(far, Math.hypot(poly[i] - poly[0], poly[i + 1] - poly[1]) * scale());
        if (far < 8 * density) {
            EdObj o = itemAt(selPage, poly[0], poly[1], true);
            if (o != null && !model.fixed(o)) select(selPage, withGroup(o)); else invalidate();
            return;
        }
        if (poly.length < 9) { invalidate(); return; }
        Shapes.Area area = new Shapes.Area(poly);
        List<String> ids = new ArrayList<>();
        EdObj around = null;
        for (EdObj o : model.on(selPage.owner)) {
            if (model.fixed(o)) continue;
            int m;
            if ("connector".equals(o.type)) { double[] c = Shapes.connector(o, model.objs); m = c != null && area.b.contains((float) (c[0] + c[2]) / 2, (float) (c[1] + c[3]) / 2) ? 1 : 0; }
            else m = area.meets(o);
            if (m == 1) for (String id : withGroup(o)) if (!ids.contains(id)) ids.add(id);
            if (m == 2) around = o;
        }
        // nothing touched, but it's wholly on something: that
        if (ids.isEmpty() && around != null) ids.addAll(withGroup(around));
        select(selPage, ids);
        // nothing of yours circled (a picture or a scan inside the PDF): the area itself can be read or copied
        if (ids.isEmpty() && listener != null) {
            RectF box = null;
            for (int i = 0; i + 1 < poly.length; i += 3) {
                if (box == null) box = new RectF((float) poly[i], (float) poly[i + 1], (float) poly[i], (float) poly[i + 1]);
                else box.union((float) poly[i], (float) poly[i + 1]);
            }
            if (box.width() > 12 && box.height() > 12) listener.area(selPage, box);
        }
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
        // lines joined to something removed go with it
        if (selPage != null) for (EdObj o : model.on(selPage.owner)) if ("connector".equals(o.type) && (sel.contains(o.data().optString("fromId")) || sel.contains(o.data().optString("toId")))) ch.put(o.id, null);
        model.commit(ch);
        clearSelection();
    }

    /** copies with new ids (groups and joined lines point at the copies) */
    static List<EdObj> copies(List<EdObj> from, String owner, double z, double dx, double dy) {
        Map<String, String> ids = new HashMap<>(), groups = new HashMap<>();
        for (EdObj o : from) ids.put(o.id, EdObj.newId());
        List<EdObj> out = new ArrayList<>();
        for (EdObj o : from) {
            EdObj n = o.dup().named(ids.get(o.id));
            if (!o.group().isEmpty()) { if (!groups.containsKey(o.group())) groups.put(o.group(), EdObj.newId()); n.set("groupId", groups.get(o.group())); }
            if ("connector".equals(o.type)) try {
                JSONObject d = n.j.getJSONObject("data");
                d.put("fromId", ids.getOrDefault(d.optString("fromId"), d.optString("fromId")));
                d.put("toId", ids.getOrDefault(d.optString("toId"), d.optString("toId")));
            } catch (Exception ignored) {}
            else { n.x += dx; n.y += dy; }
            n.setOwner(owner);
            n.z = z++;
            n.stamp();
            out.add(n);
        }
        return out;
    }

    void duplicateSelection() {
        if (selPage == null) return;
        place(copies(selected(), selPage.owner, model.nextZ(selPage.owner), 20, 20), selPage);
    }
    /** new items on a page, selected */
    void place(List<EdObj> list, EdConfig.Page p) {
        Map<String, EdObj> ch = new LinkedHashMap<>();
        List<String> ids = new ArrayList<>();
        for (EdObj o : list) { ch.put(o.id, o); ids.add(o.id); }
        model.commit(ch);
        // (their pictures: the originals' until the web draws them)
        select(p, ids);
    }

    // MARK: touches

    private Boolean hasPen;
    /** a device without a pen: fingers write (unless Settings says pen only) */
    boolean penDevice() {
        if (hasPen == null) {
            hasPen = false;
            for (int id : android.view.InputDevice.getDeviceIds()) { android.view.InputDevice d = android.view.InputDevice.getDevice(id); if (d != null && d.supportsSource(android.view.InputDevice.SOURCE_STYLUS)) hasPen = true; }
            if (getContext().getSharedPreferences("orbit", 0).getBoolean("orbit-pen-seen", false)) hasPen = true;
        }
        return hasPen;
    }
    boolean fingerWrites() { return "finger-draw".equals(cfg.inputMode) || !"pencil-only".equals(cfg.inputMode) && !penDevice(); }

    private boolean drawsWith(MotionEvent e, int i) {
        int t = e.getToolType(i);
        if (t == MotionEvent.TOOL_TYPE_STYLUS || t == MotionEvent.TOOL_TYPE_ERASER || t == MotionEvent.TOOL_TYPE_MOUSE) return true;
        return fingerWrites();
    }

    @Override public boolean onHoverEvent(MotionEvent e) {
        boolean pen = e.getToolType(0) == MotionEvent.TOOL_TYPE_STYLUS;
        if (pen) penButton((e.getButtonState() & MotionEvent.BUTTON_STYLUS_PRIMARY) != 0, e.getX(), e.getY());
        hovering = pen && e.getActionMasked() != MotionEvent.ACTION_HOVER_EXIT;
        eraserX = hovering ? e.getX() : -1;
        eraserY = e.getY();
        invalidate();
        return pen || super.onHoverEvent(e);
    }

    // the S Pen's button, clicked in the air (the iPad's Pencil double tap and squeeze):
    // once = the eraser and back, twice = a small tool picker where the pen is
    private boolean buttonDown;
    private long buttonAt;
    private int clicks;
    private float clickX, clickY;
    private final Runnable clicked = () -> { int n = clicks; clicks = 0; if (listener != null && n > 0) listener.penButton(n, clickX, clickY); };
    void penButton(boolean down, float x, float y) {
        if (down == buttonDown) return;
        buttonDown = down;
        long now = android.os.SystemClock.uptimeMillis();
        if (down) buttonAt = now;
        else if (now - buttonAt < 500) {
            clickX = x; clickY = y;
            clicks++;
            removeCallbacks(clicked);
            postDelayed(clicked, clicks > 1 ? 0 : 350);
        }
    }

    // a finger swiped in from the left edge opens the pages
    private float swipeX = -1, swipeY;
    private boolean edge(MotionEvent e) {
        int act = e.getActionMasked();
        if (act == MotionEvent.ACTION_DOWN) swipeX = !drawsWith(e, 0) && e.getX() < 24 * density ? e.getX() : -1;
        if (act == MotionEvent.ACTION_DOWN) { swipeY = e.getY(); return swipeX >= 0; }
        if (swipeX < 0) return false;
        if (act == MotionEvent.ACTION_MOVE && e.getX() - swipeX > 48 * density && Math.abs(e.getY() - swipeY) < e.getX() - swipeX) { swipeX = -1; edgeDone = true; if (listener != null) listener.edgeSwipe(); }
        // gone up or down instead: an ordinary scroll after all
        else if (act == MotionEvent.ACTION_MOVE && Math.abs(e.getY() - swipeY) > 24 * density) { swipeX = -1; MotionEvent down = MotionEvent.obtain(e); down.setAction(MotionEvent.ACTION_DOWN); edgeOff = true; onTouchEvent(down); edgeOff = false; down.recycle(); }
        if (act == MotionEvent.ACTION_UP || act == MotionEvent.ACTION_CANCEL || act == MotionEvent.ACTION_POINTER_DOWN) swipeX = -1;
        return true;
    }
    private boolean edgeDone, edgeOff;

    @Override public boolean onGenericMotionEvent(MotionEvent e) {
        // mouse wheel / trackpad: scroll; with Ctrl: zoom
        if (e.getActionMasked() == MotionEvent.ACTION_SCROLL) {
            float v = e.getAxisValue(MotionEvent.AXIS_VSCROLL), h = e.getAxisValue(MotionEvent.AXIS_HSCROLL);
            if ((e.getMetaState() & android.view.KeyEvent.META_CTRL_ON) != 0) zoomTo(zoom * (v > 0 ? 1.12f : 1 / 1.12f), e.getX(), e.getY());
            else { offY += v * 64 * density; offX -= h * 64 * density; clamp(); invalidate(); }
            gesturing = true;
            later();
            return true;
        }
        return super.onGenericMotionEvent(e);
    }

    private Overlay using;
    @SuppressLint("ClickableViewAccessibility")
    @Override public boolean onTouchEvent(MotionEvent e) {
        int act = e.getActionMasked();
        if (act == MotionEvent.ACTION_DOWN) edgeDone = false;
        if (edgeDone) return true;
        if (!edgeOff && edge(e)) return true;
        if (act == MotionEvent.ACTION_DOWN) {
            fingers = 1; fingersAt = e.getEventTime(); fingersMoved = false;
            hovering = false;
            int tt = e.getToolType(0);
            boolean pen = tt == MotionEvent.TOOL_TYPE_STYLUS || tt == MotionEvent.TOOL_TYPE_ERASER;
            if (pen) {
                if (hasPen == null || !hasPen) { hasPen = true; getContext().getSharedPreferences("orbit", 0).edit().putBoolean("orbit-pen-seen", true).apply(); }
                if (listener != null) listener.stylusSeen();
                // every point the pen reports, as it reports it
                requestUnbufferedDispatch(e);
            }
            using = null;
            for (int i = overlays.size() - 1; i >= 0; i--) if (overlays.get(i).touch(e)) { using = overlays.get(i); return true; }
            boolean side = pen && ((e.getButtonState() & MotionEvent.BUTTON_STYLUS_PRIMARY) != 0 || tt == MotionEvent.TOOL_TYPE_ERASER);
            drawPointer = e.getPointerId(0);
            float x = e.getX(), y = e.getY();
            writeInto = null;
            if (writeText != null) writeText.penDown();
            // a pen writing on the selected text box: the words go into the box (its handles still size and turn it)
            if (!side && pen && writeText != null && WriteText.intoBoxes(getContext()) && cfg.isInk(tool) && !"highlighter".equals(tool) && sel.size() == 1 && selPage != null
                    && pageAt(x, y, pt) == selPage && writeText.takes(model.objs.get(sel.get(0)), pt[0], pt[1]) && !onHandle(x, y)) {
                writeInto = sel.get(0);
                startStroke(e, 0);
                return true;
            }
            if (!side) {
                // the frame of what's selected moves with any tool
                if (selBox != null && (!cfg.isInk(tool) || !drawsWith(e, 0) || screenNear(x, y)) && grab(x, y)) return true;
                if ("lasso".equals(tool)) { lassoDown(x, y); return true; }
                if (selBox != null && drawsWith(e, 0)) { clearSelection(); if (!pen) { down(e); return true; } }
                if ("laser".equals(tool) && drawsWith(e, 0)) {
                    lasering = true;
                    if (!"stay".equals(laserMode()) && !"dot".equals(laserLook())) laserPts.clear();
                    laserPoint(x, y, true);
                    invalidate();
                    return true;
                }
                if ("text".equals(tool) || "connector".equals(tool)) { tapping = true; tapX = x; tapY = y; down(e); return true; }
                if (("shape".equals(tool) || "tape".equals(tool) || "underline".equals(tool)) && drawsWith(e, 0)) {
                    selPage = pageAt(x, y, pt);
                    if (selPage != null) {
                        shaping = true;
                        double[] a = "shape".equals(tool) && Shapes.open(Shapes.kind(cfg)) ? snapEnd(pt[0], pt[1]) : pt;
                        shX0 = shX1 = a[0]; shY0 = shY1 = a[1];
                    }
                    return true;
                }
            }
            if ((side || cfg.isInk(tool) || "eraser".equals(tool)) && drawsWith(e, 0)) {
                if (side || "eraser".equals(tool)) startErase(e, 0); else startStroke(e, 0);
                return true;
            }
            down(e);
            return true;
        }
        if (using != null) { using.touch(e); if (act == MotionEvent.ACTION_UP || act == MotionEvent.ACTION_CANCEL) using = null; return true; }
        if (act == MotionEvent.ACTION_POINTER_DOWN) fingers = Math.max(fingers, e.getPointerCount());
        // (a pen among them, or anything drawn: never an undo tap)
        for (int i = 0; i < e.getPointerCount(); i++) if (e.getToolType(i) != MotionEvent.TOOL_TYPE_FINGER) fingersMoved = true;
        if (act == MotionEvent.ACTION_POINTER_DOWN && e.getPointerCount() == 2) { fingerX[0] = e.getX(0); fingerY[0] = e.getY(0); }
        if (act == MotionEvent.ACTION_MOVE && fingers >= 2 && Math.hypot(e.getX(0) - fingerX[0], e.getY(0) - fingerY[0]) > 14 * density) fingersMoved = true;
        if (lasering) {
            int i = e.findPointerIndex(drawPointer);
            if (act == MotionEvent.ACTION_MOVE && i >= 0) {
                for (int h = 0; h < e.getHistorySize(); h++) laserPoint(e.getHistoricalX(i, h), e.getHistoricalY(i, h), false);
                laserPoint(e.getX(i), e.getY(i), false);
                while (laserPts.size() > 1200) laserPts.remove(0);
                invalidate();
            } else if (ends(e)) { lasering = false; laserUp = SystemClock.uptimeMillis(); invalidate(); }
            return true;
        }
        if (tapping) {
            if (act == MotionEvent.ACTION_MOVE && Math.hypot(e.getX() - tapX, e.getY() - tapY) > 12 * density) tapping = false;
            else if (act == MotionEvent.ACTION_UP) {
                tapping = false;
                EdConfig.Page p = pageAt(tapX, tapY, pt);
                MotionEvent c = MotionEvent.obtain(e); c.setAction(MotionEvent.ACTION_CANCEL); gestures.onTouchEvent(c); c.recycle();
                if (e.getEventTime() - e.getDownTime() > 450 || p == null) return true;
                if (addPage.contains(tapX, tapY)) return fingerTap(tapX, tapY, true);
                if ("connector".equals(tool)) connectTap(p, pt[0], pt[1]); else textTapAt(p, pt[0], pt[1]);
                return true;
            } else if (act == MotionEvent.ACTION_POINTER_DOWN || act == MotionEvent.ACTION_CANCEL) tapping = false;
            pass(e);
            return true;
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
            if (act == MotionEvent.ACTION_CANCEL || act == MotionEvent.ACTION_POINTER_DOWN && finger(e, drawPointer)) { shaping = false; invalidate(); if (act == MotionEvent.ACTION_CANCEL) return true; restart(e); }
            return true;
        }
        if (lassoing || selDragging) {
            int i = e.findPointerIndex(drawPointer);
            if (act == MotionEvent.ACTION_MOVE && i >= 0) { lassoMove(e.getX(i), e.getY(i)); return true; }
            if (act == MotionEvent.ACTION_UP || act == MotionEvent.ACTION_CANCEL) { lassoUp(e.getX(), e.getY()); return true; }
            if (act == MotionEvent.ACTION_POINTER_DOWN && lassoing && finger(e, drawPointer)) { lassoing = false; lasso.clear(); invalidate(); restart(e); }
            return true;
        }
        if (drawing || erasing) {
            // (with a pen down, palms and fingers are nobody; a second finger soon after a finger started was a pinch)
            if (act == MotionEvent.ACTION_POINTER_DOWN) {
                if (finger(e, drawPointer) && (erasing || live.size() < 36)) { if (drawing) cancelStroke(); else endErase(); restart(e); }
                return true;
            }
            int i = e.findPointerIndex(drawPointer);
            if (act == MotionEvent.ACTION_MOVE && i >= 0) { if (drawing) moveStroke(e, i); else moveErase(e, i); return true; }
            if (ends(e)) { if (!drawing) endErase(); else if (act == MotionEvent.ACTION_CANCEL) cancelStroke(); else endStroke(); }
            return true;
        }
        // palm first, then the S Pen: the pen writes (the palm's scroll stops)
        if (act == MotionEvent.ACTION_POINTER_DOWN) {
            int ai = e.getActionIndex(), tt = e.getToolType(ai);
            boolean pen = tt == MotionEvent.TOOL_TYPE_STYLUS || tt == MotionEvent.TOOL_TYPE_ERASER;
            if (pen && (cfg.isInk(tool) || "eraser".equals(tool))) {
                scroller.forceFinished(true);
                MotionEvent c = MotionEvent.obtain(e); c.setAction(MotionEvent.ACTION_CANCEL); gestures.onTouchEvent(c); scaler.onTouchEvent(c); c.recycle();
                drawPointer = e.getPointerId(ai);
                if ("eraser".equals(tool) || tt == MotionEvent.TOOL_TYPE_ERASER) startErase(e, ai); else startStroke(e, ai);
                return true;
            }
        }
        pass(e);
        if (act == MotionEvent.ACTION_UP) {
            if (fingers >= 2 && !fingersMoved && e.getEventTime() - fingersAt < 260 && listener != null) listener.send(fingers == 2 ? "tap-undo" : "tap-redo");
            later();
        } else if (act == MotionEvent.ACTION_CANCEL) later();
        return true;
    }
    private boolean screenNear(float x, float y) { RectF r = screenBox(); r.inset(-14 * density, -14 * density); float[] t = turnHandle(screenBox()); return r.contains(x, y) || Math.hypot(x - t[0], y - t[1]) < 20 * density; }
    private static boolean finger(MotionEvent e, int id) { int i = e.findPointerIndex(id); return i >= 0 && e.getToolType(i) == MotionEvent.TOOL_TYPE_FINGER; }
    private boolean ends(MotionEvent e) { int a = e.getActionMasked(); return a == MotionEvent.ACTION_UP || a == MotionEvent.ACTION_CANCEL || a == MotionEvent.ACTION_POINTER_UP && e.getPointerId(e.getActionIndex()) == drawPointer; }
    private void down(MotionEvent e) { scaler.onTouchEvent(e); gestures.onTouchEvent(e); }
    private void pass(MotionEvent e) { scaler.onTouchEvent(e); if (!scaler.isInProgress()) gestures.onTouchEvent(e); }
    /** a second finger came: what was a drawing is a pinch or scroll from here */
    private void restart(MotionEvent e) {
        MotionEvent d = MotionEvent.obtain(e.getDownTime(), e.getEventTime(), MotionEvent.ACTION_DOWN, e.getX(0), e.getY(0), 0);
        down(d);
        d.recycle();
        pass(e);
    }

    final double[] pt = new double[2];

    private void textTapAt(EdConfig.Page p, double x, double y) {
        if (listener == null) return;
        // words typed in My handwriting: like a text box — a tap selects them, a tap on them again types
        List<String> ink = typedInk == null ? null : typedInk.at(p, x, y);
        if (ink != null) { select(p, ink); return; }
        EdObj o = itemAt(p, x, y, false);
        if (o != null && cardTap(o, x, y)) return;
        if (o != null && (!"text".equals(o.type) || model.fixed(o))) o = null;
        listener.textTap(p, x, y, o);
    }

    private double pressureOf(MotionEvent e, int i, int h) {
        float p = h < 0 ? e.getPressure(i) : e.getHistoricalPressure(i, h);
        int t = e.getToolType(i);
        if (t != MotionEvent.TOOL_TYPE_STYLUS && t != MotionEvent.TOOL_TYPE_ERASER) return 0.5;
        // Pencil pressure: soft (a light hand gets bold lines), normal, firm (press harder for bold)
        return Math.max(0.05, Math.min(1, p * pressureGain));
    }
    float pressureGain = 1;
    static float gain(String feel) { return "soft".equals(feel) ? 1.4f : "firm".equals(feel) ? 0.7f : 1; }

    private void startStroke(MotionEvent e, int i) {
        float[] q = onRuler(e.getX(i), e.getY(i), true);
        livePage = pageAt(q[0], q[1], pt);
        if (livePage == null) return;
        drawing = true;
        held = null;
        live.clear();
        live.add(pt[0], pt[1], pressureOf(e, i, -1));
        steadyX = pt[0]; steadyY = pt[1];
        holdX = e.getX(i); holdY = e.getY(i);
        rearm();
        rebuildLive();
    }
    private float[] onRuler(float x, float y, boolean first) { return ruler != null ? ruler.guide(x, y, first) : new float[] {x, y}; }

    private void rearm() { main.removeCallbacks(hold); if (pref("hold-shape", true)) main.postDelayed(hold, 550); }

    private void moveStroke(MotionEvent e, int i) {
        float x = e.getX(i), y = e.getY(i);
        if (held != null) { adjustHeld(x, y); return; }
        for (int h = 0; h < e.getHistorySize(); h++) addLive(e.getHistoricalX(i, h), e.getHistoricalY(i, h), pressureOf(e, i, h));
        addLive(x, y, pressureOf(e, i, -1));
        if (Math.hypot(x - holdX, y - holdY) > 3.5 * density) { holdX = x; holdY = y; rearm(); }
        rebuildLive();
    }

    private void addLive(float sx, float sy, double p) {
        float s = scale();
        float[] q = onRuler(sx, sy, false);
        double px = (q[0] - offX) / s - livePage.left, py = (q[1] - offY) / s - livePage.top;
        // Stabilization: the line follows the pen a little behind
        double k = 1 - 0.86 * Math.max(0, Math.min(1, cfg.options.optDouble("stabilization", 0)));
        steadyX += (px - steadyX) * k; steadyY += (py - steadyY) * k;
        px = steadyX; py = steadyY;
        int n = live.size();
        if (n >= 3 && Math.hypot(px - live.get(n - 3), py - live.get(n - 2)) < 0.25) return;
        live.add(px, py, p);
    }

    private void rebuildLive() {
        String t = liveTool();
        EdConfig.InkOpt o = cfg.ink.get(t);
        double size = o != null ? o.size : 2;
        double[] pts = live.toArray();
        if (pts.length == 3) pts = new double[] {pts[0], pts[1], pts[2], pts[0] + 0.1, pts[1] + 0.1, pts[2]};
        livePath = EdObj.toPath(Ink.outline(pts, t, size, true, false));
        invalidate();
    }

    /** held still for about half a second: the stroke becomes a clean line, box, oval or polygon */
    private void recogniseHeld() {
        if (!drawing || held != null || livePage == null) return;
        Shapes.Found f = Shapes.recognise(live.toArray());
        if (f == null) return;
        if (f.kind.equals("line")) {
            double tol = 16 * density / scale();
            double[] a = Shapes.snap(f.p[0], f.p[1], model.on(livePage.owner), tol), b = Shapes.snap(f.p[2], f.p[3], model.on(livePage.owner), tol);
            if (b[0] == f.p[2] && b[1] == f.p[3]) { if (Math.abs(b[1] - a[1]) < Math.abs(b[0] - a[0]) * 0.05) b[1] = a[1]; else if (Math.abs(b[0] - a[0]) < Math.abs(b[1] - a[1]) * 0.05) b[0] = a[0]; }
            f.p = new double[] {a[0], a[1], b[0], b[1]};
        } else if (f.kind.equals("ellipse") || f.kind.equals("rect")) {
            double m = (f.p[2] + f.p[3]) / 2;
            if (Math.abs(f.p[2] - f.p[3]) < m * 0.12) { f.p[0] += (f.p[2] - m) / 2; f.p[1] += (f.p[3] - m) / 2; f.p[2] = f.p[3] = m; }
        }
        held = f;
        heldTurn = 0;
        heldBase = f.p.clone();
        heldGrab = new double[] {live.get(live.size() - 3), live.get(live.size() - 2)};
        performHapticFeedback(HapticFeedbackConstants.CONTEXT_CLICK);
        invalidate();
    }

    /** still held: the line's end follows the pen; other shapes grow from their middle */
    private void adjustHeld(float sx, float sy) {
        float s = scale();
        double x = (sx - offX) / s - livePage.left, y = (sy - offY) / s - livePage.top;
        if (held.kind.equals("line")) { double[] b = Shapes.snap(x, y, model.on(livePage.owner), 12 * density / s); held.p = new double[] {heldBase[0], heldBase[1], b[0], b[1]}; invalidate(); return; }
        double cx = 0, cy = 0;
        boolean box = !held.kind.equals("polygon");
        if (box) { cx = heldBase[0] + heldBase[2] / 2; cy = heldBase[1] + heldBase[3] / 2; }
        else { for (int i = 0; i < heldBase.length; i += 2) { cx += heldBase[i]; cy += heldBase[i + 1]; } cx /= heldBase.length / 2.0; cy /= heldBase.length / 2.0; }
        double d0 = Math.hypot(heldGrab[0] - cx, heldGrab[1] - cy);
        if (d0 * s <= 8 * density) return; // the pen sat on the middle: nothing to measure from
        double k = Math.hypot(x - cx, y - cy) / d0;
        k = Math.abs(k - 1) < 0.04 ? 1 : Math.max(0.1, k);
        double turn = Math.atan2(y - cy, x - cx) - Math.atan2(heldGrab[1] - cy, heldGrab[0] - cx);
        turn = Math.IEEEremainder(turn, 2 * Math.PI);
        if (Math.abs(turn) < Math.toRadians(4)) turn = 0;
        double[] p = new double[heldBase.length];
        if (box) p = new double[] {cx - heldBase[2] * k / 2, cy - heldBase[3] * k / 2, heldBase[2] * k, heldBase[3] * k};
        else for (int i = 0; i < p.length; i += 2) {
            double dx = (heldBase[i] - cx) * k, dy = (heldBase[i + 1] - cy) * k;
            p[i] = cx + dx * Math.cos(turn) - dy * Math.sin(turn); p[i + 1] = cy + dx * Math.sin(turn) + dy * Math.cos(turn);
        }
        held.p = p;
        heldTurn = box ? turn : 0;
        invalidate();
    }

    /** a box or oval as it was turned: about its middle, saved as a turn about its top-left corner */
    private static EdObj turned(EdObj o, double turn) {
        if (turn == 0) return o;
        double cx = o.x + o.w / 2, cy = o.y + o.h / 2, co = Math.cos(turn), si = Math.sin(turn);
        o.x = cx - o.w / 2 * co + o.h / 2 * si;
        o.y = cy - o.w / 2 * si - o.h / 2 * co;
        o.rot = Math.toDegrees(turn);
        o.set("x", o.x); o.set("y", o.y); o.set("rotation", o.rot);
        return o;
    }

    private void commitHeld() {
        Shapes.Found f = held;
        double turn = heldTurn;
        EdConfig.Page page = livePage;
        String t = liveTool();
        EdConfig.InkOpt o = cfg.ink.get(t);
        cancelStroke();
        try {
            JSONObject d = new JSONObject();
            d.put("kind", f.kind); d.put("stroke", o != null ? o.color : "#1d1d1f"); d.put("fill", ""); d.put("strokeWidth", o != null ? Math.max(1, o.size) : 2);
            double op = Ink.preset(t).opacity;
            if (op < 0.99) d.put("opacity", op);
            double z = model.nextZ(page.owner);
            if (f.kind.equals("rect")) d.put("radius", 6);
            one(f.kind.equals("rect") || f.kind.equals("ellipse") ? turned(Shapes.make(page.owner, z, f.p[0], f.p[1], f.p[2], f.p[3], d), turn) : Shapes.fromPoints(page.owner, z, f.kind, f.p, d));
        } catch (Exception ignored) {}
    }

    private void cancelStroke() {
        drawing = false;
        held = null;
        main.removeCallbacks(hold);
        live.clear();
        livePath = null;
        livePage = null;
        invalidate();
    }

    /** scratch-outs so far (the self-test counts them) */
    int scratched;
    /** strokes finished (the lined-up ones are kept as such for finger taps) */
    private void endStroke() {
        if (held != null) { commitHeld(); return; }
        main.removeCallbacks(hold);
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
        double[] pts = Ink.smooth(raw, Ink.step(size), 0.4);
        pts = Ink.steadyLiftOff(pts);
        boolean lined = ruler != null && ruler.used();
        if ("highlighter".equals(t) && cfg.highlighterStraight) {
            double[] st = Ink.straighten(pts, scale() / density);
            if (st != null) { pts = st; lined = true; }
        }
        // a scribble over ink: that ink is erased (scribble and all), one undo step
        boolean toText = writeText != null && !"pencil".equals(t) && !"highlighter".equals(t) && (writeInto != null || WriteText.on(getContext()));
        // (writing into text has its own scratch-out)
        if (!lined && !toText && Scratch.on(getContext()) && Scratch.isScribble(pts, scale() / density)) {
            List<String> hits = Scratch.targets(model, pts, page.owner, size);
            if (!hits.isEmpty()) {
                Map<String, EdObj> gone = new HashMap<>();
                for (String id : hits) gone.put(id, null);
                model.commit(gone);
                performHapticFeedback(HapticFeedbackConstants.CONTEXT_CLICK);
                scratched++;
                invalidate();
                return;
            }
        }
        EdObj s = EdObj.newStroke(page.owner, model.nextZ(page.owner), pts, t, color, size, true);
        if (lined) try { s.j.getJSONObject("data").put("lined", true); } catch (Exception ignored) {}
        one(s);
        if (toText) writeText.queue(s.id, page, writeInto);
    }

    // MARK: erasing

    private void startErase(MotionEvent e, int i) {
        erasing = true;
        eraseLastX = Double.NaN;
        model.beginGesture();
        moveErase(e, i);
    }

    /** the bar's three eraser sizes (kept on this device); the one in use changes with its slider */
    double[] eraserSizes() {
        String[] p = getContext().getSharedPreferences("orbit", 0).getString("eraser-sizes", "10,24,48").split(",");
        return p.length == 3 ? new double[] {Double.parseDouble(p[0]), Double.parseDouble(p[1]), Double.parseDouble(p[2])} : new double[] {10, 24, 48};
    }
    int eraserSlot() { return getContext().getSharedPreferences("orbit", 0).getInt("eraser-slot", 1); }
    void useEraserSize(int slot) { getContext().getSharedPreferences("orbit", 0).edit().putInt("eraser-slot", slot).apply(); cfg.eraserSize = eraserSizes()[slot]; }
    void setEraserSize(double v) {
        double[] z = eraserSizes();
        z[Math.max(0, Math.min(2, eraserSlot()))] = v;
        getContext().getSharedPreferences("orbit", 0).edit().putString("eraser-sizes", z[0] + "," + z[1] + "," + z[2]).apply();
    }
    private boolean erasable(EdObj o) {
        String only = cfg.eraserOnly;
        if (model.fixed(o)) return false;
        if (o.isStroke()) {
            boolean marker = "highlighter".equals(o.tool), pencil = "pencil".equals(o.tool);
            switch (only) { case "all": return true; case "pen": return !marker && !pencil; case "highlighter": return marker; case "pencil": return pencil; default: return false; }
        }
        // text boxes and pictures go only when picked
        if ("text".equals(only)) return "text".equals(o.type);
        if ("pictures".equals(only)) return "image".equals(o.type);
        return ("all".equals(only) || "shapes".equals(only)) && "shape".equals(o.type) && !isTape(o);
    }
    private static boolean near(EdObj o, double x, double y, double r) {
        RectF b = o.pageBounds();
        return x >= b.left - r && x <= b.right + r && y >= b.top - r && y <= b.bottom + r;
    }
    /** the eraser on a shape: its line, or anywhere on it when it's filled */
    private static boolean onShape(EdObj o, double x, double y, double r) {
        RectF b = o.pageBounds();
        double sw = o.data().optDouble("strokeWidth", 2) / 2 + r;
        if (x < b.left - sw || x > b.right + sw || y < b.top - sw || y > b.bottom + sw) return false;
        double[] q = o.local(x, y), p = Shapes.points(o.data());
        String kind = o.data().optString("kind", "rect"), fill = o.data().optString("fill", "");
        boolean open = kind.equals("line") || kind.equals("arrow");
        if (!fill.isEmpty() && !open) return q[0] >= 0 && q[1] >= 0 && q[0] <= o.w && q[1] <= o.h;
        if (kind.equals("ellipse")) { p = new double[66]; for (int i = 0; i <= 32; i++) { double a = i / 32.0 * 2 * Math.PI; p[i * 2] = o.w / 2 + o.w / 2 * Math.cos(a); p[i * 2 + 1] = o.h / 2 + o.h / 2 * Math.sin(a); } }
        else if (p == null || p.length < 4) p = new double[] {0, 0, o.w, 0, o.w, o.h, 0, o.h, 0, 0};
        for (int i = 0; i + 3 < p.length; i += 2) if (EdObj.segDist(q[0], q[1], p[i], p[i + 1], p[i + 2], p[i + 3]) <= sw) return true;
        int n = p.length;
        return kind.equals("polygon") && EdObj.segDist(q[0], q[1], p[n - 2], p[n - 1], p[0], p[1]) <= sw;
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
            int steps = Math.min(80, Math.max(1, (int) Math.ceil(d / (r * 0.6))));
            for (int k = 1; k <= steps; k++) samples.add(new double[] {eraseLastX + (x - eraseLastX) * k / steps, eraseLastY + (y - eraseLastY) * k / steps});
        } else samples.add(new double[] {x, y});
        eraseLastX = x;
        eraseLastY = y;
        boolean partial = "partial".equals(cfg.eraserMode);
        for (double[] s : samples) {
            Map<String, EdObj> ch = new LinkedHashMap<>();
            for (EdObj o : new ArrayList<>(model.on(p.owner))) {
                if (!erasable(o)) continue;
                if (o.isStroke() ? !o.hit(s[0], s[1], r) : "shape".equals(o.type) ? !onShape(o, s[0], s[1], r) : !near(o, s[0], s[1], r)) continue;
                ch.put(o.id, null);
                if (partial && o.isStroke()) for (double[] run : split(o, s[0], s[1], r)) { EdObj n = o.piece(run); ch.put(n.id, n); }
            }
            model.commit(ch);
        }
        invalidate();
    }

    /** the parts of a stroke outside the eraser circle (page coordinates) */
    private static List<double[]> split(EdObj o, double cx, double cy, double r) {
        List<double[]> runs = new ArrayList<>();
        Ink.DoubleList cur = new Ink.DoubleList(64);
        double rr = r + o.size / 2;
        for (int i = 0; i + 2 < o.pts.length; i += 3) {
            double[] q = o.toPage(o.pts[i], o.pts[i + 1]);
            double x = q[0], y = q[1];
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
        if (listener != null) listener.send("erased");
    }

    /** everything written on a page */
    int clearPage(EdConfig.Page p, boolean inkOnly) {
        Map<String, EdObj> ch = new LinkedHashMap<>();
        for (EdObj o : model.on(p.owner)) if (!model.fixed(o) && (!inkOnly || o.isStroke())) ch.put(o.id, null);
        model.commit(ch);
        return ch.size();
    }

    @Override protected void onWindowVisibilityChanged(int vis) { super.onWindowVisibilityChanged(vis); gifs.still(vis != VISIBLE); }
    @Override protected void onDetachedFromWindow() { gifs.still(true); super.onDetachedFromWindow(); }
}
