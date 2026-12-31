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
public class EditorPanelsTest {
    private static void near(double a, double b, double t) { assertTrue(a + " ≠ " + b, Math.abs(a - b) <= t); }

    @Test public void pages() throws Exception {
        Rig r = new Rig("pages", false, Rig.config(false));
        r.tap("Pages"); r.shot("side");
        r.tap("Choose pages"); r.s.pagesPanel.selectForTest(); r.shot("choose");
        r.tap("Copy pages"); assertEquals(1, r.cmd("pages-copy").optJSONArray("pageIds").length());
        r.tap("All pages"); r.shot("grid");
        r.tap("Add pages"); r.shot("add"); r.tap("Cornell paper"); r.tap("More pages"); r.tap("Add");
        assertEquals("cornell", r.cmd("page-add").optString("template")); assertEquals(2, r.cmd("page-add").optInt("count"));
        r.tap("This page"); r.shot("page-menu"); r.tap("Change template"); r.shot("paper"); r.tap("Grid paper"); assertEquals("grid", r.cmd("page-template").optString("template"));
        r.tap("Close pages");
        assertNull(r.s.pagesPanel);
        r.tap("Next page"); for (int i = 0; i < 6; i++) r.shot("next"); assertEquals(1, r.s.pages.currentPage());
    }

    /** the line being typed stays above the keyboard (a foldable: little room) */
    @Test @Config(qualifiers = "w840dp-h700dp-land-mdpi") public void keyboard() throws Exception {
        for (boolean up : new boolean[]{false, true}) {
            Rig r = new Rig("keys" + up, false, Rig.config(false));
            // (the keyboard may be up already, or come after the box)
            if (up) { r.s.imeBottom = 330; r.s.layoutBars(); }
            r.s.setTool("text"); r.s.typing.start(r.s.page(), 90, 420, null); r.s.typing.type("Typing on Android"); r.settle();
            if (!up) { r.s.imeBottom = 330; r.s.layoutBars(); r.s.typing.keyboard(330); r.settle(); r.settle(); }
            float y = r.s.pages.toScreen(r.s.page(), 90, 440)[1];
            r.shot("typing");
            System.out.println("CHECK typing at " + y);
            assertTrue("behind the keyboard: " + y, y < 700 - 330 - 50);
            assertTrue("behind the bars: " + y, y > 60);
        }
    }

    /** Study with me over the notebook: a card with its buttons, chosen in the Focus panel */
    @Test public void video() throws Exception {
        Rig r = new Rig("video", false, Rig.config(false));
        String f = "{focus:{status:'idle',prefs:{focusMin:25},ambience:[],videos:[{id:'v1',title:'Study with me 2 h'},{id:'v2',title:'Rain and piano'}],study:";
        r.s.applyExtras(new JSONObject(f + "null}}"));
        r.tap("More"); r.tap("Focus"); r.shot("panel"); r.tap("Choose a video"); r.tap("Rain and piano");
        assertEquals("v2", r.cmd("focus").optString("videoId")); r.s.ui.closeAll(); r.settle();
        r.s.applyExtras(new JSONObject(f + "{id:'v2',yt:'aaaaaaaaaaa',title:'Rain and piano',size:'m',hasNext:true,origin:'https://localhost'}}}")); r.settle();
        assertTrue(r.has("Next video")); r.shot("card");
        r.tap("Player size L"); assertEquals("l", r.cmd("focus").optString("size"));
        r.s.applyExtras(new JSONObject(f + "{id:'v2',yt:'aaaaaaaaaaa',title:'Rain and piano',size:'l',collapsed:true,origin:'https://localhost'}}}")); r.settle(); r.shot("folded");
        r.tap("Close player"); assertEquals("video-close", r.cmd("focus").optString("action"));
        r.s.applyExtras(new JSONObject(f + "null}}")); r.settle(); assertFalse(r.s.study.on());
    }

