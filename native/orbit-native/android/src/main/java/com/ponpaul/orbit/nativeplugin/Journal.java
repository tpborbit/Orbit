package com.ponpaul.orbit.nativeplugin;

import android.content.Context;
import java.io.File;
import java.io.FileOutputStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.Arrays;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/** the editor's saves on disk until the web app has stored them (the iPad's EditorJournal.swift): each is a small
 *  file {seq, at, save}; what was never confirmed is stored at the next start */
final class Journal {
    private Journal() {}
    private static final ExecutorService Q = Executors.newSingleThreadExecutor();
    private static int next = -1;
    private static File dir(Context c) { File d = new File(c.getFilesDir(), "orbit-journal"); d.mkdirs(); return d; }
    private static File[] files(Context c) {
        File[] l = dir(c).listFiles((d, n) -> n.matches("\\d+\\.json"));
        if (l == null) return new File[0];
        Arrays.sort(l, (a, b) -> Integer.compare(num(a), num(b)));
        return l;
    }
    private static int num(File f) { return Integer.parseInt(f.getName().replace(".json", "")); }

    static synchronized int keep(Context c, String save) {
        if (next < 0) { File[] l = files(c); next = l.length == 0 ? 0 : num(l[l.length - 1]); }
        int n = ++next;
        long at = System.currentTimeMillis();
        Q.execute(() -> {
            File t = new File(dir(c), n + ".tmp");
            try (FileOutputStream o = new FileOutputStream(t)) {
                o.write(("{\"seq\":" + n + ",\"at\":" + at + ",\"save\":" + save + "}").getBytes(StandardCharsets.UTF_8));
                o.getFD().sync();
            } catch (Exception e) { return; }
            t.renameTo(new File(dir(c), n + ".json"));
        });
        return n;
    }
    static void stored(Context c, int n) { Q.execute(() -> new File(dir(c), n + ".json").delete()); }
    static String waiting(Context c) {
        StringBuilder b = new StringBuilder("[");
        try {
            for (File f : Q.submit(() -> files(c)).get()) {
                String s = new String(Files.readAllBytes(f.toPath()), StandardCharsets.UTF_8);
                try { new org.json.JSONObject(s); } catch (Exception e) { f.delete(); continue; }
                b.append(b.length() > 1 ? "," : "").append(s);
            }
        } catch (Exception ignored) {}
        return b.append("]").toString();
    }
}
