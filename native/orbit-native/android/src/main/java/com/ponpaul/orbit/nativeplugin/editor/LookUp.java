package com.ponpaul.orbit.nativeplugin.editor;

import android.content.Context;
import android.content.Intent;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Color;
import android.net.ConnectivityManager;
import android.net.NetworkCapabilities;
import android.net.Uri;
import android.os.Handler;
import android.os.Looper;
import android.text.Html;
import android.view.Gravity;
import android.view.View;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.TextView;
import com.google.mlkit.common.model.DownloadConditions;
import com.google.mlkit.common.model.RemoteModelManager;
import com.google.mlkit.nl.translate.TranslateLanguage;
import com.google.mlkit.nl.translate.TranslateRemoteModel;
import com.google.mlkit.nl.translate.Translation;
import com.google.mlkit.nl.translate.Translator;
import com.google.mlkit.nl.translate.TranslatorOptions;
import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.net.URLEncoder;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.Executor;
import java.util.concurrent.Executors;
import org.json.JSONArray;
import org.json.JSONObject;

/** Look Up, the iPad's sheet: the dictionary with sound, Wikipedia, the translation to Thai or English, and links;
 *  without internet, what's on the phone (Wikipedia packs and the on-device translator) */
final class LookUp {
    private final EditorScreen s;
    private final Ui ui;
    private final String term;
    private final LinearLayout dict, wiki, trans;
    private final TextView nothing;
    private boolean dictDone, wikiDone;

