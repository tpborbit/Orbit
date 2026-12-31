package com.ponpaul.orbit.nativeplugin.editor;

import android.app.Dialog;
import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.ColorDrawable;
import android.graphics.drawable.GradientDrawable;
import android.util.Base64;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.view.Window;
import android.widget.FrameLayout;
import android.widget.GridLayout;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.function.Consumer;

/** Stickers, as on the iPad: Orbit's packs and My stickers in a sheet; tap one and it lands in the middle of the
 *  page in view. The web app draws the packs, keeps My stickers and adds the picture (commands sticker-packs,
 *  list-stickers, place-sticker, delete-sticker; answers come back with the editor's snapshots). */
final class StickerPanel {
    /** the open panel (the editor passes the web app's answers to it) */
    static StickerPanel open;

    private final Context ctx;
    private final float dp;
    private final int ink, panel, accent, line;
    private final Consumer<JSONObject> send;
    private final Runnable addFromPhotos;
    /** circle something on the page to make a sticker of it */
    Runnable fromPage;
    private Dialog dlg;
    private LinearLayout body;
    private TextView status;
    static int tab = 0; // 0 Samut, 1 My stickers, 2 GIFs
    Runnable fromPage;
    private boolean removing;
    private JSONArray packs, mine;
    /** the packs are drawn once per run of the app */
    private static JSONArray packCache;

    StickerPanel(Context ctx, float dp, int ink, int panel, int accent, int line, Consumer<JSONObject> send, Runnable addFromPhotos) {
        this.ctx = ctx; this.dp = dp; this.ink = ink; this.panel = panel; this.accent = accent; this.line = line;
        this.send = send; this.addFromPhotos = addFromPhotos;
    }

    void show() {
        open = this;
        dlg = new Dialog(ctx);
        dlg.requestWindowFeature(Window.FEATURE_NO_TITLE);
        LinearLayout root = new LinearLayout(ctx);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setPadding(px(18), px(14), px(18), px(12));
        GradientDrawable bg = new GradientDrawable();
        bg.setColor(panel);
        bg.setCornerRadius(px(22));
        root.setBackground(bg);

        LinearLayout head = new LinearLayout(ctx);
        head.setGravity(Gravity.CENTER_VERTICAL);
        TextView title = text("Stickers", 19, true);
        head.addView(title, new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1));
        TextView done = text("Done", 16, true);
        done.setTextColor(accent);
        done.setPadding(px(10), px(6), px(4), px(6));
        done.setOnClickListener(v -> dlg.dismiss());
        head.addView(done);
        root.addView(head);

