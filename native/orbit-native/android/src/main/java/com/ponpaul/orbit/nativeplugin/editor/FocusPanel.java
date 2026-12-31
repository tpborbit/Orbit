package com.ponpaul.orbit.nativeplugin.editor;

import android.graphics.Paint;
import android.graphics.RectF;
import android.view.Gravity;
import android.view.View;
import android.widget.LinearLayout;
import android.widget.TextView;
import org.json.JSONArray;
import org.json.JSONObject;

/** the focus timer without leaving the notebook: start, pause, how long, what for, a sound behind it */
final class FocusPanel {
    private final EditorScreen s;
    private final Ui ui;
    private static FocusPanel now;
    private LinearLayout c;
    private Ui.Pop pop;
    FocusPanel(EditorScreen s) { this.s = s; ui = s.ui; }
    static boolean on(EditorScreen s) { return now != null && now.s == s; }
    static void refresh(EditorScreen s) { if (now != null && now.s == s) now.fill(); }

    void open(View at) {
        c = ui.col();
        c.setGravity(Gravity.CENTER_HORIZONTAL);
        now = this;
        fill();
        pop = ui.pop(c, at, 330);
        pop.onClose = () -> { now = null; c = null; };
        s.cmd("focus-state");
        tick();
        Walk.arrived(s, "notefocus");
    }
    private void tick() { if (c == null) return; if (ring != null && s.focus != null && "running".equals(s.focus.optString("status"))) { ring.invalidate(); big.setText(Recordings.clock(s.focusMs())); } s.postDelayed(this::tick, 1000); }
    private View ring;
    private TextView big;
    private void act(Object... kv) { s.cmd("focus", kv); }

