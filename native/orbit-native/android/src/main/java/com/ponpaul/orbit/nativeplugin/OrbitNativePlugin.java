package com.ponpaul.orbit.nativeplugin;

import android.content.ContentResolver;
import android.content.Intent;
import android.database.Cursor;
import android.net.Uri;
import android.os.Build;
import android.provider.OpenableColumns;
import android.webkit.MimeTypeMap;

import com.getcapacitor.JSObject;
import com.getcapacitor.Plugin;
import com.getcapacitor.PluginCall;
import com.getcapacitor.PluginMethod;
import com.getcapacitor.PermissionState;
import com.getcapacitor.annotation.CapacitorPlugin;
import com.getcapacitor.annotation.Permission;
import com.getcapacitor.annotation.PermissionCallback;

import java.io.File;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.io.OutputStream;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.Executors;

/**
 * Orbit's own Android features.
 *  - "Open with Orbit" (VIEW) and "Share → Orbit" (SEND) for PDFs and pictures: the file is copied
 *    into the app's cache and handed to the web app as an "openFile" event.
 *  - shared links / text: an "openText" event (the web app turns it into a note).
 *  - "Keep syncing in the background": OrbitSyncService runs while Orbit is off screen.
 * The photo strip and Pencil double-tap are iPad-only; on Android the image tool uses the system
 * photo picker, so the app needs no photo permission (Google Play policy prefers that).
 */
@CapacitorPlugin(
    name = "OrbitNative",
    permissions = { @Permission(alias = "notifications", strings = { "android.permission.POST_NOTIFICATIONS" }) }
)
public class OrbitNativePlugin extends Plugin {

    /** the web app turns this on while signed in and the setting is on */
    private volatile boolean keepSyncing = false;

    @Override
    public void load() {
        Intent launch = getActivity().getIntent();
        if (launch != null) handle(launch);
    }

    @Override
    protected void handleOnNewIntent(Intent intent) {
        super.handleOnNewIntent(intent);
        handle(intent);
    }

    /** { on: boolean } — keep syncing while Orbit is in the background */
    @PluginMethod
    public void backgroundSync(PluginCall call) {
        keepSyncing = Boolean.TRUE.equals(call.getBoolean("on", false));
        if (!keepSyncing) stopService();
        // Android 13+: the "Orbit is syncing" notification needs permission (asked once)
        if (keepSyncing && Build.VERSION.SDK_INT >= 33 && getPermissionState("notifications") == PermissionState.PROMPT) {
            requestPermissionForAlias("notifications", call, "notificationsAnswered");
            return;
        }
        call.resolve();
    }

    @PermissionCallback
    private void notificationsAnswered(PluginCall call) {
        call.resolve(); // works either way; without permission the notification is just hidden
    }

    @Override
    protected void handleOnPause() {
        super.handleOnPause();
        if (!keepSyncing) return;
        try {
            // started while Orbit is still on screen (Android doesn't allow it once it's gone)
            Intent i = new Intent(getContext(), OrbitSyncService.class);
            androidx.core.content.ContextCompat.startForegroundService(getContext(), i);
        } catch (Exception ignored) {
            // not allowed right now: Orbit still finishes the upload it started when leaving
        }
    }

    @Override
    protected void handleOnResume() {
        super.handleOnResume();
        stopService();
    }

    private void stopService() {
        try {
            getContext().stopService(new Intent(getContext(), OrbitSyncService.class));
        } catch (Exception ignored) {
            // wasn't running
        }
    }

    /** iPad-only features: answer so the shared web code never errors */
    @PluginMethod
    public void pencilAction(PluginCall call) {
        JSObject r = new JSObject();
        r.put("action", "ignore");
        call.resolve(r);
    }

    @PluginMethod
    public void beginBackground(PluginCall call) {
        JSObject r = new JSObject();
        r.put("id", -1);
        call.resolve(r);
    }

    @PluginMethod
    public void endBackground(PluginCall call) {
        call.resolve();
    }

    @PluginMethod
    public void photoAccess(PluginCall call) {
        JSObject r = new JSObject();
        r.put("status", "denied");
        call.resolve(r);
    }

