package com.ponpaul.orbit.nativeplugin.editor;

import org.json.JSONObject;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;
import org.robolectric.annotation.GraphicsMode;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertTrue;

/** what the iPad guide lists, pressed through on the Android screen */
@RunWith(RobolectricTestRunner.class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = 34, qualifiers = "w1000dp-h1200dp-port-mdpi")
public class ParityTest {
    private static Rig rig(String tag) throws Exception { return new Rig(tag, false, Rig.config(false)); }
    private static void more(Rig r, String item) { r.tap("More"); r.tap(item); }

    @Test public void moveAround() throws Exception {
        Rig r = rig("par-move");
        r.tap("More"); r.shot("more"); r.s.ui.closeAll(); r.settle();
        r.tap("Fit page");
        r.s.openLink(new JSONObject("{pageId:'p3'}")); for (int i = 0; i < 8; i++) r.shot("go");
        assertEquals(2, r.s.pages.currentPage());
        r.tap("Back"); assertEquals("back", r.closed);
    }

    @Test public void pageMenu() throws Exception {
        Rig r = rig("par-page");
        more(r, "Flag page"); assertEquals("p1", r.cmd("page-flag").optString("pageId"));
        more(r, "Review this page later"); assertTrue(r.cmd("review-page") != null);
        more(r, "Flashcards from highlights"); assertTrue(r.cmd("cards-from-highlights") != null);
        more(r, "Copy page"); assertTrue(r.cmd("pages-copy") != null);
        more(r, "Duplicate page"); assertTrue(r.cmd("page-duplicate") != null);
        more(r, "Rotate page"); assertTrue(r.cmd("page-rotate") != null);
        more(r, "Move page down"); assertEquals(1, r.cmd("page-move").optInt("to"));
        more(r, "Delete page"); r.tap("Remove page"); assertTrue(r.cmd("page-delete") != null);
        more(r, "Make a handout"); r.shot("handout"); r.tap("2 slides, lines beside"); assertTrue(r.cmd("handout") != null);
        more(r, "Present"); r.shot("present"); r.s.back(); r.settle();
        more(r, "Version history…"); assertEquals("versions", r.closed);
    }

    @Test public void thingsOnThePage() throws Exception {
        Rig r = rig("par-things");
        r.tap("Insert"); r.tap("Task card"); r.shot("task");
        assertTrue(r.cmds.toString(), r.cmds.size() > 0); r.s.ui.closeAll(); r.settle();
        int n = r.cmds.size(), objs = r.s.model.objs.size();
        r.tap("Insert"); r.tap("Calendar");
        assertTrue("" + r.cmds, r.cmds.size() > n || r.s.model.objs.size() > objs);
        r.tap("Stickers & GIFs"); r.settle(); r.settle(); assertTrue(StickerPanel.open != null); assertTrue(r.cmd("stickers") != null || r.cmds.size() > n); r.s.ui.closeAll(); r.settle();
        // (as on the iPad: offered once there is a handwriting)
        r.s.cfg.raw.put("handwritings", new org.json.JSONArray().put(new org.json.JSONObject().put("id", "h").put("name", "Mine").put("isDefault", true)));
        r.s.pages.select(r.s.page(), java.util.Arrays.asList("t2")); r.settle();
        r.s.selection.more(r.s.bar, null); r.settle(); r.shot("more-text");
        r.tap("Turn into my handwriting"); assertTrue(r.cmds.toString(), r.cmd("handwrite") != null);
        r.s.ui.closeAll(); r.s.pages.clearSelection(); r.settle();
        r.draw(true, 100, 380, 200, 390, 300, 380);
        r.s.pages.select(r.s.page(), java.util.Arrays.asList(r.last("stroke").id)); r.settle();
        r.s.selection.more(r.s.bar, null); r.settle(); r.shot("more-ink"); r.tap("Flash card…"); r.shot("card");
    }

    @Test public void picture() throws Exception {
        JSONObject cfg = Rig.config(false);
        cfg.getJSONArray("objects").put(Rig.obj("i1", "image", 100, 520, 200, 140, new JSONObject("{fileId:'f1',naturalWidth:400,naturalHeight:280,opacity:1}")));
        Rig r = new Rig("par-pic", false, cfg);
        r.s.pages.select(r.s.page(), java.util.Arrays.asList("i1")); r.settle(); r.shot("bar");
        System.out.println("CHECK picture bar " + r.labels());
        r.s.selection.more(r.s.bar, null); r.settle(); r.shot("more");
        System.out.println("CHECK picture more " + r.labels());
    }

    @Test public void calculatorAndSound() throws Exception {
        Rig r = rig("par-calc");
        more(r, "Calculator");
        for (String k : new String[] {"7", "×", "6", "="}) r.tap(k);
        r.shot("sum");
        System.out.println("CHECK calc " + r.labels());
        r.tap("Put on page"); r.shot("put"); r.tap("Put answer on page"); r.settle(); assertTrue(r.s.model.objs.values().stream().anyMatch(o -> o.data().optString("text").contains("42")));
        System.out.println("CHECK put " + r.labels());
        r.s.ui.closeAll(); r.s.pages.clearSelection(); r.settle(); r.tap("▲"); r.tap("Close calculator");
        more(r, "Recordings…");
        r.s.applyExtras(new JSONObject("{recordings:[{id:'r1',title:'Lecture 8',startedAt:1766600000000,durationMs:3125000}]}")); r.settle(); r.shot("rec");
        r.tap("Delete recording"); r.shot("rec-delete"); System.out.println("CHECK rec " + r.labels());
        r.s.ui.closeAll(); r.settle();
        more(r, "Focus"); r.s.applyExtras(new JSONObject("{focus:{status:'idle',prefs:{focusMin:25},ambience:[],tasks:[]}}")); r.settle(); r.shot("focus");
        r.tap("Start"); assertEquals("start", r.cmd("focus").optString("action"));
    }

    @Test public void smallThings() throws Exception {
        Rig r = rig("par-small");
        more(r, "Around the pages"); r.tap("Dark theme"); r.tap("Black"); assertEquals("#000000", r.s.prefs.getString("desk-dark", ""));
        r.s.ui.closeAll(); r.settle();
        r.tap("Image"); r.shot("add-picture"); assertTrue(r.has("Camera") && r.has("Photos") && r.has("Files") && r.has("Remove background before adding"));
        r.s.ui.closeAll(); r.settle();
        r.tap("Rename Pharmacology L8"); r.shot("rename"); assertTrue(r.has("Rename")); r.s.ui.closeAll(); r.settle();
        more(r, "Export / Share…"); r.tap("Images (PNG)"); r.tap("PDF"); r.tap("Flattened"); r.tap("Writing, shapes, text and cards"); r.shot("export"); r.tap("Print");
        assertEquals("flatten", r.cmd("export").optString("mode")); assertEquals(false, r.cmd("export").optBoolean("annotations"));
        r.s.ui.closeAll(); r.settle();
    }
}
