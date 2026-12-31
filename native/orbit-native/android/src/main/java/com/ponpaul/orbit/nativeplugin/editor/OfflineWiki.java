package com.ponpaul.orbit.nativeplugin.editor;

import android.content.Context;
import android.database.Cursor;
import android.database.sqlite.SQLiteDatabase;
import java.io.ByteArrayInputStream;
import java.io.DataInputStream;
import java.io.File;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.text.Normalizer;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import org.tukaani.xz.XZInputStream;

/** Look Up without internet: the Wikipedia packs (tools/offline-packs/build.py, the same files as the iPad's).
 *  Medicine comes inside the app; the big ones are downloaded from Look Up. */
final class OfflineWiki {
    private OfflineWiki() {}

    static final class Pack {
        final String id, lang, name, about;
        final int mb;
        final boolean inside;
        Pack(String id, String lang, String name, String about, int mb, boolean inside) { this.id = id; this.lang = lang; this.name = name; this.about = about; this.mb = mb; this.inside = inside; }
    }
    static final Pack[] ALL = {
        new Pack("en-medicine", "en", "Medicine & pharmacy", "72,000 articles: drugs, diseases, anatomy. English", 28, true),
        new Pack("en-all", "en", "All topics", "1.2 million of the most read English articles", 440, false),
        new Pack("th-all", "th", "วิกิพีเดียภาษาไทย", "The Thai Wikipedia, 187,000 articles", 92, false),
    };

    static final class Found { final String title, text; Found(String t, String x) { title = t; text = x; } }
    static final class Result { Found found; final List<String> near = new ArrayList<>(); }

    static boolean isThai(String s) { for (int i = 0; i < s.length(); i++) if (s.charAt(i) >= 0x0E00 && s.charAt(i) <= 0x0E7F) return true; return false; }

    /** a title or word as the pack keeps it (the same as key() in build.py) */
    static String key(String s) {
        String flat = Normalizer.normalize(s, isThai(s) ? Normalizer.Form.NFC : Normalizer.Form.NFKD);
        return flat.replaceAll("[\\u0300-\\u036f]", "").toLowerCase(Locale.ROOT)
            .replaceAll("[-_'\"\\u2019\\u201C\\u201D\\u2010-\\u2015]", " ").replaceAll("[\\s\\u00A0]+", " ").trim();
    }

    /** what to try for a selected word: as it is, without what's around it, and the singular */
    static List<String> tries(String term) {
        String k = key(term.replaceAll("^[\\s.,;:!?()\\[\\]{}“”\"'…]+|[\\s.,;:!?()\\[\\]{}“”\"'…]+$", ""));
        List<String> out = new ArrayList<>();
        if (k.isEmpty() || k.length() > 120) return out;
        out.add(k);
        if (k.endsWith("ies") && k.length() > 5) out.add(k.substring(0, k.length() - 3) + "y");
        if (k.endsWith("es") && k.length() > 4) out.add(k.substring(0, k.length() - 2));
        if (k.endsWith("s") && k.length() > 3) out.add(k.substring(0, k.length() - 1));
        return out;
    }

    static File dir(Context c) { return new File(c.getFilesDir(), "SamutWiki"); }
    static File file(Context c, String id) { return new File(dir(c), id + ".samutpack"); }
    static boolean has(Context c, Pack p) { return p.inside || file(c, p.id).exists(); }

    /** the pack as a file SQLite can open (the one inside the app is copied out the first time) */
    private static File ready(Context c, Pack p) {
        File f = file(c, p.id);
        if (f.exists() || !p.inside) return f.exists() ? f : null;
        File part = new File(dir(c), p.id + ".part");
        dir(c).mkdirs();
        try (InputStream in = c.getAssets().open(p.id + ".samutpack"); OutputStream out = new FileOutputStream(part)) {
            byte[] b = new byte[1 << 16];
            for (int n; (n = in.read(b)) > 0;) out.write(b, 0, n);
        } catch (Exception e) { part.delete(); return null; }
        return part.renameTo(f) ? f : null;
    }

