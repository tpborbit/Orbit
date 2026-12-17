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
        desk = cfg.dark ? Color.rgb(28, 28, 30) : Color.rgb(242, 242, 244);
        setBackgroundColor(desk);
        setClickable(true);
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
        };
        buildTop();
        buildBar();
        addView(top, new LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.WRAP_CONTENT, Gravity.TOP));
        setOnApplyWindowInsetsListener((v, ins) -> {
            topInsetPx = ins.getSystemWindowInsetTop();
            top.setPadding(0, topInsetPx, 0, 0);
            pages.topInset = topInsetPx + 112 * dp;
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
        addSquare(pagesCap, iconButton("chevron-left", "Previous page", () -> pages.goTo(pages.currentPage() - 1, true)), 36);
        counter = new TextView(getContext());
        counter.setTextColor(ink);
        counter.setTextSize(TypedValue.COMPLEX_UNIT_SP, 14);
        counter.setGravity(Gravity.CENTER);
        counter.setPadding((int) (4 * dp), 0, (int) (4 * dp), 0);
        pagesCap.addView(counter, new LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.MATCH_PARENT));
        addSquare(pagesCap, iconButton("chevron-right", "Next page", () -> pages.goTo(pages.currentPage() + 1, true)), 36);
        row.addView(pagesCap, new LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, (int) (40 * dp)));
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
        // the tool bar: one long white strip under the row
        bar.setOrientation(LinearLayout.HORIZONTAL);
        bar.setGravity(Gravity.CENTER_VERTICAL);
        bar.setPadding((int) (8 * dp), 0, (int) (8 * dp), 0);
        HorizontalScrollView hs = new HorizontalScrollView(getContext());
        hs.setHorizontalScrollBarEnabled(false);
        hs.addView(bar, new FrameLayout.LayoutParams(LayoutParams.WRAP_CONTENT, (int) (52 * dp)));
        FrameLayout strip = new FrameLayout(getContext());
        strip.setBackground(round(panel, 14, false));
        strip.setElevation(3 * dp);
        strip.addView(hs, new LayoutParams(LayoutParams.MATCH_PARENT, (int) (52 * dp)));
        LinearLayout.LayoutParams sp = new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, (int) (52 * dp));
        sp.setMargins((int) (16 * dp), (int) (10 * dp), (int) (16 * dp), 0);
        col.addView(strip, sp);
        top.addView(col);
        updateCounter();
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
        String t = pages.tool;
        String[][] tools = {
            {"hand", "hand", "Hand"},
            {"pen", penIcon(cfg.penType), "Pen (tap again for pens)"},
            {"pencil", "pencil", "Pencil"},
            {"highlighter", "highlighter", "Highlighter"},
            {"eraser", "eraser", "Eraser (tap again for options)"},
        };
        for (String[] k : tools) {
            boolean on = k[0].equals("pen") ? isPen(t) : k[0].equals(t);
            View b = iconButton(k[1], k[2], null);
            if (on) b.setBackground(circle(accent, 0.28f));
            b.setOnClickListener(v -> tapTool(k[0], v, on));
            addSquare(bar, b, 44);
            gap(4);
        }
        // the rest of the tools (text, shapes, lasso, pictures…) are in the classic editor for now
        View more = iconButton("shapes", "Text, shapes, lasso and more (classic editor)", () -> close("classic"));
        addSquare(bar, more, 44);
        divider();
        // colours of the ink in use (highlighter: its own)
        String it = isInk(t) ? (isPen(t) ? cfg.penType : t) : cfg.penType;
        EdConfig.InkOpt cur = cfg.ink.get(it);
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
            f.setOnClickListener(v -> { if (cur != null) cur.color = c; if (!isInk(pages.tool)) pages.tool = it; buildBar(); });
            addSquare(bar, f, 36);
            gap(2);
        }
        divider();
        // three sizes
        if (cur != null) for (int i = 0; i < 3; i++) {
            double s = cur.sizes[i];
            boolean on = Math.abs(cur.size - s) < 0.01;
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
                if (on) openSizeSlider(v, cur, k); else { cur.size = s; buildBar(); }
            });
            addSquare(bar, f, 40);
            gap(2);
        }
        divider();
        undoBtn = iconButton("undo-2", "Undo", () -> { model.undo(); updateUndo(); });
        redoBtn = iconButton("redo-2", "Redo", () -> { model.redo(); updateUndo(); });
        addSquare(bar, undoBtn, 44);
        addSquare(bar, redoBtn, 44);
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

    private void gap(float d) { bar.addView(new View(getContext()), new LinearLayout.LayoutParams((int) (d * dp), 1)); }
    private void divider() {
        View v = new View(getContext());
        v.setBackgroundColor(line);
        LinearLayout.LayoutParams p = new LinearLayout.LayoutParams((int) Math.max(1, dp), (int) (28 * dp));
        p.setMargins((int) (10 * dp), 0, (int) (10 * dp), 0);
        bar.addView(v, p);
    }

    private void tapTool(String k, View v, boolean wasOn) {
        if (k.equals("pen")) {
            if (wasOn) { openPenPanel(v); return; }
            pages.tool = cfg.penType;
        } else if (k.equals("eraser") && wasOn) {
            openEraserPanel(v);
            return;
        } else pages.tool = k;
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
        popup(c, anchor, 320);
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

    private void openSizeSlider(View anchor, EdConfig.InkOpt o, int slot) {
        LinearLayout c = new LinearLayout(getContext());
        c.setOrientation(LinearLayout.VERTICAL);
        c.addView(label("Size " + (slot + 1), true));
        double max = o == cfg.ink.get("highlighter") ? 40 : 14;
        c.addView(slider(o.sizes[slot], 0.5, max, v -> { double r = Math.round(v * 10) / 10.0; o.sizes[slot] = r; o.size = r; }));
        popup(c, anchor, 300);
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
            {"Delete page", (Runnable) () -> cmd("page-delete")},
            {"Export notebook as PDF", (Runnable) this::exportPdf},
            {"Text, shapes, lasso & more (classic editor)", (Runnable) () -> close("classic")},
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

    private void exportPdf() {
        try {
            model.flush();
            JSONObject o = new JSONObject();
            o.put("cmd", "export");
            JSONArray ids = new JSONArray();
            for (EdConfig.Page p : cfg.pages) ids.put(p.id);
            o.put("pageIds", ids);
            o.put("format", "pdf");
            o.put("mode", "flatten");
            o.put("annotations", true);
            o.put("background", true);
            host.command(o);
            toast("Making the PDF…");
        } catch (Exception ignored) {}
    }

    void toast(String s) { Toast.makeText(getContext(), s, Toast.LENGTH_SHORT).show(); }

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
        String tst = d.optString("toast", "");
        if (!tst.isEmpty()) toast(tst);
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
            i.setType(ex.optString("mime", "application/pdf"));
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
        closedOnce = true;
        model.flush();
        try {
            JSONObject rp = new JSONObject();
            rp.put("cmd", "remember-page");
            rp.put("pageId", pageId());
            host.command(rp);
        } catch (Exception ignored) {}
        host.closed(reason, pageId(), cfg.toolsJSON());
        ViewGroup p = (ViewGroup) getParent();
        if (p != null) p.removeView(this);
    }

    public boolean isOpen() { return !closedOnce; }
}
