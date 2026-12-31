package com.ponpaul.orbit.nativeplugin;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;

/** A reminder's time has come; or the phone restarted / the app was updated, which forget every alarm. */
public class ReminderReceiver extends BroadcastReceiver {
    @Override
    public void onReceive(Context c, Intent i) {
        String id = i.getStringExtra(Reminders.EXTRA_ID);
        if (id == null) {
            Reminders.restore(c);
            return;
        }
        Reminders.show(c, id, i.getStringExtra("title"), i.getStringExtra("body"), i.getStringExtra(Reminders.EXTRA_PATH));
    }
}
