package com.ponpaul.orbit.nativeplugin.editor;

import android.annotation.SuppressLint;
import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.Rect;
import android.graphics.RectF;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.RippleDrawable;
import android.text.InputType;
import android.text.TextUtils;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewGroup;
import android.view.animation.PathInterpolator;
import android.view.inputmethod.InputMethodManager;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import java.util.ArrayList;
import java.util.List;
import java.util.function.Consumer;
import java.util.function.DoubleConsumer;
import java.util.function.IntConsumer;

/** the editor's look and its building blocks: colours, buttons, rows, popovers, menus, sheets — one place, so every
 *  panel matches (light and dark, tablet and phone) */
@SuppressLint("ViewConstructor")
final class Ui {
    final Context c;
    final float dp;
    final boolean dark;
    /** accent, text, softer text, panels, the page's surroundings, hairlines, a control's background */
    final int accent, ink, soft, panel, line, fill, red = Color.rgb(255, 69, 58), onAccent;
    /** the colour around the pages (⋯ › Around the pages) */
    int desk;
    /** popovers, menus and sheets go in here (over the editor) */
    final FrameLayout root;
    final ArrayList<Pop> open = new ArrayList<>();
    static final Typeface MEDIUM = Typeface.create("sans-serif-medium", Typeface.NORMAL);
    static final PathInterpolator EASE = new PathInterpolator(0.2f, 0.8f, 0.2f, 1f);

    Ui(FrameLayout root, EdConfig cfg) {
        this.root = root;
        c = root.getContext();
        dp = c.getResources().getDisplayMetrics().density;
        dark = cfg.dark;
        accent = NotebookView.parseColor(cfg.accent, 1);
        ink = dark ? Color.rgb(242, 242, 247) : Color.rgb(29, 29, 31);
        soft = dark ? Color.argb(150, 235, 235, 245) : Color.argb(150, 60, 60, 67);
        panel = dark ? Color.rgb(44, 44, 46) : Color.WHITE;
        desk = dark ? Color.rgb(18, 18, 23) : Color.rgb(246, 246, 246);
        line = dark ? Color.argb(46, 255, 255, 255) : Color.argb(28, 0, 0, 0);
        fill = dark ? Color.rgb(62, 62, 65) : Color.rgb(240, 240, 242);
        onAccent = lum(accent) > 0.6 ? Color.rgb(29, 29, 31) : Color.WHITE;
    }

    static double lum(int col) { return (0.299 * Color.red(col) + 0.587 * Color.green(col) + 0.114 * Color.blue(col)) / 255; }
    int px(double d) { return (int) Math.round(d * dp); }
    int wash(double alpha) { return Color.argb((int) (alpha * 255), Color.red(accent), Color.green(accent), Color.blue(accent)); }
    boolean phone() { return root.getWidth() > 0 ? root.getWidth() / dp < 600 : c.getResources().getConfiguration().screenWidthDp < 600; }

    // MARK: shapes

    GradientDrawable round(int color, double radius, boolean border) {
        GradientDrawable g = new GradientDrawable();
        g.setColor(color);
        g.setCornerRadius((float) (radius * dp));
        if (border) g.setStroke(Math.max(1, px(1)), line);
        return g;
    }
    GradientDrawable circle(int color) {
        GradientDrawable g = new GradientDrawable();
        g.setShape(GradientDrawable.OVAL);
        g.setColor(color);
        return g;
    }
    /** pressed feedback over a background */
    RippleDrawable ripple(GradientDrawable base, double radius) {
        return new RippleDrawable(android.content.res.ColorStateList.valueOf(dark ? Color.argb(40, 255, 255, 255) : Color.argb(24, 0, 0, 0)), base, round(Color.WHITE, radius, false));
    }

    // MARK: buttons

