package com.ponpaul.orbit.nativeplugin.editor;

import android.graphics.Canvas;
import android.graphics.Paint;
import android.view.Gravity;
import android.view.View;
import android.widget.FrameLayout;
import android.widget.HorizontalScrollView;
import android.widget.LinearLayout;
import android.widget.TextView;
import java.util.ArrayList;
import java.util.List;
import java.util.function.Consumer;
import java.util.function.DoubleConsumer;
import org.json.JSONArray;
import org.json.JSONObject;

/** each tool's own panel (tap the tool again, or ⋯ on the bar) */
final class ToolPanels {
    private final EditorScreen s;
    private final Ui ui;
    private final EdConfig cfg;
    ToolPanels(EditorScreen s) { this.s = s; ui = s.ui; cfg = s.cfg; }

    static final String[] TAPES = {"#ff9f0a", "#ff6482", "#ffd60a", "#34c759", "#5ac8fa", "#0a84ff", "#bf5af2", "#8e8e93", "#1d1d1f"};
    static final String[] LASERS = {"#ff2d55", "#ff9500", "#34c759", "#0a84ff", "#af52de"};
    static final String[][] KINDS = {{"text", "Text"}, {"heading", "Heading"}, {"checklist", "Checklist"}, {"sticky", "Sticky note"}, {"callout", "Callout"}};
    static final double[] SIZES = {10, 12, 14, 16, 18, 20, 24, 28, 32, 40, 48, 64, 80};
    static String kindName(String k) { for (String[] a : KINDS) if (a[0].equals(k)) return a[1]; return "Text"; }
    static String fontName(String k) { for (String[] a : TextDraw.FONTS) if (a[0].equals(k)) return a[1]; return "System"; }
    static final String[][] ONLY = {{"all", "All"}, {"pen", "Pens"}, {"pencil", "Pencil"}, {"highlighter", "Highlighter"}, {"shapes", "Shapes"}};
    static String onlyName(String k) { for (String[] a : ONLY) if (a[0].equals(k)) return a[1]; return "All"; }
    private void put(JSONObject o, String k, Object v) { ToolOptions.put(o, k, v); }
    private Ui.Pop show(View c, View anchor, double w) { Ui.Pop p = ui.pop(c, anchor, w); p.onClose = s::rebuild; return p; }

    // MARK: pens

