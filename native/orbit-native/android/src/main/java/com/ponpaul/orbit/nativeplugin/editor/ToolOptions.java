package com.ponpaul.orbit.nativeplugin.editor;

import android.graphics.Canvas;
import android.graphics.Paint;
import android.view.View;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;
import java.util.ArrayList;
import java.util.List;
import org.json.JSONArray;
import org.json.JSONObject;

/** what the tool bar shows for the tool in use: colours, sizes, and its one-tap choices */
final class ToolOptions {
    private final EditorScreen s;
    private final Ui ui;
    private final EdConfig cfg;
    private final ToolBar bar;
    private LinearLayout l;
    private boolean v;

    ToolOptions(EditorScreen s, ToolBar bar) { this.s = s; ui = s.ui; cfg = s.cfg; this.bar = bar; }

    void fill(LinearLayout into, boolean vertical) {
        l = into; v = vertical;
        ToolPanels p = new ToolPanels(s);
        String t = s.pages.tool;
        if (cfg.isInk(t)) {
            boolean marker = t.equals("highlighter");
            EdConfig.InkOpt o = cfg.ink.get(t);
            colours(marker ? "highlighter" : "ink", o.color, c -> { o.color = c; s.rebuild(); });
            line();
            for (int i = 0; i < 3; i++) {
                final int k = i;
                size(i, o.sizes[i], marker ? 0.62 : 3, Math.abs(o.size - o.sizes[i]) < 0.01, v -> {
                    if (Math.abs(o.size - o.sizes[k]) < 0.01) p.sizeSlot(v, t, k); else { o.size = o.sizes[k]; s.rebuild(); }
                });
            }
            if (marker) icon("equal", "Straight highlights", cfg.highlighterStraight, () -> { cfg.highlighterStraight = !cfg.highlighterStraight; put(cfg.options, "highlighterStraight", cfg.highlighterStraight); s.rebuild(); });
            more(b -> p.pen(b, t));
            return;
        }
        switch (t) {
            case "eraser": {
                boolean part = "partial".equals(cfg.eraserMode);
                View seg = ui.segments(new String[] {"Stroke", "Partial"}, part ? 1 : 0, k -> { cfg.eraserMode = k == 1 ? "partial" : "stroke"; });
                if (v) chip(part ? "Partial" : "Stroke", "Erase whole strokes or parts", b -> { cfg.eraserMode = part ? "stroke" : "partial"; s.rebuild(); });
                else add(seg, 132, 40, 4);
                double[] z = s.pages.eraserSizes();
                for (int i = 0; i < 3; i++) { final int k = i; size(i, z[i], 0.45, s.pages.eraserSlot() == i, x -> { if (s.pages.eraserSlot() == k) p.eraserSize(x, k); else { s.pages.useEraserSize(k); s.rebuild(); } }); }
                chip("Only " + (cfg.eraserOnly.equals("all") ? "" : ToolPanels.onlyName(cfg.eraserOnly) + " ") + "▾", "Only", p::eraseOnly);
                more(p::eraser);
                break;
            }
            case "lasso": {
                boolean box = s.pages.boxSelect();
                icon("lasso", "Free loop", !box, () -> p.setBox(false));
                icon("square-dashed-mouse-pointer", "Box", box, () -> p.setBox(true));
                chip("Select all", "Select all on this page", b -> s.selectAll());
                if (s.clip.has()) chip("Paste", "Paste", b -> s.clip.paste(null, 0, 0));
                break;
            }
            case "shape": {
                String kind = Shapes.kind(cfg);
                shape(kind, p);
                lineDot(cfg.shape.optString("stroke", "#1d1d1f"), c -> { p.stroke(c); s.rebuild(); });
                if (!Shapes.open(kind)) fillButton(p);
                line();
                double[] w = p.shapeSizes();
                for (int i = 0; i < 3; i++) { final int k = i; double sz = w[i]; size(i, sz, 2.4, Math.abs(cfg.shape.optDouble("strokeWidth", 2) - sz) < 0.01, x -> { if (Math.abs(cfg.shape.optDouble("strokeWidth", 2) - sz) < 0.01) p.shapeSize(x, k); else { put(cfg.shape, "strokeWidth", sz); s.rebuild(); } }); }
                more(p::shape);
                break;
            }
            case "underline": {
                String style = Underline.style(cfg);
                View pre = ui.drawn(c -> {
                    double[] adj = Underline.adjust(cfg, style);
                    float start = ui.px(6), end = v ? Ui.vw - ui.px(6) : ui.px(34);
                    preview(c, style, start, end, Ui.vh / 2f, ui.px(1.4), adj, hexInk());
                    if (!v) { Paint q = new Paint(Paint.ANTI_ALIAS_FLAG); q.setColor(s.chrome.toolbarInk()); q.setTextSize(ui.px(11.5)); c.drawText(Underline.title(style), ui.px(39), Ui.vh / 2f + ui.px(4), q); }
                });
                pre.setBackground(ui.ripple(ui.round(ui.fill, 10, false), 10));
                pre.setContentDescription("Underline style");
                pre.setOnClickListener(x -> p.underline(x));
                add(pre, v ? 44 : ui.phone() ? 112 : 130, 34, 4);
                lineDot(cfg.shape.optString("stroke", "#1d1d1f"), c -> { put(cfg.shape, "stroke", c); s.rebuild(); });
                line();
                double[] z = cfg.underlineSizes();
                for (int i = 0; i < 3; i++) { final int k = i; size(i, z[i], 3, cfg.shape.optInt("ulSize", 1) == i, x -> { if (cfg.shape.optInt("ulSize", 1) == k) p.underlineSize(x, k); else { put(cfg.shape, "ulSize", k); s.rebuild(); } }); }
                if (!v) hint("Drag under words");
                break;
            }
            case "tape": {
                View look = ui.drawn(c -> { Washi now = s.pages.washiStyle(); float k = ui.dp, h = (float) Math.min(22, Math.max(8, now.width)); c.save(); c.scale(k, k); c.translate(3, (Ui.vh / k - h) / 2); now.draw(c, Ui.vw / k - 6, h, "preview"); c.restore(); });
                look.setContentDescription("My tapes");
                look.setBackground(ui.ripple(ui.round(ui.fill, 10, false), 10));
                look.setOnClickListener(x -> new Tape(s).myTapes(x));
                add(look, v ? 44 : 84, 32, 4);
                chip("Customise", "Customise washi", p::tape);
                chip("Cover all", "Cover all", b -> new Tape(s).all(b, false));
                chip("Reveal all", "Reveal all", b -> new Tape(s).all(b, true));
                if (!v) hint("Drag to lay washi");
                break;
            }
            case "laser": {
                String look = s.pages.laserLook();
                for (String[] k : ToolPanels.LOOKS) icon(k[2], k[1], k[0].equals(look), () -> { s.pages.setLaser(null, k[0]); s.pages.clearLaser(); s.rebuild(); });
                line();
                if (look.equals("spotlight")) chip(Math.round(s.pages.laserNumber("spotlight-dark", 0.55f) * 100) + "%", "Spotlight darkness", p::laser);
                else {
                    View[] d = new View[1];
                    d[0] = ui.dot(look.equals("pointer") ? s.pages.pointerHex() : s.pages.laserColour(), 24, true, look.equals("pointer") ? "Pointer colour" : "Laser colour", () -> p.laser(d[0]));
                    l.addView(d[0], bar.cell(38, 42));
                }
                if (look.equals("dot")) {
                    boolean stay = "stay".equals(s.pages.laserMode());
                    if (v) chip(stay ? "Stay" : "Fade", "The line fades, or stays until you clear it", b -> { p.laserStay(!stay); s.rebuild(); });
                    else add(ui.segments(new String[] {"Fade", "Stay"}, stay ? 1 : 0, k -> p.laserStay(k == 1)), 120, 40, 4);
                }
                more(p::laser);
                break;
            }
            case "text": {
                String kind = cfg.text.optString("variant", "text");
                chip(ToolPanels.kindName(kind) + " ▾", "Kind of text", p::textKind);
                chip(ToolPanels.fontName(cfg.text.optString("font", "sans")) + " ▾", "Font", b -> p.fonts(b, cfg.text.optString("font", "sans"), k -> { put(cfg.text, "font", k); s.rebuild(); }));
                chip(Ui.one(cfg.text.optDouble("fontSize", 20)) + " ▾", "Text size", b -> p.textSizes(b, cfg.text.optDouble("fontSize", 20), k -> { put(cfg.text, "fontSize", k); s.rebuild(); }));
                icon("bold", "Bold", cfg.text.optBoolean("bold"), () -> { put(cfg.text, "bold", !cfg.text.optBoolean("bold")); s.rebuild(); });
                icon("italic", "Italic", cfg.text.optBoolean("italic"), () -> { put(cfg.text, "italic", !cfg.text.optBoolean("italic")); s.rebuild(); });
                line();
                colours("ink", cfg.text.optString("color", "#1d1d1f"), c -> { put(cfg.text, "color", c); s.rebuild(); });
                more(p::text);
                break;
            }
            case "connector": {
                colours("ink", cfg.shape.optString("stroke", "#1d1d1f"), c -> { put(cfg.shape, "stroke", c); s.rebuild(); });
                boolean arrow = cfg.shape.optBoolean("connectorArrow", true);
                icon("move-up-right", "Arrow at the end", arrow, () -> { put(cfg.shape, "connectorArrow", !arrow); s.rebuild(); });
                TextView h = ui.text(s.pages.connectFrom == null ? "Tap an item, then another" : "Now tap the other item", 13, ui.soft);
                if (!v) { h.setPadding(ui.px(10), 0, ui.px(10), 0); l.addView(h); }
                break;
            }
            default: {
                // the hand: reading
                icon("zoom-out", "Zoom out", false, () -> s.pages.zoomBy(1 / 1.25f));
                icon("zoom-in", "Zoom in", false, () -> s.pages.zoomBy(1.25f));
                icon("move-horizontal", "Fit the width", false, s.pages::fitWidth);
                icon("scan", "Whole page", false, s.pages::fitPage);
                chip("Go to page", "Go to a page", b -> s.goToPage());
                icon("search", "Search", false, s::openSearch);
            }
        }
    }

