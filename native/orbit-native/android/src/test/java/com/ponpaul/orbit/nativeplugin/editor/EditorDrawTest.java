package com.ponpaul.orbit.nativeplugin.editor;

import static org.junit.Assert.*;

import org.json.JSONObject;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;
import org.robolectric.annotation.GraphicsMode;

@RunWith(RobolectricTestRunner.class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = 34, qualifiers = "w1280dp-h800dp-land-mdpi")
public class EditorDrawTest {
    private static void near(double a, double b, double t) { assertTrue(a + " ≠ " + b, Math.abs(a - b) <= t); }

    @Test public void write() throws Exception {
        Rig r = new Rig("write", false, Rig.config(false));
        int n = r.count("stroke");
        r.draw(true, 100, 380, 200, 390, 300, 380);
        assertEquals(n + 1, r.count("stroke"));
        r.tap("Undo"); assertEquals(n, r.count("stroke"));
        r.tap("Redo"); assertEquals(n + 1, r.count("stroke"));
        // held still at the end: a line, then a box
        float[] a = r.s.pages.toScreen(r.s.page(), 80, 300), b = r.s.pages.toScreen(r.s.page(), 260, 304);
        int k = r.count("shape");
        r.touch(true, 700, a[0], a[1], b[0], b[1]);
        assertEquals("hold for a line", k + 1, r.count("shape"));
        float[] c = {a[0], a[1], b[0], a[1], b[0], a[1] + 90, a[0], a[1] + 90, a[0], a[1] + 3};
        r.touch(true, 700, c);
        assertEquals("rect", r.last("shape").data().optString("kind"));
        // each eraser way
        r.tap("Eraser");
        n = r.count("stroke");
        r.draw(true, 200, 370, 200, 400);
        assertEquals(n - 1, r.count("stroke"));
        r.tap("Undo");
        r.s.cfg.eraserMode = "partial";
        r.draw(true, 200, 370, 200, 400);
        assertEquals("two pieces", n + 1, r.count("stroke"));
        // tools that make things
        r.tap("Shapes");
        for (String[] s : Shapes.KINDS) { r.s.cfg.shape.put("kind", s[0]); k = r.count("shape"); r.draw(true, 330, 330, 420, 390); assertEquals(s[0], k + 1, r.count("shape")); }
        r.tap("Underline");
        for (String[] s : Shapes.UNDERLINES) { r.s.cfg.shape.put("underline", s[0]); k = r.count("shape"); r.draw(true, 60, 160, 260, 170); assertTrue(s[0], r.count("shape") > k); }
        r.tap("Study tape");
        r.draw(true, 60, 200, 260, 225);
        assertEquals("tape", r.last("shape").data().optString("kind"));
        r.draw(false, 100, 210, 100, 210);
        assertTrue("a finger peeks", r.last("shape").data().optBoolean("revealed"));
        r.tap("Cover everything on this page again");
        assertFalse(r.last("shape").data().optBoolean("revealed"));
        r.tap("Washi tape: decorate"); r.draw(true, 300, 200, 480, 210);
        assertEquals("washi", r.last("shape").data().optString("kind"));
        r.tap("Connector");
        int j = r.count("connector");
        float[] t4 = r.s.pages.toScreen(r.s.page(), 440, 250), t1 = r.s.pages.toScreen(r.s.page(), 100, 90);
        r.touch(false, 0, t4); r.touch(false, 0, t1);
        assertEquals(j + 1, r.count("connector"));
        r.tap("Ruler"); r.s.pages.ruler.turn(20);
        r.shot("all");
        r.tap("Ruler");
        r.tap("Laser pointer"); r.tap("Spotlight");
    }