    void pen(View anchor, String tool) {
        LinearLayout c = ui.col();
        boolean pen = ToolBar.isPen(tool);
        Ui.Pop[] pop = new Ui.Pop[1];
        String[] t = {tool};
        if (pen) {
            c.addView(ui.head("Pen"));
            LinearLayout r = ui.row();
            String[] names = {"Fountain", "Pen", "Ballpoint", "Brush"};
            for (int i = 0; i < 4; i++) {
                String k = EdConfig.PENS[i];
                LinearLayout b = ui.col();
                b.setGravity(Gravity.CENTER);
                View sample = ui.drawn(cv -> {
                    double[] p = new double[60 * 3];
                    for (int j = 0; j < 60; j++) { double f = j / 59.0; p[j * 3] = 6 + f * (Ui.vw / ui.dp - 12); p[j * 3 + 1] = 13 + Math.sin(f * 7) * 6; p[j * 3 + 2] = 0.25 + 0.6 * Math.sin(f * Math.PI); }
                    Paint q = new Paint(Paint.ANTI_ALIAS_FLAG);
                    q.setColor(ui.ink);
                    cv.scale(ui.dp, ui.dp);
                    cv.drawPath(EdObj.toPath(com.ponpaul.orbit.nativeplugin.ink.Ink.outline(p, k, k.equals("brush") ? 6 : 2.6, true, true)), q);
                });
                b.addView(sample, ui.size(66, 26));
                TextView nm = ui.text(names[i], 12, ui.ink);
                nm.setGravity(Gravity.CENTER);
                b.addView(nm);
                b.setPadding(0, ui.px(6), 0, ui.px(6));
                b.setBackground(ui.ripple(k.equals(tool) ? ui.round(ui.wash(ui.dark ? 0.42 : 0.2), 12, false) : null, 12));
                b.setContentDescription(names[i]);
                b.setOnClickListener(v -> { cfg.penType = k; s.setTool(k); pop[0].close(); });
                r.addView(b, ui.grow(-2));
            }
            c.addView(r);
        }
        EdConfig.InkOpt o = cfg.ink.get(t[0]);
        double max = tool.equals("highlighter") ? 40 : tool.equals("brush") ? 24 : 14;
        View sample = ui.drawn(cv -> { Paint q = new Paint(Paint.ANTI_ALIAS_FLAG); q.setColor(NotebookView.parseColor(o.color, tool.equals("highlighter") ? 0.45 : 1)); q.setStrokeCap(Paint.Cap.ROUND); q.setStrokeWidth((float) (o.size * ui.dp)); float y = Ui.vh / 2f, m = (float) (o.size * ui.dp / 2) + 4; cv.drawLine(m, y, Ui.vw - m, y, q); });
        c.addView(ui.slider("Thickness", o.size, tool.equals("highlighter") ? 4 : 0.4, max, Ui::one, v -> { double n = Math.round(v * 10) / 10.0; for (int i = 0; i < 3; i++) if (Math.abs(o.sizes[i] - o.size) < 0.01) { o.sizes[i] = n; break; } o.size = n; sample.invalidate(); }));
        c.addView(sample, ui.size(-1, tool.equals("highlighter") ? 44 : 26));
        if (tool.equals("highlighter")) c.addView(ui.toggle("Straight lines", "Nearly straight highlights become straight", cfg.highlighterStraight, v -> { cfg.highlighterStraight = v; put(cfg.options, "highlighterStraight", v); }));
        c.addView(ui.slider("Stabilization", cfg.options.optDouble("stabilization", 0), 0, 1, Ui::percent, v -> put(cfg.options, "stabilization", Math.round(v * 100) / 100.0)));
        c.addView(ui.toggle("Hold to make a shape", "Keep the pen still at the end of a line, box or circle", s.pages.pref("hold-shape", true), v -> s.pages.pref("hold-shape", v)));
        c.addView(ui.toggle("Scratch to erase", "Scribble back and forth over ink to erase it", Scratch.on(s.getContext()), v -> Scratch.set(s.getContext(), v)));
        pop[0] = show(c, anchor, 344);
    }

    void sizeSlot(View anchor, String tool, int slot) {
        EdConfig.InkOpt o = cfg.ink.get(tool);
        LinearLayout c = ui.col();
        c.addView(ui.slider("Size " + (slot + 1), o.sizes[slot], tool.equals("highlighter") ? 4 : 0.4, tool.equals("highlighter") ? 40 : tool.equals("brush") ? 24 : 14, Ui::one, v -> { o.sizes[slot] = Math.round(v * 10) / 10.0; o.size = o.sizes[slot]; }));
        show(c, anchor, 290);
    }

    // MARK: eraser

    void eraser(View anchor) {
        LinearLayout c = ui.col();
        c.addView(ui.head("Erases"));
        c.addView(ui.segments(new String[] {"Whole strokes", "What it touches"}, "partial".equals(cfg.eraserMode) ? 1 : 0, k -> cfg.eraserMode = k == 1 ? "partial" : "stroke"));
        c.addView(ui.slider("Size", cfg.eraserSize, 4, 120, Ui::one, v -> cfg.eraserSize = Math.round(v)));
        c.addView(ui.head("Only"));
        Ui.Flow f = ui.flow(8);
        Ui.Pop[] pop = new Ui.Pop[1];
        for (String[] a : ONLY) f.put(ui.chip(a[1], a[0].equals(cfg.eraserOnly), () -> { cfg.eraserOnly = a[0]; pop[0].close(); }), -2, ui.px(38));
        c.addView(f);
        c.addView(ui.toggle("Back to the pen after erasing", null, s.pages.pref("eraser-back", false), v -> s.pages.pref("eraser-back", v)));
        LinearLayout b = ui.row();
        b.addView(ui.button("Clear ink on page", false, () -> { pop[0].close(); s.clearPage(true); }), ui.grow(-2));
        c.addView(b, ui.m(Ui.full(), 0, 8, 0, 0));
        pop[0] = show(c, anchor, 340);
    }
    void eraseOnly(View anchor) {
        List<Ui.Item> l = new ArrayList<>();
        for (String[] a : ONLY) l.add(new Ui.Item(null, a[1], () -> { cfg.eraserOnly = a[0]; s.rebuild(); }).on(a[0].equals(cfg.eraserOnly)));
        ui.menu(anchor, "Erase only", l, 220);
    }