    /** an underline's look, drawn at screen size */
    private void preview(Canvas c, String style, float start, float end, float y, double sw, double[] adj, String colour) {
        c.save();
        c.scale(ui.dp * 0.8f, ui.dp * 0.8f);
        float k = 1 / (ui.dp * 0.8f);
        Underline.draw(c, style, start * k, end * k, y * k, 1.8, adj[0], adj[1], colour, false);
        c.restore();
    }
    static void put(JSONObject o, String k, Object v) { try { o.put(k, v); } catch (Exception ignored) {} }
    private String hexInk() { return Chrome.light(s.chrome.toolbarInk()) ? "#f2f2f7" : "#1d1d1f"; }

    // MARK: pieces

    private void line() { l.addView(bar.line(v)); }
    private void add(View x, double along, double across, double gap) { LinearLayout.LayoutParams p = v ? ui.size(across, along) : ui.size(along, across); if (v) ui.m(p, 0, gap, 0, gap); else ui.m(p, gap, 0, gap, 0); l.addView(x, p); }
    private void icon(String ic, String label, boolean on, Runnable tap) { FrameLayout f = ui.icon(ic, label, 20, ui.ink, tap); ui.lit(f, on); f.setSelected(on); l.addView(f, bar.cell(42, 42)); }
    private void chip(String t, String label, java.util.function.Consumer<View> tap) {
        TextView c = ui.chip(t, false, null);
        if (v) { c.setTextSize(11); c.setPadding(ui.px(2), 0, ui.px(2), 0); c.setMaxLines(2); c.setSingleLine(false); }
        c.setContentDescription(label);
        c.setOnClickListener(tap::accept);
        l.addView(c, v ? ui.m(ui.size(46, 38), 0, 4, 0, 4) : ui.m(ui.size(-2, 36), 4, 0, 4, 0));
    }
    private void more(java.util.function.Consumer<View> tap) { FrameLayout f = ui.icon("ellipsis", "More for this tool", 20, ui.ink, null); f.setOnClickListener(tap::accept); l.addView(f, bar.cell(42, 42)); }
    /** one colour, named: tap to change it */
    private void lineDot(String colour, Pick pick) {
        View[] d = new View[1];
        d[0] = ui.dot(colour, 24, true, "Line colour", () -> new ColorPanel(s, "ink").open(d[0], colour, -1, pick::on));
        l.addView(d[0], bar.cell(38, 42));
    }
    private void hint(String text) {
        TextView h = ui.text(text, 13, ui.soft);
        h.setPadding(ui.px(8), 0, ui.px(8), 0);
        h.setSingleLine(true);
        l.addView(h);
    }
    private void dot(String c, boolean on, String label, Runnable tap) { l.addView(ui.dot(c, 24, on, label, tap), bar.cell(35, 42)); }