    /** an icon button; its Icon is the view's tag */
    FrameLayout icon(String name, String label, Runnable tap) { return icon(name, label, 20, ink, tap); }
    FrameLayout icon(String name, String label, double size, int color, Runnable tap) {
        FrameLayout f = new FrameLayout(c);
        View iv = new View(c);
        Icon ic = new Icon(name, (float) (size * dp), color);
        iv.setBackground(ic);
        f.addView(iv, new FrameLayout.LayoutParams(px(size), px(size), Gravity.CENTER));
        f.setContentDescription(label);
        f.setBackground(ripple(null, 14));
        if (android.os.Build.VERSION.SDK_INT >= 26 && label != null) f.setTooltipText(label);
        if (tap != null) f.setOnClickListener(v -> tap.run());
        f.setTag(ic);
        return f;
    }
    /** lit = the tool / choice in use */
    void lit(View v, boolean on) { v.setBackground(on ? ripple(round(wash(dark ? 0.42 : 0.24), 14, false), 14) : ripple(null, 14)); }

    TextView text(String s, double size, int color) {
        TextView t = new TextView(c);
        t.setText(s);
        t.setTextColor(color);
        t.setTextSize(TypedValue.COMPLEX_UNIT_SP, (float) size);
        return t;
    }
    TextView head(String s) {
        TextView t = text(s, 13, soft);
        t.setTypeface(MEDIUM);
        t.setPadding(0, px(12), 0, px(6));
        return t;
    }
    TextView hint(String s) {
        TextView t = text(s, 12.5, soft);
        t.setPadding(0, px(4), 0, px(4));
        return t;
    }
    /** a text button: main = filled with the accent */
    TextView button(String s, boolean main, Runnable tap) {
        TextView t = text(s, 15, main ? onAccent : ink);
        t.setTypeface(MEDIUM);
        t.setGravity(Gravity.CENTER);
        t.setPadding(px(16), 0, px(16), 0);
        t.setMinHeight(px(44));
        t.setBackground(ripple(round(main ? accent : fill, 12, false), 12));
        t.setContentDescription(s);
        if (tap != null) t.setOnClickListener(v -> tap.run());
        return t;
    }
    /** a small capsule choice in a bar */
    TextView chip(String s, boolean on, Runnable tap) {
        TextView t = text(s, 14, ink);
        t.setGravity(Gravity.CENTER);
        t.setMaxLines(1);
        t.setPadding(px(12), 0, px(12), 0);
        t.setBackground(ripple(round(on ? wash(dark ? 0.42 : 0.24) : fill, 10, false), 10));
        t.setContentDescription(s);
        if (tap != null) t.setOnClickListener(v -> tap.run());
        return t;
    }

    // MARK: layout

    LinearLayout col() { LinearLayout l = new LinearLayout(c); l.setOrientation(LinearLayout.VERTICAL); return l; }
    LinearLayout row() { LinearLayout l = new LinearLayout(c); l.setGravity(Gravity.CENTER_VERTICAL); return l; }
    static LinearLayout.LayoutParams wrap() { return new LinearLayout.LayoutParams(-2, -2); }
    static LinearLayout.LayoutParams full() { return new LinearLayout.LayoutParams(-1, -2); }
    LinearLayout.LayoutParams size(double w, double h) { return new LinearLayout.LayoutParams(w < 0 ? (int) w : px(w), h < 0 ? (int) h : px(h)); }
    LinearLayout.LayoutParams grow(double h) { return new LinearLayout.LayoutParams(0, h < 0 ? (int) h : px(h), 1); }
    LinearLayout.LayoutParams m(LinearLayout.LayoutParams p, double l, double t, double r, double b) { p.setMargins(px(l), px(t), px(r), px(b)); return p; }

    /** choices side by side, the one in use raised */
    LinearLayout segments(String[] titles, int selected, IntConsumer pick) {
        LinearLayout l = new LinearLayout(c);
        l.setBackground(round(fill, 10, false));
        l.setPadding(px(2), px(2), px(2), px(2));
        TextView[] all = new TextView[titles.length];
        int up = dark ? Color.rgb(99, 99, 102) : Color.WHITE;
        for (int i = 0; i < titles.length; i++) {
            TextView t = text(titles[i], 13.5, ink);
            // one line always, a little smaller when the panel is narrow
            t.setMaxLines(1); if (android.os.Build.VERSION.SDK_INT >= 26) t.setAutoSizeTextTypeUniformWithConfiguration(9, 14, 1, android.util.TypedValue.COMPLEX_UNIT_SP);
            t.setGravity(Gravity.CENTER);
            t.setMaxLines(1);
            t.setContentDescription(titles[i]);
            final int k = i;
            t.setOnClickListener(v -> {
                for (int j = 0; j < all.length; j++) { all[j].setBackground(j == k ? round(up, 8, false) : null); all[j].setTypeface(j == k ? MEDIUM : Typeface.DEFAULT); }
                pick.accept(k);
            });
            if (i == selected) { t.setBackground(round(up, 8, false)); t.setTypeface(MEDIUM); }
            all[i] = t;
            l.addView(t, new LinearLayout.LayoutParams(0, px(36), 1));
        }
        return l;
    }