    // MARK: select

    void setBox(boolean on) { s.pages.pref("select-box", on); s.rebuild(); }
    void select(View anchor) {
        List<Ui.Item> l = new ArrayList<>();
        boolean box = s.pages.boxSelect();
        l.add(new Ui.Item("lasso", "Free loop", () -> setBox(false)).on(!box));
        l.add(new Ui.Item("square-dashed-mouse-pointer", "Box", () -> setBox(true)).on(box));
        l.add(Ui.LINE);
        l.add(new Ui.Item("text-select", "Select all on this page", s::selectAll));
        if (s.clip.has()) l.add(new Ui.Item("clipboard-paste", "Paste", () -> s.clip.paste(null, 0, 0)));
        boolean g = s.pages.pref("guides", true);
        l.add(new Ui.Item("between-horizontal-start", "Line up while moving", () -> s.pages.pref("guides", !g)).on(g));
        ui.menu(anchor, null, l);
    }

    // MARK: shapes

    View shapeTile(String kind, double size) {
        return ui.drawn(c -> {
            float w = ui.px(size), h = ui.px(size * 0.8), x = (Ui.vw - w) / 2f, y = (Ui.vh - h) / 2f;
            c.save();
            c.translate(x, y);
            c.scale(ui.dp, ui.dp);
            try {
                EdConfig k = new EdConfig();
                k.shape = new JSONObject().put("kind", kind).put("stroke", cfg.dark ? "#f2f2f7" : "#1d1d1f").put("strokeWidth", 1.7).put("radius", 2);
                Shapes.draw(c, Shapes.tool(k, "", 0, 0, kind.equals("line") || kind.equals("arrow") || kind.equals("double") ? size * 0.8 : 0, size, kind.equals("line") || kind.equals("arrow") || kind.equals("double") ? 0 : size * 0.8), false);
            } catch (Exception ignored) {}
            c.restore();
        });
    }

    void shape(View anchor) {
        LinearLayout c = ui.col();
        Ui.Pop[] pop = new Ui.Pop[1];
        c.addView(ui.head("Shape"));
        Ui.Flow f = ui.flow(6);
        String now = cfg.shape.optString("kind", "rect");
        for (String[] a : Shapes.KINDS) {
            View t = shapeTile(a[0], 26);
            t.setBackground(ui.ripple(ui.round(a[0].equals(now) ? ui.wash(ui.dark ? 0.42 : 0.24) : ui.fill, 12, false), 12));
            t.setContentDescription(a[1]);
            t.setOnClickListener(v -> { put(cfg.shape, "kind", a[0]); pop[0].close(); });
            f.put(t, ui.px(70), ui.px(48));
        }
        c.addView(f);
        c.addView(ui.slider("Line width", cfg.shape.optDouble("strokeWidth", 2), 0.5, 16, Ui::one, v -> put(cfg.shape, "strokeWidth", Math.round(v * 2) / 2.0)));
        String[] styles = {"solid", "dashed", "dotted"};
        int ls = java.util.Arrays.asList(styles).indexOf(cfg.shape.optString("lineStyle", "solid"));
        c.addView(ui.segments(new String[] {"Solid", "Dashed", "Dotted"}, ls, k -> put(cfg.shape, "lineStyle", styles[k])), ui.m(Ui.full(), 0, 8, 0, 0));
        if (now.equals("rect")) c.addView(ui.slider("Corners", cfg.shape.optDouble("radius", 6), 0, 40, Ui::one, v -> put(cfg.shape, "radius", Math.round(v))));
        c.addView(ui.head("Fill"));
        c.addView(fills());
        c.addView(ui.slider("Opacity", cfg.shape.optDouble("opacity", 1), 0.1, 1, Ui::percent, v -> put(cfg.shape, "opacity", Math.round(v * 20) / 20.0)));
        pop[0] = show(c, anchor, 344);
    }
    private LinearLayout fills() {
        String f0 = cfg.shape.optString("fill", ""), st = cfg.shape.optString("stroke", "#1d1d1f");
        return ui.segments(new String[] {"None", "Light", "Solid"}, f0.isEmpty() ? 0 : f0.length() > 7 ? 1 : 2, k -> put(cfg.shape, "fill", k == 0 ? "" : k == 1 ? st + "33" : st));
    }
    void fill(View anchor) {
        LinearLayout c = ui.col();
        c.addView(ui.head("Fill"));
        c.addView(fills());
        Ui.Flow f = ui.flow(4);
        String now = cfg.shape.optString("fill", "");
        Ui.Pop[] pop = new Ui.Pop[1];
        List<String> l = new ArrayList<>(new ColorPanel(s, "ink").palette());
        l.addAll(java.util.Arrays.asList("#fff3a3", "#c9f2c7", "#bfe6ff", "#ffd1dc", "#e3d2ff", "#ffffff"));
        for (String x : l) f.put(ui.dot(x, 28, now.startsWith(x), "Fill " + x, () -> { put(cfg.shape, "fill", now.length() > 7 ? x + now.substring(7) : x); pop[0].close(); }), ui.px(36), ui.px(38));
        c.addView(f, ui.m(Ui.full(), 0, 10, 0, 0));
        pop[0] = show(c, anchor, 300);
    }

