package com.ponpaul.orbit.nativeplugin.editor;

import android.annotation.SuppressLint;
import android.view.MotionEvent;
import android.view.View;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;

/** where the tool bar sits, which tools it shows and in what order, and how pen and fingers behave */
final class BarSettings {
    private final EditorScreen s;
    private final Ui ui;
    private final ToolBar bar;
    BarSettings(EditorScreen s, ToolBar bar) { this.s = s; ui = s.ui; this.bar = bar; }

    void open(View anchor) {
        LinearLayout c = ui.col();
        c.setPadding(ui.px(20), 0, ui.px(20), ui.px(20));
        Ui.Pop[] pop = new Ui.Pop[1];
        c.addView(ui.head("Place"));
        String[] k = {"top", "bottom", "left", "right"};
        c.addView(ui.segments(new String[] {"Top", "Bottom", "Left", "Right"}, bar.mini ? -1 : Arrays.asList(k).indexOf(bar.side), i -> bar.move(k[i])));
        c.addView(ui.hint("Or drag the bar by its dots to any side."));
        c.addView(ui.toggle("Shrink to a floating button", null, bar.mini, v -> bar.shrink(v)));
        c.addView(ui.head("Pen and fingers"));
        String[] m = {"pencil-write-finger-nav", "finger-draw", "pencil-only"}, n = {"Pen writes, fingers move", "Fingers write too", "Pen only"};
        int at = Math.max(0, Arrays.asList(m).indexOf(s.cfg.inputMode));
        LinearLayout modes = ui.col();
        Runnable[] fill = new Runnable[1];
        int[] sel = {at};
        fill[0] = () -> {
            modes.removeAllViews();
            for (int i = 0; i < 3; i++) { final int q = i; modes.addView(ui.menuRow(new Ui.Item(new String[] {"pen-line", "pointer", "pen-tool"}[i], n[i], () -> { sel[0] = q; s.cfg.inputMode = m[q]; s.cfg.inputModeChanged = true; s.cmd("input-mode", "mode", m[q]); fill[0].run(); }).on(sel[0] == i).sub(i == 0 ? "Without a pen, one finger writes and two move the page" : i == 2 ? "Fingers never write; one finger scrolls" : "Two fingers move the page"), null)); }
        };
        fill[0].run();
        c.addView(modes);
        c.addView(ui.head("Tools (drag to reorder)"));
        LinearLayout list = ui.col();
        Runnable[] tools = new Runnable[1];
        tools[0] = () -> {
            list.removeAllViews();
            List<String> now = bar.items();
            Reorder r = new Reorder(ui, (from, to) -> { List<String> l = bar.items(); l.add(to, l.remove(from)); bar.save(l); s.rebuild(); tools[0].run(); });
            for (String t : now) r.row(row(t, true, () -> { List<String> l = bar.items(); if (l.size() > 1) l.remove(t); bar.save(l); s.rebuild(); tools[0].run(); }));
            list.addView(r.view);
            List<String> off = new ArrayList<>();
            for (String[] a : ToolBar.ALL) if (!now.contains(a[0])) off.add(a[0]);
            if (!off.isEmpty()) list.addView(ui.head("Not shown"));
            for (String t : off) list.addView(row(t, false, () -> { List<String> l = bar.items(); l.add(t); bar.save(l); s.rebuild(); tools[0].run(); }));
        };
        tools[0].run();
        c.addView(list);
        c.addView(ui.button("Back to Orbit's order", false, () -> { List<String> l = new ArrayList<>(); for (String[] a : ToolBar.ALL) l.add(a[0]); bar.save(l); s.rebuild(); tools[0].run(); }), ui.m(Ui.full(), 0, 14, 0, 0));
        pop[0] = ui.sheet("Tool bar", ui.scroll(c), 420, 700);
        pop[0].onClose = s::rebuild;
    }

    private LinearLayout row(String t, boolean on, Runnable tap) {
        String[] a = ToolBar.info(t);
        LinearLayout r = ui.row();
        r.setMinimumHeight(ui.px(46));
        View i = new View(s.getContext());
        i.setBackground(new Icon(a[2], ui.px(20), ui.ink));
        r.addView(i, ui.m(ui.size(20, 20), 4, 0, 14, 0));
        r.addView(ui.text(a[1], 15.5, ui.ink), ui.grow(-2));
        FrameLayout b = ui.icon(on ? "circle-minus" : "circle-plus", (on ? "Hide " : "Show ") + a[1], 20, on ? ui.red : ui.accent, tap);
        r.addView(b, ui.size(44, 44));
        return r;
    }

    /** rows you drag by their handle */
    static final class Reorder {
        interface Moved { void on(int from, int to); }
        final LinearLayout view;
        private final Ui ui;
        private final Moved moved;
        Reorder(Ui ui, Moved m) { this.ui = ui; moved = m; view = ui.col(); view.setClipChildren(false); }
        void row(LinearLayout r) {
            FrameLayout h = ui.icon("grip-vertical", "Drag to reorder", 19, ui.soft, null);
            r.addView(h, ui.size(40, 44));
            r.setBackground(ui.round(0, 10, false));
            h.setOnTouchListener(new View.OnTouchListener() {
                float y0;
                int from, to;
                @SuppressLint("ClickableViewAccessibility")
                @Override public boolean onTouch(View v, MotionEvent e) {
                    int n = view.getChildCount(), rh = Math.max(1, r.getHeight());
                    switch (e.getActionMasked()) {
                        case MotionEvent.ACTION_DOWN: v.getParent().requestDisallowInterceptTouchEvent(true); y0 = e.getRawY(); from = to = view.indexOfChild(r); r.setElevation(ui.px(6)); r.setBackground(ui.round(ui.fill, 10, false)); return true;
                        case MotionEvent.ACTION_MOVE: {
                            float dy = e.getRawY() - y0;
                            r.setTranslationY(dy);
                            int t = Math.max(0, Math.min(n - 1, from + Math.round(dy / rh)));
                            if (t != to) {
                                to = t;
                                v.performHapticFeedback(android.view.HapticFeedbackConstants.CLOCK_TICK);
                                for (int i = 0; i < n; i++) if (i != from) view.getChildAt(i).animate().translationY(i > from && i <= to ? -rh : i < from && i >= to ? rh : 0).setDuration(130).start();
                            }
                            return true;
                        }
                        default:
                            r.setTranslationY(0); r.setElevation(0); r.setBackground(ui.round(0, 10, false));
                            for (int i = 0; i < n; i++) { view.getChildAt(i).animate().cancel(); view.getChildAt(i).setTranslationY(0); }
                            if (to != from) moved.on(from, to);
                            return true;
                    }
                }
            });
            view.addView(r);
        }
    }
}