    /** a slider with its value beside it */
    static final class Slide extends View {
        double min, max, value;
        final Ui ui;
        DoubleConsumer changed;
        Runnable done;
        private final Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
        /** a colour ramp behind the knob (opacity, hue…), or null */
        int[] ramp;
        Slide(Ui ui, double value, double min, double max, DoubleConsumer changed) { super(ui.c); this.ui = ui; this.value = value; this.min = min; this.max = max; this.changed = changed; }
        @Override protected void onMeasure(int w, int h) { setMeasuredDimension(MeasureSpec.getSize(w), ui.px(36)); }
        void set(double v) { value = v; invalidate(); }
        @Override protected void onDraw(Canvas c) {
            float r = ui.px(11), x0 = r, x1 = getWidth() - r, y = getHeight() / 2f, k = (float) ((Math.max(min, Math.min(max, value)) - min) / (max - min)), x = x0 + (x1 - x0) * k, t = ramp != null ? ui.px(7) : ui.px(2);
            p.setStyle(Paint.Style.FILL);
            p.clearShadowLayer();
            if (ramp != null) {
                p.setShader(new android.graphics.LinearGradient(x0, 0, x1, 0, ramp, null, android.graphics.Shader.TileMode.CLAMP));
                c.drawRoundRect(x0 - t, y - t, x1 + t, y + t, t, t, p);
                p.setShader(null);
            } else {
                p.setColor(ui.dark ? Color.rgb(84, 84, 88) : Color.rgb(222, 222, 226));
                c.drawRoundRect(x0, y - t, x1, y + t, t, t, p);
                p.setColor(ui.accent);
                c.drawRoundRect(x0, y - t, x, y + t, t, t, p);
            }
            p.setColor(Color.argb(40, 0, 0, 0));
            c.drawCircle(x, y + ui.px(1), r + ui.px(0.7), p);
            p.setColor(Color.WHITE);
            c.drawCircle(x, y, r, p);
        }
        @SuppressLint("ClickableViewAccessibility")
        @Override public boolean onTouchEvent(MotionEvent e) {
            if (e.getActionMasked() == MotionEvent.ACTION_DOWN) getParent().requestDisallowInterceptTouchEvent(true);
            if (e.getActionMasked() == MotionEvent.ACTION_CANCEL) return true;
            float r = ui.px(11);
            value = min + (max - min) * Math.max(0, Math.min(1, (e.getX() - r) / Math.max(1, getWidth() - r * 2)));
            changed.accept(value);
            invalidate();
            if (e.getActionMasked() == MotionEvent.ACTION_UP && done != null) done.run();
            return true;
        }
    }
    interface Show { String of(double v); }
    /** title · value, and a slider under it */
    LinearLayout slider(String title, double value, double min, double max, Show show, DoubleConsumer changed) {
        LinearLayout l = col();
        LinearLayout h = row();
        TextView t = head(title);
        h.addView(t, grow(-2));
        TextView v = text(show.of(value), 13, soft);
        v.setPadding(0, px(12), 0, px(6));
        h.addView(v);
        l.addView(h);
        Slide s = new Slide(this, value, min, max, x -> { changed.accept(x); v.setText(show.of(x)); });
        s.setContentDescription(title);
        l.addView(s, full());
        l.setTag(s);
        return l;
    }
    static String one(double v) { return String.format(java.util.Locale.US, Math.abs(v - Math.rint(v)) < 0.05 ? "%.0f" : "%.1f", v); }
    static String percent(double v) { return Math.round(v * 100) + "%"; }

