package com.ponpaul.orbit.nativeplugin.editor;

import android.annotation.SuppressLint;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.text.Editable;
import android.text.InputType;
import android.text.Spannable;
import android.text.Spanned;
import android.text.TextWatcher;
import android.text.style.AbsoluteSizeSpan;
import android.text.style.CharacterStyle;
import android.text.style.ForegroundColorSpan;
import android.text.style.StyleSpan;
import android.text.style.UnderlineSpan;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.HorizontalScrollView;
import android.widget.LinearLayout;
import android.widget.TextView;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import org.json.JSONArray;
import org.json.JSONObject;

/** typing on the page, in place, with the format bar: font, size, bold, italic, underline, colours, alignment, lists,
 *  the box's fill — for the whole box, or only the words you've selected */
final class Typing {
    private final EditorScreen s;
    private final Ui ui;
    private Box et;
    private EdObj obj;
    private EdConfig.Page page;
    private boolean fresh, lists;
    private View bar;
    private float shown = 1;

    Typing(EditorScreen s) { this.s = s; ui = s.ui; }

    // MARK: My handwriting: the ink of the words as you type (LiveInk)
    private LiveInk live;
    private String liveKey = "";
    /** the text box's own letters are clear while the ink covers them */
    private static final class Clear extends CharacterStyle implements android.text.style.UpdateAppearance {
        @Override public void updateDrawState(android.text.TextPaint p) { p.setColor(Color.TRANSPARENT); p.setUnderlineText(false); p.bgColor = 0; }
    }
    LiveInk liveForTest() { return live; }
    String typedForTest() { return et == null ? null : et.getText().toString(); }
    void liveAnswer(JSONObject a) { if (live != null) { live.answer(a); liveLayout(); } }
    /** something changed (words, size, place, settings) or may have */
    void liveSync() {
        if (et == null || obj == null || live == null) return;
        boolean hand = !lists && s.hand.writes(obj);
        JSONObject cmd = null;
        String key = "", text = et.getText().toString();
        int colour = NotebookView.parseColor(Shapes.tone(d().optString("color", "#1d1d1f"), s.cfg.invert), 1);
        if (hand) try {
            HandInk.Look look = s.hand.liveLook(obj.id);
            cmd = s.hand.liveCommand(obj, text, look);
            key = s.hand.id() + "|" + obj.x + "|" + obj.y + "|" + obj.w + "|" + obj.rot + "|" + look.json() + "|" + d().optString("font") + d().optDouble("fontSize") + d().optString("align") + d().optBoolean("bold") + d().optBoolean("italic") + "|" + text;
        } catch (Exception e) { cmd = null; }
        live.sync(text, cmd, key, colour);
        live.selection(Math.max(0, et.getSelectionStart()), Math.max(0, et.getSelectionEnd()), ui.accent);
        liveCover();
    }
    /** the ink or the text box's own letters: always one of them */
    private void liveCover() {
        if (et == null || live == null) return;
        Editable e = et.getText();
        for (Clear c : e.getSpans(0, e.length(), Clear.class)) e.removeSpan(c);
        boolean covered = live.covers();
        if (covered) e.setSpan(new Clear(), 0, e.length(), Spanned.SPAN_INCLUSIVE_INCLUSIVE);
        // only one caret, and the selection drawn where the ink's letters are
        et.setCursorVisible(!covered);
        et.setHighlightColor(covered ? Color.TRANSPARENT : (ui.accent & 0x00ffffff) | 0x55000000);
        et.invalidate();
        liveLayout();
    }
    private void liveLayout() {
        if (et == null || live == null) return;
        float k = s.pages.scale();
        float[] at = s.pages.toScreen(page, obj.x, obj.y);
        live.place(at[0], at[1], obj.rot, k, obj.w);
        int min = (int) Math.round((live.covers() ? Math.max(live.tall(), 0) : 0) * k);
        if (!"sticky".equals(d().optString("variant")) && et.getMinHeight() != min) et.setMinHeight(min);
    }
    private float downX, downY;
    /** a tap goes where the ink's letter is, not where the hidden one would be */
    private boolean inkTap(android.view.MotionEvent e) {
        if (live == null || !live.covers()) return false;
        if (e.getActionMasked() == android.view.MotionEvent.ACTION_DOWN) { downX = e.getX(); downY = e.getY(); return false; }
        if (e.getActionMasked() != android.view.MotionEvent.ACTION_UP || e.getEventTime() - e.getDownTime() > 300 || Math.hypot(e.getX() - downX, e.getY() - downY) > ui.px(10)) return false;
        float k = s.pages.scale();
        int i = live.closest(e.getX() / k, e.getY() / k);
        if (i < 0) return false;
        int to = Math.min(i, et.length());
        et.post(() -> { if (et != null) { et.setSelection(to); ui.keyboard(et, true); } });
        return false;
    }
    boolean on() { return et != null; }
    /** a panel with its own field closed: back to typing here */
    void again() { if (et != null) ui.keyboard(et, true); }
    View barForTest() { return bar; }
    View boxForTest() { return et; }
    private JSONObject d() { return obj.data(); }
    private void put(String k, Object v) { try { obj.j.getJSONObject("data").put(k, v); } catch (Exception ignored) {} }

