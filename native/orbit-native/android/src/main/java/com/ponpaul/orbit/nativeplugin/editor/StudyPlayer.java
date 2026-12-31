package com.ponpaul.orbit.nativeplugin.editor;

import android.annotation.SuppressLint;
import android.graphics.Color;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.View;
import android.webkit.JavascriptInterface;
import android.webkit.WebChromeClient;
import android.webkit.WebResourceRequest;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;
import org.json.JSONObject;

/** Study with me over the notebook: the video in a small card you can drag anywhere, as on the iPad.
 *  The player is YouTube's own, on Orbit's website page (yt-embed.html); the web app says which video. */
final class StudyPlayer {
    private final EditorScreen s;
    private final Ui ui;
    private LinearLayout card, head;
    private WebView web;
    private JSONObject info = new JSONObject();
    private String current = "";
    private boolean playing;
    private double at;
    /** put away in the focus timer's button: not seen, so it waits there */
    private boolean tucked;
    /** where it was put (kept from one notebook to the next) */
    private static float keptX = Float.NaN, keptY = Float.NaN;

    StudyPlayer(EditorScreen s) { this.s = s; ui = s.ui; }
    boolean on() { return card != null; }
    boolean playing() { return playing; }

    void update(JSONObject d) {
        if (d == null) { close(); return; }
        // the video that was waiting has now been chosen by hand: play it
        boolean asked = !info.optBoolean("autoplay", true) && d.optBoolean("autoplay", true);
        info = d;
        String yt = d.optString("yt");
        if (yt.isEmpty()) return;
        try { if (card == null) build(); } catch (Throwable e) { card = null; web = null; return; } // (no web view on this device)
        if (!yt.equals(current)) {
            current = yt;
            playing = false;
            at = d.optDouble("at", 0);
            web.loadUrl(d.optString("origin") + "/yt-embed.html?v=" + android.net.Uri.encode(yt) + (at > 5 ? "&t=" + (int) at : ""));
        } else if (asked && !playing) command("play");
        fill();
        place();
    }
    boolean tucked() { return tucked && card != null; }
    /** into the timer button, or back out of it */
    void tuck(boolean on) {
        if (card == null) return;
        tucked = on;
        if (on) command("pause");
        card.setVisibility(on ? View.GONE : View.VISIBLE);
        s.showTimer();
    }

    @SuppressLint({"SetJavaScriptEnabled", "ClickableViewAccessibility"})
    private void build() {
        card = ui.col();
        card.setBackground(ui.round(ui.panel, 16, true));
        card.setElevation(ui.px(8));
        card.setClipToOutline(true);
        card.setContentDescription("Study with me player");
        head = ui.row();
        head.setGravity(Gravity.CENTER_VERTICAL);
        card.addView(head, new LinearLayout.LayoutParams(-1, ui.px(42)));
        web = new WebView(s.getContext());
        web.setBackgroundColor(Color.BLACK);
        web.getSettings().setJavaScriptEnabled(true);
        web.getSettings().setDomStorageEnabled(true);
        web.getSettings().setMediaPlaybackRequiresUserGesture(false);
        web.addJavascriptInterface(new Object() {
            @JavascriptInterface public void tell(String type, double data) { s.post(() -> told(type, data)); }
        }, "orbitYT");
        web.setWebChromeClient(new WebChromeClient());
        web.setWebViewClient(new WebViewClient() {
            private static final String RELAY = "if(!window.__orbit){window.__orbit=1;window.addEventListener('message',function(e){var m=e.data;if(m&&m.source==='orbit-yt'&&m.type)orbitYT.tell(String(m.type),typeof m.data==='number'?m.data:-1)})}";
            @Override public void onPageStarted(WebView v, String u, android.graphics.Bitmap f) { v.evaluateJavascript(RELAY, null); }
            @Override public void onPageFinished(WebView v, String u) { v.evaluateJavascript(RELAY, null); v.postDelayed(() -> { if (!playing && info.optBoolean("autoplay", true)) command("play"); }, 1500); }
            // YouTube's own links open outside
            @Override public boolean shouldOverrideUrlLoading(WebView v, WebResourceRequest r) {
                if (!r.isForMainFrame()) return false;
                try { s.getContext().startActivity(new android.content.Intent(android.content.Intent.ACTION_VIEW, r.getUrl())); } catch (Exception ignored) {}
                return true;
            }
        });
        card.addView(web, new LinearLayout.LayoutParams(-1, 0));
        float[] d = new float[2];
        head.setOnTouchListener((v, e) -> {
            if (e.getActionMasked() == MotionEvent.ACTION_DOWN) { d[0] = e.getRawX() - card.getTranslationX(); d[1] = e.getRawY() - card.getTranslationY(); }
            else if (e.getActionMasked() == MotionEvent.ACTION_MOVE) { keptX = e.getRawX() - d[0]; keptY = e.getRawY() - d[1]; place(); }
            return true;
        });
        s.addView(card, new FrameLayout.LayoutParams(10, 10));
        card.setAlpha(0);
        card.animate().alpha(1).setDuration(160).start();
    }
    private void told(String type, double data) {
        if (card == null) return;
        if (type.equals("ready") && info.optBoolean("autoplay", true)) command("play");
        if (type.equals("time") && data > 0) { at = data; s.cmd("focus", "action", "video-at", "yt", current, "at", at); }
        if (type.equals("state")) {
            boolean was = playing;
            playing = data == 1 || data == 3;
            if (data == 0 && info.optBoolean("hasNext")) act("video-next");
            if (was != playing) { fill(); FocusPanel.refresh(s); }
        }
    }
    void command(String c) { if (web != null) web.evaluateJavascript("window.postMessage({source:'orbit-yt',cmd:'" + c + "'},'*')", null); }
    void toggle() { command(playing ? "pause" : "play"); }
    private void act(String a, Object... more) {
        Object[] kv = new Object[more.length + 2];
        kv[0] = "action"; kv[1] = a;
        System.arraycopy(more, 0, kv, 2, more.length);
        s.cmd("focus", kv);
    }