    /** an on/off switch at the end of a row */
    LinearLayout toggle(String title, String sub, boolean on, Consumer<Boolean> changed) {
        LinearLayout r = row();
        r.setMinimumHeight(px(48));
        LinearLayout t = col();
        t.addView(text(title, 15.5, ink));
        if (sub != null) t.addView(hint(sub));
        r.addView(t, grow(-2));
        final boolean[] v = {on};
        View k = new View(c) {
            final Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
            @Override protected void onDraw(Canvas cv) {
                float w = getWidth(), h = getHeight(), rr = h / 2;
                p.setColor(v[0] ? accent : dark ? Color.rgb(84, 84, 88) : Color.rgb(222, 222, 226));
                cv.drawRoundRect(0, 0, w, h, rr, rr, p);
                p.setColor(Color.WHITE);
                cv.drawCircle(v[0] ? w - rr : rr, rr, rr - px(2.5), p);
            }
        };
        r.addView(k, m(size(48, 29), 12, 0, 0, 0));
        r.setContentDescription(title);
        r.setOnClickListener(x -> { v[0] = !v[0]; k.invalidate(); changed.accept(v[0]); });
        return r;
    }

    /** rows of small tiles that wrap (patterns, shapes, colours) */
    static final class Flow extends ViewGroup {
        final int gap;
        Flow(Context c, int gap) { super(c); this.gap = gap; }
        @Override protected void onMeasure(int ws, int hs) {
            int w = MeasureSpec.getSize(ws), x = 0, y = 0, rh = 0;
            for (int i = 0; i < getChildCount(); i++) {
                View v = getChildAt(i);
                measureChild(v, MeasureSpec.makeMeasureSpec(w, MeasureSpec.AT_MOST), MeasureSpec.makeMeasureSpec(0, MeasureSpec.UNSPECIFIED));
                if (x > 0 && x + v.getMeasuredWidth() > w) { x = 0; y += rh + gap; rh = 0; }
                x += v.getMeasuredWidth() + gap;
                rh = Math.max(rh, v.getMeasuredHeight());
            }
            setMeasuredDimension(w, y + rh);
        }
        @Override protected void onLayout(boolean ch, int l, int t, int r, int b) {
            int w = r - l, x = 0, y = 0, rh = 0;
            for (int i = 0; i < getChildCount(); i++) {
                View v = getChildAt(i);
                if (x > 0 && x + v.getMeasuredWidth() > w) { x = 0; y += rh + gap; rh = 0; }
                v.layout(x, y, x + v.getMeasuredWidth(), y + v.getMeasuredHeight());
                x += v.getMeasuredWidth() + gap;
                rh = Math.max(rh, v.getMeasuredHeight());
            }
        }
        /** a child of a fixed size */
        Flow put(View v, int w, int h) {
            FrameLayout f = new FrameLayout(getContext());
            f.addView(v, new FrameLayout.LayoutParams(w, h));
            addView(f);
            return this;
        }
    }
    Flow flow(double gap) { return new Flow(c, px(gap)); }

    /** the size of the view being drawn (a canvas can be bigger than the view) */
    static int vw, vh;
    /** a small view that draws itself (its size: vw × vh) */
    View drawn(Consumer<Canvas> f) {
        return new View(c) { @Override protected void onDraw(Canvas cv) { vw = getWidth(); vh = getHeight(); f.accept(cv); } };
    }

    /** a colour to pick */
    View dot(String hex, double size, boolean on, String label, Runnable tap) {
        int col = hex.isEmpty() ? 0 : NotebookView.parseColor(hex, 1);
        View v = drawn(cv -> {
            Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
            float w = Ui.vw, h = Ui.vh, r = px(size) / 2f;
            if (on) {
                p.setStyle(Paint.Style.STROKE); p.setStrokeWidth(px(2.4)); p.setColor(accent);
                cv.drawCircle(w / 2, h / 2, r + px(2.6), p);
                r -= px(0.6);
            }
            p.setStyle(Paint.Style.FILL);
            if (hex.isEmpty()) {
                p.setColor(fill); cv.drawCircle(w / 2, h / 2, r, p);
                p.setStyle(Paint.Style.STROKE); p.setStrokeWidth(px(1.8)); p.setColor(red);
                cv.drawLine(w / 2 - r * 0.65f, h / 2 + r * 0.65f, w / 2 + r * 0.65f, h / 2 - r * 0.65f, p);
                return;
            }
            p.setColor(col); cv.drawCircle(w / 2, h / 2, r, p);
            p.setStyle(Paint.Style.STROKE); p.setStrokeWidth(Math.max(1, px(0.7))); p.setColor(dark ? Color.argb(70, 255, 255, 255) : Color.argb(38, 0, 0, 0));
            cv.drawCircle(w / 2, h / 2, r, p);
        });
        v.setContentDescription(label);
        if (tap != null) v.setOnClickListener(x -> tap.run());
        return v;
    }

