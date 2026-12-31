package com.ponpaul.orbit.nativeplugin.editor;

import android.annotation.SuppressLint;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.RectF;
import android.view.MotionEvent;
import android.view.View;
import android.widget.EditText;
import android.widget.LinearLayout;
import java.io.ByteArrayOutputStream;
import java.util.ArrayList;
import java.util.List;
import org.json.JSONArray;
import org.json.JSONObject;

/** flash cards from what you circled: the picture as the question or the answer, or its labels covered one by one */
final class FlashCard {
    private final EditorScreen s;
    private final Ui ui;
    FlashCard(EditorScreen s) { this.s = s; ui = s.ui; }

    void open() { open(s.selection.shot(3)); }
    void open(Bitmap b) {
        if (b == null) return;
        LinearLayout c = ui.col();
        c.setPadding(ui.px(20), 0, ui.px(20), ui.px(18));
        int[] mode = {0};
        Covers v = new Covers(b);
        TextHint hint = new TextHint();
        EditText q = ui.field("Question", ""), a = ui.field("Answer", "");
        LinearLayout qa = ui.col();
        // the labels read from the picture: "Cover all" boxes them, and what's under a box is the card's back
        List<PictureText.Line> words = new ArrayList<>();
        android.widget.TextView all = ui.button("Cover all labels", false, null);
        all.setVisibility(View.GONE);
        Runnable labels = () -> {
            int free = uncovered(words, v, b).size();
            all.setVisibility(mode[0] == 0 && (free > 0 || !v.boxes.isEmpty()) ? View.VISIBLE : View.GONE);
            all.setText(free == 1 ? "Cover the label" : free > 0 ? "Cover all " + free + " labels" : "Clear");
            all.setContentDescription(all.getText());
        };
        all.setOnClickListener(x -> {
            List<RectF> free = uncovered(words, v, b);
            if (free.isEmpty()) v.boxes.clear();
            else for (RectF r : free) { r.inset(-0.006f, -0.006f); r.intersect(0, 0, 1, 1); v.boxes.add(r); }
            v.invalidate();
            labels.run();
        });
        v.changed = labels;
        Runnable show = () -> {
            qa.removeAllViews();
            hint.set(mode[0] == 0 ? "Drag over each label to cover it. Every cover becomes a card." : mode[0] == 1 ? "The picture is the question." : "The picture is the answer.");
            v.on = mode[0] == 0;
            v.invalidate();
            q.setHint(mode[0] == 0 ? "Question (What’s hidden here?)" : mode[0] == 1 ? "Question under the picture (if any)" : "Question");
            qa.addView(q, ui.m(Ui.full(), 0, 10, 0, 0));
            if (mode[0] == 1) qa.addView(a, ui.m(Ui.full(), 0, 10, 0, 0));
            labels.run();
        };
        c.addView(ui.segments(new String[] {"Cover labels", "Picture asks", "Picture answers"}, 0, i -> { mode[0] = i; show.run(); }));
        c.addView(hint.v);
        c.addView(all, ui.m(ui.size(-2, 40), 0, 4, 0, 4));
        c.addView(v, new LinearLayout.LayoutParams(-1, 0, 1));
        c.addView(qa);
        show.run();
        Ui.Pop[] pop = new Ui.Pop[1];
        c.addView(ui.button("Make flash cards", true, () -> {
            JSONArray cards = new JSONArray(), boxes = new JSONArray();
            String qt = q.getText().toString().trim(), at = a.getText().toString().trim();
            try {
                if (mode[0] == 0) {
                    if (v.boxes.isEmpty()) { ui.toast("Cover at least one label"); return; }
                    for (int i = 0; i < v.boxes.size(); i++) {
                        RectF r = v.boxes.get(i);
                        boxes.put(new JSONArray().put(r.left).put(r.top).put(r.width()).put(r.height()));
                        cards.put(new JSONObject().put("front", qt.isEmpty() ? "What’s hidden here?" : qt).put("back", under(words, r, b)).put("box", i));
                    }
                } else if (mode[0] == 1) { if (at.isEmpty()) { ui.toast("Type the answer"); return; } cards.put(new JSONObject().put("front", qt.isEmpty() ? "What is this?" : qt).put("back", at).put("side", "front")); }
                else { if (qt.isEmpty()) { ui.toast("Type the question"); return; } cards.put(new JSONObject().put("front", qt).put("back", " ").put("side", "back")); }
                ByteArrayOutputStream o = new ByteArrayOutputStream();
                float k = Math.min(1, 1600f / Math.max(b.getWidth(), b.getHeight()));
                Bitmap f = k < 1 ? Bitmap.createScaledBitmap(b, Math.round(b.getWidth() * k), Math.round(b.getHeight() * k), true) : b;
                f.compress(Bitmap.CompressFormat.JPEG, 90, o);
                s.cmd("card-picture", "data", Pictures.b64(o.toByteArray()), "cards", cards, "boxes", boxes);
                pop[0].close();
                s.pages.clearSelection();
            } catch (Exception ignored) {}
        }), ui.m(Ui.full(), 0, 14, 0, 0));
        pop[0] = ui.sheet("Flash card", c, 560, 680);
        PictureText.read(b, found -> { words.addAll(found.subList(0, Math.min(60, found.size()))); labels.run(); }, () -> {});
    }
    /** a line's box as 0…1 of the picture */
    private static RectF part(PictureText.Line l, Bitmap b) { return new RectF(l.box.left / b.getWidth(), l.box.top / b.getHeight(), l.box.right / b.getWidth(), l.box.bottom / b.getHeight()); }
    private static List<RectF> uncovered(List<PictureText.Line> words, Covers v, Bitmap b) {
        List<RectF> out = new ArrayList<>();
        for (PictureText.Line l : words) {
            RectF r = part(l, b);
            boolean covered = false;
            for (RectF q : v.boxes) covered |= q.contains(r.centerX(), r.centerY());
            if (!covered) out.add(r);
        }
        return out;
    }
    private static String under(List<PictureText.Line> words, RectF box, Bitmap b) {
        StringBuilder t = new StringBuilder();
        for (PictureText.Line l : words) { RectF r = part(l, b); if (box.contains(r.centerX(), r.centerY())) t.append(t.length() > 0 ? " " : "").append(l.text); }
        return t.toString();
    }
    private final class TextHint { final android.widget.TextView v = ui.hint(""); void set(String t) { v.setText(t); } }

