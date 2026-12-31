package com.ponpaul.orbit.nativeplugin.editor;

import android.view.Gravity;
import android.view.View;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;
import java.util.ArrayList;
import java.util.List;
import org.json.JSONArray;
import org.json.JSONObject;

/** the notebook's recordings: play one and the ink written then comes back in time; tap ink to hear that moment;
 *  what was said as text */
final class Recordings {
    private final EditorScreen s;
    private final Ui ui;
    private JSONArray list = new JSONArray();
    private LinearLayout rows;
    private JSONObject play;
    private View bar;
    private Ui.Slide seek;
    private TextView time;
    private FrameLayout toggle;
    private LinearLayout words;
    private String wordsOf;
    Recordings(EditorScreen s) { this.s = s; ui = s.ui; }

    static String clock(long ms) { long t = ms / 1000; return t >= 3600 ? String.format(java.util.Locale.US, "%d:%02d:%02d", t / 3600, t / 60 % 60, t % 60) : String.format(java.util.Locale.US, "%d:%02d", t / 60, t % 60); }

    void open() {
        LinearLayout c = ui.col();
        c.setPadding(ui.px(14), 0, ui.px(14), ui.px(16));
        Ui.Pop[] pop = new Ui.Pop[1];
        c.addView(ui.button(s.recording ? "Stop recording" : "Record", true, () -> { pop[0].close(); s.toggleRecording(); }), ui.m(Ui.full(), 4, 4, 4, 8));
        rows = ui.col();
        c.addView(rows);
        fill();
        pop[0] = ui.sheet("Recordings", ui.scroll(c), 460, 0);
        pop[0].onClose = () -> rows = null;
        s.cmd("recordings");
    }
    void list(JSONArray a) { list = a; if (rows != null) fill(); }
    private void fill() {
        rows.removeAllViews();
        if (list.length() == 0) { TextView t = ui.hint("No recordings yet. Record while you write: play it back and your ink appears as you wrote it."); t.setPadding(ui.px(8), ui.px(8), ui.px(8), ui.px(8)); rows.addView(t); return; }
        for (int i = 0; i < list.length(); i++) {
            JSONObject o = list.optJSONObject(i);
            String id = o.optString("id"), when = java.text.DateFormat.getDateTimeInstance(java.text.DateFormat.MEDIUM, java.text.DateFormat.SHORT).format(new java.util.Date(o.optLong("startedAt")));
            LinearLayout r = ui.row();
            r.addView(ui.menuRow(new Ui.Item("circle-play", o.optString("title").isEmpty() ? when : o.optString("title"), () -> { ui.closeAll(); s.cmd("play", "id", id); }).sub(clock(o.optLong("durationMs")) + " · " + when), null), ui.grow(-2));
            r.addView(ui.icon("text-select", "What was said", 19, ui.ink, () -> openWords(id)), ui.size(42, 44));
            FrameLayout del = ui.icon("trash-2", "Delete recording", 18, ui.red, () -> ui.confirm("Delete this recording?", "It goes to the Recycle Bin for 30 days.", "Delete", true, () -> s.cmd("recording-delete", "id", id)));
            r.addView(del, ui.size(42, 44));
            rows.addView(r);
        }
    }

    // MARK: playing

