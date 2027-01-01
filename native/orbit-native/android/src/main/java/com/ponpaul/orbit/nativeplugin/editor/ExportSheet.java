package com.ponpaul.orbit.nativeplugin.editor;

import android.content.ClipData;
import android.content.ContentValues;
import android.content.Intent;
import android.net.Uri;
import android.provider.MediaStore;
import android.util.Base64;
import android.view.Gravity;
import android.view.View;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import androidx.core.content.FileProvider;
import java.io.File;
import java.io.FileOutputStream;
import java.io.OutputStream;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.Set;
import java.util.TreeSet;
import org.json.JSONArray;
import org.json.JSONObject;

/** share or export: PDF, pictures or an Orbit file; which pages; with or without your writing or the background; to an
 *  app, the device's files, Photos, or a printer. The web app makes the files (the same as its Export). */
final class ExportSheet {
    private ExportSheet() {}
    private static String to = "share";
    private static Ui.Pop busy;
    private static Ui.Slide bar;

    static void open(EditorScreen s) { open(s, (JSONArray) null); }
    static final String[] TAPE_MODES = {"as", "covered", "removed"};
    private static final String[] TAPE_NOTES = {
        "Tapes you opened stay open. Words under a tape can still be copied from an editable PDF; choose All covered to hide them.",
        "A practice sheet: every tape is covered. Pages with tape become pictures, so nothing under it can be read or copied.",
        "An answer sheet: no tapes. Your notebook keeps them."};

    /** the pages with a tape on them (their owners) */
    static Set<String> pagesWithTape(EditorScreen s) {
        Set<String> l = new HashSet<>();
        for (EdObj o : s.model.objs.values()) {
            String k = o.data().optString("kind");
            if ("shape".equals(o.type) && (k.equals("tape") || k.equals("washi")) && !s.model.hidden.contains(o.layer())) l.add(o.owner);
        }
        return l;
    }