    private void fill() {
        if (head == null) return;
        head.removeAllViews();
        boolean small = info.optBoolean("collapsed");
        View g = ui.drawn(c -> { android.graphics.Paint p = new android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG); p.setColor(ui.soft); for (int i = 0; i < 3; i++) for (int k = 0; k < 2; k++) c.drawCircle(Ui.vw / 2 + (k * 2 - 1) * ui.px(2.5f), Ui.vh / 2 + (i - 1) * ui.px(5), ui.px(1.3f), p); });
        head.addView(g, ui.size(22, 40));
        head.addView(ui.icon(playing ? "pause" : "play", playing ? "Pause video" : "Play video", 17, ui.ink, this::toggle), ui.size(38, 40));
        TextView t = ui.text(small ? "" : info.optString("title", "Study with me"), 13, ui.ink);
        t.setMaxLines(1);
        t.setEllipsize(android.text.TextUtils.TruncateAt.END);
        head.addView(t, new LinearLayout.LayoutParams(0, -2, 1));
        String z = info.optString("size", "m");
        if (!small) {
            String[] sizes = {"s", "m", "l"};
            for (String k : sizes) {
                TextView b = ui.text(k.toUpperCase(java.util.Locale.ROOT), 13, k.equals(z) ? ui.ink : ui.soft);
                b.setGravity(Gravity.CENTER);
                b.setContentDescription("Player size " + k.toUpperCase(java.util.Locale.ROOT));
                if (k.equals(z)) b.setBackground(ui.round(ui.wash(0.3), 8, false));
                b.setOnClickListener(v -> act("video-size", "size", k));
                head.addView(b, ui.size(26, 32));
            }
        }
        if (info.optBoolean("hasPrev")) head.addView(ui.icon("skip-back", "Previous video", 16, ui.ink, () -> act("video-prev")), ui.size(34, 40));
        if (info.optBoolean("hasNext")) head.addView(ui.icon("skip-forward", "Next video", 16, ui.ink, () -> act("video-next")), ui.size(34, 40));
        head.addView(ui.icon("minus", "Put away in the timer", 17, ui.ink, () -> tuck(true)), ui.size(34, 40));
        // (the small one plays on)
        head.addView(ui.icon(small ? "maximize-2" : "chevron-down", small ? "Bigger player" : "Small player", 16, ui.ink, () -> act("video-collapse")), ui.size(34, 40));
        head.addView(ui.icon("x", "Close player", 17, ui.ink, () -> act("video-close")), ui.size(34, 40));
    }

    /** its size and place, kept on the screen */
    void place() {
        if (card == null || s.getWidth() == 0) return;
        boolean small = info.optBoolean("collapsed");
        String z = info.optString("size", "m");
        int w = Math.min(ui.px(small ? 240 : z.equals("s") ? 320 : z.equals("l") ? 560 : 420), s.getWidth() - ui.px(24)), vh = w * 9 / 16, h = vh + ui.px(42);
        LinearLayout.LayoutParams v = (LinearLayout.LayoutParams) web.getLayoutParams();
        v.height = vh;
        web.setLayoutParams(v);
        FrameLayout.LayoutParams p = (FrameLayout.LayoutParams) card.getLayoutParams();
        p.width = w; p.height = h; p.gravity = Gravity.TOP | Gravity.LEFT;
        card.setLayoutParams(p);
        float low = s.getHeight() - s.navBottom - ui.px(8) - h, top = s.topInsetPx + ui.px(8);
        float x = Float.isNaN(keptX) ? ui.px(12) : keptX, y = Float.isNaN(keptY) ? low - (s.bar.side.equals("bottom") ? s.bar.size() : 0) : keptY;
        card.setTranslationX(Math.max(ui.px(8), Math.min(s.getWidth() - w - ui.px(8), x)));
        card.setTranslationY(Math.max(top, Math.min(Math.max(top, low), y)));
    }

    void pause() { if (playing) command("pause"); }
    void close() {
        if (card == null) return;
        s.removeView(card);
        web.stopLoading();
        web.loadUrl("about:blank");
        web.destroy();
        card = null; web = null; head = null; current = ""; playing = false; tucked = false;
        s.showTimer();
        FocusPanel.refresh(s);
    }
}
