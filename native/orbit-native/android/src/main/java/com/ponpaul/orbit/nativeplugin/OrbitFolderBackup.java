package com.ponpaul.orbit.nativeplugin;

import android.content.ContentResolver;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.database.Cursor;
import android.net.Uri;
import android.provider.DocumentsContract;
import android.provider.DocumentsContract.Document;

import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Date;
import java.util.List;
import java.util.Locale;

/** Automatic backups into a folder you choose (the iPad's OrbitNativePlugin+Backup.swift): each notebook as its Orbit
 *  file, older copies in Versions/<notebook>/ (the last `keep` stay). The folder can be anywhere the phone's file
 *  picker reaches, Google Drive too where its app allows it. */
final class OrbitFolderBackup {
    private OrbitFolderBackup() {}

    static SharedPreferences prefs(Context c) {
        return c.getSharedPreferences("samut-backup", Context.MODE_PRIVATE);
    }

    static boolean on(Context c) {
        return prefs(c).getBoolean("on", false) && prefs(c).getString("tree", null) != null;
    }

    static int keep(Context c) {
        return Math.max(1, prefs(c).getInt("keep", 10));
    }

    static void picked(Context c, Uri tree) {
        ContentResolver r = c.getContentResolver();
        r.takePersistableUriPermission(tree, Intent.FLAG_GRANT_READ_URI_PERMISSION | Intent.FLAG_GRANT_WRITE_URI_PERMISSION);
        String name = null;
        try (Cursor q = r.query(root(tree), new String[] {Document.COLUMN_DISPLAY_NAME}, null, null, null)) {
            if (q != null && q.moveToFirst()) name = q.getString(0);
        } catch (RuntimeException ignored) {
            // the folder's name is only for the eye
        }
        prefs(c).edit().putString("tree", tree.toString()).putString("name", name == null ? "A folder" : name).putBoolean("on", true).apply();
    }

    static String safe(String s) {
        String t = (s == null ? "" : s).replaceAll("[\\\\/:*?\"<>|]+", "-").trim();
        return t.isEmpty() ? "Untitled" : t.substring(0, Math.min(120, t.length()));
    }

    static Uri root(Uri tree) {
        return DocumentsContract.buildDocumentUriUsingTree(tree, DocumentsContract.getTreeDocumentId(tree));
    }

    /** the names and ids inside a folder */
    private static List<String[]> children(ContentResolver r, Uri tree, Uri dir) throws IOException {
        Uri list = DocumentsContract.buildChildDocumentsUriUsingTree(tree, DocumentsContract.getDocumentId(dir));
        List<String[]> out = new ArrayList<>();
        try (Cursor q = r.query(list, new String[] {Document.COLUMN_DOCUMENT_ID, Document.COLUMN_DISPLAY_NAME}, null, null, null)) {
            if (q == null) throw new IOException("The folder can't be read");
            while (q.moveToNext()) out.add(new String[] {q.getString(0), q.getString(1)});
        }
        return out;
    }

    private static Uri find(ContentResolver r, Uri tree, Uri dir, String name) throws IOException {
        for (String[] e : children(r, tree, dir)) if (name.equals(e[1])) return DocumentsContract.buildDocumentUriUsingTree(tree, e[0]);
        return null;
    }

    private static Uri folder(ContentResolver r, Uri tree, Uri dir, String name) throws IOException {
        Uri u = find(r, tree, dir, name);
        if (u == null) u = DocumentsContract.createDocument(r, dir, Document.MIME_TYPE_DIR, name);
        if (u == null) throw new IOException("No folder " + name);
        return u;
    }

    private static void put(ContentResolver r, Uri file, byte[] data) throws IOException {
        try (OutputStream o = r.openOutputStream(file, "wt")) {
            if (o == null) throw new IOException("Can't write");
            o.write(data);
        }
    }

    /** one notebook into the folder; false: it didn't take it (the copy that was there stays) */
    static synchronized boolean write(Context c, String name, byte[] data) {
        if (!on(c)) return false;
        ContentResolver r = c.getContentResolver();
        Uri tree = Uri.parse(prefs(c).getString("tree", ""));
        String base = safe(name), file = base + ".pdf";
        try {
            Uri dir = root(tree);
            Uri old = find(r, tree, dir, file);
            if (old != null) {
                // a copy of what is there goes into Versions before anything is written over it
                Uri versions = folder(r, tree, folder(r, tree, dir, "Versions"), base);
                String stamp = new SimpleDateFormat("yyyy-MM-dd HHmmss", Locale.US).format(new Date());
                Uri kept = DocumentsContract.createDocument(r, versions, "application/pdf", base + " " + stamp + ".pdf");
                if (kept == null) throw new IOException("No room");
                try (InputStream in = r.openInputStream(old); OutputStream o = r.openOutputStream(kept, "wt")) {
                    if (in == null || o == null) throw new IOException("Can't copy");
                    byte[] buf = new byte[65536];
                    for (int n; (n = in.read(buf)) > 0; ) o.write(buf, 0, n);
                }
                List<String[]> all = children(r, tree, versions);
                Collections.sort(all, (a, b) -> b[1].compareTo(a[1]));
                for (int i = keep(c); i < all.size(); i++) DocumentsContract.deleteDocument(r, DocumentsContract.buildDocumentUriUsingTree(tree, all.get(i)[0]));
            } else {
                old = DocumentsContract.createDocument(r, dir, "application/pdf", file);
                if (old == null) throw new IOException("No room");
            }
            put(r, old, data);
            prefs(c).edit().putLong("last", System.currentTimeMillis()).apply();
            return true;
        } catch (Exception e) {
            android.util.Log.w("SamutBackup", "Not written: " + e.getClass().getSimpleName());
            return false;
        }
    }
}
