package com.ponpaul.orbit.nativeplugin.editor;

import android.animation.ValueAnimator;
import android.annotation.SuppressLint;
import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.Rect;
import android.graphics.RectF;
import android.graphics.Typeface;
import android.os.SystemClock;
import android.text.SpannableStringBuilder;
import android.text.Spanned;
import android.text.style.ForegroundColorSpan;
import android.text.style.TypefaceSpan;
import android.view.Gravity;
import android.view.HapticFeedbackConstants;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewGroup;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;
import java.io.InputStream;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.Locale;
import java.util.Set;
import java.util.function.BooleanSupplier;
import java.util.function.Supplier;
import org.json.JSONArray;
import org.json.JSONObject;

/** The walkthrough inside a notebook (Shell/ShellWalk.swift): the page goes dark, the button that matters lights up,
 *  a card says what it is, and you tap the real button or Next. What the steps are is in WalkSteps.java; the words are
 *  in assets/samut-walk.json, which the web pages read too. */
@SuppressLint("ViewConstructor")
final class Walk extends FrameLayout {
    static final class Step {
        final String id;
        /** the thing to light, in the editor's own points; null: it isn't on screen (now) */
        Supplier<RectF> find = () -> null;
        /** the person did it: on to the next step. null: only something to read (Next) */
        BooleanSupplier done;
        Runnable before, act;
        BooleanSupplier skip;
        /** no light, a card in the middle */
        boolean plain;
        /** worth waiting for; others are passed over when they aren't there */
        boolean patient;
        String nextWord;
        Step(String id) { this.id = id; }
    }

    // MARK: words

    /** (tests) this language, whatever the phone's is */
    static Boolean pretendThai;
    static boolean thai() { return pretendThai != null ? pretendThai : "th".equals(Locale.getDefault().getLanguage()); }
    private static JSONObject words;
    static JSONObject words(Context c) {
        if (words == null) {
            try (InputStream in = c.getAssets().open("samut-walk.json")) {
                java.io.ByteArrayOutputStream o = new java.io.ByteArrayOutputStream();
                byte[] b = new byte[4096];
                for (int n; (n = in.read(b)) > 0; ) o.write(b, 0, n);
                words = new JSONObject(o.toString("UTF-8"));
            } catch (Exception e) {
                words = new JSONObject();
            }
        }
        return words;
    }
    private static String pick(JSONArray two) { return two == null ? "" : two.optString(thai() ? 1 : 0); }
    static String ui(Context c, String key) { JSONObject u = words(c).optJSONObject("ui"); return u == null ? "" : pick(u.optJSONArray(key)); }
    static String tourTitle(Context c, String id) {
        JSONArray t = words(c).optJSONArray("tours");
        for (int i = 0; t != null && i < t.length(); i++) if (t.optJSONObject(i).optString("id").equals(id)) return pick(t.optJSONObject(i).optJSONArray("title"));
        return id;
    }
    /** the tours about writing and its tools: ⋯ › Show me how */
    static final String[][] IN_NOTEBOOK = {{"editor", "pencil"}, {"pens", "palette"}, {"tools", "sliders-horizontal"}, {"tape", "bandage"}, {"handwrite", "signature"}, {"notefocus", "scan"}, {"calculator", "calculator"}};

    private String word(String stepId, String which) {
        JSONObject all = words(getContext()).optJSONObject("steps"), one = all == null ? null : all.optJSONObject(stepId);
        if (one == null) return "";
        // (a phone's own words, where writing is with the finger)
        String s = pick(which.equals("body") && s().ui.phone() && one.has("phone") ? one.optJSONArray("phone") : one.optJSONArray(which));
        return s.replace("{device}", ui(getContext(), s().ui.phone() ? "phone" : "tablet"));
    }

    // MARK: starting and stopping

    private final EditorScreen s;
    final String tour;
    private final List<Step> steps;
    private final int offset, total;
    /** the notebook to go back to afterwards */
    private final String back;
    /** the person has written their letters */
    final boolean hands;
    private int index = -1;
    private RectF hole;
    private long since, fetched;
    private boolean advancing, over;
    /** (tests) steps shown with their light on, and steps passed because the thing wasn't there */
    final List<String> lit = new ArrayList<>(), passed = new ArrayList<>();

    private final LinearLayout card;
    private final TextView heading, body, hint, skip, next;
    private final View progress;
    private float done01;
    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private ValueAnimator beat;
    private float ringWidth = 3.5f;

