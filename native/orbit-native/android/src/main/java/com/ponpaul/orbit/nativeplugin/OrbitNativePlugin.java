package com.ponpaul.orbit.nativeplugin;

import android.content.ContentResolver;
import android.content.ContentUris;
import android.content.ContentValues;
import android.provider.CalendarContract;
import android.content.Context;
import android.content.Intent;
import android.database.Cursor;
import android.net.Uri;
import android.os.Build;
import android.provider.OpenableColumns;
import android.webkit.MimeTypeMap;

import com.getcapacitor.JSArray;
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

import androidx.activity.OnBackPressedCallback;
import com.ponpaul.orbit.nativeplugin.editor.EditorScreen;
import com.ponpaul.orbit.nativeplugin.editor.OrbitShell;
import org.json.JSONObject;

/**
 * Orbit's own Android features.
 *  - "Open with Orbit" (VIEW) and "Share → Orbit" (SEND) for PDFs and pictures: the file is copied
 *    into the app's cache and handed to the web app as an "openFile" event.
 *  - shared links / text: an "openText" event (the web app turns it into a note).
 *  - "Keep syncing in the background": OrbitSyncService runs while Orbit is off screen.
 *  - device calendars (Google, Samsung, work Exchange… accounts on the device): read and edit.
 * The photo strip and Pencil double-tap are iPad-only; on Android the image tool uses the system
 * photo picker, so the app needs no photo permission (Google Play policy prefers that).
 */
@CapacitorPlugin(
    name = "OrbitNative",
    permissions = {
        @Permission(alias = "notifications", strings = { "android.permission.POST_NOTIFICATIONS" }),
        @Permission(alias = "calendar", strings = { "android.permission.READ_CALENDAR", "android.permission.WRITE_CALENDAR" })
    }
)
public class OrbitNativePlugin extends Plugin {

    /** the web app turns this on while signed in and the setting is on */
    private volatile boolean keepSyncing = false;

    @Override
    public void load() {
        OrbitCrash.install(getContext());
        OrbitCrash.send(getContext());
        OrbitWidgetAct.listener = () -> notifyListeners("widgetPressed", new JSObject());
        Intent launch = getActivity().getIntent();
        if (launch != null) handle(launch);
        takeDrops();
    }

    @Override
    protected void handleOnNewIntent(Intent intent) {
        super.handleOnNewIntent(intent);
        handle(intent);
    }

    /** files dragged in from another app (split screen) come in like "Open with" */
    private void takeDrops() {
        if (Build.VERSION.SDK_INT < 24 || getBridge() == null || getBridge().getWebView() == null) return;
        String own = getContext().getPackageName();
        getBridge().getWebView().setOnDragListener((v, e) -> {
            android.content.ClipDescription d = e.getClipDescription();
            if (e.getAction() == android.view.DragEvent.ACTION_DRAG_STARTED) {
                // the page's own drags (text, its own pictures) stay the page's
                return d != null && (d.hasMimeType("application/*") || d.hasMimeType("image/*"));
            }
            if (e.getAction() != android.view.DragEvent.ACTION_DROP) return true;
            android.content.ClipData clip = e.getClipData();
            List<Uri> uris = new ArrayList<>();
            for (int i = 0; clip != null && i < clip.getItemCount(); i++) {
                Uri u = clip.getItemAt(i).getUri();
                if (u != null && "content".equals(u.getScheme()) && u.getAuthority() != null && !u.getAuthority().startsWith(own)) uris.add(u);
            }
            if (uris.isEmpty()) return false;
            android.view.DragAndDropPermissions may = getActivity().requestDragAndDropPermissions(e);
            Executors.newSingleThreadExecutor().execute(() -> {
                for (Uri u : uris) copyAndSend(u, getContext().getContentResolver().getType(u));
                if (may != null) may.release();
            });
            return true;
        });
    }

