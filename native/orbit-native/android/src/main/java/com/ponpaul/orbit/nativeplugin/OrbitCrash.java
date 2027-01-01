package com.ponpaul.orbit.nativeplugin;

import android.content.Context;
import android.content.SharedPreferences;
import android.os.Build;

import org.json.JSONObject;

import java.io.OutputStream;
import java.io.PrintWriter;
import java.io.StringWriter;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.util.regex.Pattern;

/** Settings › Privacy & data: crash reports (the iPad's Shell/ShellTrail.swift). A report is the code path only: the
 *  exception's kind and where it happened, never its message (which could hold a title or words from a note). */
final class OrbitCrash {
    private OrbitCrash() {}

    private static final String TO = "https://xxpwplhjtanrtpxlfsnd.supabase.co/rest/v1/crash_reports";
    /** the publishable key (the same as in ShellTrail.swift) */
    private static final String KEY = "sb_publishable_aoKc4C3aLhegZvJxJ4qZBA_jmZYKqzf";
    private static boolean installed;

    static SharedPreferences prefs(Context c) {
        return c.getSharedPreferences("samut-crash", Context.MODE_PRIVATE);
    }

    static synchronized void install(Context context) {
        if (installed) return;
        installed = true;
        Context c = context.getApplicationContext();
        Thread.UncaughtExceptionHandler before = Thread.getDefaultUncaughtExceptionHandler();
        Thread.setDefaultUncaughtExceptionHandler((t, e) -> {
            try {
                String r = report(e);
                prefs(c).edit().putString("report", r).putString("pending", r).putBoolean("stopped", true).commit();
            } catch (Throwable ignored) {
                // the phone's own handling comes next whatever happens here
            }
            if (before != null) before.uncaughtException(t, e);
        });
    }

    /** kinds and places, no messages */
    static String report(Throwable e) {
        StringBuilder b = new StringBuilder();
        for (Throwable x = e; x != null && b.length() < 20_000; x = x.getCause()) {
            b.append(x == e ? "CRASH " : "Caused by ").append(x.getClass().getName()).append('\n');
            StackTraceElement[] s = x.getStackTrace();
            for (int i = 0; i < s.length && i < 60; i++) b.append("  at ").append(s[i]).append('\n');
        }
        return b.toString();
    }

    static String build(Context c) {
        try {
            return c.getPackageManager().getPackageInfo(c.getPackageName(), 0).versionName;
        } catch (Exception e) {
            return "?";
        }
    }

    /** a report that hasn't gone yet goes, if asked for */
    static void send(Context context) {
        Context c = context.getApplicationContext();
        String r = prefs(c).getString("pending", null);
        if (r == null || !prefs(c).getBoolean("auto", false)) return;
        new Thread(() -> {
            try {
                HttpURLConnection h = (HttpURLConnection) new URL(TO).openConnection();
                h.setRequestMethod("POST");
                h.setConnectTimeout(15_000);
                h.setReadTimeout(15_000);
                h.setRequestProperty("apikey", KEY);
                h.setRequestProperty("Authorization", "Bearer " + KEY);
                h.setRequestProperty("Content-Type", "application/json");
                h.setRequestProperty("Prefer", "return=minimal");
                h.setDoOutput(true);
                JSONObject body = new JSONObject().put("build", build(c)).put("os", "Android " + Build.VERSION.RELEASE).put("device", Build.MODEL).put("report", r);
                try (OutputStream o = h.getOutputStream()) {
                    o.write(body.toString().getBytes(StandardCharsets.UTF_8));
                }
                int code = h.getResponseCode();
                if (code >= 200 && code < 300) prefs(c).edit().putString("sent", r).remove("pending").apply();
                h.disconnect();
            } catch (Exception ignored) {
                // no internet: it waits for the next start
            }
        }).start();
    }
}
