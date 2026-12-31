package com.ponpaul.orbit.nativeplugin;

import android.annotation.SuppressLint;
import android.app.Activity;
import android.app.Dialog;
import android.graphics.Color;
import android.os.Handler;
import android.os.Looper;
import android.util.Base64;
import android.view.Gravity;
import android.view.ViewGroup;
import android.webkit.CookieManager;
import android.webkit.URLUtil;
import android.webkit.WebResourceRequest;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.LinearLayout;
import android.widget.TextView;
import android.widget.Toast;

import androidx.core.view.ViewCompat;
import androidx.core.view.WindowInsetsCompat;

import org.json.JSONObject;

import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.util.concurrent.Executors;

/**
 * A shared link (a GoodNotes share page, any PDF link) in a page of its own; whatever is downloaded there comes back.
 * The page gets no bridge into the app: downloads are read through WebView's own download callback.
 */
final class WebImport {
    private static final int LIMIT = 150 * 1024 * 1024;

    interface Done {
        /** data "" when closed without a file */
        void file(String data, String name, String mime);
    }

    private final Activity activity;
    private final Done done;
    private final Handler main = new Handler(Looper.getMainLooper());
    private Dialog dialog;
    private WebView web;
    private boolean finished;
    private boolean busy;

    WebImport(Activity activity, Done done) {
        this.activity = activity;
        this.done = done;
    }

    static boolean webLink(String url) {
        return url != null && (url.startsWith("https://") || url.startsWith("http://"));
    }

    @SuppressLint("SetJavaScriptEnabled")
    void show(String url) {
        float dp = activity.getResources().getDisplayMetrics().density;
        LinearLayout all = new LinearLayout(activity);
        all.setOrientation(LinearLayout.VERTICAL);
        all.setBackgroundColor(Color.WHITE);
        TextView close = new TextView(activity);
        close.setText("✕  Close");
        close.setTextSize(16);
        close.setTextColor(Color.BLACK);
        close.setGravity(Gravity.CENTER_VERTICAL);
        close.setPadding((int) (16 * dp), 0, (int) (16 * dp), 0);
        close.setOnClickListener(v -> dialog.dismiss());
        all.addView(close, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, (int) (48 * dp)));
        web = new WebView(activity);
        web.getSettings().setJavaScriptEnabled(true);
        web.getSettings().setDomStorageEnabled(true);
        web.getSettings().setAllowFileAccess(false);
        web.getSettings().setAllowContentAccess(false);
        web.setWebViewClient(new WebViewClient() {
            @Override public boolean shouldOverrideUrlLoading(WebView v, WebResourceRequest r) {
                return !webLink(r.getUrl().toString());
            }
        });
        web.setDownloadListener((from, agent, disposition, mime, length) -> {
            if (busy || finished) return;
            busy = true;
            String name = URLUtil.guessFileName(from, disposition, mime);
            Toast.makeText(activity, "Getting " + name + "…", Toast.LENGTH_SHORT).show();
            if (from.startsWith("blob:")) fetchBlob(from, name, mime);
            else if (from.startsWith("data:")) {
                int comma = from.indexOf(',');
                if (comma > 0 && from.substring(0, comma).endsWith(";base64")) finish(from.substring(comma + 1), name, mime);
                else fail();
            } else fetch(from, agent, name, mime);
        });
        all.addView(web, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1));
        ViewCompat.setOnApplyWindowInsetsListener(all, (v, insets) -> {
            androidx.core.graphics.Insets i = insets.getInsets(WindowInsetsCompat.Type.systemBars() | WindowInsetsCompat.Type.ime());
            v.setPadding(i.left, i.top, i.right, i.bottom);
            return insets;
        });
        dialog = new Dialog(activity, android.R.style.Theme_DeviceDefault_Light_NoActionBar);
        dialog.setContentView(all);
        // back: the page before, then out
        dialog.setOnKeyListener((d, key, e) -> {
            if (key != android.view.KeyEvent.KEYCODE_BACK || e.getAction() != android.view.KeyEvent.ACTION_UP || !web.canGoBack()) return false;
            web.goBack();
            return true;
        });
        dialog.setOnDismissListener(d -> {
            web.destroy();
            if (!finished) {
                finished = true;
                done.file("", "", "");
            }
        });
        dialog.show();
        web.loadUrl(url);
    }

    private void finish(String data, String name, String mime) {
        if (finished) return;
        finished = true;
        done.file(data, name, mime == null ? "" : mime);
        dialog.dismiss();
    }

    private void fail() {
        busy = false;
        Toast.makeText(activity, "That file couldn’t be downloaded.", Toast.LENGTH_LONG).show();
    }

    private void fetch(String from, String agent, String name, String mime) {
        String cookie = CookieManager.getInstance().getCookie(from);
        Executors.newSingleThreadExecutor().execute(() -> {
            try {
                HttpURLConnection c = (HttpURLConnection) new URL(from).openConnection();
                c.setRequestProperty("User-Agent", agent);
                if (cookie != null) c.setRequestProperty("Cookie", cookie);
                if (c.getResponseCode() >= 400) throw new java.io.IOException();
                ByteArrayOutputStream out = new ByteArrayOutputStream();
                try (InputStream in = c.getInputStream()) {
                    byte[] buf = new byte[65536];
                    for (int n; (n = in.read(buf)) > 0; ) {
                        out.write(buf, 0, n);
                        if (out.size() > LIMIT) throw new java.io.IOException();
                    }
                }
                String data = Base64.encodeToString(out.toByteArray(), Base64.NO_WRAP);
                main.post(() -> finish(data, name, mime));
            } catch (Throwable e) {
                main.post(this::fail);
            }
        });
    }

    /** a file the page made itself: read by the page, collected when ready */
    private void fetchBlob(String from, String name, String mime) {
        web.evaluateJavascript("(function(){window.__samut=null;fetch(" + JSONObject.quote(from) + ").then(function(r){return r.blob()}).then(function(b){var f=new FileReader();f.onload=function(){window.__samut=String(f.result)};f.readAsDataURL(b)}).catch(function(){window.__samut=''})})()", null);
        collect(name, mime, 0);
    }

    private void collect(String name, String mime, int tries) {
        if (finished) return;
        web.evaluateJavascript("window.__samut", value -> {
            if (value == null || "null".equals(value)) {
                if (tries < 240) main.postDelayed(() -> collect(name, mime, tries + 1), 500);
                else fail();
                return;
            }
            // the answer is a quoted string; base64 has nothing to unescape but "\/"
            String url = value.substring(1, value.length() - 1).replace("\\/", "/");
            int comma = url.indexOf(',');
            if (comma < 0) fail();
            else finish(url.substring(comma + 1), name, mime);
        });
    }
}
