package com.ponpaul.orbit.nativeplugin.editor;

import android.graphics.Canvas;
import android.graphics.ColorFilter;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.PixelFormat;
import android.graphics.Rect;
import android.graphics.drawable.Drawable;
import androidx.core.graphics.PathParser;
import java.util.HashMap;
import java.util.Map;

/** a Lucide icon (the iPad's icon set), stroked at the iPad's weight */
final class Icon extends Drawable {
    private static final Map<String, Path> PATHS = new HashMap<>();
    private final Path path;
    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final float sizePx;

    static Path path(String name) {
        Path p = PATHS.get(name);
        if (p == null) {
            String d = LucideData.D.get(name);
            try { p = d == null ? new Path() : PathParser.createPathFromPathData(d); } catch (Throwable t) { p = new Path(); }
            PATHS.put(name, p);
        }
        return p;
    }

    Icon(String name, float sizePx, int color) {
        path = path(name);
        this.sizePx = sizePx;
        paint.setStyle(Paint.Style.STROKE);
        paint.setStrokeCap(Paint.Cap.ROUND);
        paint.setStrokeJoin(Paint.Join.ROUND);
        paint.setStrokeWidth(2f);
        paint.setColor(color);
    }

    @Override public void draw(Canvas c) {
        Rect b = getBounds();
        c.save();
        float k = sizePx / 24f;
        c.translate(b.exactCenterX() - sizePx / 2, b.exactCenterY() - sizePx / 2);
        c.scale(k, k);
        c.drawPath(path, paint);
        c.restore();
    }
    @Override public int getIntrinsicWidth() { return (int) sizePx; }
    @Override public int getIntrinsicHeight() { return (int) sizePx; }
    @Override public void setAlpha(int a) { paint.setAlpha(a); }
    @Override public void setColorFilter(ColorFilter f) { paint.setColorFilter(f); }
    @Override public int getOpacity() { return PixelFormat.TRANSLUCENT; }
    /** a colour of its own (recording's red): the bar's colour leaves it alone */
    boolean keep;
    void setColor(int c) { if (keep) return; paint.setColor(c); invalidateSelf(); }
}
