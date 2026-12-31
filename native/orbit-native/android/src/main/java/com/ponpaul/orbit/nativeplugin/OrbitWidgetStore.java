package com.ponpaul.orbit.nativeplugin;

import android.content.Context;
import android.content.SharedPreferences;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.text.SimpleDateFormat;
import java.util.Calendar;
import java.util.Date;
import java.util.GregorianCalendar;
import java.util.Locale;
import java.util.UUID;

/**
 * What the Home screen widgets show and what is pressed on them (the iPad's Widgets/WidgetStore.swift). The web app
 * writes one snapshot (features/widgets/snapshot.ts). A tick or a timer button becomes a small "action", shown at once
 * on top of the snapshot and carried out by Samut when it next runs.
 */
final class OrbitWidgetStore {
    private OrbitWidgetStore() {}

    static SharedPreferences prefs(Context c) {
        return c.getSharedPreferences("samut-widgets", Context.MODE_PRIVATE);
    }

    static synchronized void write(Context c, String snapshot) {
        prefs(c).edit().putString("snapshot", snapshot).apply();
    }

    static synchronized JSONArray actions(Context c) {
        try {
            return new JSONArray(prefs(c).getString("actions", "[]"));
        } catch (JSONException e) {
            return new JSONArray();
        }
    }

    /** `kind`: "task" (task, done) or "focus" (what: start, pause, resume, finish; minutes) */
    static synchronized JSONObject add(Context c, long at, String kind, String task, boolean done, String what, int minutes) {
        JSONObject a = new JSONObject();
        try {
            a.put("id", UUID.randomUUID().toString()).put("at", at).put("kind", kind).put("task", task).put("done", done).put("what", what).put("minutes", minutes);
        } catch (JSONException ignored) {
            // names and numbers only
        }
        JSONArray all = actions(c);
        all.put(a);
        prefs(c).edit().putString("actions", all.toString()).commit();
        return a;
    }

    /** carried out and stored by the web app: they go */
    static synchronized void finished(Context c, java.util.Set<String> ids) {
        JSONArray all = actions(c), left = new JSONArray();
        for (int i = 0; i < all.length(); i++) {
            JSONObject a = all.optJSONObject(i);
            if (a != null && !ids.contains(a.optString("id"))) left.put(a);
        }
        prefs(c).edit().putString("actions", left.toString()).apply();
    }

    /** the snapshot with what was pressed since, as it stands at `now`; null before Samut wrote one */
    static synchronized JSONObject read(Context c, long now) {
        String raw = prefs(c).getString("snapshot", null);
        if (raw == null) return null;
        try {
            JSONObject s = new JSONObject(raw);
            JSONArray all = actions(c);
            for (int i = 0; i < all.length(); i++) apply(s, all.getJSONObject(i));
            settle(s, now);
            return s;
        } catch (JSONException e) {
            return null;
        }
    }

    static String day(long ms) {
        return new SimpleDateFormat("yyyy-MM-dd", Locale.US).format(new Date(ms));
    }

    static void apply(JSONObject s, JSONObject a) throws JSONException {
        long at = a.optLong("at");
        if (a.optString("kind").equals("task")) {
            JSONArray tasks = s.optJSONArray("tasks");
            for (int i = 0; tasks != null && i < tasks.length(); i++) {
                JSONObject t = tasks.getJSONObject(i);
                boolean done = a.optBoolean("done");
                if (!t.optString("id").equals(a.optString("task")) || t.optBoolean("done") == done) continue;
                t.put("done", done).put("doneDay", done ? day(at) : "");
                JSONArray exams = s.optJSONArray("exams");
                for (int k = 0; exams != null && k < exams.length(); k++) {
                    JSONObject x = exams.getJSONObject(k);
                    if (x.optString("id").equals(t.optString("exam")))
                        x.put("studied", Math.max(0, Math.min(x.optInt("planned"), x.optInt("studied") + (done ? 1 : -1))));
                }
            }
            return;
        }
        JSONObject f = s.optJSONObject("focus");
        if (f == null || !a.optString("kind").equals("focus")) return;
        settle(s, at);
        String status = f.optString("status");
        switch (a.optString("what")) {
            case "start":
                if (f.optString("mode").equals("focus") && !status.equals("idle")) return;
                f.put("mode", "focus").put("status", "running").put("note", "").put("noLimit", false)
                    .put("planned", Math.max(1, a.optInt("minutes")) * 60_000L).put("before", 0).put("since", at);
                break;
            case "pause":
                if (status.equals("running")) f.put("before", elapsed(f, at)).put("status", "paused");
                break;
            case "resume":
                if (status.equals("paused")) f.put("since", at).put("status", "running");
                break;
            case "finish":
                if (!status.equals("idle")) end(s, elapsed(f, at), at);
                break;
            default:
                break;
        }
    }

