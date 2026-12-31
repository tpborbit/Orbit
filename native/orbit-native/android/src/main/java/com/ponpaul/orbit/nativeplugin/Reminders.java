package com.ponpaul.orbit.nativeplugin;

import android.app.AlarmManager;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.net.Uri;
import android.os.Build;

import androidx.core.app.NotificationCompat;

import org.json.JSONArray;
import org.json.JSONObject;

/**
 * Reminders of tasks with a time and of the planner's event alerts, as on the iPad. The web app hands over the whole
 * list each time it changes ([{id, at, title, body, path}], at = epoch milliseconds); it is kept so that a restart of
 * the phone can set the alarms again. Alarms are the inexact kind (no special permission): Android may be a few
 * minutes late while the phone sleeps.
 */
public final class Reminders {
    static final String CHANNEL = "samut-reminders";
    static final String EXTRA_ID = "orbit.reminder";
    public static final String EXTRA_PATH = "orbit.path";
    private static final String PREFS = "samut-reminders";
    static final int LIMIT = 60;

    private Reminders() {}

    static void set(Context c, String json) {
        SharedPreferences p = c.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
        cancel(c, p.getString("items", "[]"));
        p.edit().putString("items", json).apply();
        schedule(c, json, System.currentTimeMillis());
    }

    static void restore(Context c) {
        schedule(c, c.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString("items", "[]"), System.currentTimeMillis());
    }

    private static PendingIntent pending(Context c, String id, JSONObject item, int flags) {
        Intent i = new Intent(c, ReminderReceiver.class).setData(Uri.parse("samut-reminder:" + Uri.encode(id))).putExtra(EXTRA_ID, id);
        if (item != null) i.putExtra("title", item.optString("title")).putExtra("body", item.optString("body")).putExtra(EXTRA_PATH, item.optString("path"));
        return PendingIntent.getBroadcast(c, 0, i, PendingIntent.FLAG_IMMUTABLE | flags);
    }

    private static void cancel(Context c, String json) {
        AlarmManager am = c.getSystemService(AlarmManager.class);
        try {
            JSONArray a = new JSONArray(json);
            for (int i = 0; i < a.length(); i++) {
                PendingIntent pi = pending(c, a.getJSONObject(i).getString("id"), null, PendingIntent.FLAG_NO_CREATE);
                if (pi != null) { am.cancel(pi); pi.cancel(); }
            }
        } catch (Exception ignored) {
            // nothing was set
        }
    }

    private static void schedule(Context c, String json, long now) {
        AlarmManager am = c.getSystemService(AlarmManager.class);
        try {
            JSONArray a = new JSONArray(json);
            for (int i = 0; i < Math.min(a.length(), LIMIT); i++) {
                JSONObject item = a.getJSONObject(i);
                long at = item.getLong("at");
                if (at <= now) continue;
                am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pending(c, item.getString("id"), item, PendingIntent.FLAG_UPDATE_CURRENT));
            }
        } catch (Exception ignored) {
            // a list that can't be read sets nothing
        }
    }

    static void show(Context c, String id, String title, String body, String path) {
        NotificationManager nm = c.getSystemService(NotificationManager.class);
        if (nm == null) return;
        if (Build.VERSION.SDK_INT >= 26 && nm.getNotificationChannel(CHANNEL) == null) {
            NotificationChannel ch = new NotificationChannel(CHANNEL, "Reminders", NotificationManager.IMPORTANCE_HIGH);
            ch.setDescription("Tasks with a time and event alerts");
            nm.createNotificationChannel(ch);
        }
        PendingIntent tap = null;
        Intent open = c.getPackageManager().getLaunchIntentForPackage(c.getPackageName());
        if (open != null) {
            open.putExtra(EXTRA_PATH, path).setFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_SINGLE_TOP);
            tap = PendingIntent.getActivity(c, id.hashCode(), open, PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT);
        }
        Notification n = new NotificationCompat.Builder(c, CHANNEL)
            .setSmallIcon(android.R.drawable.ic_popup_reminder)
            .setContentTitle(title)
            .setContentText(body)
            .setContentIntent(tap)
            .setAutoCancel(true)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .build();
        try {
            nm.notify(id, 0, n);
        } catch (SecurityException ignored) {
            // notifications aren't allowed
        }
    }
}
