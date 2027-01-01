package com.ponpaul.orbit.nativeplugin;

import android.database.Cursor;
import android.database.MatrixCursor;
import android.os.CancellationSignal;
import android.os.ParcelFileDescriptor;
import android.provider.DocumentsContract.Document;
import android.provider.DocumentsProvider;

import java.io.File;
import java.io.FileNotFoundException;
import java.io.IOException;

/** Debug builds only: the app's cache/proofdocs as a documents folder, for the self-test's backup check. */
public class ProofDocs extends DocumentsProvider {
    private static final String[] COLUMNS = {Document.COLUMN_DOCUMENT_ID, Document.COLUMN_DISPLAY_NAME, Document.COLUMN_MIME_TYPE, Document.COLUMN_FLAGS, Document.COLUMN_SIZE};

    private File file(String id) { return new File(new File(getContext().getCacheDir(), "proofdocs"), id); }

    private void row(MatrixCursor c, String id) {
        File f = file(id);
        c.addRow(new Object[] {id, f.getName(), f.isDirectory() ? Document.MIME_TYPE_DIR : "application/pdf",
            Document.FLAG_SUPPORTS_WRITE | Document.FLAG_SUPPORTS_DELETE | Document.FLAG_DIR_SUPPORTS_CREATE, f.length()});
    }

    @Override public boolean onCreate() { return true; }
    @Override public Cursor queryRoots(String[] projection) { return new MatrixCursor(new String[] {"root_id"}); }
    @Override public Cursor queryDocument(String id, String[] projection) throws FileNotFoundException {
        if (!file(id).exists()) throw new FileNotFoundException(id);
        MatrixCursor c = new MatrixCursor(COLUMNS);
        row(c, id);
        return c;
    }
    @Override public Cursor queryChildDocuments(String parent, String[] projection, String sort) {
        MatrixCursor c = new MatrixCursor(COLUMNS);
        String[] l = file(parent).list();
        if (l != null) for (String n : l) row(c, parent + "/" + n);
        return c;
    }
    @Override public boolean isChildDocument(String parent, String id) { return id.equals(parent) || id.startsWith(parent + "/"); }
    @Override public String createDocument(String parent, String mime, String name) throws FileNotFoundException {
        String id = parent + "/" + name.replace('/', '-').replace("..", "-");
        File f = file(id);
        try {
            if (Document.MIME_TYPE_DIR.equals(mime) ? !f.mkdirs() && !f.isDirectory() : !f.createNewFile() && !f.isFile()) throw new FileNotFoundException(id);
        } catch (IOException e) {
            throw new FileNotFoundException(id);
        }
        return id;
    }
    @Override public void deleteDocument(String id) { file(id).delete(); }
    @Override public ParcelFileDescriptor openDocument(String id, String mode, CancellationSignal signal) throws FileNotFoundException {
        return ParcelFileDescriptor.open(file(id), ParcelFileDescriptor.parseMode(mode));
    }
}
