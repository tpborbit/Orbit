package com.ponpaul.orbit.nativeplugin.editor;

import android.annotation.SuppressLint;
import android.graphics.Canvas;
import android.graphics.Matrix;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.RectF;
import android.graphics.Typeface;
import android.os.SystemClock;
import android.view.View;
import android.widget.FrameLayout;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import org.json.JSONArray;
import org.json.JSONObject;

/**
 * Typing in My handwriting: the words are your ink while you type, in the place the ink will have on the page
 * (the iPad's EditorLiveInk.swift). The keyboard still types into the text box, whose own letters are clear; this view
 * draws the ink over it, with its own caret and selection. The web app lays the words out (editor command
 * `handwriteLive`, src/features/handwriting/live.ts) the same way as when the box closes. One question at a time, the
 * newest words next; letters it hasn't placed yet show in the plain font. No answer for a second: the text box's own
 * letters show, so typed words are never out of sight.
 */
@SuppressLint("ViewConstructor")
final class LiveInk extends View {
    static final long GRACE = 50, PATIENCE = 1000;

    private static final class Letter { int at, end, line, shape; double x, y; }
    private static final class Plain { int at, end, line; double x, y, width, size; String text; }
    /** the web app's answer: everything from the box's corner, in page points */
    private static final class Layout {
        String words;
        double first, lineHeight, size;
        final List<Letter> letters = new ArrayList<>();
        final List<Plain> plain = new ArrayList<>();
        int[] caretLine;
        double[] caretX, lineEnds;
        double height() { return first + Math.max(0, lineEnds.length - 1) * lineHeight + size * 0.45; }
    }
    /** what was typed since: units from..oldEnd of the laid-out words are now from..newEnd */
    private static final class Gap { int from, oldEnd, newEnd, line; double dx; boolean shown; String words = ""; }

    private final EditorScreen s;
    private final String session = EdObj.newId();
    private final Map<Integer, Path> shapes = new HashMap<>();
    private final Map<String, Integer> sent = new HashMap<>();
    private final Map<Integer, String> words = new HashMap<>();
    private final Paint ink = new Paint(Paint.ANTI_ALIAS_FLAG), plain = new Paint(Paint.ANTI_ALIAS_FLAG | Paint.SUBPIXEL_TEXT_FLAG), mark = new Paint(Paint.ANTI_ALIAS_FLAG);
    private Layout layout;
    private Gap gap = new Gap();
    private String text = "", asked = "";
    private JSONObject next;
    private int seq, inFlight = -1;
    private long changedAt;
    private boolean on, failed, ended;
    /** ink that was on the page, where it was (typed handwriting opened again): in sight until the first answer */
    private List<EdObj> old;
    private double originX, originY;
    private int selA, selB;
    private boolean caretOn;
    private long movedAt;
    /** called when the ink starts or stops covering the text box's own letters, or grows */
    Runnable changed;

    LiveInk(EditorScreen s) {
        super(s.getContext());
        this.s = s;
        setWillNotDraw(false);
        setContentDescription("Your handwriting as you type");
    }

    /** the ink shows the words now (the text box's own letters are clear) */
    boolean covers() { return on && !failed && (layout != null || old != null); }
    /** how far down the ink goes, in page points */
    double tall() { return covers() && layout != null ? layout.height() : 0; }
    boolean hasInk() { return covers() && layout != null; }

    void showOld(List<EdObj> strokes, double x, double y) {
        old = strokes;
        originX = x;
        originY = y;
        on = true;
        covering();
    }

    private boolean was;
    private double wasTall;
    private void covering() {
        boolean c = covers();
        double t = tall();
        setVisibility(c ? VISIBLE : GONE);
        if (c != was || Math.abs(t - wasTall) > 0.5) {
            was = c;
            wasTall = t;
            if (changed != null) post(() -> { if (changed != null && !ended) changed.run(); });
        }
    }

    // MARK: asking

    /** the words, or the box's size, place or settings, may have changed: asks when they did, and draws.
     *  cmd: the question (without session and seq); null: this box isn't written by hand */
    void sync(String typed, JSONObject cmd, String key, int colour) {
        if (ended) return;
        if (cmd == null) {
            on = false;
            failed = false;
            layout = null;
            old = null;
            next = null;
            asked = "";
            covering();
            return;
        }
        on = true;
        ink.setColor(colour);
        plain.setColor(colour);
        if (!typed.equals(text)) {
            text = typed;
            movedAt = SystemClock.uptimeMillis();
        }
        if (layout != null) gap = findGap(layout);
        if (!key.equals(asked)) {
            asked = key;
            next = cmd;
            if (changedAt == 0) changedAt = SystemClock.uptimeMillis();
            ask();
            // still waiting after a moment: the plain letters
            postDelayed(this::invalidate, GRACE);
        }
        covering();
        invalidate();
    }

