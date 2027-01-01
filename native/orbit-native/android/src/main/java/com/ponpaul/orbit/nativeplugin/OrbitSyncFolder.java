package com.ponpaul.orbit.nativeplugin;

import android.content.ContentResolver;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.UriPermission;
import android.database.Cursor;
import android.net.Uri;
import android.os.Bundle;
import android.provider.DocumentsContract;
import android.provider.DocumentsContract.Document;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.List;

/**
 * The sync folder: the library kept in a folder you choose (Android's Storage Access Framework), laid out as the iPad
 * lays it out (OrbitNativePlugin+Backup.swift, OrbitSyncFolder), so an iPad with the same folder reads it. What goes
 * into which file, and how two devices are merged, is src/features/sync/folderSync.ts.
 *
 * Nothing in the folder is ever deleted here. A file is only said to be absent when the folder was listed to the end:
 * while a provider is still loading, or can't be read, the answer is "wait", so nothing is written over it.
 */
final class OrbitSyncFolder {
    static final String SLOT = "other";
    static final String SUB = "Orbit Sync";

    private OrbitSyncFolder() {}

    static SharedPreferences prefs(Context c) { return c.getSharedPreferences("samut-sync-folder", Context.MODE_PRIVATE); }

    /** switched on by the person */
    static boolean wanted(Context c) { return prefs(c).getBoolean("on", false) && prefs(c).getString("tree", null) != null; }

    /** and the permission to use the folder is still held */
    static boolean on(Context c) {
        if (!wanted(c)) return false;
        String t = prefs(c).getString("tree", "");
        for (UriPermission p : c.getContentResolver().getPersistedUriPermissions())
            if (p.getUri().toString().equals(t) && p.isReadPermission() && p.isWritePermission()) return true;
        return false;
    }

    static String name(Context c) { return prefs(c).getString("name", ""); }

    static void picked(Context c, Uri tree) {
        ContentResolver r = c.getContentResolver();
        r.takePersistableUriPermission(tree, Intent.FLAG_GRANT_READ_URI_PERMISSION | Intent.FLAG_GRANT_WRITE_URI_PERMISSION);
        String name = null;
        try (Cursor q = query(r, OrbitFolderBackup.root(tree), Document.COLUMN_DISPLAY_NAME)) {
            if (q != null && q.moveToFirst()) name = q.getString(0);
        } catch (RuntimeException ignored) {
            // the folder's name is only for the eye
        }
        prefs(c).edit().putString("tree", tree.toString()).putString("name", name == null ? "A folder" : name).putBoolean("on", true).apply();
    }

    static void set(Context c, boolean on) { prefs(c).edit().putBoolean("on", on).apply(); }

    /** null: that isn't a path inside the folder */
    static String safePath(String p) {
        if (p == null) return null;
        StringBuilder out = new StringBuilder();
        for (String part : p.split("/")) {
            if (part.isEmpty()) continue;
            if (part.equals("..") || part.equals(".")) return null;
            if (out.length() > 0) out.append('/');
            out.append(part);
        }
        return out.length() == 0 ? null : out.toString();
    }

    /** the provider hasn't said everything yet */
    static final class Loading extends IOException { Loading() { super("Still loading"); } }

    static final class Entry {
        Uri uri;
        String name;
        boolean dir;
        long modified;
    }

    private static Cursor query(ContentResolver r, Uri u, String... columns) {
        return android.os.Build.VERSION.SDK_INT >= 26 ? r.query(u, columns, (Bundle) null, null) : r.query(u, columns, null, null, null);
    }

    private static List<Entry> children(ContentResolver r, Uri tree, Uri dir) throws IOException {
        Uri list = DocumentsContract.buildChildDocumentsUriUsingTree(tree, DocumentsContract.getDocumentId(dir));
        List<Entry> out = new ArrayList<>();
        try (Cursor q = query(r, list, Document.COLUMN_DOCUMENT_ID, Document.COLUMN_DISPLAY_NAME, Document.COLUMN_MIME_TYPE, Document.COLUMN_LAST_MODIFIED)) {
            if (q == null) throw new IOException("The folder can't be read");
            Bundle x = q.getExtras();
            if (x != null && x.getBoolean(DocumentsContract.EXTRA_LOADING)) throw new Loading();
            if (x != null && x.getString(DocumentsContract.EXTRA_ERROR) != null) throw new IOException("The folder can't be read");
            while (q.moveToNext()) {
                Entry e = new Entry();
                e.uri = DocumentsContract.buildDocumentUriUsingTree(tree, q.getString(0));
                e.name = q.getString(1);
                e.dir = Document.MIME_TYPE_DIR.equals(q.getString(2));
                e.modified = q.isNull(3) ? 0 : q.getLong(3);
                out.add(e);
            }
        } catch (RuntimeException e) {
            throw new IOException("The folder can't be read");
        }
        return out;
    }

