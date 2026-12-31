package com.ponpaul.orbit.nativeplugin;

import android.app.AlarmManager;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.os.Build;

import androidx.core.app.NotificationCompat;
import androidx.core.app.NotificationManagerCompat;

/** A focus session's end, said by a notification also when Samut is closed. */
public class OrbitFocusAlarm extends BroadcastReceiver {
    private static final int ID = 4211;

    /** `at` in ms since 1970; 0 takes the alarm (and what it showed) away */
    static void set(Context c, long at, String title, String body, boolean sound) {
        set(c, ID, sound ? "focus" : "focus-quiet", at, title, body);
    }

    /** the study reminders of the coming days: one alarm each, ids after the focus one */
    static void study(Context c, long[] at, String[] title, String[] body) {
        for (int i = 0; i < 7; i++) {
            boolean has = i < at.length;
            set(c, ID + 1 + i, "study", has ? at[i] : 0, has ? title[i] : "", has ? body[i] : "");
        }
    }

    private static void set(Context c, int id, String channel, long at, String title, String body) {
        AlarmManager am = c.getSystemService(AlarmManager.class);
        if (am == null) return;
        Intent i = new Intent(c, OrbitFocusAlarm.class).putExtra("id", id).putExtra("channel", channel).putExtra("title", title).putExtra("body", body);
        PendingIntent p = PendingIntent.getBroadcast(c, id, i, PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT);
        am.cancel(p);
        if (at <= System.currentTimeMillis()) return;
        NotificationManagerCompat.from(c).cancel(id);
        // exact when the phone allows it; otherwise it may come a little late while the phone sleeps
        if (Build.VERSION.SDK_INT < 31 || am.canScheduleExactAlarms()) am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, p);
        else am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, p);
    }

    static Notification note(Context c, String channel, String title, String body) {
        boolean sound = !channel.equals("focus-quiet");
        NotificationManager nm = c.getSystemService(NotificationManager.class);
        if (nm != null && nm.getNotificationChannel(channel) == null) {
            String name = channel.equals("study") ? "Study reminder" : sound ? "Focus sessions" : "Focus sessions (silent)";
            nm.createNotificationChannel(new NotificationChannel(channel, name, sound ? NotificationManager.IMPORTANCE_HIGH : NotificationManager.IMPORTANCE_LOW));
        }
        Intent open = c.getPackageManager().getLaunchIntentForPackage(c.getPackageName());
        NotificationCompat.Builder b = new NotificationCompat.Builder(c, channel)
            .setSmallIcon(android.R.drawable.ic_popup_reminder)
            .setContentTitle(title)
            .setContentText(body)
            .setAutoCancel(true)
            .setCategory(NotificationCompat.CATEGORY_REMINDER)
            .setPriority(sound ? NotificationCompat.PRIORITY_HIGH : NotificationCompat.PRIORITY_LOW);
        if (open != null) b.setContentIntent(PendingIntent.getActivity(c, 0, open, PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT));
        return b.build();
    }

    @Override
    public void onReceive(Context c, Intent i) {
        String title = i.getStringExtra("title");
        String channel = i.getStringExtra("channel");
        try {
            NotificationManagerCompat.from(c).notify(i.getIntExtra("id", ID), note(c, channel == null ? "focus" : channel, title == null ? "Samut" : title, i.getStringExtra("body")));
        } catch (SecurityException ignored) {
            // notifications aren't allowed
        }
    }
}
