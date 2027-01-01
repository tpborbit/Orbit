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
import java.util.Arrays;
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

    static final String[] LASERS = {"#ff2d55", "#ff9f0a", "#30d158", "#0a84ff", "#bf5af2", "#ffffff"};
    static final String[][] KINDS = {{"text", "Text"}, {"heading", "Heading"}, {"checklist", "Checklist"}, {"sticky", "Sticky note"}, {"callout", "Callout"}};
    static final double[] SIZES = {10, 12, 14, 16, 18, 20, 24, 28, 32, 40, 48, 64, 80};
    static String kindName(String k) { for (String[] a : KINDS) if (a[0].equals(k)) return a[1]; return "Text"; }
    static String fontName(String k) { if (k.startsWith("ps:")) return Fonts.label(k); for (String[] a : TextDraw.FONTS) if (a[0].equals(k)) return a[1]; return "System"; }
    static final String[][] ONLY = {{"all", "All"}, {"pen", "Pen"}, {"pencil", "Pencil"}, {"highlighter", "Highlighter"}, {"shapes", "Shapes"}, {"text", "Text"}, {"pictures", "Pictures"}};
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
            favourites(c, tool, pop);
            c.addView(ui.head("Pen type"));
            LinearLayout r = ui.row();
            // the iPad's three; "Pen" is offered only to someone who is already writing with it
            String[][] types = {{"fountain", "Fountain pen"}, {"pen", "Pen"}, {"ballpoint", "Ballpoint pen"}, {"brush", "Brush pen"}};
            for (String[] type : types) {
                String k = type[0];
                if (k.equals("pen") && !tool.equals("pen")) continue;
                LinearLayout b = ui.col();
                b.setGravity(Gravity.CENTER);
                View look = ui.drawn(cv -> {
                    double[] p = new double[60 * 3];
                    for (int j = 0; j < 60; j++) { double f = j / 59.0; p[j * 3] = 6 + f * (Ui.vw / ui.dp - 12); p[j * 3 + 1] = 13 + Math.sin(f * 7) * 6; p[j * 3 + 2] = 0.25 + 0.6 * Math.sin(f * Math.PI); }
                    Paint q = new Paint(Paint.ANTI_ALIAS_FLAG);
                    q.setColor(ui.ink);
                    cv.scale(ui.dp, ui.dp);
                    cv.drawPath(EdObj.toPath(com.ponpaul.orbit.nativeplugin.ink.Ink.outline(p, k, k.equals("brush") ? 6 : 2.6, true, true)), q);
                });
                b.addView(look, ui.size(66, 26));
                TextView nm = ui.text(type[1], 12, ui.ink);
                nm.setGravity(Gravity.CENTER);
                b.addView(nm);
                b.setPadding(0, ui.px(6), 0, ui.px(6));
                b.setBackground(ui.ripple(k.equals(tool) && !WriteText.on(s.getContext()) ? ui.round(ui.wash(ui.dark ? 0.42 : 0.2), 12, false) : null, 12));
                b.setContentDescription(type[1]);
                b.setOnClickListener(v -> { WriteText.set(s.getContext(), false); cfg.penType = k; s.setTool(k); pop[0].close(); });
                r.addView(b, ui.grow(-2));
            }
            c.addView(r);
            writeToText(c, pop);
        }
        EdConfig.InkOpt o = cfg.ink.get(t[0]);
        double max = tool.equals("highlighter") ? 40 : tool.equals("brush") ? 24 : 14;
        View sample = ui.drawn(cv -> { Paint q = new Paint(Paint.ANTI_ALIAS_FLAG); q.setColor(NotebookView.parseColor(o.color, tool.equals("highlighter") ? 0.45 : 1)); q.setStrokeCap(Paint.Cap.ROUND); q.setStrokeWidth((float) (o.size * ui.dp)); float y = Ui.vh / 2f, m = (float) (o.size * ui.dp / 2) + 4; cv.drawLine(m, y, Ui.vw - m, y, q); });
        c.addView(ui.slider("Thickness", o.size, tool.equals("highlighter") ? 4 : 0.4, max, Ui::one, v -> { double n = Math.round(v * 10) / 10.0; for (int i = 0; i < 3; i++) if (Math.abs(o.sizes[i] - o.size) < 0.01) { o.sizes[i] = n; break; } o.size = n; sample.invalidate(); }));
        c.addView(sample, ui.size(-1, tool.equals("highlighter") ? 44 : 26));
        if (tool.equals("highlighter")) c.addView(ui.toggle("Straight lines", "Nearly straight highlights become straight", cfg.highlighterStraight, v -> { cfg.highlighterStraight = v; put(cfg.options, "highlighterStraight", v); }));
        c.addView(ui.slider("Stabilization", cfg.options.optDouble("stabilization", 0), 0, 1, Ui::percent, v -> put(cfg.options, "stabilization", Math.round(v * 100) / 100.0)));
        c.addView(ui.toggle("Hold to make a shape", "Keep the pen still at the end of a line, box or circle", s.pages.pref("hold-shape", true), v -> s.pages.setPref("hold-shape", v)));
        c.addView(ui.toggle("Scratch to erase", "Scribble over ink to erase it", Scratch.on(s.getContext()), v -> Scratch.set(s.getContext(), v)));
        pop[0] = show(c, anchor, 344);
        Walk.arrived(s, "pens");
    }

    /** Write to text: what you write with it becomes typed text, in place */
    private void writeToText(LinearLayout c, Ui.Pop[] pop) {
        android.content.Context x = s.getContext();
        View b = ui.menuRow(new Ui.Item("text-cursor-input", "Write to text", () -> { WriteText.set(x, true); cfg.penType = "ballpoint"; s.setTool("ballpoint"); pop[0].close(); }).sub("Turns into typed text as you write").on(WriteText.on(x)), null);
        c.addView(b);
        String f = WriteText.font(x);
        TextView font = ui.chip((f == null ? "Font: as Text tool" : "Font: " + fontName(f)) + " ▾", false, null);
        font.setContentDescription("Font for Write to text");
        java.util.function.Consumer<String> pick = k -> {
            WriteText.font(x, k);
            font.setText((k == null ? "Font: as Text tool" : "Font: " + fontName(k)) + " ▾");
        };
        font.setOnClickListener(v -> {
            List<Ui.Item> l = new ArrayList<>();
            l.add(new Ui.Item(null, "As the Text tool", () -> pick.accept(null)).on(WriteText.font(x) == null));
            for (String[] a : TextDraw.FONTS) l.add(new Ui.Item(null, a[1], () -> pick.accept(a[0])).on(a[0].equals(WriteText.font(x))));
            l.add(new Ui.Item("search", "More fonts…", () -> { pop[0].close(); Fonts.more(s, WriteText.font(x), pick::accept); }));
            ui.menu(font, "Font for Write to text", l, 240);
        });
        c.addView(font, ui.m(ui.size(-2, 40), 34, 0, 0, 6));
        // (the reader on the device takes one language at a time)
        c.addView(ui.hint("Writing is read in:"));
        c.addView(ui.segments(new String[] {HandRead.LANGS[0][1], HandRead.LANGS[1][1]}, HandRead.LANGS[0][0].equals(s.prefs.getString("read-lang", "en-US")) ? 0 : 1, i -> s.prefs.edit().putString("read-lang", HandRead.LANGS[i][0]).apply()));
        c.addView(ui.toggle("Write into text boxes", "Select a text box, then write on it", WriteText.intoBoxes(x), v -> WriteText.intoBoxes(x, v)));
    }

    // MARK: favourite pens (type, colour and size; up to five, kept on this device as the iPad keeps them)

    static final int FAVOURITES = 5;
    JSONArray favs() {
        try { return new JSONArray(s.getContext().getSharedPreferences("orbit", 0).getString("orbit-pen-favs", "[]")); }
        catch (org.json.JSONException e) { return new JSONArray(); }
    }
    private void keepFavs(JSONArray a) { s.getContext().getSharedPreferences("orbit", 0).edit().putString("orbit-pen-favs", a.toString()).apply(); }
    private void favourites(LinearLayout c, String tool, Ui.Pop[] pop) {
        c.addView(ui.head("Favourites"));
        LinearLayout box = ui.col();
        c.addView(box);
        Runnable[] fill = new Runnable[1];
        fill[0] = () -> {
            box.removeAllViews();
            JSONArray favs = favs();
            Ui.Flow f = ui.flow(8);
            for (int i = 0; i < favs.length(); i++) {
                JSONObject v = favs.optJSONObject(i);
                if (v == null) continue;
                final int at = i;
                String type = v.optString("type", "fountain"), colour = v.optString("color", "#1d1d1f");
                double size = v.optDouble("size", 2);
                View d = ui.drawn(cv -> {
                    Paint q = new Paint(Paint.ANTI_ALIAS_FLAG);
                    q.setColor(NotebookView.parseColor(colour, 1));
                    q.setStrokeCap(Paint.Cap.ROUND);
                    q.setStyle(Paint.Style.STROKE);
                    q.setStrokeWidth((float) (Math.max(1.2, Math.min(9, size)) * ui.dp));
                    android.graphics.Path w = new android.graphics.Path();
                    w.moveTo(ui.px(9), Ui.vh * 0.62f);
                    w.cubicTo(Ui.vw * 0.35f, Ui.vh * 0.2f, Ui.vw * 0.65f, Ui.vh * 0.8f, Ui.vw - ui.px(9), Ui.vh * 0.38f);
                    cv.drawPath(w, q);
                });
                d.setBackground(ui.ripple(ui.round(ui.fill, 12, false), 12));
                d.setContentDescription("Favourite pen " + (i + 1));
                d.setOnClickListener(x -> {
                    EdConfig.InkOpt o = cfg.ink.get(type);
                    if (o == null) return;
                    o.color = colour;
                    o.size = size;
                    WriteText.set(s.getContext(), false);
                    cfg.penType = type;
                    s.setTool(type);
                    s.rebuild();
                    pop[0].close();
                });
                d.setOnLongClickListener(x -> {
                    ui.menu(x, null, java.util.Collections.singletonList(new Ui.Item("trash-2", "Remove favourite", () -> {
                        JSONArray now = favs();
                        now.remove(at);
                        keepFavs(now);
                        fill[0].run();
                    }).danger()));
                    return true;
                });
                f.put(d, ui.px(52), ui.px(48));
            }
            if (favs.length() < FAVOURITES) {
                TextView add = ui.button(favs.length() == 0 ? "Save this pen" : "+", false, () -> {
                    EdConfig.InkOpt o = cfg.ink.get(tool);
                    JSONArray now = favs();
                    JSONObject v = new JSONObject();
                    put(v, "type", tool);
                    put(v, "color", o.color);
                    put(v, "size", o.size);
                    now.put(v);
                    keepFavs(now);
                    ui.toast("Saved as a favourite");
                    fill[0].run();
                });
                add.setContentDescription("Save this pen as a favourite");
                f.put(add, -2, ui.px(48));
            }
            box.addView(f);
            box.addView(ui.hint(favs.length() == 0 ? "Keeps the pen type, colour and size — one tap to get it back" : "Tap one to use it · hold to remove"));
        };
        fill[0].run();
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
        Ui.Pop[] pop = new Ui.Pop[1];
        c.addView(ui.head("Mode"));
        c.addView(ui.segments(new String[] {"Whole stroke", "Partial"}, "partial".equals(cfg.eraserMode) ? 1 : 0, k -> cfg.eraserMode = k == 1 ? "partial" : "stroke"));
        c.addView(ui.hint("Whole stroke removes a line you touch · Partial rubs out only where you go"));
        c.addView(ui.slider("Size", cfg.eraserSize, 4, 120, Ui::one, v -> { cfg.eraserSize = Math.round(v); s.pages.setEraserSize(cfg.eraserSize); }));
        c.addView(ui.head("Erase only"));
        LinearLayout chips = ui.col();
        Runnable[] fill = new Runnable[1];
        fill[0] = () -> {
            chips.removeAllViews();
            Ui.Flow f = ui.flow(8);
            for (String[] a : ONLY) f.put(ui.chip(a[1], a[0].equals(cfg.eraserOnly), () -> { cfg.eraserOnly = a[0]; fill[0].run(); }), -2, ui.px(38));
            chips.addView(f);
        };
        fill[0].run();
        c.addView(chips);
        c.addView(ui.head("After erasing"));
        c.addView(ui.segments(new String[] {"Stay on eraser", "Back to pen"}, s.pages.pref("eraser-back", false) ? 1 : 0, k -> s.pages.setPref("eraser-back", k == 1)));
        c.addView(ui.head("This page"));
        c.addView(ui.button("Clear this page…", false, () -> { pop[0].close(); askClear(); }));
        pop[0] = show(c, anchor, 340);
    }
    /** what to clear, with how many there are of each */
    void askClear() {
        EdConfig.Page page = s.page();
        int all = 0, ink = 0;
        for (EdObj o : s.model.on(page.owner)) if (!s.model.fixed(o)) { all++; if (o.isStroke()) ink++; }
        if (all == 0) { ui.toast("Nothing to clear on this page"); return; }
        LinearLayout c = ui.col();
        c.setPadding(ui.px(20), 0, ui.px(20), ui.px(18));
        c.addView(ui.text("You can bring it back with Undo.", 15, ui.soft));
        Ui.Pop[] pop = new Ui.Pop[1];
        if (ink > 0 && ink < all) {
            TextView w = ui.button("Clear writing only (" + ink + ")", false, () -> { pop[0].close(); s.clearPage(true); });
            w.setTextColor(ui.red);
            c.addView(w, ui.m(Ui.full(), 0, 14, 0, 0));
        }
        TextView e = ui.button(ink == all ? "Clear writing (" + ink + ")" : "Clear everything (" + all + ")", false, () -> { pop[0].close(); s.clearPage(false); });
        e.setTextColor(ui.red);
        c.addView(e, ui.m(Ui.full(), 0, ink > 0 && ink < all ? 8 : 14, 0, 0));
        c.addView(ui.button("Cancel", false, () -> pop[0].close()), ui.m(Ui.full(), 0, 8, 0, 0));
        pop[0] = ui.sheet("Clear page " + (s.pages.currentPage() + 1) + "?", c, 380, 0);
    }
    void eraserSize(View anchor, int slot) {
        double[] z = s.pages.eraserSizes();
        LinearLayout c = ui.col();
        c.addView(ui.slider("Eraser · size " + (slot + 1), z[slot], 4, 120, Ui::one, v -> { cfg.eraserSize = Math.round(v); s.pages.setEraserSize(cfg.eraserSize); s.rebuild(); }));
        show(c, anchor, 290);
    }
    void eraseOnly(View anchor) {
        List<Ui.Item> l = new ArrayList<>();
        for (String[] a : ONLY) l.add(new Ui.Item(null, a[1], () -> { cfg.eraserOnly = a[0]; s.rebuild(); }).on(a[0].equals(cfg.eraserOnly)));
        ui.menu(anchor, "Erase only", l, 220);
    }

    // MARK: select

    void setBox(boolean on) { s.pages.setPref("select-box", on); s.rebuild(); }
    void select(View anchor) {
        List<Ui.Item> l = new ArrayList<>();
        boolean box = s.pages.boxSelect();
        l.add(new Ui.Item("lasso", "Free loop", () -> setBox(false)).on(!box));
        l.add(new Ui.Item("square-dashed-mouse-pointer", "Box", () -> setBox(true)).on(box));
        l.add(Ui.LINE);
        l.add(new Ui.Item("text-select", "Select all on this page", s::selectAll));
        if (s.clip.has()) l.add(new Ui.Item("clipboard-paste", "Paste", () -> s.clip.paste(null, 0, 0)));
        boolean g = s.pages.pref("guides", true);
        l.add(new Ui.Item("between-horizontal-start", "Line up while moving", () -> s.pages.setPref("guides", !g)).on(g));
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
                Shapes.draw(c, Shapes.tool(k, "", 0, 0, Shapes.open(kind) ? size * 0.8 : 0, size, Shapes.open(kind) ? 0 : size * 0.8), false);
            } catch (Exception ignored) {}
            c.restore();
        });
    }

    /** the shape pill's choices */
    void shapeKinds(View anchor) {
        List<Ui.Item> l = new ArrayList<>();
        for (String[] a : Shapes.KINDS) l.add(new Ui.Item(null, a[1], () -> { put(cfg.shape, "kind", a[0]); s.rebuild(); }).on(a[0].equals(Shapes.kind(cfg))));
        ui.menu(anchor, "Shape", l, 240);
    }

    /** shape, line, fill, corners or arrow heads, and what happens after drawing */
    void shape(View anchor) {
        LinearLayout c = ui.col();
        Runnable[] fill = new Runnable[1];
        fill[0] = () -> {
            c.removeAllViews();
            Runnable again = () -> { s.rebuild(); fill[0].run(); };
            String now = Shapes.kind(cfg);
            c.addView(ui.head("Shape"));
            Ui.Flow f = ui.flow(6);
            for (String[] a : Shapes.KINDS) {
                View t = shapeTile(a[0], 26);
                t.setBackground(ui.ripple(ui.round(a[0].equals(now) ? ui.wash(ui.dark ? 0.42 : 0.24) : ui.fill, 12, false), 12));
                t.setContentDescription(a[1]);
                t.setOnClickListener(v -> { put(cfg.shape, "kind", a[0]); again.run(); });
                f.put(t, ui.px(70), ui.px(48));
            }
            c.addView(f);
            c.addView(ui.head("Line"));
            String stroke = cfg.shape.optString("stroke", "#1d1d1f");
            Ui.Flow lc = ui.flow(4);
            for (String x : new ColorPanel(s, "ink").palette()) lc.put(ui.dot(x, 26, x.equalsIgnoreCase(stroke), "Line colour " + x, () -> { stroke(x); again.run(); }), ui.px(38), ui.px(38));
            FrameLayout any = ui.icon("palette", "Any line colour", 20, ui.ink, null);
            any.setOnClickListener(v -> new ColorPanel(s, "ink").open(any, stroke, -1, x -> { stroke(x); again.run(); }));
            lc.put(any, ui.px(38), ui.px(38));
            c.addView(lc);
            c.addView(ui.slider("Width", cfg.shape.optDouble("strokeWidth", 2), 0.5, 16, Ui::one, v -> { put(cfg.shape, "strokeWidth", Math.round(v * 2) / 2.0); s.rebuild(); }));
            String[] styles = {"solid", "dashed", "dotted"};
            c.addView(ui.segments(new String[] {"Solid", "Dashed", "Dotted"}, Math.max(0, Arrays.asList(styles).indexOf(cfg.shape.optString("lineStyle", "solid"))), k -> put(cfg.shape, "lineStyle", styles[k])), ui.m(Ui.full(), 0, 8, 0, 0));
            if (!Shapes.open(now)) { c.addView(ui.head("Fill")); c.addView(fills()); }
            if (now.equals("rect")) {
                c.addView(ui.head("Corners"));
                double[] r = {0, 6, 12, 20, 999};
                c.addView(ui.segments(new String[] {"Square", "6", "12", "20", "Round"}, nearest(r, cfg.shape.optDouble("radius", 6)), k -> put(cfg.shape, "radius", (int) r[k])));
            }
            if (now.equals("arrow")) {
                String[] h = {"end", "both", "none"};
                c.addView(ui.head("Arrow heads"));
                c.addView(ui.segments(new String[] {"End", "Both", "None"}, Math.max(0, Arrays.asList(h).indexOf(cfg.shape.optString("heads", "end"))), k -> put(cfg.shape, "heads", h[k])));
            }
            c.addView(ui.head("Drawing"));
            if (now.equals("line") || now.equals("arrow")) c.addView(ui.toggle("Snap ends to items", null, cfg.shape.optBoolean("snap", true), v -> put(cfg.shape, "snap", v)));
            c.addView(ui.segments(new String[] {"Stay on Shapes", "Back to pen"}, "pen".equals(cfg.shape.optString("after")) ? 1 : 0, k -> put(cfg.shape, "after", k == 1 ? "pen" : "stay")));
            c.addView(ui.hint("Drag to draw · a tap makes one at the standard size"));
        };
        fill[0].run();
        show(c, anchor, 344);
    }
    /** the line's colour; a fill of the same colour follows it */
    void stroke(String colour) {
        String was = cfg.shape.optString("stroke"), f = cfg.shape.optString("fill");
        put(cfg.shape, "stroke", colour);
        if (!f.isEmpty() && !was.isEmpty() && f.toLowerCase(java.util.Locale.ROOT).startsWith(was.toLowerCase(java.util.Locale.ROOT))) put(cfg.shape, "fill", colour + f.substring(Math.min(7, f.length())));
    }
    double[] shapeSizes() {
        org.json.JSONArray a = cfg.shape.optJSONArray("swSizes");
        return a != null && a.length() == 3 ? new double[] {a.optDouble(0, 1), a.optDouble(1, 2), a.optDouble(2, 4)} : new double[] {1, 2, 4};
    }
    void shapeSize(View anchor, int slot) {
        double[] z = shapeSizes();
        LinearLayout c = ui.col();
        c.addView(ui.slider("Line · size " + (slot + 1), z[slot], 0.5, 16, Ui::one, v -> {
            z[slot] = Math.round(v * 2) / 2.0;
            try { cfg.shape.put("swSizes", new org.json.JSONArray().put(z[0]).put(z[1]).put(z[2])); } catch (Exception ignored) {}
            put(cfg.shape, "strokeWidth", z[slot]);
            s.rebuild();
        }));
        show(c, anchor, 290);
    }
    private LinearLayout fills() {
        String f0 = cfg.shape.optString("fill", ""), st = cfg.shape.optString("stroke", "#1d1d1f");
        return ui.segments(new String[] {"None", "Light", "Solid"}, f0.isEmpty() ? 0 : f0.length() > 7 ? 1 : 2, k -> { put(cfg.shape, "fill", k == 0 ? "" : k == 1 ? st + "33" : st); s.rebuild(); });
    }
    void fill(View anchor) {
        LinearLayout c = ui.col();
        c.addView(ui.head("Fill"));
        c.addView(fills());
        show(c, anchor, 300);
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
        Runnable[] fill = new Runnable[1];
        fill[0] = () -> {
            c.removeAllViews();
            String look = s.pages.laserLook();
            c.addView(ui.head("Look"));
            LinearLayout looks = ui.row();
            for (String[] a : LOOKS) {
                LinearLayout t = ui.col();
                t.setGravity(Gravity.CENTER);
                View i = new View(s.getContext());
                i.setBackground(new Icon(a[2], ui.px(22), ui.ink));
                t.addView(i, ui.size(24, 24));
                TextView n = ui.text(a[1], 12, ui.ink);
                n.setGravity(Gravity.CENTER);
                t.addView(n);
                t.setBackground(ui.ripple(ui.round(a[0].equals(look) ? ui.wash(ui.dark ? 0.42 : 0.24) : ui.fill, 12, false), 12));
                t.setContentDescription(a[1]);
                t.setOnClickListener(v -> { s.pages.setLaser(null, a[0]); s.pages.clearLaser(); s.rebuild(); fill[0].run(); });
                looks.addView(t, ui.m(ui.grow(64), 0, 0, 6, 0));
            }
            c.addView(looks);
            if (look.equals("pointer")) {
                String[] k = {"grey", "white", "pen"};
                c.addView(ui.head("Colour"));
                c.addView(ui.segments(new String[] {"Grey", "White", "Pen colour"}, Math.max(0, Arrays.asList(k).indexOf(s.pages.pointerColour())), i -> { s.pages.setPointerColour(k[i]); s.rebuild(); }));
            } else if (look.equals("spotlight")) {
                c.addView(ui.slider("Darkness", s.pages.laserNumber("spotlight-dark", 0.55f) * 100, 20, 90, v -> Math.round(v / 5) * 5 + "%", v -> { s.pages.laserNumber("spotlight-dark", Math.round(v / 5) * 5 / 100.0); s.rebuild(); }));
                c.addView(ui.head("Circle size"));
                double[] r = {0.1, 0.16, 0.24};
                c.addView(ui.segments(new String[] {"Small", "Medium", "Large"}, nearest(r, s.pages.laserNumber("spotlight-size", 0.16f)), i -> s.pages.laserNumber("spotlight-size", r[i])));
            } else {
                c.addView(ui.head("Colour"));
                Ui.Flow f = ui.flow(4);
                List<String> pal = new ArrayList<>(Arrays.asList(LASERS));
                String now = s.pages.laserColour().toLowerCase(java.util.Locale.ROOT);
                if (!pal.contains(now)) pal.set(pal.size() - 1, now);
                for (String x : pal) f.put(ui.dot(x, 28, x.equalsIgnoreCase(now), "Laser colour " + x, () -> { s.pages.setLaser(x, null); s.rebuild(); fill[0].run(); }), ui.px(40), ui.px(40));
                FrameLayout any = ui.icon("palette", "Any colour", 20, ui.ink, null);
                any.setOnClickListener(v -> new ColorPanel(s, "ink").open(any, now, -1, x -> { s.pages.setLaser(x, null); s.rebuild(); fill[0].run(); }));
                f.put(any, ui.px(40), ui.px(40));
                c.addView(f);
                c.addView(ui.head("Size"));
                double[] z = {0.7, 1, 1.6};
                c.addView(ui.segments(new String[] {"Thin", "Medium", "Bold"}, nearest(z, s.pages.laserNumber("laser-size", 1)), i -> s.pages.laserNumber("laser-size", z[i])));
                c.addView(ui.head("Trail"));
                c.addView(ui.segments(new String[] {"Fade", "Stay"}, "stay".equals(s.pages.laserMode()) ? 1 : 0, i -> laserStay(i == 1)));
                c.addView(ui.slider("Lasts", s.pages.laserNumber("laser-trail", 0.7f), 0.3, 3, v -> String.format(java.util.Locale.US, "%.1f s", v), v -> s.pages.laserNumber("laser-trail", Math.round(v * 10) / 10.0)));
                c.addView(ui.hint("How long the line lasts behind the dot when it fades"));
            }
        };
        fill[0].run();
        show(c, anchor, 340);
    }
    static final String[][] LOOKS = {{"dot", "Dot", "circle-dot"}, {"pointer", "Pointer", "mouse-pointer-2"}, {"spotlight", "Spotlight", "spotlight"}};
    private static int nearest(double[] l, double v) { int k = 0; for (int i = 1; i < l.length; i++) if (Math.abs(l[i] - v) < Math.abs(l[k] - v)) k = i; return k; }
    void laserStay(boolean on) {
        try { cfg.options.put("laser", new JSONObject().put("mode", on ? "stay" : "fade")); } catch (Exception ignored) {}
        s.pages.clearLaser();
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
        c.addView(ui.menuRow(new Ui.Item("search", "More fonts…", () -> { pop[0].close(); Fonts.more(s, now, pick); }), null));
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
        LinearLayout all = ui.col(), c = ui.col(), own = ui.col();
        all.addView(c);
        all.addView(own);
        own.setVisibility(View.GONE);
        c.addView(ui.head("Kind"));
        Ui.Flow f = ui.flow(8);
        Ui.Pop[] pop = new Ui.Pop[1];
        for (String[] a : KINDS) f.put(ui.chip(a[1], a[0].equals(cfg.text.optString("variant", "text")), () -> { put(cfg.text, "variant", a[0]); pop[0].close(); }), -2, ui.px(38));
        c.addView(f);
        c.addView(ui.head("Favourites"));
        c.addView(favourites(x -> { for (String k : FAV) if (x.has(k)) put(cfg.text, k, x.opt(k)); else if (!k.equals("variant")) cfg.text.remove(k); pop[0].close(); }, () -> cfg.text));
        c.addView(ui.slider("Size", cfg.text.optDouble("fontSize", 20), 8, 96, Ui::one, v -> put(cfg.text, "fontSize", Math.round(v))));
        c.addView(ui.toggle("Underline", null, cfg.text.optBoolean("underline"), v -> put(cfg.text, "underline", v)));
        // My handwriting: its name opens its settings, the switch turns it on
        Runnable[] mine = new Runnable[1];
        mine[0] = () -> {
            own.removeAllViews();
            own.addView(s.hand.settings(() -> { own.setVisibility(View.GONE); c.setVisibility(View.VISIBLE); }, () -> pop[0].close(), () -> mine[0].run()));
            own.setVisibility(View.VISIBLE);
            c.setVisibility(View.GONE);
        };
        c.addView(s.hand.row(() -> pop[0].close(), mine[0]), ui.m(Ui.full(), 0, 8, 0, 0));
        c.addView(ui.button("Convert text", false, () -> { pop[0].close(); ConvertText.sheet(s, "", null, s.page()); }), ui.m(Ui.full(), 0, 8, 0, 0));
        c.addView(ui.hint("Tap the page to type. Tap typed words to change them."));
        pop[0] = show(all, anchor, 344);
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
                String name = o.optString("name");
                if (!name.isEmpty()) t.setText(name);
                t.setOnClickListener(v -> use.accept(o));
                t.setOnLongClickListener(v -> {
                    List<Ui.Item> m = new ArrayList<>();
                    m.add(new Ui.Item("pen-line", "Rename", () -> ui.ask("Rename style", null, "Name", o.optString("name"), "OK", n -> { put(o, "name", n.trim()); pr.edit().putString("text-favs", list.toString()).apply(); fill[0].run(); })));
                    m.add(new Ui.Item("trash-2", "Remove", () -> { list.remove(k); pr.edit().putString("text-favs", list.toString()).apply(); fill[0].run(); }).danger());
                    ui.menu(t, null, m, 200);
                    return true;
                });
                r.addView(t, ui.m(ui.size(-2, 40), 0, 0, 6, 0));
            }
            TextView add = ui.chip("Save style", false, null);
            add.setContentDescription("Save this text style");
            add.setOnClickListener(v -> {
                if (list.length() >= 8) { ui.toast("Up to 8 saved styles · hold one to remove it"); return; }
                JSONObject o = new JSONObject(), n = now.get();
                for (String k : FAV) if (n.has(k)) put(o, k, n.opt(k));
                list.put(o);
                pr.edit().putString("text-favs", list.toString()).apply();
                ui.toast("Style saved");
                fill[0].run();
            });
            // first, so it's always in reach
            r.addView(add, 0, ui.m(ui.size(-2, 40), 0, 0, 6, 0));
        };
        fill[0].run();
        HorizontalScrollView h = new HorizontalScrollView(s.getContext());
        h.setHorizontalScrollBarEnabled(false);
        h.addView(r);
        return h;
    }

    void tape(View anchor) {
        washi(anchor, s.pages.washiStyle(), w -> { s.pages.setWashiStyle(w); s.rebuild(); });
        Walk.arrived(s, "tape");
    }
    void washi(View anchor, Washi st, Consumer<Washi> save) { new Tape(s).panel(anchor, st, save); }
}