    interface Pick { void on(String hex); }
    /** the palette in use, all of it; tap the lit one to change it, ＋ for more */
    private void colours(String kind, String now, Pick pick) {
        ColorPanel cp = new ColorPanel(s, kind).onBar();
        List<String> pal = cp.palette();
        boolean in = false;
        for (int i = 0; i < pal.size(); i++) {
            String c = pal.get(i);
            boolean on = c.equalsIgnoreCase(now);
            in |= on;
            final int k = i;
            View[] d = new View[1];
            d[0] = ui.dot(c, 24, on, "Colour " + c, () -> { if (on) cp.open(d[0], now, k, pick::on); else pick.on(c); });
            holdToMove(d[0], cp, k, pal.size());
            l.addView(d[0], bar.cell(35, 42));
        }
        // a colour that isn't in the palette
        if (!in && !now.isEmpty()) { View[] d = new View[1]; d[0] = ui.dot(now, 24, true, "Colour " + now, () -> cp.open(d[0], now, -1, pick::on)); l.addView(d[0], bar.cell(35, 42)); }
        // the rainbow +
        View plus = ui.drawn(c -> {
            Paint q = new Paint(Paint.ANTI_ALIAS_FLAG);
            float x = Ui.vw / 2f, y = Ui.vh / 2f;
            int[] hues = {0xffff3b30, 0xffffcc00, 0xff34c759, 0xff0a84ff, 0xffbf5af2, 0xffff3b30};
            q.setShader(new android.graphics.SweepGradient(x, y, hues, null));
            c.drawCircle(x, y, ui.px(12), q);
            q.setShader(null);
            q.setColor(0xffffffff);
            q.setStrokeWidth(ui.px(2));
            q.setStrokeCap(Paint.Cap.ROUND);
            float k = ui.px(5);
            c.drawLine(x - k, y, x + k, y, q);
            c.drawLine(x, y - k, x, y + k, q);
        });
        plus.setContentDescription("Add colour");
        plus.setBackground(ui.ripple(null, 12));
        plus.setOnClickListener(x -> cp.open(x, now, -1, pick::on));
        l.addView(plus, bar.cell(40, 42));
    }