    /** Style, Height and Spacing for the next underline */
    void underline(View anchor) { underlinePanel(anchor, false); }
    /** the same for underlines already on the page, with their colour and thickness */
    void underlineSelected(View anchor) { underlinePanel(anchor, true); }

    private void underlinePanel(View anchor, boolean sel) {
        LinearLayout c = ui.col();
        Runnable[] fill = new Runnable[1];
        boolean[] dragging = {false};
        fill[0] = () -> {
            c.removeAllViews();
            List<Underline.Look> looks = sel ? Underline.looks(s.pages.selected(), s.pages.selectionPageItems()) : null;
            if (sel && looks.isEmpty()) return;
            Underline.Look one = sel ? looks.get(0) : null;
            String style = sel ? one.style : Underline.style(cfg);
            double[] adj = sel ? new double[] {one.height, one.spacing} : Underline.adjust(cfg, style);
            String colour = sel ? one.colour : cfg.shape.optString("stroke", "#1d1d1f");
            double width = sel ? one.width : cfg.underlineWidth();
            c.addView(ui.head("Style"));
            Ui.Flow f = ui.flow(6);
            for (String[] a : Shapes.UNDERLINES) {
                LinearLayout t = ui.col();
                t.setGravity(Gravity.CENTER);
                t.addView(ui.drawn(cv -> look(cv, a[0], Underline.adjust(cfg, a[0]), ui.dark ? "#f2f2f7" : "#1d1d1f", 1.6)), ui.size(-1, 28));
                TextView n = ui.text(a[1], 11, ui.soft);
                n.setGravity(Gravity.CENTER);
                n.setSingleLine(true);
                t.addView(n);
                t.setBackground(ui.ripple(ui.round(a[0].equals(style) ? ui.wash(ui.dark ? 0.42 : 0.24) : ui.fill, 12, false), 12));
                t.setContentDescription(a[1]);
                t.setSelected(a[0].equals(style));
                t.setOnClickListener(v -> {
                    if (sel) s.selection.underline(l -> { if (!l.style.equals(a[0])) { double[] d = Underline.adjust(cfg, a[0]); l.style = a[0]; l.height = d[0]; l.spacing = d[1]; } });
                    else { put(cfg.shape, "underline", a[0]); s.rebuild(); }
                    fill[0].run();
                });
                f.put(t, ui.px(98), ui.px(52));
            }
            c.addView(f);
            double[] now = {adj[0], adj[1], width};
            View big = ui.drawn(cv -> look(cv, style, now, colour, now[2]));
            big.setBackground(ui.round(ui.fill, 12, false));
            big.setContentDescription("Preview");
            c.addView(big, ui.m(ui.size(-1, 56), 0, 8, 0, 0));
            Runnable apply = () -> {
                if (sel) s.model.beginGesture();
                if (sel) s.selection.underline(l -> { l.height = now[0]; l.spacing = now[1]; l.width = now[2]; });
                else { Underline.setAdjust(cfg, style, now[0], now[1]); s.rebuild(); }
                big.invalidate();
            };
            if (Underline.hasHeight(style)) c.addView(step(ui.slider("Height", now[0], 0.5, 3, Ui::percent, v -> { now[0] = Math.round(v * 20) / 20.0; apply.run(); })));
            if (Underline.hasSpacing(style)) c.addView(step(ui.slider("Spacing", now[1], 0.6, 3, Ui::percent, v -> { now[1] = Math.round(v * 20) / 20.0; apply.run(); })));
            if (Underline.hasHeight(style) || Underline.hasSpacing(style)) c.addView(ui.button("Reset", false, () -> { now[0] = 1; now[1] = 1; apply.run(); fill[0].run(); }), ui.m(Ui.wrap(), 0, 6, 0, 0));
            if (sel) {
                c.addView(ui.head("Line colour"));
                Ui.Flow cf = ui.flow(8);
                for (String col : new ColorPanel(s, "ink").palette())
                    cf.put(ui.dot(col, 26, col.equalsIgnoreCase(colour), "Colour " + col, () -> { s.selection.underline(l -> l.colour = col); fill[0].run(); }), ui.px(34), ui.px(34));
                c.addView(cf);
                c.addView(step(ui.slider("Thickness", width, 0.5, 12, Ui::one, v -> { now[2] = Math.round(v * 2) / 2.0; apply.run(); })));
            }
        };
        fill[0].run();
        Ui.Pop p = show(c, anchor, 344);
        // one undo step for each drag
        if (sel) p.onClose = () -> s.model.endGesture();
    }

