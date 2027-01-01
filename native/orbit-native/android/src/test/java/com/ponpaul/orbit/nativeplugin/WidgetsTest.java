package com.ponpaul.orbit.nativeplugin;

import static org.junit.Assert.*;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Color;
import android.view.View;
import android.widget.FrameLayout;

import org.json.JSONArray;
import org.json.JSONObject;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.RuntimeEnvironment;
import org.robolectric.annotation.Config;

import java.io.File;
import java.io.FileOutputStream;

@RunWith(RobolectricTestRunner.class)
@Config(sdk = 34, qualifiers = "w411dp-h891dp-xhdpi")
public class WidgetsTest {
    private static JSONObject o(Object... kv) throws Exception {
        JSONObject j = new JSONObject();
        for (int i = 0; i < kv.length; i += 2) j.put((String) kv[i], kv[i + 1]);
        return j;
    }

    private static JSONArray a(Object... v) {
        JSONArray j = new JSONArray();
        for (Object x : v) j.put(x);
        return j;
    }

    /** a day with a bit of everything */
    static String snapshot(long now, String status) throws Exception {
        String d = OrbitWidgetStore.day(now);
        JSONObject minutes = new JSONObject();
        for (int i = 0; i < 12; i++) minutes.put(OrbitWidgetStore.add(d, -i), 30 + (i * 37) % 120);
        return o("day", d,
            "look", o("paper", true, "night", false, "accent", "#a85636", "accentDark", "#d9805c", "tabs", a("#b9c7cb", "#4a3b30", "#c9b08a", "#e7c9cb", "#e0d8cb")),
            "tasks", a(o("id", "t1", "title", "Read chapter 4", "due", d, "time", "14:00", "done", false, "doneDay", "", "exam", "x1"),
                o("id", "t2", "title", "Pharmacology flashcards", "due", OrbitWidgetStore.add(d, -1), "time", "", "done", false, "doneDay", "", "exam", ""),
                o("id", "t3", "title", "Lab report", "due", d, "time", "", "done", true, "doneDay", d, "exam", "x1")),
            "events", a(o("id", "e", "title", "Medicinal chemistry", "place", "Room 302", "color", "#3a7bd5", "start", now + 3_600_000, "end", now + 9_000_000, "allDay", false)),
            "exams", a(o("id", "x1", "title", "Pharmacology", "due", OrbitWidgetStore.add(d, 9), "time", "09:00", "studied", 3, "planned", 8),
                o("id", "x2", "title", "Organic chemistry", "due", OrbitWidgetStore.add(d, 20), "time", "", "studied", 0, "planned", 0)),
            "decks", a(o("name", "Antibiotics", "due", 14), o("name", "Thai law", "due", 6)),
            "hasCards", true, "cardsDone", 12, "week", a(20, 8, 15, 4, 0, 11, 7),
            "docs", a(o("id", "n1", "title", "Pharmacology notes", "updated", d, "page", 3, "pages", 12), o("id", "n2", "title", "Biochemistry", "updated", d, "page", 1, "pages", 4)),
            "focus", o("status", status, "mode", "focus", "note", status.equals("idle") ? "" : "Read chapter 4", "planned", 1_500_000, "before", status.equals("paused") ? 400_000 : 0, "since", status.equals("running") ? now - 400_000 : 0, "minutes", 25, "noLimit", false, "notify", true, "sound", true),
            "minutes", minutes,
            "sessions", a(o("id", "s", "title", "Read chapter 4", "day", d, "minutes", 25, "start", now - 7_200_000)),
            "subjects", a(o("name", "Pharmacology", "minutes", 210), o("name", "Chemistry", "minutes", 95)),
            "subjectsWeek", OrbitWidgetStore.monday(d)).toString();
    }

    private static View view(Context c, String kind, int w, int h, long now) {
        float dp = c.getResources().getDisplayMetrics().density;
        FrameLayout host = new FrameLayout(c);
        View v = OrbitWidgets.draw(c, kind, w, h, now).apply(c, host);
        host.addView(v);
        int ws = View.MeasureSpec.makeMeasureSpec(Math.round(w * dp), View.MeasureSpec.EXACTLY), hs = View.MeasureSpec.makeMeasureSpec(Math.round(h * dp), View.MeasureSpec.EXACTLY);
        host.measure(ws, hs);
        host.layout(0, 0, host.getMeasuredWidth(), host.getMeasuredHeight());
        return host;
    }

