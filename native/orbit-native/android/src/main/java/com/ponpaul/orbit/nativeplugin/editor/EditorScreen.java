package com.ponpaul.orbit.nativeplugin.editor;

import android.annotation.SuppressLint;
import android.app.Activity;
import android.content.Intent;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Color;
import android.graphics.RectF;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.net.Uri;
import android.util.Base64;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.FrameLayout;
import android.widget.HorizontalScrollView;
import android.widget.LinearLayout;
import android.widget.PopupWindow;
import android.widget.ScrollView;
import android.widget.SeekBar;
import android.widget.TextView;
import android.widget.Toast;
import androidx.core.content.FileProvider;
import java.io.File;
import java.io.FileOutputStream;
import java.util.HashMap;
import java.util.Iterator;
import java.util.Map;
import org.json.JSONArray;
import org.json.JSONObject;

/** the notebook editor, laid out like the iPad's: the top row (back, title, page counter, ⋯), the tool bar
 *  (tools, colours, sizes, undo / redo) and the pages underneath */
@SuppressLint("ViewConstructor")
public final class EditorScreen extends FrameLayout {
    /** leaving Orbit: the last strokes are saved now, not 350 ms later (Android may stop the app meanwhile) */
    public void saveNow() { model.flush(); }

    public interface Host {
        void save(String json);
        void command(JSONObject cmd);
        void closed(String reason, String pageId, JSONObject tools);
    }

    final EdConfig cfg;
    final EdModel model = new EdModel();
    final NotebookView pages;
    private final Host host;
    private final float dp;
    private final int accent, ink, panel, line, desk;
    private final LinearLayout bar = new LinearLayout(getContext());
    /** colours, sizes and undo / redo: beside the tools on a tablet, a row of their own on a phone */
    private final LinearLayout opts = new LinearLayout(getContext());
    private LinearLayout target;
    private final FrameLayout bottom = new FrameLayout(getContext());
    private boolean phone;
    private int barsFor = -1;
    private final FrameLayout top = new FrameLayout(getContext());
    private TextView counter;
    private View undoBtn, redoBtn;
    private int topInsetPx;
    private boolean closedOnce;
    EditorSelfTest test;
    public static void setSelfTest(boolean on) { EditorSelfTest.on = on; }

