package com.ponpaul.orbit.nativeplugin.editor;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;

import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.TimeUnit;
import org.json.JSONArray;
import org.json.JSONObject;
import org.junit.After;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;
import org.robolectric.annotation.GraphicsMode;
import org.robolectric.shadows.ShadowLooper;

/** Write to text, writing into a text box, Convert to text. The reader is stood in for (there is none here). */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 34, qualifiers = "w1280dp-h800dp-land-mdpi")
@GraphicsMode(GraphicsMode.Mode.NATIVE)
public class WriteTextTest {
    private static String says = "Hello";
    private final List<String> asked = new ArrayList<>();

    @After public void over() { HandRead.pretend = null; says = "Hello"; }

    private Rig rig(String tag) throws Exception {
        JSONObject c = Rig.config(false);
        c.put("objects", new JSONArray());
        HandRead.pretend = (lang, lines) -> { asked.add(lang); return says; };
        Rig r = new Rig(tag, false, c);
        r.s.setTool("fountain");
        r.settle();
        return r;
    }
    /** a few pen strokes like a short word, its top left at x, y */
    private static void word(Rig r, double x, double y) {
        for (int i = 0; i < 4; i++) r.draw(true, x + i * 22, y + 30, x + i * 22 + 8, y, x + i * 22 + 16, y + 30);
    }
    private static void wait(Rig r) { ShadowLooper.idleMainLooper(1600, TimeUnit.MILLISECONDS); r.settle(); }

    private static boolean says(android.view.View v, String text) {
        if (v instanceof android.widget.TextView && text.contentEquals(((android.widget.TextView) v).getText())) return true;
        if (v instanceof android.view.ViewGroup) for (int i = 0; i < ((android.view.ViewGroup) v).getChildCount(); i++) if (says(((android.view.ViewGroup) v).getChildAt(i), text)) return true;
        return false;
    }

    @Test public void thePenWritesTypedText() throws Exception {
        Rig r = rig("wtt");
        WriteText.set(r.s.getContext(), true);
        r.s.rebuild();
        r.settle();
        assertTrue(r.labels().toString(), r.labels().stream().anyMatch(l -> l.startsWith("Pen: Write to text")));
        word(r, 100, 200);
        wait(r);
        assertEquals(0, r.count("stroke"));
        EdObj t = r.last("text");
        assertNotNull(t);
        assertEquals("Hello", t.data().getString("text"));
        assertTrue("about the writing's size: " + t.data().optDouble("fontSize"), t.data().optDouble("fontSize") > 24 && t.data().optDouble("fontSize") < 60);
        assertEquals(100 - TextDraw.pad("text"), t.x, 6);
        r.shot("converted");
        r.tap("Undo");
        assertEquals(0, r.count("text"));
        assertEquals(4, r.count("stroke"));

        // not read (no reader yet and no internet): the ink stays and it says why
        says = null;
        word(r, 100, 300);
        wait(r);
        assertEquals(8, r.count("stroke"));
        assertTrue(says(r.s, HandRead.OFFLINE));
    }

    @Test public void writingIntoASelectedBox() throws Exception {
        Rig r = rig("wtt-into");
        String now = EdObj.isoNow();
        EdObj box = EdObj.from(new JSONObject().put("id", "box1").put("ownerId", "d1:p1").put("type", "text").put("x", 60).put("y", 200).put("width", 420).put("height", 60).put("rotation", 0).put("z", 1).put("locked", false)
            .put("data", new JSONObject("{variant:'text',text:'Take one daily',fontSize:32,color:'#1d1d1f',fill:'',align:'left',bold:false,font:'sans',spans:[{s:9,e:14,b:true}]}")).put("createdAt", now).put("updatedAt", now));
        r.s.model.commit(java.util.Collections.singletonMap(box.id, box));
        r.settle();
        r.draw(false, 200, 215, 200, 215);
        assertEquals(1, r.s.pages.sel.size());
        // written past the words, on the same line
        says = "now";
        r.draw(true, 330, 240, 340, 215, 350, 240, 360, 215);
        assertEquals("still selected while writing", 1, r.s.pages.sel.size());
        r.shot("writing");
        wait(r);
        assertEquals("Take one daily now", r.s.model.objs.get("box1").data().getString("text"));
        assertEquals(0, r.count("stroke"));
        r.shot("added");
        // below the words: a new line
        says = "again";
        r.draw(true, 70, 262, 80, 250, 90, 262, 100, 250);
        wait(r);
        assertEquals("Take one daily now\nagain", r.s.model.objs.get("box1").data().getString("text"));
        // a zig-zag over the first word takes it out, and the bold part moves with its letters
        double y = 218;
        r.draw(true, 66, y, 100, y + 3, 68, y + 6, 104, y + 8, 70, y + 10, 106, y + 12, 72, y + 14);
        wait(r);
        JSONObject d = r.s.model.objs.get("box1").data();
        assertEquals("one daily now\nagain", d.getString("text"));
        assertEquals(4, d.getJSONArray("spans").getJSONObject(0).getInt("s"));
        assertEquals(0, r.count("stroke"));
    }

    @Test public void lassoConvertsInPlace() throws Exception {
        Rig r = rig("wtt-lasso");
        word(r, 100, 200);
        wait(r);
        assertEquals("an ordinary pen leaves ink alone", 4, r.count("stroke"));
        says = "ยาลดความดัน";
        List<String> ids = new ArrayList<>();
        for (EdObj o : r.s.model.on("d1:p1")) ids.add(o.id);
        r.s.pages.select(r.s.page(), ids);
        r.s.writeText.convert(new ArrayList<>(r.s.model.on("d1:p1")));
        r.settle();
        assertEquals(0, r.count("stroke"));
        assertEquals(says, r.last("text").data().getString("text"));
        r.shot("thai");
    }