    private void ask() {
        if (inFlight >= 0 || next == null || ended) return;
        JSONObject c = next;
        next = null;
        final int mine = ++seq;
        inFlight = mine;
        words.put(mine, c.optString("text"));
        try { c.put("session", session).put("seq", mine); } catch (Exception ignored) {}
        s.send(c);
        postDelayed(() -> late(mine), PATIENCE);
    }

    /** no answer: the text box's own letters, until one comes */
    private void late(int n) {
        if (inFlight != n || ended) return;
        inFlight = -1;
        failed = true;
        covering();
        ask();
    }

    void answer(JSONObject a) {
        if (ended || !session.equals(a.optString("session"))) return;
        int n = a.optInt("seq");
        // (letters come only once: also from an answer that is too late)
        JSONObject sh = a.optJSONObject("shapes");
        for (java.util.Iterator<String> it = sh == null ? java.util.Collections.<String>emptyIterator() : sh.keys(); it.hasNext();) {
            String k = it.next();
            JSONObject v = sh.optJSONObject(k);
            if (v == null) continue;
            double size = v.optDouble("size", 1);
            JSONArray strokes = v.optJSONArray("strokes");
            Path all = new Path();
            for (int i = 0; strokes != null && i < strokes.length(); i++) {
                double[] p = numbers(strokes.optJSONArray(i));
                if (p.length >= 3) all.addPath(EdObj.toPath(com.ponpaul.orbit.nativeplugin.ink.Ink.outline(p, "ballpoint", size, false, true)));
            }
            shapes.put(Integer.parseInt(k), all);
        }
        String w = words.remove(n);
        if (w == null) return;
        if (inFlight == n) inFlight = -1;
        if (on) {
            Layout l = read(a, w);
            // no handwriting, or its page is gone
            if (l == null) failed = true;
            else {
                layout = l;
                failed = false;
                old = null;
                changedAt = 0;
                gap = findGap(l);
            }
            covering();
            invalidate();
        }
        ask();
    }

    private static double[] numbers(JSONArray a) {
        double[] d = new double[a == null ? 0 : a.length()];
        for (int i = 0; i < d.length; i++) d[i] = a.optDouble(i);
        return d;
    }

    private static Layout read(JSONObject a, String w) {
        if (!a.optBoolean("ok")) return null;
        double[] c = numbers(a.optJSONArray("carets"));
        if (c.length != (w.length() + 1) * 2) return null;
        Layout l = new Layout();
        l.words = w;
        l.first = a.optDouble("first", 0);
        l.lineHeight = a.optDouble("lineHeight", 26);
        l.size = a.optDouble("size", 20);
        l.caretLine = new int[w.length() + 1];
        l.caretX = new double[w.length() + 1];
        for (int i = 0; i <= w.length(); i++) { l.caretLine[i] = (int) c[i * 2]; l.caretX[i] = c[i * 2 + 1]; }
        JSONArray letters = a.optJSONArray("letters");
        for (int i = 0; letters != null && i < letters.length(); i++) {
            double[] q = numbers(letters.optJSONArray(i));
            if (q.length != 6) continue;
            Letter t = new Letter();
            t.at = (int) q[0]; t.end = (int) q[1]; t.line = (int) q[2]; t.x = q[3]; t.y = q[4]; t.shape = (int) q[5];
            l.letters.add(t);
        }
        JSONArray texts = a.optJSONArray("texts");
        for (int i = 0; texts != null && i < texts.length(); i++) {
            JSONObject o = texts.optJSONObject(i);
            if (o == null) continue;
            Plain p = new Plain();
            p.at = o.optInt("at"); p.end = o.optInt("end"); p.line = o.optInt("line"); p.x = o.optDouble("x"); p.y = o.optDouble("y");
            p.width = o.optDouble("width"); p.size = o.optDouble("size", 20); p.text = o.optString("text");
            l.plain.add(p);
        }
        l.lineEnds = numbers(a.optJSONArray("lineEnds"));
        return l;
    }

    // MARK: letters and their marks

    private static boolean mark(char c) {
        int t = Character.getType(c);
        return t == Character.NON_SPACING_MARK || t == Character.COMBINING_SPACING_MARK || t == Character.ENCLOSING_MARK || Character.isLowSurrogate(c) || c == 'ำ';
    }
    /** the start of the letter unit i belongs to */
    static int start(String t, int i) {
        while (i > 0 && i < t.length() && mark(t.charAt(i))) i--;
        return i;
    }