    /** hold a colour briefly and drag it along the bar to move it; a tap is a tap */
    @android.annotation.SuppressLint("ClickableViewAccessibility")
    private void holdToMove(View dot, ColorPanel cp, int from, int count) {
        float[] down = new float[2];
        boolean[] lifted = {false};
        Runnable lift = () -> {
            lifted[0] = true;
            dot.getParent().requestDisallowInterceptTouchEvent(true);
            dot.performHapticFeedback(android.view.HapticFeedbackConstants.LONG_PRESS);
            dot.setScaleX(1.3f); dot.setScaleY(1.3f); dot.setElevation(ui.px(4));
        };
        dot.setOnTouchListener((v, e) -> {
            int a = e.getActionMasked();
            boolean tall = bar.vertical();
            float moved = tall ? e.getRawY() - down[1] : e.getRawX() - down[0];
            if (a == android.view.MotionEvent.ACTION_DOWN) { down[0] = e.getRawX(); down[1] = e.getRawY(); lifted[0] = false; v.setPressed(true); v.postDelayed(lift, 280); }
            else if (a == android.view.MotionEvent.ACTION_MOVE) {
                if (lifted[0]) { if (tall) v.setTranslationY(moved); else v.setTranslationX(moved); }
                else if (Math.hypot(e.getRawX() - down[0], e.getRawY() - down[1]) > ui.px(10)) { v.removeCallbacks(lift); v.setPressed(false); }
            } else {
                v.removeCallbacks(lift);
                boolean tap = a == android.view.MotionEvent.ACTION_UP && !lifted[0] && v.isPressed();
                v.setPressed(false);
                if (tap) v.performClick();
                if (lifted[0]) {
                    v.setScaleX(1); v.setScaleY(1); v.setTranslationX(0); v.setTranslationY(0); v.setElevation(0);
                    int size = tall ? v.getHeight() : v.getWidth();
                    int to = a == android.view.MotionEvent.ACTION_UP && size > 0 ? Math.max(0, Math.min(count - 1, from + Math.round(moved / size))) : from;
                    if (to != from) {
                        List<String> q = cp.palette();
                        q.add(to, q.remove(from));
                        cp.store(q);
                        s.rebuild();
                    }
                }
            }
            return true;
        });
    }