    EditText field(String hint, String value) {
        EditText e = new EditText(c);
        e.setHint(hint);
        e.setText(value);
        e.setTextSize(TypedValue.COMPLEX_UNIT_SP, 16);
        e.setTextColor(ink);
        e.setHintTextColor(soft);
        e.setSingleLine(true);
        e.setBackground(round(fill, 12, false));
        e.setPadding(px(14), 0, px(14), 0);
        e.setMinHeight(px(46));
        return e;
    }
    void keyboard(View v, boolean show) {
        InputMethodManager im = (InputMethodManager) c.getSystemService(Context.INPUT_METHOD_SERVICE);
        if (im == null) return;
        if (show) { v.requestFocus(); v.postDelayed(() -> im.showSoftInput(v, 0), 120); } else im.hideSoftInputFromWindow(v.getWindowToken(), 0);
    }

    // MARK: popovers, menus, sheets

    /** something over the editor: tap outside (or go back) to close it */
    final class Pop {
        final FrameLayout scrim = new FrameLayout(c);
        View card;
        Runnable onClose;
        /** stays open for taps outside (the calculator, playback…) */
        boolean closed;
        void close() {
            if (closed) return;
            closed = true;
            open.remove(this);
            // only a keyboard this opened itself goes: someone typing on the page types on
            if (scrim.findFocus() != null) { keyboard(scrim, false); if (root instanceof EditorScreen) ((EditorScreen) root).typing.again(); }
            if (onClose != null) onClose.run();
            if (scrim.isAttachedToWindow() && card != null) scrim.animate().alpha(0).setDuration(110).withEndAction(() -> root.removeView(scrim)).start();
            else root.removeView(scrim);
            scrim.setOnClickListener(null);
            scrim.setClickable(false);
        }
    }
    boolean closeTop() { if (open.isEmpty()) return false; open.get(open.size() - 1).close(); return true; }
    void closeAll() { while (!open.isEmpty()) open.get(open.size() - 1).close(); }

    /** a card that's never taller than the room it has */
    private final class Card extends ScrollView {
        int max = Integer.MAX_VALUE;
        Card() { super(c); setVerticalScrollBarEnabled(false); setClickable(true); }
        @Override protected void onMeasure(int w, int h) { super.onMeasure(w, MeasureSpec.makeMeasureSpec(Math.min(max, MeasureSpec.getSize(h)), MeasureSpec.AT_MOST)); }
    }

    private View wrapCard(View content, double pad) {
        Card s = new Card();
        FrameLayout in = new FrameLayout(c);
        in.setPadding(px(pad), px(pad * 0.75), px(pad), px(pad));
        in.addView(content, new FrameLayout.LayoutParams(-1, -2));
        s.addView(in);
        s.setBackground(round(panel, 18, true));
        s.setClipToOutline(true);
        s.setElevation(px(14));
        return s;
    }

    /** a panel by the thing you tapped (a sheet along the bottom on a phone) */
    Pop pop(View content, View anchor, double width) { return pop(content, anchor, width, 16); }
    Pop pop(View content, View anchor, double width, double pad) {
        Pop p = new Pop();
        p.card = wrapCard(content, pad);
        Rect a = new Rect();
        if (anchor != null && anchor.isAttachedToWindow()) {
            int[] r = new int[2], v = new int[2];
            root.getLocationInWindow(r);
            anchor.getLocationInWindow(v);
            a.set(v[0] - r[0], v[1] - r[1], v[0] - r[0] + anchor.getWidth(), v[1] - r[1] + anchor.getHeight());
        } else a.set(root.getWidth() / 2, root.getHeight() / 3, root.getWidth() / 2, root.getHeight() / 3);
        place(p, a, width);
        return p;
    }

