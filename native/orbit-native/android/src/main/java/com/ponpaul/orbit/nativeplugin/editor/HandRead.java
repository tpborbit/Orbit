package com.ponpaul.orbit.nativeplugin.editor;

import android.graphics.RectF;
import android.widget.EditText;
import android.widget.LinearLayout;
import com.google.mlkit.common.model.DownloadConditions;
import com.google.mlkit.common.model.RemoteModelManager;
import com.google.mlkit.vision.digitalink.DigitalInkRecognition;
import com.google.mlkit.vision.digitalink.DigitalInkRecognitionModel;
import com.google.mlkit.vision.digitalink.DigitalInkRecognitionModelIdentifier;
import com.google.mlkit.vision.digitalink.DigitalInkRecognizer;
import com.google.mlkit.vision.digitalink.DigitalInkRecognizerOptions;
import com.google.mlkit.vision.digitalink.Ink;
import com.google.mlkit.vision.digitalink.RecognitionContext;
import com.google.mlkit.vision.digitalink.WritingArea;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.function.Consumer;

/** handwriting → words, on the device (Google's ink reader; each language is fetched once, about 20 MB) */
final class HandRead {
    private final EditorScreen s;
    private final Ui ui;
    HandRead(EditorScreen s) { this.s = s; ui = s.ui; }
    static final String[][] LANGS = {{"th-TH", "ไทย"}, {"en-US", "English"}};
    private static final Map<String, DigitalInkRecognizer> ready = new HashMap<>();

    private String lang() { return s.prefs.getString("read-lang", "en-US"); }

    static String langName(String lang) { for (String[] l : LANGS) if (l[0].equals(lang)) return l[1]; return lang; }
    static final String OFFLINE = "Connect to the internet once, so Samut can fetch the handwriting reader. After that it works without internet";

    private static boolean online(android.content.Context c) {
        android.net.ConnectivityManager m = (android.net.ConnectivityManager) c.getSystemService(android.content.Context.CONNECTIVITY_SERVICE);
        android.net.NetworkCapabilities n = m == null || m.getActiveNetwork() == null ? null : m.getNetworkCapabilities(m.getActiveNetwork());
        return n != null && n.hasCapability(android.net.NetworkCapabilities.NET_CAPABILITY_INTERNET);
    }

    /** the reader of one language: fetched once (about 20 MB); without internet the first time it says so */
    static void reader(EditorScreen s, String lang, Consumer<DigitalInkRecognizer> then, Consumer<String> no) {
        if (ready.containsKey(lang)) { then.accept(ready.get(lang)); return; }
        try {
            DigitalInkRecognitionModelIdentifier id = DigitalInkRecognitionModelIdentifier.fromLanguageTag(lang);
            if (id == null) { no.accept("That language can't be read"); return; }
            DigitalInkRecognitionModel m = DigitalInkRecognitionModel.builder(id).build();
            Runnable open = () -> { DigitalInkRecognizer r = DigitalInkRecognition.getClient(DigitalInkRecognizerOptions.builder(m).build()); ready.put(lang, r); then.accept(r); };
            RemoteModelManager.getInstance().isModelDownloaded(m).addOnCompleteListener(have -> {
                if (have.isSuccessful() && Boolean.TRUE.equals(have.getResult())) { open.run(); return; }
                if (!online(s.getContext())) { no.accept(OFFLINE); return; }
                s.ui.toast("Fetching the " + langName(lang) + " handwriting reader (once, about 20 MB)…");
                RemoteModelManager.getInstance().download(m, new DownloadConditions.Builder().build())
                    .addOnSuccessListener(v -> open.run())
                    .addOnFailureListener(e -> no.accept(OFFLINE));
            });
        } catch (Throwable e) { no.accept("This device can't read handwriting"); }
    }

    /** tests stand in for the reader (there's none on the build machine): language and lines → words */
    static java.util.function.BiFunction<String, List<List<EdObj>>, String> pretend;