    private Gap findGap(Layout l) {
        String o = l.words;
        Gap g = new Gap();
        if (o.equals(text)) {
            g.from = g.oldEnd = g.newEnd = o.length();
            g.line = l.caretLine[o.length()];
            return g;
        }
        int most = Math.min(o.length(), text.length()), p = 0, q = 0;
        while (p < most && o.charAt(p) == text.charAt(p)) p++;
        while (q < most - p && o.charAt(o.length() - 1 - q) == text.charAt(text.length() - 1 - q)) q++;
        int oldEnd = o.length() - q;
        boolean shown = ended || (changedAt > 0 && SystemClock.uptimeMillis() - changedAt >= GRACE - 4) || failed;
        if (shown) {
            // a vowel or tone mark never stands without its letter
            if (p < text.length()) p = Math.min(p, start(text, p));
            for (Letter x : l.letters) if (x.at < p && p < x.end) p = x.at;
            for (Letter x : l.letters) if (x.at < oldEnd && oldEnd < x.end) oldEnd = x.end;
        }
        g.from = p;
        g.oldEnd = oldEnd;
        g.newEnd = Math.max(p, text.length() - (o.length() - oldEnd));
        g.line = l.caretLine[p];
        g.shown = shown;
        if (l.caretLine[oldEnd] == g.line) g.dx = l.caretX[p] - l.caretX[oldEnd];
        if (shown) {
            g.words = text.substring(p, Math.min(text.length(), g.newEnd));
            if (g.words.indexOf('\n') < 0) g.dx += width(g.words, l.size);
        }
        return g;
    }

    private double width(String t, double size) {
        if (t.isEmpty()) return 0;
        plain.setTypeface(Typeface.DEFAULT);
        plain.setTextSize((float) (size * 0.92) * 4);
        return plain.measureText(t) / 4;
    }

    // MARK: places (line and x, in page points from the box's corner)

    private double[] spot(int i) {
        Layout l = layout;
        if (!covers() || l == null || i < 0 || i > text.length()) return null;
        if (l.words.equals(text) || i <= gap.from) return i < l.caretX.length ? new double[] {l.caretLine[i], l.caretX[i]} : null;
        boolean broken = gap.shown && gap.words.indexOf('\n') >= 0;
        if (i > gap.newEnd || (i == gap.newEnd && !broken)) {
            int k = i - gap.newEnd + gap.oldEnd;
            if (k < 0 || k >= l.caretX.length) return null;
            return new double[] {l.caretLine[k], l.caretX[k] + (l.caretLine[k] == gap.line ? gap.dx : 0)};
        }
        if (!gap.shown) return new double[] {l.caretLine[gap.from], l.caretX[gap.from]};
        String[] parts = gap.words.substring(0, Math.max(0, Math.min(gap.words.length(), i - gap.from))).split("\n", -1);
        double x0 = parts.length > 1 ? l.caretX[0] : l.caretX[gap.from];
        return new double[] {gap.line + parts.length - 1, x0 + width(parts[parts.length - 1], l.size)};
    }

    /** a caret's or selection's rectangle, from the box's corner in page points */
    private RectF rect(int line, double x0, double x1) {
        Layout l = layout;
        double top = l.first + line * l.lineHeight - l.size * 0.95;
        return new RectF((float) x0, (float) top, (float) Math.max(x0, x1), (float) (top + l.size * 1.25));
    }
    RectF caret(int i) {
        double[] c = spot(i);
        return c == null ? null : rect((int) c[0], c[1], c[1]);
    }

    /** the place in the words nearest to a point (page points from the box's corner); -1: the text box decides */
    int closest(double x, double y) {
        Layout l = layout;
        if (!covers() || l == null) return -1;
        int line = (int) Math.round((y - l.first + l.size * 0.3) / Math.max(1, l.lineHeight));
        line = Math.max(0, Math.min(l.lineEnds.length - 1, line));
        int best = -1;
        double off = Double.MAX_VALUE;
        for (int i = 0; i <= text.length(); i++) {
            double[] c = spot(i);
            if (c == null || (int) c[0] != line) continue;
            double d = Math.abs(c[1] - x);
            if (d <= off) { off = d; best = i; }
        }
        // never between a letter and its own vowel or tone mark
        if (best > 0 && best < text.length() && start(text, best) != best) { best++; while (best < text.length() && mark(text.charAt(best))) best++; }
        return best;
    }

    void selection(int a, int b, int colour) {
        boolean moved = a != selA || b != selB;
        selA = a;
        selB = b;
        mark.setColor(colour);
        if (moved) movedAt = SystemClock.uptimeMillis();
        invalidate();
    }

    // MARK: drawing

    /** pixels per page point */
    float k = 1;

