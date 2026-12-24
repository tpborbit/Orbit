package com.ponpaul.orbit.nativeplugin.editor;

import android.annotation.SuppressLint;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.view.MotionEvent;
import android.view.View;
import android.widget.LinearLayout;
import com.ponpaul.orbit.nativeplugin.ink.Ink;
import java.util.ArrayList;
import java.util.List;
import org.json.JSONArray;

/** your signature: written once, kept on this device, put on any page as ink */
final class Signature {
    private final EditorScreen s;
    private final Ui ui;
    Signature(EditorScreen s) { this.s = s; ui = s.ui; }

    void open() {
        LinearLayout c = ui.col();
        c.setPadding(ui.px(20), 0, ui.px(20), ui.px(18));
        Pad pad = new Pad();
        c.addView(pad, ui.size(-1, 220));
        LinearLayout r = ui.row();
        Ui.Pop[] pop = new Ui.Pop[1];
        r.addView(ui.button("Clear", false, () -> { pad.lines.clear(); pad.invalidate(); }));
        r.addView(new View(s.getContext()), ui.grow(1));
        r.addView(ui.button("Put on the page", true, () -> { if (pad.lines.isEmpty()) { ui.toast("Sign in the box first"); return; } pad.keep(); pop[0].close(); put(pad.lines); }));
        c.addView(r, ui.m(Ui.full(), 0, 12, 0, 0));
        pop[0] = ui.sheet("Signature", c, 560, 0);
    }
    private void put(List<double[]> lines) {
        double[] at = new double[2];
        EdConfig.Page p = s.pages.centrePage(at);
        double x0 = 1e9, y0 = 1e9, x1 = -1e9, y1 = -1e9;
        for (double[] l : lines) for (int i = 0; i + 2 < l.length; i += 3) { x0 = Math.min(x0, l[i]); x1 = Math.max(x1, l[i]); y0 = Math.min(y0, l[i + 1]); y1 = Math.max(y1, l[i + 1]); }
        double k = Math.min(1, 190 / Math.max(1, x1 - x0)), z = s.model.nextZ(p.owner);
        String g = EdObj.newId(), colour = s.cfg.ink.get("fountain").color;
        List<EdObj> out = new ArrayList<>();
        for (double[] l : lines) {
            double[] q = l.clone();
            for (int i = 0; i + 2 < q.length; i += 3) { q[i] = at[0] + (l[i] - (x0 + x1) / 2) * k; q[i + 1] = at[1] + (l[i + 1] - (y0 + y1) / 2) * k; }
            EdObj o = EdObj.newStroke(p.owner, z++, Ink.smooth(q, 0.8, 0.3), "fountain", colour, 2.2, true);
            o.set("groupId", g);
            out.add(o);
        }
        s.pages.place(out, p);
    }

    @SuppressLint("ViewConstructor")
    private final class Pad extends View {
        final List<double[]> lines = new ArrayList<>();
        private Ink.DoubleList now;
        private final Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
        Pad() {
            super(s.getContext());
            setBackground(ui.round(ui.fill, 14, false));
            setContentDescription("Sign here");
            try { JSONArray a = new JSONArray(s.prefs.getString("signature", "[]")); for (int i = 0; i < a.length(); i++) { JSONArray l = a.getJSONArray(i); double[] d = new double[l.length()]; for (int k = 0; k < d.length; k++) d[k] = l.getDouble(k); lines.add(d); } } catch (Exception ignored) {}
        }
        void keep() { JSONArray a = new JSONArray(); try { for (double[] l : lines) { JSONArray q = new JSONArray(); for (double v : l) q.put(Math.round(v * 10) / 10.0); a.put(q); } } catch (Exception ignored) {} s.prefs.edit().putString("signature", a.toString()).apply(); }
        @Override protected void onDraw(Canvas c) {
            p.setColor(ui.line);
            c.drawRect(ui.px(24), getHeight() * 0.74f, getWidth() - ui.px(24), getHeight() * 0.74f + ui.px(1), p);
            p.setColor(ui.ink);
            c.scale(ui.dp, ui.dp);
            for (double[] l : lines) c.drawPath(EdObj.toPath(Ink.outline(l.length > 3 ? l : new double[] {l[0], l[1], l[2], l[0] + 0.1, l[1] + 0.1, l[2]}, "fountain", 3, true, true)), p);
            if (now != null && now.size() > 3) c.drawPath(EdObj.toPath(Ink.outline(now.toArray(), "fountain", 3, true, false)), p);
        }
        @SuppressLint("ClickableViewAccessibility")
        @Override public boolean onTouchEvent(MotionEvent e) {
            int a = e.getActionMasked();
            double pr = e.getToolType(0) == MotionEvent.TOOL_TYPE_STYLUS ? Math.max(0.08, Math.min(1, e.getPressure())) : 0.5;
            if (a == MotionEvent.ACTION_DOWN) { getParent().requestDisallowInterceptTouchEvent(true); now = new Ink.DoubleList(128); }
            if (now == null) return true;
            for (int h = 0; h < e.getHistorySize(); h++) now.add(e.getHistoricalX(h) / ui.dp, e.getHistoricalY(h) / ui.dp, pr);
            now.add(e.getX() / ui.dp, e.getY() / ui.dp, pr);
            if (a == MotionEvent.ACTION_UP) { lines.add(now.toArray()); now = null; }
            invalidate();
            return true;
        }
    }
}