    private EditorScreen s() { return s; }
    Step step() { return index >= 0 && index < steps.size() ? steps.get(index) : null; }

    /** run a tour over this notebook */
    static Walk start(EditorScreen s, String tour, int offset, int total, String back, boolean hands) {
        stop(s);
        closeOffer(s);
        Walk w = new Walk(s, tour, offset, total, back, hands);
        s.walk = w;
        s.addView(w, new FrameLayout.LayoutParams(-1, -1));
        // over popups and the calculator
        w.setElevation(s.ui.px(60));
        w.setOutlineProvider(null);
        w.go();
        w.post(w.tick);
        return w;
    }
    static void stop(EditorScreen s) {
        Walk w = s.walk;
        if (w == null) return;
        w.over = true;
        w.removeCallbacks(w.tick);
        if (w.beat != null) w.beat.cancel();
        s.walk = null;
        s.removeView(w);
    }

    private Walk(EditorScreen s, String tour, int offset, int total, String back, boolean hands) {
        super(s.getContext());
        this.s = s;
        this.tour = tour;
        this.back = back;
        this.hands = hands;
        steps = WalkSteps.of(s, tour, this);
        this.offset = offset;
        this.total = total > 0 ? total : steps.size();
        setWillNotDraw(false);
        setClipChildren(false);
        Ui ui = s.ui;
        boolean dark = ui.dark;
        card = ui.col();
        card.setBackground(ui.round(dark ? Color.rgb(41, 41, 41) : Color.rgb(252, 251, 247), 22, false));
        card.setElevation(ui.px(12));
        card.setClickable(true);
        card.setContentDescription("walk-card");
        card.setPadding(ui.px(20), ui.px(18), ui.px(20), ui.px(12));
        progress = ui.drawn(c -> {
            Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
            p.setColor(dark ? Color.rgb(77, 77, 77) : Color.rgb(224, 224, 224));
            c.drawRoundRect(0, 0, Ui.vw, Ui.vh, Ui.vh / 2f, Ui.vh / 2f, p);
            p.setColor(ui.accent);
            c.drawRoundRect(0, 0, Ui.vw * done01, Ui.vh, Ui.vh / 2f, Ui.vh / 2f, p);
        });
        card.addView(progress, ui.size(-1, 4));
        int strong = dark ? Color.rgb(245, 245, 245) : Color.rgb(33, 33, 33);
        heading = ui.text("", 20, strong);
        heading.setTypeface(Typeface.DEFAULT_BOLD);
        card.addView(heading, ui.m(ui.size(-1, -2), 0, 14, 0, 0));
        body = ui.text("", 16, dark ? Color.rgb(199, 199, 199) : Color.rgb(84, 84, 84));
        body.setLineSpacing(ui.px(3), 1);
        card.addView(body, ui.m(ui.size(-1, -2), 0, 6, 0, 0));
        LinearLayout row = ui.row();
        skip = ui.text("", 15, ui.soft);
        skip.setGravity(Gravity.CENTER_VERTICAL);
        skip.setMinHeight(ui.px(48));
        skip.setContentDescription("walk-skip");
        skip.setOnClickListener(v -> leave());
        row.addView(skip, ui.size(-2, 48));
        row.addView(new View(getContext()), ui.grow(1));
        hint = ui.text("", 15, ui.accent);
        hint.setTypeface(Ui.MEDIUM);
        hint.setSingleLine(true);
        row.addView(hint, ui.m(ui.size(-2, -2), 8, 0, 12, 0));
        FrameLayout nb = new FrameLayout(getContext());
        next = ui.text("", 15, ui.onAccent);
        next.setTypeface(Ui.MEDIUM);
        next.setGravity(Gravity.CENTER);
        next.setSingleLine(true);
        next.setPadding(ui.px(18), 0, ui.px(18), 0);
        nb.addView(next, new FrameLayout.LayoutParams(-2, ui.px(38), Gravity.CENTER));
        // (a 48dp target around the capsule)
        nb.setContentDescription("walk-next");
        nb.setOnClickListener(v -> tappedNext());
        row.addView(nb, ui.size(-2, 48));
        card.addView(row, ui.m(ui.size(-1, -2), 0, 10, 0, 0));
        addView(card, new LayoutParams(ui.px(340), -2, Gravity.TOP | Gravity.LEFT));
        card.setVisibility(INVISIBLE);
    }