    /** { on: boolean } — keep syncing while Orbit is in the background */
    @PluginMethod
    public void backgroundSync(PluginCall call) {
        keepSyncing = Boolean.TRUE.equals(call.getBoolean("on", false));
        if (!keepSyncing) stopService();
        // Android 13+: the "Samut is syncing" notification needs permission (asked once)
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
        if (editor != null) editor.outOfSight();
        if (editor != null) editor.saveNow();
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
    protected void handleOnStop() {
        super.handleOnStop();
        // locked notebooks ask again next time
        NotebookLock.unlocked.clear();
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

    /* ------------------------------ focus sessions ------------------------------ */

    /** { on } — the screen stays on (a focus session) */
    @PluginMethod
    public void keepAwake(PluginCall call) {
        boolean on = Boolean.TRUE.equals(call.getBoolean("on", false));
        getActivity().runOnUiThread(() -> {
            android.view.Window w = getActivity().getWindow();
            if (on) w.addFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
            else w.clearFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
            // (what the window now says, for the self-test)
            call.resolve(new JSObject().put("on", (w.getAttributes().flags & android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON) != 0));
        });
    }

    /** → { granted } — asks once to show notifications (Android 13+) */
    @PluginMethod
    public void notifyPermission(PluginCall call) {
        if (Build.VERSION.SDK_INT >= 33 && getPermissionState("notifications") != PermissionState.GRANTED) {
            requestPermissionForAlias("notifications", call, "notifyAnswered");
            return;
        }
        notifyAnswered(call);
    }

    @PermissionCallback
    private void notifyAnswered(PluginCall call) {
        JSObject r = new JSObject();
        r.put("granted", androidx.core.app.NotificationManagerCompat.from(getContext()).areNotificationsEnabled());
        call.resolve(r);
    }

    /** { at, title, body, sound } — a notification when the session ends; at 0 takes it back */
    @PluginMethod
    public void focusAlarm(PluginCall call) {
        Double at = call.getDouble("at", 0.0);
        OrbitFocusAlarm.set(getContext(), at == null ? 0 : at.longValue(), call.getString("title", "Samut"), call.getString("body", ""),
            Boolean.TRUE.equals(call.getBoolean("sound", true)));
        call.resolve();
    }

    /** { items: [{ at, title, body }] } — the study reminders of the coming days */
    @PluginMethod
    public void studyReminder(PluginCall call) {
        com.getcapacitor.JSArray items = call.getArray("items", new com.getcapacitor.JSArray());
        int n = Math.min(7, items.length());
        long[] at = new long[n];
        String[] title = new String[n], body = new String[n];
        for (int i = 0; i < n; i++) {
            org.json.JSONObject o = items.optJSONObject(i);
            if (o == null) continue;
            at[i] = o.optLong("at");
            title[i] = o.optString("title");
            body[i] = o.optString("body");
        }
        OrbitFocusAlarm.study(getContext(), at, title, body);
        call.resolve();
    }

    /* ------------------------------ device calendars ------------------------------ */

    @PluginMethod
    public void calendarAccess(PluginCall call) {
        if (getPermissionState("calendar") == PermissionState.GRANTED) {
            resolveStatus(call, "granted");
        } else if (Boolean.TRUE.equals(call.getBoolean("ask", false))) {
            requestPermissionForAlias("calendar", call, "calendarAnswered");
        } else {
            resolveStatus(call, getPermissionState("calendar") == PermissionState.DENIED ? "denied" : "prompt");
        }
    }

    @PermissionCallback
    private void calendarAnswered(PluginCall call) {
        resolveStatus(call, getPermissionState("calendar") == PermissionState.GRANTED ? "granted" : "denied");
    }

    private static void resolveStatus(PluginCall call, String s) {
        JSObject r = new JSObject();
        r.put("status", s);
        call.resolve(r);
    }

    private static String hex(int color) {
        return String.format("#%06X", 0xFFFFFF & color);
    }

    @PluginMethod
    public void calendars(PluginCall call) {
        if (getPermissionState("calendar") != PermissionState.GRANTED) {
            call.reject("Calendar access is off");
            return;
        }
        Executors.newSingleThreadExecutor().execute(() -> {
            String[] cols = {
                CalendarContract.Calendars._ID,
                CalendarContract.Calendars.CALENDAR_DISPLAY_NAME,
                CalendarContract.Calendars.CALENDAR_COLOR,
                CalendarContract.Calendars.ACCOUNT_NAME,
                CalendarContract.Calendars.CALENDAR_ACCESS_LEVEL
            };
            JSArray list = new JSArray();
            try (Cursor c = getContext().getContentResolver().query(CalendarContract.Calendars.CONTENT_URI, cols, null, null, null)) {
                while (c != null && c.moveToNext()) {
                    JSObject o = new JSObject();
                    o.put("id", String.valueOf(c.getLong(0)));
                    o.put("title", c.getString(1));
                    o.put("color", hex(c.getInt(2)));
                    o.put("account", c.getString(3));
                    o.put("writable", c.getInt(4) >= CalendarContract.Calendars.CAL_ACCESS_CONTRIBUTOR);
                    list.put(o);
                }
            } catch (Exception e) {
                call.reject(e.getMessage());
                return;
            }
            JSObject r = new JSObject();
            r.put("calendars", list);
            call.resolve(r);
        });
    }

    @PluginMethod
    public void calendarEvents(PluginCall call) {
        if (getPermissionState("calendar") != PermissionState.GRANTED) {
            call.reject("Calendar access is off");
            return;
        }
        long from = call.getLong("from", 0L);
        long to = call.getLong("to", 0L);
        JSArray ids = call.getArray("calendarIds");
        Executors.newSingleThreadExecutor().execute(() -> {
            Uri.Builder b = CalendarContract.Instances.CONTENT_URI.buildUpon();
            ContentUris.appendId(b, from);
            ContentUris.appendId(b, to);
            String[] cols = {
                CalendarContract.Instances.EVENT_ID,
                CalendarContract.Instances.BEGIN,
                CalendarContract.Instances.END,
                CalendarContract.Instances.TITLE,
                CalendarContract.Instances.ALL_DAY,
                CalendarContract.Instances.DESCRIPTION,
                CalendarContract.Instances.CALENDAR_ID,
                CalendarContract.Instances.RRULE,
                CalendarContract.Instances.RDATE,
                CalendarContract.Instances.ORIGINAL_ID,
                CalendarContract.Instances.CALENDAR_ACCESS_LEVEL
            };
            String sel = null;
            try {
                if (ids != null) {
                    StringBuilder in = new StringBuilder();
                    for (int i = 0; i < ids.length(); i++) {
                        if (i > 0) in.append(',');
                        in.append(Long.parseLong(ids.getString(i)));
                    }
                    if (in.length() == 0) {
                        JSObject r = new JSObject();
                        r.put("events", new JSArray());
                        call.resolve(r);
                        return;
                    }
                    sel = CalendarContract.Instances.CALENDAR_ID + " IN (" + in + ")";
                }
            } catch (Exception e) {
                call.reject("Bad calendar list");
                return;
            }
            java.text.SimpleDateFormat day = new java.text.SimpleDateFormat("yyyy-MM-dd", java.util.Locale.US);
            day.setTimeZone(java.util.TimeZone.getTimeZone("UTC"));
            JSArray list = new JSArray();
            try (Cursor c = getContext().getContentResolver().query(b.build(), cols, sel, null, CalendarContract.Instances.BEGIN)) {
                while (c != null && c.moveToNext()) {
                    JSObject o = new JSObject();
                    long begin = c.getLong(1), end = c.getLong(2);
                    boolean allDay = c.getInt(4) == 1;
                    o.put("id", String.valueOf(c.getLong(0)));
                    o.put("start", begin);
                    o.put("end", end);
                    o.put("title", c.getString(3) == null ? "" : c.getString(3));
                    o.put("allDay", allDay);
                    o.put("notes", c.getString(5) == null ? "" : c.getString(5));
                    o.put("calendarId", String.valueOf(c.getLong(6)));
                    // repeating events (and changed single repeats) are shown, but edited in the calendar app
                    o.put("recurring", c.getString(7) != null || c.getString(8) != null || !c.isNull(9));
                    o.put("writable", c.getInt(10) >= CalendarContract.Calendars.CAL_ACCESS_CONTRIBUTOR);
                    if (allDay) {
                        // all-day events are stored at UTC midnight
                        o.put("startDay", day.format(new java.util.Date(begin)));
                        o.put("endDay", day.format(new java.util.Date(end)));
                    }
                    list.put(o);
                }
            } catch (Exception e) {
                call.reject(e.getMessage());
                return;
            }
            JSObject r = new JSObject();
            r.put("events", list);
            call.resolve(r);
        });
    }

    @PluginMethod
    public void saveCalendarEvent(PluginCall call) {
        if (getPermissionState("calendar") != PermissionState.GRANTED) {
            call.reject("Calendar access is off");
            return;
        }
        Executors.newSingleThreadExecutor().execute(() -> {
            try {
                boolean allDay = Boolean.TRUE.equals(call.getBoolean("allDay", false));
                ContentValues v = new ContentValues();
                v.put(CalendarContract.Events.TITLE, call.getString("title", ""));
                v.put(CalendarContract.Events.DESCRIPTION, call.getString("notes", ""));
                v.put(CalendarContract.Events.ALL_DAY, allDay ? 1 : 0);
                if (allDay) {
                    java.text.SimpleDateFormat day = new java.text.SimpleDateFormat("yyyy-MM-dd", java.util.Locale.US);
                    day.setTimeZone(java.util.TimeZone.getTimeZone("UTC"));
                    v.put(CalendarContract.Events.DTSTART, day.parse(call.getString("startDay")).getTime());
                    v.put(CalendarContract.Events.DTEND, day.parse(call.getString("endDay")).getTime());
                    v.put(CalendarContract.Events.EVENT_TIMEZONE, "UTC");
                } else {
                    v.put(CalendarContract.Events.DTSTART, call.getLong("start", 0L));
                    v.put(CalendarContract.Events.DTEND, call.getLong("end", 0L));
                    v.put(CalendarContract.Events.EVENT_TIMEZONE, java.util.TimeZone.getDefault().getID());
                }
                ContentResolver cr = getContext().getContentResolver();
                String id = call.getString("id");
                if (id == null || id.isEmpty()) {
                    v.put(CalendarContract.Events.CALENDAR_ID, Long.parseLong(call.getString("calendarId")));
                    Uri u = cr.insert(CalendarContract.Events.CONTENT_URI, v);
                    if (u == null) throw new Exception("The calendar didn’t accept the event.");
                    id = u.getLastPathSegment();
                } else {
                    cr.update(ContentUris.withAppendedId(CalendarContract.Events.CONTENT_URI, Long.parseLong(id)), v, null, null);
                }
                JSObject r = new JSObject();
                r.put("id", id);
                call.resolve(r);
            } catch (Exception e) {
                call.reject(e.getMessage() == null ? "Couldn’t save the event." : e.getMessage());
            }
        });
    }

    @PluginMethod
    public void deleteCalendarEvent(PluginCall call) {
        if (getPermissionState("calendar") != PermissionState.GRANTED) {
            call.reject("Calendar access is off");
            return;
        }
        Executors.newSingleThreadExecutor().execute(() -> {
            try {
                getContext().getContentResolver().delete(ContentUris.withAppendedId(CalendarContract.Events.CONTENT_URI, Long.parseLong(call.getString("id"))), null, null);
                call.resolve();
            } catch (Exception e) {
                call.reject(e.getMessage() == null ? "Couldn’t delete the event." : e.getMessage());
            }
        });
    }

    /* ------------------------------ fast PDF pages ------------------------------ */

    @PluginMethod
    public void pdfStatus(PluginCall call) {
        java.io.File f = OrbitPdf.pdfFile(getContext(), call.getString("fileId", ""));
        JSObject r = new JSObject();
        r.put("size", f.exists() ? f.length() : 0);
        call.resolve(r);
    }

    @PluginMethod
    public void pdfWrite(PluginCall call) {
        String id = call.getString("fileId", "");
        String b64 = call.getString("data");
        boolean first = Boolean.TRUE.equals(call.getBoolean("first", false));
        boolean last = Boolean.TRUE.equals(call.getBoolean("last", false));
        if (id.isEmpty() || b64 == null) {
            call.reject("Bad PDF data");
            return;
        }
        OrbitPdf.QUEUE.execute(() -> {
            try {
                byte[] bytes = android.util.Base64.decode(b64, android.util.Base64.DEFAULT);
                java.io.File part = OrbitPdf.partFile(getContext(), id);
                try (OutputStream os = new FileOutputStream(part, !first)) {
                    os.write(bytes);
                }
                if (last) {
                    OrbitPdf.forget(id);
                    java.io.File fin = OrbitPdf.pdfFile(getContext(), id);
                    fin.delete();
                    if (!part.renameTo(fin)) throw new Exception("Couldn’t store the PDF");
                }
                call.resolve();
            } catch (Exception e) {
                call.reject(e.getMessage() == null ? "Couldn’t store the PDF" : e.getMessage());
            }
        });
    }

    @PluginMethod
    public void pdfRender(PluginCall call) {
        String id = call.getString("fileId", "");
        int index = call.getInt("index", 0);
        double scale = call.getDouble("scale", 1.0);
        OrbitPdf.QUEUE.execute(() -> {
            try {
                Object[] r = OrbitPdf.render(getContext(), id, index, scale);
                JSObject o = new JSObject();
                o.put("path", Uri.fromFile((java.io.File) r[0]).toString());
                o.put("width", r[1]);
                o.put("height", r[2]);
                call.resolve(o);
            } catch (Exception e) {
                call.reject(e.getMessage() == null ? "Couldn’t draw the page" : e.getMessage());
            }
        });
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
        // a reminder was tapped: show what it was about
        String path = intent.getStringExtra(Reminders.EXTRA_PATH);
        if (path != null && !path.isEmpty()) {
            intent.removeExtra(Reminders.EXTRA_PATH);
            JSObject d = new JSObject();
            d.put("path", path);
            notifyListeners("openPath", d, true);
        }
        // a widget was tapped
        String place = intent.getStringExtra("samutWidget");
        if (place != null) {
            intent.removeExtra("samutWidget");
            JSObject d = new JSObject();
            d.put("place", place);
            d.put("id", intent.getStringExtra("samutWidgetId"));
            notifyListeners("widgetOpen", d, true);
            return;
        }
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

    // MARK: the native notebook editor (same messages as the iPad's: openEditor / editorSnapshots in,
    // editorSave / editorCommand / editorClosed out)

    // MARK: locked notebooks

    @PluginMethod
    public void notebookUnlock(PluginCall call) {
        String id = call.getString("id", ""), title = call.getString("title", "Notebook");
        if (NotebookLock.unlocked.contains(id)) { unlockAnswer(call, true); return; }
        if (!NotebookLock.possible(getContext())) {
            JSObject r = new JSObject(); r.put("ok", false); r.put("reason", "Set a screen lock in the phone’s settings first"); call.resolve(r); return;
        }
        if (android.os.Build.VERSION.SDK_INT >= 30) {
            getActivity().runOnUiThread(() -> NotebookLock.ask(getActivity(), title, ok -> unlockAnswer(call, ok)));
        } else {
            android.content.Intent i = NotebookLock.page(getContext(), title);
            if (i == null) unlockAnswer(call, false); else startActivityForResult(call, i, "unlockResult");
        }
    }
    @com.getcapacitor.annotation.ActivityCallback
    private void unlockResult(PluginCall call, androidx.activity.result.ActivityResult result) {
        if (call != null) unlockAnswer(call, result.getResultCode() == android.app.Activity.RESULT_OK);
    }
    private void unlockAnswer(PluginCall call, boolean ok) {
        if (ok) NotebookLock.unlocked.add(call.getString("id", ""));
        JSObject r = new JSObject(); r.put("ok", ok); call.resolve(r);
    }

    private EditorScreen editor;
    private OnBackPressedCallback editorBack;

    @PluginMethod
    public void openEditor(PluginCall call) {
        String json = call.getString("config");
        if (json == null) { call.reject("The notebook couldn't be opened"); return; }
        getActivity().runOnUiThread(() -> {
            try {
                JSONObject cfg = new JSONObject(json);
                // (only whole notebooks: this editor keeps none ready, so a "changes only" open asks for everything)
                if (cfg.has("allIds")) { call.reject("cold", "cold"); return; }
                if (editor != null && editor.isOpen()) editor.close("back");
                editor = EditorScreen.open(getActivity(), cfg, new EditorScreen.Host() {
                    @Override public void save(String s) {
                        JSObject d = new JSObject();
                        d.put("json", s);
                        // kept on disk until the web app says it stored it (Android may stop the app in between)
                        d.put("seq", Journal.keep(getContext(), s));
                        notifyListeners("editorSave", d);
                    }
                    @Override public void command(JSONObject c) {
                        JSObject d = new JSObject();
                        d.put("json", c.toString());
                        notifyListeners("editorCommand", d);
                    }
                    @Override public void closed(String reason, String pageId, JSONObject tools) {
                        JSObject d = new JSObject();
                        d.put("reason", reason);
                        if (pageId != null) d.put("pageId", pageId);
                        try { d.put("tools", JSObject.fromJSONObject(tools)); } catch (Exception ignored) {}
                        if (editorBack != null) { editorBack.remove(); editorBack = null; }
                        notifyListeners("editorClosed", d);
                    }
                });
                // Android's back gesture: the same as the ‹ button
                if (editorBack != null) editorBack.remove();
                editorBack = new OnBackPressedCallback(true) {
                    @Override public void handleOnBackPressed() { if (editor != null) editor.back(); }
                };
                getActivity().getOnBackPressedDispatcher().addCallback(editorBack);
                call.resolve();
            } catch (Throwable t) {
                call.reject("The notebook couldn't be opened: " + t.getMessage());
            }
        });
    }

    /** item pictures, new page lists, exported files… sent by the web app while the editor is open */
    @PluginMethod
    public void editorSnapshots(PluginCall call) {
        String json = call.getString("json");
        getActivity().runOnUiThread(() -> {
            try {
                if (editor != null && editor.isOpen() && json != null) editor.applyExtras(new JSONObject(json));
            } catch (Throwable ignored) {}
            call.resolve();
        });
    }

    /** the editor's saves the web app hasn't stored yet, and its word that it has */
    @PluginMethod
    public void editorJournal(PluginCall call) { JSObject r = new JSObject(); r.put("json", Journal.waiting(getContext())); call.resolve(r); }
    @PluginMethod
    public void editorJournalAck(PluginCall call) { Integer n = call.getInt("seq"); if (n != null) Journal.stored(getContext(), n); call.resolve(); }

    /** notebooks kept ready: none here (each opens fresh) */
    @PluginMethod
    public void editorWarm(PluginCall call) {
        JSObject r = new JSObject();
        r.put("ids", new JSArray());
        call.resolve(r);
    }

    /** the emulator self-test (CI): launched with --ez orbit_selftest true */
    @PluginMethod
    public void selfTest(PluginCall call) {
        boolean on = getActivity().getIntent() != null && getActivity().getIntent().getBooleanExtra("orbit_selftest", false);
        EditorScreen.setSelfTest(on);
        JSObject r = new JSObject();
        r.put("on", on);
        call.resolve(r);
    }

    @PluginMethod
    public void editorPrewarm(PluginCall call) { call.resolve(); }

    @PluginMethod
    public void editorResume(PluginCall call) { call.resolve(); }

    // MARK: the pages are the web app's; the phone's own bars follow their colours

    @PluginMethod
    public void shellStart(PluginCall call) { bars(call); }

    @PluginMethod
    public void shellState(PluginCall call) { bars(call); }

    @PluginMethod
    public void shellReply(PluginCall call) { call.resolve(); }

    private void bars(PluginCall call) {
        String json = call.getString("json", "{}");
        getActivity().runOnUiThread(() -> {
            // (a notebook open over the pages keeps its own colours)
            try { if (editor == null || !editor.isOpen()) OrbitShell.look(getActivity(), new JSONObject(json)); } catch (Throwable ignored) {}
            call.resolve();
        });
    }

    // MARK: reminders, sharing a file out, the two locks, a shared link

    /** { json: [{id, at, title, body, path}], ask: boolean } — the whole list of reminders to come */
    @PluginMethod
    public void setReminders(PluginCall call) {
        Reminders.set(getContext(), call.getString("json", "[]"));
        if (Boolean.TRUE.equals(call.getBoolean("ask", false)) && Build.VERSION.SDK_INT >= 33 && getPermissionState("notifications") != PermissionState.GRANTED) {
            requestPermissionForAlias("notifications", call, "remindersAnswered");
            return;
        }
        answerReminders(call);
    }

    @PermissionCallback
    private void remindersAnswered(PluginCall call) {
        answerReminders(call);
    }

    private void answerReminders(PluginCall call) {
        JSObject r = new JSObject();
        r.put("allowed", androidx.core.app.NotificationManagerCompat.from(getContext()).areNotificationsEnabled());
        call.resolve(r);
    }

    @PluginMethod
    public void shareFile(PluginCall call) {
        try {
            File f = ShareOut.add(getContext(), call.getString("name"), call.getString("data", ""), Boolean.TRUE.equals(call.getBoolean("first", true)));
            if (Boolean.TRUE.equals(call.getBoolean("last", true))) getActivity().startActivity(ShareOut.chooser(getContext(), f));
            call.resolve();
        } catch (Exception e) {
            call.reject("The file couldn’t be shared.");
        }
    }

    @PluginMethod
    public void deviceUnlock(PluginCall call) {
        getActivity().runOnUiThread(() -> Unlock.device(getActivity(), call.getString("title", "Unlock"), ok -> {
            JSObject r = new JSObject();
            r.put("ok", ok);
            call.resolve(r);
        }));
    }

    @PluginMethod
    public void unlockPdfAsk(PluginCall call) {
        getActivity().runOnUiThread(() -> Unlock.pdf(getActivity(), call.getString("data", ""), call.getString("name", "PDF"), data -> {
            JSObject r = new JSObject();
            r.put("data", data);
            call.resolve(r);
        }, call::reject));
    }

    @PluginMethod
    public void openWebImport(PluginCall call) {
        String url = call.getString("url", "");
        if (!WebImport.webLink(url)) {
            call.reject("That isn’t a web link.");
            return;
        }
        getActivity().runOnUiThread(() -> new WebImport(getActivity(), (data, name, mime) -> {
            JSObject r = new JSObject();
            r.put("data", data);
            r.put("name", name);
            r.put("mime", mime);
            call.resolve(r);
        }).show(url));
    }

    /** { json } — what the Home screen widgets show (features/widgets/snapshot.ts) */
    @PluginMethod
    public void widgetsData(PluginCall call) {
        String json = call.getString("json");
        if (json == null) {
            call.reject("No data");
            return;
        }
        OrbitWidgetStore.write(getContext(), json);
        OrbitWidgets.updateAll(getContext());
        call.resolve();
    }

    /** { json: [] } — what was pressed on a widget and not carried out yet */
    @PluginMethod
    public void widgetActions(PluginCall call) {
        JSObject r = new JSObject();
        r.put("json", OrbitWidgetStore.actions(getContext()).toString());
        call.resolve(r);
    }

    @PluginMethod
    public void widgetDone(PluginCall call) {
        java.util.Set<String> ids = new java.util.HashSet<>();
        com.getcapacitor.JSArray a = call.getArray("ids", new com.getcapacitor.JSArray());
        for (int i = 0; i < a.length(); i++) ids.add(a.optString(i));
        OrbitWidgetStore.finished(getContext(), ids);
        OrbitWidgets.updateAll(getContext());
        call.resolve();
    }


    // ---- Settings › S Pen & touch, Paper & page: what the native notebook reads

    /** { set? } → { scratch, pencilPressure, deskLight, deskDark } */
    @PluginMethod
    public void devicePrefs(PluginCall call) {
        android.content.SharedPreferences p = getContext().getSharedPreferences("orbit", 0);
        JSObject set = call.getObject("set");
        if (set != null) {
            android.content.SharedPreferences.Editor e = p.edit();
            if (set.has("scratch")) e.putBoolean("orbit-scratch-erase", set.optBoolean("scratch", true));
            if (set.has("pencilPressure")) e.putString("orbit-pencil-pressure", set.optString("pencilPressure", "normal"));
            if (set.has("deskLight")) e.putString("desk-light", set.optString("deskLight"));
            if (set.has("deskDark")) e.putString("desk-dark", set.optString("deskDark"));
            e.apply();
        }
        JSObject r = new JSObject();
        r.put("scratch", p.getBoolean("orbit-scratch-erase", true));
        r.put("pencilPressure", p.getString("orbit-pencil-pressure", "normal"));
        r.put("deskLight", p.getString("desk-light", ""));
        r.put("deskDark", p.getString("desk-dark", ""));
        call.resolve(r);
    }

    /** { auto? } → { auto, sent, last, stopped } (stopped: said once after a crash) */
    @PluginMethod
    public void crashInfo(PluginCall call) {
        android.content.SharedPreferences p = OrbitCrash.prefs(getContext());
        Boolean auto = call.getBoolean("auto");
        if (auto != null) {
            p.edit().putBoolean("auto", auto).commit();
            if (auto) OrbitCrash.send(getContext());
        }
        JSObject r = new JSObject();
        r.put("auto", p.getBoolean("auto", false));
        r.put("sent", p.getString("sent", ""));
        r.put("last", p.getString("report", ""));
        r.put("stopped", p.getBoolean("stopped", false));
        p.edit().remove("stopped").apply();
        call.resolve(r);
    }

    // ---- the sync folder (src/features/sync/folderSync.ts; off until a folder is chosen)

    private static final java.util.concurrent.ExecutorService SYNC = java.util.concurrent.Executors.newSingleThreadExecutor();

    @PluginMethod
    public void syncSlots(PluginCall call) {
        Context c = getContext().getApplicationContext();
        SYNC.execute(() -> {
            boolean on = OrbitSyncFolder.on(c);
            com.getcapacitor.JSArray slots = new com.getcapacitor.JSArray(), ons = new com.getcapacitor.JSArray(), wanted = new com.getcapacitor.JSArray();
            slots.put(new JSObject().put("id", OrbitSyncFolder.SLOT).put("name", "A folder").put("folder", OrbitSyncFolder.name(c)).put("on", on));
            if (on) ons.put(OrbitSyncFolder.SLOT);
            if (OrbitSyncFolder.wanted(c)) wanted.put(OrbitSyncFolder.SLOT);
            call.resolve(new JSObject().put("slots", slots).put("on", ons).put("wanted", wanted));
        });
    }

    /** { slot, on, home? } — on: the folder picked before, or (home: "choose another") the system's folder picker */
    @PluginMethod
    public void syncSet(PluginCall call) {
        Context c = getContext().getApplicationContext();
        boolean on = Boolean.TRUE.equals(call.getBoolean("on", true));
        if (!OrbitSyncFolder.SLOT.equals(call.getString("slot"))) {
            call.resolve(new JSObject().put("on", false));
            return;
        }
        if (!on) {
            OrbitSyncFolder.set(c, false);
            call.resolve(new JSObject().put("on", false));
            return;
        }
        if (!Boolean.TRUE.equals(call.getBoolean("home", false))) {
            OrbitSyncFolder.set(c, true);
            if (OrbitSyncFolder.on(c)) {
                call.resolve(new JSObject().put("on", true));
                return;
            }
            OrbitSyncFolder.set(c, false);
        }
        startActivityForResult(call, new Intent(Intent.ACTION_OPEN_DOCUMENT_TREE)
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION | Intent.FLAG_GRANT_WRITE_URI_PERMISSION | Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION), "syncPicked");
    }

    @com.getcapacitor.annotation.ActivityCallback
    private void syncPicked(PluginCall call, androidx.activity.result.ActivityResult result) {
        if (call == null) return;
        Uri tree = result.getData() == null ? null : result.getData().getData();
        boolean ok = result.getResultCode() == android.app.Activity.RESULT_OK && tree != null;
        if (ok) {
            try {
                OrbitSyncFolder.picked(getContext(), tree);
            } catch (SecurityException e) {
                ok = false;
            }
        }
        call.resolve(new JSObject().put("on", ok));
    }

    @PluginMethod
    public void syncRead(PluginCall call) {
        String path = OrbitSyncFolder.safePath(call.getString("path"));
        if (path == null) { call.reject("Bad path"); return; }
        Context c = getContext().getApplicationContext();
        SYNC.execute(() -> {
            OrbitSyncFolder.Read r = OrbitSyncFolder.read(c, path);
            JSObject o = new JSObject().put("exists", r.exists);
            if (r.pending) o.put("pending", true);
            if (r.error != null) o.put("error", r.error);
            if (r.text != null) o.put("text", r.text).put("modified", r.modified);
            call.resolve(o);
        });
    }

    @PluginMethod
    public void syncWrite(PluginCall call) {
        String path = OrbitSyncFolder.safePath(call.getString("path")), text = call.getString("text");
        if (path == null || text == null) { call.reject("Bad path"); return; }
        Context c = getContext().getApplicationContext();
        SYNC.execute(() -> call.resolve(new JSObject().put("ok", OrbitSyncFolder.write(c, path, text.getBytes(java.nio.charset.StandardCharsets.UTF_8)))));
    }

    @PluginMethod
    public void syncList(PluginCall call) {
        String dir = call.getString("dir"), safe = OrbitSyncFolder.safePath(dir);
        if (dir != null && safe == null) { call.reject("Bad path"); return; }
        Context c = getContext().getApplicationContext();
        SYNC.execute(() -> {
            java.util.List<String> names = OrbitSyncFolder.list(c, safe);
            if (names == null) { call.reject("The folder can't be reached"); return; }
            com.getcapacitor.JSArray a = new com.getcapacitor.JSArray();
            for (String n : names) a.put(n);
            call.resolve(new JSObject().put("names", a));
        });
    }

    @PluginMethod
    public void syncStat(PluginCall call) {
        com.getcapacitor.JSArray paths = call.getArray("paths");
        Context c = getContext().getApplicationContext();
        SYNC.execute(() -> {
            JSObject at = new JSObject();
            for (int i = 0; paths != null && i < paths.length(); i++) {
                String p = OrbitSyncFolder.safePath(paths.optString(i));
                if (p != null) at.put(paths.optString(i), OrbitSyncFolder.modified(c, p));
            }
            call.resolve(new JSObject().put("at", at));
        });
    }

    /** what the folder's own sync app has sent on isn't known here */
    @PluginMethod
    public void syncHealth(PluginCall call) {
        call.resolve(new JSObject().put("full", false).put("uploading", 0));
    }

    /** { slot, path, fileId, toFolder } — a PDF or picture, file to file (never through the web view) */
    @PluginMethod
    public void syncCopy(PluginCall call) {
        String path = OrbitSyncFolder.safePath(call.getString("path")), id = call.getString("fileId", "");
        if (path == null || id.isEmpty()) { call.reject("Bad path"); return; }
        boolean out = Boolean.TRUE.equals(call.getBoolean("toFolder", false));
        Context c = getContext().getApplicationContext();
        SYNC.execute(() -> {
            java.io.File local = OrbitPdf.pdfFile(c, id);
            boolean ok = out ? OrbitSyncFolder.toFolder(c, path, local) : OrbitSyncFolder.fromFolder(c, path, local);
            JSObject o = new JSObject().put("ok", ok);
            if (ok && !out) o.put("path", local.getAbsolutePath());
            call.resolve(o);
        });
    }

    // ---- automatic backup into a folder

    @PluginMethod
    public void backupTargets(PluginCall call) {
        Context c = getContext();
        boolean on = OrbitFolderBackup.on(c);
        JSObject r = new JSObject();
        r.put("on", on);
        com.getcapacitor.JSArray t = new com.getcapacitor.JSArray();
        if (on) t.put("folder");
        r.put("targets", t);
        r.put("last", OrbitFolderBackup.prefs(c).getLong("last", 0));
        String name = OrbitFolderBackup.prefs(c).getString("name", null);
        if (name != null) r.put("folder", name);
        r.put("keep", OrbitFolderBackup.keep(c));
        call.resolve(r);
    }

    @PluginMethod
    public void backupPick(PluginCall call) {
        startActivityForResult(call, new Intent(Intent.ACTION_OPEN_DOCUMENT_TREE)
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION | Intent.FLAG_GRANT_WRITE_URI_PERMISSION | Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION), "backupPicked");
    }

    @com.getcapacitor.annotation.ActivityCallback
    private void backupPicked(PluginCall call, androidx.activity.result.ActivityResult result) {
        if (call == null) return;
        JSObject r = new JSObject();
        Uri tree = result.getData() == null ? null : result.getData().getData();
        boolean ok = result.getResultCode() == android.app.Activity.RESULT_OK && tree != null;
        if (ok) {
            try {
                OrbitFolderBackup.picked(getContext(), tree);
            } catch (SecurityException e) {
                ok = false;
            }
        }
        r.put("ok", ok);
        call.resolve(r);
    }

    @PluginMethod
    public void backupSet(PluginCall call) {
        android.content.SharedPreferences.Editor e = OrbitFolderBackup.prefs(getContext()).edit();
        Boolean on = call.getBoolean("on");
        Integer keep = call.getInt("keep");
        if (on != null) e.putBoolean("on", on);
        if (keep != null) e.putInt("keep", Math.max(1, keep));
        e.apply();
        call.resolve();
    }

    /** { name, data (base64) } → { written, missed? } */
    @PluginMethod
    public void backupWrite(PluginCall call) {
        String name = call.getString("name"), data = call.getString("data");
        if (name == null || data == null) {
            call.reject("No data");
            return;
        }
        Context c = getContext().getApplicationContext();
        boolean on = OrbitFolderBackup.on(c);
        new Thread(() -> {
            boolean ok = false;
            try {
                ok = OrbitFolderBackup.write(c, name, android.util.Base64.decode(data, android.util.Base64.DEFAULT));
            } catch (IllegalArgumentException | OutOfMemoryError e) {
                android.util.Log.w("SamutBackup", "Too big or not base64");
            }
            JSObject r = new JSObject();
            r.put("written", ok ? 1 : 0);
            com.getcapacitor.JSArray missed = new com.getcapacitor.JSArray();
            if (on && !ok) missed.put("folder");
            r.put("missed", missed);
            call.resolve(r);
        }).start();
    }

}
