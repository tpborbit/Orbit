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
        AlarmManager am = c.getSystemService(AlarmManager.class);
        if (am == null) return;
        Intent i = new Intent(c, OrbitFocusAlarm.class).putExtra("title", title).putExtra("body", body).putExtra("sound", sound);
        PendingIntent p = PendingIntent.getBroadcast(c, ID, i, PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT);
        am.cancel(p);
        if (at <= System.currentTimeMillis()) return;
        NotificationManagerCompat.from(c).cancel(ID);
        // exact when the phone allows it; otherwise it may come a little late while the phone sleeps
        if (Build.VERSION.SDK_INT < 31 || am.canScheduleExactAlarms()) am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, p);
        else am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, p);
    }

    static Notification note(Context c, String title, String body, boolean sound) {
        String channel = sound ? "focus" : "focus-quiet";
        NotificationManager nm = c.getSystemService(NotificationManager.class);
        if (nm != null && nm.getNotificationChannel(channel) == null) {
            NotificationChannel ch = new NotificationChannel(channel, sound ? "Focus sessions" : "Focus sessions (silent)",
                sound ? NotificationManager.IMPORTANCE_HIGH : NotificationManager.IMPORTANCE_LOW);
            nm.createNotificationChannel(ch);
        }
        Intent open = c.getPackageManager().getLaunchIntentForPackage(c.getPackageName());
        NotificationCompat.Builder b = new NotificationCompat.Builder(c, channel)
            .setSmallIcon(android.R.drawable.ic_popup_reminder)
            .setContentTitle(title)
            .setContentText(body)
            .setAutoCancel(true)
            .setCategory(NotificationCompat.CATEGORY_ALARM)
            .setPriority(sound ? NotificationCompat.PRIORITY_HIGH : NotificationCompat.PRIORITY_LOW);
        if (open != null) b.setContentIntent(PendingIntent.getActivity(c, 0, open, PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT));
        return b.build();
    }

    @Override
    public void onReceive(Context c, Intent i) {
        String title = i.getStringExtra("title");
        try {
            NotificationManagerCompat.from(c).notify(ID, note(c, title == null ? "Samut" : title, i.getStringExtra("body"), i.getBooleanExtra("sound", true)));
        } catch (SecurityException ignored) {
            // notifications aren't allowed
        }
    }
}
