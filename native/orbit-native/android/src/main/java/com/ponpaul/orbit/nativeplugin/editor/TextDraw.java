package com.ponpaul.orbit.nativeplugin.editor;

import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.Typeface;
import android.text.Layout;
import android.text.Spannable;
import android.text.SpannableString;
import android.text.Spanned;
import android.text.StaticLayout;
import android.text.TextPaint;
import android.text.style.AbsoluteSizeSpan;
import android.text.style.ForegroundColorSpan;
import android.text.style.LineHeightSpan;
import android.text.style.StyleSpan;
import android.text.style.UnderlineSpan;
import org.json.JSONArray;
import org.json.JSONObject;

/** text boxes drawn here with the web's measures (canvas/text.ts), so what you type is what stays on the page */
final class TextDraw {
    private TextDraw() {}
    /** laid out four times as big and drawn a quarter the size: letters keep their exact places */
    static final float K = 4;
    static final double LINE = 1.3, ROW = 1.7;
    static final String[][] FONTS = {{"sans", "System"}, {"serif", "Serif"}, {"rounded", "Rounded"}, {"mono", "Mono"}, {"hand", "Handwritten"}, {"marker", "Marker"}, {"elegant", "Elegant"}, {"sarabun", "TH Sarabun New"}, {"times", "Times New Roman"}};

    static double pad(String variant) {
        switch (variant) { case "sticky": return 16; case "callout": return 14; case "checklist": return 10; default: return 4; }
    }
    static Typeface sarabun, sarabunBold;
    static void loadFonts(android.content.Context c) {
        Fonts.register(c);
        if (sarabun != null) return;
        try {
            sarabun = Typeface.createFromAsset(c.getAssets(), "orbit-fonts/Sarabun-Regular.ttf");
            sarabunBold = Typeface.createFromAsset(c.getAssets(), "orbit-fonts/Sarabun-Bold.ttf");
        } catch (Throwable ignored) {}
    }
    static Typeface face(String font, boolean bold, boolean italic) {
        Typeface f;
        if (font.startsWith("ps:")) return Fonts.face(font, bold, italic);
        switch (font) {
            case "serif": case "times": f = Typeface.SERIF; break;
            case "elegant": f = Typeface.create("serif", Typeface.NORMAL); break;
            case "mono": f = Typeface.MONOSPACE; break;
            case "hand": f = Typeface.create("casual", Typeface.NORMAL); break;
            case "marker": f = Typeface.create("cursive", Typeface.NORMAL); break;
            case "rounded": f = Typeface.create("sans-serif-rounded", Typeface.NORMAL); break;
            case "sarabun": if (sarabun != null) { f = bold && sarabunBold != null ? sarabunBold : sarabun; if (!italic) return f; } else f = Typeface.DEFAULT; break;
            default: f = Typeface.DEFAULT;
        }
        return Typeface.create(f, (bold ? Typeface.BOLD : 0) | (italic ? Typeface.ITALIC : 0));
    }

    /** every line 1.3 × its letters' size, the letters in the middle of it */
    static final class Lines implements LineHeightSpan {
        final int height;
        Lines(double h) { height = (int) Math.round(h); }
        @Override public void chooseHeight(CharSequence t, int s, int e, int sv, int lh, Paint.FontMetricsInt fm) {
            int h = height;
            if (t instanceof Spanned) for (AbsoluteSizeSpan z : ((Spanned) t).getSpans(s, e, AbsoluteSizeSpan.class)) h = Math.max(h, (int) Math.round(z.getSize() * LINE));
            int have = fm.descent - fm.ascent;
            if (have <= 0) return;
            int extra = h - have;
            fm.descent += Math.floorDiv(extra, 2);
            fm.ascent = fm.descent - h;
            fm.top = fm.ascent;
            fm.bottom = fm.descent;
        }
    }