    @Test public void thePenPanel() throws Exception {
        Rig r = rig("wtt-panel");
        r.s.bar.tap("pen", r.find(r.s.bar, "Pen: Fountain pen"));
        r.settle();
        r.shot("panel");
        r.tap("Write to text");
        assertTrue(WriteText.on(r.s.getContext()));
        assertEquals("ballpoint", r.s.cfg.penType);
    }

    /** Settings › Pencil & touch writes this same key (devicePrefs): the editor starts from it and changes it */
    @Test public void pressureIsOneSetting() throws Exception {
        org.robolectric.RuntimeEnvironment.getApplication().getSharedPreferences("orbit", 0).edit().putString("orbit-pencil-pressure", "firm").apply();
        Rig r = rig("pressure");
        assertEquals(NotebookView.gain("firm"), r.s.pages.pressureGain, 0.0001);
        new BarSettings(r.s, r.s.bar).open(r.s.bar);
        r.settle();
        r.shot("panel");
        assertTrue(says(r.s, "S Pen pressure"));
        r.tap("Soft");
        assertEquals("soft", r.s.prefs.getString("orbit-pencil-pressure", ""));
        assertEquals(NotebookView.gain("soft"), r.s.pages.pressureGain, 0.0001);
    }

    @Test public void searchFindsWordsInPicturesAndInk() throws Exception {
        Rig r = rig("wtt-search");
        PictureText.pretend = (b, done) -> done.accept(java.util.Collections.singletonList(new PictureText.Line("Warfarin dose", new android.graphics.RectF())));
        try {
            String now = EdObj.isoNow();
            EdObj pic = EdObj.from(new JSONObject().put("id", "pic1").put("ownerId", "d1:p1").put("type", "image").put("x", 60).put("y", 60).put("width", 200).put("height", 120).put("rotation", 0).put("z", 1).put("locked", false)
                .put("data", new JSONObject().put("fileId", "f1")).put("createdAt", now).put("updatedAt", now));
            r.s.model.commit(java.util.Collections.singletonMap(pic.id, pic));
            word(r, 100, 300);
            wait(r);
            says = "ยาลดความดัน";
            SearchPanel sp = new SearchPanel(r.s);
            sp.open();
            r.settle();
            r.tap("All");
            sp.typeForTest("warfarin");
            wait(r);
            r.tap("Search my handwriting too");
            android.graphics.Bitmap b = android.graphics.Bitmap.createBitmap(4, 4, android.graphics.Bitmap.Config.ARGB_8888);
            java.io.ByteArrayOutputStream o = new java.io.ByteArrayOutputStream();
            b.compress(android.graphics.Bitmap.CompressFormat.PNG, 100, o);
            r.s.applyExtras(new JSONObject().put("imageFile", new JSONObject().put("fileId", "f1").put("b64", android.util.Base64.encodeToString(o.toByteArray(), 0))));
            wait(r);
            r.shot("found");
            assertTrue("both languages are tried", asked.contains("th-TH") && asked.contains("en-US"));
            assertTrue(says(r.s, "Warfarin dose"));
            assertTrue(says(r.s, "Picture · page 1"));
        } finally {
            PictureText.pretend = null;
        }
    }

    /** Settings › Toolbar & bars writes these options; the notebook's bars take them */
    @Test public void eachBarPartsOwnColour() throws Exception {
        JSONObject c = Rig.config(false);
        c.getJSONObject("tools").put("options", new JSONObject("{tabMode:'paper',barItems:{'bar:pages':{bg:'#ff0000'},'tab:d2':{bg:'#00ff00'}}}"));
        Rig r = new Rig("bar-parts", false, c);
        assertEquals(Chrome.alpha(0xffff0000, 0.95), r.s.chrome.headerFill("bar:pages"));
        assertEquals(Chrome.alpha(0xff00ff00, 0.94), r.s.chrome.tabFill(false, "d2", 1));
        assertFalse(r.s.chrome.headerFill("bar:pages") == r.s.chrome.headerFill("bar:view"));
        r.shot("painted");
    }

    @Test public void scratchShape() throws Exception {
        EdObj zig = dense(0, 0, 30, 3, 2, 6, 32, 9, 4, 12, 34, 15), line = dense(0, 0, 10, 0, 20, 1, 30, 0, 40, 1, 50, 0);
        assertTrue(WriteText.isScratch(zig, 1));
        assertFalse(WriteText.isScratch(line, 1));
    }
    /** as a pen gives it: a point every half point */
    private static EdObj dense(double... xy) throws Exception {
        List<Double> l = new ArrayList<>();
        for (int i = 0; i + 3 < xy.length; i += 2) {
            int n = (int) Math.ceil(Math.hypot(xy[i + 2] - xy[i], xy[i + 3] - xy[i + 1]) * 2);
            for (int k = 0; k < n; k++) { l.add(xy[i] + (xy[i + 2] - xy[i]) * k / n); l.add(xy[i + 1] + (xy[i + 3] - xy[i + 1]) * k / n); }
        }
        double[] d = new double[l.size()];
        for (int i = 0; i < d.length; i++) d[i] = l.get(i);
        return stroke(d);
    }
    private static EdObj stroke(double... xy) throws Exception {
        JSONArray p = new JSONArray();
        for (int i = 0; i + 1 < xy.length; i += 2) p.put(xy[i]).put(xy[i + 1]).put(0.5);
        return EdObj.from(new JSONObject().put("id", "s").put("ownerId", "d1:p1").put("type", "stroke").put("x", 0).put("y", 0).put("width", 50).put("height", 20).put("data", new JSONObject().put("points", p).put("tool", "fountain").put("size", 2).put("color", "#000000")));
    }
}