    /** only: pages already picked (the page menu, the page list); they open under Choose */
    static void open(EditorScreen s, JSONArray only) {
        Ui ui = s.ui;
        LinearLayout c = ui.col();
        c.setPadding(ui.px(20), 0, ui.px(20), ui.px(20));
        int n = s.cfg.pages.size();
        String[] fs = {"pdf", "png", "orbit"};
        String[] format = {s.prefs.getString("export-format", "pdf")};
        // all, this page, flagged, choose (tiles); tapes always start "as they are": a remembered "All removed" could hand out the answers
        int[] range = {only != null ? 3 : Math.max(0, Math.min(2, s.prefs.getInt("export-range", 0)))}, tapes = {0};
        boolean[] ink = {s.prefs.getBoolean("export-ink", true)}, back = {s.prefs.getBoolean("export-back", true)}, flat = {s.prefs.getBoolean("export-flat", false)}, inv = {s.cfg.invert};
        TreeSet<Integer> chosen = new TreeSet<>();
        if (only != null) for (int i = 0; i < n; i++) for (int k = 0; k < only.length(); k++) if (s.cfg.pages.get(i).id.equals(only.optString(k))) chosen.add(i);
        Set<String> taped = pagesWithTape(s);

        LinearLayout pagesBox = ui.col(), include = ui.col(), tapeBox = ui.col(), pdfBox = ui.col();
        LinearLayout chooser = ui.col();
        TextView count = ui.text("", 13, ui.accent), error = ui.text("", 12.5, ui.red);
        count.setTypeface(Ui.MEDIUM);
        EditText typed = ui.field("Or type pages: 1-3, 5, 8-", "");
        typed.setContentDescription("Pages to export");
        Ui.Flow tiles = ui.flow(8);
        List<View> marks = new ArrayList<>();
        boolean[] syncing = {false};

        Runnable[] refresh = new Runnable[1];
        refresh[0] = () -> {
            chooser.setVisibility(range[0] == 3 ? View.VISIBLE : View.GONE);
            count.setText(chosen.size() + (chosen.size() == 1 ? " page" : " pages") + " picked");
            for (int i = 0; i < marks.size(); i++) marks.get(i).setVisibility(chosen.contains(i) ? View.VISIBLE : View.INVISIBLE);
            boolean whole = format[0].equals("orbit");
            pagesBox.setVisibility(whole || s.cfg.board ? View.GONE : View.VISIBLE);
            include.setVisibility(whole ? View.GONE : View.VISIBLE);
            pdfBox.setVisibility(format[0].equals("pdf") ? View.VISIBLE : View.GONE);
            boolean matter = false;
            if (!whole && !taped.isEmpty()) for (int i : picked(s, range[0], chosen)) matter |= taped.contains(s.cfg.pages.get(i).owner);
            tapeBox.setVisibility(matter ? View.VISIBLE : View.GONE);
            boolean bad = range[0] == 3 && typed.getText().toString().trim().length() > 0 && parseRange(typed.getText().toString(), n) == null;
            error.setText(bad ? "Pages like 1-3, 5, 8-" : !ink[0] && !back[0] ? "Include at least one of the two." : "");
            error.setVisibility(error.getText().length() > 0 ? View.VISIBLE : View.GONE);
        };
        Runnable write = () -> { syncing[0] = true; typed.setText(rangeText(chosen)); syncing[0] = false; };
        typed.addTextChangedListener(new android.text.TextWatcher() {
            @Override public void beforeTextChanged(CharSequence a, int b, int k, int d) {}
            @Override public void onTextChanged(CharSequence a, int b, int k, int d) {}
            @Override public void afterTextChanged(android.text.Editable e) {
                if (syncing[0]) return;
                // typing a range lights up its tiles
                List<Integer> l = parseRange(e.toString(), n);
                if (l != null) { chosen.clear(); chosen.addAll(l); } else if (e.toString().trim().isEmpty()) chosen.clear();
                refresh[0].run();
            }
        });

        // Pages
        pagesBox.addView(ui.head("Pages"));
        int flagged = 0;
        for (EdConfig.Page p : s.cfg.pages) if (p.flagged) flagged++;
        pagesBox.addView(ui.segments(new String[] {"All", "This page", "Flagged (" + flagged + ")", "Choose"}, range[0], i -> {
            range[0] = i;
            if (i < 3) s.prefs.edit().putInt("export-range", i).apply();
            // Choose starts from this page when nothing is picked yet
            if (i == 3 && chosen.isEmpty()) chosen.add(s.pages.currentPage());
            if (i == 3) { fillTiles(s, tiles, marks, chosen, () -> { write.run(); refresh[0].run(); }); write.run(); }
            refresh[0].run();
        }));
        LinearLayout quick = ui.row();
        quick.addView(count, ui.grow(-2));
        String[] names = {"Select all", "None", "Flagged"};
        for (int k = 0; k < 3; k++) {
            int which = k;
            TextView b = ui.text(names[k], 14, ui.accent);
            b.setTypeface(Ui.MEDIUM);
            b.setGravity(Gravity.CENTER);
            b.setPadding(ui.px(8), 0, ui.px(8), 0);
            b.setContentDescription(names[k]);
            b.setOnClickListener(v -> {
                chosen.clear();
                if (which != 1) for (int i = 0; i < n; i++) if (which == 0 || s.cfg.pages.get(i).flagged) chosen.add(i);
                write.run();
                refresh[0].run();
            });
            quick.addView(b, ui.size(-2, 48));
        }
        chooser.addView(quick);
        ScrollView sc = ui.scroll(tiles);
        sc.setOnTouchListener((v, e) -> { v.getParent().requestDisallowInterceptTouchEvent(true); return false; });
        chooser.addView(sc, ui.size(-1, 230));
        chooser.addView(typed, ui.m(Ui.full(), 0, 8, 0, 0));
        pagesBox.addView(chooser);
        c.addView(pagesBox);

        // Include
        include.addView(ui.head("Include"));
        include.addView(ui.toggle("Writing, shapes, text and cards", null, ink[0], v -> { ink[0] = v; s.prefs.edit().putBoolean("export-ink", v).apply(); refresh[0].run(); }));
        include.addView(ui.toggle("Page background (PDF / paper)", null, back[0], v -> { back[0] = v; s.prefs.edit().putBoolean("export-back", v).apply(); refresh[0].run(); }));
        if (s.cfg.invert) include.addView(ui.toggle("Inverted colours (as on screen)", null, true, v -> inv[0] = v));
        include.addView(error);
        c.addView(include);

        // Tapes: only when a chosen page has one
        tapeBox.addView(ui.head("Tapes"));
        TextView note = ui.hint(TAPE_NOTES[0]);
        tapeBox.addView(ui.segments(new String[] {"As they are", "All covered", "All removed"}, 0, i -> { tapes[0] = i; note.setText(TAPE_NOTES[i]); }));
        tapeBox.addView(note);
        c.addView(tapeBox);

        // Format
        c.addView(ui.head("Format"));
        c.addView(ui.segments(new String[] {"PDF", "Images (PNG)", "Samut file"}, format[0].equals("png") ? 1 : format[0].equals("orbit") ? 2 : 0, i -> {
            format[0] = fs[i];
            s.prefs.edit().putString("export-format", fs[i]).apply();
            refresh[0].run();
        }));
        c.addView(ui.hint("Images: one picture per page. Samut file: the whole notebook (writing, recordings), opens fully editable in Samut, best for sending in LINE."));
        pdfBox.addView(ui.head("PDF"));
        pdfBox.addView(ui.segments(new String[] {"Editable (vector)", "Flattened"}, flat[0] ? 1 : 0, i -> { flat[0] = i == 1; s.prefs.edit().putBoolean("export-flat", flat[0]).apply(); }));
        pdfBox.addView(ui.hint("Editable keeps the PDF’s text selectable and your ink sharp. Flattened turns each page into one picture."));
        c.addView(pdfBox);

        Ui.Pop[] pop = new Ui.Pop[1];
        java.util.function.Consumer<String> go = w -> {
            boolean whole = format[0].equals("orbit");
            JSONArray ids = new JSONArray();
            for (int i : whole ? picked(s, 0, chosen) : picked(s, s.cfg.board ? 0 : range[0], chosen)) ids.put(s.cfg.pages.get(i).id);
            if (ids.length() == 0) { ui.toast(range[0] == 2 ? "No pages are flagged" : "Choose some pages"); return; }
            if (!ink[0] && !back[0]) { ui.toast("Include at least one of the two."); return; }
            to = w;
            pop[0].close();
            wait(s, whole ? "Making the Samut file…" : format[0].equals("png") ? "Making the pictures…" : "Making the PDF…");
            s.cmd("export", "pageIds", ids, "format", format[0], "mode", flat[0] ? "flatten" : "vector", "annotations", ink[0], "background", back[0], "invert", inv[0],
                "tapes", tapeBox.getVisibility() == View.VISIBLE ? TAPE_MODES[tapes[0]] : "as");
        };
        c.addView(ui.button("Share / Save", true, () -> go.accept("share")), ui.m(Ui.full(), 0, 16, 0, 0));
        LinearLayout r = ui.row();
        r.addView(ui.button("Present", false, () -> { pop[0].close(); Present.open(s); }), ui.grow(-2));
        r.addView(ui.button("Save to device", false, () -> go.accept("save")), ui.m(ui.grow(-2), 10, 0, 0, 0));
        r.addView(ui.button("Print", false, () -> { if (format[0].equals("orbit")) format[0] = "pdf"; go.accept("print"); }), ui.m(ui.grow(-2), 10, 0, 0, 0));
        c.addView(r, ui.m(Ui.full(), 0, 10, 0, 0));
        if (range[0] == 3) { fillTiles(s, tiles, marks, chosen, () -> { write.run(); refresh[0].run(); }); write.run(); }
        refresh[0].run();
        pop[0] = ui.sheet("Export", ui.scroll(c), 540, 0);
    }