    @SuppressLint("ViewConstructor")
    private final class Box extends EditText {
        Box() { super(s.getContext()); }
        @Override protected void onSelectionChanged(int a, int b) {
            super.onSelectionChanged(a, b);
            if (et != this) return;
            post(Typing.this::fillBar);
            if (live != null) live.selection(Math.max(0, a), Math.max(0, b), ui.accent);
            inSight();
        }
        @SuppressLint("ClickableViewAccessibility")
        @Override public boolean onTouchEvent(android.view.MotionEvent e) {
            inkTap(e);
            return super.onTouchEvent(e);
        }
        @Override public boolean onKeyPreIme(int k, android.view.KeyEvent e) {
            if (k == android.view.KeyEvent.KEYCODE_ESCAPE && e.getAction() == android.view.KeyEvent.ACTION_DOWN) { finish(); return true; }
            return super.onKeyPreIme(k, e);
        }
        @Override public boolean onKeyDown(int k, android.view.KeyEvent e) {
            if (e.isCtrlPressed()) switch (k) {
                case android.view.KeyEvent.KEYCODE_B: style("bold"); return true;
                case android.view.KeyEvent.KEYCODE_I: style("italic"); return true;
                case android.view.KeyEvent.KEYCODE_U: style("underline"); return true;
                case android.view.KeyEvent.KEYCODE_ENTER: finish(); return true;
                default: break;
            }
            return super.onKeyDown(k, e);
        }
    }

    // MARK: a new box

    private static double boxWidth(String v) { switch (v) { case "heading": return 420; case "sticky": return 220; case "callout": return 340; case "checklist": return 320; default: return 320; } }
    private JSONObject fresh() throws Exception {
        JSONObject t = s.cfg.text, d = new JSONObject();
        String v = t.optString("variant", "text");
        double fs = t.optDouble("fontSize", 20);
        d.put("variant", v); d.put("text", ""); d.put("fontSize", v.equals("heading") ? Math.max(fs, 32) : fs); d.put("color", t.optString("color", "#1d1d1f"));
        d.put("fill", t.optString("fill", "")); d.put("align", t.optString("align", "left")); d.put("bold", v.equals("heading") || t.optBoolean("bold"));
        if (t.optBoolean("italic")) d.put("italic", true);
        if (t.optBoolean("underline")) d.put("underline", true);
        if (v.equals("sticky")) { d.put("color", "#1d1d1f"); d.put("fill", "#ffe680"); }
        if (v.equals("callout")) { d.put("color", "#1d1d1f"); d.put("fill", "#e6f0ff"); }
        if (v.equals("checklist")) d.put("items", new JSONArray());
        d.put("font", t.optString("font", "sans"));
        return d;
    }
    private EdObj box(EdConfig.Page p, double x, double y) throws Exception {
        JSONObject d = fresh();
        String v = d.optString("variant");
        double w = Math.min(boxWidth(v), p.w - 16), pad = TextDraw.pad(v);
        // near the right edge it starts further left, so there's room to type
        double left = Math.max(4, Math.min(x - pad, p.w - Math.min(w, 180) - 8));
        return s.item(p, "text", left, Math.max(0, y - d.optDouble("fontSize") * 0.65 - pad), Math.min(w, p.w - left - 4), TextDraw.height(d, w), d);
    }

    /** a whole text put on the page at once (dropped, pasted, inserted) */
    EdObj put(EdConfig.Page p, double x, double y, String text) {
        try {
            EdObj o = box(p, x, y);
            o.j.getJSONObject("data").put("variant", "text").put("text", text);
            o.w = Math.min(p.w - o.x - 8, Math.max(o.w, 320));
            o.h = TextDraw.height(o.data(), o.w);
            s.pages.place(java.util.Collections.singletonList(o), p);
            return o;
        } catch (Exception e) { return null; }
    }
    /** into the box being typed in, or a new one in the middle of the page */
    void insert(String text) {
        if (on()) { int a = Math.max(0, et.getSelectionStart()); et.getText().insert(a, text); return; }
        double[] at = new double[2];
        EdConfig.Page p = s.pages.centrePage(at);
        put(p, Math.max(30, at[0] - 120), at[1], text);
    }

