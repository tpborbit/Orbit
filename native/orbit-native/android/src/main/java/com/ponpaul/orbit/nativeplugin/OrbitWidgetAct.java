package com.ponpaul.orbit.nativeplugin;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;

import org.json.JSONObject;

/** A button or a tick pressed on a widget, done without opening Samut. */
public class OrbitWidgetAct extends BroadcastReceiver {
    /** the running app, told to take what was pressed */
    static volatile Runnable listener;

    @Override
    public void onReceive(Context c, Intent i) {
        String what = i.getStringExtra("what");
        if (what == null) return;
        press(c, what, i.getStringExtra("arg"), i.getIntExtra("n", 0), System.currentTimeMillis());
    }

    static void press(Context c, String what, String arg, int n, long now) {
        if (what.equals("pick")) {
            OrbitWidgetStore.prefs(c).edit().putInt("picked", n).apply();
        } else if (what.equals("tick")) {
            OrbitWidgetStore.add(c, now, "task", arg == null ? "" : arg, n == 1, "", 0);
        } else {
            OrbitWidgetStore.add(c, now, "focus", "", false, what, n);
            alarm(c, now);
        }
        OrbitWidgets.updateAll(c);
        Runnable r = listener;
        if (r != null) r.run();
    }

    /** the end of the session is said on time also when it was started here */
    private static void alarm(Context c, long now) {
        JSONObject s = OrbitWidgetStore.read(c, now);
        JSONObject f = s == null ? null : s.optJSONObject("focus");
        if (f == null) return;
        boolean wanted = f.optString("status").equals("running") && f.optBoolean("notify") && !f.optBoolean("noLimit");
        boolean focus = f.optString("mode").equals("focus");
        OrbitFocusAlarm.set(c, wanted ? OrbitWidgetStore.ends(f) : 0, focus ? "Nicely done" : "Break over",
            focus ? "Your focus session is finished. Time for a break." : "Ready to focus again?", f.optBoolean("sound", true));
    }
}