    private static Entry find(ContentResolver r, Uri tree, Uri dir, String name) throws IOException {
        for (Entry e : children(r, tree, dir)) if (name.equals(e.name)) return e;
        return null;
    }

    /** a new document of exactly that name (a provider that names it otherwise is refused) */
    private static Uri create(ContentResolver r, Uri dir, String mime, String name) throws IOException {
        Uri u;
        try {
            u = DocumentsContract.createDocument(r, dir, mime, name);
        } catch (Exception e) {
            throw new IOException("Can't make " + name);
        }
        if (u == null) throw new IOException("Can't make " + name);
        String got = null;
        try (Cursor q = query(r, u, Document.COLUMN_DISPLAY_NAME)) {
            if (q != null && q.moveToFirst()) got = q.getString(0);
        } catch (RuntimeException ignored) {
            // not known: taken as it is
        }
        if (got != null && !got.equals(name)) {
            // (only the empty one just made is taken back)
            try { DocumentsContract.deleteDocument(r, u); } catch (Exception ignored) {}
            throw new IOException("The folder renamed " + name);
        }
        return u;
    }

    private static Uri folder(ContentResolver r, Uri tree, Uri dir, String name) throws IOException {
        Entry e = find(r, tree, dir, name);
        return e != null ? e.uri : create(r, dir, Document.MIME_TYPE_DIR, name);
    }

    /** where the library is: "Orbit Sync" inside the chosen folder, or the chosen folder when it is that itself.
     *  null: not made yet */
    private static Uri inside(Context c, boolean make) throws IOException {
        ContentResolver r = c.getContentResolver();
        Uri tree = Uri.parse(prefs(c).getString("tree", ""));
        Uri root = OrbitFolderBackup.root(tree);
        Entry nested = find(r, tree, root, SUB);
        if (SUB.equals(name(c))) {
            boolean used = nested != null && find(r, tree, nested.uri, "library.json") != null;
            return used && find(r, tree, root, "library.json") == null ? nested.uri : root;
        }
        if (nested != null) return nested.uri;
        return make ? create(r, root, Document.MIME_TYPE_DIR, SUB) : null;
    }

    private static Uri tree(Context c) { return Uri.parse(prefs(c).getString("tree", "")); }

    /** the directory of a path (made when asked), null when it isn't there */
    private static Uri parent(Context c, String path, boolean make) throws IOException {
        Uri dir = inside(c, make);
        String[] parts = path.split("/");
        for (int i = 0; dir != null && i < parts.length - 1; i++) {
            if (make) dir = folder(c.getContentResolver(), tree(c), dir, parts[i]);
            else { Entry e = find(c.getContentResolver(), tree(c), dir, parts[i]); dir = e == null ? null : e.uri; }
        }
        return dir;
    }

    private static String leaf(String path) { return path.substring(path.lastIndexOf('/') + 1); }

    private static Entry at(Context c, String path) throws IOException {
        Uri dir = parent(c, path, false);
        return dir == null ? null : find(c.getContentResolver(), tree(c), dir, leaf(path));
    }

    private static byte[] bytes(ContentResolver r, Uri u) throws IOException {
        try (InputStream in = r.openInputStream(u)) {
            if (in == null) throw new IOException("Can't read");
            ByteArrayOutputStream o = new ByteArrayOutputStream();
            byte[] b = new byte[65536];
            for (int n; (n = in.read(b)) > 0; ) o.write(b, 0, n);
            return o.toByteArray();
        } catch (RuntimeException e) {
            throw new IOException("Can't read");
        }
    }

    /** what a read found: text, or not there (exists false), or not to be trusted yet (pending) */
    static final class Read {
        boolean exists, pending;
        String text, error;
        long modified;
    }