    private int insetTop() { return root instanceof EditorScreen ? ((EditorScreen) root).topInsetPx : 0; }
    private int insetBottom() { return root instanceof EditorScreen ? ((EditorScreen) root).keyboardOrNav() : 0; }

    void place(Pop p, Rect a, double width) {
        boolean ph = phone();
        int W = root.getWidth(), H = root.getHeight(), g = px(8);
        int w = Math.min(px(width), W - g * 2);
        FrameLayout.LayoutParams lp;
        if (ph && width >= 280) {
            // a phone: along the bottom, the whole width
            lp = new FrameLayout.LayoutParams(-1, -2, Gravity.BOTTOM);
            lp.setMargins(g, insetTop() + px(40), g, insetBottom() + g);
            p.scrim.setBackgroundColor(Color.argb(56, 0, 0, 0));
            if (p.card instanceof Card) ((Card) p.card).max = (int) ((H - insetTop() - insetBottom()) * 0.72);
        } else {
            lp = new FrameLayout.LayoutParams(w, -2);
            int spaceBelow = H - insetBottom() - a.bottom, spaceAbove = a.top - insetTop();
            boolean side = a.height() > 0 && (a.left < px(90) || a.right > W - px(90)) && a.top > px(110);
            p.card.measure(View.MeasureSpec.makeMeasureSpec(w, View.MeasureSpec.EXACTLY), View.MeasureSpec.makeMeasureSpec(H - insetTop() - insetBottom() - g * 2, View.MeasureSpec.AT_MOST));
            int h = p.card.getMeasuredHeight();
            if (side) {
                // beside a bar on the left / right
                lp.leftMargin = Math.max(g, Math.min(W - g - w, a.left < W / 2 ? a.right + g : a.left - g - w));
                lp.topMargin = Math.max(insetTop() + g, Math.min(H - insetBottom() - g - h, a.centerY() - h / 2));
            } else {
                boolean below = spaceBelow >= h + g || spaceBelow >= spaceAbove;
                int room = (below ? spaceBelow : spaceAbove) - g * 2;
                if (p.card instanceof Card) ((Card) p.card).max = Math.max(px(160), room);
                h = Math.min(h, Math.max(px(160), room));
                lp.topMargin = below ? a.bottom + px(6) : Math.max(insetTop() + g, a.top - px(6) - h);
                lp.leftMargin = Math.max(g, Math.min(W - g - w, a.centerX() - w / 2));
            }
        }
        p.scrim.addView(p.card, lp);
        show(p, ph && width >= 280);
    }

    private void show(Pop p, boolean fromBottom) {
        p.scrim.setOnClickListener(v -> p.close());
        p.scrim.setElevation(px(20));
        root.addView(p.scrim, new FrameLayout.LayoutParams(-1, -1));
        open.add(p);
        p.card.setAlpha(0);
        p.card.setTranslationY(px(fromBottom ? 24 : -6));
        p.card.animate().alpha(1).translationY(0).setDuration(180).setInterpolator(EASE).start();
    }

    /** a bigger panel in the middle: a title, and Done */
    Pop sheet(String title, View content, double width, double height) { return sheet(title, content, width, height, null); }
    Pop sheet(String title, View content, double width, double height, View extra) {
        Pop p = new Pop();
        LinearLayout box = col();
        box.setClickable(true);
        box.setBackground(round(dark ? Color.rgb(36, 36, 38) : Color.WHITE, 22, true));
        box.setClipToOutline(true);
        box.setElevation(px(18));
        LinearLayout h = row();
        h.setPadding(px(20), px(10), px(10), px(4));
        TextView t = text(title, 19, ink);
        t.setTypeface(MEDIUM);
        t.setMaxLines(1);
        t.setEllipsize(TextUtils.TruncateAt.END);
        h.addView(t, grow(-2));
        if (extra != null) h.addView(extra);
        h.addView(icon("x", "Close", p::close), size(44, 44));
        box.addView(h);
        box.addView(content, new LinearLayout.LayoutParams(-1, height > 0 ? 0 : -2, height > 0 ? 1 : 0));
        p.card = box;
        int W = root.getWidth(), H = root.getHeight() - insetTop() - insetBottom();
        boolean ph = phone();
        FrameLayout.LayoutParams lp = new FrameLayout.LayoutParams(ph ? -1 : Math.min(px(width), W - px(32)), height > 0 ? Math.min(px(height), H - px(ph ? 24 : 40)) : -2, ph ? Gravity.BOTTOM : Gravity.CENTER);
        lp.setMargins(ph ? px(8) : 0, insetTop() + px(12), ph ? px(8) : 0, insetBottom() + px(ph ? 8 : 12));
        p.scrim.setBackgroundColor(Color.argb(70, 0, 0, 0));
        p.scrim.addView(box, lp);
        show(p, true);
        return p;
    }
    ScrollView scroll(View content) {
        ScrollView s = new ScrollView(c);
        s.setVerticalScrollBarEnabled(false);
        s.addView(content, new FrameLayout.LayoutParams(-1, -2));
        return s;
    }

