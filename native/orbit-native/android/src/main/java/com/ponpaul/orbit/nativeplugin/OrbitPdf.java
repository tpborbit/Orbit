package com.ponpaul.orbit.nativeplugin;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.Color;
import android.graphics.Matrix;
import android.graphics.pdf.PdfRenderer;
import android.os.ParcelFileDescriptor;

import java.io.File;
import java.io.FileOutputStream;
import java.io.OutputStream;
import java.util.Arrays;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/**
 * Fast PDF pages for the Android app (Android's own PdfRenderer instead of the JavaScript pdf.js).
 * Each PDF is copied once into the app's storage; each drawn page is kept as a JPEG in the cache,
 * so reopening a notebook shows its pages straight away. The web app falls back to pdf.js on failure.
 */
public final class OrbitPdf {
    /** PdfRenderer is not thread-safe: one page at a time */
    public static final ExecutorService QUEUE = Executors.newSingleThreadExecutor();
    private static final long CACHE_LIMIT = 600L * 1024 * 1024;
    private static final double MAX_PIXELS = 16_000_000;
    private static int renders = 0;

    /** the three most recently used open PDFs */
    private static final Map<String, PdfRenderer> OPEN = new LinkedHashMap<String, PdfRenderer>(4, 0.75f, true) {
        @Override
        protected boolean removeEldestEntry(Map.Entry<String, PdfRenderer> e) {
            if (size() <= 3) return false;
            try {
                e.getValue().close();
            } catch (Exception ignored) {
                // already closed
            }
            return true;
        }
    };

    static String safe(String id) {
        return id.replaceAll("[^A-Za-z0-9_-]", "_");
    }

    static File pdfFile(Context c, String id) {
        File dir = new File(c.getFilesDir(), "orbit-pdfs");
        dir.mkdirs();
        return new File(dir, safe(id) + ".pdf");
    }

    static File partFile(Context c, String id) {
        File dir = new File(c.getFilesDir(), "orbit-pdfs");
        dir.mkdirs();
        return new File(dir, safe(id) + ".part");
    }

    static void forget(String id) {
        PdfRenderer r = OPEN.remove(id);
        if (r != null) {
            try {
                r.close();
            } catch (Exception ignored) {
                // already closed
            }
        }
    }

    private static PdfRenderer open(Context c, String id) throws Exception {
        PdfRenderer r = OPEN.get(id);
        if (r != null) return r;
        File f = pdfFile(c, id);
        if (!f.exists()) throw new Exception("PDF not copied yet");
        r = new PdfRenderer(ParcelFileDescriptor.open(f, ParcelFileDescriptor.MODE_READ_ONLY));
        OPEN.put(id, r);
        return r;
    }

    /** draws page `index` at `scale` pixels per PDF point; returns {file, width, height} */
    public static Object[] render(Context c, String id, int index, double scale) throws Exception {
        File folder = new File(new File(c.getCacheDir(), "orbit-pdf-pages"), safe(id));
        folder.mkdirs();
        File out = new File(folder, index + "@" + Math.round(scale * 1000) + ".jpg");
        if (out.exists()) {
            out.setLastModified(System.currentTimeMillis());
            android.graphics.BitmapFactory.Options o = new android.graphics.BitmapFactory.Options();
            o.inJustDecodeBounds = true;
            android.graphics.BitmapFactory.decodeFile(out.getPath(), o);
            if (o.outWidth > 0) return new Object[] { out, o.outWidth, o.outHeight };
        }
        PdfRenderer r = open(c, id);
        if (index < 0 || index >= r.getPageCount()) throw new Exception("No such page");
        try (PdfRenderer.Page page = r.openPage(index)) {
            // page size in points, as displayed (PdfRenderer applies the page's rotation)
            double w = page.getWidth() * scale;
            double h = page.getHeight() * scale;
            if (w * h > MAX_PIXELS) {
                double k = Math.sqrt(MAX_PIXELS / (w * h));
                w *= k;
                h *= k;
            }
            int bw = Math.max(1, (int) Math.floor(w));
            int bh = Math.max(1, (int) Math.floor(h));
            Bitmap bmp = Bitmap.createBitmap(bw, bh, Bitmap.Config.ARGB_8888);
            bmp.eraseColor(Color.WHITE);
            Matrix m = new Matrix();
            m.setScale(bw / (float) page.getWidth(), bh / (float) page.getHeight());
            page.render(bmp, null, m, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY);
            File tmp = new File(folder, out.getName() + ".tmp");
            try (OutputStream os = new FileOutputStream(tmp)) {
                bmp.compress(Bitmap.CompressFormat.JPEG, 95, os);
            } finally {
                bmp.recycle();
            }
            if (!tmp.renameTo(out)) throw new Exception("Couldn’t save the page");
            if (++renders % 40 == 0) prune(c);
            return new Object[] { out, bw, bh };
        }
    }

    /** delete the oldest page images when the cache is over its limit */
    private static void prune(Context c) {
        File root = new File(c.getCacheDir(), "orbit-pdf-pages");
        File[] dirs = root.listFiles();
        if (dirs == null) return;
        java.util.List<File> all = new java.util.ArrayList<>();
        long total = 0;
        for (File d : dirs) {
            File[] fs = d.listFiles();
            if (fs == null) continue;
            for (File f : fs) {
                all.add(f);
                total += f.length();
            }
        }
        if (total <= CACHE_LIMIT) return;
        File[] sorted = all.toArray(new File[0]);
        Arrays.sort(sorted, (a, b) -> Long.compare(a.lastModified(), b.lastModified()));
        for (File f : sorted) {
            total -= f.length();
            f.delete();
            if (total < CACHE_LIMIT * 8 / 10) break;
        }
    }
}