    static Layout layout(JSONObject d, CharSequence text, double width, boolean invert) {
        double fs = d.optDouble("fontSize", 20);
        boolean bold = d.optBoolean("bold", false) || "heading".equals(d.optString("variant"));
        TextPaint p = new TextPaint(Paint.ANTI_ALIAS_FLAG | Paint.SUBPIXEL_TEXT_FLAG);
        p.setTextSize((float) fs * K);
        p.setTypeface(face(d.optString("font", "sans"), bold, d.optBoolean("italic", false)));
        String col = d.optString("color", "#1d1d1f");
        p.setColor(NotebookView.parseColor(d.optString("fill", "").isEmpty() ? Shapes.tone(col, invert) : col, 1));
        p.setUnderlineText(d.optBoolean("underline", false));
        SpannableString s = new SpannableString(text);
        s.setSpan(new Lines(fs * K * LINE), 0, s.length(), Spanned.SPAN_INCLUSIVE_INCLUSIVE);
        spans(d.optJSONArray("spans"), s, K, invert);
        String al = d.optString("align", "left");
        Layout.Alignment a = al.equals("center") ? Layout.Alignment.ALIGN_CENTER : al.equals("right") ? Layout.Alignment.ALIGN_OPPOSITE : Layout.Alignment.ALIGN_NORMAL;
        StaticLayout.Builder b = StaticLayout.Builder.obtain(s, 0, s.length(), p, Math.max(8, (int) Math.round(width * K))).setAlignment(a).setIncludePad(false).setBreakStrategy(Layout.BREAK_STRATEGY_SIMPLE).setHyphenationFrequency(Layout.HYPHENATION_FREQUENCY_NONE);
        if (android.os.Build.VERSION.SDK_INT >= 28) b.setUseLineSpacingFromFallbacks(false);
        return b.build();
    }

    /** parts styled differently from the box (data.spans) */
    static void spans(JSONArray a, Spannable s, float k, boolean invert) {
        for (int i = 0; a != null && i < a.length(); i++) {
            JSONObject o = a.optJSONObject(i);
            if (o == null) continue;
            int st = Math.max(0, o.optInt("s")), en = Math.min(s.length(), o.optInt("e"));
            if (st >= en) continue;
            int style = (o.optBoolean("b") ? Typeface.BOLD : 0) | (o.optBoolean("i") ? Typeface.ITALIC : 0);
            if (style != 0) s.setSpan(new StyleSpan(style), st, en, Spanned.SPAN_EXCLUSIVE_INCLUSIVE);
            if (o.optBoolean("u")) s.setSpan(new UnderlineSpan(), st, en, Spanned.SPAN_EXCLUSIVE_INCLUSIVE);
            if (!o.optString("c").isEmpty()) s.setSpan(new ForegroundColorSpan(NotebookView.parseColor(invert ? Shapes.invert(o.optString("c")) : o.optString("c"), 1)), st, en, Spanned.SPAN_EXCLUSIVE_INCLUSIVE);
            if (o.optDouble("z", 0) > 0) s.setSpan(new AbsoluteSizeSpan((int) Math.round(o.optDouble("z") * k)), st, en, Spanned.SPAN_EXCLUSIVE_INCLUSIVE);
        }
    }

    /** the height a box needs at a width */
    /** where a text box's words sit: the handwriting takes their place line for line (the iPad's TextDraw.place) */
    static JSONObject place(JSONObject d, double width) throws org.json.JSONException {
        double pad = pad(d.optString("variant", "text")), fs = d.optDouble("fontSize", 20);
        String t = d.optString("text", "");
        Layout l = layout(d, t, Math.max(10, width - pad * 2), false);
        JSONArray lines = new JSONArray();
        for (int i = 0; i < l.getLineCount(); i++) lines.put(t.substring(Math.min(t.length(), l.getLineStart(i)), Math.min(t.length(), l.getLineEnd(i))).replace("\n", ""));
        String al = d.optString("align", "left");
        return new JSONObject().put("pad", pad).put("firstBaseline", pad + l.getLineBaseline(0) / K).put("lineHeight", fs * LINE)
            .put("align", al.equals("center") || al.equals("right") ? al : "left").put("lines", lines);
    }

    static double height(JSONObject d, double width) {
        String v = d.optString("variant", "text");
        double pad = pad(v), fs = d.optDouble("fontSize", 20);
        if (v.equals("checklist")) { JSONArray it = d.optJSONArray("items"); return Math.ceil(pad * 2 + Math.max(1, it == null ? 0 : it.length()) * fs * ROW); }
        String t = d.optString("text", "");
        double h = layout(d, t.isEmpty() ? " " : t, Math.max(10, width - pad * 2), false).getHeight() / K + pad * 2;
        return Math.ceil(v.equals("sticky") ? Math.max(h, width * 0.75) : h);
    }