    // MARK: menus

    static final class Item {
        String icon, title, sub;
        boolean on, danger, off;
        Runnable run;
        View view;
        int color;
        Item(String icon, String title, Runnable run) { this.icon = icon; this.title = title; this.run = run; }
        Item sub(String s) { sub = s; return this; }
        Item on(boolean b) { on = b; return this; }
        Item off(boolean b) { off = b; return this; }
        Item danger() { danger = true; return this; }
        Item color(int c) { color = c; return this; }
    }
    /** a line between groups */
    static final Item LINE = new Item(null, null, null);

    View menuRow(Item it, Runnable before) {
        LinearLayout r = row();
        r.setMinimumHeight(px(46));
        r.setPadding(px(14), px(4), px(12), px(4));
        r.setBackground(ripple(null, 10));
        int col = it.danger ? red : ink;
        if (it.icon != null) {
            View iv = new View(c);
            iv.setBackground(it.color != 0 ? circle(it.color) : new Icon(it.icon, px(19), col));
            r.addView(iv, m(size(19, 19), 0, 0, 13, 0));
        }
        LinearLayout t = col();
        TextView tt = text(it.title, 15.5, col);
        t.addView(tt);
        if (it.sub != null && !it.sub.isEmpty()) { TextView s = text(it.sub, 12.5, soft); t.addView(s); }
        r.addView(t, grow(-2));
        if (it.on) { View k = new View(c); k.setBackground(new Icon("check", px(18), accent)); r.addView(k, m(size(18, 18), 8, 0, 0, 0)); }
        r.setContentDescription(it.title);
        if (it.off) r.setAlpha(0.35f);
        else r.setOnClickListener(v -> { if (before != null) before.run(); if (it.run != null) it.run.run(); });
        return r;
    }

    Pop menu(View anchor, String title, List<Item> items) { return menu(anchor, title, items, 288); }
    Pop menu(View anchor, String title, List<Item> items, double width) {
        LinearLayout l = col();
        Pop[] p = new Pop[1];
        if (title != null) { TextView h = head(title); h.setPadding(px(14), px(8), px(14), px(4)); l.addView(h); }
        for (Item it : items) {
            if (it == null) continue;
            if (it == LINE) { View v = new View(c); v.setBackgroundColor(line); l.addView(v, m(size(-1, 1), 14, 5, 14, 5)); continue; }
            l.addView(menuRow(it, () -> { if (p[0] != null) p[0].close(); }));
        }
        p[0] = pop(l, anchor, width, 6);
        return p[0];
    }
    /** a menu at a point of the screen */
    Pop menuAt(float x, float y, String title, List<Item> items) {
        LinearLayout l = col();
        Pop p = new Pop();
        if (title != null) { TextView h = head(title); h.setPadding(px(14), px(8), px(14), px(4)); l.addView(h); }
        for (Item it : items) {
            if (it == null) continue;
            if (it == LINE) { View v = new View(c); v.setBackgroundColor(line); l.addView(v, m(size(-1, 1), 14, 5, 14, 5)); continue; }
            l.addView(menuRow(it, p::close));
        }
        p.card = wrapCard(l, 6);
        place(p, new Rect((int) x, (int) y, (int) x, (int) y), 270);
        return p;
    }

    // MARK: questions

