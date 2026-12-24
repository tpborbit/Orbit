package com.ponpaul.orbit.nativeplugin.editor;

import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.RectF;
import android.view.HapticFeedbackConstants;
import android.view.MotionEvent;

/** a ruler on the page: one finger moves it, two turn it; the pen runs straight along its edges */
final class Ruler implements NotebookView.Overlay {
    private final NotebookView v;
    private final Ui ui;
    float x, y, angle = 0;
    private final float half, len;
    private boolean on, moving, along;
    private int edge;
    private float lx, ly, la;
    private final Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);

    Ruler(NotebookView v, Ui ui) {
        this.v = v; this.ui = ui;
        half = ui.px(38);
        len = ui.px(ui.phone() ? 330 : 620) / 2f;
        x = v.getWidth() / 2f;
        y = v.topInset + (v.getHeight() - v.topInset) * 0.42f;
    }
    boolean shown() { return on; }
    void toggle() {
        on = !on;
        if (on) { v.overlays.add(this); v.ruler = this; } else { v.overlays.remove(this); v.ruler = null; }
        v.invalidate();
    }
    /** the stroke being written ran along it */
    boolean used() { return along; }

    private float[] local(float sx, float sy) {
        double a = Math.toRadians(-angle), c = Math.cos(a), s = Math.sin(a);
        float dx = sx - x, dy = sy - y;
        return new float[] {(float) (dx * c - dy * s), (float) (dx * s + dy * c)};
    }
    /** a pen point near an edge moves onto it */
    float[] guide(float sx, float sy, boolean first) {
        float[] q = local(sx, sy);
        if (first) {
            along = false;
            float out = Math.abs(q[1]) - half;
            if (Math.abs(q[0]) < len + ui.px(12) && out > -half && out < ui.px(22)) { along = true; edge = q[1] < 0 ? -1 : 1; }
        }
        if (!along) return new float[] {sx, sy};
        double a = Math.toRadians(angle), c = Math.cos(a), s = Math.sin(a);
        float py = edge * (half + ui.px(1.5));
        return new float[] {(float) (x + q[0] * c - py * s), (float) (y + q[0] * s + py * c)};
    }

    @Override public boolean touch(MotionEvent e) {
        int act = e.getActionMasked();
        if (act == MotionEvent.ACTION_DOWN) {
            float[] q = local(e.getX(), e.getY());
            moving = e.getToolType(0) == MotionEvent.TOOL_TYPE_FINGER && Math.abs(q[0]) < len && Math.abs(q[1]) < half;
            if (moving && q[0] > len - ui.px(46)) { moving = false; toggle(); return true; }
            lx = e.getX(); ly = e.getY();
            return moving;
        }
        if (!moving) return act == MotionEvent.ACTION_UP;
        if (act == MotionEvent.ACTION_POINTER_DOWN && e.getPointerCount() == 2) { la = ang(e); mid(e); }
        else if (act == MotionEvent.ACTION_POINTER_UP) { int k = e.getActionIndex() == 0 ? 1 : 0; lx = e.getX(k); ly = e.getY(k); }
        else if (act == MotionEvent.ACTION_MOVE) {
            if (e.getPointerCount() >= 2) {
                float a = ang(e), px = lx, py = ly;
                mid(e);
                x += lx - px; y += ly - py;
                raw += ((a - la) + 540) % 360 - 180;
                la = a;
                float near = Math.round(raw / 15) * 15f;
                float to = Math.abs(raw - near) < 1.6f ? near : raw;
                if (to == near && angle != near) v.performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK);
                angle = to;
            } else { x += e.getX() - lx; y += e.getY() - ly; lx = e.getX(); ly = e.getY(); }
            x = Math.max(0, Math.min(v.getWidth(), x));
            y = Math.max(0, Math.min(v.getHeight(), y));
            v.invalidate();
        } else if (act == MotionEvent.ACTION_UP || act == MotionEvent.ACTION_CANCEL) moving = false;
        return true;
    }
    private float raw;
    private float ang(MotionEvent e) { return (float) Math.toDegrees(Math.atan2(e.getY(1) - e.getY(0), e.getX(1) - e.getX(0))); }
    private void mid(MotionEvent e) { lx = (e.getX(0) + e.getX(1)) / 2; ly = (e.getY(0) + e.getY(1)) / 2; }
    void turn(float to) { raw = to; angle = to; v.invalidate(); }

    @Override public void draw(Canvas c) {
        c.save();
        c.translate(x, y);
        c.rotate(angle);
        RectF r = new RectF(-len, -half, len, half);
        p.setStyle(Paint.Style.FILL);
        p.setColor(ui.dark ? Color.argb(214, 70, 70, 74) : Color.argb(214, 236, 240, 245));
        c.drawRoundRect(r, ui.px(8), ui.px(8), p);
        p.setStyle(Paint.Style.STROKE);
        p.setStrokeWidth(ui.px(1));
        p.setColor(ui.dark ? Color.argb(120, 255, 255, 255) : Color.argb(90, 40, 60, 90));
        c.drawRoundRect(r, ui.px(8), ui.px(8), p);
        // centimetres at the page's size (72 units an inch)
        float mm = (float) (72 / 25.4) * v.scale();
        p.setTextSize(ui.px(10));
        p.setTextAlign(Paint.Align.CENTER);
        int every = mm < ui.px(3) ? 5 : 1;
        for (int i = 0; i * mm < len * 2 - ui.px(58); i += every) {
            float px = -len + ui.px(10) + i * mm, h = i % 10 == 0 ? ui.px(13) : i % 5 == 0 ? ui.px(9) : ui.px(5);
            p.setStyle(Paint.Style.STROKE);
            c.drawLine(px, -half, px, -half + h, p);
            c.drawLine(px, half, px, half - h, p);
            if (i % 10 == 0 && i > 0) { p.setStyle(Paint.Style.FILL); c.drawText("" + i / 10, px, -half + ui.px(24), p); }
        }
        p.setStyle(Paint.Style.FILL);
        p.setColor(ui.ink);
        p.setTextSize(ui.px(15));
        c.save();
        c.rotate(-angle);
        c.drawText(Math.round(((angle % 180) + 180) % 180) + "°", 0, ui.px(5), p);
        c.restore();
        p.setTextAlign(Paint.Align.LEFT);
        Icon ic = new Icon("x", ui.px(18), ui.ink);
        ic.setBounds((int) (len - ui.px(34)), -ui.px(9), (int) (len - ui.px(16)), ui.px(9));
        ic.draw(c);
        c.restore();
    }
}
