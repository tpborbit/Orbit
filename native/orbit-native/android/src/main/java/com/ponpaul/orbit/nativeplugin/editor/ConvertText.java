package com.ponpaul.orbit.nativeplugin.editor;

import android.annotation.SuppressLint;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.RectF;
import android.text.Editable;
import android.text.TextWatcher;
import android.view.Gravity;
import android.view.View;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.TextView;
import java.util.ArrayList;
import java.util.List;
import org.json.JSONArray;
import org.json.JSONObject;

/** Convert text: paste or type words, check them as text, in your handwriting or both, then put them on the page in
 *  My handwriting. Edit words opens the same sheet on writing that's already there. The web app writes the ink. */
final class ConvertText {
    private final EditorScreen s;
    private final Ui ui;
    private final EditText words;
    private Preview preview;
    private String asked = "";
    private int view = 0;
    private TextView note;
    static ConvertText open;

    /** replace: the strokes these words take the place of (Edit words), at their spot */
    static void sheet(EditorScreen s, String start, List<EdObj> replace, EdConfig.Page at) { new ConvertText(s, start, replace, at); }

    private ConvertText(EditorScreen s, String start, List<EdObj> replace, EdConfig.Page on) {
        this.s = s;
        ui = s.ui;
        open = this;
        LinearLayout c = ui.col();
        c.setPadding(ui.px(20), 0, ui.px(20), ui.px(18));
        words = ui.field("Type or paste the words", start);
        words.setSingleLine(false);
        words.setMinLines(3);
        words.setMaxLines(6);
        words.setGravity(Gravity.TOP);
        words.setPadding(ui.px(14), ui.px(12), ui.px(14), ui.px(12));
        words.setContentDescription("Words to write");
        c.addView(words, Ui.full());
        c.addView(ui.segments(new String[] {"Text", "Handwriting", "Compare"}, 0, i -> { view = i; show(); }), ui.m(Ui.full(), 0, 10, 0, 0));
        note = ui.text("", 13, ui.soft);
        c.addView(note);
        preview = new Preview();
        preview.setContentDescription("In your handwriting");
        c.addView(preview, new LinearLayout.LayoutParams(-1, 0, 1));
        c.addView(ui.slider("Messiness", mess(), 0, 1, Ui::percent, v -> { s.prefs.edit().putFloat("hand-mess", (float) v).apply(); ask(); }), Ui.full());
        c.addView(ui.slider("Letter spacing", space(), -10, 30, v -> Math.round(v) + "", v -> { s.prefs.edit().putFloat("hand-space", (float) v).apply(); ask(); }), Ui.full());
        c.addView(ui.toggle("Sit on the page’s lines", null, s.prefs.getBoolean("hand-lines", true), v -> s.prefs.edit().putBoolean("hand-lines", v).apply()));
        Ui.Pop[] pop = new Ui.Pop[1];
        c.addView(ui.button(replace == null ? "Put on this page" : "Write", true, () -> {
            String t = words.getText().toString().trim();
            if (t.isEmpty()) { ui.toast("Type the words first"); return; }
            put(t, replace, on);
            pop[0].close();
        }), ui.m(Ui.full(), 0, 12, 0, 0));
        words.addTextChangedListener(new TextWatcher() {
            @Override public void beforeTextChanged(CharSequence a, int b, int d, int e) {}
            @Override public void onTextChanged(CharSequence a, int b, int d, int e) {}
            @Override public void afterTextChanged(Editable e) { ask(); }
        });
        pop[0] = ui.sheet(replace == null ? "Convert text" : "Edit words", c, 560, 720);
        show();
    }

    private double mess() { return s.prefs.getFloat("hand-mess", 0.35f); }
    private double space() { return s.prefs.getFloat("hand-space", 0); }
    private void show() {
        preview.setVisibility(view == 0 ? View.GONE : View.VISIBLE);
        words.setVisibility(view == 1 ? View.GONE : View.VISIBLE);
        note.setText("");
        ask();
    }
    /** the ink of the words as they are now, without putting anything on the page */
    private void ask() {
        if (view == 0 || preview == null) return;
        String t = words.getText().toString().trim();
        if (t.isEmpty()) { preview.set(null); return; }
        asked = EdObj.newId();
        s.cmd("handwrite", "requestId", asked, "preview", true, "pageId", s.pageId(), "x", 0, "y", 0, "width", 420, "text", t, "size", 24, "color", "#1d1d1f", "messiness", mess(), "spacing", space() / 100, "seed", 1, "tool", "ballpoint");
    }
    void answer(JSONObject o) {
        if (!o.optString("requestId").equals(asked)) return;
        if (!o.optBoolean("ok")) { note.setText(o.optString("error", "That couldn’t be written")); preview.set(null); return; }
        JSONArray missing = o.optJSONArray("missing");
        note.setText(missing != null && missing.length() > 0 ? "Some letters aren’t in your handwriting yet: they use the plain font" : "");
        preview.set(o.optJSONArray("strokes"));
    }