    /** ask for some text */
    void ask(String title, String note, String hint, String value, String ok, Consumer<String> then) { ask(title, note, hint, value, ok, false, null, null, then); }
    Pop ask(String title, String note, String hint, String value, String ok, boolean lines, String other, Runnable otherTap, Consumer<String> then) {
        LinearLayout l = col();
        l.setPadding(px(20), 0, px(20), px(18));
        if (note != null) l.addView(hint(note));
        EditText e = field(hint, value);
        if (lines) { e.setSingleLine(false); e.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_MULTI_LINE | InputType.TYPE_TEXT_FLAG_CAP_SENTENCES); e.setMinLines(3); e.setGravity(Gravity.TOP); e.setPadding(px(14), px(12), px(14), px(12)); }
        e.setSelection(e.getText().length());
        l.addView(e, m(full(), 0, 8, 0, 14));
        LinearLayout b = row();
        Pop[] p = new Pop[1];
        if (other != null) { TextView o = button(other, false, () -> { p[0].close(); otherTap.run(); }); o.setTextColor(red); b.addView(o); }
        b.addView(new View(c), grow(1));
        b.addView(button("Cancel", false, () -> p[0].close()), m(wrap(), 0, 0, 8, 0));
        Runnable go = () -> { String s = e.getText().toString(); p[0].close(); then.accept(s); };
        b.addView(button(ok, true, go));
        l.addView(b);
        e.setOnEditorActionListener((v, a, k) -> { if (lines) return false; go.run(); return true; });
        p[0] = sheet(title, l, 420, 0);
        keyboard(e, true);
        return p[0];
    }
    void confirm(String title, String note, String ok, boolean danger, Runnable then) {
        LinearLayout l = col();
        l.setPadding(px(20), 0, px(20), px(18));
        l.addView(text(note, 15, soft));
        LinearLayout b = row();
        b.setGravity(Gravity.END);
        Pop[] p = new Pop[1];
        b.addView(button("Cancel", false, () -> p[0].close()), m(wrap(), 0, 18, 8, 0));
        TextView y = button(ok, true, () -> { p[0].close(); then.run(); });
        if (danger) { y.setBackground(ripple(round(red, 12, false), 12)); y.setTextColor(Color.WHITE); }
        b.addView(y, m(wrap(), 0, 18, 0, 0));
        l.addView(b);
        p[0] = sheet(title, l, 400, 0);
    }

    // MARK: messages

    private View toastView;
    private Runnable toastGone;
    /** a short message (with something to tap: Undo) */
    void toast(String s) { toast(s, null, null); }
    void toast(String s, String action, Runnable tap) {
        if (toastView != null) root.removeView(toastView);
        LinearLayout r = row();
        r.setPadding(px(18), px(11), px(action == null ? 18 : 8), px(11));
        r.setBackground(round(dark ? Color.rgb(72, 72, 76) : Color.rgb(44, 44, 46), 22, false));
        r.setElevation(px(24));
        TextView t = text(s, 14.5, Color.WHITE);
        t.setMaxWidth(px(phone() ? 250 : 460));
        r.addView(t);
        View me = r;
        if (action != null) {
            TextView a = text(action, 14.5, Color.rgb(120, 180, 255));
            a.setTypeface(MEDIUM);
            a.setPadding(px(14), px(4), px(10), px(4));
            a.setContentDescription(action);
            a.setOnClickListener(v -> { root.removeView(me); tap.run(); });
            r.addView(a);
        }
        FrameLayout.LayoutParams lp = new FrameLayout.LayoutParams(-2, -2, Gravity.BOTTOM | Gravity.CENTER_HORIZONTAL);
        lp.bottomMargin = (root instanceof EditorScreen ? (int) ((EditorScreen) root).pages.bottomInset : 0) + insetBottom() + px(28);
        root.addView(r, lp);
        r.announceForAccessibility(s);
        toastView = r;
        r.setAlpha(0);
        r.setTranslationY(px(10));
        r.animate().alpha(1).translationY(0).setDuration(170).start();
        if (toastGone != null) root.removeCallbacks(toastGone);
        toastGone = () -> me.animate().alpha(0).setDuration(200).withEndAction(() -> root.removeView(me)).start();
        root.postDelayed(toastGone, action != null ? 5000 : Math.max(2200, s.length() * 55L));
    }
}
