package com.ponpaul.orbit.nativeplugin.editor;

import android.content.ClipData;
import android.content.ContentValues;
import android.content.Intent;
import android.net.Uri;
import android.provider.MediaStore;
import android.util.Base64;
import android.view.View;
import android.widget.LinearLayout;
import androidx.core.content.FileProvider;
import java.io.File;
import java.io.FileOutputStream;
import java.io.OutputStream;
import java.util.ArrayList;
import java.util.List;
import org.json.JSONArray;
import org.json.JSONObject;

/** share or export: PDF, pictures or an Orbit file; which pages; with or without your writing or the background; to an
 *  app, the device's files, Photos, or a printer. The web app makes the files (the same as its Export). */
final class ExportSheet {
    private ExportSheet() {}
    private static String to = "share";
    private static Ui.Pop busy;
    private static Ui.Slide bar;

    static void open(EditorScreen s) { open(s, null); }
    static void open(EditorScreen s, JSONArray only) {
        Ui ui = s.ui;
        LinearLayout c = ui.col();
        c.setPadding(ui.px(20), 0, ui.px(20), ui.px(20));
        String[] format = {"pdf"}, pages = {only != null ? "only" : "all"};
        boolean[] ink = {true}, back = {true}, flat = {false}, inv = {s.cfg.invert};
        LinearLayout more = ui.col();
        c.addView(ui.head("As"));
        String[] fs = {"pdf", "png", "orbit"};
        Runnable show = () -> more.setVisibility(format[0].equals("orbit") ? View.GONE : View.VISIBLE);
        c.addView(ui.segments(new String[] {"PDF", "Pictures", "Orbit file"}, 0, i -> { format[0] = fs[i]; show.run(); }));
        c.addView(ui.hint("An Orbit file opens in Orbit with everything still editable. Good for LINE."));
        android.widget.EditText range = ui.field("Like 1-3, 5", "");
        range.setContentDescription("Pages to export");
        if (!s.cfg.board) {
            more.addView(ui.head("Pages"));
            String[] ps = only != null ? new String[] {"only", "all", "some"} : new String[] {"all", "this", "some"};
            range.setVisibility(View.GONE);
            more.addView(ui.segments(only != null ? new String[] {only.length() == 1 ? "This page" : "Chosen (" + only.length() + ")", "All", "Some…"} : new String[] {"All", "This page", "Some…"}, 0, i -> { pages[0] = ps[i]; range.setVisibility(ps[i].equals("some") ? View.VISIBLE : View.GONE); }));
            more.addView(range, ui.m(Ui.full(), 0, 8, 0, 0));
        }
        more.addView(ui.toggle("Your writing", null, true, v -> ink[0] = v));
        more.addView(ui.toggle("Page background", "The PDF or paper under your writing", true, v -> back[0] = v));
        more.addView(ui.toggle("Flatten", "Everything becomes part of the page (can't be moved in other apps)", false, v -> flat[0] = v));
        more.addView(ui.toggle("Inverted colours", null, inv[0], v -> inv[0] = v));
        c.addView(more);
        Ui.Pop[] pop = new Ui.Pop[1];
        java.util.function.Consumer<String> go = w -> {
            JSONArray ids = new JSONArray();
            if (format[0].equals("orbit") || pages[0].equals("all")) for (EdConfig.Page p : s.cfg.pages) ids.put(p.id);
            else if (pages[0].equals("this")) ids.put(s.pageId());
            else if (pages[0].equals("only")) ids = only;
            else ids = parse(s, range.getText().toString());
            if (ids.length() == 0) { ui.toast("Type the pages, like 1-3, 5"); return; }
            if (!ink[0] && !back[0]) { ui.toast("Keep the writing or the background"); return; }
            to = w;
            pop[0].close();
            wait(s, format[0].equals("orbit") ? "Making the Orbit file…" : format[0].equals("png") ? "Making the pictures…" : "Making the PDF…");
            s.cmd("export", "pageIds", ids, "format", format[0], "mode", flat[0] ? "flatten" : "vector", "annotations", ink[0], "background", back[0], "invert", inv[0]);
        };
        c.addView(ui.button("Share…", true, () -> go.accept("share")), ui.m(Ui.full(), 0, 16, 0, 0));
        LinearLayout r = ui.row();
        r.addView(ui.button("Save to device", false, () -> go.accept("save")), ui.grow(-2));
        r.addView(ui.button("Print", false, () -> { if (format[0].equals("orbit")) ui.toast("Choose PDF to print"); else { format[0] = "pdf"; go.accept("print"); } }), ui.m(ui.grow(-2), 10, 0, 0, 0));
        c.addView(r, ui.m(Ui.full(), 0, 10, 0, 0));
        pop[0] = ui.sheet("Share or export", ui.scroll(c), 460, 0);
    }
    static JSONArray parse(EditorScreen s, String t) {
        JSONArray a = new JSONArray();
        java.util.TreeSet<Integer> l = new java.util.TreeSet<>();
        for (String x : t.split("[,\\s]+")) try {
            String[] q = x.split("[-–]");
            int i = Integer.parseInt(q[0].trim()), j = q.length > 1 ? Integer.parseInt(q[1].trim()) : i;
            for (int k = Math.max(1, Math.min(i, j)); k <= Math.min(s.cfg.pages.size(), Math.max(i, j)); k++) l.add(k);
        } catch (Exception ignored) {}
        for (int i : l) a.put(s.cfg.pages.get(i - 1).id);
        return a;
    }
    private static void wait(EditorScreen s, String t) {
        LinearLayout c = s.ui.col();
        c.setPadding(s.ui.px(20), 0, s.ui.px(20), s.ui.px(22));
        bar = new Ui.Slide(s.ui, 0, 0, 1, v -> {});
        bar.setEnabled(false);
        c.addView(bar, Ui.full());
        busy = s.ui.sheet(t, c, 360, 0);
    }
    static void progress(EditorScreen s, double v) { if (bar != null) bar.set(v); }