    private void fill() {
        if (c == null) return;
        c.removeAllViews();
        JSONObject f = s.focus == null ? new JSONObject() : s.focus, prefs = f.optJSONObject("prefs");
        String st = f.optString("status", "idle"), mode = f.optString("mode", "focus");
        boolean run = st.equals("running"), paused = st.equals("paused"), on = run || paused;
        android.widget.FrameLayout r = new android.widget.FrameLayout(s.getContext());
        ring = ui.drawn(cv -> {
            Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
            p.setStyle(Paint.Style.STROKE); p.setStrokeWidth(ui.px(9)); p.setStrokeCap(Paint.Cap.ROUND);
            RectF b = new RectF(ui.px(8), ui.px(8), Ui.vw - ui.px(8), Ui.vh - ui.px(8));
            p.setColor(ui.fill); cv.drawOval(b, p);
            long len = f.optLong("plannedMs", 0);
            float k = len > 0 ? (float) s.focusMs() / len : 0;
            p.setColor(ui.accent); if (on && k > 0) cv.drawArc(b, -90, 360 * k, false, p);
        });
        r.addView(ring, new android.widget.FrameLayout.LayoutParams(-1, -1));
        LinearLayout in = ui.col();
        in.setGravity(Gravity.CENTER);
        int mins = prefs == null ? 25 : prefs.optInt("focusMin", 25);
        big = ui.text(on ? Recordings.clock(s.focusMs()) : mins + ":00", 38, ui.ink);
        big.setGravity(Gravity.CENTER);
        in.addView(big);
        TextView sub = ui.text(on ? f.optString("label", "Focus") + (paused ? " · paused" : "") : f.optString("subtitle", "Ready"), 13, ui.soft);
        sub.setGravity(Gravity.CENTER);
        sub.setMaxWidth(ui.px(130));
        in.addView(sub);
        r.addView(in, new android.widget.FrameLayout.LayoutParams(-1, -1));
        c.addView(r, ui.m(ui.size(184, 184), 0, 8, 0, 14));
        LinearLayout b = ui.row();
        if (!on) b.addView(ui.button("Start", true, () -> act("action", "start", "mode", "focus")), ui.grow(-2));
        else {
            b.addView(ui.button(run ? "Pause" : "Resume", true, () -> act("action", run ? "pause" : "resume")), ui.grow(-2));
            b.addView(ui.button("End", false, () -> act("action", f.optLong("elapsedMs") > 60_000 && f.optLong("plannedMs") <= 0 ? "finish" : "reset")), ui.m(ui.grow(-2), 10, 0, 0, 0));
        }
        c.addView(b, Ui.full());
        if (!on) {
            c.addView(ui.head("How long"), Ui.full());
            int[] ls = {15, 25, 45, 50, 60, 90};
            Ui.Flow fl = ui.flow(6);
            for (int m : ls) fl.put(ui.chip(m + " min", m == mins, () -> { try { act("action", "prefs", "patch", new JSONObject().put("focusMin", m)); if (prefs != null) prefs.put("focusMin", m); } catch (Exception ignored) {} fill(); }), ui.px(92), ui.px(38));
            c.addView(fl, Ui.full());
            LinearLayout br = ui.row();
            br.addView(ui.button("Take a break", false, () -> act("action", "start", "mode", "break")), ui.grow(-2));
            c.addView(br, ui.m(Ui.full(), 0, 10, 0, 0));
        }
        JSONArray tasks = f.optJSONArray("tasks");
        if (tasks != null && tasks.length() > 0) {
            String tid = f.optString("taskId", ""), name = "Choose a task";
            for (int i = 0; i < tasks.length(); i++) if (tasks.optJSONObject(i).optString("id").equals(tid)) name = tasks.optJSONObject(i).optString("title");
            TextView t = ui.chip(name, false, null);
            t.setMaxLines(1);
            t.setEllipsize(android.text.TextUtils.TruncateAt.END);
            t.setContentDescription("Working on");
            t.setOnClickListener(v -> {
                java.util.List<Ui.Item> l = new java.util.ArrayList<>();
                l.add(new Ui.Item(null, "Nothing in particular", () -> act("action", "link", "taskId", JSONObject.NULL)));
                for (int i = 0; i < Math.min(30, tasks.length()); i++) { JSONObject o = tasks.optJSONObject(i); l.add(new Ui.Item(null, o.optString("title"), () -> act("action", "link", "taskId", o.optString("id"))).on(o.optString("id").equals(tid))); }
                ui.menu(t, "Working on", l, 300);
            });
            c.addView(ui.head("Working on"), Ui.full());
            c.addView(t, ui.m(ui.size(-1, 40), 0, 0, 0, 0));
        }
        c.addView(ui.head("Sound"), Ui.full());
        LinearLayout a = ui.row();
        String layers = String.valueOf(f.opt("ambience"));
        for (String[] k : new String[][] {{"cafe", "Café"}, {"rain", "Rain"}, {"fire", "Fire"}}) {
            boolean lit = layers.contains("\"" + k[0] + "\"") || layers.contains(k[0]);
            a.addView(ui.chip(k[1], lit, () -> act("action", "ambience", "k", k[0], "vol", lit ? 0 : 0.6)), ui.m(ui.grow(38), 0, 0, 6, 0));
        }
        c.addView(a, Ui.full());
        JSONArray vids = f.optJSONArray("videos");
        if (vids != null && vids.length() > 0) {
            c.addView(ui.head("Study with me"), Ui.full());
            LinearLayout v = ui.row();
            JSONObject st2 = f.optJSONObject("study");
            TextView t = ui.chip(st2 != null ? st2.optString("title") : "Choose a video", st2 != null, null);
            t.setMaxLines(1);
            t.setEllipsize(android.text.TextUtils.TruncateAt.END);
            t.setContentDescription("Choose a video");
            t.setOnClickListener(x -> {
                java.util.List<Ui.Item> l = new java.util.ArrayList<>();
                for (int i = 0; i < Math.min(40, vids.length()); i++) { JSONObject o = vids.optJSONObject(i); l.add(new Ui.Item("circle-play", o.optString("title"), () -> act("action", "video", "videoId", o.optString("id"))).on(st2 != null && o.optString("id").equals(st2.optString("id")))); }
                ui.menu(t, "Study with me", l, 320);
            });
            v.addView(t, ui.grow(40));
            if (st2 != null) {
                v.addView(ui.icon(s.study.playing() ? "pause" : "play", s.study.playing() ? "Pause the video" : "Play the video", 18, ui.ink, s.study::toggle), ui.size(42, 40));
                v.addView(ui.icon("x", "Close the video", 18, ui.ink, () -> act("action", "video-close")), ui.size(42, 40));
            }
            c.addView(v, Ui.full());
        }
        TextView h = ui.hint(vids != null && vids.length() > 0 ? "The café and the oven are on the Focus page." : "The café, the oven and Study with me are on the Focus page.");
        c.addView(h, Ui.full());
        c.setMinimumWidth(1);
        big.setSingleLine(true);
    }
}