    /** (off the main thread) the article for a word, from the packs in its language; else titles that begin with it */
    static synchronized Result find(Context c, String term) {
        Result r = new Result();
        String lang = isThai(term) ? "th" : "en";
        List<String> words = tries(term);
        if (words.isEmpty()) return r;
        for (Pack p : ALL) {
            if (!p.lang.equals(lang) || !has(c, p)) continue;
            File f = ready(c, p);
            if (f == null) continue;
            try (SQLiteDatabase db = SQLiteDatabase.openDatabase(f.getPath(), null, SQLiteDatabase.OPEN_READONLY | SQLiteDatabase.NO_LOCALIZED_COLLATORS)) {
                for (String w : words) if ((r.found = article(db, w)) != null) return r;
                String w = words.get(0);
                if (w.length() >= 3) try (Cursor q = db.rawQuery("select distinct a.title from titles t join articles a on a.id = t.id where t.key >= ? and t.key < ? limit 6", new String[] {w, w + "\uFFFF"})) {
                    while (q.moveToNext()) if (!r.near.contains(q.getString(0)) && r.near.size() < 6) r.near.add(q.getString(0));
                }
            } catch (Exception ignored) {}
        }
        return r;
    }

    private static Found article(SQLiteDatabase db, String k) throws Exception {
        try (Cursor q = db.rawQuery("select a.title, a.at, a.len, b.data from titles t join articles a on a.id = t.id join blocks b on b.id = a.block where t.key = ?", new String[] {k})) {
            if (!q.moveToFirst()) return null;
            int at = q.getInt(1), len = q.getInt(2);
            if (at < 0 || len <= 0) return null;
            byte[] out = new byte[len];
            try (DataInputStream in = new DataInputStream(new XZInputStream(new ByteArrayInputStream(q.getBlob(3))))) {
                for (int left = at; left > 0;) { long n = in.skip(left); if (n <= 0) return null; left -= n; }
                in.readFully(out);
            }
            return new Found(q.getString(0), new String(out, StandardCharsets.UTF_8));
        }
    }

    // MARK: the big packs: downloaded while Samut is open

    private static final String FROM = "https://github.com/tpborbit/Orbit/releases/download/offline-packs-1/";
    /** id to how far, 0 to 100; -1: it didn't work */
    static final Map<String, Integer> going = new ConcurrentHashMap<>();

    static void download(Context c, Pack p) {
        if (going.getOrDefault(p.id, -1) >= 0) return;
        Context app = c.getApplicationContext();
        // (twice: it is there twice for a moment)
        if (app.getFilesDir().getUsableSpace() < p.mb * 2_100_000L) { going.put(p.id, -1); return; }
        going.put(p.id, 0);
        new Thread(() -> {
            File part = new File(dir(app), p.id + ".part");
            dir(app).mkdirs();
            try {
                HttpURLConnection u = (HttpURLConnection) new URL(FROM + p.id + ".samutpack").openConnection();
                u.setConnectTimeout(15000);
                u.setReadTimeout(30000);
                if (u.getResponseCode() != 200) throw new java.io.IOException();
                long total = u.getContentLengthLong(), done = 0;
                try (InputStream in = u.getInputStream(); OutputStream out = new FileOutputStream(part)) {
                    byte[] b = new byte[1 << 16];
                    for (int n; (n = in.read(b)) > 0;) {
                        if (!going.containsKey(p.id)) throw new java.io.IOException("stopped");
                        out.write(b, 0, n);
                        done += n;
                        if (total > 0) going.replace(p.id, (int) (done * 100 / total));
                    }
                }
                if (!whole(part) || !part.renameTo(file(app, p.id))) throw new java.io.IOException();
                going.remove(p.id);
            } catch (Exception e) {
                part.delete();
                if (going.containsKey(p.id)) going.put(p.id, -1);
            }
        }).start();
    }

    private static boolean whole(File f) {
        try (SQLiteDatabase db = SQLiteDatabase.openDatabase(f.getPath(), null, SQLiteDatabase.OPEN_READONLY | SQLiteDatabase.NO_LOCALIZED_COLLATORS);
             Cursor q = db.rawQuery("select (select v from meta where k = 'count') = (select count(*) from articles) and (select count(*) from blocks) > 0", null)) {
            return q.moveToFirst() && q.getInt(0) == 1;
        } catch (Exception e) { return false; }
    }
}