        root.addView(tabs(), new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, px(38)));
        status = text("", 13, false);
        status.setAlpha(0.6f);
        status.setPadding(0, px(8), 0, px(2));
        root.addView(status);

        ScrollView sc = new ScrollView(ctx);
        body = new LinearLayout(ctx);
        body.setOrientation(LinearLayout.VERTICAL);
        sc.addView(body);
        int h = (int) (ctx.getResources().getDisplayMetrics().heightPixels * 0.6f);
        root.addView(sc, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, h));

        dlg.setContentView(root);
        Window w = dlg.getWindow();
        if (w != null) {
            w.setBackgroundDrawable(new ColorDrawable(Color.TRANSPARENT));
            int sw = ctx.getResources().getDisplayMetrics().widthPixels;
            w.setLayout(Math.min(sw - px(24), px(560)), ViewGroup.LayoutParams.WRAP_CONTENT);
        }
        dlg.setOnDismissListener(d -> { if (open == this) open = null; });
        dlg.show();
        if (packCache != null) packs = packCache;
        refresh();
        if (packs == null) send(cmd("sticker-packs"));
        send(cmd("list-stickers"));
    }

    boolean isShowing() { return dlg != null && dlg.isShowing(); }

    /** the web app's answer: packs and/or My stickers */
    void onData(JSONObject d) {
        if (d.optJSONObject("giphy") != null) { giphy = d.optJSONObject("giphy"); if (tab == 2) refresh(); }
        JSONArray p = d.optJSONArray("stickerPacks");
        if (p != null) { packs = p; packCache = p; }
        JSONArray m = d.optJSONArray("stickers");
        if (m != null) mine = m;
        if (p != null || m != null) refresh();
    }

    private View tabs() {
        LinearLayout row = new LinearLayout(ctx);
        row.setPadding(px(3), px(3), px(3), px(3));
        GradientDrawable tr = new GradientDrawable();
        tr.setColor(Color.argb(20, Color.red(ink), Color.green(ink), Color.blue(ink)));
        tr.setCornerRadius(px(10));
        row.setBackground(tr);
        String[] names = {"Samut", "My stickers", "GIFs"};
        for (int i = 0; i < names.length; i++) {
            final int k = i;
            TextView t = text(names[i], 14, tab == i);
            t.setGravity(Gravity.CENTER);
            if (tab == i) {
                GradientDrawable on = new GradientDrawable();
                on.setColor(panel);
                on.setCornerRadius(px(8));
                t.setBackground(on);
                t.setElevation(px(1));
            }
            t.setOnClickListener(v -> { tab = k; removing = false; rebuildTabs(row); refresh(); });
            row.addView(t, new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.MATCH_PARENT, 1));
        }
        row.setTag("tabs");
        return row;
    }

    private void rebuildTabs(LinearLayout old) {
        ViewGroup parent = (ViewGroup) old.getParent();
        int i = parent.indexOfChild(old);
        parent.removeViewAt(i);
        parent.addView(tabs(), i, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, px(38)));
    }

    private void refresh() {
        if (body == null) return;
        body.removeAllViews();
        if (tab == 2) { gifs(); return; }
        int cols = Math.max(4, (Math.min(ctx.getResources().getDisplayMetrics().widthPixels - px(24), px(560)) - px(36)) / px(76));
        if (tab == 0) {
            if (packs == null) { status.setText("Getting Samut’s stickers ready…"); return; }
            status.setText("Tap a sticker to add it to the page.");
            for (int i = 0; i < packs.length(); i++) {
                JSONObject pk = packs.optJSONObject(i);
                if (pk == null) continue;
                TextView h = text(pk.optString("name").toUpperCase(), 12, true);
                h.setAlpha(0.6f);
                h.setPadding(0, px(12), 0, px(6));
                body.addView(h);
                GridLayout g = grid(cols);
                JSONArray its = pk.optJSONArray("items");
                for (int j = 0; its != null && j < its.length(); j++) {
                    JSONObject it = its.optJSONObject(j);
                    if (it == null) continue;
                    g.addView(cell(it.optString("thumb"), it.optString("emoji", ""), it.optString("name"), () -> {
                        JSONObject c = cmd("place-sticker");
                        put(c, "builtin", it.optString("id"));
                        place(c);
                    }), cellLp());
                }
                body.addView(g);
            }
        } else {
            LinearLayout bar = new LinearLayout(ctx);
            bar.setGravity(Gravity.CENTER_VERTICAL);
            bar.setPadding(0, px(8), 0, px(4));
            TextView add = text("+ Add from Photos", 15, true);
            add.setTextColor(accent);
            add.setOnClickListener(v -> addFromPhotos.run());
            bar.addView(add, new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1));
            if (fromPage != null) {
                TextView page = text("From this page", 15, true);
                page.setTextColor(accent);
                page.setContentDescription("From this page");
                page.setOnClickListener(v -> { if (dlg != null) dlg.dismiss(); fromPage.run(); });
                bar.addView(page);
                page.setPadding(0, px(10), px(16), px(10));
            }
            if (mine != null && mine.length() > 0) {
                TextView edit = text(removing ? "Done" : "Remove", 15, false);
                edit.setTextColor(removing ? accent : ink);
                edit.setOnClickListener(v -> { removing = !removing; refresh(); });
                bar.addView(edit);
            }
            if (fromPage != null) {
                TextView page = text("From this page", 15, true);
                page.setTextColor(accent);
                page.setMinHeight(px(44));
                page.setGravity(Gravity.CENTER_VERTICAL);
                page.setContentDescription("From this page");
                page.setOnClickListener(v -> { dlg.dismiss(); fromPage.run(); });
                body.addView(page);
            }
            body.addView(bar);
            if (mine == null) { status.setText("Loading your stickers…"); return; }
            status.setText(mine.length() == 0 ? "Pictures you save as stickers appear here." : removing ? "Tap a sticker to remove it." : "Tap a sticker to add it to the page.");
            GridLayout g = grid(cols);
            for (int j = 0; j < mine.length(); j++) {
                JSONObject it = mine.optJSONObject(j);
                if (it == null) continue;
                g.addView(cell(it.optString("thumb"), "", it.optString("name"), () -> {
                    if (removing) {
                        JSONObject c = cmd("delete-sticker");
                        put(c, "id", it.optString("id"));
                        send(c);
                        return;
                    }
                    JSONObject c = cmd("place-sticker");
                    put(c, "fileId", it.optString("fileId"));
                    place(c);
                }), cellLp());
            }
            body.addView(g);
        }
    }

    // MARK: GIPHY (the same key as on the iPad and the web: Settings keeps it)

    private JSONObject giphy;
    private String gifQ = "";
    private boolean gifStickers;
    private static final java.util.concurrent.ExecutorService NET = java.util.concurrent.Executors.newFixedThreadPool(4);
    private void ask() { JSONObject c = cmd("giphy-search"); put(c, "q", gifQ); put(c, "kind", gifStickers ? "stickers" : "gifs"); send(c); }
    private void gifs() {
        if (giphy == null) { status.setText("Getting GIFs…"); ask(); return; }
        LinearLayout row = new LinearLayout(ctx);
        row.setGravity(Gravity.CENTER_VERTICAL);
        android.widget.EditText f = new android.widget.EditText(ctx);
        f.setTextColor(ink);
        f.setHintTextColor(Color.argb(120, Color.red(ink), Color.green(ink), Color.blue(ink)));
        f.setSingleLine(true);
        f.setTextSize(TypedValue.COMPLEX_UNIT_SP, 16);
        GradientDrawable b = new GradientDrawable();
        b.setColor(Color.argb(18, Color.red(ink), Color.green(ink), Color.blue(ink)));
        b.setCornerRadius(px(12));
        f.setBackground(b);
        f.setPadding(px(12), 0, px(12), 0);
        row.addView(f, new LinearLayout.LayoutParams(0, px(44), 1));
        TextView go = text("Search", 15, true);
        go.setTextColor(accent);
        go.setPadding(px(14), px(10), px(6), px(10));
        row.addView(go);
        body.addView(row);
        if (!giphy.optBoolean("key")) {
            status.setText("GIFs come from GIPHY and need your own free key (developers.giphy.com). Paste it once here.");
            f.setHint("GIPHY key");
            go.setText("Save");
            go.setOnClickListener(v -> { String k = f.getText().toString().trim(); if (k.isEmpty()) return; JSONObject c = cmd("giphy-key"); put(c, "key", k); send(c); giphy = null; body.postDelayed(this::ask, 400); });
            return;
        }
        status.setText(giphy.optBoolean("error") ? "GIPHY didn't answer. Check the internet and try again." : "Powered by GIPHY");
        f.setHint("Search GIFs");
        f.setText(gifQ);
        Runnable find = () -> { gifQ = f.getText().toString().trim(); ask(); };
        f.setImeOptions(android.view.inputmethod.EditorInfo.IME_ACTION_SEARCH);
        f.setOnEditorActionListener((v, a, e) -> { find.run(); return true; });
        go.setOnClickListener(v -> find.run());
        TextView kind = text(gifStickers ? "Show GIFs" : "Show see-through stickers", 14, false);
        kind.setTextColor(accent);
        kind.setPadding(0, px(8), 0, px(8));
        kind.setOnClickListener(v -> { gifStickers = !gifStickers; ask(); });
        body.addView(kind);
        int w = Math.min(ctx.getResources().getDisplayMetrics().widthPixels - px(24), px(560)) - px(36), n = Math.max(2, w / px(150)), cw = w / n;
        GridLayout g = grid(n);
        JSONArray its = giphy.optJSONArray("items");
        for (int i = 0; its != null && i < its.length(); i++) {
            JSONObject it = its.optJSONObject(i);
            ImageView iv = new ImageView(ctx);
            iv.setScaleType(ImageView.ScaleType.CENTER_CROP);
            iv.setBackgroundColor(Color.argb(20, 127, 127, 127));
            iv.setContentDescription(it.optString("title", "GIF"));
            GridLayout.LayoutParams lp = new GridLayout.LayoutParams();
            lp.width = cw - px(6); lp.height = (int) Math.max(px(70), Math.min(px(180), (double) (cw - px(6)) * it.optInt("ph", 150) / Math.max(1, it.optInt("pw", 200))));
            lp.setMargins(px(3), px(3), px(3), px(3));
            g.addView(iv, lp);
            String url = it.optString("preview");
            NET.execute(() -> {
                try (java.io.InputStream in = new java.net.URL(url).openStream()) { Bitmap bm = BitmapFactory.decodeStream(in); iv.post(() -> iv.setImageBitmap(bm)); } catch (Exception ignored) {}
            });
            iv.setOnClickListener(v -> { JSONObject c = cmd("place-sticker"), q = new JSONObject(); put(q, "url", it.optString("url")); put(q, "title", it.optString("title")); put(q, "w", it.optInt("w")); put(q, "h", it.optInt("h")); put(c, "giphy", q); place(c); });
        }
        body.addView(g);
    }

    /** where it goes: filled in by the editor (the page in view, its middle) */
    Consumer<JSONObject> placeAt = c -> {};

    private void place(JSONObject c) {
        placeAt.accept(c);
        send(c);
        if (dlg != null) dlg.dismiss();
    }

    private GridLayout grid(int cols) {
        GridLayout g = new GridLayout(ctx);
        g.setColumnCount(cols);
        return g;
    }

    private GridLayout.LayoutParams cellLp() {
        GridLayout.LayoutParams lp = new GridLayout.LayoutParams();
        lp.width = px(68); lp.height = px(68);
        lp.setMargins(px(4), px(4), px(4), px(4));
        return lp;
    }

    private View cell(String thumb, String emoji, String name, Runnable tap) {
        FrameLayout f = new FrameLayout(ctx);
        GradientDrawable b = new GradientDrawable();
        b.setColor(Color.argb(12, Color.red(ink), Color.green(ink), Color.blue(ink)));
        b.setCornerRadius(px(12));
        f.setBackground(b);
        Bitmap bmp = null;
        if (!thumb.isEmpty()) {
            try { byte[] d = Base64.decode(thumb, Base64.DEFAULT); bmp = BitmapFactory.decodeByteArray(d, 0, d.length); } catch (Throwable ignored) {}
        }
        if (bmp != null) {
            ImageView iv = new ImageView(ctx);
            iv.setImageBitmap(bmp);
            iv.setScaleType(ImageView.ScaleType.FIT_CENTER);
            FrameLayout.LayoutParams lp = new FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT);
            lp.setMargins(px(7), px(7), px(7), px(7));
            f.addView(iv, lp);
        } else {
            TextView t = new TextView(ctx);
            t.setText(emoji.isEmpty() ? "?" : emoji);
            t.setTextSize(TypedValue.COMPLEX_UNIT_SP, 34);
            t.setGravity(Gravity.CENTER);
            f.addView(t, new FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
        }
        if (removing) {
            TextView x = new TextView(ctx);
            x.setText("−");
            x.setTextColor(Color.WHITE);
            x.setGravity(Gravity.CENTER);
            x.setTypeface(Typeface.DEFAULT_BOLD);
            GradientDrawable rb = new GradientDrawable();
            rb.setShape(GradientDrawable.OVAL);
            rb.setColor(Color.rgb(255, 59, 48));
            x.setBackground(rb);
            f.addView(x, new FrameLayout.LayoutParams(px(22), px(22), Gravity.TOP | Gravity.START));
        }
        f.setContentDescription("Add sticker " + name);
        f.setOnClickListener(v -> tap.run());
        return f;
    }

    private TextView text(String s, int sp, boolean bold) {
        TextView t = new TextView(ctx);
        t.setText(s);
        t.setTextColor(ink);
        t.setTextSize(TypedValue.COMPLEX_UNIT_SP, sp);
        if (bold) t.setTypeface(Typeface.create("sans-serif-medium", Typeface.NORMAL));
        return t;
    }

    private JSONObject cmd(String name) {
        JSONObject o = new JSONObject();
        put(o, "cmd", name);
        return o;
    }

    private static void put(JSONObject o, String k, Object v) {
        try { o.put(k, v); } catch (Exception ignored) {}
    }

    private void send(JSONObject o) { send.accept(o); }

    private int px(float v) { return (int) (v * dp); }

    /** the self-test: place the first Orbit sticker without a tap */
    boolean placeFirstForTest() {
        if (packs == null || packs.length() == 0) return false;
        JSONObject pk = packs.optJSONObject(0);
        JSONArray its = pk == null ? null : pk.optJSONArray("items");
        JSONObject it = its == null ? null : its.optJSONObject(0);
        if (it == null) return false;
        JSONObject c = cmd("place-sticker");
        put(c, "builtin", it.optString("id"));
        place(c);
        return true;
    }
}