    void playback(JSONObject o) {
        play = o;
        if (o == null) {
            if (bar != null) { s.removeView(bar); bar = null; }
            if (s.pages.playAt != 0) { s.pages.playAt = 0; s.pages.all(); }
            return;
        }
        if (bar == null) build();
        long at = o.optLong("at"), len = Math.max(1, o.optLong("durationMs", 1));
        seek.max = len;
        seek.set(at);
        time.setText(clock(at) + " / " + clock(len));
        toggle.removeAllViews();
        toggle.addView(ui.icon(o.optBoolean("playing") ? "pause" : "play", o.optBoolean("playing") ? "Pause" : "Play", 20, ui.onAccent, () -> { if (play.optBoolean("playing")) s.cmd("pause"); else s.cmd("play", "id", play.optString("id")); }), new FrameLayout.LayoutParams(-1, -1));
        long t = o.optLong("startedAt") + at;
        // redraw when ink written about now is due (not on every tick)
        long was = s.pages.playAt;
        s.pages.playAt = t;
        boolean due = was == 0 || t < was;
        if (!due) for (EdObj q : s.model.on(s.page().owner)) if (q.isStroke()) { long c = NotebookView.createdAt(q); if (c > was && c <= t) { due = true; break; } }
        if (due) s.pages.all();
        lit(at);
    }
    private void build() {
        LinearLayout c = ui.col();
        c.setBackground(ui.round(ui.panel, 20, true));
        c.setElevation(ui.px(12));
        c.setClickable(true);
        c.setPadding(ui.px(12), ui.px(6), ui.px(8), ui.px(6));
        LinearLayout r = ui.row();
        toggle = new FrameLayout(s.getContext());
        toggle.setBackground(ui.circle(ui.accent));
        r.addView(ui.icon("rewind", "Back 10 seconds", 18, ui.ink, () -> jump(-10_000)), ui.size(40, 44));
        r.addView(toggle, ui.size(44, 44));
        r.addView(ui.icon("fast-forward", "On 10 seconds", 18, ui.ink, () -> jump(10_000)), ui.size(40, 44));
        seek = new Ui.Slide(ui, 0, 0, 1, v -> time.setText(clock((long) v)));
        seek.setContentDescription("Place in the recording");
        seek.done = () -> s.cmd("seek", "ms", Math.round(seek.value));
        r.addView(seek, ui.m(ui.grow(-2), 6, 0, 6, 0));
        time = ui.text("", 13, ui.soft);
        r.addView(time);
        TextView rate = ui.chip("1×", false, null);
        rate.setContentDescription("Speed");
        rate.setOnClickListener(v -> {
            List<Ui.Item> l = new ArrayList<>();
            for (double k : new double[] {0.75, 1, 1.5, 2}) l.add(new Ui.Item(null, k == Math.rint(k) ? (int) k + "×" : k + "×", () -> { rate.setText(k == Math.rint(k) ? (int) k + "×" : k + "×"); s.cmd("rate", "rate", k); }).on(Math.abs(play.optDouble("rate", 1) - k) < 0.01));
            ui.menu(rate, "Speed", l, 180);
        });
        r.addView(rate, ui.m(ui.size(-2, 34), 8, 0, 2, 0));
        r.addView(ui.icon("text-select", "What was said", 18, ui.ink, () -> openWords(play.optString("id"))), ui.size(40, 44));
        r.addView(ui.icon("x", "Stop playing", 18, ui.ink, () -> { s.cmd("stop-playback"); playback(null); }), ui.size(40, 44));
        c.addView(r);
        bar = c;
        s.addView(c);
        place();
        s.hintOnce("tap-ink", "Tap your writing to hear what was said then");
    }
    void place() {
        if (bar == null) return;
        FrameLayout.LayoutParams p = new FrameLayout.LayoutParams(ui.phone() ? -1 : Math.min(ui.px(620), s.getWidth() - ui.px(24)), -2, Gravity.BOTTOM | Gravity.CENTER_HORIZONTAL);
        p.setMargins(ui.px(8), 0, ui.px(8), (int) s.pages.bottomInset + ui.px(12));
        bar.setLayoutParams(p);
    }
    private void jump(long d) { if (play != null) s.cmd("seek", "ms", Math.max(0, Math.min(play.optLong("durationMs"), play.optLong("at") + d))); }
    /** ink tapped while a recording is open: a moment before it was written */
    void jumpTo(long at) {
        if (play == null) return;
        long ms = at - play.optLong("startedAt") - 1500;
        if (ms < -1500 || ms > play.optLong("durationMs")) { ui.toast("That wasn't written during this recording"); return; }
        s.cmd("seek", "ms", Math.max(0, ms), "play", true);
    }
    void stop() { if (play != null) s.cmd("stop-playback"); }