    /** a slider whose whole drag is one undo step */
    private View step(LinearLayout slider) { ((Ui.Slide) slider.getTag()).done = () -> s.model.endGesture(); return slider; }

    /** an underline's style in a small picture: tall ornaments are shown smaller so they fit */
    private void look(Canvas cv, String style, double[] adj, String colour, double width) {
        cv.save();
        float k = ui.dp;
        cv.scale(k, k);
        float w = Ui.vw / k, h = Ui.vh / k;
        double reach = 1;
        for (Underline.Part p : Underline.parts(style, 8, w - 8, 0, width, adj[0], adj[1])) {
            if (p.pts != null) for (int i = 1; i < p.pts.length; i += 2) reach = Math.max(reach, Math.abs(p.pts[i]) + p.sw / 2);
            else reach = Math.max(reach, Math.abs(p.box[1]) + p.sw / 2);
        }
        float fit = (float) Math.min(1, (h / 2 - 2) / reach);
        cv.translate(0, h / 2);
        cv.scale(1, fit);
        Underline.draw(cv, style, 8, w - 8, 0, width, adj[0], adj[1], colour, false);
        cv.restore();
    }

    /** one of a style's three sizes */
    void underlineSize(View anchor, int slot) {
        LinearLayout c = ui.col();
        String style = Underline.style(cfg);
        double[] z = cfg.underlineSizes();
        c.addView(ui.slider(Underline.title(style) + " · size " + (slot + 1), z[slot], 0.5, 12, Ui::one, v -> {
            z[slot] = Math.round(v * 2) / 2.0;
            JSONObject all = cfg.shape.optJSONObject("ulSizes");
            if (all == null) put(cfg.shape, "ulSizes", all = new JSONObject());
            JSONArray a = new JSONArray();
            try { for (double x : z) a.put(x); } catch (Exception ignored) {}
            put(all, style, a);
            s.rebuild();
        }));
        show(c, anchor, 290);
    }

    void connector(View anchor) {
        LinearLayout c = ui.col();
        c.addView(ui.hint("Tap one item, then another. The line stays joined when you move them."));
        c.addView(ui.toggle("Arrow at the end", null, cfg.shape.optBoolean("connectorArrow", true), v -> put(cfg.shape, "connectorArrow", v)));
        show(c, anchor, 300);
    }

    // MARK: laser

    void laser(View anchor) {
        LinearLayout c = ui.col();
        c.addView(ui.head("Look"));
        String[] k = {"line", "dot", "spotlight"};
        c.addView(ui.segments(new String[] {"Line", "Dot", "Spotlight"}, java.util.Arrays.asList(k).indexOf(s.pages.laserLook()), i -> { s.pages.setLaser(null, k[i]); s.pages.clearLaser(); }));
        c.addView(ui.head("Colour"));
        Ui.Flow f = ui.flow(4);
        Ui.Pop[] pop = new Ui.Pop[1];
        for (String x : LASERS) f.put(ui.dot(x, 28, x.equalsIgnoreCase(s.pages.laserColour()), "Laser colour " + x, () -> { s.pages.setLaser(x, null); pop[0].close(); }), ui.px(40), ui.px(40));
        c.addView(f);
        c.addView(ui.toggle("Keep the line until I clear it", null, "stay".equals(s.pages.laserMode()), v -> { try { cfg.options.put("laser", new JSONObject().put("mode", v ? "stay" : "fade")); } catch (Exception ignored) {} s.pages.clearLaser(); }));
        pop[0] = show(c, anchor, 300);
    }