    /** the pages a choice means (0-based) */
    static List<Integer> picked(EditorScreen s, int range, TreeSet<Integer> chosen) {
        List<Integer> l = new ArrayList<>();
        if (range == 1) l.add(s.pages.currentPage());
        else if (range == 3) l.addAll(chosen);
        else for (int i = 0; i < s.cfg.pages.size(); i++) if (range == 0 || s.cfg.pages.get(i).flagged) l.add(i);
        return l;
    }

    /** the tiles: tap to pick */
    private static void fillTiles(EditorScreen s, Ui.Flow tiles, List<View> marks, TreeSet<Integer> chosen, Runnable changed) {
        if (tiles.getChildCount() > 0) return;
        Ui ui = s.ui;
        for (int i = 0; i < s.cfg.pages.size(); i++) {
            int k = i;
            EdConfig.Page p = s.cfg.pages.get(i);
            int w = ui.px(72), h = (int) (w * Math.min(1.6, p.h / Math.max(1, p.w)));
            LinearLayout t = ui.col();
            t.setGravity(Gravity.CENTER_HORIZONTAL);
            FrameLayout f = new FrameLayout(s.getContext());
            ImageView pic = new ImageView(s.getContext());
            pic.setScaleType(ImageView.ScaleType.FIT_XY);
            pic.setBackground(ui.round(s.pages.paperColor(), 4, true));
            f.addView(pic, new FrameLayout.LayoutParams(-1, -1));
            View mark = new View(s.getContext());
            android.graphics.drawable.GradientDrawable g = ui.round(ui.wash(0.22), 4, false);
            g.setStroke(ui.px(2.6), ui.accent);
            mark.setBackground(g);
            f.addView(mark, new FrameLayout.LayoutParams(-1, -1));
            marks.add(mark);
            t.addView(f, new LinearLayout.LayoutParams(w, h));
            TextView n = ui.text(String.valueOf(k + 1), 12, ui.soft);
            n.setGravity(Gravity.CENTER);
            t.addView(n);
            t.setContentDescription("Page " + (k + 1) + " tile");
            t.setOnClickListener(v -> { if (!chosen.remove(k)) chosen.add(k); changed.run(); });
            tiles.addView(t);
            // one picture a turn, so a long notebook opens at once
            if (i < 120) pic.postDelayed(() -> { try { pic.setImageBitmap(s.pages.thumb(p, w)); } catch (OutOfMemoryError ignored) {} }, 30L * i);
        }
    }