    static synchronized Read read(Context c, String path) {
        Read out = new Read();
        if (!on(c)) { out.error = "The folder can't be reached"; return out; }
        try {
            Entry e = at(c, path);
            if (e == null) return out;
            out.exists = true;
            try {
                out.text = new String(bytes(c.getContentResolver(), e.uri), StandardCharsets.UTF_8);
                out.modified = e.modified;
            } catch (IOException x) {
                out.pending = true;
            }
        } catch (Loading e) {
            out.exists = out.pending = true;
        } catch (IOException e) {
            out.error = "The folder can't be reached";
        }
        return out;
    }

    static synchronized boolean write(Context c, String path, byte[] data) {
        if (!on(c)) return false;
        try {
            ContentResolver r = c.getContentResolver();
            Uri dir = parent(c, path, true);
            Entry e = find(r, tree(c), dir, leaf(path));
            Uri u = e != null ? e.uri : create(r, dir, path.endsWith(".json") ? "application/json" : "application/octet-stream", leaf(path));
            try (OutputStream o = r.openOutputStream(u, "wt")) {
                if (o == null) return false;
                o.write(data);
            }
            // (a folder that took only part of it: said as not written, so it's written again)
            return java.util.Arrays.equals(bytes(r, u), data);
        } catch (Exception e) {
            android.util.Log.w("SamutSync", "Not written: " + e.getClass().getSimpleName());
            return false;
        }
    }

    /** the names in a directory of the library; null: it can't be listed */
    static synchronized List<String> list(Context c, String sub) {
        if (!on(c)) return null;
        try {
            Uri dir = inside(c, false);
            for (String part : sub == null ? new String[0] : sub.split("/")) {
                if (dir == null) break;
                Entry e = find(c.getContentResolver(), tree(c), dir, part);
                dir = e == null ? null : e.uri;
            }
            List<String> out = new ArrayList<>();
            if (dir != null) for (Entry e : children(c.getContentResolver(), tree(c), dir)) if (!e.name.startsWith(".") && !e.name.endsWith(".part")) out.add(e.name);
            return out;
        } catch (IOException e) {
            return null;
        }
    }

    /** when a file last changed (0: not there or not known) */
    static synchronized long modified(Context c, String path) {
        try {
            Entry e = on(c) ? at(c, path) : null;
            return e == null ? 0 : e.modified;
        } catch (IOException e) {
            return 0;
        }
    }

    private static long copy(InputStream in, OutputStream out) throws IOException {
        byte[] b = new byte[65536];
        long all = 0;
        for (int n; (n = in.read(b)) > 0; all += n) out.write(b, 0, n);
        return all;
    }

    /** a PDF or picture from this device into the folder: under another name until it is whole */
    static synchronized boolean toFolder(Context c, String path, File local) {
        if (!on(c) || !local.isFile()) return false;
        try {
            ContentResolver r = c.getContentResolver();
            Uri dir = parent(c, path, true);
            // (there already: written once)
            if (find(r, tree(c), dir, leaf(path)) != null) return true;
            Entry part = find(r, tree(c), dir, leaf(path) + ".part");
            Uri u = part != null ? part.uri : create(r, dir, "application/octet-stream", leaf(path) + ".part");
            long n;
            try (InputStream in = new FileInputStream(local); OutputStream o = r.openOutputStream(u, "wt")) {
                if (o == null) return false;
                n = copy(in, o);
            }
            if (n != local.length()) return false;
            return DocumentsContract.renameDocument(r, u, leaf(path)) != null;
        } catch (Exception e) {
            android.util.Log.w("SamutSync", "File not copied out: " + e.getClass().getSimpleName());
            return false;
        }
    }

    /** one of the folder's PDFs or pictures into this device's own copy */
    static synchronized boolean fromFolder(Context c, String path, File local) {
        if (!on(c)) return false;
        File part = new File(local.getPath() + ".in");
        try {
            Entry e = at(c, path);
            if (e == null) return false;
            try (InputStream in = c.getContentResolver().openInputStream(e.uri); OutputStream o = new FileOutputStream(part)) {
                if (in == null) return false;
                copy(in, o);
            }
            return part.renameTo(local);
        } catch (Exception e) {
            android.util.Log.w("SamutSync", "File not copied in: " + e.getClass().getSimpleName());
            return false;
        } finally {
            if (part.exists()) part.delete();
        }
    }
}
