package com.ponpaul.orbit.nativeplugin.editor;

import android.annotation.SuppressLint;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.PorterDuff;
import android.graphics.PorterDuffXfermode;
import android.graphics.RectF;
import android.view.MotionEvent;
import android.view.View;
import android.widget.LinearLayout;
import java.util.function.Consumer;

/** Fix a cut-out: brush with Erase to take more away, or Restore to bring the picture back */
@SuppressLint("ViewConstructor")
final class FixCut extends View {
    private final Ui ui;
    final Bitmap cut, whole;
    boolean restore;
    private float brush = 0.06f;
    boolean changed;
    private final RectF at = new RectF();
    private final Paint p = new Paint(Paint.ANTI_ALIAS_FLAG | Paint.FILTER_BITMAP_FLAG);
    private final Canvas onto;
    private float lx, ly;

    private FixCut(EditorScreen s, Bitmap cutOut, Bitmap original) {
        super(s.getContext());
        ui = s.ui;
        cut = cutOut.copy(Bitmap.Config.ARGB_8888, true);
        cut.setHasAlpha(true);
        whole = original.getWidth() == cut.getWidth() && original.getHeight() == cut.getHeight() ? original : Bitmap.createScaledBitmap(original, cut.getWidth(), cut.getHeight(), true);
        onto = new Canvas(cut);
        setContentDescription("Picture: brush to fix the cut-out");
    }

    static FixCut open(EditorScreen s, Bitmap cutOut, Bitmap original, Consumer<Bitmap> done) {
        Ui ui = s.ui;
        FixCut v = new FixCut(s, cutOut, original);
        LinearLayout l = ui.col();
        l.setPadding(ui.px(16), 0, ui.px(16), ui.px(16));
        l.addView(ui.segments(new String[] {"Erase", "Restore"}, 0, i -> v.restore = i == 1), Ui.full());
        l.addView(v, new LinearLayout.LayoutParams(-1, 0, 1));
        l.addView(ui.slider("Brush", v.brush, 0.01, 0.2, Ui::percent, x -> v.brush = (float) x), Ui.full());
        Ui.Pop[] pop = new Ui.Pop[1];
        l.addView(ui.button("Done", true, () -> { pop[0].close(); if (v.changed) done.accept(v.cut); }), ui.m(Ui.full(), 0, 12, 0, 0));
        pop[0] = ui.sheet("Fix", l, 640, 720);
        return v;
    }

    @Override protected void onDraw(Canvas c) {
        float m = ui.px(8), k = Math.min((getWidth() - m * 2) / cut.getWidth(), (getHeight() - m * 2) / cut.getHeight()), w = cut.getWidth() * k, h = cut.getHeight() * k;
        at.set((getWidth() - w) / 2, (getHeight() - h) / 2, (getWidth() + w) / 2, (getHeight() + h) / 2);
        p.setStyle(Paint.Style.FILL);
        p.setColor(Color.rgb(128, 128, 134));
        c.drawRect(at, p);
        // what's gone shows faintly, so it can be brought back
        p.setColor(Color.BLACK);
        p.setAlpha(70);
        c.drawBitmap(whole, null, at, p);
        p.setAlpha(255);
        c.drawBitmap(cut, null, at, p);
    }

    /** a stroke of the brush, in the picture's own pixels */
    void stroke(float x0, float y0, float x1, float y1) {
        Paint b = new Paint(Paint.ANTI_ALIAS_FLAG);
        b.setStyle(Paint.Style.STROKE);
        b.setStrokeCap(Paint.Cap.ROUND);
        float width = brush * Math.max(cut.getWidth(), cut.getHeight());
        b.setStrokeWidth(width);
        Path path = new Path();
        path.moveTo(x0, y0);
        path.lineTo(x1 + 0.01f, y1);
        if (restore) {
            // the original, only where the brush went
            android.graphics.Shader sh = new android.graphics.BitmapShader(whole, android.graphics.Shader.TileMode.CLAMP, android.graphics.Shader.TileMode.CLAMP);
            b.setShader(sh);
        } else b.setXfermode(new PorterDuffXfermode(PorterDuff.Mode.CLEAR));
        onto.drawPath(path, b);
        changed = true;
        invalidate();
    }

    @SuppressLint("ClickableViewAccessibility")
    @Override public boolean onTouchEvent(MotionEvent e) {
        if (at.isEmpty()) return true;
        float x = (e.getX() - at.left) * cut.getWidth() / at.width(), y = (e.getY() - at.top) * cut.getHeight() / at.height();
        int a = e.getActionMasked();
        if (a == MotionEvent.ACTION_DOWN) { getParent().requestDisallowInterceptTouchEvent(true); lx = x; ly = y; }
        if (a != MotionEvent.ACTION_CANCEL) stroke(lx, ly, x, y);
        lx = x; ly = y;
        return true;
    }
}