    /** the widgets side by side in one picture */
    private static void sheet(Context c, String name, long now, int w, int h) throws Exception {
        float dp = c.getResources().getDisplayMetrics().density;
        int cw = Math.round(w * dp), ch = Math.round(h * dp), gap = 24;
        Bitmap b = Bitmap.createBitmap(4 * (cw + gap) + gap, 2 * (ch + gap) + gap, Bitmap.Config.ARGB_8888);
        Canvas cv = new Canvas(b);
        cv.drawColor(Color.rgb(120, 130, 140));
        for (int i = 0; i < OrbitWidgets.KINDS.length; i++) {
            cv.save();
            cv.translate(gap + (i % 4) * (cw + gap), gap + (i / 4) * (ch + gap));
            view(c, OrbitWidgets.KINDS[i], w, h, now).draw(cv);
            cv.restore();
        }
        File d = new File(System.getProperty("orbit.shots"));
        d.mkdirs();
        try (FileOutputStream out = new FileOutputStream(new File(d, "widgets-" + name + ".png"))) {
            b.compress(Bitmap.CompressFormat.PNG, 100, out);
        }
    }

    private static final long NOON = new java.util.GregorianCalendar(2027, 0, 6, 12, 0).getTimeInMillis();

    @Test public void everyWidgetDrawsEmptyAndFilled() throws Exception {
        Context c = RuntimeEnvironment.getApplication();
        sheet(c, "empty", NOON, 170, 170);
        OrbitWidgetStore.write(c, snapshot(NOON, "idle"));
        sheet(c, "small", NOON, 170, 170);
        sheet(c, "medium", NOON, 340, 170);
        sheet(c, "large", NOON, 340, 380);
        OrbitWidgetStore.write(c, snapshot(NOON, "paused"));
        sheet(c, "paused", NOON, 340, 380);
    }

    @Test @Config(sdk = 34, qualifiers = "w411dp-h891dp-night-xhdpi") public void inTheDark() throws Exception {
        Context c = RuntimeEnvironment.getApplication();
        OrbitWidgetStore.write(c, snapshot(NOON, "running"));
        sheet(c, "dark", NOON, 340, 380);
    }

    @Test public void aTickAndTheTimerShowAtOnceAndWaitForTheApp() throws Exception {
        Context c = RuntimeEnvironment.getApplication();
        OrbitWidgetStore.write(c, snapshot(NOON, "idle"));
        OrbitWidgetAct.press(c, "tick", "t1", 1, NOON);
        OrbitWidgetAct.press(c, "start", "", 50, NOON);
        JSONObject s = OrbitWidgetStore.read(c, NOON + 60_000);
        assertTrue(s.getJSONArray("tasks").getJSONObject(0).getBoolean("done"));
        assertEquals(4, s.getJSONArray("exams").getJSONObject(0).getInt("studied"));
        assertEquals("running", s.getJSONObject("focus").getString("status"));
        assertEquals(49 * 60_000, OrbitWidgetStore.left(s.getJSONObject("focus"), NOON + 60_000));
        assertEquals(2, OrbitWidgetStore.actions(c).length());
        // it ran out: counted
        s = OrbitWidgetStore.read(c, NOON + 51 * 60_000);
        assertEquals("idle", s.getJSONObject("focus").getString("status"));
        assertEquals(30 + 50, s.getJSONObject("minutes").getDouble(OrbitWidgetStore.day(NOON)), 0.01);
        java.util.Set<String> ids = new java.util.HashSet<>();
        for (int i = 0; i < 2; i++) ids.add(OrbitWidgetStore.actions(c).getJSONObject(i).getString("id"));
        OrbitWidgetStore.finished(c, ids);
        assertEquals(0, OrbitWidgetStore.actions(c).length());
    }
}
