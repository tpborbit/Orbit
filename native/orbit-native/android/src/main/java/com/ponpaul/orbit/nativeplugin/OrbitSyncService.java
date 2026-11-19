package com.ponpaul.orbit.nativeplugin;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.Context;
import android.content.Intent;
import android.content.pm.ServiceInfo;
import android.os.Build;
import android.os.IBinder;

import androidx.core.app.NotificationCompat;
import androidx.core.app.ServiceCompat;

/**
 * Keeps Orbit running while it's in the background so the web app can keep syncing
 * (Settings → Account & sync → "Keep syncing in the background").
 * The syncing itself is the web app's own code; this service only stops Android from freezing
 * or closing the app, and shows the "Orbit is syncing" notification Android requires for that.
 * Started when Orbit leaves the screen, stopped when it comes back.
 */
public class OrbitSyncService extends Service {

    static final String CHANNEL = "orbit-sync";
    private static final int NOTIFICATION_ID = 7071;

    @Override
    public int onStartCommand(Intent intent, int flags, int startId) {
        createChannel(this);
        Intent open = getPackageManager().getLaunchIntentForPackage(getPackageName());
        PendingIntent tap = open == null
            ? null
            : PendingIntent.getActivity(this, 0, open, PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT);
        Notification n = new NotificationCompat.Builder(this, CHANNEL)
            .setSmallIcon(android.R.drawable.stat_notify_sync)
            .setContentTitle("Orbit is syncing")
            .setContentText("Your notebooks stay up to date on your other devices.")
            .setContentIntent(tap)
            .setOngoing(true)
            .setSilent(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .build();
        try {
            ServiceCompat.startForeground(this, NOTIFICATION_ID, n,
                Build.VERSION.SDK_INT >= 29 ? ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC : 0);
        } catch (Exception e) {
            // Android refused (e.g. the daily background limit is used up): just don't keep running
            stopSelf();
        }
        return START_NOT_STICKY;
    }

    /** Android 15+: background data sync is limited to ~6 h a day; stop when told to. */
    @Override
    public void onTimeout(int startId, int fgsType) {
        stopSelf();
    }

    @Override
    public IBinder onBind(Intent intent) {
        return null;
    }

    static void createChannel(Context c) {
        if (Build.VERSION.SDK_INT < 26) return;
        NotificationManager nm = c.getSystemService(NotificationManager.class);
        if (nm == null || nm.getNotificationChannel(CHANNEL) != null) return;
        NotificationChannel ch = new NotificationChannel(CHANNEL, "Background sync", NotificationManager.IMPORTANCE_LOW);
        ch.setDescription("Shown while Orbit keeps syncing in the background");
        ch.setShowBadge(false);
        nm.createNotificationChannel(ch);
    }
}