    static void draw(Canvas c, EdObj o, boolean invert) {
        JSONObject d = o.data();
        String v = d.optString("variant", "text");
        double pad = pad(v), fs = d.optDouble("fontSize", 20);
        c.save();
        c.translate((float) o.x, (float) o.y);
        if (o.rot != 0) c.rotate((float) o.rot);
        String fill = d.optString("fill", "");
        // (a coloured box keeps its colour on an inverted page, and so do its words)
        boolean inv = invert && fill.isEmpty();
        Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
        float w = (float) o.w, h = (float) Math.max(o.h, 4);
        if (!fill.isEmpty()) {
            float r = v.equals("sticky") ? 4 : v.equals("callout") ? 12 : 8;
            if (v.equals("sticky")) { p.setColor(Color.argb(34, 0, 0, 0)); c.drawRoundRect(0, 2, w, h + 3, r, r, p); }
            p.setColor(NotebookView.parseColor(fill, 1));
            c.drawRoundRect(0, 0, w, h, r, r, p);
            if (v.equals("callout")) { p.setColor(NotebookView.parseColor(d.optString("color", "#1d1d1f"), 0.55)); c.drawRoundRect(0, 0, 4, h, 2, 2, p); }
        }
        if (v.equals("checklist")) {
            JSONArray it = d.optJSONArray("items");
            float row = (float) (fs * ROW), box = (float) (fs * 0.95);
            int col = NotebookView.parseColor(fill.isEmpty() ? Shapes.tone(d.optString("color", "#1d1d1f"), inv) : d.optString("color", "#1d1d1f"), 1);
            for (int i = 0; it != null && i < it.length(); i++) {
                JSONObject x = it.optJSONObject(i);
                if (x == null) continue;
                boolean done = x.optBoolean("done");
                float y = (float) pad + i * row, by = y + (row - box) / 2;
                p.setStyle(done ? Paint.Style.FILL : Paint.Style.STROKE);
                p.setStrokeWidth(1.6f);
                p.setColor(done ? Color.rgb(52, 199, 89) : NotebookView.parseColor("#8e8e93", 1));
                c.drawRoundRect((float) pad, by, (float) pad + box, by + box, box * 0.28f, box * 0.28f, p);
                if (done) {
                    p.setStyle(Paint.Style.STROKE); p.setColor(Color.WHITE); p.setStrokeWidth(box * 0.12f); p.setStrokeCap(Paint.Cap.ROUND); p.setStrokeJoin(Paint.Join.ROUND);
                    android.graphics.Path k = new android.graphics.Path();
                    k.moveTo((float) pad + box * 0.26f, by + box * 0.52f); k.lineTo((float) pad + box * 0.44f, by + box * 0.7f); k.lineTo((float) pad + box * 0.75f, by + box * 0.32f);
                    c.drawPath(k, p);
                }
                p.setStyle(Paint.Style.FILL);
                TextPaint tp = new TextPaint(Paint.ANTI_ALIAS_FLAG | Paint.SUBPIXEL_TEXT_FLAG);
                tp.setTextSize((float) fs);
                tp.setTypeface(face(d.optString("font", "sans"), d.optBoolean("bold"), d.optBoolean("italic")));
                tp.setColor(col);
                if (done) { tp.setAlpha(120); tp.setStrikeThruText(true); }
                Paint.FontMetrics fm = tp.getFontMetrics();
                CharSequence t = android.text.TextUtils.ellipsize(x.optString("text"), tp, Math.max(10, w - (float) pad * 2 - box - 8), android.text.TextUtils.TruncateAt.END);
                c.drawText(t, 0, t.length(), (float) pad + box + 8, y + row / 2 - (fm.ascent + fm.descent) / 2, tp);
            }
        } else {
            Object[] kept = o.drawn instanceof Object[] ? (Object[]) o.drawn : null;
            Layout l;
            if (kept != null && (double) kept[1] == o.w && (boolean) kept[2] == inv) l = (Layout) kept[0];
            else { l = layout(d, d.optString("text", ""), Math.max(10, o.w - pad * 2), inv); o.drawn = new Object[] {l, o.w, inv}; }
            c.translate((float) pad, (float) pad);
            c.scale(1 / K, 1 / K);
            l.draw(c);
        }
        c.restore();
    }
}