    @Test public void menus() throws Exception {
        Rig r = new Rig("menu", false, Rig.config(false));
        r.tap("More"); r.shot("more"); r.tap("Export / Share…"); r.shot("export"); r.tap("Samut file"); r.tap("Share / Save");
        assertEquals("orbit", r.cmd("export").optString("format")); r.s.ui.closeAll(); r.settle();
        r.tap("Search"); r.s.search.typeForTest("select"); r.settle();
        r.s.applyExtras(new JSONObject("{search:{q:'select',hits:[{pageId:'p2',snippet:'…selective blockers…',rects:[{x:100,y:100,width:60,height:14}]}]}}")); r.shot("search"); r.tap("Next result"); r.tap("Next result"); r.tap("Close search");
        r.tap("More"); r.tap("Layers…"); r.tap("New layer"); r.shot("layers"); r.tap("Hide Layer 1"); r.shot("layer-hidden"); assertEquals(0, r.s.model.on("d1:p1").size()); r.tap("Show Layer 1"); r.tap("Close");
        r.tap("More"); r.tap("Recordings…"); r.s.applyExtras(new JSONObject("{recordings:[{id:'r1',title:'Lecture 8',startedAt:1766600000000,durationMs:3125000}]}")); r.shot("recordings"); r.tap("What was said");
        r.s.applyExtras(new JSONObject("{transcript:{id:'r1',state:'done',lang:'',lines:[{t:0,text:'Today: beta blockers'},{t:9000,text:'ยากลุ่มนี้ลดอัตราการเต้นของหัวใจ'}]}}")); r.shot("transcript"); r.tap("Transcript options"); r.shot("transcript-menu"); r.tap("Put on page"); assertTrue(r.s.model.objs.values().stream().anyMatch(o -> o.data().optString("text").startsWith("Today: beta blockers"))); r.s.pages.clearSelection(); r.settle(); r.settle();
        r.s.applyExtras(new JSONObject("{playback:{id:'r1',startedAt:1766600000000,durationMs:3125000,at:61000,playing:true,rate:1}}")); r.shot("playback"); r.tap("Stop playing");
        r.tap("More"); r.shot("study"); r.tap("Hide a colour"); r.tap("Hide #1b5fc1"); r.shot("hidden"); r.s.ui.closeAll(); r.settle();
        r.tap("More"); r.tap("Show all colours");
        r.s.applyExtras(new JSONObject("{focus:{label:'Focus',mode:'focus',status:'running',remainingMs:1200000,plannedMs:1500000,elapsedMs:300000,at:" + System.currentTimeMillis() + ",prefs:{focusMin:25},tasks:[{id:'x',title:'Read chapter 4'}],ambience:[]}}"));
        r.tap("More"); r.tap("Focus"); r.shot("focus"); r.s.ui.closeAll(); r.settle();
        r.s.applyExtras(new JSONObject("{focus:{status:'idle'}}"));
        r.tap("More"); r.tap("Invert colours"); r.shot("invert"); assertTrue(r.cmd("invert").optBoolean("on"));
        r.tap("More"); r.tap("Tool bar…"); r.shot("bar-settings"); r.tap("Hide Connector"); r.s.ui.closeAll(); r.settle(); assertFalse(r.has("Connector"));
        r.tap("More"); r.tap("Shortcuts and gestures"); r.shot("help"); r.tap("Close");
        r.tap("Insert"); r.shot("insert"); r.s.ui.closeAll(); r.settle();
        r.tap("Pictures"); r.shot("pictures"); r.s.ui.closeAll(); r.settle();
        r.tap("Insert"); r.tap("Signature"); r.shot("signature"); r.s.ui.closeAll(); r.settle();
        r.tap("Record audio"); assertNotNull(r.cmd("record-start")); r.s.applyExtras(new JSONObject("{recording:{status:'recording',startedAt:" + (System.currentTimeMillis() - 65000) + "}}")); r.shot("recording"); r.tap("Stop recording");
        r.tap("Fit page"); r.tap("More"); r.tap("Full screen"); r.shot("full"); r.tap("Leave full screen");
        r.tap("More"); r.tap("Present"); r.shot("present"); r.tap("Next page"); r.s.back(); r.settle();
        r.tap("More colours and palettes"); r.shot("colours"); r.s.ui.closeAll(); r.settle();
        r.tap("Page"); r.shot("goto"); r.s.ui.closeAll(); r.settle();
        r.tap("More"); r.tap("Make a handout"); r.shot("handout"); r.tap("2 slides, lines beside"); assertEquals(2, r.cmd("handout").optInt("per"));
        r.s.back(); assertEquals("back", r.closed);
    }

    @Test public void exportChoices() throws Exception {
        assertEquals("[0, 1, 2, 4, 7, 8, 9]", ExportSheet.parseRange("1-3, 5, 8-", 10).toString());
        assertEquals(null, ExportSheet.parseRange("1-3, x", 10));
        assertEquals("1-3, 5", ExportSheet.rangeText(new java.util.TreeSet<>(java.util.Arrays.asList(0, 1, 2, 4))));
        Rig r = new Rig("export", false, Rig.config(false));
        r.s.prefs.edit().clear().commit();
        r.tap("More"); r.tap("Export / Share…"); r.tap("Choose"); r.shot("choose");
        r.tap("Page 3 tile"); r.tap("Images (PNG)"); r.tap("Share / Save");
        assertEquals("[\"p1\",\"p3\"]", r.cmd("export").optJSONArray("pageIds").toString());
        assertEquals("png", r.cmd("export").optString("format"));
    }
}

