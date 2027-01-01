package com.ponpaul.orbit.nativeplugin.editor;

import android.graphics.RectF;
import android.view.MotionEvent;
import android.view.View;
import java.util.ArrayList;
import java.util.List;
import org.json.JSONArray;
import org.json.JSONObject;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;
import org.robolectric.annotation.GraphicsMode;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

/** the walkthrough inside a notebook: every tour is gone through with Next, and by really tapping */
@RunWith(RobolectricTestRunner.class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = 34, qualifiers = "w800dp-h1280dp-port-mdpi")
public class WalkTest {
    private static Rig rig(String tag, boolean dark, boolean thai) throws Exception {
        Walk.pretendThai = thai;
        return new Rig(tag, dark, Rig.config(dark));
    }
    private static void wait(Rig r, int n) { for (int i = 0; i < n; i++) r.settle(); }

    /** Next all the way: says which steps had their light on and which were passed by */
    private static String go(Rig r, String tour, boolean shots) throws Exception {
        Walk w = Walk.start(r.s, tour, 0, 0, "", false);
        List<String> seen = new ArrayList<>(), dark = new ArrayList<>();
        for (int guard = 0; guard < 80 && r.s.walk == w; guard++) {
            wait(r, 1);
            if (r.s.walk != w) break;
            String id = w.step().id;
            if (seen.contains(id)) { wait(r, 3); if (r.s.walk == w && w.step().id.equals(id)) w.tappedNext(); continue; }
            seen.add(id);
            if (shots) r.shot(tour + "-" + String.format("%02d", seen.size()) + "-" + id);
            if (!w.step().plain && !w.lit.contains(id)) dark.add(id);
            w.tappedNext();
        }
        assertNull("the tour " + tour + " ends", r.s.walk);
        String out = tour + " lit " + w.lit + " passed " + w.passed + " unlit " + dark;
        System.out.println("WALK " + r.tag + " " + out);
        assertTrue(tour + " never showed a card about something unseen: " + dark, dark.isEmpty());
        // (the main tour ends by closing the notebook: the web app goes on from there)
        if (tour.equals("main")) assertEquals("back", r.closed);
        else assertEquals("done", r.cmd("walk").optString("event"));
        return w.passed.toString();
    }

    @Test public void tabletTours() throws Exception {
        for (String t : new String[] {"main", "editor", "pens", "tools", "tape", "handwrite", "notefocus", "calculator"}) go(rig("walk-tab", false, false), t, true);
    }

    @Test @Config(qualifiers = "w390dp-h844dp-port-mdpi")
    public void phoneTours() throws Exception {
        for (String t : new String[] {"main", "editor", "pens", "tools", "tape", "handwrite", "notefocus", "calculator"}) go(rig("walk-phone", false, false), t, true);
    }

    @Test @Config(qualifiers = "w390dp-h844dp-port-xhdpi")
    public void thaiDarkPhone() throws Exception {
        Rig r = rig("walk-th", true, true);
        Walk w = Walk.start(r.s, "editor", 0, 0, "", false);
        wait(r, 1); r.shot("1");
        w.tappedNext(); wait(r, 1); r.shot("2");
        w.tappedNext(); wait(r, 1); r.shot("3");
        Walk.pretendThai = null;
    }

    private static void tapAt(Rig r, float x, float y) {
        View d = r.a.getWindow().getDecorView();
        int[] o = new int[2];
        r.s.getLocationInWindow(o);
        long t = android.os.SystemClock.uptimeMillis();
        for (int a : new int[] {MotionEvent.ACTION_DOWN, MotionEvent.ACTION_UP}) {
            MotionEvent e = MotionEvent.obtain(t, t + (a == MotionEvent.ACTION_UP ? 40 : 0), a, x + o[0], y + o[1], 0);
            d.dispatchTouchEvent(e);
            e.recycle();
        }
        r.settle();
    }
    private static void tapOn(Rig r, View v) {
        RectF b = r.s.walk.rect(v);
        tapAt(r, b.centerX(), b.centerY());
    }

    /** "Your turn": the lit button works, the dark doesn't, and Back leaves the tour */
    @Test public void theRealButtons() throws Exception {
        Rig r = rig("walk-tap", false, false);
        Walk w = Walk.start(r.s, "editor", 0, 0, "", false);
        wait(r, 2);
        assertEquals("ed-pen", w.step().id);
        // tapped in the dark: nothing happens to the notebook
        View high = r.s.bar.findViewWithTag("highlighter");
        tapOn(r, high);
        assertEquals("fountain", r.s.pages.tool);
        // the lit pen, again: its panel, and on to the next step
        tapOn(r, r.s.bar.findViewWithTag("pen"));
        wait(r, 2);
        assertEquals("ed-types", w.step().id);
        // something to read: only the card answers
        tapOn(r, r.find(w, "walk-next"));
        wait(r, 1);
        assertEquals("ed-colour", w.step().id);
        tapOn(r, r.find(w, "walk-next"));
        wait(r, 2);
        assertEquals("ed-high", w.step().id);
        tapOn(r, r.s.bar.findViewWithTag("highlighter"));
        wait(r, 2);
        assertEquals("highlighter", r.s.pages.tool);
        assertEquals("ed-erase", w.step().id);
        r.s.back();
        r.settle();
        assertNull(r.s.walk);
        assertNull("the notebook stays open", r.closed);
        assertEquals("left", r.cmd("walk").optString("event"));
    }

    @Test public void writingInTheMainTour() throws Exception {
        Rig r = rig("walk-main", false, false);
        Walk w = Walk.start(r.s, "main", 4, 14, "", false);
        wait(r, 2);
        assertEquals("write", w.step().id);
        r.draw(true, 100, 500, 200, 520, 300, 500);
        wait(r, 3);
        assertEquals("undo", w.step().id);
        r.s.undo();
        r.s.redo(); r.s.undo();
        wait(r, 3);
        assertEquals("back", w.step().id);
        r.shot("back");
        tapOn(r, w.view("Back"));
        assertEquals("back", r.closed);
        assertNull(r.s.walk);
    }

    /** ⋯ › Show me how, the practice notebook, the offer to someone new, and the way back afterwards */
    @Test public void offeredAndPicked() throws Exception {
        Rig r = rig("walk-menu", false, false);
        r.tap("More");
        r.tap("Show me how");
        r.shot("menu");
        r.tap("All pen settings");
        assertEquals("practice", r.cmd("walk").optString("event"));
        assertEquals("d1", r.cmd("walk").optString("back"));
        r.tap("More"); r.tap("Show me how"); r.tap("Writing");
        assertEquals("start", r.cmd("walk").optString("event"));
        // the web app says who this is, then offers the writing tour
        r.s.applyExtras(new JSONObject().put("walk", new JSONObject().put("fresh", true).put("offered", new JSONArray()).put("seen", new JSONArray())));
        wait(r, 3);
        assertNotNull(r.s.walkOffer);
        assertEquals("offered", r.cmd("walk").optString("event"));
        r.shot("offer");
        r.tap("No thanks");
        assertNull(r.s.walkOffer);
        // a tour started from another notebook goes back there at the end
        r.s.applyExtras(new JSONObject().put("walk", new JSONObject().put("run", "calculator").put("back", "d2")));
        wait(r, 1);
        assertNotNull(r.s.walk);
        r.s.walk.leave();
        r.settle();
        assertEquals("open:d2", r.closed);
    }
}