    /** how the web is asked (tests answer for it) */
    interface Net {
        boolean online(Context c);
        byte[] get(String url, String body) throws Exception;
    }
    static Net net = new Net() {
        @Override public boolean online(Context c) {
            ConnectivityManager m = c.getSystemService(ConnectivityManager.class);
            NetworkCapabilities n = m == null ? null : m.getNetworkCapabilities(m.getActiveNetwork());
            return n != null && n.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET);
        }
        @Override public byte[] get(String url, String body) throws Exception {
            HttpURLConnection u = (HttpURLConnection) new URL(url).openConnection();
            u.setConnectTimeout(7000);
            u.setReadTimeout(8000);
            u.setRequestProperty("Api-User-Agent", "Samut/1.0 (study planner app)");
            u.setRequestProperty("User-Agent", "Mozilla/5.0 (Linux; Android 14) Samut/1.0");
            if (body != null) {
                u.setDoOutput(true);
                u.setRequestProperty("Content-Type", "application/x-www-form-urlencoded;charset=utf-8");
                try (OutputStream o = u.getOutputStream()) { o.write(body.getBytes(StandardCharsets.UTF_8)); }
            }
            if (u.getResponseCode() / 100 != 2) return null;
            try (InputStream in = u.getInputStream()) {
                ByteArrayOutputStream out = new ByteArrayOutputStream();
                byte[] b = new byte[8192];
                for (int n; (n = in.read(b)) > 0 && out.size() < 4_000_000;) out.write(b, 0, n);
                return out.toByteArray();
            }
        }
    };
    static Executor pool = Executors.newCachedThreadPool();
    private static final Handler main = new Handler(Looper.getMainLooper());

    /** one word or a short phrase gets a dictionary entry */
    static String word(String t) {
        String w = t.replaceAll("^[^\\p{L}\\p{M}]+|[^\\p{L}\\p{M}]+$", "");
        if (OfflineWiki.isThai(w)) return w.length() <= 30 && !w.contains(" ") ? w : null;
        return w.matches("[A-Za-z][A-Za-z'’-]*( [A-Za-z][A-Za-z'’-]*){0,2}") ? w.toLowerCase(java.util.Locale.ROOT) : null;
    }

    static void open(EditorScreen s, String text) {
        String t = text.trim().replaceAll("\\s+", " ");
        if (t.isEmpty()) return;
        new LookUp(s, t.length() > 300 ? t.substring(0, 300) : t);
    }

    private LookUp(EditorScreen s, String term) {
        this.s = s;
        ui = s.ui;
        this.term = term;
        boolean thai = OfflineWiki.isThai(term), online = net.online(s.getContext());
        LinearLayout c = ui.col();
        c.setPadding(ui.px(22), 0, ui.px(22), ui.px(24));
        TextView title = ui.text(term.length() > 120 ? term.substring(0, 120) + "…" : term, 22, ui.ink);
        title.setTypeface(Ui.MEDIUM);
        title.setTextIsSelectable(true);
        c.addView(title, ui.m(Ui.full(), 0, 0, 0, 10));
        if (!online) c.addView(small("No internet: this is what's on your phone.", 13));
        dict = ui.col();
        wiki = ui.col();
        trans = ui.col();
        c.addView(dict);
        c.addView(wiki);
        c.addView(trans);
        nothing = small(online ? "Nothing found in the dictionary or Wikipedia. Try the links below." : "Nothing on this phone for this word. Try the phone’s dictionary.", 14);
        nothing.setVisibility(View.GONE);
        c.addView(nothing);
        String q = Uri.encode(term);
        link(c, "book-open", "Phone dictionary", () -> {
            Intent i = new Intent(Intent.ACTION_PROCESS_TEXT).setType("text/plain").putExtra(Intent.EXTRA_PROCESS_TEXT, term).putExtra(Intent.EXTRA_PROCESS_TEXT_READONLY, true);
            try { s.getContext().startActivity(Intent.createChooser(i, "Look up with")); } catch (Exception e) { ui.toast("No dictionary app on this phone"); }
        });
        if (online) {
            link(c, "globe", "Search the web", () -> s.openUrl("https://www.google.com/search?q=" + q));
            link(c, "languages", thai ? "Translate to English" : "Translate to Thai", () -> s.openUrl("https://translate.google.com/?sl=auto&tl=" + (thai ? "en" : "th") + "&text=" + q + "&op=translate"));
            link(c, "target", "Drugs (MIMS Thailand)", () -> s.openUrl("https://www.google.com/search?q=" + Uri.encode(term + " site:mims.com/thailand")));
            link(c, "notebook-text", "PubMed", () -> s.openUrl("https://pubmed.ncbi.nlm.nih.gov/?term=" + q));
            View[] d = new View[1];
            d[0] = link(c, "download", "Download for offline", () -> downloads(d[0]));
        }
        ui.sheet("Look Up", ui.scroll(c), 520, 620);
        load(thai, online);
        translate(thai, online);
    }

    private TextView small(String t, int size) {
        TextView v = ui.text(t, size, ui.soft);
        v.setPadding(0, 0, 0, ui.px(8));
        return v;
    }
    private View link(LinearLayout into, String icon, String text, Runnable tap) {
        LinearLayout r = ui.row();
        r.setBackground(ui.ripple(ui.round(ui.fill, 14, false), 14));
        r.setPadding(ui.px(14), 0, ui.px(14), 0);
        View i = new View(s.getContext());
        i.setBackground(new Icon(icon, ui.px(17), ui.ink));
        r.addView(i, ui.m(ui.size(18, 18), 0, 0, 10, 0));
        r.addView(ui.text(text, 15, ui.ink), ui.grow(-2));
        r.setContentDescription(text);
        r.setOnClickListener(v -> tap.run());
        into.addView(r, ui.m(ui.size(-1, 48), 0, 8, 0, 0));
        return r;
    }
    private void section(LinearLayout into, String title) {
        TextView t = ui.text(title, 13, ui.soft);
        t.setTypeface(Ui.MEDIUM);
        t.setPadding(0, ui.px(8), 0, ui.px(6));
        into.addView(t);
    }
    private TextView line(LinearLayout into, CharSequence text, int size, int color) {
        TextView t = ui.text("", size, color);
        t.setText(text);
        t.setTextIsSelectable(true);
        t.setPadding(0, ui.px(2), 0, ui.px(2));
        into.addView(t);
        return t;
    }
    private void checkNothing() {
        if (dictDone && wikiDone && dict.getChildCount() == 0 && wiki.getChildCount() == 0) nothing.setVisibility(View.VISIBLE);
    }

    private JSONObject json(String url) {
        try { byte[] b = net.get(url, null); return b == null ? null : new JSONObject(new String(b, StandardCharsets.UTF_8)); } catch (Exception e) { return null; }
    }

    private void load(boolean thai, boolean online) {
        String lang = thai ? "th" : "en", w = word(term);
        if (online && w != null) pool.execute(() -> {
            JSONObject j = json("https://en.wiktionary.org/api/rest_v1/page/definition/" + Uri.encode(w) + "?redirect=true");
            main.post(() -> showDict(w, j, thai));
        });
        else dictDone = true;
        pool.execute(() -> {
            JSONObject j = online ? json("https://" + lang + ".wikipedia.org/api/rest_v1/page/summary/" + Uri.encode(term.replace(' ', '_')) + "?redirect=true") : null;
            // (not answered, or nothing under that name: perhaps in a pack on the phone)
            if (j == null) offline(term);
            else main.post(() -> showWiki(j, lang, false));
        });
    }

    private void offline(String word) {
        OfflineWiki.Result r = OfflineWiki.find(s.getContext(), word);
        main.post(() -> {
            if (r.found != null) {
                try { showWiki(new JSONObject().put("title", r.found.title).put("extract", r.found.text), OfflineWiki.isThai(word) ? "th" : "en", true); } catch (Exception ignored) {}
                return;
            }
            wiki.removeAllViews();
            wikiDone = true;
            if (!r.near.isEmpty()) {
                section(wiki, "Did you mean");
                for (String t : r.near) {
                    TextView v = ui.text(t, 16, ui.accent);
                    v.setGravity(Gravity.CENTER_VERTICAL);
                    v.setContentDescription(t);
                    v.setOnClickListener(x -> pool.execute(() -> offline(t)));
                    wiki.addView(v, ui.size(-1, 48));
                }
            }
            checkNothing();
        });
    }

    private static String plain(String html) { return Html.fromHtml(html.replaceAll("(?s)<style.*?</style>", ""), Html.FROM_HTML_MODE_LEGACY).toString().replaceAll("\\s+", " ").trim(); }

    private void showDict(String w, JSONObject j, boolean thai) {
        dict.removeAllViews();
        dictDone = true;
        if (j != null) {
            JSONArray entries = j.optJSONArray(thai ? "th" : "en");
            if (entries == null && j.keys().hasNext()) entries = j.optJSONArray(j.keys().next());
            LinearLayout body = ui.col();
            for (int i = 0; entries != null && i < Math.min(4, entries.length()); i++) {
                JSONObject m = entries.optJSONObject(i);
                JSONArray defs = m.optJSONArray("definitions");
                int n = 0;
                for (int k = 0; defs != null && k < defs.length() && n < 3; k++) {
                    JSONObject d = defs.optJSONObject(k);
                    String text = plain(d.optString("definition"));
                    if (text.isEmpty()) continue;
                    if (n == 0) line(body, m.optString("partOfSpeech").toLowerCase(java.util.Locale.ROOT), 13, ui.soft).setTypeface(null, android.graphics.Typeface.ITALIC);
                    line(body, ++n + ". " + text, 15, ui.ink);
                    JSONArray ex = d.optJSONArray("examples");
                    if (ex != null && ex.length() > 0) line(body, "   “" + plain(ex.optString(0)) + "”", 14, ui.soft);
                }
            }
            if (body.getChildCount() > 0) {
                section(dict, "Dictionary");
                LinearLayout h = ui.row();
                TextView t = ui.text(w, 17, ui.ink);
                t.setTypeface(Ui.MEDIUM);
                h.addView(t);
                h.addView(ui.icon("volume-2", "Pronounce", 18, ui.ink, () -> Speak.say(s, w)), ui.size(48, 48));
                dict.addView(h);
                dict.addView(body);
            }
        }
        checkNothing();
    }

    private void showWiki(JSONObject j, String lang, boolean kept) {
        wiki.removeAllViews();
        wikiDone = true;
        String extract = j.optString("extract"), title = j.optString("title", term);
        if (!extract.isEmpty() && !j.optString("type").equals("disambiguation")) {
            section(wiki, kept ? "Wikipedia · on this phone" : "Wikipedia");
            LinearLayout row = ui.row();
            row.setGravity(Gravity.TOP);
            LinearLayout text = ui.col();
            line(text, title, 17, ui.ink).setTypeface(Ui.MEDIUM);
            line(text, extract, 15, ui.ink);
            row.addView(text, ui.grow(-2));
            JSONObject thumb = j.optJSONObject("thumbnail");
            if (thumb != null) {
                ImageView iv = new ImageView(s.getContext());
                iv.setScaleType(ImageView.ScaleType.CENTER_CROP);
                row.addView(iv, ui.m(ui.size(84, 84), 12, 0, 0, 0));
                pool.execute(() -> {
                    try {
                        byte[] b = net.get(thumb.optString("source"), null);
                        Bitmap m = b == null ? null : BitmapFactory.decodeByteArray(b, 0, b.length);
                        if (m != null) main.post(() -> iv.setImageBitmap(m));
                    } catch (Exception ignored) {}
                });
            }
            wiki.addView(row, Ui.full());
            if (kept) line(wiki, "From Wikipedia, CC BY-SA 4.0", 12, ui.soft);
            if (net.online(s.getContext())) {
                JSONObject urls = j.optJSONObject("content_urls"), m = urls == null ? null : urls.optJSONObject("mobile");
                String url = m != null ? m.optString("page") : "https://" + lang + ".wikipedia.org/wiki/" + Uri.encode(title.replace(' ', '_'));
                TextView more = ui.text("Read more on Wikipedia", 15, ui.accent);
                more.setGravity(Gravity.CENTER_VERTICAL);
                more.setContentDescription("Read more on Wikipedia");
                more.setOnClickListener(v -> s.openUrl(url));
                wiki.addView(more, ui.size(-1, 48));
            }
        }
        checkNothing();
    }

    // MARK: translation

    /** the translation in Google's two kinds of answer */
    static String parse(byte[] data) {
        try {
            JSONArray a = new JSONArray(new String(data, StandardCharsets.UTF_8));
            Object first = a.opt(0);
            if (first instanceof String) return (String) first;
            JSONArray l = (JSONArray) first;
            if (l.opt(0) instanceof String) return l.optString(0);
            StringBuilder b = new StringBuilder();
            for (int i = 0; i < l.length(); i++) { JSONArray part = l.optJSONArray(i); if (part != null && !part.isNull(0)) b.append(part.optString(0)); }
            return b.toString().trim();
        } catch (Exception e) { return null; }
    }

    private void translate(boolean thai, boolean online) {
        String to = thai ? "en" : "th";
        section(trans, thai ? "Translate · English" : "Translate · Thai");
        TextView t = ui.text("…", 18, ui.ink);
        t.setBackground(ui.round(ui.fill, 12, false));
        t.setPadding(ui.px(14), ui.px(12), ui.px(14), ui.px(12));
        t.setTextIsSelectable(true);
        trans.addView(t, Ui.full());
        if (!online) { onPhone(t, to); return; }
        pool.execute(() -> {
            String got = null;
            try {
                byte[] b = net.get("https://translate.googleapis.com/translate_a/single?client=gtx&sl=auto&tl=" + to + "&dt=t&ie=UTF-8&oe=UTF-8", "q=" + URLEncoder.encode(term, "UTF-8"));
                got = b == null ? null : parse(b);
                if (got == null || got.isEmpty()) {
                    b = net.get("https://clients5.google.com/translate_a/t?client=dict-chrome-ex&sl=auto&tl=" + to + "&q=" + URLEncoder.encode(term, "UTF-8"), null);
                    got = b == null ? null : parse(b);
                }
            } catch (Exception ignored) {}
            String g = got;
            main.post(() -> { if (g != null && !g.isEmpty()) t.setText(g); else onPhone(t, to); });
        });
    }

    private static Translator translator(String to) {
        return Translation.getClient(new TranslatorOptions.Builder()
            .setSourceLanguage(to.equals("th") ? TranslateLanguage.ENGLISH : TranslateLanguage.THAI)
            .setTargetLanguage(to.equals("th") ? TranslateLanguage.THAI : TranslateLanguage.ENGLISH).build());
    }

    private void plainNote(TextView t, String words) {
        t.setBackground(null);
        t.setPadding(0, 0, 0, 0);
        t.setTextSize(14);
        t.setTextColor(ui.soft);
        t.setText(words);
    }

    private void onPhone(TextView t, String to) {
        String later = net.online(s.getContext()) ? "Couldn’t translate right now — use the Translate button below." : "To translate without internet, download Thai and English under “Download for offline” while you have internet.";
        try {
            RemoteModelManager.getInstance().isModelDownloaded(new TranslateRemoteModel.Builder(TranslateLanguage.THAI).build())
                .addOnSuccessListener(here -> {
                    if (!here) { plainNote(t, later); return; }
                    Translator tr = translator(to);
                    tr.translate(term).addOnSuccessListener(r -> { t.setText(r); tr.close(); }).addOnFailureListener(e -> { plainNote(t, later); tr.close(); });
                })
                .addOnFailureListener(e -> plainNote(t, later));
        } catch (Throwable e) { plainNote(t, later); }
    }

    private void downloads(View anchor) {
        List<Ui.Item> l = new ArrayList<>();
        for (OfflineWiki.Pack p : OfflineWiki.ALL) {
            int part = OfflineWiki.going.getOrDefault(p.id, -2);
            boolean here = OfflineWiki.has(s.getContext(), p);
            Ui.Item i = new Ui.Item(here ? "circle-check" : "download", p.name, () -> {
                if (here) return;
                if (part >= 0) { OfflineWiki.going.remove(p.id); return; }
                OfflineWiki.download(s.getContext(), p);
                ui.toast(OfflineWiki.going.getOrDefault(p.id, 0) < 0 ? "Not enough space on this phone" : "Downloading " + p.name + " · keep Samut open");
            });
            l.add(i.sub(p.inside ? "Comes with Samut · " + p.mb + " MB" : here ? "On this phone · " + p.mb + " MB" : part >= 0 ? "Downloading… " + part + "% of " + p.mb + " MB · tap to cancel" : part == -1 ? "That didn't work. Try again" : p.about + " · " + p.mb + " MB"));
        }
        l.add(new Ui.Item("languages", "Thai and English translator", () -> {
            ui.toast("Downloading the translator…");
            translator("th").downloadModelIfNeeded(new DownloadConditions.Builder().build())
                .addOnSuccessListener(x -> ui.toast("The translator is on this phone"))
                .addOnFailureListener(e -> ui.toast("The translator didn’t download. Try again"));
        }).sub("Translates without internet"));
        ui.menu(anchor, "Wikipedia without internet", l, 320);
    }
}
