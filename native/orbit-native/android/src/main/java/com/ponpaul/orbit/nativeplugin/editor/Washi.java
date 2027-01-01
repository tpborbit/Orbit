package com.ponpaul.orbit.nativeplugin.editor;

import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.PorterDuff;
import android.graphics.PorterDuffXfermode;
import android.graphics.RectF;
import android.util.Base64;
import android.util.LruCache;
import java.io.ByteArrayOutputStream;
import java.util.ArrayList;
import java.util.List;
import org.json.JSONObject;

/** Washi tape, drawn the same way as the iPad's (EditorTape.swift): a shape of kind "washi" with data.washi =
 *  { top: {pattern, base, ink}, bottom?, split, edgeTop, edgeBottom, ends, width, opacity, stickers } */
final class Washi {
    static final String[][] PATTERNS = {{"plain", "Plain"}, {"grid", "Grid"}, {"lined", "Lined"}, {"dots", "Dots"}, {"gingham", "Gingham"}, {"stripes", "Stripes"},
        {"diagonal", "Diagonal"}, {"stars", "Stars"}, {"flowers", "Flowers"}, {"hearts", "Hearts"}, {"bows", "Bows"}, {"starline", "Star line"}};
    static final String[][] EDGES = {{"straight", "Straight"}, {"scallop", "Scallop"}, {"small", "Small"}, {"wavy", "Wavy"}, {"zigzag", "Zigzag"}, {"lace", "Lace"}};
    static final String[][] ENDS = {{"straight", "Straight"}, {"zigzag", "Zigzag"}, {"torn", "Torn"}};
    static final double[] WIDTHS = {10, 22, 34, 50};

    static final class Part {
        String pattern = "grid", base = "#ffffff", ink = "#cfd8e3", tile;
        Part() {}
        Part(JSONObject d) {
            if (d == null) return;
            pattern = d.optString("pattern", pattern);
            base = d.optString("base", base);
            ink = d.optString("ink", ink);
            if (d.has("tile")) tile = d.optString("tile");
        }
        JSONObject json() {
            JSONObject d = new JSONObject();
            try { d.put("pattern", pattern); d.put("base", base); d.put("ink", ink); if (tile != null) d.put("tile", tile); } catch (Exception ignored) {}
            return d;
        }
    }

    Part top = new Part();
    Part bottom = null;
    double split = 0.55, width = 22, opacity = 0.92;
    String edgeTop = "straight", edgeBottom = "straight", ends = "zigzag", stickers = "none";

    Washi() {}
    Washi(JSONObject d) {
        if (d == null) return;
        top = new Part(d.optJSONObject("top"));
        if (d.optJSONObject("bottom") != null) bottom = new Part(d.optJSONObject("bottom"));
        split = d.optDouble("split", split);
        edgeTop = d.optString("edgeTop", edgeTop);
        edgeBottom = d.optString("edgeBottom", edgeBottom);
        ends = d.optString("ends", ends);
        width = d.optDouble("width", width);
        opacity = d.optDouble("opacity", opacity);
        stickers = d.optString("stickers", stickers);
    }

    JSONObject json() {
        JSONObject d = new JSONObject();
        try {
            d.put("top", top.json());
            if (bottom != null) d.put("bottom", bottom.json());
            d.put("split", split); d.put("edgeTop", edgeTop); d.put("edgeBottom", edgeBottom); d.put("ends", ends);
            d.put("width", width); d.put("opacity", opacity); d.put("stickers", stickers);
        } catch (Exception ignored) {}
        return d;
    }

    /** a little seeded random (the same as the iPad's): a tape looks the same every time it's drawn */
    static final class Seeded {
        long s;
        Seeded(String seed) {
            long h = 0xcbf29ce484222325L;
            for (byte b : seed.getBytes(java.nio.charset.StandardCharsets.UTF_8)) { h ^= (b & 0xff); h *= 0x100000001b3L; }
            s = h | 1;
        }
        float next() {
            s ^= s << 13; s ^= s >>> 7; s ^= s << 17;
            // s % 10 000 as an unsigned number (as the iPad's UInt64)
            long q = ((s >>> 1) / 10_000) << 1;
            long r = s - q * 10_000;
            if (r >= 10_000) r -= 10_000;
            return (float) r / 10_000f;
        }
    }