    private void handle(Intent intent) {
        String action = intent.getAction();
        if (action == null) return;
        List<Uri> uris = new ArrayList<>();
        if (Intent.ACTION_VIEW.equals(action)) {
            Uri u = intent.getData();
            // orbit's own sign-in links (com.ponpaul.orbit://auth) are handled by @capacitor/app
            if (u != null && "content".equals(u.getScheme())) uris.add(u);
        } else if (Intent.ACTION_SEND.equals(action)) {
            Uri u = stream(intent);
            if (u != null) uris.add(u);
            else sendText(intent);
        } else if (Intent.ACTION_SEND_MULTIPLE.equals(action)) {
            ArrayList<Uri> list = streams(intent);
            if (list != null) uris.addAll(list);
        }
        if (uris.isEmpty()) return;
        // the same intent must not be handled twice (e.g. after the activity is recreated)
        intent.setAction(null);
        final String type = intent.getType();
        Executors.newSingleThreadExecutor().execute(() -> {
            for (Uri u : uris) copyAndSend(u, type);
        });
    }

    private void sendText(Intent intent) {
        String text = intent.getStringExtra(Intent.EXTRA_TEXT);
        if (text == null || text.trim().isEmpty()) return;
        String title = intent.getStringExtra(Intent.EXTRA_SUBJECT);
        intent.setAction(null);
        JSObject d = new JSObject();
        d.put("title", title == null ? "" : title);
        d.put("text", text);
        notifyListeners("openText", d, true);
    }

    @SuppressWarnings("deprecation")
    private static Uri stream(Intent i) {
        if (Build.VERSION.SDK_INT >= 33) return i.getParcelableExtra(Intent.EXTRA_STREAM, Uri.class);
        return i.getParcelableExtra(Intent.EXTRA_STREAM);
    }

    @SuppressWarnings("deprecation")
    private static ArrayList<Uri> streams(Intent i) {
        if (Build.VERSION.SDK_INT >= 33) return i.getParcelableArrayListExtra(Intent.EXTRA_STREAM, Uri.class);
        return i.getParcelableArrayListExtra(Intent.EXTRA_STREAM);
    }

    private void copyAndSend(Uri uri, String intentType) {
        ContentResolver cr = getContext().getContentResolver();
        String type = cr.getType(uri);
        if (type == null) type = intentType;
        String name = displayName(cr, uri);
        if (name == null || name.isEmpty()) name = "File";
        if (!name.contains(".") && type != null) {
            String ext = MimeTypeMap.getSingleton().getExtensionFromMimeType(type);
            if (ext != null) name = name + "." + ext;
        }
        try {
            File dir = new File(getContext().getCacheDir(), "opened");
            if (!dir.exists() && !dir.mkdirs()) throw new Exception("no cache folder");
            File out = new File(dir, System.currentTimeMillis() + "-" + name.replaceAll("[/\\\\]", "_"));
            try (InputStream in = cr.openInputStream(uri); OutputStream os = new FileOutputStream(out)) {
                if (in == null) throw new Exception("can't read the file");
                byte[] buf = new byte[64 * 1024];
                int n;
                while ((n = in.read(buf)) > 0) os.write(buf, 0, n);
            }
            JSObject d = new JSObject();
            d.put("path", Uri.fromFile(out).toString());
            d.put("name", name);
            d.put("type", type == null ? "" : type);
            notifyListeners("openFile", d, true);
        } catch (Exception e) {
            JSObject d = new JSObject();
            d.put("error", e.getMessage() == null ? "Couldn’t open that file." : e.getMessage());
            notifyListeners("openFile", d, true);
        }
    }

    private static String displayName(ContentResolver cr, Uri uri) {
        try (Cursor c = cr.query(uri, new String[] { OpenableColumns.DISPLAY_NAME }, null, null, null)) {
            if (c != null && c.moveToFirst()) {
                int i = c.getColumnIndex(OpenableColumns.DISPLAY_NAME);
                if (i >= 0) return c.getString(i);
            }
        } catch (Exception ignored) {
            // some apps don't answer the query; fall back to the last part of the address
        }
        String last = uri.getLastPathSegment();
        return last == null ? null : last.substring(last.lastIndexOf('/') + 1);
    }
}