    // MARK: text

    void textKind(View anchor) {
        List<Ui.Item> l = new ArrayList<>();
        String[] ic = {"type", "heading", "list-checks", "sticky-note", "message-square-quote"};
        for (int i = 0; i < KINDS.length; i++) { String[] a = KINDS[i]; l.add(new Ui.Item(ic[i], a[1], () -> { put(cfg.text, "variant", a[0]); s.rebuild(); }).on(a[0].equals(cfg.text.optString("variant", "text")))); }
        ui.menu(anchor, null, l, 240);
    }
    void fonts(View anchor, String now, Consumer<String> pick) {
        LinearLayout c = ui.col();
        Ui.Pop[] pop = new Ui.Pop[1];
        for (String[] a : TextDraw.FONTS) {
            LinearLayout r = ui.row();
            r.setMinimumHeight(ui.px(46));
            r.setPadding(ui.px(14), 0, ui.px(12), 0);
            TextView t = ui.text(a[1] + "  กขค", 17, ui.ink);
            t.setTypeface(TextDraw.face(a[0], false, false));
            r.addView(t, ui.grow(-2));
            if (a[0].equals(now)) { View k = new View(s.getContext()); k.setBackground(new Icon("check", ui.px(18), ui.accent)); r.addView(k, ui.size(18, 18)); }
            r.setBackground(ui.ripple(null, 10));
            r.setContentDescription("Font " + a[1]);
            r.setOnClickListener(v -> { pop[0].close(); pick.accept(a[0]); });
            c.addView(r);
        }
        pop[0] = ui.pop(c, anchor, 280, 6);
    }
    void textSizes(View anchor, double now, DoubleConsumer pick) {
        LinearLayout c = ui.col();
        Ui.Flow f = ui.flow(6);
        Ui.Pop[] pop = new Ui.Pop[1];
        for (double z : SIZES) { TextView t = ui.chip(Ui.one(z), Math.abs(z - now) < 0.4, () -> { pop[0].close(); pick.accept(z); }); f.put(t, ui.px(54), ui.px(40)); }
        c.addView(f);
        c.addView(ui.slider("Exact size", Math.min(120, now), 6, 120, Ui::one, v -> pick.accept(Math.round(v))));
        pop[0] = ui.pop(c, anchor, 276);
    }

    void text(View anchor) {
        LinearLayout c = ui.col();
        c.addView(ui.head("Kind"));
        Ui.Flow f = ui.flow(8);
        Ui.Pop[] pop = new Ui.Pop[1];
        for (String[] a : KINDS) f.put(ui.chip(a[1], a[0].equals(cfg.text.optString("variant", "text")), () -> { put(cfg.text, "variant", a[0]); pop[0].close(); }), -2, ui.px(38));
        c.addView(f);
        c.addView(ui.head("Favourites"));
        c.addView(favourites(x -> { for (String k : FAV) if (x.has(k)) put(cfg.text, k, x.opt(k)); else if (!k.equals("variant")) cfg.text.remove(k); pop[0].close(); }, () -> cfg.text));
        c.addView(ui.slider("Size", cfg.text.optDouble("fontSize", 20), 8, 96, Ui::one, v -> put(cfg.text, "fontSize", Math.round(v))));
        c.addView(ui.toggle("Underline", null, cfg.text.optBoolean("underline"), v -> put(cfg.text, "underline", v)));
        c.addView(ui.hint("Tap the page to type. Tap typed words to change them."));
        pop[0] = show(c, anchor, 344);
    }

