package com.ponpaul.orbit.nativeplugin.editor;

import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.view.Gravity;
import android.view.View;
import android.widget.LinearLayout;
import android.widget.TextView;
import java.util.function.Consumer;

/** new pages: which paper, what size, where, how many (or from a file, a scan, the page clipboard) */
final class AddPages {
    private final EditorScreen s;
    private final Ui ui;
    AddPages(EditorScreen s) { this.s = s; ui = s.ui; }
    static final String[][] PAPERS = {{"same", "Same as this"}, {"blank", "Blank"}, {"lined", "Lined"}, {"grid", "Grid"}, {"dotted", "Dotted"}, {"cornell", "Cornell"}};
    static final String[][] SIZES = {{"same", "Same"}, {"a4", "A4"}, {"a5", "A5"}, {"b5", "B5"}, {"letter", "Letter"}, {"tablet", "Tablet 4:3"}, {"slide", "Slide 16:9"}, {"square", "Square"}};

    static View papers(EditorScreen s, String now, boolean same, Consumer<String> pick) {
        Ui ui = s.ui;
        Ui.Flow f = ui.flow(10);
        for (String[] a : PAPERS) {
            if (a[0].equals("same") && !same) continue;
            LinearLayout c = ui.col();
            c.setGravity(Gravity.CENTER_HORIZONTAL);
            View t = ui.drawn(cv -> sheet(cv, a[0], ui, a[0].equals(now)));
            c.addView(t, ui.size(58, 78));
            TextView n = ui.text(a[1], 12, ui.ink);
            n.setGravity(Gravity.CENTER);
            n.setPadding(0, ui.px(4), 0, 0);
            c.addView(n);
            c.setContentDescription(a[1] + " paper");
            c.setOnClickListener(v -> pick.accept(a[0]));
            f.put(c, ui.px(82), -2);
        }
        return f;
    }
    private static void sheet(Canvas c, String k, Ui ui, boolean on) {
        Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
        float w = Ui.vw, h = Ui.vh, m = ui.px(2);
        p.setColor(Color.WHITE);
        c.drawRoundRect(m, m, w - m, h - m, ui.px(5), ui.px(5), p);
        p.setColor(Color.argb(80, 30, 60, 120));
        p.setStrokeWidth(Math.max(1, ui.px(0.7)));
        float g = ui.px(9);
        if (k.equals("lined") || k.equals("cornell")) for (float y = ui.px(16); y < h - ui.px(6); y += g) c.drawLine(k.equals("cornell") && y < h * 0.76f ? w * 0.34f : ui.px(7), y, w - ui.px(7), y, p);
        if (k.equals("grid")) { for (float y = g; y < h - m; y += g) c.drawLine(m, y, w - m, y, p); for (float x = g; x < w - m; x += g) c.drawLine(x, m, x, h - m, p); }
        if (k.equals("dotted")) for (float y = g; y < h - m; y += g) for (float x = g; x < w - m; x += g) c.drawCircle(x, y, ui.px(0.9), p);
        if (k.equals("cornell")) { p.setStrokeWidth(ui.px(1.2)); c.drawLine(w * 0.3f, ui.px(12), w * 0.3f, h * 0.78f, p); c.drawLine(ui.px(7), h * 0.78f, w - ui.px(7), h * 0.78f, p); }
        if (k.equals("same")) { Icon i = new Icon("copy", ui.px(20), Color.rgb(90, 110, 140)); i.setBounds((int) (w / 2 - ui.px(10)), (int) (h / 2 - ui.px(10)), (int) (w / 2 + ui.px(10)), (int) (h / 2 + ui.px(10))); i.draw(c); }
        p.setStyle(Paint.Style.STROKE); p.setStrokeWidth(on ? ui.px(2.6) : ui.px(1)); p.setColor(on ? ui.accent : Color.argb(60, 127, 127, 127));
        c.drawRoundRect(m, m, w - m, h - m, ui.px(5), ui.px(5), p);
    }

    void open() {
        LinearLayout c = ui.col();
        c.setPadding(ui.px(20), 0, ui.px(20), ui.px(20));
        String[] paper = {s.prefs.getString("add-paper", "same")}, size = {"same"}, where = {"after"};
        int[] count = {1};
        boolean[] land = {false};
        LinearLayout pp = ui.col(), sz = ui.col();
        Runnable[] again = new Runnable[1];
        again[0] = () -> {
            pp.removeAllViews();
            pp.addView(papers(s, paper[0], true, k -> { paper[0] = k; again[0].run(); }));
            sz.removeAllViews();
            Ui.Flow f = ui.flow(6);
            for (String[] a : SIZES) f.put(ui.chip(a[1], a[0].equals(size[0]), () -> { size[0] = a[0]; again[0].run(); }), -2, ui.px(36));
            sz.addView(f);
            if (!size[0].equals("same") && !size[0].equals("square")) sz.addView(ui.segments(new String[] {"Upright", "Sideways"}, land[0] ? 1 : 0, i -> land[0] = i == 1), ui.m(Ui.full(), 0, 8, 0, 0));
        };
        again[0].run();
        c.addView(ui.head("Paper"));
        c.addView(pp);
        c.addView(ui.head("Size"));
        c.addView(sz);
        c.addView(ui.head("Where"));
        String[] w = {"before", "after", "end"};
        c.addView(ui.segments(new String[] {"Before this", "After this", "At the end"}, 1, i -> where[0] = w[i]));
        LinearLayout n = ui.row();
        n.addView(ui.text("How many", 15.5, ui.ink), ui.grow(-2));
        TextView k = ui.text("1", 17, ui.ink);
        k.setGravity(Gravity.CENTER);
        n.addView(ui.icon("minus", "Fewer", () -> { count[0] = Math.max(1, count[0] - 1); k.setText("" + count[0]); }), ui.size(44, 44));
        n.addView(k, ui.size(40, 44));
        n.addView(ui.icon("plus", "More pages", () -> { count[0] = Math.min(20, count[0] + 1); k.setText("" + count[0]); }), ui.size(44, 44));
        c.addView(n, ui.m(Ui.full(), 0, 12, 0, 0));
        Ui.Pop[] pop = new Ui.Pop[1];
        c.addView(ui.button("Add", true, () -> {
            s.prefs.edit().putString("add-paper", paper[0]).apply();
            pop[0].close();
            s.cmd("page-add", "template", paper[0], "size", size[0], "landscape", land[0], "where", where[0], "count", count[0]);
        }), ui.m(Ui.full(), 0, 12, 0, 0));
        LinearLayout o = ui.row();
        o.addView(ui.button("Scan", false, () -> { pop[0].close(); s.pictures.scan(); }), ui.grow(-2));
        if (s.cfg.pageClip > 0) o.addView(ui.button("Paste " + s.cfg.pageClip, false, () -> { pop[0].close(); s.cmd("pages-paste"); }), ui.m(ui.grow(-2), 10, 0, 0, 0));
        c.addView(o, ui.m(Ui.full(), 0, 10, 0, 0));
        pop[0] = ui.sheet("Add pages", ui.scroll(c), 460, 0);
    }
}