    private final Runnable tick = new Runnable() {
        @Override public void run() {
            if (over || !s.isOpen()) return;
            look();
            if (!over) postDelayed(this, 120);
        }
    };

    private void go() {
        advancing = false;
        index++;
        while (index < steps.size() && steps.get(index).skip != null && steps.get(index).skip.getAsBoolean()) { passed.add(steps.get(index).id); index++; }
        Step st = step();
        if (st == null) { finish(); return; }
        since = SystemClock.uptimeMillis();
        hole = null;
        if (st.before != null) st.before.run();
        draw(st);
        place();
        sendAccessibilityEvent(android.view.accessibility.AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED);
        if (EditorSelfTest.on && EditorSelfTest.ran) proof(st, index);
    }
    /** the self-test only: a picture of each step, then Next (see selfTestProof.tsx, "walk") */
    private void proof(Step st, int at) {
        postDelayed(() -> {
            if (over || index != at) return;
            EditorSelfTest.log("snap walk-" + tour + "-" + st.id);
            EditorSelfTest.log("walk step " + tour + " " + st.id + (st.plain ? " card" : hole != null ? " lit" : " nothing lit"));
            postDelayed(() -> { if (!over && index == at) tappedNext(); }, 1600);
        }, 1000);
    }

    private void finish() { end("done"); }
    /** Skip tour, or Back */
    void leave() { end("left"); }
    private void end(String how) {
        if (over) return;
        String to = back;
        EditorScreen screen = s;
        stop(screen);
        screen.cmd("walk", "event", how, "tour", tour);
        if (to != null && !to.isEmpty() && !to.equals(screen.cfg.docId)) screen.close("open:" + to);
    }

    void tappedNext() {
        Step st = step();
        if (st == null || advancing) return;
        // passed by: what the next steps need is done for you
        if (st.done != null && !st.done.getAsBoolean() && st.act != null) st.act.run();
        if (!over && s.isOpen()) go();
    }

    private void look() {
        Step st = step();
        if (st == null || advancing) return;
        if (st.done != null && st.done.getAsBoolean()) { well(); return; }
        RectF r = st.plain ? null : st.find.get();
        if (r != null) {
            float m = s.ui.px(3);
            RectF big = new RectF(r.left - s.ui.px(7), r.top - s.ui.px(6), r.right + s.ui.px(7), r.bottom + s.ui.px(6));
            if (getWidth() > 0 && !big.intersect(m, m, getWidth() - m, getHeight() - m)) big = null;
            if (big != null && hole != null && Math.abs(hole.left - big.left) < 1 && Math.abs(hole.top - big.top) < 1 && Math.abs(hole.width() - big.width()) < 1 && Math.abs(hole.height() - big.height()) < 1) { place(); return; }
            if (hole == null && big != null) lit.add(st.id);
            hole = big;
            place();
        } else if (hole != null) {
            hole = null;
            place();
        } else if (!st.plain && !st.patient && SystemClock.uptimeMillis() - since > 2500) {
            // it isn't on this screen (a narrow window, a tool you took off the toolbar): on without it
            passed.add(st.id);
            go();
        } else place();
    }

    /** done: a short "yes", then on */
    private void well() {
        advancing = true;
        performHapticFeedback(HapticFeedbackConstants.CONTEXT_CLICK);
        hint.setText("✓ " + ui(getContext(), "nice"));
        hint.setTextColor(Color.rgb(52, 199, 89));
        hint.setVisibility(VISIBLE);
        postDelayed(() -> { if (!over && s.isOpen()) go(); }, 550);
    }

    // MARK: drawing

    private void draw(Step st) {
        Ui ui = s.ui;
        done01 = Math.min(1f, (offset + index + 1f) / Math.max(1, total));
        progress.invalidate();
        heading.setText(word(st.id, "title"));
        body.setText(bold(word(st.id, "body"), heading.getCurrentTextColor()));
        boolean doing = st.done != null;
        hint.setText("☝ " + ui(getContext(), "yourTurn"));
        hint.setTextColor(ui.accent);
        hint.setVisibility(doing ? VISIBLE : GONE);
        boolean last = offset + index == total - 1;
        next.setText(st.nextWord != null ? st.nextWord : ui(getContext(), last ? "done" : "next"));
        // something to do: Next steps back, the lit button is what to tap
        next.setBackground(ui.ripple(ui.round(doing ? ui.fill : ui.accent, 19, false), 19));
        next.setTextColor(doing ? heading.getCurrentTextColor() : ui.onAccent);
        skip.setText(ui(getContext(), st.plain && offset + index == 0 ? "notNow" : "skip"));
        skip.setVisibility(last ? INVISIBLE : VISIBLE);
    }