    private void put(String t, List<EdObj> replace, EdConfig.Page on) {
        EdConfig.Page p = on;
        double x, y, width, size = 22;
        String colour = s.cfg.ink.get("fountain").color;
        JSONArray gone = new JSONArray();
        String rid = EdObj.newId();
        if (replace != null) {
            RectF b = null;
            float tall = 0;
            int n = 0;
            for (EdObj o : replace) { RectF r = o.pageBounds(); if (b == null) b = new RectF(r); else b.union(r); gone.put(o.id); if (o.isStroke()) colour = o.color; }
            for (List<EdObj> line : HandRead.lines(replace)) { RectF r = null; for (EdObj o : line) if (r == null) r = new RectF(o.pageBounds()); else r.union(o.pageBounds()); tall += r.height(); n++; }
            x = b.left; y = b.top; width = Math.max(120, Math.min(p.w - b.left - 8, b.width() + 40));
            if (n > 0) size = Math.max(10, Math.min(60, tall / n * 0.85));
            StringBuilder ids = new StringBuilder();
            for (EdObj o : replace) ids.append(ids.length() > 0 ? "," : "").append(o.id);
            s.selection.handwritten.put(rid, ids.toString());
        } else {
            double[] at = new double[2];
            p = s.pages.centrePage(at);
            if (p == null) return;
            width = Math.min(440, p.w - 60);
            x = Math.max(30, at[0] - width / 2); y = Math.max(20, at[1] - 40);
        }
        s.pages.clearSelection();
        s.cmd("handwrite", "requestId", rid, "text", t, "pageId", p.id, "x", x, "y", y, "width", width, "size", size, "color", colour, "messiness", mess(), "spacing", space() / 100, "fitLines", s.prefs.getBoolean("hand-lines", true), "replaceIds", gone);
        ui.toast("Writing it in your hand…");
    }

    /** the strokes of the preview, fitted to the box */
    @SuppressLint("ViewConstructor")
    final class Preview extends View {
        private final List<double[]> lines = new ArrayList<>();
        private final Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
        Preview() { super(s.getContext()); setBackground(ui.round(Color.WHITE, 12, true)); }
        void set(JSONArray strokes) {
            lines.clear();
            for (int i = 0; strokes != null && i < strokes.length(); i++) {
                JSONArray a = strokes.optJSONObject(i).optJSONArray("points");
                if (a == null || a.length() < 3) continue;
                double[] d = new double[a.length()];
                for (int k = 0; k < d.length; k++) d[k] = a.optDouble(k);
                lines.add(d);
            }
            invalidate();
        }
        int count() { return lines.size(); }
        @Override protected void onDraw(Canvas c) {
            double x1 = 1, y1 = 1;
            for (double[] l : lines) for (int i = 0; i + 2 < l.length; i += 3) { x1 = Math.max(x1, l[i]); y1 = Math.max(y1, l[i + 1]); }
            float k = (float) Math.min(ui.dp * 1.2, Math.min((getWidth() - ui.px(20)) / x1, (getHeight() - ui.px(20)) / y1));
            c.translate(ui.px(10), ui.px(10));
            c.scale(k, k);
            p.setStyle(Paint.Style.STROKE);
            p.setStrokeCap(Paint.Cap.ROUND);
            p.setStrokeJoin(Paint.Join.ROUND);
            p.setStrokeWidth(1.4f);
            p.setColor(Color.rgb(29, 29, 31));
            for (double[] l : lines) {
                android.graphics.Path q = new android.graphics.Path();
                q.moveTo((float) l[0], (float) l[1]);
                for (int i = 3; i + 2 < l.length; i += 3) q.lineTo((float) l[i], (float) l[i + 1]);
                c.drawPath(q, p);
            }
        }
    }
}
