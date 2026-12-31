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
                double[] z = {8, 16, 34};
                for (int i = 0; i < 3; i++) { double w = z[i]; size(i, w, 0.6, Math.abs(cfg.eraserSize - w) < w * 0.25, v -> { cfg.eraserSize = w; s.rebuild(); }); }
                chip("partial".equals(cfg.eraserMode) ? "Parts" : "Strokes", "Erase whole strokes or parts", b -> { cfg.eraserMode = "partial".equals(cfg.eraserMode) ? "stroke" : "partial"; s.rebuild(); s.ui.toast("partial".equals(cfg.eraserMode) ? "Erases only what it touches" : "Erases whole strokes"); });
                chip(ToolPanels.onlyName(cfg.eraserOnly) + " ▾", "What the eraser takes", p::eraseOnly);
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
                String kind = cfg.shape.optString("kind", "rect");
                shape(kind, p);
                colours("ink", cfg.shape.optString("stroke", "#1d1d1f"), c -> {
                    String was = cfg.shape.optString("stroke"), f = cfg.shape.optString("fill");
                    put(cfg.shape, "stroke", c);
                    if (!f.isEmpty() && f.toLowerCase().startsWith(was.toLowerCase())) put(cfg.shape, "fill", c + f.substring(Math.min(7, f.length())));
                    s.rebuild();
                });
                line();
                fillButton(p);
                double[] w = {1.5, 3, 6};
                for (int i = 0; i < 3; i++) { double k = w[i]; size(i, k, 2.4, Math.abs(cfg.shape.optDouble("strokeWidth", 2) - k) < 0.6, v -> { put(cfg.shape, "strokeWidth", k); s.rebuild(); }); }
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
                boolean study = cfg.studyTape();
                icon("eye-off", "Study tape: cover answers, tap to peek", study, () -> { put(cfg.shape, "tapeKind", "tape"); s.rebuild(); });
                icon("bandage", "Washi tape: decorate", !study, () -> { put(cfg.shape, "tapeKind", "washi"); s.rebuild(); });
                line();
                if (study) {
                    for (String c : ToolPanels.TAPES) dot(c, c.equalsIgnoreCase(cfg.shape.optString("tapeColour", "#ff9f0a")), "Tape colour " + c, () -> { put(cfg.shape, "tapeColour", c); s.rebuild(); });
                    chip("Peek all", "Show everything under the tapes on this page", b -> s.tapes(true));
                    chip("Cover all", "Cover everything on this page again", b -> s.tapes(false));
                } else {
                    View look = ui.drawn(c -> { Washi now = s.pages.washiStyle(); float k = Ui.vh / (float) Math.max(10, now.width); c.save(); c.scale(k, k); now.draw(c, Ui.vw / k, (float) now.width, "preview"); c.restore(); });
                    look.setContentDescription("Washi tape look");
                    look.setOnClickListener(p::tape);
                    add(look, v ? 40 : 76, 22, 8);
                    chip("Customise", "Customise the tape", p::tape);
                }
                break;
            }
            case "laser": {
                String[][] looks = {{"line", "Line", "pencil-line"}, {"dot", "Dot", "circle-dot"}, {"spotlight", "Spotlight", "spotlight"}};
                for (String[] k : looks) icon(k[2], k[1], k[0].equals(s.pages.laserLook()), () -> { s.pages.setLaser(null, k[0]); s.pages.clearLaser(); s.rebuild(); });
                line();
                for (String c : ToolPanels.LASERS) dot(c, c.equalsIgnoreCase(s.pages.laserColour()), "Laser colour " + c, () -> { s.pages.setLaser(c, null); s.rebuild(); });
                boolean stay = "stay".equals(s.pages.laserMode());
                chip(stay ? "Stays" : "Fades", "The line fades, or stays until you clear it", b -> { try { cfg.options.put("laser", new JSONObject().put("mode", stay ? "fade" : "stay")); } catch (Exception ignored) {} s.pages.clearLaser(); s.rebuild(); });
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
        ColorPanel cp = new ColorPanel(s, kind);
        List<String> pal = cp.palette();
        boolean in = false;
        for (int i = 0; i < pal.size(); i++) {
            String c = pal.get(i);
            boolean on = c.equalsIgnoreCase(now);
            in |= on;
            final int k = i;
            View[] d = new View[1];
            d[0] = ui.dot(c, 24, on, "Colour " + c, () -> { if (on) cp.open(d[0], now, k, pick::on); else pick.on(c); });
            l.addView(d[0], bar.cell(35, 42));
        }
        // a colour that isn't in the palette
        if (!in && !now.isEmpty()) { View[] d = new View[1]; d[0] = ui.dot(now, 24, true, "Colour " + now, () -> cp.open(d[0], now, -1, pick::on)); l.addView(d[0], bar.cell(35, 42)); }
        FrameLayout f = ui.icon("palette", "More colours and palettes", 20, ui.ink, null);
        f.setOnClickListener(x -> cp.open(f, now, -1, pick::on));
        l.addView(f, bar.cell(40, 42));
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
        b.setOnClickListener(p::shape);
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