    private List<float[]> edge(String kind, float y, float inward, boolean forward, float x0, float x1, float h) {
        List<float[]> pts = new ArrayList<>();
        float span = x1 - x0;
        switch (kind) {
            case "scallop": case "small": case "lace": {
                float r = kind.equals("small") ? Math.max(2.5f, h * 0.09f) : Math.max(4, h * 0.2f);
                int n = Math.max(1, Math.round(span / (r * 2)));
                float step = span / n;
                for (int i = 0; i < n; i++) {
                    float cx = x0 + step * (i + 0.5f);
                    for (int k = 0; k <= 8; k++) {
                        double a = Math.PI * k / 8;
                        pts.add(new float[]{(float) (cx - Math.cos(a) * step / 2), (float) (y + inward * Math.sin(a) * r)});
                    }
                }
                break;
            }
            case "wavy": {
                int n = Math.max(2, (int) (span / 3));
                float wl = Math.max(10, h * 0.9f);
                for (int i = 0; i <= n; i++) {
                    float x = x0 + span * i / n;
                    pts.add(new float[]{x, (float) (y + inward * (1 - Math.cos((x - x0) / wl * 2 * Math.PI)) * Math.max(1.5f, h * 0.06f))});
                }
                break;
            }
            case "zigzag": {
                float t = Math.max(3, h * 0.12f);
                int n = Math.max(1, (int) (span / (t * 2)));
                for (int i = 0; i <= n * 2; i++) pts.add(new float[]{x0 + span * i / (n * 2), y + (i % 2 == 1 ? inward * t : 0)});
                break;
            }
            default:
                pts.add(new float[]{x0, y});
                pts.add(new float[]{x1, y});
        }
        if (!forward) java.util.Collections.reverse(pts);
        return pts;
    }

    private List<float[]> end(float x, boolean fromTop, float w, float h, float endDepth, Seeded rnd) {
        float inward = x > w / 2 ? -1 : 1;
        List<float[]> pts = new ArrayList<>();
        switch (ends) {
            case "zigzag": {
                int n = Math.max(2, (int) (h / 5));
                for (int i = 0; i <= n; i++) pts.add(new float[]{x + (i % 2 == 1 ? inward * endDepth : 0), h * i / n});
                break;
            }
            case "torn": {
                int n = Math.max(3, (int) (h / 3));
                for (int i = 0; i <= n; i++) pts.add(new float[]{x + inward * endDepth * rnd.next(), h * i / n});
                break;
            }
            default:
                pts.add(new float[]{x, 0});
                pts.add(new float[]{x, h});
        }
        if (!fromTop) java.util.Collections.reverse(pts);
        return pts;
    }

    /** the outline: top edge, right end, bottom edge (backwards), left end */
    Path outline(float w, float h, String seed) {
        Seeded rnd = new Seeded(seed + "edge");
        Path p = new Path();
        float endDepth = ends.equals("straight") ? 0 : Math.min(6, h / 3);
        float x0 = endDepth, x1 = w - endDepth;
        List<float[]> topE = edge(edgeTop, 0, 1, true, x0, x1, h);
        List<float[]> right = end(w, true, w, h, endDepth, rnd);
        List<float[]> bottomE = edge(edgeBottom, h, -1, false, x0, x1, h);
        List<float[]> left = end(0, false, w, h, endDepth, rnd);
        p.moveTo(topE.get(0)[0], topE.get(0)[1]);
        for (int i = 1; i < topE.size(); i++) p.lineTo(topE.get(i)[0], topE.get(i)[1]);
        if (ends.equals("straight")) p.lineTo(w, 0);
        for (float[] q : right) p.lineTo(Math.min(w, q[0]), q[1]);
        for (float[] q : bottomE) p.lineTo(q[0], q[1]);
        if (ends.equals("straight")) p.lineTo(0, h);
        for (float[] q : left) p.lineTo(q[0], q[1]);
        p.close();
        return p;
    }

    private static void glyphs(Canvas c, RectF r, String s, float size, float every, int color) {
        Paint t = new Paint(Paint.ANTI_ALIAS_FLAG);
        t.setColor(color);
        t.setTextSize(size);
        t.setTextAlign(Paint.Align.CENTER);
        Paint.FontMetrics fm = t.getFontMetrics();
        float base = r.centerY() - (fm.ascent + fm.descent) / 2;
        for (float x = r.left + every / 2; x < r.right; x += every) c.drawText(s, x, base, t);
    }

    private static final LruCache<String, Bitmap> TILES = new LruCache<String, Bitmap>(32 * 1024 * 1024) {
        @Override protected int sizeOf(String k, Bitmap b) { return b.getByteCount(); }
    };
    /** a photo pattern's picture, decoded once */
    static Bitmap tileBitmap(String t) {
        if (t == null || t.isEmpty()) return null;
        String key = t.length() + "." + t.hashCode();
        Bitmap b = TILES.get(key);
        if (b == null) {
            try { byte[] d = Base64.decode(t, Base64.DEFAULT); b = android.graphics.BitmapFactory.decodeByteArray(d, 0, d.length); } catch (Exception e) { return null; }
            if (b != null) TILES.put(key, b);
        }
        return b;
    }

