package com.ponpaul.orbit.nativeplugin;

import static org.junit.Assert.assertArrayEquals;
import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import android.content.Context;
import android.content.pm.ProviderInfo;
import android.database.Cursor;
import android.database.MatrixCursor;
import android.net.Uri;
import android.os.Bundle;
import android.os.CancellationSignal;
import android.os.ParcelFileDescriptor;
import android.provider.DocumentsContract;
import android.provider.DocumentsContract.Document;
import android.provider.DocumentsProvider;
import java.io.File;
import java.io.FileNotFoundException;
import java.io.FileOutputStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.Arrays;
import org.junit.Before;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.Robolectric;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.RuntimeEnvironment;
import org.robolectric.annotation.Config;

/** the sync folder against a pretend documents provider over a real directory */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 34)
public class SyncFolderTest {
    static File base;
    static boolean loading;
    static int deleted;

    public static final class Folder extends DocumentsProvider {
        private static File file(String id) { return id.equals("top") ? base : new File(base, id.substring(4)); }
        private static String id(File f) { return f.equals(base) ? "top" : "top/" + f.getPath().substring(base.getPath().length() + 1); }
        private static void row(MatrixCursor c, File f) {
            c.newRow().add(Document.COLUMN_DOCUMENT_ID, id(f)).add(Document.COLUMN_DISPLAY_NAME, f.getName())
                .add(Document.COLUMN_MIME_TYPE, f.isDirectory() ? Document.MIME_TYPE_DIR : "application/octet-stream").add(Document.COLUMN_LAST_MODIFIED, f.lastModified());
        }
        private static final String[] COLS = {Document.COLUMN_DOCUMENT_ID, Document.COLUMN_DISPLAY_NAME, Document.COLUMN_MIME_TYPE, Document.COLUMN_LAST_MODIFIED};
        @Override public boolean onCreate() { return true; }
        @Override public Cursor queryRoots(String[] p) { return new MatrixCursor(new String[] {"root_id"}); }
        @Override public Cursor queryDocument(String id, String[] p) { MatrixCursor c = new MatrixCursor(p == null ? COLS : p); row(c, file(id)); return c; }
        @Override public Cursor queryChildDocuments(String id, String[] p, String sort) {
            MatrixCursor c = new MatrixCursor(p == null ? COLS : p) {
                @Override public Bundle getExtras() { Bundle b = new Bundle(); b.putBoolean(DocumentsContract.EXTRA_LOADING, loading); return b; }
            };
            File[] all = file(id).listFiles();
            if (all != null && !loading) for (File f : all) row(c, f);
            return c;
        }
        @Override public ParcelFileDescriptor openDocument(String id, String mode, CancellationSignal s) throws FileNotFoundException {
            return ParcelFileDescriptor.open(file(id), ParcelFileDescriptor.parseMode(mode));
        }
        @Override public String createDocument(String parent, String mime, String name) throws FileNotFoundException {
            File f = new File(file(parent), name);
            try { if (Document.MIME_TYPE_DIR.equals(mime)) f.mkdir(); else f.createNewFile(); } catch (Exception e) { throw new FileNotFoundException(); }
            return id(f);
        }
        @Override public String renameDocument(String id, String name) {
            File f = file(id), to = new File(f.getParentFile(), name);
            f.renameTo(to);
            return id(to);
        }
        @Override public void deleteDocument(String id) { deleted++; file(id).delete(); }
        @Override public boolean isChildDocument(String parent, String id) { return id.startsWith(parent); }
    }

    private Context c;

    @Before public void folder() throws Exception {
        base = Files.createTempDirectory("sync").toFile();
        loading = false;
        deleted = 0;
        c = RuntimeEnvironment.getApplication();
        ProviderInfo i = new ProviderInfo();
        i.authority = "samut.test.folder";
        i.exported = true;
        i.grantUriPermissions = true;
        i.readPermission = i.writePermission = android.Manifest.permission.MANAGE_DOCUMENTS;
        Robolectric.buildContentProvider(Folder.class).create(i);
        OrbitSyncFolder.picked(c, DocumentsContract.buildTreeDocumentUri("samut.test.folder", "top"));
    }
    private static byte[] utf(String s) { return s.getBytes(StandardCharsets.UTF_8); }

    @Test public void theIpadsLayout() throws Exception {
        assertTrue(OrbitSyncFolder.on(c));
        OrbitSyncFolder.Read r = OrbitSyncFolder.read(c, "library.json");
        assertFalse(r.exists);
        assertNull(r.error);
        assertEquals(0, OrbitSyncFolder.list(c, "notebooks").size());
        assertTrue(OrbitSyncFolder.write(c, "library.json", utf("{\"v\":1,\"long\":\"ยาลดความดัน\"}")));
        assertTrue(OrbitSyncFolder.write(c, "library.json", utf("{\"v\":1}")));
        assertTrue(OrbitSyncFolder.write(c, "notebooks/d1.json", utf("{}")));
        assertEquals("{\"v\":1}", new String(Files.readAllBytes(new File(base, "Orbit Sync/library.json").toPath()), "UTF-8"));
        assertEquals("{\"v\":1}", OrbitSyncFolder.read(c, "library.json").text);
        assertEquals(Arrays.asList("d1.json"), OrbitSyncFolder.list(c, "notebooks"));
        assertTrue(OrbitSyncFolder.modified(c, "library.json") > 0);

        File mine = new File(c.getFilesDir(), "a.pdf"), back = new File(c.getFilesDir(), "b.pdf");
        try (FileOutputStream o = new FileOutputStream(mine)) { o.write(new byte[200000]); }
        assertTrue(OrbitSyncFolder.toFolder(c, "files/f1", mine));
        assertEquals(200000, new File(base, "Orbit Sync/files/f1").length());
        assertEquals(Arrays.asList("f1"), OrbitSyncFolder.list(c, "files"));
        assertTrue(OrbitSyncFolder.fromFolder(c, "files/f1", back));
        assertArrayEquals(Files.readAllBytes(mine.toPath()), Files.readAllBytes(back.toPath()));
        assertEquals("nothing in the folder is deleted", 0, deleted);
    }

    @Test public void notThereIsOnlySaidWhenTheFolderWasReadToTheEnd() {
        assertTrue(OrbitSyncFolder.write(c, "library.json", utf("{}")));
        loading = true;
        OrbitSyncFolder.Read r = OrbitSyncFolder.read(c, "library.json");
        assertTrue(r.pending);
        assertNull(OrbitSyncFolder.list(c, null));
        assertFalse(OrbitSyncFolder.write(c, "library.json", utf("{\"x\":1}")));
        loading = false;
        assertEquals("{}", OrbitSyncFolder.read(c, "library.json").text);
    }

    @Test public void offMeansNothingIsTouched() {
        OrbitSyncFolder.set(c, false);
        assertFalse(OrbitSyncFolder.on(c));
        assertFalse(OrbitSyncFolder.write(c, "library.json", utf("{}")));
        assertEquals("The folder can't be reached", OrbitSyncFolder.read(c, "library.json").error);
        assertEquals(0, base.list().length);
    }

    @Test public void noWayOut() {
        assertNull(OrbitSyncFolder.safePath("../x"));
        assertNull(OrbitSyncFolder.safePath("a/../../x"));
        assertEquals("a/b", OrbitSyncFolder.safePath("/a//b"));
    }
}