    private void size(int i, double value, double scale, boolean on, java.util.function.Consumer<View> tap) {
        View d = ui.drawn(c -> {
            Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
            p.setColor(s.chrome.toolbarInk());
            c.drawCircle(Ui.vw / 2f, Ui.vh / 2f, (float) Math.max(ui.px(1.6), Math.min(ui.px(11), value * scale * ui.dp / 2)), p);
        });
        d.setBackground(on ? ui.ripple(ui.round(ui.wash(ui.dark ? 0.42 : 0.24), 12, false), 12) : ui.ripple(null, 12));
        d.setContentDescription("Size " + (i + 1) + " (" + Ui.one(value) + ")" + (on ? ", tap to change" : ""));
        d.setOnClickListener(tap::accept);
        l.addView(d, bar.cell(38, 40));
    }

    private void shape(String kind, ToolPanels p) {
        View b = p.shapeTile(kind, 22);
        b.setBackground(ui.ripple(ui.round(ui.fill, 10, false), 10));
        b.setContentDescription("Shape: " + kind);
        b.setOnClickListener(p::shapeKinds);
        add(b, 40, 36, 5);
    }
    private void fillButton(ToolPanels p) {
        String f = cfg.shape.optString("fill", "");
        View b = ui.drawn(c -> {
            Paint q = new Paint(Paint.ANTI_ALIAS_FLAG);
            float r = ui.px(10), x = Ui.vw / 2f, y = Ui.vh / 2f;
            if (!f.isEmpty()) { q.setColor(NotebookView.parseColor(f, 1)); c.drawRoundRect(x - r, y - r, x + r, y + r, ui.px(5), ui.px(5), q); }
            q.setStyle(Paint.Style.STROKE); q.setStrokeWidth(ui.px(1.6)); q.setColor(s.chrome.toolbarInk());
            c.drawRoundRect(x - r, y - r, x + r, y + r, ui.px(5), ui.px(5), q);
            if (f.isEmpty()) { q.setColor(ui.red); c.drawLine(x - r * 0.7f, y + r * 0.7f, x + r * 0.7f, y - r * 0.7f, q); }
        });
        b.setContentDescription("Fill");
        b.setBackground(ui.ripple(null, 12));
        b.setOnClickListener(p::fill);
        l.addView(b, bar.cell(40, 42));
    }
}