    static void drawPattern(Canvas c, Part part, RectF r) {
        int base = NotebookView.parseColor(part.base, 1), ink = NotebookView.parseColor(part.ink, 1);
        Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
        p.setColor(base);
        c.drawRect(r, p);
        c.save();
        c.clipRect(r);
        float h = r.height();
        p.setColor(ink);
        switch (part.pattern) {
            case "grid":
                p.setStyle(Paint.Style.STROKE); p.setStrokeWidth(0.6f);
                for (float x = r.left; x < r.right; x += 6) c.drawLine(x, r.top, x, r.bottom, p);
                for (float y = r.top; y < r.bottom; y += 6) c.drawLine(r.left, y, r.right, y, p);
                break;
            case "lined":
                p.setStyle(Paint.Style.STROKE); p.setStrokeWidth(0.7f);
                for (float y = r.top + 5; y < r.bottom; y += 5) c.drawLine(r.left, y, r.right, y, p);
                break;
            case "dots": {
                int row = 0;
                for (float y = r.top + 4; y < r.bottom; y += 6, row++)
                    for (float x = r.left + (row % 2 == 0 ? 3 : 7); x < r.right; x += 8) c.drawCircle(x, y, 1.4f, p);
                break;
            }
            case "gingham":
                p.setAlpha((int) (255 * 0.35));
                for (float x = r.left; x < r.right; x += 10) c.drawRect(x, r.top, x + 5, r.bottom, p);
                for (float y = r.top; y < r.bottom; y += 10) c.drawRect(r.left, y, r.right, y + 5, p);
                break;
            case "stripes":
                for (float x = r.left + 8; x < r.right; x += 11) c.drawRect(x, r.top, x + 1.6f, r.bottom, p);
                break;
            case "diagonal":
                p.setStyle(Paint.Style.STROKE); p.setStrokeWidth(2.4f);
                for (float x = r.left - h; x < r.right; x += 8) c.drawLine(x, r.bottom, x + h, r.top, p);
                break;
            case "stars": glyphs(c, r, "★", h * 0.62f, Math.max(18, h * 1.6f), ink); break;
            case "flowers": glyphs(c, r, "✿", h * 0.6f, Math.max(18, h * 1.5f), ink); break;
            case "hearts": glyphs(c, r, "♥", h * 0.55f, Math.max(16, h * 1.4f), ink); break;
            case "bows": glyphs(c, r, "⋈", h * 0.6f, Math.max(18, h * 1.6f), ink); break;
            case "starline":
                p.setStyle(Paint.Style.STROKE); p.setStrokeWidth(0.6f); p.setAlpha((int) (255 * 0.7));
                c.drawLine(r.left, r.centerY(), r.right, r.centerY(), p);
                glyphs(c, r, "★", Math.max(6, h * 0.45f), Math.max(14, h * 1.8f), ink);
                break;
            case "photo": {
                Bitmap t = tileBitmap(part.tile);
                if (t != null && t.getHeight() > 0) {
                    float tw = Math.max(1, t.getWidth() * h / t.getHeight());
                    Paint q = new Paint(Paint.FILTER_BITMAP_FLAG | Paint.ANTI_ALIAS_FLAG);
                    for (float x = r.left; x < r.right; x += tw) c.drawBitmap(t, null, new RectF(x, r.top, x + tw, r.bottom), q);
                }
                break;
            }
            default: break;
        }
        c.restore();
    }

    /** the tape drawn into c at (0,0), w × h (in the canvas's units) */
    void draw(Canvas c, float w, float h, String seed) {
        w = Math.max(1, w); h = Math.max(1, h);
        int layer = c.saveLayer(0, 0, w, h, null);
        c.clipPath(outline(w, h, seed));
        if (bottom != null) {
            float sy = Math.round(h * split);
            drawPattern(c, top, new RectF(0, 0, w, sy));
            drawPattern(c, bottom, new RectF(0, sy, w, h));
        } else drawPattern(c, top, new RectF(0, 0, w, h));
        // lace: little holes along scalloped edges
        Paint clear = new Paint(Paint.ANTI_ALIAS_FLAG);
        clear.setXfermode(new PorterDuffXfermode(PorterDuff.Mode.CLEAR));
        String[] kinds = {edgeTop, edgeBottom};
        float[] ys = {0, h}, dirs = {1, -1};
        for (int k = 0; k < 2; k++) if (kinds[k].equals("lace")) {
            float r = Math.max(4, h * 0.2f);
            for (float x = r; x < w; x += r * 2) c.drawCircle(x, ys[k] + dirs[k] * r * 0.55f, 1.3f, clear);
        }
        // stickers: little shapes scattered along the tape
        if (!stickers.equals("none")) {
            Seeded rnd = new Seeded(seed + "st");
            float every = stickers.equals("many") ? 26 : 60;
            String[] marks = {"✦", "★", "✿", "♥", "●", "✧"};
            String[] tints = {"#e58fb3", "#7cc4e8", "#b5d56a", "#f5a623", "#8e7cc3", "#e04557"};
            Paint t = new Paint(Paint.ANTI_ALIAS_FLAG);
            t.setTextAlign(Paint.Align.CENTER);
            for (float x = every * (0.3f + rnd.next() * 0.5f); x < w - 6; ) {
                String m = marks[(int) (rnd.next() * marks.length) % marks.length];
                t.setColor(NotebookView.parseColor(tints[(int) (rnd.next() * tints.length) % tints.length], 1));
                float size = h * (0.38f + rnd.next() * 0.3f);
                t.setTextSize(size);
                Paint.FontMetrics fm = t.getFontMetrics();
                c.drawText(m, x, h * (0.2f + rnd.next() * 0.6f) - (fm.ascent + fm.descent) / 2, t);
                x += every * (0.7f + rnd.next() * 0.6f);
            }
        }
        c.restoreToCount(layer);
    }