    void start(EdConfig.Page p, double x, double y, EdObj existing) {
        finish();
        s.pages.clearSelection();
        try {
            fresh = existing == null;
            obj = fresh ? box(p, x, y) : existing.dup();
            obj.j.put("data", EdObj.shallow(obj.data()));
        } catch (Exception e) { return; }
        page = p;
        s.pages.hideId = obj.id;
        s.pages.all();
        lists = "checklist".equals(d().optString("variant"));
        et = new Box();
        et.setSingleLine(false);
        et.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_MULTI_LINE | InputType.TYPE_TEXT_FLAG_CAP_SENTENCES | InputType.TYPE_TEXT_FLAG_AUTO_CORRECT);
        et.setIncludeFontPadding(false);
        et.setGravity(Gravity.TOP | Gravity.START);
        et.setBreakStrategy(android.graphics.text.LineBreaker.BREAK_STRATEGY_SIMPLE);
        et.setHyphenationFrequency(android.text.Layout.HYPHENATION_FREQUENCY_NONE);
        if (android.os.Build.VERSION.SDK_INT >= 28) et.setFallbackLineSpacing(false);
        et.setContentDescription("Text box");
        String text = d().optString("text", "");
        if (lists) {
            StringBuilder b = new StringBuilder();
            JSONArray it = d().optJSONArray("items");
            for (int i = 0; it != null && i < it.length(); i++) b.append(i > 0 ? "\n" : "").append(it.optJSONObject(i).optString("text"));
            text = b.toString();
            et.setHint("One thing on each line");
        }
        et.setText(text);
        shown = s.pages.scale();
        dress();
        if (!lists) spansIn();
        et.addTextChangedListener(new TextWatcher() {
            private boolean mine;
            private int at = -1;
            @Override public void beforeTextChanged(CharSequence a, int b, int c, int e) {}
            private int typed = -1;
            @Override public void onTextChanged(CharSequence a, int st, int was, int now) {
                at = now == was + 1 && st + now <= a.length() && a.charAt(st + now - 1) == '\n' ? st + now - 1 : -1;
                typed = !mine && now == was + 1 && st + now <= a.length() ? st + now - 1 : -1;
            }
            @Override public void afterTextChanged(Editable e) {
                if (!mine && shift != 0 && typed >= 0 && typed < e.length()) {
                    char c = e.charAt(typed), small = Symbols.small(c, shift > 0);
                    if (Character.isWhitespace(c)) { shift = 0; showSymbols(); }
                    else if (small != c) { mine = true; e.replace(typed, typed + 1, String.valueOf(small)); mine = false; }
                }
                if (!mine && at >= 0 && !lists) {
                    mine = true;
                    carryOn(e, at);
                    mine = false;
                }
                if (!mine) liveSync();
            }
        });
        s.addView(et, s.indexOfChild(s.top), new FrameLayout.LayoutParams(10, FrameLayout.LayoutParams.WRAP_CONTENT));
        live = new LiveInk(s);
        live.setVisibility(View.GONE);
        live.caretShown(true);
        live.changed = this::liveCover;
        s.addView(live, s.indexOfChild(s.top), new FrameLayout.LayoutParams(10, 10));
        if (s.hand.open != null && s.hand.open.boxId.equals(obj.id) && s.hand.writes(obj)) live.showOld(s.hand.open.old, obj.x, obj.y);
        follow();
        et.setSelection(et.getText().length());
        openBar();
        ui.keyboard(et, true);
        s.layoutBars();
        s.pages.invalidate();
        liveSync();
    }

    /** the box looks as it will on the page */
    private void dress() {
        if (et == null) return;
        JSONObject d = d();
        float k = s.pages.scale();
        String v = d.optString("variant", "text"), fill = d.optString("fill", "");
        boolean inv = s.cfg.invert && fill.isEmpty();
        double fs = d.optDouble("fontSize", 20);
        et.setTextSize(TypedValue.COMPLEX_UNIT_PX, (float) (fs * k));
        et.setTypeface(TextDraw.face(d.optString("font", "sans"), d.optBoolean("bold") || v.equals("heading"), d.optBoolean("italic")));
        String col = d.optString("color", "#1d1d1f");
        et.setTextColor(NotebookView.parseColor(fill.isEmpty() ? Shapes.tone(col, inv) : col, 1));
        et.setHintTextColor(Color.argb(110, 127, 127, 127));
        et.setPaintFlags(d.optBoolean("underline") ? et.getPaintFlags() | android.graphics.Paint.UNDERLINE_TEXT_FLAG : et.getPaintFlags() & ~android.graphics.Paint.UNDERLINE_TEXT_FLAG);
        Editable e = et.getText();
        for (TextDraw.Lines l : e.getSpans(0, e.length(), TextDraw.Lines.class)) e.removeSpan(l);
        e.setSpan(new TextDraw.Lines(fs * k * (lists ? TextDraw.ROW : TextDraw.LINE)), 0, e.length(), Spanned.SPAN_INCLUSIVE_INCLUSIVE);
        String al = d.optString("align", "left");
        et.setGravity(Gravity.TOP | (al.equals("center") ? Gravity.CENTER_HORIZONTAL : al.equals("right") ? Gravity.RIGHT : Gravity.LEFT));
        double pad = TextDraw.pad(v);
        int pd = (int) Math.round(pad * k), left = lists ? (int) Math.round((pad + fs * 0.95 + 8) * k) : pd;
        et.setPadding(left, pd, pd, pd);
        GradientDrawable g = new GradientDrawable();
        g.setColor(fill.isEmpty() ? Color.TRANSPARENT : NotebookView.parseColor(fill, 1));
        g.setStroke(Math.max(1, ui.px(1.2)), ui.wash(0.85), ui.px(5), ui.px(3));
        g.setCornerRadius(ui.px(6));
        et.setBackground(g);
        if (v.equals("sticky")) et.setMinHeight((int) (obj.w * 0.75 * k)); else et.setMinHeight(0);
        if (live != null) liveSync();
    }

    /** it moves and grows with the page under it */
    void follow() {
        if (et == null || obj == null) return;
        float k = s.pages.scale();
        if (Math.abs(k - shown) > 0.001f) { spansOut(); shown = k; dress(); if (!lists) { clearSpans(); spansIn(); } }
        float[] at = s.pages.toScreen(page, obj.x, obj.y);
        FrameLayout.LayoutParams lp = (FrameLayout.LayoutParams) et.getLayoutParams();
        lp.width = Math.max(ui.px(40), (int) Math.round(obj.w * k));
        lp.gravity = Gravity.TOP | Gravity.LEFT;
        lp.leftMargin = (int) at[0];
        lp.topMargin = (int) at[1];
        et.setPivotX(0); et.setPivotY(0);
        et.setRotation((float) obj.rot);
        et.setLayoutParams(lp);
        liveLayout();
    }

    /** the keyboard came or went: the line being typed stays in sight, the bar sits on the keyboard */
    void keyboard(int ime) {
        if (bar != null) placeBar();
        if (et == null) return;
        s.pages.typingRoom = ime;
        if (!s.keyboardUp()) s.pages.nudge(0);
        inSight();
        // (the bars may move with the keyboard; once more when all is still)
        et.postDelayed(this::inSight, 380);
    }
    /** the line being typed, between the bars and the keyboard */
    private void inSight() {
        if (et == null) return;
        et.post(() -> {
            if (et == null) return;
            android.text.Layout l = et.getLayout();
            int sel = Math.max(0, et.getSelectionStart());
            int low = l == null ? 0 : l.getLineBottom(l.getLineForOffset(sel)), high = l == null ? 0 : l.getLineTop(l.getLineForOffset(sel));
            float top = ((FrameLayout.LayoutParams) et.getLayoutParams()).topMargin + et.getPaddingTop();
            float most = s.getHeight() - s.keyboardOrNav() - ui.px(strip == null ? 72 : 124), least = (s.bar.getVisibility() == View.GONE ? s.topBarBottom() : s.pages.topInset) + ui.px(8);
            if (most < least + (low - high)) return; // (no room between the bars: leave the page where it is)
            if (top + low > most) s.pages.nudge(Math.max(most - top - low, least - top - high));
            else if (top + high < least) s.pages.nudge(least - top - high);
        });
    }

    // MARK: lists: Enter goes on with the bullet or number; on an empty one it ends the list

    private static final String BULLET = "• ";
    private void carryOn(Editable e, int nl) {
        int st = nl;
        while (st > 0 && e.charAt(st - 1) != '\n') st--;
        String line = e.subSequence(st, nl).toString();
        java.util.regex.Matcher m = java.util.regex.Pattern.compile("^(\\s*)(•|-|–|☐|(\\d+)([.)])) ").matcher(line);
        if (!m.find()) return;
        if (line.length() == m.end()) { e.delete(st, nl + 1); return; }
        String next = m.group(3) != null ? m.group(1) + (Integer.parseInt(m.group(3)) + 1) + m.group(4) + " " : m.group();
        e.insert(nl + 1, next);
    }
    private void toggleList(boolean numbers) {
        Editable e = et.getText();
        int a = Math.max(0, et.getSelectionStart()), b = Math.max(a, et.getSelectionEnd());
        while (a > 0 && e.charAt(a - 1) != '\n') a--;
        while (b < e.length() && e.charAt(b) != '\n') b++;
        String[] ls = e.subSequence(a, b).toString().split("\n", -1);
        java.util.regex.Pattern has = java.util.regex.Pattern.compile(numbers ? "^\\d+[.)] " : "^[•\\-–] ");
        boolean all = true;
        for (String l : ls) if (!has.matcher(l).find()) all = false;
        StringBuilder o = new StringBuilder();
        for (int i = 0; i < ls.length; i++) {
            String l = ls[i].replaceFirst("^([•\\-–]|\\d+[.)]) ", "");
            if (i > 0) o.append('\n');
            o.append(all ? l : (numbers ? (i + 1) + ". " : BULLET) + l);
        }
        e.replace(a, b, o);
        et.setSelection(Math.min(e.length(), a + o.length()));
    }

    // MARK: parts styled differently (data.spans)

    private void clearSpans() { Editable e = et.getText(); for (CharacterStyle c : own(e, 0, e.length())) e.removeSpan(c); }
    private static List<CharacterStyle> own(Spanned e, int a, int b) {
        List<CharacterStyle> l = new ArrayList<>();
        for (CharacterStyle c : e.getSpans(a, b, CharacterStyle.class)) if (c instanceof StyleSpan || c.getClass() == UnderlineSpan.class || c instanceof ForegroundColorSpan || c instanceof AbsoluteSizeSpan) if ((e.getSpanFlags(c) & Spanned.SPAN_COMPOSING) == 0) l.add(c);
        return l;
    }
    private JSONArray kept;
    private void spansIn() { TextDraw.spans(d().optJSONArray("spans"), et.getText(), s.pages.scale(), s.cfg.invert && d().optString("fill").isEmpty()); }
    /** the box's styled parts, as the web keeps them */
    private void spansOut() {
        if (et == null || lists) return;
        Editable e = et.getText();
        JSONArray out = new JSONArray();
        int n = e.length();
        for (int i = 0; i < n;) {
            int j = n;
            for (CharacterStyle c : own(e, 0, n)) { int a = e.getSpanStart(c), b = e.getSpanEnd(c); if (a > i) j = Math.min(j, a); if (b > i) j = Math.min(j, b); }
            JSONObject o = new JSONObject();
            try {
                for (CharacterStyle c : own(e, i, j)) {
                    if (e.getSpanStart(c) > i || e.getSpanEnd(c) < j) continue;
                    if (c instanceof StyleSpan) { int st = ((StyleSpan) c).getStyle(); if ((st & Typeface.BOLD) != 0) o.put("b", true); if ((st & Typeface.ITALIC) != 0) o.put("i", true); }
                    else if (c instanceof UnderlineSpan) o.put("u", true);
                    else if (c instanceof ForegroundColorSpan) { String h = ColorPanel.hex(((ForegroundColorSpan) c).getForegroundColor()); o.put("c", s.cfg.invert && d().optString("fill").isEmpty() ? colours.getOrDefault(h, Shapes.invert(h)) : h); }
                    else if (c instanceof AbsoluteSizeSpan) o.put("z", Math.round(((AbsoluteSizeSpan) c).getSize() / shown * 2) / 2.0);
                }
                if (o.length() > 0) { o.put("s", i); o.put("e", j); out.put(o); }
            } catch (Exception ignored) {}
            i = j;
        }
        if (out.length() > 0) put("spans", out); else obj.data().remove("spans");
    }
    private final Map<String, String> colours = new HashMap<>();

    private boolean part() { return et != null && !lists && et.getSelectionStart() >= 0 && et.getSelectionEnd() > et.getSelectionStart() && et.getSelectionEnd() - et.getSelectionStart() < et.getText().length(); }

    private void style(String k) {
        if (et == null) return;
        if (part()) {
            Editable e = et.getText();
            int a = et.getSelectionStart(), b = et.getSelectionEnd(), want = k.equals("bold") ? Typeface.BOLD : Typeface.ITALIC;
            boolean had = hasIn(k);
            for (CharacterStyle c : own(e, a, b)) {
                boolean same = k.equals("underline") ? c instanceof UnderlineSpan : c instanceof StyleSpan && (((StyleSpan) c).getStyle() & want) != 0;
                if (!same) continue;
                int x = e.getSpanStart(c), y = e.getSpanEnd(c);
                e.removeSpan(c);
                int rest = c instanceof StyleSpan ? ((StyleSpan) c).getStyle() & ~want : 0;
                if (rest != 0) e.setSpan(new StyleSpan(rest), a, b, Spannable.SPAN_EXCLUSIVE_INCLUSIVE);
                if (x < a) e.setSpan(k.equals("underline") ? new UnderlineSpan() : new StyleSpan(((StyleSpan) c).getStyle()), x, a, Spannable.SPAN_EXCLUSIVE_INCLUSIVE);
                if (y > b) e.setSpan(k.equals("underline") ? new UnderlineSpan() : new StyleSpan(((StyleSpan) c).getStyle()), b, y, Spannable.SPAN_EXCLUSIVE_INCLUSIVE);
            }
            if (!had) e.setSpan(k.equals("underline") ? new UnderlineSpan() : new StyleSpan(want), a, b, Spannable.SPAN_EXCLUSIVE_INCLUSIVE);
        } else {
            boolean v = !d().optBoolean(k);
            put(k, v);
            if (fresh) ToolOptions.put(s.cfg.text, k, v);
            dress();
        }
        fillBar();
    }
    private boolean hasIn(String k) {
        if (!part()) return d().optBoolean(k);
        for (CharacterStyle c : own(et.getText(), et.getSelectionStart(), et.getSelectionEnd())) {
            if (et.getText().getSpanStart(c) > et.getSelectionStart() || et.getText().getSpanEnd(c) < et.getSelectionEnd()) continue;
            if (k.equals("underline") ? c instanceof UnderlineSpan : c instanceof StyleSpan && (((StyleSpan) c).getStyle() & (k.equals("bold") ? Typeface.BOLD : Typeface.ITALIC)) != 0) return true;
        }
        return false;
    }
    private void colour(String hex) {
        if (part()) {
            int a = et.getSelectionStart(), b = et.getSelectionEnd();
            String show = s.cfg.invert && d().optString("fill").isEmpty() ? Shapes.invert(hex) : hex;
            colours.put(show, hex);
            replace(ForegroundColorSpan.class, a, b, new ForegroundColorSpan(NotebookView.parseColor(show, 1)));
        } else { put("color", hex); if (fresh) ToolOptions.put(s.cfg.text, "color", hex); dress(); }
        fillBar();
    }
    private void size(double z) {
        z = Math.max(4, Math.min(200, z));
        if (part()) replace(AbsoluteSizeSpan.class, et.getSelectionStart(), et.getSelectionEnd(), new AbsoluteSizeSpan((int) Math.round(z * s.pages.scale())));
        else { put("fontSize", z); if (fresh) ToolOptions.put(s.cfg.text, "fontSize", z); }
        dress();
        fillBar();
    }
    private double sizeNow() {
        if (part()) for (CharacterStyle c : own(et.getText(), et.getSelectionStart(), et.getSelectionEnd())) if (c instanceof AbsoluteSizeSpan) return Math.round(((AbsoluteSizeSpan) c).getSize() / s.pages.scale());
        return d().optDouble("fontSize", 20);
    }
    private void replace(Class<?> k, int a, int b, CharacterStyle n) {
        Editable e = et.getText();
        for (CharacterStyle c : own(e, a, b)) if (k.isInstance(c)) {
            int x = e.getSpanStart(c), y = e.getSpanEnd(c);
            e.removeSpan(c);
            if (x < a) e.setSpan(CharacterStyle.wrap(c).getUnderlying(), x, a, Spannable.SPAN_EXCLUSIVE_INCLUSIVE);
            if (y > b) e.setSpan(again(c), b, y, Spannable.SPAN_EXCLUSIVE_INCLUSIVE);
        }
        e.setSpan(n, a, b, Spannable.SPAN_EXCLUSIVE_INCLUSIVE);
    }
    private static CharacterStyle again(CharacterStyle c) { return c instanceof ForegroundColorSpan ? new ForegroundColorSpan(((ForegroundColorSpan) c).getForegroundColor()) : new AbsoluteSizeSpan(((AbsoluteSizeSpan) c).getSize()); }

    // MARK: the format bar

    private LinearLayout barRow;
    // MARK: symbols (x²): a strip above the text bar; left open, it's there the next time
    private View strip;
    /** what's typed next is raised (1), lowered (-1) or ordinary (0) */
    private int shift;
    private void toggleSymbols() {
        boolean open = strip == null;
        s.prefs.edit().putBoolean("symbols-open", open).apply();
        if (open) showSymbols(); else hideSymbols();
    }
    private void hideSymbols() {
        shift = 0;
        if (strip != null) s.removeView(strip);
        strip = null;
    }
    private void showSymbols() {
        if (strip != null) s.removeView(strip);
        LinearLayout o = ui.row();
        o.setBackground(ui.round(ui.panel, 16, true));
        o.setElevation(ui.px(12));
        o.setClickable(true);
        o.setPadding(ui.px(6), 0, ui.px(4), 0);
        for (int[] k : new int[][] {{1}, {-1}}) {
            TextView t = symbol(k[0] > 0 ? "x²" : "x₂", k[0] > 0 ? "Raised, like x²" : "Lowered, like x₂", () -> raise(k[0]));
            if (shift == k[0]) t.setBackground(ui.round(ui.wash(0.2), 10, false));
            o.addView(t, ui.size(48, 48));
        }
        LinearLayout row = ui.row();
        for (String x : Symbols.ordered(s.prefs)) row.addView(symbol(x, x, () -> { insert(x); Symbols.used(s.prefs, x); }), ui.size(-2, 48));
        HorizontalScrollView h = new HorizontalScrollView(s.getContext());
        h.setHorizontalScrollBarEnabled(false);
        h.addView(row);
        o.addView(h, ui.grow(48));
        o.addView(ui.icon("x", "Close symbols", 16, ui.ink, this::toggleSymbols), ui.size(48, 48));
        strip = o;
        s.addView(o);
        placeSymbols();
    }
    private TextView symbol(String text, String label, Runnable tap) {
        TextView t = ui.text(text, 18, ui.ink);
        t.setGravity(Gravity.CENTER);
        t.setMinWidth(ui.px(44));
        t.setPadding(ui.px(8), 0, ui.px(8), 0);
        t.setContentDescription(label);
        t.setOnClickListener(v -> tap.run());
        return t;
    }
    private void placeSymbols() {
        if (strip == null || bar == null) return;
        FrameLayout.LayoutParams b = (FrameLayout.LayoutParams) bar.getLayoutParams();
        FrameLayout.LayoutParams p = new FrameLayout.LayoutParams(ui.phone() ? -1 : Math.min(s.getWidth() - ui.px(24), ui.px(680)), ui.px(48), Gravity.BOTTOM | Gravity.CENTER_HORIZONTAL);
        p.setMargins(ui.px(8), 0, ui.px(8), b.bottomMargin + ui.px(56));
        strip.setLayoutParams(p);
    }
    /** the chosen characters, or else what's typed next (until a space or Return) */
    private void raise(int way) {
        if (et == null) return;
        int a = et.getSelectionStart(), b = et.getSelectionEnd();
        if (b <= a) { shift = shift == way ? 0 : way; showSymbols(); return; }
        String was = et.getText().subSequence(a, b).toString(), now = Symbols.shifted(was, way > 0);
        if (now.equals(was)) { ui.toast("Numbers, + − and some letters can be raised or lowered"); return; }
        // letter by letter, so each keeps its colour and size
        for (int i = 0; i < was.length(); i++) et.getText().replace(a + i, a + i + 1, now, i, i + 1);
        et.setSelection(a, b);
    }

    /** one short row with what's used most, all in sight; the rest is behind ••• (as on iPhone). On a phone it sits on the
     *  keyboard from edge to edge. */
    private void openBar() {
        LinearLayout o = ui.row();
        boolean ph = ui.phone();
        o.setBackground(ui.round(ui.panel, ph ? 0 : 16, true));
        o.setElevation(ui.px(12));
        o.setClickable(true);
        barRow = ui.row();
        barRow.setPadding(ui.px(6), 0, ui.px(2), 0);
        o.addView(barRow, ui.grow(52));
        TextView done = ui.button("Done", true, this::finish);
        done.setMinimumHeight(0);
        done.setMinimumWidth(0);
        done.setPadding(ui.px(13), 0, ui.px(13), 0);
        o.addView(done, ui.m(ui.size(-2, 40), 2, 0, 6, 0));
        bar = o;
        s.addView(o);
        placeBar();
        fillBar();
        if (s.prefs.getBoolean("symbols-open", false)) showSymbols();
        o.setAlpha(0);
        o.animate().alpha(1).setDuration(150).start();
    }
    private int barWidth() { return ui.phone() ? s.getWidth() : Math.min(s.getWidth() - ui.px(24), ui.px(860)); }
    private void placeBar() {
        boolean ph = ui.phone();
        FrameLayout.LayoutParams p = new FrameLayout.LayoutParams(ph ? -1 : barWidth(), ui.px(52), Gravity.BOTTOM | Gravity.CENTER_HORIZONTAL);
        boolean under = !s.keyboardUp() && !ph && s.bar.side.equals("bottom") && !s.bar.mini && !s.full;
        p.setMargins(ph ? 0 : ui.px(8), 0, ph ? 0 : ui.px(8), s.keyboardOrNav() + (ph ? 0 : ui.px(8)) + (under ? s.bar.size() : 0));
        bar.setLayoutParams(p);
        placeSymbols();
    }

    private void fillBar() {
        if (bar == null || et == null) return;
        LinearLayout r = barRow;
        r.removeAllViews();
        ToolPanels tp = new ToolPanels(s);
        float room = barWidth() / ui.dp;
        boolean ph = ui.phone();
        if (!ph) {
            TextView k = ui.chip(ToolPanels.kindName(d().optString("variant", "text")) + " ▾", false, null);
            k.setContentDescription("Kind of text");
            k.setOnClickListener(v -> kinds(k));
            r.addView(k, ui.m(ui.size(-2, 38), 2, 0, 2, 0));
        }
        TextView f = ui.chip(ToolPanels.fontName(d().optString("font", "sans")) + (ph ? "" : " ▾"), false, null);
        f.setContentDescription("Font");
        f.setSingleLine(true);
        f.setEllipsize(android.text.TextUtils.TruncateAt.END);
        f.setPadding(ui.px(8), 0, ui.px(8), 0);
        f.setOnClickListener(v -> tp.fonts(f, d().optString("font", "sans"), x -> { put("font", x); if (fresh) ToolOptions.put(s.cfg.text, "font", x); dress(); fillBar(); }));
        r.addView(f, ui.m(ph ? ui.grow(38) : ui.size(-2, 38), 2, 0, 2, 0));
        r.addView(ui.icon("minus", "Smaller", 18, ui.ink, () -> size(sizeNow() - 2)), ui.size(34, 44));
        TextView z = ui.text(Ui.one(sizeNow()), 15, ui.ink);
        z.setGravity(Gravity.CENTER);
        z.setContentDescription("Text size");
        z.setOnClickListener(v -> tp.textSizes(z, sizeNow(), this::size));
        r.addView(z, ui.size(32, 44));
        r.addView(ui.icon("plus", "Bigger", 18, ui.ink, () -> size(sizeNow() + 2)), ui.size(34, 44));
        styleButton(r, "bold", "Bold");
        if (!ph) { styleButton(r, "italic", "Italic"); styleButton(r, "underline", "Underline"); }
        ColorPanel cp = new ColorPanel(s, "ink");
        String now = d().optString("color", "#1d1d1f");
        if (room >= 840) {
            List<String> cs = cp.palette();
            for (String c : cs.subList(0, Math.min(5, cs.size()))) r.addView(ui.dot(c, 22, c.equalsIgnoreCase(now) && !part(), "Text colour " + c, () -> colour(c)), ui.size(33, 44));
        }
        View dot = room >= 840 ? ui.icon("palette", "Text colour", 19, ui.ink, null) : ui.dot(now, 22, false, "Text colour", null);
        dot.setOnClickListener(v -> cp.open(dot, now, -1, this::colour));
        r.addView(dot, ui.size(38, 44));
        if (!lists && room >= 400) r.addView(ui.icon("list", "Bullet list", 18, ui.ink, () -> toggleList(false)), ui.size(38, 44));
        if (!ph) {
            if (!lists) r.addView(ui.icon("list-ordered", "Numbered list", 18, ui.ink, () -> toggleList(true)), ui.size(38, 44));
            r.addView(symbol("x²", "Symbols", this::toggleSymbols), ui.size(44, 44));
            r.addView(new View(s.getContext()), ui.grow(1));
        }
        FrameLayout m = ui.icon("ellipsis", "More text settings", 20, ui.ink, null);
        m.setOnClickListener(v -> more(m));
        r.addView(m, ui.size(38, 44));
    }
    private void styleButton(LinearLayout r, String k, String label) {
        FrameLayout b = ui.icon(k, label, 18, ui.ink, () -> style(k));
        ui.lit(b, hasIn(k));
        r.addView(b, ui.size(38, 40));
    }

    /** ••• : everything else about the text, with names; it stays open so several things can be changed, and shows on the page at once */
    private void more(View at) {
        LinearLayout c = ui.col();
        Ui.Pop[] p = new Ui.Pop[1];
        Runnable[] fill = new Runnable[1];
        fill[0] = () -> {
            if (et == null) return;
            c.removeAllViews();
            Ui.Flow kinds = ui.flow(8);
            for (String[] a : ToolPanels.KINDS) kinds.put(ui.chip(a[1], a[0].equals(d().optString("variant", "text")), () -> { toKind(a[0]); fill[0].run(); }), -2, ui.px(40));
            c.addView(kinds);
            LinearLayout looks = ui.row();
            for (String[] a : new String[][] {{"bold", "Bold"}, {"italic", "Italic"}, {"underline", "Underline"}}) {
                TextView t = ui.chip(a[1], hasIn(a[0]), () -> { style(a[0]); fill[0].run(); });
                t.setGravity(Gravity.CENTER);
                t.setPadding(0, 0, 0, 0);
                looks.addView(t, ui.m(ui.grow(42), 0, 0, a[0].equals("underline") ? 0 : 8, 0));
            }
            c.addView(looks, ui.m(Ui.full(), 0, 12, 0, 0));
            if (!lists) {
                String[] al = {"left", "center", "right"};
                int on = Math.max(0, java.util.Arrays.asList(al).indexOf(d().optString("align", "left")));
                c.addView(ui.segments(new String[] {"Left", "Middle", "Right"}, on, i -> { put("align", al[i]); if (fresh) ToolOptions.put(s.cfg.text, "align", al[i]); dress(); fillBar(); }), ui.m(Ui.full(), 0, 12, 0, 0));
                LinearLayout ls = ui.row();
                String[] names = {"• List", "1. List", "x² Symbols"};
                Runnable[] does = {() -> toggleList(false), () -> toggleList(true), this::toggleSymbols};
                for (int i = 0; i < 3; i++) {
                    final int k = i;
                    TextView t = ui.chip(names[i], false, () -> { p[0].close(); does[k].run(); });
                    t.setGravity(Gravity.CENTER);
                    t.setPadding(0, 0, 0, 0);
                    ls.addView(t, ui.m(ui.grow(42), 0, 0, i == 2 ? 0 : 8, 0));
                }
                c.addView(ls, ui.m(Ui.full(), 0, 12, 0, 0));
            }
            c.addView(ui.head("Box colour"));
            Ui.Flow f = ui.flow(4);
            for (String x : FILLS) f.put(ui.dot(x, 28, x.equalsIgnoreCase(d().optString("fill")), x.isEmpty() ? "No box colour" : "Box colour " + x, () -> { put("fill", x); dress(); fill[0].run(); }), ui.px(42), ui.px(42));
            c.addView(f);
            c.addView(ui.head("Favourites"));
            c.addView(new ToolPanels(s).favourites(x -> { for (String q : ToolPanels.FAV) if (x.has(q) && !q.equals("variant")) put(q, x.opt(q)); dress(); fillBar(); fill[0].run(); }, this::d));
            if (!lists && s.hand.list().length() > 0 && s.hand.id() == null)
                c.addView(ui.menuRow(new Ui.Item("signature", "Write it in my handwriting", () -> { EdObj o = obj; finish(); if (s.model.objs.containsKey(o.id)) s.hand.turnInto(java.util.Collections.singletonList(s.model.objs.get(o.id))); }), () -> p[0].close()), ui.m(Ui.full(), 0, 8, 0, 0));
            c.addView(ui.menuRow(new Ui.Item("trash-2", "Delete text box", () -> { et.setText(""); finish(); }).danger(), () -> p[0].close()), ui.m(Ui.full(), 0, 8, 0, 0));
        };
        fill[0].run();
        p[0] = ui.pop(c, at, 344);
    }
    private static final String[] FILLS = {"", "#ffe680", "#fff3a3", "#ffd1dc", "#ffe0b5", "#c9f2c7", "#bfe6ff", "#e6f0ff", "#e3d2ff", "#f1f1f4", "#ffffff", "#1d1d1f"};
    private void kinds(View at) {
        List<Ui.Item> l = new ArrayList<>();
        for (String[] a : ToolPanels.KINDS) l.add(new Ui.Item(null, a[1], () -> toKind(a[0])).on(a[0].equals(d().optString("variant"))));
        ui.menu(at, null, l, 220);
    }
    private void toKind(String k) {
        String was = d().optString("variant");
        if (k.equals(was)) return;
        spansOut();
        put("variant", k);
        if (k.equals("sticky")) put("fill", "#ffe680"); else if (k.equals("callout")) put("fill", "#e6f0ff"); else if (was.equals("sticky") || was.equals("callout")) put("fill", "");
        if (k.equals("heading")) { put("bold", true); put("fontSize", Math.max(28, d().optDouble("fontSize", 20))); }
        if (fresh) ToolOptions.put(s.cfg.text, "variant", k);
        lists = k.equals("checklist");
        if (lists) { clearSpans(); obj.data().remove("spans"); }
        dress();
        fillBar();
    }
    // MARK: done

    /** what's typed goes into the item (kept as you leave Orbit too) */
    private void collect() {
        String text = et.getText().toString();
        if (lists) {
            JSONArray was = d().optJSONArray("items"), n = new JSONArray();
            String[] ls = text.split("\n", -1);
            for (int i = 0; i < ls.length; i++) {
                if (ls[i].trim().isEmpty()) continue;
                JSONObject o = null;
                // an unchanged line keeps its tick
                for (int k = 0; was != null && k < was.length(); k++) if (was.optJSONObject(k).optString("text").equals(ls[i])) o = was.optJSONObject(k);
                if (o == null && was != null && i < was.length()) o = was.optJSONObject(i);
                try { n.put(new JSONObject().put("id", o != null ? o.optString("id") : EdObj.newId()).put("text", ls[i].trim()).put("done", o != null && o.optBoolean("done"))); } catch (Exception ignored) {}
            }
            put("items", n);
            put("text", "");
        } else {
            put("text", text);
            obj.data().remove("items");
            spansOut();
        }
        obj.h = TextDraw.height(d(), obj.w);
        // a short new text: the box only as wide as its words
        if (fresh && "text".equals(d().optString("variant")) && et.getLayout() != null && et.getLayout().getLineCount() == 1 && "left".equals(d().optString("align"))) {
            double w = et.getLayout().getLineWidth(0) / s.pages.scale() + TextDraw.pad("text") * 2 + 10;
            obj.w = Math.max(40, Math.min(obj.w, Math.ceil(w)));
        }
        obj.touch();
    }
    private boolean empty() { return et.getText().toString().trim().isEmpty(); }
    /** leaving Orbit for a moment: what's typed so far is stored, the box stays open */
    void keep() {
        if (et == null || empty() || s.model.wordsOpen()) return;
        collect();
        s.pages.one(obj.dup());
        fresh = false;
    }

    void finish() {
        if (et == null) return;
        Box b = et;
        boolean reopened = s.hand.open != null && s.hand.open.boxId.equals(obj.id);
        boolean gone = empty(), had = s.model.objs.containsKey(obj.id);
        String before = had ? s.model.objs.get(obj.id).data().toString() : "";
        if (!gone) collect();
        LiveInk ink = live;
        live = null;
        if (ink != null) ink.finish(b.getText().toString());
        et = null;
        ui.keyboard(b, false);
        s.removeView(b);
        hideSymbols();
        if (bar != null) { View x = bar; bar = null; x.animate().alpha(0).setDuration(110).withEndAction(() -> s.removeView(x)).start(); }
        s.pages.hideId = null;
        s.pages.typingRoom = 0;
        EdObj done = obj;
        obj = null;
        // words that become ink: what was shown while typing stays up until the page has its own
        boolean inked = !gone && (reopened || s.hand.writes(done));
        Runnable letGo = () -> {
            if (ink != null) s.removeView(ink);
            s.pages.waitingInk.remove(done.id);
        };
        if (inked && ink != null && ink.hasInk()) s.pages.waitingInk.add(done.id); else { letGo.run(); }
        if (reopened) s.hand.closed(done, gone, letGo);
        else {
            Map<String, EdObj> ch = new HashMap<>();
            if (gone) { if (had) ch.put(done.id, null); }
            else if (!had || !before.equals(done.data().toString())) ch.put(done.id, done);
            s.model.commit(ch);
            // My handwriting on: the box becomes ink in the person's own hand
            if (!gone && (!had || !before.equals(done.data().toString()))) s.hand.boxClosed(done, letGo); else letGo.run();
        }
        s.pages.all();
        s.pages.nudge(0);
        s.layoutBars();
    }
    /** the pen touched the page while typing: done (it isn't a second text box) */
    void penDown() { if (on() && s.cfg.isInk(s.pages.tool)) finish(); }
    /** self-test */
    void type(String t) { if (et != null) { et.setText(t); dress(); } }
    void selectForTest(int a, int b) { et.setSelection(a, b); }
    void styleForTest(String k) { style(k); }
}
