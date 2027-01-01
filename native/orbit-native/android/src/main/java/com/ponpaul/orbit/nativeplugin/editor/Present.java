package com.ponpaul.orbit.nativeplugin.editor;

import android.annotation.SuppressLint;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.RectF;
import android.graphics.Bitmap;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.View;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;
import java.util.ArrayList;
import java.util.List;
import org.json.JSONObject;

/** a page at a time, the whole screen: swipe or tap the sides to turn, the pen is a pointer that fades */
@SuppressLint("ViewConstructor")
final class Present extends FrameLayout {
    private static Present now;
    private final EditorScreen s;
    private final Ui ui;
    private int at;
    private Bitmap page;
    private final TextView count;
    private final LinearLayout bar;
    private float x0, y0;
    private final List<float[]> trail = new ArrayList<>();
    private long up;
    private boolean pointing;
    private final Paint p = new Paint(Paint.ANTI_ALIAS_FLAG | Paint.FILTER_BITMAP_FLAG);

    static void open(EditorScreen s) { s.typing.finish(); s.pages.clearSelection(); now = new Present(s); s.addView(now, new LayoutParams(-1, -1)); now.setElevation(s.ui.px(30)); OrbitShell.systemBars((android.app.Activity) s.getContext(), Color.BLACK, Color.BLACK, true); }
    static boolean on(EditorScreen s) { return now != null && now.getParent() == s; }
    static boolean close(EditorScreen s) {
        if (now == null || now.s != s) return false;
        s.pages.goTo(now.at, false);
        s.removeView(now);
        now = null;
        OrbitShell.systemBars((android.app.Activity) s.getContext(), s.ui.desk, s.ui.desk, s.cfg.dark);
        return true;
    }
    /** a keyboard or clicker: arrows and Space turn, Esc stops */
    static boolean key(EditorScreen s, int k) {
        if (now == null || now.s != s) return false;
        switch (k) {
            case android.view.KeyEvent.KEYCODE_DPAD_LEFT: case android.view.KeyEvent.KEYCODE_DPAD_UP: case android.view.KeyEvent.KEYCODE_PAGE_UP: now.turn(-1); return true;
            case android.view.KeyEvent.KEYCODE_DPAD_RIGHT: case android.view.KeyEvent.KEYCODE_DPAD_DOWN: case android.view.KeyEvent.KEYCODE_PAGE_DOWN: case android.view.KeyEvent.KEYCODE_SPACE: now.turn(1); return true;
            case android.view.KeyEvent.KEYCODE_ESCAPE: close(s); return true;
            default: return false;
        }
    }
    /** a sharper picture from the web app, when it comes */
    static void rendered(JSONObject o) {}

    private Present(EditorScreen s) {
        super(s.getContext());
        this.s = s; ui = s.ui;
        at = s.pages.currentPage();
        setBackgroundColor(Color.BLACK);
        setWillNotDraw(false);
        setClickable(true);
        bar = ui.row();
        bar.setBackground(ui.round(Color.argb(200, 40, 40, 43), 24, false));
        bar.setPadding(ui.px(6), 0, ui.px(6), 0);
        bar.addView(ui.icon("chevron-left", "Previous page", 20, Color.WHITE, () -> turn(-1)), ui.size(46, 46));
        count = ui.text("", 15, Color.WHITE);
        count.setGravity(Gravity.CENTER);
        bar.addView(count, ui.size(74, 46));
        bar.addView(ui.icon("chevron-right", "Next page", 20, Color.WHITE, () -> turn(1)), ui.size(46, 46));
        bar.addView(ui.icon("x", "Stop presenting", 20, Color.WHITE, () -> close(s)), ui.size(46, 46));
        LayoutParams lp = new LayoutParams(-2, ui.px(46), Gravity.BOTTOM | Gravity.CENTER_HORIZONTAL);
        lp.bottomMargin = s.navBottom + ui.px(16);
        addView(bar, lp);
    }
    @Override protected void onSizeChanged(int w, int h, int ow, int oh) { load(); }
    private void turn(int d) { int n = Math.max(0, Math.min(s.cfg.pages.size() - 1, at + d)); if (n == at) return; at = n; trail.clear(); load(); }
    private final Runnable later = this::load;
    private void load() {
        if (getWidth() == 0) return;
        EdConfig.Page q = s.cfg.pages.get(at);
        float k = (float) Math.min(getWidth() / q.w, getHeight() / q.h);
        try { page = s.pages.picture(q, new RectF(0, 0, (float) q.w, (float) q.h), k, false); } catch (OutOfMemoryError e) { page = null; }
        count.setText((at + 1) + " / " + s.cfg.pages.size());
        invalidate();
        removeCallbacks(later);
        if (!s.pages.pdfReady(q)) postDelayed(later, 350);
    }
    @Override protected void onDraw(Canvas c) {
        if (page != null) c.drawBitmap(page, (getWidth() - page.getWidth()) / 2f, (getHeight() - page.getHeight()) / 2f, p);
        if (trail.isEmpty()) return;
        float a = pointing ? 1 : 1 - (android.os.SystemClock.uptimeMillis() - up) / 700f;
        if (a <= 0) { trail.clear(); return; }
        p.setStyle(Paint.Style.STROKE); p.setStrokeCap(Paint.Cap.ROUND); p.setStrokeJoin(Paint.Join.ROUND);
        android.graphics.Path q = new android.graphics.Path();
        for (int i = 0; i < trail.size(); i++) if (i == 0) q.moveTo(trail.get(0)[0], trail.get(0)[1]); else q.lineTo(trail.get(i)[0], trail.get(i)[1]);
        p.setColor(NotebookView.parseColor(s.pages.laserColour(), 1));
        p.setAlpha((int) (70 * a)); p.setStrokeWidth(ui.px(14)); c.drawPath(q, p);
        p.setAlpha((int) (255 * a)); p.setStrokeWidth(ui.px(4)); c.drawPath(q, p);
        p.setAlpha(255); p.setStyle(Paint.Style.FILL);
        if (!pointing) postInvalidateOnAnimation();
    }
    @SuppressLint("ClickableViewAccessibility")
    @Override public boolean onTouchEvent(MotionEvent e) {
        boolean pen = e.getToolType(0) != MotionEvent.TOOL_TYPE_FINGER;
        switch (e.getActionMasked()) {
            case MotionEvent.ACTION_DOWN: x0 = e.getX(); y0 = e.getY(); if (pen) { pointing = true; trail.clear(); trail.add(new float[] {x0, y0}); invalidate(); } return true;
            case MotionEvent.ACTION_MOVE: if (pointing) { for (int h = 0; h < e.getHistorySize(); h++) trail.add(new float[] {e.getHistoricalX(h), e.getHistoricalY(h)}); trail.add(new float[] {e.getX(), e.getY()}); while (trail.size() > 700) trail.remove(0); invalidate(); } return true;
            case MotionEvent.ACTION_UP: {
                if (pointing) { pointing = false; up = android.os.SystemClock.uptimeMillis(); invalidate(); return true; }
                float dx = e.getX() - x0;
                if (Math.abs(dx) > ui.px(50)) turn(dx < 0 ? 1 : -1);
                else if (x0 < getWidth() * 0.25f) turn(-1);
                else if (x0 > getWidth() * 0.75f) turn(1);
                else bar.animate().alpha(bar.getAlpha() > 0.5f ? 0 : 1).setDuration(150).start();
                return true;
            }
            default: pointing = false; return true;
        }
    }
}