    /** what these lines of writing say, in the chosen language */
    static void read(EditorScreen s, List<List<EdObj>> lines, Consumer<String> done, Consumer<String> no) { read(s, s.prefs.getString("read-lang", "en-US"), lines, done, no); }
    static void read(EditorScreen s, String lang, List<List<EdObj>> lines, Consumer<String> done, Consumer<String> no) {
        if (pretend != null) { String t = pretend.apply(lang, lines); if (t == null) no.accept(OFFLINE); else done.accept(t); return; }
        reader(s, lang, r -> words(r, lines, 0, new StringBuilder(), done), no);
    }
    /** both languages, one after the other (for search: a page's writing is found by either) */
    static void readBoth(EditorScreen s, List<List<EdObj>> lines, Consumer<String> done, Consumer<String> no) {
        String first = s.prefs.getString("read-lang", "en-US"), other = first.equals(LANGS[0][0]) ? LANGS[1][0] : LANGS[0][0];
        read(s, first, lines, a -> read(s, other, lines, b -> done.accept(a + "\n" + b), x -> done.accept(a)), no);
    }

    /** strokes gathered into lines, top to bottom */
    static List<List<EdObj>> lines(List<EdObj> ink) {
        List<EdObj> l = new ArrayList<>();
        for (EdObj o : ink) if (o.isStroke() && !"highlighter".equals(o.tool)) l.add(o);
        List<Float> hs = new ArrayList<>();
        for (EdObj o : l) hs.add(o.pageBounds().height());
        java.util.Collections.sort(hs);
        float typical = hs.isEmpty() ? 12 : Math.max(6, hs.get(Math.min(hs.size() - 1, hs.size() * 2 / 3)));
        l.sort((a, b) -> Float.compare(a.pageBounds().centerY(), b.pageBounds().centerY()));
        List<List<EdObj>> out = new ArrayList<>();
        List<Float> mid = new ArrayList<>();
        // the tall strokes make the lines; dots and vowels join the nearest
        for (int pass = 0; pass < 2; pass++) for (EdObj o : l) {
            boolean small = o.pageBounds().height() < typical * 0.45;
            if (small != (pass == 1)) continue;
            float y = o.pageBounds().centerY();
            int best = -1;
            float bd = small ? 1e9f : typical * 0.75f;
            for (int i = 0; i < mid.size(); i++) if (Math.abs(mid.get(i) - y) < bd) { bd = Math.abs(mid.get(i) - y); best = i; }
            if (best < 0) { out.add(new ArrayList<>()); mid.add(y); best = out.size() - 1; }
            List<EdObj> g = out.get(best);
            g.add(o);
            if (!small) mid.set(best, mid.get(best) + (y - mid.get(best)) / g.size());
        }
        Integer[] ord = new Integer[out.size()];
        for (int i = 0; i < ord.length; i++) ord[i] = i;
        java.util.Arrays.sort(ord, (a, b) -> Float.compare(mid.get(a), mid.get(b)));
        List<List<EdObj>> r = new ArrayList<>();
        for (int i : ord) { out.get(i).sort((a, b) -> Long.compare(NotebookView.createdAt(a), NotebookView.createdAt(b))); r.add(out.get(i)); }
        return r;
    }
    static Ink ink(List<EdObj> l) {
        Ink.Builder b = Ink.builder();
        long t = 0;
        for (EdObj o : l) {
            Ink.Stroke.Builder k = Ink.Stroke.builder();
            for (int i = 0; i + 1 < o.pts.length; i += 3) { double[] q = o.toPage(o.pts[i], o.pts[i + 1]); k.addPoint(Ink.Point.create((float) q[0], (float) q[1], t += 8)); }
            t += 120;
            b.addStroke(k.build());
        }
        return b.build();
    }
    static void words(DigitalInkRecognizer r, List<List<EdObj>> lines, int i, StringBuilder out, Consumer<String> done) {
        if (i >= lines.size()) { done.accept(out.toString()); return; }
        RectF b = null;
        for (EdObj o : lines.get(i)) if (b == null) b = o.pageBounds(); else b.union(o.pageBounds());
        RecognitionContext c = RecognitionContext.builder().setPreContext(out.length() > 20 ? out.substring(out.length() - 20) : out.toString()).setWritingArea(new WritingArea(Math.max(20, b.width() * 1.1f), Math.max(12, b.height()))).build();
        r.recognize(ink(lines.get(i)), c).addOnCompleteListener(t -> {
            if (t.isSuccessful() && !t.getResult().getCandidates().isEmpty()) { if (out.length() > 0) out.append('\n'); out.append(t.getResult().getCandidates().get(0).getText()); }
            words(r, lines, i + 1, out, done);
        });
    }