    /** "1, 3-5, 9" for the picked pages */
    static String rangeText(TreeSet<Integer> l) {
        List<String> parts = new ArrayList<>();
        int from = -1, last = -1;
        for (int i : l) {
            if (from >= 0 && i == last + 1) { last = i; continue; }
            if (from >= 0) parts.add(from == last ? "" + (from + 1) : (from + 1) + "-" + (last + 1));
            from = last = i;
        }
        if (from >= 0) parts.add(from == last ? "" + (from + 1) : (from + 1) + "-" + (last + 1));
        return String.join(", ", parts);
    }
    /** "1-3, 5, 8-" as 0-based pages, or null when it doesn't read */
    static List<Integer> parseRange(String text, int count) {
        List<Integer> out = new ArrayList<>();
        boolean any = false;
        for (String raw : text.split("[,;]")) {
            String part = raw.trim();
            if (part.isEmpty()) continue;
            any = true;
            try {
                String[] q = part.split("[-–—]", -1);
                int a, b;
                if (q.length == 1) a = b = Integer.parseInt(part);
                else if (q.length == 2 && !(q[0].trim().isEmpty() && q[1].trim().isEmpty())) {
                    a = q[0].trim().isEmpty() ? 1 : Integer.parseInt(q[0].trim());
                    b = q[1].trim().isEmpty() ? count : Integer.parseInt(q[1].trim());
                } else return null;
                if (a < 1 || b < 1 || a > count || b > count) return null;
                for (int i = Math.min(a, b); i <= Math.max(a, b); i++) if (!out.contains(i - 1)) out.add(i - 1);
            } catch (NumberFormatException e) { return null; }
        }
        return any ? out : null;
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

    /** self-test: takes the next made files instead of sharing them */
    static java.util.function.Consumer<JSONObject> proofTake;
    static void exported(EditorScreen s, JSONObject d) {
        if (proofTake != null) { java.util.function.Consumer<JSONObject> t = proofTake; proofTake = null; t.accept(d); return; }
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
                    File f = new File(dir, o.optString("name", "Samut.pdf").replaceAll("[\\\\/:*?\"<>|]", "-"));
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
                v.put(MediaStore.MediaColumns.RELATIVE_PATH, pic ? "Pictures/Samut" : "Download/Samut");
                u = s.getContext().getContentResolver().insert(pic ? MediaStore.Images.Media.EXTERNAL_CONTENT_URI : MediaStore.Downloads.EXTERNAL_CONTENT_URI, v);
            } else { share(s, l, mime); return; }
            try (OutputStream o = s.getContext().getContentResolver().openOutputStream(u); java.io.InputStream in = new java.io.FileInputStream(l.get(i))) { byte[] b = new byte[65536]; int k; while ((k = in.read(b)) > 0) o.write(b, 0, k); }
            n++;
        } catch (Exception ignored) {}
        s.ui.toast(n == 0 ? "Couldn't save it" : pic ? "Saved to Photos (Samut album)" : "Saved to Downloads › Samut");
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
