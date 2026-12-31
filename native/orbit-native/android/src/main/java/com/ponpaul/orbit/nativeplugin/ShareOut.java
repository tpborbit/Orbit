package com.ponpaul.orbit.nativeplugin;

import android.content.ClipData;
import android.content.Context;
import android.content.Intent;
import android.net.Uri;
import android.util.Base64;
import android.webkit.MimeTypeMap;

import androidx.core.content.FileProvider;

import java.io.File;
import java.io.FileOutputStream;
import java.util.Locale;

/** A file the web app made (export, backup, a folder's zip), arriving in pieces, then handed to the share sheet. */
final class ShareOut {
    private ShareOut() {}

    static File add(Context c, String name, String data, boolean first) throws Exception {
        File dir = new File(c.getCacheDir(), "share");
        if (!dir.isDirectory() && !dir.mkdirs()) throw new java.io.IOException("No room to save the file");
        File f = new File(dir, safeName(name));
        try (FileOutputStream out = new FileOutputStream(f, !first)) {
            out.write(Base64.decode(data, Base64.DEFAULT));
        }
        return f;
    }

    /** a plain file name: nothing that climbs out of the folder */
    static String safeName(String name) {
        String n = name == null ? "" : name.replaceAll("[\\\\/:*?\"<>|\\x00-\\x1f]", "-").trim();
        while (n.startsWith(".")) n = n.substring(1);
        if (n.length() > 120) n = n.substring(n.length() - 120);
        return n.isEmpty() ? "Samut file" : n;
    }

    static String mime(String name) {
        int dot = name.lastIndexOf('.');
        String m = dot < 0 ? null : MimeTypeMap.getSingleton().getMimeTypeFromExtension(name.substring(dot + 1).toLowerCase(Locale.ROOT));
        return m == null ? "application/octet-stream" : m;
    }

    static Intent chooser(Context c, File f) {
        Uri u = FileProvider.getUriForFile(c, c.getPackageName() + ".fileprovider", f);
        Intent send = new Intent(Intent.ACTION_SEND).setType(mime(f.getName())).putExtra(Intent.EXTRA_STREAM, u)
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
        send.setClipData(ClipData.newRawUri(f.getName(), u));
        return Intent.createChooser(send, f.getName());
    }
}