    static long elapsed(JSONObject f, long at) {
        return f.optLong("before") + (f.optString("status").equals("running") ? Math.max(0, at - f.optLong("since")) : 0);
    }

    static long left(JSONObject f, long at) {
        return Math.max(0, f.optLong("planned") - elapsed(f, at));
    }

    /** when a running one reaches zero */
    static long ends(JSONObject f) {
        return f.optLong("since") + f.optLong("planned") - f.optLong("before");
    }

    /** a timer that has run out by then is over (and counts) */
    static void settle(JSONObject s, long at) throws JSONException {
        JSONObject f = s.optJSONObject("focus");
        if (f != null && f.optString("status").equals("running") && left(f, at) <= 0) end(s, f.optLong("planned"), ends(f));
    }

    private static void end(JSONObject s, long ms, long at) throws JSONException {
        JSONObject f = s.getJSONObject("focus");
        if (f.optString("mode").equals("focus") && ms > 0) {
            String k = day(at - ms);
            JSONObject minutes = s.optJSONObject("minutes");
            if (minutes == null) s.put("minutes", minutes = new JSONObject());
            minutes.put(k, minutes.optDouble(k, 0) + ms / 60_000.0);
            JSONArray old = s.optJSONArray("sessions"), list = new JSONArray();
            list.put(new JSONObject().put("id", "w" + at).put("title", f.optString("note").isEmpty() ? "Focus" : f.optString("note")).put("day", k).put("minutes", ms / 60_000.0).put("start", at - ms));
            for (int i = 0; old != null && i < old.length(); i++) list.put(old.get(i));
            s.put("sessions", list);
        }
        f.put("status", "idle").put("mode", "focus").put("note", "").put("noLimit", false).put("before", 0).put("planned", f.optInt("minutes", 25) * 60_000L);
    }

    // ---- days

    static Calendar calendar(String key) {
        String[] p = key.split("-");
        try {
            return new GregorianCalendar(Integer.parseInt(p[0]), Integer.parseInt(p[1]) - 1, Integer.parseInt(p[2]), 12, 0);
        } catch (RuntimeException e) {
            return new GregorianCalendar();
        }
    }

    static String add(String key, int days) {
        Calendar c = calendar(key);
        c.add(Calendar.DAY_OF_MONTH, days);
        return day(c.getTimeInMillis());
    }

    static int between(String a, String b) {
        return (int) Math.round((calendar(b).getTimeInMillis() - calendar(a).getTimeInMillis()) / 86_400_000.0);
    }

    static String monday(String key) {
        int w = calendar(key).get(Calendar.DAY_OF_WEEK);
        return add(key, -((w + 5) % 7));
    }

    static int streak(JSONObject s, String today) {
        JSONObject m = s.optJSONObject("minutes");
        if (m == null) return 0;
        String day = m.optDouble(today, 0) > 0 ? today : add(today, -1);
        int n = 0;
        while (m.optDouble(day, 0) > 0 && n < 4000) {
            n++;
            day = add(day, -1);
        }
        return n;
    }

    /** "6h 20m", "45m" */
    static String minutes(double m) {
        long n = Math.round(m);
        return n >= 60 ? (n / 60) + "h " + (n % 60) + "m" : n + "m";
    }

    /** three lengths: 25, 50 and 90, with your own in place of the nearest */
    static int[] lengths(int mine) {
        int[] l = {25, 50, 90};
        boolean has = false;
        for (int x : l) has |= x == mine;
        if (!has && mine > 0) {
            int best = 0;
            for (int i = 1; i < 3; i++) if (Math.abs(l[i] - mine) < Math.abs(l[best] - mine)) best = i;
            l[best] = mine;
        }
        java.util.Arrays.sort(l);
        return l;
    }
}