    /** **words** in bold, the rest plain */
    static CharSequence bold(String text, int ink) {
        SpannableStringBuilder out = new SpannableStringBuilder();
        String[] parts = text.split("\\*\\*", -1);
        for (int i = 0; i < parts.length; i++) {
            int a = out.length();
            out.append(parts[i]);
            if (i % 2 == 1) {
                out.setSpan(new TypefaceSpan("sans-serif-medium"), a, out.length(), Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
                out.setSpan(new ForegroundColorSpan(ink), a, out.length(), Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
            }
        }
        return out;
    }

    /** the card beside the light, never over it when there's room */
    private void place() {
        Step st = step();
        int W = getWidth(), H = getHeight();
        if (st == null || W == 0) return;
        Ui ui = s.ui;
        int g = ui.px(14);
        Rect safe = new Rect(g + s.leftInsetPx, Math.max(g, s.topInsetPx + ui.px(6)), W - g - s.rightInsetPx, H - Math.max(g, s.keyboardOrNav()) - ui.px(8));
        int w = Math.min(ui.px(384), safe.width());
        card.measure(MeasureSpec.makeMeasureSpec(w, MeasureSpec.EXACTLY), MeasureSpec.makeMeasureSpec(safe.height(), MeasureSpec.AT_MOST));
        int h = card.getMeasuredHeight(), x, y;
        int gap = ui.px(16);
        RectF o = hole;
        if (st.plain) { x = safe.centerX() - w / 2; y = safe.centerY() - h / 2; }
        else if (o == null) { x = safe.centerX() - w / 2; y = safe.bottom - h; }
        else if (o.bottom + gap + h <= safe.bottom) { x = (int) o.centerX() - w / 2; y = (int) o.bottom + gap; }
        else if (o.top - gap - h >= safe.top) { x = (int) o.centerX() - w / 2; y = (int) o.top - gap - h; }
        else if (o.right + gap + w <= safe.right) { x = (int) o.right + gap; y = (int) o.centerY() - h / 2; }
        else if (o.left - gap - w >= safe.left) { x = (int) o.left - gap - w; y = (int) o.centerY() - h / 2; }
        // something big is lit: at the end with more room
        else { x = (int) o.centerX() - w / 2; y = o.top - safe.top > safe.bottom - o.bottom ? safe.top : safe.bottom - h; }
        x = Math.max(safe.left, Math.min(x, safe.right - w));
        y = Math.max(safe.top, Math.min(y, safe.bottom - h));
        LayoutParams p = (LayoutParams) card.getLayoutParams();
        if (p.width != w || p.leftMargin != x || p.topMargin != y) {
            p.width = w; p.leftMargin = x; p.topMargin = y;
            card.setLayoutParams(p);
        }
        card.setVisibility(VISIBLE);
        if (o != null && beat == null && ValueAnimator.areAnimatorsEnabled()) {
            beat = ValueAnimator.ofFloat(3f, 6.5f);
            beat.setDuration(750);
            beat.setRepeatMode(ValueAnimator.REVERSE);
            beat.setRepeatCount(ValueAnimator.INFINITE);
            beat.addUpdateListener(a -> { ringWidth = (float) a.getAnimatedValue(); invalidate(); });
            beat.start();
        }
        invalidate();
    }

    @Override protected void onDraw(Canvas c) {
        Step st = step();
        // (nothing lit: the page is free to use, so nobody is ever stuck behind the dark)
        if (st == null || hole == null && !st.plain) return;
        Path p = new Path();
        p.setFillType(Path.FillType.EVEN_ODD);
        p.addRect(0, 0, getWidth(), getHeight(), Path.Direction.CW);
        float round = hole == null ? 0 : Math.min(s.ui.px(16), hole.height() / 2);
        if (hole != null) p.addRoundRect(hole, round, round, Path.Direction.CW);
        paint.setStyle(Paint.Style.FILL);
        paint.setColor(Color.argb(143, 26, 20, 15));
        c.drawPath(p, paint);
        if (hole != null) {
            paint.setStyle(Paint.Style.STROKE);
            paint.setStrokeWidth(ringWidth * s.ui.dp);
            paint.setColor(s.ui.accent);
            c.drawRoundRect(hole, round, round, paint);
        }
    }

    /** your turn: the lit part works as always. Something to read: only the card answers */
    @Override public boolean dispatchTouchEvent(MotionEvent e) {
        if (e.getActionMasked() == MotionEvent.ACTION_DOWN) {
            float x = e.getX(), y = e.getY();
            Step st = step();
            boolean onCard = x >= card.getLeft() && x <= card.getRight() && y >= card.getTop() && y <= card.getBottom();
            if (!onCard) {
                if (st == null) return false;
                if (!st.plain && (hole == null || hole.contains(x, y) && st.done != null)) return false;
                // tapped in the dark: the card nods
                card.animate().cancel();
                card.setScaleX(0.97f); card.setScaleY(0.97f);
                card.animate().scaleX(1).scaleY(1).setDuration(180).start();
                return true;
            }
        }
        super.dispatchTouchEvent(e);
        return true;
    }
    @Override public boolean onHoverEvent(MotionEvent e) { return false; }

    // MARK: finding things on the page

    private View look(View v, String key) {
        if (v == s.walk || v == s.walkOffer || v.getVisibility() != VISIBLE || v.getAlpha() < 0.05f) return null;
        if (v instanceof ViewGroup) {
            ViewGroup g = (ViewGroup) v;
            for (int i = g.getChildCount() - 1; i >= 0; i--) { View f = look(g.getChildAt(i), key); if (f != null) return f; }
        }
        if (key.startsWith("text:")) return v instanceof TextView && key.substring(5).contentEquals(((TextView) v).getText()) ? v : null;
        CharSequence d = v.getContentDescription();
        if (d == null || v.getWidth() <= 1 || v.getHeight() <= 1) return null;
        String l = d.toString();
        return l.equals(key) || l.startsWith(key + " (") || key.endsWith("*") && l.startsWith(key.substring(0, key.length() - 1)) ? v : null;
    }
    /** the view with these words for TalkBack (or "text:…", or "tool:…"), the one in front first */
    View view(String key) {
        if (key.startsWith("tool:")) {
            View t = s.bar.mini ? null : s.bar.findViewWithTag(key.substring(5));
            return t != null && t.getVisibility() == VISIBLE ? t : null;
        }
        return look(s, key);
    }

    /** the part of a view you can see, in the editor's points */
    RectF rect(View v) {
        if (v == null || !v.isAttachedToWindow() || !v.isShown()) return null;
        Rect r = new Rect();
        if (!v.getGlobalVisibleRect(r)) return null;
        int[] me = new int[2];
        s.getLocationInWindow(me);
        Rect root = new Rect();
        s.getGlobalVisibleRect(root);
        r.offset(-root.left, -root.top);
        return r.width() < s.ui.px(8) || r.height() < s.ui.px(8) ? null : new RectF(r);
    }

    /** it's there, but scrolled away (a small screen): bring it back, now and then */
    RectF shown(View v) {
        if (v == null) return null;
        RectF r = rect(v);
        if (r == null || r.width() < v.getWidth() * 0.7f || r.height() < Math.min(v.getHeight(), s.ui.px(400)) * 0.7f) bring(v);
        return r;
    }
    void bring(View v) {
        if (v == null || SystemClock.uptimeMillis() - fetched < 800) return;
        fetched = SystemClock.uptimeMillis();
        int w = s.ui.px(40), h = s.ui.px(90);
        v.requestRectangleOnScreen(new Rect(-w, -h, v.getWidth() + w, v.getHeight() + h), true);
    }

    /** the first of these that is on screen */
    Supplier<RectF> at(String... keys) {
        return () -> {
            for (String k : keys) { View v = view(k); if (v != null) return shown(v); }
            return null;
        };
    }
    /** several things lit together */
    Supplier<RectF> all(String... keys) {
        return () -> {
            RectF u = null;
            for (String k : keys) {
                RectF r = shown(view(k));
                if (r == null) continue;
                if (u == null) u = r; else u.union(r);
            }
            return u;
        };
    }

    // MARK: offering a tour, and what the web app says

    /** { run, offset, total, back, hands } runs a tour; { fresh, offered, seen } is what was offered before;
     *  { goto } opens the practice notebook */
    static void message(EditorScreen s, JSONObject m) {
        if (m.has("goto")) { s.close("open:" + m.optString("goto")); return; }
        if (m.has("fresh")) {
            s.walkFresh = m.optBoolean("fresh");
            s.walkOffered = names(m.optJSONArray("offered"));
            s.walkOffered.addAll(names(m.optJSONArray("seen")));
            if (!m.has("run")) arrived(s, "editor");
        }
        String run = m.optString("run");
        if (!run.isEmpty()) start(s, run, m.optInt("offset"), m.optInt("total"), m.optString("back", ""), m.optBoolean("hands"));
    }
    private static Set<String> names(JSONArray a) {
        Set<String> n = new HashSet<>();
        for (int i = 0; a != null && i < a.length(); i++) n.add(a.optString(i));
        return n;
    }

    static boolean practice(EditorScreen s) {
        JSONObject u = words(s.getContext()).optJSONObject("ui");
        JSONArray p = u == null ? null : u.optJSONArray("practice");
        return p != null && (p.optString(0).equals(s.cfg.title) || p.optString(1).equals(s.cfg.title));
    }

    /** a tour picked here (⋯ › Show me how, or "Show me"): Writing runs where you are, the others in the practice
     *  notebook, which the web app opens (and you come back afterwards) */
    static void request(EditorScreen s, String id) {
        closeOffer(s);
        s.ui.closeAll();
        if (practice(s) || id.equals("editor")) s.cmd("walk", "event", "start", "tour", id);
        else s.cmd("walk", "event", "practice", "tour", id, "back", s.cfg.docId);
    }

    static void menu(EditorScreen s, View at) {
        List<Ui.Item> l = new ArrayList<>();
        for (String[] t : IN_NOTEBOOK) l.add(new Ui.Item(t[1], tourTitle(s.getContext(), t[0]), () -> request(s, t[0])));
        s.ui.menu(at, ui(s.getContext(), "showMeHow"), l, 300);
    }

    /** something was opened for the first time: someone new is offered its small tour, once */
    static void arrived(EditorScreen s, String id) {
        if (!s.walkFresh || s.walk != null || s.cfg.board || s.walkOffered.contains(id)) return;
        s.postDelayed(() -> {
            if (!s.isOpen() || s.walk != null || s.walkOffered.contains(id)) return;
            s.walkOffered.add(id);
            s.cmd("walk", "event", "offered", "tour", id);
            offer(s, id);
        }, 1200);
    }

    static void closeOffer(EditorScreen s) {
        if (s.walkOffer != null) s.removeView(s.walkOffer);
        s.walkOffer = null;
    }

    /** "New here? See how Writing works", at the bottom */
    private static void offer(EditorScreen s, String id) {
        closeOffer(s);
        Ui ui = s.ui;
        Context c = s.getContext();
        LinearLayout r = ui.row();
        r.setBackground(ui.round(ui.dark ? Color.rgb(46, 46, 46) : Color.rgb(252, 251, 247), 26, true));
        r.setElevation(ui.px(40));
        r.setClickable(true);
        r.setPadding(ui.px(18), ui.px(2), ui.px(4), ui.px(2));
        TextView t = ui.text(ui(c, "offer").replace("{title}", tourTitle(c, id)), 14.5, ui.ink);
        t.setTypeface(Ui.MEDIUM);
        t.setMaxLines(2);
        r.addView(t, new LinearLayout.LayoutParams(0, -2, 1));
        TextView yes = ui.button(ui(c, "showMe"), true, () -> request(s, id));
        r.addView(yes, ui.m(ui.size(-2, 40), 10, 4, 2, 4));
        View no = ui.icon("x", ui(c, "noThanks"), 14, ui.soft, () -> closeOffer(s));
        r.addView(no, ui.size(44, 48));
        FrameLayout.LayoutParams p = new FrameLayout.LayoutParams(Math.min(ui.px(460), s.getWidth() - ui.px(28)), -2, Gravity.BOTTOM | Gravity.CENTER_HORIZONTAL);
        p.bottomMargin = s.keyboardOrNav() + ui.px(s.bar.side.equals("bottom") ? 130 : 18);
        s.addView(r, p);
        s.walkOffer = r;
        r.setTranslationY(ui.px(24));
        r.setAlpha(0);
        r.animate().translationY(0).alpha(1).setDuration(220).start();
        s.postDelayed(() -> { if (s.walkOffer == r) closeOffer(s); }, 14000);
    }
}