    static final String[] FAV = {"font", "fontSize", "color", "bold", "italic", "underline", "variant"};
    /** text looks you keep: tap to use, hold to remove, ＋ keeps the one in use */
    View favourites(Consumer<JSONObject> use, java.util.function.Supplier<JSONObject> now) {
        android.content.SharedPreferences pr = s.getContext().getSharedPreferences("orbit", 0);
        JSONArray a;
        try { a = new JSONArray(pr.getString("text-favs", "[]")); } catch (Exception e) { a = new JSONArray(); }
        final JSONArray list = a;
        LinearLayout r = ui.row();
        Runnable[] fill = new Runnable[1];
        fill[0] = () -> {
            r.removeAllViews();
            for (int i = 0; i < list.length(); i++) {
                JSONObject o = list.optJSONObject(i);
                TextView t = ui.chip("Aa ก", false, null);
                t.setTypeface(TextDraw.face(o.optString("font", "sans"), o.optBoolean("bold"), o.optBoolean("italic")));
                t.setTextColor(NotebookView.parseColor(cfg.dark ? Shapes.invert(o.optString("color", "#1d1d1f")) : o.optString("color", "#1d1d1f"), 1));
                t.setTextSize((float) Math.max(12, Math.min(22, o.optDouble("fontSize", 20) * 0.8)));
                if (o.optBoolean("underline")) t.setPaintFlags(t.getPaintFlags() | Paint.UNDERLINE_TEXT_FLAG);
                t.setContentDescription("Favourite text look " + (i + 1));
                final int k = i;
                t.setOnClickListener(v -> use.accept(o));
                t.setOnLongClickListener(v -> { list.remove(k); pr.edit().putString("text-favs", list.toString()).apply(); fill[0].run(); return true; });
                r.addView(t, ui.m(ui.size(-2, 40), 0, 0, 6, 0));
            }
            FrameLayout add = ui.icon("plus", "Keep this look", 18, ui.ink, () -> {
                JSONObject o = new JSONObject(), n = now.get();
                for (String k : FAV) if (n.has(k)) put(o, k, n.opt(k));
                list.put(o);
                pr.edit().putString("text-favs", list.toString()).apply();
                fill[0].run();
            });
            r.addView(add, ui.size(42, 40));
        };
        fill[0].run();
        HorizontalScrollView h = new HorizontalScrollView(s.getContext());
        h.setHorizontalScrollBarEnabled(false);
        h.addView(r);
        return h;
    }

    // MARK: tape

    void tape(View anchor) {
        if (cfg.studyTape()) {
            LinearLayout c = ui.col();
            c.addView(ui.head("Study tape"));
            c.addView(ui.hint("Drag over an answer to cover it. Tap a tape to peek, tap again to cover."));
            LinearLayout r = ui.row();
            Ui.Pop[] pop = new Ui.Pop[1];
            r.addView(ui.button("Peek at all", false, () -> { pop[0].close(); s.tapes(true); }), ui.m(ui.grow(-2), 0, 8, 6, 0));
            r.addView(ui.button("Cover all", false, () -> { pop[0].close(); s.tapes(false); }), ui.m(ui.grow(-2), 6, 8, 0, 0));
            c.addView(r);
            c.addView(ui.button("Washi tape instead", false, () -> { put(cfg.shape, "tapeKind", "washi"); pop[0].close(); }), ui.m(Ui.full(), 0, 8, 0, 0));
            pop[0] = show(c, anchor, 330);
            return;
        }
        washi(anchor, s.pages.washiStyle(), s.pages::setWashiStyle);
    }

