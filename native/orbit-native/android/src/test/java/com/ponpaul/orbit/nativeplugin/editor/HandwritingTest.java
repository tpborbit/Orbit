package com.ponpaul.orbit.nativeplugin.editor;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.util.ArrayList;
import java.util.List;
import org.json.JSONArray;
import org.json.JSONObject;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;
import org.robolectric.annotation.GraphicsMode;

/** My handwriting: the ink while typing, the box becoming ink, and its words opened again. The answers in
 *  live-hand.json are the web app's own (src/features/handwriting/live.ts and place.ts with the test handwriting). */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 34, qualifiers = "w1280dp-h800dp-land-mdpi")
@GraphicsMode(GraphicsMode.Mode.NATIVE)
public class HandwritingTest {
    private static JSONObject fixture() throws Exception {
        try (InputStream in = HandwritingTest.class.getResourceAsStream("/live-hand.json")) {
            ByteArrayOutputStream o = new ByteArrayOutputStream();
            byte[] b = new byte[4096];
            for (int n; (n = in.read(b)) > 0; ) o.write(b, 0, n);
            return new JSONObject(o.toString("UTF-8"));
        }
    }
    private static Rig rig(String tag) throws Exception {
        JSONObject c = Rig.config(false);
        c.put("objects", new JSONArray());
        c.put("handwritings", new JSONArray().put(new JSONObject().put("id", "test-hand").put("name", "My handwriting").put("isDefault", true)));
        c.getJSONObject("tools").put("tool", "text");
        return new Rig(tag, false, c);
    }
    private static EdObj box(Rig r) throws Exception {
        String now = EdObj.isoNow();
        EdObj o = EdObj.from(new JSONObject().put("id", "box1").put("ownerId", "d1:p1").put("type", "text").put("x", 60).put("y", 330).put("width", 300).put("height", 40).put("rotation", 0).put("z", 1).put("locked", false)
            .put("data", new JSONObject("{variant:'text',text:'',fontSize:24,color:'#1d1d1f',fill:'',align:'left',bold:false,font:'sans'}")).put("createdAt", now).put("updatedAt", now));
        r.s.model.commit(java.util.Collections.singletonMap(o.id, o));
        return o;
    }
    private static void liveAnswer(Rig r, JSONObject fix) throws Exception {
        JSONObject asked = r.cmd("handwriteLive"), a = new JSONObject(fix.getJSONObject("answer").toString());
        a.put("session", asked.getString("session")).put("seq", asked.getInt("seq"));
        r.s.applyExtras(new JSONObject().put("handwritingLive", a));
        r.settle();
    }
    private static int strokes(Rig r) { return r.count("stroke"); }

    @Test public void typedAsInkThenOpenedAgain() throws Exception {
        JSONObject fix = fixture();
        String words = fix.getString("words");
        Rig r = rig("handwriting");
        r.s.hand.id("test-hand");
        EdObj box = box(r);
        r.s.typing.start(r.s.page(), 0, 0, box);
        r.settle();
        r.s.typing.type(words);
        r.settle();
        // (nothing answered within a second: the text box's own letters are shown)
        JSONObject c = r.cmd("handwriteLive");
        assertNotNull(c);
        assertEquals("test-hand", c.getString("handwritingId"));
        assertTrue(c.getJSONObject("box").getBoolean("wrap"));
        r.s.typing.type(words + " ");
        r.s.typing.type(words);
        r.settle();
        for (int i = 0; i < 3 && !r.s.typing.liveForTest().settled(); i++) liveAnswer(r, fix);
        assertTrue(r.s.typing.liveForTest().settled());
        assertTrue(r.s.typing.liveForTest().letters() > 20);
        assertEquals("nothing is written on the page while typing", 0, strokes(r));
        r.shot("typing");

        // the box closes: it becomes ink, asked for with the words kept
        r.s.typing.finish();
        JSONObject w = r.cmd("handwrite");
        assertEquals(words, w.getString("text"));
        assertEquals("box1", w.getJSONArray("replaceIds").getString(0));
        assertEquals(words, w.getJSONObject("typed").getJSONObject("d").getString("text"));
        assertTrue("the ink stays up until the page has its own", r.s.pages.waitingInk.contains("box1"));
        r.s.applyExtras(new JSONObject().put("added", fix.getJSONArray("added")).put("handwriting", w.getString("requestId")));
        r.s.applyExtras(new JSONObject().put("handwritten", new JSONObject().put("requestId", w.getString("requestId")).put("ok", true)));
        r.settle();
        int n = strokes(r);
        assertTrue(n > 20);
        assertNull(r.s.model.objs.get("box1"));
        assertTrue(r.s.pages.waitingInk.isEmpty());
        r.shot("written");

        // Text tool: a tap selects the words, a tap on them again types
        EdObj first = r.s.model.on("d1:p1").get(0);
        android.graphics.RectF b = first.pageBounds();
        List<String> ids = r.s.hand.at(r.s.page(), b.centerX(), b.centerY());
        assertNotNull(ids);
        assertEquals(n, r.s.model.on("d1:p1").stream().filter(o -> o.isStroke() && ids.contains(o.id)).count());
        int saved = r.saves.size();
        r.draw(false, b.centerX(), b.centerY(), b.centerX(), b.centerY());
        assertEquals(ids.size(), r.s.pages.sel.size());
        android.graphics.RectF all = null;
        for (String i : ids) { android.graphics.RectF q = r.s.model.objs.get(i).pageBounds(); if (all == null) all = new android.graphics.RectF(q); else all.union(q); }
        r.draw(false, all.centerX(), all.centerY(), all.centerX(), all.centerY());
        r.settle();
        assertTrue("its words are open", r.s.typing.on());
        assertEquals(words, r.s.typing.typedForTest());
        assertEquals(0, strokes(r));
        r.shot("opened");
        // closed unchanged: the very same ink, and nothing was saved meanwhile
        r.s.typing.finish();
        r.settle();
        assertEquals(n, strokes(r));
        assertEquals(saved, r.saves.size());
        assertTrue(r.s.model.objs.containsKey(first.id));

        // changed: written again in place of the old ink
        assertTrue(r.s.hand.open(ids));
        r.settle();
        r.s.typing.type(words + " ok");
        r.s.typing.finish();
        JSONObject again = r.cmd("handwrite");
        assertEquals(words + " ok", again.getString("text"));
        assertTrue(again.getJSONArray("replaceIds").length() > n);
        // not written: the ink as it was
        r.s.applyExtras(new JSONObject().put("handwritten", new JSONObject().put("requestId", again.getString("requestId")).put("ok", false)));
        r.settle();
        assertEquals(n, strokes(r));
        assertEquals(0, r.count("text"));
        assertFalse(r.s.hand.busy());
    }

    @Test public void withNoHandwritingItIsMadeFromHere() throws Exception {
        JSONObject c = Rig.config(false);
        c.getJSONObject("tools").put("tool", "text");
        Rig r = new Rig("handwriting-none", false, c);
        r.tap("Text");
        r.tap("Make my handwriting…");
        assertEquals("go:/settings?section=handwriting&new=1", r.closed);
    }

    @Test public void theTextPanelRow() throws Exception {
        Rig r = rig("handwriting-panel");
        r.tap("Text");
        r.shot("panel");
        assertTrue(r.has("My handwriting"));
        r.tap("My handwriting");
        assertEquals("test-hand", r.s.hand.id());
        r.tap("My handwriting ›");
        r.shot("settings");
        assertTrue(r.has("Edit letters…"));
        r.tap("Edit letters…");
        assertEquals("go:/settings?section=handwriting&hw=test-hand", r.closed);
    }
}