    /** the tape as a picture (scale px per unit) */
    Bitmap bitmap(float w, float h, String seed, float scale) {
        int bw = Math.max(1, (int) Math.ceil(w * scale)), bh = Math.max(1, (int) Math.ceil(h * scale));
        Bitmap b = Bitmap.createBitmap(bw, bh, Bitmap.Config.ARGB_8888);
        Canvas c = new Canvas(b);
        c.scale(scale, scale);
        draw(c, w, h, seed);
        return b;
    }

    /** a PNG of the tape (base64), kept in the item for exports made elsewhere, like the iPad does; "" if too big */
    String previewPng(float w, float h, String seed) {
        boolean photo = "photo".equals(top.pattern) || bottom != null && "photo".equals(bottom.pattern);
        float sharpest = (float) Math.min(8190 / Math.max(1, Math.max(w, h)), Math.sqrt(6_000_000 / Math.max(1, w * h)));
        for (int s = 3; s >= 1; s--) {
            try {
                Bitmap b = bitmap(w, h, seed, Math.min(s, sharpest));
                ByteArrayOutputStream out = new ByteArrayOutputStream();
                b.compress(Bitmap.CompressFormat.PNG, 100, out);
                b.recycle();
                String t = Base64.encodeToString(out.toByteArray(), Base64.NO_WRAP);
                if (t.length() < (photo && s > 2 ? 250_000 : 400_000)) return t;
            } catch (Throwable t) { return ""; }
        }
        return "";
    }

    private static final LruCache<String, Bitmap> CACHE = new LruCache<String, Bitmap>(24 * 1024 * 1024) {
        @Override protected int sizeOf(String k, Bitmap b) { return b.getByteCount(); }
    };

    /** a laid tape on the page: turned about its top-left corner, see-through as chosen; peeked: a dashed outline */
    static void drawItem(Canvas c, EdObj o) {
        JSONObject d = o.j.optJSONObject("data");
        if (d == null) return;
        Washi st = new Washi(d.optJSONObject("washi"));
        float w = (float) Math.max(1, o.w), h = (float) Math.max(1, o.h);
        c.save();
        c.translate((float) o.x, (float) o.y);
        if (o.rot != 0) c.rotate((float) o.rot);
        if (d.optBoolean("revealed", false)) {
            Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
            int ink = NotebookView.parseColor(st.top.ink, 1);
            if (Color.red(ink) + Color.green(ink) + Color.blue(ink) > 600) ink = Color.rgb(140, 140, 140);
            p.setColor(ink); p.setAlpha(20);
            Path ol = st.outline(w, h, o.id);
            c.drawPath(ol, p);
            p.setStyle(Paint.Style.STROKE); p.setStrokeWidth(1.2f); p.setAlpha(255);
            p.setPathEffect(new android.graphics.DashPathEffect(new float[]{5, 4}, 0));
            c.drawPath(ol, p);
            c.restore();
            return;
        }
        String key = o.id + "|" + o.j.optString("updatedAt") + "|" + Math.round(w) + "x" + Math.round(h);
        Bitmap b = CACHE.get(key);
        if (b == null || b.isRecycled()) {
            b = st.bitmap(w, h, o.id, 3);
            CACHE.put(key, b);
        }
        Paint bp = new Paint(Paint.FILTER_BITMAP_FLAG | Paint.ANTI_ALIAS_FLAG);
        bp.setAlpha((int) (255 * Math.max(0.1, Math.min(1, st.opacity))));
        c.drawBitmap(b, null, new RectF(0, 0, w, h), bp);
        c.restore();
    }
}