    public static EditorScreen open(Activity a, JSONObject config, Host host) {
        EdConfig cfg = EdConfig.parse(config);
        EditorScreen s = new EditorScreen(a, cfg, host);
        JSONArray objs = config.optJSONArray("objects");
        if (objs != null) s.model.load(objs);
        ViewGroup root = a.findViewById(android.R.id.content);
        root.addView(s, new LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.MATCH_PARENT));
        if (EditorSelfTest.on) { s.test = new EditorSelfTest(s); s.post(s.test::run); }
        return s;
    }

    private EditorScreen(Activity a, EdConfig cfg, Host host) {
        super(a);
        this.cfg = cfg;
        this.host = host;
        dp = getResources().getDisplayMetrics().density;
        accent = NotebookView.parseColor(cfg.accent, 1);
        ink = cfg.dark ? Color.rgb(242, 242, 247) : Color.rgb(29, 29, 31);
        panel = cfg.dark ? Color.rgb(44, 44, 46) : Color.WHITE;
        line = cfg.dark ? Color.argb(60, 255, 255, 255) : Color.argb(30, 0, 0, 0);
        desk = cfg.dark ? Color.rgb(18, 18, 23) : Color.rgb(246, 246, 246);
        setBackgroundColor(desk);
        setClickable(true);
        OrbitShell.systemBars(a, desk, desk, cfg.dark);
        pages = new NotebookView(a, cfg, model);
        addView(pages, new LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.MATCH_PARENT));
        model.saver = (put, del) -> {
            try {
                JSONObject o = new JSONObject();
                o.put("put", put);
                o.put("del", del);
                host.save(o.toString());
                if (test != null) test.saved();
            } catch (Exception ignored) {}
        };
        if (cfg.isInk(cfg.tool)) pages.tool = cfg.tool; else pages.tool = cfg.penType;
        pages.listener = new NotebookView.Listener() {
            @Override public void pageChanged(int i) { updateCounter(); }
            @Override public void changed() { updateUndo(); }
            @Override public void stylusSeen() {}
            @Override public void selection(RectF r) { showSelectionBar(r); }
            @Override public void textTap(EdConfig.Page p, double x, double y, EdObj existing) { startTyping(p, x, y, existing); }
        };
        buildTop();
        buildBar();
        addView(top, new LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.WRAP_CONTENT, Gravity.TOP));
        setOnApplyWindowInsetsListener((v, ins) -> {
            topInsetPx = ins.getSystemWindowInsetTop();
            bottomInsetPx = ins.getSystemWindowInsetBottom();
            top.setPadding(0, topInsetPx, 0, 0);
            barsFor = -1;
            if (getWidth() > 0) layoutBars(getWidth());
            return ins;
        });
        pages.topInset = 112 * dp;
        requestApplyInsets();
    }

    // MARK: building the bars

    private GradientDrawable round(int fill, float radiusDp, boolean border) {
        GradientDrawable g = new GradientDrawable();
        g.setColor(fill);
        g.setCornerRadius(radiusDp * dp);
        if (border) g.setStroke((int) Math.max(1, dp), line);
        return g;
    }

    private View iconButton(String icon, String label, Runnable tap) {
        TextView b = new TextView(getContext());
        Icon ic = new Icon(icon, 20 * dp, ink);
        b.setBackground(null);
        b.setCompoundDrawablesWithIntrinsicBounds(null, null, null, null);
        FrameLayout f = new FrameLayout(getContext());
        View iv = new View(getContext());
        iv.setBackground(ic);
        f.addView(iv, new LayoutParams((int) (20 * dp), (int) (20 * dp), Gravity.CENTER));
        f.setContentDescription(label);
        f.setOnClickListener(v -> tap.run());
        f.setTag(ic);
        return f;
    }

    private LinearLayout capsule() {
        LinearLayout l = new LinearLayout(getContext());
        l.setOrientation(LinearLayout.HORIZONTAL);
        l.setGravity(Gravity.CENTER_VERTICAL);
        l.setBackground(round(cfg.dark ? Color.rgb(44, 44, 46) : Color.WHITE, 20, true));
        l.setPadding((int) (4 * dp), 0, (int) (4 * dp), 0);
        return l;
    }

    private void addSquare(LinearLayout l, View v, float sizeDp) {
        l.addView(v, new LinearLayout.LayoutParams((int) (sizeDp * dp), (int) (sizeDp * dp)));
    }

    private void buildTop() {
        LinearLayout row = new LinearLayout(getContext());
        row.setOrientation(LinearLayout.HORIZONTAL);
        row.setGravity(Gravity.CENTER_VERTICAL);
        row.setPadding((int) (16 * dp), (int) (8 * dp), (int) (16 * dp), 0);
        // back
        LinearLayout left = capsule();
        addSquare(left, iconButton("chevron-left", "Back", () -> close("back")), 40);
        addSquare(left, iconButton("panel-left", "Pages", this::togglePages), 40);
        row.addView(left, new LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, (int) (40 * dp)));
        // title
        TextView title = new TextView(getContext());
        title.setText(cfg.title.isEmpty() ? "Untitled" : cfg.title);
        title.setTextSize(TypedValue.COMPLEX_UNIT_SP, 15);
        title.setTypeface(Typeface.create("sans-serif-medium", Typeface.NORMAL));
        title.setTextColor(ink);
        title.setSingleLine(true);
        title.setEllipsize(android.text.TextUtils.TruncateAt.END);
        title.setGravity(Gravity.CENTER_VERTICAL);
        title.setPadding((int) (14 * dp), 0, (int) (14 * dp), 0);
        title.setBackground(round(cfg.dark ? Color.rgb(44, 44, 46) : Color.WHITE, 12, true));
        LinearLayout.LayoutParams tp = new LinearLayout.LayoutParams(0, (int) (40 * dp), 1);
        tp.setMargins((int) (10 * dp), 0, (int) (10 * dp), 0);
        row.addView(title, tp);
        // page counter
        LinearLayout pagesCap = capsule();
        prevBtn = iconButton("chevron-left", "Previous page", () -> pages.goTo(pages.currentPage() - 1, true));
        addSquare(pagesCap, prevBtn, 36);
        counter = new TextView(getContext());
        counter.setTextColor(ink);
        counter.setTextSize(TypedValue.COMPLEX_UNIT_SP, 14);
        counter.setGravity(Gravity.CENTER);
        counter.setPadding((int) (4 * dp), 0, (int) (4 * dp), 0);
        pagesCap.addView(counter, new LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.MATCH_PARENT));
        nextBtn = iconButton("chevron-right", "Next page", () -> pages.goTo(pages.currentPage() + 1, true));
        addSquare(pagesCap, nextBtn, 36);
        counter.setOnClickListener(v -> togglePages());
        row.addView(pagesCap, new LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, (int) (40 * dp)));
        // record (what's said is kept with the notebook, and written out as text)
        recCap = capsule();
        recBtn = iconButton("mic", "Record audio", this::toggleRecording);
        addSquare(recCap, recBtn, 40);
        recTime = new TextView(getContext());
        recTime.setTextColor(Color.WHITE);
        recTime.setTextSize(TypedValue.COMPLEX_UNIT_SP, 13);
        recTime.setTypeface(Typeface.create("sans-serif-medium", Typeface.NORMAL));
        recTime.setGravity(Gravity.CENTER_VERTICAL);
        recTime.setPadding(0, 0, (int) (10 * dp), 0);
        recTime.setVisibility(GONE);
        recCap.addView(recTime, new LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.MATCH_PARENT));
        LinearLayout.LayoutParams rp = new LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, (int) (40 * dp));
        rp.setMargins((int) (8 * dp), 0, 0, 0);
        row.addView(recCap, rp);
        showRecording();
        // ⋯
        LinearLayout more = capsule();
        View m = iconButton("ellipsis", "More", null);
        m.setOnClickListener(this::openMore);
        addSquare(more, m, 40);
        LinearLayout.LayoutParams mp = new LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, (int) (40 * dp));
        mp.setMargins((int) (8 * dp), 0, 0, 0);
        row.addView(more, mp);
        LinearLayout col = new LinearLayout(getContext());
        col.setOrientation(LinearLayout.VERTICAL);
        col.addView(row);
        topCol = col;
        top.addView(col);
        updateCounter();
    }

    private LinearLayout topCol;
    private View prevBtn, nextBtn;

    /** undo / redo: pinned at the end of the bar, never scrolled away */
    private final LinearLayout undoBox = new LinearLayout(getContext());

    /** a bar: the rows scroll sideways when they don't fit; undo / redo (withUndo) stay at its end */
    private View strip(boolean withUndo, LinearLayout... rows) {
        LinearLayout row = new LinearLayout(getContext());
        row.setGravity(Gravity.CENTER_VERTICAL);
        for (LinearLayout r : rows) {
            if (r.getParent() != null) ((ViewGroup) r.getParent()).removeView(r);
            r.setOrientation(LinearLayout.HORIZONTAL);
            r.setGravity(Gravity.CENTER_VERTICAL);
            row.addView(r, new LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, (int) (52 * dp)));
        }
        row.setPadding((int) (8 * dp), 0, (int) (8 * dp), 0);
        HorizontalScrollView hs = new HorizontalScrollView(getContext());
        hs.setHorizontalScrollBarEnabled(false);
        hs.setFillViewport(phone);
        // more past the edge: it fades out there
        hs.setHorizontalFadingEdgeEnabled(true);
        hs.setFadingEdgeLength((int) (28 * dp));
        hs.addView(row, new FrameLayout.LayoutParams(LayoutParams.WRAP_CONTENT, (int) (52 * dp)));
        LinearLayout outer = new LinearLayout(getContext());
        outer.setGravity(Gravity.CENTER_VERTICAL);
        outer.addView(hs, new LinearLayout.LayoutParams(0, (int) (52 * dp), 1));
        if (withUndo) {
            if (undoBox.getParent() != null) ((ViewGroup) undoBox.getParent()).removeView(undoBox);
            undoBox.setOrientation(LinearLayout.HORIZONTAL);
            undoBox.setGravity(Gravity.CENTER_VERTICAL);
            undoBox.setPadding((int) (4 * dp), 0, (int) (8 * dp), 0);
            outer.addView(undoBox, new LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, (int) (52 * dp)));
        }
        outer.setBackground(round(panel, 14, false));
        outer.setElevation(3 * dp);
        outer.setClipToOutline(true);
        return outer;
    }

    /** tablet: one bar under the top row · phone (and a folded foldable): tools along the bottom, colours above */
    private void layoutBars(int widthPx) {
        boolean ph = widthPx / dp < 600;
        if (ph == phone && barsFor >= 0) return;
        phone = ph;
        barsFor = widthPx;
        // a phone: the page counter alone (tap: the pages), so the title has room
        prevBtn.setVisibility(phone ? GONE : VISIBLE);
        nextBtn.setVisibility(phone ? GONE : VISIBLE);
        counter.setPadding((int) ((phone ? 12 : 4) * dp), 0, (int) ((phone ? 12 : 4) * dp), 0);
        // take the old strips away
        while (topCol.getChildCount() > 1) topCol.removeViewAt(1);
        bottom.removeAllViews();
        if (bottom.getParent() == null) addView(bottom, new LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.WRAP_CONTENT, Gravity.BOTTOM));
        if (!phone) {
            LinearLayout.LayoutParams sp = new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, (int) (52 * dp));
            sp.setMargins((int) (16 * dp), (int) (10 * dp), (int) (16 * dp), 0);
            topCol.addView(strip(true, bar, opts), sp);
            pages.topInset = topInsetPx + 112 * dp;
            pages.bottomInset = 0;
        } else {
            LinearLayout col = new LinearLayout(getContext());
            col.setOrientation(LinearLayout.VERTICAL);
            LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, (int) (52 * dp));
            lp.setMargins((int) (10 * dp), 0, (int) (10 * dp), (int) (8 * dp));
            col.addView(strip(true, opts), lp);
            col.addView(strip(false, bar), lp);
            col.setPadding(0, 0, 0, bottomInsetPx);
            bottom.addView(col);
            pages.topInset = topInsetPx + 56 * dp;
            pages.bottomInset = bottomInsetPx + 128 * dp;
        }
        buildBar();
        pages.insetsChanged();
    }
    private int bottomInsetPx;

    @Override protected void onSizeChanged(int w, int h, int ow, int oh) {
        super.onSizeChanged(w, h, ow, oh);
        post(() -> layoutBars(w));
    }

    private static String penIcon(String pen) {
        switch (pen) {
            case "brush": return "paintbrush";
            case "pen": return "pen-line";
            case "ballpoint": return "pencil-line";
            default: return "pen-tool";
        }
    }

    /** the tool bar: tools · colours · sizes · undo / redo */
    void buildBar() {
        bar.removeAllViews();
        opts.removeAllViews();
        target = bar;
        String t = pages.tool;
        String[][] tools = {
            {"lasso", "lasso", "Lasso"},
            {"hand", "hand", "Hand"},
            {"pen", penIcon(cfg.penType), "Pen (tap again for pens)"},
            {"pencil", "pencil", "Pencil"},
            {"highlighter", "highlighter", "Highlighter"},
            {"laser", "wand-sparkles", "Laser pointer (tap again for options)"},
            {"eraser", "eraser", "Eraser (tap again for options)"},
            {"text", "type", "Text (tap again for options)"},
            {"shape", "shapes", "Shapes (tap again for shapes)"},
            {"tape", "bandage", "Washi tape (tap again to customise)"},
        };
        for (String[] k : tools) {
            boolean on = k[0].equals("pen") ? isPen(t) : k[0].equals(t);
            View b = iconButton(k[1], k[2], null);
            if (on) b.setBackground(circle(accent, 0.28f));
            b.setOnClickListener(v -> tapTool(k[0], v, on));
            // a phone: a little smaller, so most tools show (the rest scroll, with a fade at the edge)
            addSquare(target, b, phone ? 40 : 44);
            gap(phone ? 1 : 4);
        }
        // pictures, stickers, cards, tape… : the classic editor (the same notebook, same page)
        View more = iconButton("image-plus", "Pictures, stickers & more", null);
        more.setOnClickListener(this::openAdd);
        addSquare(target, more, phone ? 40 : 44);
        target = opts;
        if (!phone) divider();
        // colours of the ink in use (highlighter: its own)
        String it = isInk(t) ? (isPen(t) ? cfg.penType : t) : cfg.penType;
        EdConfig.InkOpt cur = cfg.ink.get(it);
        if ("tape".equals(t)) {
            // washi: how it looks, and Customise
            View look = drawn(cv -> {
                Washi now = pages.washiStyle();
                float k = cv.getHeight() / (float) Math.max(10, now.width);
                cv.save();
                cv.scale(k, k);
                now.draw(cv, cv.getWidth() / k, (float) now.width, "preview");
                cv.restore();
            });
            look.setContentDescription("Washi tape look");
            look.setOnClickListener(this::openTapePanel);
            LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams((int) (70 * dp), (int) (18 * dp));
            lp.setMargins((int) (4 * dp), 0, (int) (8 * dp), 0);
            target.addView(look, lp);
            TextView cust = new TextView(getContext());
            cust.setText("Customise");
            cust.setTextColor(ink);
            cust.setTextSize(TypedValue.COMPLEX_UNIT_SP, 14);
            cust.setGravity(Gravity.CENTER);
            cust.setPadding((int) (12 * dp), 0, (int) (12 * dp), 0);
            cust.setBackground(round(cfg.dark ? Color.rgb(58, 58, 60) : Color.rgb(238, 238, 239), 10, false));
            cust.setOnClickListener(this::openTapePanel);
            target.addView(cust, new LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, (int) (34 * dp)));
            cur = null;
        } else if ("laser".equals(t)) {
            // the laser: its own colours (and no sizes)
            String now = pages.laserColour();
            for (String c : LASER_COLOURS) {
                boolean on = c.equalsIgnoreCase(now);
                View dot = new View(getContext());
                GradientDrawable g = new GradientDrawable();
                g.setShape(GradientDrawable.OVAL);
                g.setColor(NotebookView.parseColor(c, 1));
                if (on) g.setStroke((int) (3 * dp), cfg.dark ? Color.rgb(44, 44, 46) : Color.WHITE);
                FrameLayout f = new FrameLayout(getContext());
                if (on) f.setBackground(circle(accent, 0.9f));
                f.addView(dot, new LayoutParams((int) (on ? 26 * dp : 24 * dp), (int) (on ? 26 * dp : 24 * dp), Gravity.CENTER));
                dot.setBackground(g);
                f.setContentDescription("Laser colour " + c);
                f.setOnClickListener(v -> { pages.setLaser(c, null); buildBar(); });
                addSquare(target, f, 36);
                gap(2);
            }
            cur = null;
        } else if ("text".equals(t) || "shape".equals(t)) {
            // text and shapes: their own colour (and no ink sizes)
            org.json.JSONObject o = "text".equals(t) ? cfg.text : cfg.shape;
            String key = "text".equals(t) ? "color" : "stroke";
            for (int i = 0; i < Math.min(6, cfg.inkPalette.size()); i++) {
                String c = cfg.inkPalette.get(i);
                boolean on = c.equalsIgnoreCase(o.optString(key, "#1d1d1f"));
                View dot = new View(getContext());
                GradientDrawable g = new GradientDrawable();
                g.setShape(GradientDrawable.OVAL);
                g.setColor(NotebookView.parseColor(c, 1));
                if (on) g.setStroke((int) (3 * dp), cfg.dark ? Color.rgb(44, 44, 46) : Color.WHITE);
                FrameLayout f = new FrameLayout(getContext());
                if (on) f.setBackground(circle(accent, 0.9f));
                f.addView(dot, new LayoutParams((int) (on ? 26 * dp : 24 * dp), (int) (on ? 26 * dp : 24 * dp), Gravity.CENTER));
                dot.setBackground(g);
                f.setContentDescription("Colour " + c);
                f.setOnClickListener(v -> { try { o.put(key, c); } catch (Exception ignored) {} buildBar(); });
                addSquare(target, f, 36);
                gap(2);
            }
            cur = null;
            divider();
        } else {
        java.util.List<String> pal = "highlighter".equals(it) ? cfg.highlighterPalette : cfg.inkPalette;
        for (int i = 0; i < Math.min(6, pal.size()); i++) {
            String c = pal.get(i);
            boolean on = cur != null && c.equalsIgnoreCase(cur.color);
            View dot = new View(getContext());
            GradientDrawable g = new GradientDrawable();
            g.setShape(GradientDrawable.OVAL);
            g.setColor(NotebookView.parseColor(c, 1));
            if (on) g.setStroke((int) (3 * dp), cfg.dark ? Color.rgb(44, 44, 46) : Color.WHITE);
            FrameLayout f = new FrameLayout(getContext());
            if (on) f.setBackground(circle(accent, 0.9f));
            f.addView(dot, new LayoutParams((int) (on ? 26 * dp : 24 * dp), (int) (on ? 26 * dp : 24 * dp), Gravity.CENTER));
            dot.setBackground(g);
            f.setContentDescription("Colour " + c);
            final EdConfig.InkOpt cc = cur;
            f.setOnClickListener(v -> { if (cc != null) cc.color = c; if (!isInk(pages.tool)) pages.tool = it; buildBar(); });
            addSquare(target, f, 36);
            gap(2);
        }
        divider();
        }
        // three sizes
        final EdConfig.InkOpt sizesOf = cur;
        if (cur != null) for (int i = 0; i < 3; i++) {
            double s = sizesOf.sizes[i];
            boolean on = Math.abs(sizesOf.size - s) < 0.01;
            FrameLayout f = new FrameLayout(getContext());
            if (on) f.setBackground(roundSel());
            View d = new View(getContext());
            GradientDrawable g = new GradientDrawable();
            g.setShape(GradientDrawable.OVAL);
            g.setColor(ink);
            d.setBackground(g);
            int px = (int) (Math.max(4, Math.min(16, 4 + i * 5)) * dp);
            f.addView(d, new LayoutParams(px, px, Gravity.CENTER));
            f.setContentDescription("Size " + (i + 1));
            final int k = i;
            f.setOnClickListener(v -> {
                if (on) openSizeSlider(v, sizesOf, k); else { sizesOf.size = s; buildBar(); }
            });
            addSquare(target, f, 40);
            gap(2);
        }
        undoBox.removeAllViews();
        View sep = new View(getContext());
        sep.setBackgroundColor(line);
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams((int) Math.max(1, dp), (int) (28 * dp));
        lp.setMargins(0, 0, (int) (6 * dp), 0);
        undoBox.addView(sep, lp);
        undoBtn = iconButton("undo-2", "Undo", () -> { model.undo(); updateUndo(); });
        redoBtn = iconButton("redo-2", "Redo", () -> { model.redo(); updateUndo(); });
        addSquare(undoBox, undoBtn, 44);
        addSquare(undoBox, redoBtn, 44);
        updateUndo();
    }

    private boolean isPen(String t) { for (String p : EdConfig.PENS) if (p.equals(t)) return true; return false; }
    private boolean isInk(String t) { return cfg.isInk(t); }

    private GradientDrawable circle(int c, float alpha) {
        GradientDrawable g = new GradientDrawable();
        g.setShape(GradientDrawable.OVAL);
        g.setColor(Color.argb((int) (alpha * 255), Color.red(c), Color.green(c), Color.blue(c)));
        return g;
    }
    private GradientDrawable roundSel() {
        GradientDrawable g = new GradientDrawable();
        g.setCornerRadius(12 * dp);
        g.setColor(Color.argb(70, Color.red(accent), Color.green(accent), Color.blue(accent)));
        return g;
    }

    private void gap(float d) { target.addView(new View(getContext()), new LinearLayout.LayoutParams((int) (d * dp), 1)); }
    private void divider() {
        View v = new View(getContext());
        v.setBackgroundColor(line);
        LinearLayout.LayoutParams p = new LinearLayout.LayoutParams((int) Math.max(1, dp), (int) (28 * dp));
        p.setMargins((int) (10 * dp), 0, (int) (10 * dp), 0);
        target.addView(v, p);
    }

    private void tapTool(String k, View v, boolean wasOn) {
        if (k.equals("pen")) {
            if (wasOn) { openPenPanel(v); return; }
            pages.tool = cfg.penType;
        } else if (k.equals("eraser") && wasOn) {
            openEraserPanel(v);
            return;
        } else if (k.equals("shape") && wasOn) {
            openShapePanel(v);
            return;
        } else if (k.equals("text") && wasOn) {
            openTextPanel(v);
            return;
        } else if (k.equals("tape") && wasOn) {
            openTapePanel(v);
            return;
        } else if (k.equals("laser") && wasOn) {
            openLaserPanel(v);
            return;
        } else pages.tool = k;
        finishTyping();
        if (!"lasso".equals(pages.tool)) pages.clearSelection();
        cfg.tool = pages.tool;
        buildBar();
    }

    private void updateUndo() {
        if (undoBtn == null) return;
        undoBtn.setAlpha(model.canUndo() ? 1f : 0.3f);
        redoBtn.setAlpha(model.canRedo() ? 1f : 0.3f);
    }

    private void updateCounter() {
        if (counter != null) counter.setText((pages.currentPage() + 1) + " / " + cfg.pages.size());
    }

    // MARK: the page sidebar (thumbnails; tap to go there, hold for the page's menu)

    private ScrollView pagesPanel;

    private void togglePages() {
        if (pagesPanel != null) { removeView(pagesPanel); pagesPanel = null; return; }
        ScrollView sv = new ScrollView(getContext());
        LinearLayout col = new LinearLayout(getContext());
        col.setOrientation(LinearLayout.VERTICAL);
        col.setGravity(Gravity.CENTER_HORIZONTAL);
        col.setPadding((int) (14 * dp), (int) (12 * dp), (int) (14 * dp), (int) (24 * dp));
        sv.addView(col);
        sv.setBackground(round(panel, 0, false));
        sv.setElevation(8 * dp);
        int tw = (int) (120 * dp);
        for (int i = 0; i < cfg.pages.size(); i++) {
            final int k = i;
            EdConfig.Page p = cfg.pages.get(i);
            android.widget.ImageView iv = new android.widget.ImageView(getContext());
            boolean cur = i == pages.currentPage();
            GradientDrawable g = new GradientDrawable();
            g.setColor(Color.WHITE);
            g.setStroke((int) ((cur ? 2.5f : 1) * dp), cur ? accent : line);
            iv.setBackground(g);
            iv.setPadding((int) dp, (int) dp, (int) dp, (int) dp);
            iv.setContentDescription("Page " + (i + 1));
            iv.setOnClickListener(v -> { pages.goTo(k, true); togglePages(); });
            iv.setOnLongClickListener(v -> { pages.goTo(k, false); openMore(v); return true; });
            int th = (int) (tw * p.h / p.w);
            col.addView(iv, new LinearLayout.LayoutParams(tw, th));
            TextView n = label((i + 1) + (p.flagged ? "  ⚑" : ""), false);
            n.setTextSize(TypedValue.COMPLEX_UNIT_SP, 12);
            n.setGravity(Gravity.CENTER);
            col.addView(n);
            // drawn a few at a time, so a long notebook opens the panel at once
            postDelayed(() -> { if (pagesPanel == sv) iv.setImageBitmap(pages.thumb(p, tw)); }, 30L * Math.abs(i - pages.currentPage()));
        }
        LayoutParams lp = new LayoutParams((int) (150 * dp), LayoutParams.MATCH_PARENT, Gravity.START);
        lp.topMargin = (int) (pages.topInset - 8 * dp);
        lp.bottomMargin = (int) pages.bottomInset;
        addView(sv, lp);
        pagesPanel = sv;
        // the current page in view
        sv.post(() -> sv.scrollTo(0, (int) (pages.currentPage() * (tw * 1.45 + 20 * dp))));
    }

    // MARK: panels (popovers under what you tapped, like the iPad's)

    private PopupWindow popup(View content, View anchor, int widthDp) {
        LinearLayout box = new LinearLayout(getContext());
        box.setOrientation(LinearLayout.VERTICAL);
        box.setBackground(round(panel, 16, true));
        box.setElevation(10 * dp);
        box.setPadding((int) (16 * dp), (int) (14 * dp), (int) (16 * dp), (int) (14 * dp));
        box.addView(content);
        PopupWindow w = new PopupWindow(box, (int) (widthDp * dp), ViewGroup.LayoutParams.WRAP_CONTENT, true);
        w.setElevation(10 * dp);
        w.setOutsideTouchable(true);
        w.setOnDismissListener(this::buildBar);
        w.showAsDropDown(anchor, 0, (int) (6 * dp));
        return w;
    }

    private TextView label(String s, boolean head) {
        TextView t = new TextView(getContext());
        t.setText(head ? s.toUpperCase() : s);
        t.setTextColor(head ? Color.argb(140, Color.red(ink), Color.green(ink), Color.blue(ink)) : ink);
        t.setTextSize(TypedValue.COMPLEX_UNIT_SP, head ? 12 : 15);
        if (head) t.setTypeface(Typeface.create("sans-serif-medium", Typeface.NORMAL));
        t.setPadding(0, (int) ((head ? 10 : 6) * dp), 0, (int) (6 * dp));
        return t;
    }

    /** a row of choices; the one in use is lit (an iPad segmented control) */
    private LinearLayout segments(String[] titles, int selected, java.util.function.IntConsumer pick) {
        LinearLayout l = new LinearLayout(getContext());
        l.setBackground(round(cfg.dark ? Color.rgb(58, 58, 60) : Color.rgb(238, 238, 239), 9, false));
        l.setPadding((int) (2 * dp), (int) (2 * dp), (int) (2 * dp), (int) (2 * dp));
        TextView[] all = new TextView[titles.length];
        for (int i = 0; i < titles.length; i++) {
            TextView t = new TextView(getContext());
            t.setText(titles[i]);
            t.setGravity(Gravity.CENTER);
            t.setTextColor(ink);
            t.setTextSize(TypedValue.COMPLEX_UNIT_SP, 13);
            final int k = i;
            t.setOnClickListener(v -> {
                for (int j = 0; j < all.length; j++) all[j].setBackground(j == k ? round(panel, 7, false) : null);
                pick.accept(k);
            });
            if (i == selected) t.setBackground(round(panel, 7, false));
            all[i] = t;
            l.addView(t, new LinearLayout.LayoutParams(0, (int) (32 * dp), 1));
        }
        return l;
    }

    private SeekBar slider(double value, double min, double max, java.util.function.DoubleConsumer changed) {
        SeekBar s = new SeekBar(getContext());
        s.setMax(1000);
        s.setProgress((int) Math.round((value - min) / (max - min) * 1000));
        s.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener() {
            @Override public void onProgressChanged(SeekBar b, int p, boolean user) { if (user) changed.accept(min + (max - min) * p / 1000.0); }
            @Override public void onStartTrackingTouch(SeekBar b) {}
            @Override public void onStopTrackingTouch(SeekBar b) {}
        });
        return s;
    }

    private void openPenPanel(View anchor) {
        LinearLayout c = new LinearLayout(getContext());
        c.setOrientation(LinearLayout.VERTICAL);
        c.addView(label("Pen", true));
        String[] names = {"Fountain", "Pen", "Ballpoint", "Brush"};
        int sel = 0;
        for (int i = 0; i < EdConfig.PENS.length; i++) if (EdConfig.PENS[i].equals(cfg.penType)) sel = i;
        c.addView(segments(names, sel, k -> { cfg.penType = EdConfig.PENS[k]; pages.tool = cfg.penType; cfg.tool = pages.tool; }));
        c.addView(label("Size", true));
        EdConfig.InkOpt o = cfg.ink.get(cfg.penType);
        if (o != null) c.addView(slider(o.size, 0.5, 12, v -> { EdConfig.InkOpt cur = cfg.ink.get(cfg.penType); if (cur != null) cur.size = Math.round(v * 10) / 10.0; }));
        // scribble over ink to erase it (as on iPad; on unless turned off here)
        android.widget.Switch sw = new android.widget.Switch(getContext());
        sw.setText("Scratch to erase");
        sw.setTextColor(ink);
        sw.setTextSize(TypedValue.COMPLEX_UNIT_SP, 15);
        sw.setChecked(Scratch.on(getContext()));
        sw.setPadding(0, (int) (10 * dp), 0, (int) (2 * dp));
        sw.setOnCheckedChangeListener((b, v) -> Scratch.set(getContext(), v));
        c.addView(sw, new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT));
        TextView hint = label("Scribble back and forth over ink to erase it.", false);
        hint.setTextSize(TypedValue.COMPLEX_UNIT_SP, 12);
        hint.setAlpha(0.6f);
        c.addView(hint);
        popup(c, anchor, 320);
    }

    /** a small view that draws something (the tape panel's tiles) */
    private View drawn(java.util.function.Consumer<android.graphics.Canvas> f) {
        return new View(getContext()) {
            @Override protected void onDraw(android.graphics.Canvas c) { f.accept(c); }
        };
    }

    /** washi tape: pattern, colours, edges, ends, width, stickers (the iPad's Customise panel, in short) */
    private void openTapePanel(View anchor) {
        Washi st = pages.washiStyle();
        LinearLayout c = new LinearLayout(getContext());
        c.setOrientation(LinearLayout.VERTICAL);
        // the tape as it is now
        View preview = drawn(cv -> {
            float w = cv.getWidth(), h = cv.getHeight();
            Washi now = pages.washiStyle();
            float th = (float) Math.min(h, now.width * dp);
            cv.save();
            cv.translate(0, (h - th) / 2);
            cv.scale(th / (float) now.width, th / (float) now.width);
            now.draw(cv, (float) (w / (th / now.width)), (float) now.width, "preview");
            cv.restore();
        });
        c.addView(preview, new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, (int) (52 * dp)));
        Runnable changed = preview::invalidate;
        // patterns
        c.addView(label("Pattern", true));
        LinearLayout pats = new LinearLayout(getContext());
        View[] patViews = new View[Washi.PATTERNS.length];
        for (int i = 0; i < Washi.PATTERNS.length; i++) {
            String key = Washi.PATTERNS[i][0];
            View tile = drawn(cv -> {
                Washi now = pages.washiStyle();
                Washi.Part part = new Washi.Part();
                part.pattern = key; part.base = now.top.base; part.ink = now.top.ink;
                float k = cv.getWidth() / 44f;
                cv.save();
                cv.scale(k, k);
                Washi.drawPattern(cv, part, new android.graphics.RectF(0, 0, 44, 30));
                cv.restore();
            });
            tile.setContentDescription("Pattern " + Washi.PATTERNS[i][1]);
            tile.setClipToOutline(true);
            tile.setBackground(round(Color.WHITE, 6, true));
            patViews[i] = tile;
            tile.setAlpha(key.equals(st.top.pattern) ? 1f : 0.55f);
            tile.setOnClickListener(v -> {
                Washi now = pages.washiStyle();
                now.top.pattern = key;
                pages.setWashiStyle(now);
                for (View pv : patViews) pv.setAlpha(pv == v ? 1f : 0.55f);
                changed.run();
            });
            LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams((int) (44 * dp), (int) (30 * dp));
            lp.setMargins(0, 0, (int) (6 * dp), 0);
            pats.addView(tile, lp);
        }
        HorizontalScrollView ps = new HorizontalScrollView(getContext());
        ps.setHorizontalScrollBarEnabled(false);
        ps.addView(pats);
        c.addView(ps);
        // colours: the tape's and the pattern's
        for (int part = 0; part < 2; part++) {
            final boolean baseColour = part == 0;
            c.addView(label(baseColour ? "Tape colour" : "Pattern colour", true));
            LinearLayout row = new LinearLayout(getContext());
            View[] dots = new View[Washi.COLOURS.length];
            for (int i = 0; i < Washi.COLOURS.length; i++) {
                String col = Washi.COLOURS[i];
                FrameLayout f = new FrameLayout(getContext());
                View dot = new View(getContext());
                GradientDrawable g = new GradientDrawable();
                g.setShape(GradientDrawable.OVAL);
                g.setColor(NotebookView.parseColor(col, 1));
                g.setStroke((int) Math.max(1, dp), Color.argb(40, 0, 0, 0));
                dot.setBackground(g);
                f.addView(dot, new LayoutParams((int) (24 * dp), (int) (24 * dp), Gravity.CENTER));
                String cur = baseColour ? st.top.base : st.top.ink;
                if (col.equalsIgnoreCase(cur)) f.setBackground(circle(accent, 0.35f));
                dots[i] = f;
                f.setContentDescription((baseColour ? "Tape colour " : "Pattern colour ") + col);
                f.setOnClickListener(v -> {
                    Washi now = pages.washiStyle();
                    if (baseColour) now.top.base = col; else now.top.ink = col;
                    pages.setWashiStyle(now);
                    for (View d : dots) d.setBackground(null);
                    v.setBackground(circle(accent, 0.35f));
                    changed.run();
                    for (View pv : patViews) pv.invalidate();
                });
                addSquare(row, f, 34);
            }
            HorizontalScrollView hs = new HorizontalScrollView(getContext());
            hs.setHorizontalScrollBarEnabled(false);
            hs.addView(row);
            c.addView(hs);
        }
        // width
        c.addView(label("Width", true));
        int wi = 1;
        for (int i = 0; i < Washi.WIDTHS.length; i++) if (Math.abs(Washi.WIDTHS[i] - st.width) < 1) wi = i;
        c.addView(segments(new String[]{"Thin", "Medium", "Wide", "Extra"}, wi, k -> { Washi now = pages.washiStyle(); now.width = Washi.WIDTHS[k]; pages.setWashiStyle(now); changed.run(); }));
        // edges (top and bottom together) and ends
        c.addView(label("Edges", true));
        String[] edgeTitles = new String[Washi.EDGES.length];
        int ei = 0;
        for (int i = 0; i < Washi.EDGES.length; i++) { edgeTitles[i] = Washi.EDGES[i][1]; if (Washi.EDGES[i][0].equals(st.edgeTop)) ei = i; }
        c.addView(segments(edgeTitles, ei, k -> { Washi now = pages.washiStyle(); now.edgeTop = Washi.EDGES[k][0]; now.edgeBottom = Washi.EDGES[k][0]; pages.setWashiStyle(now); changed.run(); }));
        c.addView(label("Ends", true));
        int ni = 1;
        for (int i = 0; i < Washi.ENDS.length; i++) if (Washi.ENDS[i][0].equals(st.ends)) ni = i;
        c.addView(segments(new String[]{"Straight", "Zigzag", "Torn"}, ni, k -> { Washi now = pages.washiStyle(); now.ends = Washi.ENDS[k][0]; pages.setWashiStyle(now); changed.run(); }));
        c.addView(label("Stickers", true));
        String[] stk = {"none", "few", "many"};
        int si = 0;
        for (int i = 0; i < 3; i++) if (stk[i].equals(st.stickers)) si = i;
        c.addView(segments(new String[]{"None", "A few", "Many"}, si, k -> { Washi now = pages.washiStyle(); now.stickers = stk[k]; pages.setWashiStyle(now); changed.run(); }));
        ScrollView sv = new ScrollView(getContext());
        sv.addView(c);
        int maxH = (int) (getHeight() * 0.7f);
        sv.setLayoutParams(new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT));
        FrameLayout cap = new FrameLayout(getContext()) {
            @Override protected void onMeasure(int w, int h) {
                super.onMeasure(w, MeasureSpec.makeMeasureSpec(maxH, MeasureSpec.AT_MOST));
            }
        };
        cap.addView(sv);
        popup(cap, anchor, (int) Math.min(380, getWidth() / dp - 24));
    }

    static final String[] LASER_COLOURS = {"#ff2d55", "#ff9500", "#34c759", "#0a84ff", "#af52de"};
    private void openLaserPanel(View anchor) {
        LinearLayout c = new LinearLayout(getContext());
        c.setOrientation(LinearLayout.VERTICAL);
        c.addView(label("Look", true));
        c.addView(segments(new String[]{"Line", "Dot"}, "dot".equals(pages.laserLook()) ? 1 : 0, k -> pages.setLaser(null, k == 1 ? "dot" : "line")));
        c.addView(label("Colour", true));
        LinearLayout row = new LinearLayout(getContext());
        row.setGravity(Gravity.CENTER_VERTICAL);
        String now = pages.laserColour();
        View[] rings = new View[LASER_COLOURS.length];
        for (int i = 0; i < LASER_COLOURS.length; i++) {
            String col = LASER_COLOURS[i];
            FrameLayout f = new FrameLayout(getContext());
            View dot = new View(getContext());
            GradientDrawable g = new GradientDrawable();
            g.setShape(GradientDrawable.OVAL);
            g.setColor(NotebookView.parseColor(col, 1));
            dot.setBackground(g);
            f.addView(dot, new LayoutParams((int) (26 * dp), (int) (26 * dp), Gravity.CENTER));
            if (col.equalsIgnoreCase(now)) f.setBackground(circle(accent, 0.35f));
            rings[i] = f;
            f.setContentDescription("Laser colour " + col);
            f.setOnClickListener(v -> {
                pages.setLaser(col, null);
                for (View r : rings) r.setBackground(null);
                v.setBackground(circle(accent, 0.35f));
            });
            addSquare(row, f, 40);
        }
        c.addView(row);
        popup(c, anchor, 260);
    }

    private void openEraserPanel(View anchor) {
        LinearLayout c = new LinearLayout(getContext());
        c.setOrientation(LinearLayout.VERTICAL);
        c.addView(label("Mode", true));
        c.addView(segments(new String[]{"Whole stroke", "Partial"}, "partial".equals(cfg.eraserMode) ? 1 : 0, k -> cfg.eraserMode = k == 1 ? "partial" : "stroke"));
        c.addView(label("Size", true));
        c.addView(slider(cfg.eraserSize, 4, 120, v -> cfg.eraserSize = Math.round(v)));
        c.addView(label("Erase only", true));
        String[] keys = {"all", "pen", "pencil", "highlighter"};
        int sel = 0;
        for (int i = 0; i < keys.length; i++) if (keys[i].equals(cfg.eraserOnly)) sel = i;
        c.addView(segments(new String[]{"All", "Pen", "Pencil", "Highlighter"}, sel, k -> cfg.eraserOnly = keys[k]));
        popup(c, anchor, 320);
    }

    private void openShapePanel(View anchor) {
        LinearLayout c = new LinearLayout(getContext());
        c.setOrientation(LinearLayout.VERTICAL);
        c.addView(label("Shape", true));
        String[] kinds = {"rect", "rounded", "ellipse", "triangle", "line", "arrow"};
        String[] names = {"Box", "Round", "Oval", "Triangle", "Line", "Arrow"};
        int sel = 0;
        for (int i = 0; i < kinds.length; i++) if (kinds[i].equals(cfg.shape.optString("kind", "rect"))) sel = i;
        c.addView(segments(names, sel, k -> { try { cfg.shape.put("kind", kinds[k]); } catch (Exception ignored) {} }));
        c.addView(label("Line", true));
        c.addView(slider(cfg.shape.optDouble("strokeWidth", 2), 0.5, 16, v -> { try { cfg.shape.put("strokeWidth", Math.round(v * 2) / 2.0); } catch (Exception ignored) {} }));
        String[] styles = {"solid", "dashed", "dotted"};
        int ls = 0;
        for (int i = 0; i < 3; i++) if (styles[i].equals(cfg.shape.optString("lineStyle", "solid"))) ls = i;
        c.addView(segments(new String[]{"Solid", "Dashed", "Dotted"}, ls, k -> { try { cfg.shape.put("lineStyle", styles[k]); } catch (Exception ignored) {} }));
        c.addView(label("Fill", true));
        String f0 = cfg.shape.optString("fill", "");
        c.addView(segments(new String[]{"None", "Light", "Solid"}, f0.isEmpty() ? 0 : f0.length() > 7 ? 1 : 2, k -> {
            String st = cfg.shape.optString("stroke", "#1d1d1f");
            try { cfg.shape.put("fill", k == 0 ? "" : k == 1 ? st + "33" : st); } catch (Exception ignored) {}
        }));
        popup(c, anchor, 340);
    }

    private void openTextPanel(View anchor) {
        LinearLayout c = new LinearLayout(getContext());
        c.setOrientation(LinearLayout.VERTICAL);
        c.addView(label("Kind", true));
        String[] kinds = {"text", "heading", "sticky", "callout"};
        int sel = 0;
        for (int i = 0; i < kinds.length; i++) if (kinds[i].equals(cfg.text.optString("variant", "text"))) sel = i;
        c.addView(segments(new String[]{"Text", "Heading", "Note", "Callout"}, sel, k -> { try { cfg.text.put("variant", kinds[k]); } catch (Exception ignored) {} }));
        c.addView(label("Size", true));
        double[] sizes = {14, 20, 28, 40};
        int ss = 1;
        for (int i = 0; i < 4; i++) if (Math.abs(sizes[i] - cfg.text.optDouble("fontSize", 20)) < 0.5) ss = i;
        c.addView(segments(new String[]{"S", "M", "L", "XL"}, ss, k -> { try { cfg.text.put("fontSize", sizes[k]); } catch (Exception ignored) {} }));
        popup(c, anchor, 320);
    }

    // MARK: typing (a text box on the page, typed in place)

    private android.widget.EditText typing;
    private EdObj typingObj;
    private EdConfig.Page typingPage;

    private void startTyping(EdConfig.Page p, double x, double y, EdObj existing) {
        finishTyping();
        try {
            if (existing == null) {
                String variant = cfg.text.optString("variant", "text");
                double fs = cfg.text.optDouble("fontSize", 20);
                org.json.JSONObject d = new org.json.JSONObject();
                d.put("variant", variant); d.put("text", ""); d.put("fontSize", fs); d.put("color", cfg.text.optString("color", "#1d1d1f"));
                d.put("fill", ""); d.put("align", "left"); d.put("bold", false);
                if (variant.equals("heading")) { d.put("fontSize", Math.max(fs, 32)); d.put("bold", true); }
                if (variant.equals("sticky")) { d.put("color", "#1d1d1f"); d.put("fill", "#ffe680"); }
                if (variant.equals("callout")) { d.put("color", "#1d1d1f"); d.put("fill", "#e6f0ff"); }
                if (cfg.text.has("font")) d.put("font", cfg.text.optString("font"));
                double w = variant.equals("heading") ? 420 : variant.equals("sticky") ? 220 : variant.equals("callout") ? 340 : 320;
                double pad = variant.equals("sticky") ? 16 : variant.equals("callout") ? 14 : 4;
                org.json.JSONObject o = new org.json.JSONObject();
                String now = EdObj.isoNow();
                o.put("id", EdObj.newId()); o.put("ownerId", p.owner); o.put("type", "text");
                o.put("x", x); o.put("y", y - d.optDouble("fontSize") * 0.7);
                o.put("width", Math.min(w, p.w - x)); o.put("height", variant.equals("sticky") ? w * 0.75 : d.optDouble("fontSize") * 1.3 + pad * 2);
                o.put("rotation", 0); o.put("z", model.nextZ(p.owner)); o.put("locked", false); o.put("data", d);
                o.put("createdAt", now); o.put("updatedAt", now);
                typingObj = EdObj.from(o);
            } else typingObj = NotebookView.copy(existing);
        } catch (Exception e) { return; }
        typingPage = p;
        pages.hideId = typingObj.id;
        org.json.JSONObject d = typingObj.j.optJSONObject("data");
        android.widget.EditText et = new android.widget.EditText(getContext());
        et.setText(d != null ? d.optString("text", "") : "");
        float sc = pages.scale();
        et.setTextSize(android.util.TypedValue.COMPLEX_UNIT_PX, (float) ((d != null ? d.optDouble("fontSize", 20) : 20) * sc));
        et.setTextColor(NotebookView.parseColor(d != null ? d.optString("color", "#1d1d1f") : "#1d1d1f", 1));
        String fill = d != null ? d.optString("fill", "") : "";
        GradientDrawable bg = new GradientDrawable();
        bg.setColor(fill.isEmpty() ? Color.TRANSPARENT : NotebookView.parseColor(fill, 1));
        bg.setStroke((int) Math.max(1, dp), Color.argb(200, Color.red(accent), Color.green(accent), Color.blue(accent)), 4 * dp, 3 * dp);
        bg.setCornerRadius(4 * dp);
        et.setBackground(bg);
        et.setPadding((int) (4 * sc), (int) (4 * sc), (int) (4 * sc), (int) (4 * sc));
        et.setGravity(Gravity.TOP | Gravity.START);
        if (d != null && d.optBoolean("bold")) et.setTypeface(Typeface.DEFAULT_BOLD);
        float[] at = pages.toScreen(p, typingObj.x, typingObj.y);
        LayoutParams lp = new LayoutParams((int) (typingObj.w * sc), LayoutParams.WRAP_CONTENT);
        lp.leftMargin = (int) at[0];
        lp.topMargin = (int) at[1];
        addView(et, lp);
        typing = et;
        et.requestFocus();
        android.view.inputmethod.InputMethodManager im = (android.view.inputmethod.InputMethodManager) getContext().getSystemService(android.content.Context.INPUT_METHOD_SERVICE);
        et.postDelayed(() -> { if (im != null) im.showSoftInput(et, 0); }, 120);
        pages.invalidate();
    }

    /** self-test: type into the box being edited and finish */
    void typeForTest(String t) {
        if (typing != null) typing.setText(t);
        finishTyping();
    }

    /** the typed text goes into the box (an empty new box is let go) */
    void finishTyping() {
        if (typing == null || typingObj == null) return;
        String text = typing.getText().toString();
        android.view.inputmethod.InputMethodManager im = (android.view.inputmethod.InputMethodManager) getContext().getSystemService(android.content.Context.INPUT_METHOD_SERVICE);
        if (im != null) im.hideSoftInputFromWindow(typing.getWindowToken(), 0);
        removeView(typing);
        typing = null;
        EdObj o = typingObj;
        typingObj = null;
        pages.hideId = null;
        boolean existed = model.objs.containsKey(o.id);
        Map<String, EdObj> ch = new HashMap<>();
        if (text.trim().isEmpty()) {
            if (existed) ch.put(o.id, null);
        } else {
            try { o.j.getJSONObject("data").put("text", text); } catch (Exception ignored) {}
            o.touch();
            ch.put(o.id, o);
            // its picture is drawn again by the web app (it arrives in a moment)
            pages.staleSnaps.add(o.id);
        }
        if (!ch.isEmpty()) model.commit(ch);
        pages.invalidate();
    }

    private void openSizeSlider(View anchor, EdConfig.InkOpt o, int slot) {
        LinearLayout c = new LinearLayout(getContext());
        c.setOrientation(LinearLayout.VERTICAL);
        c.addView(label("Size " + (slot + 1), true));
        double max = o == cfg.ink.get("highlighter") ? 40 : 14;
        c.addView(slider(o.sizes[slot], 0.5, max, v -> { double r = Math.round(v * 10) / 10.0; o.sizes[slot] = r; o.size = r; }));
        popup(c, anchor, 300);
    }

    /** the add menu: a photo (added here, like the iPad), or stickers, cards and more in the classic editor */
    private void openAdd(View anchor) {
        LinearLayout c = new LinearLayout(getContext());
        c.setOrientation(LinearLayout.VERTICAL);
        PopupWindow[] w = new PopupWindow[1];
        Object[][] rows = {
            {"Photo or picture", (Runnable) () -> pickPicture(false)},
            {"Stickers", (Runnable) this::openStickers},
            {"Task card", (Runnable) () -> openRef("task")},
            {"Project card", (Runnable) () -> openRef("project")},
            {"Goal card", (Runnable) () -> openRef("goal")},
            {"Note card", (Runnable) () -> openRef("note")},
            {"Calendar", (Runnable) () -> insertWidget("calendar")},
            {"Focus timer", (Runnable) () -> insertWidget("focus")},
            {"Habit tracker", (Runnable) () -> insertWidget("habits")},
            {"GIFs & more (classic editor)", (Runnable) () -> close("classic")},
        };
        for (Object[] r : rows) {
            TextView t = label((String) r[0], false);
            t.setPadding(0, (int) (12 * dp), 0, (int) (12 * dp));
            t.setOnClickListener(v -> { if (w[0] != null) w[0].dismiss(); ((Runnable) r[1]).run(); });
            c.addView(t);
        }
        w[0] = popup(c, anchor, 300);
    }

    /** cards and widgets, the iPad's sizes */
    static final java.util.Map<String, double[]> ITEM_SIZES = new java.util.HashMap<>();
    static {
        ITEM_SIZES.put("task", new double[] {300, 92}); ITEM_SIZES.put("project", new double[] {300, 128});
        ITEM_SIZES.put("goal", new double[] {300, 120}); ITEM_SIZES.put("note", new double[] {280, 180});
        ITEM_SIZES.put("calendar", new double[] {320, 300}); ITEM_SIZES.put("focus", new double[] {280, 140}); ITEM_SIZES.put("habits", new double[] {300, 220});
    }

    /** an item in the middle of the page in view (the web app draws its picture once it's saved) */
    String insertItem(String kind, JSONObject data) {
        double[] at = new double[2];
        EdConfig.Page p = pages.centrePage(at);
        if (p == null) return null;
        double[] wh = ITEM_SIZES.containsKey(kind) ? ITEM_SIZES.get(kind) : new double[] {300, 120};
        try {
            JSONObject o = new JSONObject();
            String now = EdObj.isoNow();
            o.put("id", EdObj.newId()); o.put("ownerId", p.owner); o.put("type", kind);
            o.put("x", Math.max(0, Math.min(p.w - wh[0], at[0] - wh[0] / 2))); o.put("y", Math.max(0, at[1] - wh[1] / 2));
            o.put("width", wh[0]); o.put("height", wh[1]);
            o.put("rotation", 0); o.put("z", model.nextZ(p.owner)); o.put("locked", false); o.put("data", data);
            o.put("createdAt", now); o.put("updatedAt", now);
            EdObj e = EdObj.from(o);
            if (e == null) return null;
            Map<String, EdObj> ch = new HashMap<>();
            ch.put(e.id, e);
            model.commit(ch);
            model.flush();
            return e.id;
        } catch (Exception ex) { return null; }
    }

    void insertWidget(String kind) { insertItem(kind, new JSONObject()); }

    void placeRef(String kind, String refId) {
        JSONObject d = new JSONObject();
        try { d.put("refId", refId); } catch (Exception ignored) {}
        insertItem(kind, d);
    }

    RefPicker openRef(String kind) {
        RefPicker rp = new RefPicker(getContext(), kind, dp, ink, panel, accent, o -> {
            model.flush();
            try { o.put("pageId", pageId()); } catch (Exception ignored) {}
            host.command(o);
        }, id -> placeRef(kind, id));
        rp.show();
        return rp;
    }

    /** the sticker sheet (Orbit's packs, My stickers), as on the iPad */
    StickerPanel openStickers() {
        StickerPanel sp = new StickerPanel(getContext(), dp, ink, panel, accent, line, o -> {
            model.flush();
            try { if (!o.has("pageId")) o.put("pageId", pageId()); } catch (Exception ignored) {}
            host.command(o);
        }, () -> pickPicture(true));
        sp.placeAt = c -> {
            double[] at = new double[2];
            EdConfig.Page p = pages.centrePage(at);
            if (p == null) return;
            try { c.put("pageId", p.id); c.put("ownerId", p.owner); c.put("x", at[0]); c.put("y", at[1]); } catch (Exception ignored) {}
        };
        sp.show();
        return sp;
    }

    /** a picture from Photos saved to My stickers (the web app keeps it; the sheet's list comes back) */
    private void addSticker(android.net.Uri uri) {
        new Thread(() -> {
            try {
                android.content.ContentResolver cr = getContext().getContentResolver();
                String type = cr.getType(uri);
                byte[] data = pictureBytes(cr, uri, type);
                if (data == null) { post(() -> toast("That picture can't be read")); return; }
                boolean png = "image/png".equals(type);
                JSONObject o = new JSONObject();
                o.put("cmd", "store-file");
                o.put("reqId", EdObj.newId());
                o.put("sticker", true);
                o.put("data", android.util.Base64.encodeToString(data, android.util.Base64.NO_WRAP));
                o.put("name", png ? "Sticker.png" : "Sticker.jpg");
                o.put("type", png ? "image/png" : "image/jpeg");
                post(() -> host.command(o));
            } catch (Exception e) {
                post(() -> toast("That picture can't be read"));
            }
        }, "orbit-sticker").start();
    }

    @SuppressWarnings("unchecked")
    private void pickPicture(boolean sticker) {
        if (!(getContext() instanceof androidx.activity.ComponentActivity)) { close("classic"); return; }
        androidx.activity.ComponentActivity ca = (androidx.activity.ComponentActivity) getContext();
        final androidx.activity.result.ActivityResultLauncher<String>[] l = new androidx.activity.result.ActivityResultLauncher[1];
        l[0] = ca.getActivityResultRegistry().register("orbit-picture-" + System.nanoTime(), new androidx.activity.result.contract.ActivityResultContracts.GetContent(), uri -> {
            l[0].unregister();
            if (uri != null) { if (sticker) addSticker(uri); else addPicture(uri); }
        });
        try { l[0].launch("image/*"); } catch (Exception e) { l[0].unregister(); toast("Can't open your pictures"); }
    }

    /** a picked picture: made a sensible size (turned upright), then stored by the web app, which adds it to the page */
    void addPicture(android.net.Uri uri) {
        double[] at = new double[2];
        EdConfig.Page p = pages.centrePage(at);
        if (p == null) return;
        toast("Adding picture…");
        new Thread(() -> {
            try {
                android.content.ContentResolver cr = getContext().getContentResolver();
                String type = cr.getType(uri);
                byte[] data = pictureBytes(cr, uri, type);
                if (data == null) { post(() -> toast("That picture can't be read")); return; }
                boolean png = "image/png".equals(type);
                JSONObject o = new JSONObject();
                o.put("cmd", "store-image");
                o.put("pageId", p.id);
                o.put("data", android.util.Base64.encodeToString(data, android.util.Base64.NO_WRAP));
                o.put("name", png ? "Picture.png" : "Photo.jpg");
                o.put("type", png ? "image/png" : "image/jpeg");
                o.put("ownerId", p.owner);
                o.put("x", at[0]);
                o.put("y", at[1]);
                o.put("pageWidth", p.w);
                post(() -> { model.flush(); host.command(o); if (test != null) test.pictureSent(); });
            } catch (Exception e) {
                post(() -> toast("That picture can't be read"));
            }
        }, "orbit-picture").start();
    }

    /** the picture's bytes, at most 2400 px on its long side, upright (camera photos carry their turn in EXIF) */
    static byte[] pictureBytes(android.content.ContentResolver cr, android.net.Uri uri, String type) throws Exception {
        android.graphics.BitmapFactory.Options b = new android.graphics.BitmapFactory.Options();
        b.inJustDecodeBounds = true;
        try (java.io.InputStream in = cr.openInputStream(uri)) { android.graphics.BitmapFactory.decodeStream(in, null, b); }
        if (b.outWidth <= 0 || b.outHeight <= 0) return null;
        int sample = 1;
        while (Math.max(b.outWidth, b.outHeight) / (sample * 2) >= 2400) sample *= 2;
        android.graphics.BitmapFactory.Options o = new android.graphics.BitmapFactory.Options();
        o.inSampleSize = sample;
        android.graphics.Bitmap bm;
        try (java.io.InputStream in = cr.openInputStream(uri)) { bm = android.graphics.BitmapFactory.decodeStream(in, null, o); }
        if (bm == null) return null;
        int turn = 0;
        try (java.io.InputStream in = cr.openInputStream(uri)) {
            int or = new android.media.ExifInterface(in).getAttributeInt(android.media.ExifInterface.TAG_ORIENTATION, 1);
            turn = or == 6 ? 90 : or == 3 ? 180 : or == 8 ? 270 : 0;
        } catch (Exception ignored) {}
        double k = Math.min(1, 2400.0 / Math.max(bm.getWidth(), bm.getHeight()));
        if (turn != 0 || k < 1) {
            android.graphics.Matrix m = new android.graphics.Matrix();
            m.postScale((float) k, (float) k);
            m.postRotate(turn);
            android.graphics.Bitmap r = android.graphics.Bitmap.createBitmap(bm, 0, 0, bm.getWidth(), bm.getHeight(), m, true);
            if (r != bm) bm.recycle();
            bm = r;
        }
        java.io.ByteArrayOutputStream out = new java.io.ByteArrayOutputStream();
        boolean png = "image/png".equals(type);
        bm.compress(png ? android.graphics.Bitmap.CompressFormat.PNG : android.graphics.Bitmap.CompressFormat.JPEG, png ? 100 : 88, out);
        bm.recycle();
        return out.toByteArray();
    }

    // MARK: recording (the web app records, as in the classic editor; this shows it)

    private LinearLayout recCap;
    private View recBtn;
    private TextView recTime;
    boolean recording;
    private long recSince;
    private final Runnable recTick = new Runnable() {
        @Override public void run() {
            if (!recording) return;
            long s = Math.max(0, (System.currentTimeMillis() - recSince) / 1000);
            recTime.setText(String.format(java.util.Locale.US, "%d:%02d", s / 60, s % 60));
            postDelayed(this, 1000);
        }
    };

    void toggleRecordingForTest() { toggleRecording(); }

    private void toggleRecording() {
        if (recording) { cmd("record-stop"); recording = false; showRecording(); toast("Recording saved"); }
        else cmd("record-start");
    }

    private void showRecording() {
        if (recCap == null) return;
        removeCallbacks(recTick);
        recCap.setBackground(round(recording ? Color.rgb(255, 59, 48) : (cfg.dark ? Color.rgb(44, 44, 46) : Color.WHITE), 20, true));
        recTime.setVisibility(recording ? VISIBLE : GONE);
        if (recBtn.getTag() instanceof Icon) {
            ((Icon) recBtn.getTag()).setColorFilter(recording ? new android.graphics.PorterDuffColorFilter(Color.WHITE, android.graphics.PorterDuff.Mode.SRC_IN) : null);
            ((Icon) recBtn.getTag()).invalidateSelf();
        }
        recBtn.setContentDescription(recording ? "Stop recording" : "Record audio");
        if (recording) recTick.run();
    }

    private void openMore(View anchor) {
        LinearLayout c = new LinearLayout(getContext());
        c.setOrientation(LinearLayout.VERTICAL);
        PopupWindow[] w = new PopupWindow[1];
        String pid = pageId();
        Object[][] rows = {
            {"Add page after this", (Runnable) () -> cmd("page-add", "template", "same", "where", "after")},
            {"Duplicate page", (Runnable) () -> cmd("page-duplicate")},
            {"Flag page", (Runnable) () -> cmd("page-flag")},
            {"Review this page later", (Runnable) () -> cmd("review-page")},
            {"Flashcards from highlights", (Runnable) () -> cmd("cards-from-highlights")},
            {"Delete page", (Runnable) () -> cmd("page-delete")},
            {"Share notebook (Orbit file, for LINE)", (Runnable) () -> export("orbit")},
            {"Export notebook as PDF", (Runnable) () -> export("pdf")},
            {"Open in the classic editor", (Runnable) () -> close("classic")},
        };
        for (Object[] r : rows) {
            TextView t = label((String) r[0], false);
            t.setPadding(0, (int) (12 * dp), 0, (int) (12 * dp));
            t.setOnClickListener(v -> { if (w[0] != null) w[0].dismiss(); ((Runnable) r[1]).run(); });
            c.addView(t);
        }
        if (pid == null) return;
        w[0] = popup(c, anchor, 300);
    }

    private String pageId() {
        int i = pages.currentPage();
        return i < cfg.pages.size() ? cfg.pages.get(i).id : null;
    }

    private void cmd(String name, String... kv) {
        try {
            model.flush();
            JSONObject o = new JSONObject();
            o.put("cmd", name);
            o.put("pageId", pageId());
            for (int i = 0; i + 1 < kv.length; i += 2) o.put(kv[i], kv[i + 1]);
            host.command(o);
        } catch (Exception ignored) {}
    }

    /** an Orbit file by default: chat apps pass it on as it is, and Orbit opens it whole; PDF for other apps */
    void export(String format) {
        try {
            model.flush();
            JSONObject o = new JSONObject();
            o.put("cmd", "export");
            JSONArray ids = new JSONArray();
            for (EdConfig.Page p : cfg.pages) ids.put(p.id);
            o.put("pageIds", ids);
            o.put("format", format);
            o.put("mode", "flatten");
            o.put("annotations", true);
            o.put("background", true);
            host.command(o);
            toast("pdf".equals(format) ? "Making the PDF…" : "Making the Orbit file…");
        } catch (Exception ignored) {}
    }

    void toast(String s) { Toast.makeText(getContext(), s, Toast.LENGTH_SHORT).show(); }

    // the selection's menu: a small bar over what's selected (like the iPad's)
    private PopupWindow selBar;

    private void showSelectionBar(RectF r) {
        if (selBar != null) { selBar.dismiss(); selBar = null; }
        if (r == null || pages.sel.isEmpty()) return;
        LinearLayout l = new LinearLayout(getContext());
        l.setBackground(round(cfg.dark ? Color.rgb(58, 58, 60) : Color.rgb(29, 29, 31), 12, false));
        l.setPadding((int) (6 * dp), 0, (int) (6 * dp), 0);
        String[][] items = {{"Duplicate", "copy"}, {"Delete", "trash-2"}};
        for (String[] it : items) {
            TextView t = new TextView(getContext());
            t.setText(it[0]);
            t.setTextColor(Color.WHITE);
            t.setTextSize(TypedValue.COMPLEX_UNIT_SP, 14);
            t.setGravity(Gravity.CENTER);
            t.setPadding((int) (12 * dp), 0, (int) (12 * dp), 0);
            t.setOnClickListener(v -> {
                if (selBar != null) selBar.dismiss();
                if (it[0].equals("Delete")) pages.deleteSelection(); else pages.duplicateSelection();
            });
            l.addView(t, new LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, (int) (40 * dp)));
        }
        selBar = new PopupWindow(l, ViewGroup.LayoutParams.WRAP_CONTENT, (int) (40 * dp), false);
        selBar.setElevation(8 * dp);
        int x = (int) Math.max(8 * dp, r.centerX() - 90 * dp), y = (int) Math.max(topInsetPx + 120 * dp, r.top - 56 * dp);
        selBar.showAtLocation(this, Gravity.TOP | Gravity.START, x, y);
    }

    // MARK: from the web app

    /** pictures of items, new page lists, items added elsewhere, exported files… */
    public void applyExtras(JSONObject d) {
        JSONArray ps = d.optJSONArray("pages");
        if (ps != null) {
            try {
                JSONObject fake = new JSONObject(cfg.raw.toString());
                fake.put("pages", ps);
                EdConfig n = EdConfig.parse(fake);
                cfg.pages.clear();
                cfg.pages.addAll(n.pages);
            } catch (Exception ignored) {}
            pages.pagesChanged();
            updateCounter();
        }
        JSONArray objs = d.optJSONArray("objects");
        if (objs != null) model.applyRemote(objs, null);
        JSONArray added = d.optJSONArray("added");
        if (added != null) model.applyRemote(added, null);
        String focus = d.optString("focus", "");
        if (!focus.isEmpty()) for (int i = 0; i < cfg.pages.size(); i++) if (cfg.pages.get(i).id.equals(focus)) { final int k = i; post(() -> pages.goTo(k, true)); }
        JSONObject rec = d.optJSONObject("recording");
        if (rec != null) {
            boolean on = "recording".equals(rec.optString("status"));
            if (on && !recording) recSince = rec.optLong("startedAt", System.currentTimeMillis()) > 0 ? rec.optLong("startedAt", System.currentTimeMillis()) : System.currentTimeMillis();
            recording = on;
            showRecording();
            if (test != null) test.recordingSeen(rec.optString("status"));
        }
        String tst = d.optString("toast", "");
        if (!tst.isEmpty()) toast(tst);
        if (StickerPanel.open != null && (d.has("stickerPacks") || d.has("stickers"))) { final StickerPanel sp = StickerPanel.open; post(() -> sp.onData(d)); }
        JSONObject refs = d.optJSONObject("refs");
        if (refs != null && RefPicker.open != null) { final RefPicker rp = RefPicker.open; post(() -> rp.onRefs(refs)); }
        JSONObject made = d.optJSONObject("refCreated");
        if (made != null) {
            final RefPicker rp = RefPicker.open;
            post(() -> { if (rp != null && rp.kind.equals(made.optString("kind"))) rp.created(made.optString("id")); else placeRef(made.optString("kind"), made.optString("id")); });
        }
        JSONObject snaps = d.optJSONObject("snaps");
        if (snaps != null) {
            final JSONObject sn = snaps;
            new Thread(() -> {
                Map<String, NotebookView.Snap> out = new HashMap<>();
                Iterator<String> it = sn.keys();
                while (it.hasNext()) {
                    String id = it.next();
                    JSONObject s = sn.optJSONObject(id);
                    if (s == null) continue;
                    try {
                        byte[] b = Base64.decode(s.optString("png"), Base64.DEFAULT);
                        Bitmap bmp = BitmapFactory.decodeByteArray(b, 0, b.length);
                        if (bmp == null) continue;
                        NotebookView.Snap x = new NotebookView.Snap();
                        x.bmp = bmp;
                        float sx = (float) s.optDouble("x"), sy = (float) s.optDouble("y");
                        x.r = new RectF(sx, sy, sx + (float) s.optDouble("w"), sy + (float) s.optDouble("h"));
                        out.put(id, x);
                    } catch (Throwable ignored) {}
                }
                post(() -> pages.setSnaps(out));
            }).start();
        }
        JSONObject ex = d.optJSONObject("exported");
        if (ex != null) share(ex);
    }

    private void share(JSONObject ex) {
        String err = ex.optString("error", "");
        if (!err.isEmpty()) { toast("Couldn't export: " + err); return; }
        try {
            File dir = new File(getContext().getCacheDir(), "exports");
            dir.mkdirs();
            File f = new File(dir, ex.optString("name", "Orbit.pdf").replaceAll("[\\\\/:*?\"<>|]", "-"));
            try (FileOutputStream os = new FileOutputStream(f)) { os.write(Base64.decode(ex.optString("b64"), Base64.DEFAULT)); }
            Uri uri = FileProvider.getUriForFile(getContext(), getContext().getPackageName() + ".fileprovider", f);
            Intent i = new Intent(Intent.ACTION_SEND);
            String mime = ex.optString("mime", "");
            i.setType(!mime.isEmpty() ? mime : f.getName().endsWith(".pdf") ? "application/pdf" : "application/octet-stream");
            i.putExtra(Intent.EXTRA_STREAM, uri);
            i.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
            getContext().startActivity(Intent.createChooser(i, f.getName()));
        } catch (Exception e) {
            toast("Couldn't share the file");
        }
    }

    // MARK: closing

    /** back: save, tell the web app, and go */
    public void close(String reason) {
        if (closedOnce) return;
        finishTyping();
        if (selBar != null) selBar.dismiss();
        closedOnce = true;
        model.flush();
        try {
            JSONObject rp = new JSONObject();
            rp.put("cmd", "remember-page");
            rp.put("pageId", pageId());
            host.command(rp);
        } catch (Exception ignored) {}
        host.closed(reason, pageId(), cfg.toolsJSON());
        if (OrbitShell.current != null) OrbitShell.current.post(OrbitShell.current::systemBars);
        ViewGroup p = (ViewGroup) getParent();
        if (p != null) p.removeView(this);
    }

    public boolean isOpen() { return !closedOnce; }
}