    /** show what the writing says (to check, edit, copy); convert: ready to take the writing's place */
    void read(List<EdObj> items, boolean convert) {
        List<List<EdObj>> ls = lines(items);
        if (ls.isEmpty()) { ui.toast("Circle some handwriting first"); return; }
        EdConfig.Page p = s.pages.selPage;
        LinearLayout c = ui.col();
        c.setPadding(ui.px(20), 0, ui.px(20), ui.px(18));
        EditText e = ui.field("", "Reading…");
        e.setSingleLine(false);
        e.setGravity(android.view.Gravity.TOP);
        e.setPadding(ui.px(14), ui.px(12), ui.px(14), ui.px(12));
        e.setMinLines(3);
        Runnable[] go = new Runnable[1];
        int at = 0;
        String[] n = new String[LANGS.length];
        for (int i = 0; i < n.length; i++) { n[i] = LANGS[i][1]; if (LANGS[i][0].equals(lang())) at = i; }
        c.addView(ui.segments(n, at, i -> { s.prefs.edit().putString("read-lang", LANGS[i][0]).apply(); go[0].run(); }), ui.m(Ui.full(), 0, 4, 0, 10));
        c.addView(e, Ui.full());
        go[0] = () -> { e.setText("Reading…"); read(s, lang(), ls, e::setText, no -> { e.setText(""); e.setHint(no); }); };
        Ui.Flow f = ui.flow(8);
        Ui.Pop[] pop = new Ui.Pop[1];
        java.util.function.Supplier<String> t = () -> { String x = e.getText().toString(); return x.equals("Reading…") ? "" : x.trim(); };
        Runnable replace = () -> { if (t.get().isEmpty()) return; pop[0].close(); replace(items, p, t.get(), ls); };
        f.put(ui.button("Replace the writing", convert, replace), -2, ui.px(44));
        f.put(ui.button("Copy", !convert, () -> { s.clip.text(t.get()); pop[0].close(); }), -2, ui.px(44));
        f.put(ui.button("Add beside it", false, () -> { pop[0].close(); RectF b = box(items); s.typing.put(p, b.left, b.bottom + 24, t.get()); }), -2, ui.px(44));
        f.put(ui.button("Look up", false, () -> { String x = t.get(); pop[0].close(); PdfText.lookUp(s, x); }), -2, ui.px(44));
        f.put(ui.button("Translate", false, () -> { String x = t.get(); pop[0].close(); PdfText.translate(s, x); }), -2, ui.px(44));
        f.put(ui.button("Read aloud", false, () -> Speak.say(s, t.get())), -2, ui.px(44));
        c.addView(f, ui.m(Ui.full(), 0, 14, 0, 0));
        pop[0] = ui.sheet(convert ? "Convert to text" : "Read handwriting", c, 500, 0);
        go[0].run();
    }
    private static RectF box(List<EdObj> l) { RectF b = null; for (EdObj o : l) if (b == null) b = o.pageBounds(); else b.union(o.pageBounds()); return b; }
    private void replace(List<EdObj> items, EdConfig.Page p, String t, List<List<EdObj>> ls) {
        RectF b = box(items);
        String colour = "#1d1d1f";
        for (EdObj o : items) if (o.isStroke()) { colour = o.color; break; }
        double size = Math.max(10, Math.min(60, Math.round(b.height() / Math.max(1, ls.size()) * 0.72)));
        try {
            org.json.JSONObject d = new org.json.JSONObject().put("variant", "text").put("text", t).put("fontSize", size).put("color", colour).put("fill", "").put("align", "left").put("bold", false).put("font", s.cfg.text.optString("font", "sans"));
            double w = Math.min(p.w - b.left, Math.max(b.width() * 1.25 + 20, 60));
            EdObj n = s.item(p, "text", Math.max(0, b.left - 4), Math.max(0, b.top - 4), w, TextDraw.height(d, w), d);
            Map<String, EdObj> ch = new LinkedHashMap<>();
            for (EdObj o : items) if (o.isStroke()) ch.put(o.id, null);
            ch.put(n.id, n);
            s.model.commit(ch);
            s.pages.select(p, java.util.Collections.singletonList(n.id));
        } catch (Exception ignored) {}
    }
}
