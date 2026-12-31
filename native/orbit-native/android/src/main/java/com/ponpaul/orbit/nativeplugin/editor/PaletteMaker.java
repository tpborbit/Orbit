package com.ponpaul.orbit.nativeplugin.editor;

import android.annotation.SuppressLint;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.RectF;
import android.view.MotionEvent;
import android.view.View;
import android.widget.EditText;
import android.widget.LinearLayout;
import java.util.ArrayList;
import java.util.List;

/** New palette from picture (EditorPaletteMaker.swift): a dot on the picture for each colour. Drag a dot to take
 *  another colour, tap the picture to add one, tap a dot to remove it; how many and the mood choose them again. */
final class PaletteMaker {
    private final EditorScreen s;
    private final Ui ui;
    private final ColorPanel panel;
    private final Bitmap picture;
    private static final int[] COUNTS = {5, 10, 15, 20, 30};
    static final class Dot { float x, y; String colour; Dot(float x, float y, String c) { this.x = x; this.y = y; colour = c; } }
    final List<Dot> dots = new ArrayList<>();
    private int count = 10, mood;
    private View view, strip;

    PaletteMaker(EditorScreen s, ColorPanel panel, Bitmap picture) { this.s = s; ui = s.ui; this.panel = panel; this.picture = picture; }

    void open() {
        LinearLayout c = ui.col();
        c.setPadding(ui.px(20), 0, ui.px(20), ui.px(18));
        view = new Picture();
        view.setContentDescription("Picture: tap to add a colour");
        c.addView(view, new LinearLayout.LayoutParams(-1, ui.px(240)));
        c.addView(ui.hint("Drag a dot to take another colour · tap the picture to add one · tap a dot to remove it"));
        String[] ns = new String[COUNTS.length];
        for (int i = 0; i < ns.length; i++) ns[i] = String.valueOf(COUNTS[i]);
        c.addView(ui.head("How many colours"));
        c.addView(ui.segments(ns, 1, i -> { count = COUNTS[i]; find(); }));
        c.addView(ui.head("Mood"));
        c.addView(ui.segments(new String[] {"Balanced", "Bright", "Soft", "Dark"}, 0, i -> { mood = i; find(); }));
        strip = ui.drawn(cv -> {
            Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
            float w = dots.isEmpty() ? 0 : (float) Ui.vw / dots.size();
            for (int i = 0; i < dots.size(); i++) { p.setColor(NotebookView.parseColor(dots.get(i).colour, 1)); cv.drawRect(i * w, 0, (i + 1) * w + 1, Ui.vh, p); }
        });
        c.addView(strip, ui.m(Ui.full(), 0, 12, 0, 0));
        strip.getLayoutParams().height = ui.px(28);
        c.addView(ui.head("Name"));
        EditText name = ui.field("Palette name", "From a picture");
        c.addView(name, ui.m(Ui.full(), 0, 0, 0, 12));
        Ui.Pop[] pop = new Ui.Pop[1];
        c.addView(ui.button("Save", true, () -> {
            List<String> l = new ArrayList<>();
            for (Dot d : dots) l.add(d.colour);
            pop[0].close();
            panel.add(name.getText().toString().trim().isEmpty() ? "From a picture" : name.getText().toString(), l);
        }), Ui.full());
        find();
        pop[0] = ui.sheet("New palette from picture", ui.scroll(c), 460, 680);
    }

    private String at(float fx, float fy) {
        int x = Math.max(0, Math.min(picture.getWidth() - 1, (int) (fx * picture.getWidth())));
        int y = Math.max(0, Math.min(picture.getHeight() - 1, (int) (fy * picture.getHeight())));
        return ColorPanel.hex(picture.getPixel(x, y));
    }
    /** the main colours, each with its dot where the picture is nearest to it */
    private void find() {
        dots.clear();
        List<String> found = ColorPanel.mainColours(picture, count, mood);
        for (String c : found) {
            int want = NotebookView.parseColor(c, 1);
            float bx = 0.5f, by = 0.5f;
            long best = Long.MAX_VALUE;
            for (int j = 1; j < 40; j++) for (int i = 1; i < 40; i++) {
                int p = picture.getPixel(i * (picture.getWidth() - 1) / 40, j * (picture.getHeight() - 1) / 40);
                long dr = Color.red(p) - Color.red(want), dg = Color.green(p) - Color.green(want), db = Color.blue(p) - Color.blue(want), e = dr * dr + dg * dg + db * db;
                if (e < best) { best = e; bx = i / 40f; by = j / 40f; }
            }
            dots.add(new Dot(bx, by, c));
        }
        changed();
    }
    private void changed() {
        if (view != null) view.invalidate();
        if (strip != null) strip.invalidate();
    }

    @SuppressLint("ViewConstructor")
    private final class Picture extends View {
        private final Paint p = new Paint(Paint.ANTI_ALIAS_FLAG | Paint.FILTER_BITMAP_FLAG);
        private Dot held;
        private boolean moved;
        private float downX, downY;
        Picture() { super(ui.c); }
        private RectF box() {
            float k = Math.min((float) getWidth() / picture.getWidth(), (float) getHeight() / picture.getHeight()), w = picture.getWidth() * k, h = picture.getHeight() * k;
            return new RectF((getWidth() - w) / 2, (getHeight() - h) / 2, (getWidth() + w) / 2, (getHeight() + h) / 2);
        }
        @Override protected void onDraw(Canvas c) {
            RectF b = box();
            c.drawBitmap(picture, null, b, p);
            for (Dot d : dots) {
                float x = b.left + d.x * b.width(), y = b.top + d.y * b.height();
                p.setColor(Color.WHITE); c.drawCircle(x, y, ui.px(11), p);
                p.setColor(NotebookView.parseColor(d.colour, 1)); c.drawCircle(x, y, ui.px(8.5), p);
            }
        }
        @SuppressLint("ClickableViewAccessibility")
        @Override public boolean onTouchEvent(MotionEvent e) {
            RectF b = box();
            float fx = Math.max(0, Math.min(1, (e.getX() - b.left) / b.width())), fy = Math.max(0, Math.min(1, (e.getY() - b.top) / b.height()));
            int a = e.getActionMasked();
            if (a == MotionEvent.ACTION_DOWN) {
                getParent().requestDisallowInterceptTouchEvent(true);
                downX = e.getX(); downY = e.getY(); moved = false; held = null;
                for (Dot d : dots) if (Math.hypot(b.left + d.x * b.width() - e.getX(), b.top + d.y * b.height() - e.getY()) < ui.px(24)) held = d;
            }
            if (Math.hypot(e.getX() - downX, e.getY() - downY) > ui.px(6)) moved = true;
            if (a == MotionEvent.ACTION_MOVE && held != null && moved) { held.x = fx; held.y = fy; held.colour = at(fx, fy); changed(); }
            if (a == MotionEvent.ACTION_UP && !moved) {
                if (held != null) { if (dots.size() > 1) dots.remove(held); }
                else if (b.contains(e.getX(), e.getY())) dots.add(new Dot(fx, fy, at(fx, fy)));
                changed();
            }
            return true;
        }
    }
}