    static void exported(EditorScreen s, JSONObject d) {
        if (busy != null) { busy.close(); busy = null; }
        String err = d.optString("error", "");
        if (!err.isEmpty()) { s.ui.toast("Couldn't export: " + err); return; }
        JSONArray files = d.optJSONArray("files");
        if (files == null) files = new JSONArray().put(d);
        final JSONArray all = files;
        JSONArray merge = d.optJSONArray("merge");
        String where = to;
        to = "share";
        new Thread(() -> {
            List<File> out = new ArrayList<>();
            List<String> mime = new ArrayList<>();
            try {
                File dir = new File(s.getContext().getCacheDir(), "exports");
                dir.mkdirs();
                for (int i = 0; i < all.length(); i++) {
                    JSONObject o = all.getJSONObject(i);
                    File f = new File(dir, o.optString("name", "Orbit.pdf").replaceAll("[\\\\/:*?\"<>|]", "-"));
                    try (OutputStream os = new FileOutputStream(f)) { os.write(Base64.decode(o.optString("b64"), Base64.DEFAULT)); }
                    String m = o.optString("mime", "");
                    out.add(f);
                    mime.add(!m.isEmpty() ? m : f.getName().endsWith(".pdf") ? "application/pdf" : "application/octet-stream");
                }
                s.post(() -> { if (where.equals("save")) save(s, out, mime); else if (where.equals("print")) print(s, out.get(0)); else share(s, out, mime); });
            } catch (Exception e) { s.post(() -> s.ui.toast("Couldn't write the file. Is the device full?")); }
        }, "orbit-export").start();
    }
    private static void share(EditorScreen s, List<File> l, List<String> mime) {
        try {
            ArrayList<Uri> u = new ArrayList<>();
            for (File f : l) u.add(FileProvider.getUriForFile(s.getContext(), s.getContext().getPackageName() + ".fileprovider", f));
            Intent i = new Intent(u.size() == 1 ? Intent.ACTION_SEND : Intent.ACTION_SEND_MULTIPLE).setType(mime.get(0)).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
            if (u.size() == 1) i.putExtra(Intent.EXTRA_STREAM, u.get(0)); else i.putParcelableArrayListExtra(Intent.EXTRA_STREAM, u);
            ClipData c = ClipData.newRawUri("", u.get(0));
            for (int k = 1; k < u.size(); k++) c.addItem(new ClipData.Item(u.get(k)));
            i.setClipData(c);
            s.getContext().startActivity(Intent.createChooser(i, l.get(0).getName()));
        } catch (Exception e) { s.ui.toast("Couldn't share the file"); }
    }
    /** pictures into Photos, files into Downloads › Orbit */
    private static void save(EditorScreen s, List<File> l, List<String> mime) {
        int n = 0;
        boolean pic = mime.get(0).startsWith("image/");
        for (int i = 0; i < l.size(); i++) try {
            ContentValues v = new ContentValues();
            v.put(MediaStore.MediaColumns.DISPLAY_NAME, l.get(i).getName());
            v.put(MediaStore.MediaColumns.MIME_TYPE, mime.get(i));
            Uri u;
            if (android.os.Build.VERSION.SDK_INT >= 29) {
                v.put(MediaStore.MediaColumns.RELATIVE_PATH, pic ? "Pictures/Orbit" : "Download/Orbit");
                u = s.getContext().getContentResolver().insert(pic ? MediaStore.Images.Media.EXTERNAL_CONTENT_URI : MediaStore.Downloads.EXTERNAL_CONTENT_URI, v);
            } else { share(s, l, mime); return; }
            try (OutputStream o = s.getContext().getContentResolver().openOutputStream(u); java.io.InputStream in = new java.io.FileInputStream(l.get(i))) { byte[] b = new byte[65536]; int k; while ((k = in.read(b)) > 0) o.write(b, 0, k); }
            n++;
        } catch (Exception ignored) {}
        s.ui.toast(n == 0 ? "Couldn't save it" : pic ? "Saved to Photos (Orbit album)" : "Saved to Downloads › Orbit");
    }
    private static void print(EditorScreen s, File f) {
        android.print.PrintManager pm = (android.print.PrintManager) s.getContext().getSystemService(android.content.Context.PRINT_SERVICE);
        if (pm == null) { s.ui.toast("This device can't print"); return; }
        pm.print(f.getName(), new android.print.PrintDocumentAdapter() {
            @Override public void onLayout(android.print.PrintAttributes a, android.print.PrintAttributes b, android.os.CancellationSignal c, LayoutResultCallback cb, android.os.Bundle e) { cb.onLayoutFinished(new android.print.PrintDocumentInfo.Builder(f.getName()).setContentType(android.print.PrintDocumentInfo.CONTENT_TYPE_DOCUMENT).build(), true); }
            @Override public void onWrite(android.print.PageRange[] p, android.os.ParcelFileDescriptor d, android.os.CancellationSignal c, WriteResultCallback cb) {
                try (java.io.InputStream in = new java.io.FileInputStream(f); OutputStream o = new FileOutputStream(d.getFileDescriptor())) { byte[] b = new byte[65536]; int k; while ((k = in.read(b)) > 0) o.write(b, 0, k); cb.onWriteFinished(new android.print.PageRange[] {android.print.PageRange.ALL_PAGES}); }
                catch (Exception e) { cb.onWriteFailed(e.getMessage()); }
            }
        }, null);
    }
}
