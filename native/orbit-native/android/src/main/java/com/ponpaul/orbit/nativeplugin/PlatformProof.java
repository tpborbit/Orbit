package com.ponpaul.orbit.nativeplugin;

import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.net.Uri;
import android.provider.DocumentsContract;
import android.service.notification.StatusBarNotification;

import java.io.File;

/** The self-test's checks of what the phone does outside the notebook (editor/EditorProof.java asks). */
public final class PlatformProof {
    private PlatformProof() {}

    public interface Say { void say(boolean ok, String why); }

    private static PendingIntent reminderAlarm(Context c, String id) {
        Intent i = new Intent(c, ReminderReceiver.class).setData(Uri.parse("samut-reminder:" + Uri.encode(id)));
        return PendingIntent.getBroadcast(c, 0, i, PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_NO_CREATE);
    }

    private static boolean showing(Context c, String tag, int id) {
        for (StatusBarNotification n : c.getSystemService(NotificationManager.class).getActiveNotifications())
            if (n.getId() == id && (tag == null || tag.equals(n.getTag()))) return true;
        return false;
    }

    /** a reminder set an hour ahead has its alarm; shown, it is in the notification shade */
    public static void reminder(Context c, Say say) throws Exception {
        SharedPreferences p = c.getSharedPreferences("samut-reminders", Context.MODE_PRIVATE);
        String before = p.getString("items", "[]"), id = "proof-reminder";
        try {
            Reminders.set(c, "[{\"id\":\"" + id + "\",\"at\":" + (System.currentTimeMillis() + 3_600_000) + ",\"title\":\"Proof\",\"body\":\"A reminder\",\"path\":\"/tasks\"}]");
            boolean set = reminderAlarm(c, id) != null;
            Reminders.show(c, id, "Proof", "A reminder", "/tasks");
            android.os.SystemClock.sleep(300);
            boolean shown = showing(c, id, 0), allowed = c.getSystemService(NotificationManager.class).areNotificationsEnabled();
            Reminders.set(c, "[]");
            boolean gone = reminderAlarm(c, id) == null;
            say.say(set && gone && (shown || !allowed), "alarm set " + set + ", removed " + gone + (allowed ? ", notification shown " + shown : ", notifications not allowed"));
        } finally {
            Reminders.set(c, before);
            c.getSystemService(NotificationManager.class).cancel(id, 0);
        }
    }

    public static void focusAlarm(Context c, Say say) {
        int id = 4211;
        Intent i = new Intent(c, OrbitFocusAlarm.class);
        PendingIntent old = PendingIntent.getBroadcast(c, id, i, PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_NO_CREATE);
        if (old != null) old.cancel();
        OrbitFocusAlarm.set(c, System.currentTimeMillis() + 3_600_000, "Proof", "The session ends", true);
        PendingIntent made = PendingIntent.getBroadcast(c, id, i, PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_NO_CREATE);
        new OrbitFocusAlarm().onReceive(c, new Intent(i).putExtra("id", id).putExtra("channel", "focus").putExtra("title", "Proof").putExtra("body", "The session ends"));
        android.os.SystemClock.sleep(300);
        boolean shown = showing(c, null, id), allowed = c.getSystemService(NotificationManager.class).areNotificationsEnabled();
        OrbitFocusAlarm.set(c, 0, "", "", true);
        if (made != null) made.cancel();
        c.getSystemService(NotificationManager.class).cancel(id);
        say.say(made != null && (shown || !allowed), "alarm set " + (made != null) + (allowed ? ", notification shown " + shown : ", notifications not allowed"));
    }

    public static void crashHandler(Say say) {
        Thread.UncaughtExceptionHandler h = Thread.getDefaultUncaughtExceptionHandler();
        String who = h == null ? "none" : h.getClass().getName();
        String report = OrbitCrash.report(new RuntimeException("a private word"));
        say.say(who.contains("OrbitCrash") && report.startsWith("CRASH java.lang.RuntimeException") && !report.contains("private word"),
            "handler " + who.substring(who.lastIndexOf('.') + 1) + ", report without the message " + !report.contains("private word"));
    }

    /** the automatic backup's own writing into a folder of the app (the debug build's stand-in provider): twice, so
     *  the first copy goes into Versions. Call off the main thread. */
    public static void folderBackup(Context c, Say say) {
        String authority = c.getPackageName() + ".proofdocs";
        if (c.getPackageManager().resolveContentProvider(authority, 0) == null) { say.say(false, "SKIP no test folder in this build"); return; }
        SharedPreferences p = OrbitFolderBackup.prefs(c);
        String tree = p.getString("tree", null);
        boolean on = p.getBoolean("on", false);
        long last = p.getLong("last", 0);
        try {
            File root = new File(c.getCacheDir(), "proofdocs/root");
            wipe(root);
            root.mkdirs();
            p.edit().putString("tree", DocumentsContract.buildTreeDocumentUri(authority, "root").toString()).putBoolean("on", true).commit();
            boolean one = OrbitFolderBackup.write(c, "Proof notebook", "first".getBytes());
            boolean two = OrbitFolderBackup.write(c, "Proof notebook", "second!".getBytes());
            File now = new File(root, "Proof notebook.pdf");
            String[] kept = new File(root, "Versions/Proof notebook").list();
            say.say(one && two && now.length() == 7 && kept != null && kept.length == 1, "written " + one + "/" + two + ", file " + now.length() + " bytes, versions " + (kept == null ? 0 : kept.length));
        } catch (Exception e) {
            say.say(false, e.getClass().getSimpleName() + " " + e.getMessage());
        } finally {
            p.edit().putString("tree", tree).putBoolean("on", on).putLong("last", last).commit();
        }
    }

    private static void wipe(File f) {
        File[] l = f.listFiles();
        if (l != null) for (File x : l) wipe(x);
        f.delete();
    }
}