    @SuppressLint("ViewConstructor")
    private final class Covers extends View {
        final Bitmap b;
        /** 0…1 of the picture */
        final List<RectF> boxes = new ArrayList<>();
        boolean on = true;
        Runnable changed = () -> {};
        private final RectF at = new RectF();
        private RectF now;
        private float x0, y0;
        private final Paint p = new Paint(Paint.ANTI_ALIAS_FLAG | Paint.FILTER_BITMAP_FLAG);
        Covers(Bitmap b) { super(s.getContext()); this.b = b; setContentDescription("Picture: drag over a label to cover it"); }
        @Override protected void onDraw(Canvas c) {
            float k = Math.min((float) getWidth() / b.getWidth(), (float) getHeight() / b.getHeight()), w = b.getWidth() * k, h = b.getHeight() * k;
            at.set((getWidth() - w) / 2, (getHeight() - h) / 2, (getWidth() + w) / 2, (getHeight() + h) / 2);
            c.drawBitmap(b, null, at, p);
            if (!on) return;
            for (RectF r : boxes) box(c, r, 255);
            if (now != null) box(c, now, 150);
        }
        private void box(Canvas c, RectF r, int a) {
            p.setColor(Color.rgb(255, 159, 10)); p.setAlpha(a);
            c.drawRoundRect(at.left + r.left * at.width(), at.top + r.top * at.height(), at.left + r.right * at.width(), at.top + r.bottom * at.height(), ui.px(4), ui.px(4), p);
            p.setAlpha(255);
        }
        @SuppressLint("ClickableViewAccessibility")
        @Override public boolean onTouchEvent(MotionEvent e) {
            if (!on) return false;
            float x = Math.max(0, Math.min(1, (e.getX() - at.left) / at.width())), y = Math.max(0, Math.min(1, (e.getY() - at.top) / at.height()));
            switch (e.getActionMasked()) {
                case MotionEvent.ACTION_DOWN: x0 = x; y0 = y; now = new RectF(x, y, x, y); getParent().requestDisallowInterceptTouchEvent(true); break;
                case MotionEvent.ACTION_MOVE: now = new RectF(Math.min(x0, x), Math.min(y0, y), Math.max(x0, x), Math.max(y0, y)); break;
                case MotionEvent.ACTION_UP:
                    if (now != null && now.width() * at.width() > ui.px(10) && now.height() * at.height() > ui.px(6)) boxes.add(now);
                    else for (int i = boxes.size() - 1; i >= 0; i--) if (boxes.get(i).contains(x, y)) { boxes.remove(i); break; }
                    now = null;
                    changed.run();
                    break;
                default: now = null;
            }
            invalidate();
            return true;
        }
        void coverForTest(RectF r) { boxes.add(r); invalidate(); }
    }
}