    @Override protected void onDraw(Canvas c) {
        if (!covers()) return;
        c.save();
        c.scale(k, k);
        Layout l = layout;
        if (old != null) {
            for (EdObj o : old) {
                if (!o.isStroke() || o.path() == null) continue;
                c.save();
                c.translate((float) (o.x - originX), (float) (o.y - originY));
                if (o.rot != 0) c.rotate((float) o.rot, (float) o.w / 2, (float) o.h / 2);
                Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
                p.setColor(NotebookView.parseColor(Shapes.tone(o.color, s.cfg.invert), 1));
                c.drawPath(o.path(), p);
                c.restore();
            }
        }
        if (l != null) {
            gap = findGap(l);
            Gap g = gap;
            boolean same = l.words.equals(text);
            if (!ended && selB > selA) selectionRects(c, selA, selB);
            for (Letter x : l.letters) {
                boolean after = x.at >= g.oldEnd;
                if (!same && !after && !(g.shown ? x.end <= g.from : x.at < g.from)) continue;
                Path p = shapes.get(x.shape);
                if (p == null) continue;
                c.save();
                c.translate((float) (x.x + (!same && after && x.line == g.line ? g.dx : 0)), (float) x.y);
                c.drawPath(p, ink);
                c.restore();
            }
            for (Plain t : l.plain) {
                boolean after = t.at >= g.oldEnd;
                if (same) words(c, t.text, t.x, t.y, t.size);
                else if (after || t.end <= g.from) words(c, t.text, t.x + (after && t.line == g.line ? g.dx : 0), t.y, t.size);
                else {
                    // changed inside: what's left before and after
                    if (t.at < g.from) words(c, t.text.substring(0, Math.min(t.text.length(), g.from - t.at)), t.x, t.y, t.size);
                    if (t.end > g.oldEnd && g.oldEnd - t.at < t.text.length())
                        words(c, t.text.substring(Math.max(0, g.oldEnd - t.at)), l.caretX[g.oldEnd] + (l.caretLine[g.oldEnd] == g.line ? g.dx : 0), t.y, t.size);
                }
            }
            if (!same && g.shown) {
                double x = l.caretX[g.from];
                String[] parts = g.words.split("\n", -1);
                for (int i = 0; i < parts.length; i++) {
                    if (i > 0) x = l.caretX[0];
                    words(c, parts[i], x, l.first + (g.line + i) * l.lineHeight, l.size);
                }
            }
            if (!ended && caretOn && selA == selB) {
                RectF r = caret(selA);
                long since = SystemClock.uptimeMillis() - movedAt;
                if (r != null && (since % 1100 < 600)) {
                    mark.setAlpha(255);
                    c.drawRect(r.left - 1 / k * 1.5f, r.top, r.left + 1 / k * 1.5f, r.bottom, mark);
                }
                postInvalidateDelayed(120);
            }
        }
        c.restore();
    }
    private void selectionRects(Canvas c, int a, int b) {
        double[] p = spot(a), q = spot(b);
        if (p == null || q == null) return;
        for (int line = (int) p[0]; line <= (int) Math.max(p[0], q[0]); line++) {
            double x0 = line == (int) p[0] ? p[1] : layout.caretX[0];
            double x1 = line == (int) q[0] ? q[1] : line < layout.lineEnds.length ? Math.max(layout.lineEnds[line], x0 + 4) : x0 + 4;
            Paint h = new Paint();
            h.setColor((mark.getColor() & 0x00ffffff) | 0x40000000);
            c.drawRect(rect(line, x0, x1), h);
        }
    }
    private void words(Canvas c, String t, double x, double y, double size) {
        if (t.isEmpty()) return;
        plain.setTypeface(Typeface.DEFAULT);
        plain.setTextSize((float) (size * 0.92));
        c.drawText(t, (float) x, (float) y, plain);
    }

    void caretShown(boolean v) { caretOn = v; invalidate(); }

    /** where it sits: the box's corner on screen, turned with the box */
    void place(float left, float top, double rot, float scale, double width) {
        k = scale;
        FrameLayout.LayoutParams lp = (FrameLayout.LayoutParams) getLayoutParams();
        // (the ink may reach a little above and past the box: a ruled line)
        lp.width = (int) Math.ceil((width + 40) * scale);
        lp.height = (int) Math.ceil(Math.max(tall() + 40, 200) * scale);
        lp.gravity = android.view.Gravity.TOP | android.view.Gravity.LEFT;
        lp.leftMargin = Math.round(left);
        lp.topMargin = Math.round(top);
        setPivotX(0);
        setPivotY(0);
        setRotation((float) rot);
        setLayoutParams(lp);
        invalidate();
    }

    /** the last words, all of them drawn; nothing moves after this */
    void finish(String typed) {
        if (ended) return;
        text = typed;
        ended = true;
        invalidate();
    }

    // MARK: tests

    /** every letter is where the web app put it (nothing waits) */
    boolean settled() { return layout != null && layout.words.equals(text); }
    int letters() { return layout == null ? 0 : layout.letters.size(); }
}