    @Test public void select() throws Exception {
        Rig r = new Rig("sel", false, Rig.config(false));
        r.draw(true, 100, 380, 200, 395, 300, 380);
        EdObj ink = r.last("stroke");
        r.tap("Select");
        // touching any part of it is enough
        r.draw(true, 90, 372, 130, 372, 130, 392, 90, 392, 90, 373);
        assertTrue("" + r.s.pages.sel, r.s.pages.sel.contains(ink.id));
        r.s.pages.select(r.s.page(), java.util.Arrays.asList(ink.id)); r.settle();
        r.shot("ink");
        double x = ink.x;
        r.draw(true, 200, 388, 220, 380, 240, 370);
        near(x + 40, r.s.model.objs.get(ink.id).x, 3);
        // (that was near the bottom of the screen: the pages scrolled along)
        r.s.pages.goTo(0, false); r.settle();
        // turn it with the handle over the frame
        android.graphics.RectF b = r.s.pages.screenBox();
        float hy = b.top - 34, cx = b.centerX(), cy = b.centerY();
        r.touch(true, 0, cx, hy, cx + 60, cy - 60, cx + (cy - hy), cy);
        near(90, r.s.model.objs.get(ink.id).rot, 1.5);
        r.shot("turned");
        r.tap("Undo"); near(0, r.s.model.objs.get(ink.id).rot, 0.1);
        // a finger picks a box in any tool; every button of its bar
        r.tap("Pen");
        r.draw(false, 100, 350, 100, 350);
        assertEquals(java.util.Arrays.asList("s1"), r.s.pages.sel);
        r.shot("shape");
        r.s.selection.colour("#ff3b30"); assertEquals("#ff3b30", r.s.model.objs.get("s1").data().optString("stroke"));
        r.tap("Fill"); r.shot("shape-fill"); r.tap("No fill"); assertEquals("", r.s.model.objs.get("s1").data().optString("fill")); r.s.ui.closeAll(); r.settle();
        r.tap("Line"); r.tap("Dotted"); assertTrue(r.s.model.objs.get("s1").data().optBoolean("dotted")); r.s.ui.closeAll(); r.settle();
        r.tap("Opacity"); r.s.ui.closeAll(); r.settle();
        int n = r.count("shape");
        r.tap("Duplicate"); assertEquals(n + 1, r.count("shape"));
        r.tap("Copy"); r.tap("Cut"); assertEquals(n, r.count("shape"));
        r.s.clip.paste(null, 0, 0); r.settle(); assertEquals(n + 1, r.count("shape"));
        r.s.selection.more(r.s.bar, null); r.settle(); r.shot("more");
        r.tap("Rotate 90°"); near(90, r.last("shape").rot, 0.1);
        r.s.selection.more(r.s.bar, null); r.settle(); r.tap("Lock"); assertTrue(r.last("shape").locked);
        // text
        r.draw(false, 100, 140, 100, 140);
        assertEquals(java.util.Arrays.asList("t2"), r.s.pages.sel);
        r.shot("text");
        r.tap("Font"); r.shot("fonts"); r.tap("Font Serif"); assertEquals("serif", r.s.model.objs.get("t2").data().optString("font"));
        r.s.selectAll(); r.settle(); r.shot("all");
        r.s.selection.more(r.s.bar, null); r.settle(); r.shot("more-many");
        r.tap("Line up…"); r.tap("Left edges"); near(r.s.model.objs.get("t1").x, r.s.model.objs.get("t2").x, 0.5);
        r.s.selection.more(r.s.bar, null); r.settle(); r.tap("Group"); assertFalse(r.s.model.objs.get("t1").group().isEmpty());
        r.tap("Delete");
        assertEquals("only the locked one stays", 1, r.s.model.on("d1:p1").size());
        float[] q = r.s.pages.toScreen(r.s.page(), 300, 380);
        r.s.selection.heldAt(r.s.page(), 300, 380, null, q[0], q[1]); r.settle(); r.shot("page-menu");
    }

    @Test public void typing() throws Exception {
        Rig r = new Rig("type", false, Rig.config(false));
        r.tap("Text");
        float[] q = r.s.pages.toScreen(r.s.page(), 200, 330);
        r.touch(true, 0, q);
        assertTrue(r.s.typing.on());
        r.s.typing.type("Half-life ครึ่งชีวิต = 0.693/k"); r.settle();
        r.shot("bar");
        r.s.typing.selectForTest(0, 9); r.s.typing.styleForTest("bold"); r.tap("Text colour #ff3b30");
        r.tap("Bullet list"); r.tap("Done");
        EdObj t = r.last("text");
        assertEquals("• Half-life ครึ่งชีวิต = 0.693/k", t.data().optString("text"));
        r.shot("done");
        r.s.typing.start(r.s.page(), 0, 0, t); r.settle(); r.s.typing.selectForTest(2, 11); r.s.typing.styleForTest("bold"); r.tap("Text colour #ff3b30"); r.tap("Done");
        t = r.s.model.objs.get(t.id);
        assertTrue("part of it bold: " + t.data(), t.data().optJSONArray("spans") != null && t.data().optJSONArray("spans").getJSONObject(0).optBoolean("b"));
        r.shot("spans");
        // open it again: nothing changes by looking
        r.s.typing.start(r.s.page(), 0, 0, t); r.settle(); r.tap("Done");
        assertEquals(t.data().toString(), r.s.model.objs.get(t.id).data().toString());
        r.s.typing.start(r.s.page(), 0, 0, r.s.model.objs.get("t3")); r.settle(); r.shot("checklist"); r.tap("Done");
        assertTrue(r.s.model.objs.get("t3").data().optJSONArray("items").getJSONObject(0).optBoolean("done"));
        r.tap("Hand"); r.draw(false, 78, 241, 78, 241);
        assertTrue("ticked", r.s.model.objs.get("t3").data().optJSONArray("items").getJSONObject(1).optBoolean("done"));
    }

    @Test @Config(sdk = 34, qualifiers = "w390dp-h844dp-port-xhdpi") public void phoneAll() throws Exception {
        Rig r = new Rig("phone", false, Rig.config(false));
        r.tap("Pen"); r.shot("pen"); r.s.ui.closeAll(); r.settle();
        r.draw(false, 100, 350, 100, 350); r.shot("selected"); r.s.pages.clearSelection();
        r.tap("Text"); float[] q = r.s.pages.toScreen(r.s.page(), 90, 520); r.touch(true, 0, q); r.s.typing.type("Hello สวัสดี"); r.shot("typing"); r.tap("Done");
        r.tap("Pages"); r.shot("pages"); r.tap("Close pages");
        r.tap("More"); r.tap("Share or export…"); r.shot("export"); r.s.ui.closeAll(); r.settle();
        r.tap("Insert"); r.tap("Calculator"); r.shot("calc"); r.tap("Close calculator");
        r.s.bar.move("left"); r.shot("left");
    }
}