    // MARK: what was said

    /** the transcript panel's ⋯: Copy all, Put on page, Language, Write out again */
    private static final String[][] LANGS = {{"", "This device's language"}, {"en-US", "English"}, {"th-TH", "Thai"}, {"zh-CN", "Chinese"}, {"ja-JP", "Japanese"}, {"ko-KR", "Korean"}, {"fr-FR", "French"}, {"de-DE", "German"}, {"es-ES", "Spanish"}};
    private String said = "", lang = "";
    private void wordsMenu(View at) {
        List<Ui.Item> l = new ArrayList<>();
        l.add(new Ui.Item("copy", "Copy all", () -> s.clip.text(said)).off(said.isEmpty()));
        l.add(new Ui.Item("text-cursor-input", "Put on page", () -> { ui.closeAll(); s.typing.insert(said); ui.toast("Put on the page"); }).off(said.isEmpty()));
        l.add(new Ui.Item("globe", "Language", () -> {
            List<Ui.Item> k = new ArrayList<>();
            for (String[] x : LANGS) k.add(new Ui.Item(null, x[1], () -> { lang = x[0]; s.cmd("transcribe-lang", "lang", x[0]); }).on(x[0].equals(lang)));
            ui.menu(at, "Language", k, 250);
        }));
        l.add(new Ui.Item("rotate-cw", "Write out again", () -> { s.cmd("transcribe-again", "id", wordsOf); ui.toast("Listening again…"); }));
        ui.menu(at, null, l, 250);
    }

    void openWords(String id) {
        wordsOf = id;
        said = "";
        LinearLayout c = ui.col();
        c.setPadding(ui.px(14), 0, ui.px(14), ui.px(16));
        words = c;
        TextView t = ui.hint("Getting the words…");
        c.addView(t);
        FrameLayout more = ui.icon("ellipsis", "Transcript options", 20, ui.ink, null);
        more.setOnClickListener(v -> wordsMenu(more));
        more.setLayoutParams(new LinearLayout.LayoutParams(ui.px(44), ui.px(44)));
        Ui.Pop p = ui.sheet("Transcript", ui.scroll(c), 540, 640, more);
        p.onClose = () -> { words = null; wordsOf = null; };
        s.cmd("transcript", "id", id);
    }
    void transcript(JSONObject o) {
        if (words == null || !o.optString("id").equals(wordsOf)) return;
        words.removeAllViews();
        lang = o.optString("lang");
        String st = o.optString("state");
        JSONArray l = o.optJSONArray("lines");
        StringBuilder all = new StringBuilder();
        for (int i = 0; l != null && i < l.length(); i++) {
            JSONObject x = l.optJSONObject(i);
            long t = x.optLong("t");
            all.append(x.optString("text")).append('\n');
            View r = ui.menuRow(new Ui.Item(null, x.optString("text"), () -> s.cmd("play", "id", wordsOf, "ms", Math.max(0, t - 500))).sub(clock(t)), null);
            r.setTag(t);
            words.addView(r);
        }
        said = all.toString().trim();
        if (l == null || l.length() == 0) words.addView(ui.hint(st.equals("working") || st.equals("running") ? "Writing out what was said…" : st.equals("failed") ? "Couldn't write this recording out. Try again from ⋯." : "No words found in this recording yet."));
    }
    private void lit(long at) {
        if (words == null) return;
        View best = null;
        for (int i = 0; i < words.getChildCount(); i++) { View v = words.getChildAt(i); if (!(v.getTag() instanceof Long)) continue; v.setBackground(ui.ripple(null, 10)); if ((long) v.getTag() <= at) best = v; }
        if (best != null) best.setBackground(ui.round(ui.wash(0.18), 10, false));
    }
}