    /** washi tape: pattern, colours, edges, ends, width, opacity, stickers, and a second part along the bottom */
    void washi(View anchor, Washi st, Consumer<Washi> save) {
        LinearLayout c = ui.col();
        View preview = ui.drawn(cv -> {
            float w = Ui.vw, h = Ui.vh, th = (float) Math.min(h, st.width * ui.dp), k = th / (float) st.width;
            cv.save();
            cv.translate(0, (h - th) / 2);
            cv.scale(k, k);
            int a = cv.saveLayerAlpha(null, (int) (255 * st.opacity));
            st.draw(cv, w / k, (float) st.width, "preview");
            cv.restoreToCount(a);
            cv.restore();
        });
        c.addView(preview, ui.size(-1, 56));
        int[] part = {0};
        LinearLayout look = ui.col();
        Runnable[] again = new Runnable[1];
        Runnable changed = () -> { save.accept(st); preview.invalidate(); };
        again[0] = () -> {
            look.removeAllViews();
            Washi.Part p = part[0] == 1 && st.bottom != null ? st.bottom : st.top;
            look.addView(ui.head("Pattern"));
            Ui.Flow f = ui.flow(6);
            for (String[] a : Washi.PATTERNS) {
                View t = ui.drawn(cv -> { Washi.Part q = new Washi.Part(); q.pattern = a[0]; q.base = p.base; q.ink = p.ink; float k = Ui.vw / 44f; cv.save(); cv.scale(k, k); Washi.drawPattern(cv, q, new android.graphics.RectF(0, 0, 44, 30)); cv.restore(); });
                android.graphics.drawable.GradientDrawable g = ui.round(android.graphics.Color.WHITE, 7, true);
                t.setBackground(g);
                t.setClipToOutline(true);
                FrameLayout box = new FrameLayout(s.getContext());
                if (a[0].equals(p.pattern)) { android.graphics.drawable.GradientDrawable e = ui.round(0, 9, false); e.setStroke(ui.px(2.4), ui.accent); box.setBackground(e); }
                box.addView(t, new FrameLayout.LayoutParams(ui.px(48), ui.px(32), Gravity.CENTER));
                box.setContentDescription("Pattern " + a[1]);
                box.setOnClickListener(v -> { p.pattern = a[0]; changed.run(); again[0].run(); });
                f.put(box, ui.px(56), ui.px(40));
            }
            look.addView(f);
            for (int i = 0; i < 2; i++) {
                boolean base = i == 0;
                look.addView(ui.head(base ? "Tape colour" : "Pattern colour"));
                LinearLayout r = ui.row();
                for (String x : Washi.COLOURS) r.addView(ui.dot(x, 25, x.equalsIgnoreCase(base ? p.base : p.ink), (base ? "Tape colour " : "Pattern colour ") + x, () -> { if (base) p.base = x; else p.ink = x; changed.run(); again[0].run(); }), ui.size(36, 38));
                HorizontalScrollView h = new HorizontalScrollView(s.getContext());
                h.setHorizontalScrollBarEnabled(false);
                h.addView(r);
                look.addView(h);
            }
        };
        c.addView(ui.segments(new String[] {"One part", "Two parts"}, st.bottom == null ? 0 : 1, k -> {
            if (k == 1 && st.bottom == null) { st.bottom = new Washi.Part(); st.bottom.pattern = "lined"; st.bottom.base = st.top.ink; st.bottom.ink = st.top.base; part[0] = 1; }
            if (k == 0) { st.bottom = null; part[0] = 0; }
            changed.run(); again[0].run();
        }), ui.m(Ui.full(), 0, 6, 0, 0));
        if (st.bottom != null) c.addView(ui.segments(new String[] {"Top part", "Bottom part"}, 0, k -> { part[0] = k; again[0].run(); }), ui.m(Ui.full(), 0, 8, 0, 0));
        again[0].run();
        c.addView(look);
        c.addView(ui.slider("Width", st.width, 8, 80, Ui::one, v -> { st.width = Math.round(v); changed.run(); }));
        c.addView(ui.slider("Opacity", st.opacity, 0.3, 1, Ui::percent, v -> { st.opacity = Math.round(v * 100) / 100.0; changed.run(); }));
        for (int i = 0; i < 2; i++) {
            boolean top = i == 0;
            c.addView(ui.head(top ? "Top edge" : "Bottom edge"));
            String[] n = new String[Washi.EDGES.length];
            int at = 0;
            for (int k = 0; k < n.length; k++) { n[k] = Washi.EDGES[k][1].replace("Small scallop", "Small"); if (Washi.EDGES[k][0].equals(top ? st.edgeTop : st.edgeBottom)) at = k; }
            c.addView(ui.segments(n, at, k -> { if (top) st.edgeTop = Washi.EDGES[k][0]; else st.edgeBottom = Washi.EDGES[k][0]; changed.run(); }));
        }
        c.addView(ui.head("Ends"));
        int ni = 1;
        for (int i = 0; i < Washi.ENDS.length; i++) if (Washi.ENDS[i][0].equals(st.ends)) ni = i;
        c.addView(ui.segments(new String[] {"Straight", "Zigzag", "Torn"}, ni, k -> { st.ends = Washi.ENDS[k][0]; changed.run(); }));
        c.addView(ui.head("Little stickers"));
        String[] sk = {"none", "few", "many"};
        c.addView(ui.segments(new String[] {"None", "A few", "Many"}, Math.max(0, java.util.Arrays.asList(sk).indexOf(st.stickers)), k -> { st.stickers = sk[k]; changed.run(); }));
        show(c, anchor, 380);
    }
}
