package com.ponpaul.orbit.nativeplugin.editor;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertTrue;

import org.json.JSONArray;
import org.json.JSONObject;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;
import org.robolectric.annotation.GraphicsMode;

/** notebook tabs and the pages panel's Open and Contents tabs */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 34, qualifiers = "w1280dp-h800dp-land-mdpi")
@GraphicsMode(GraphicsMode.Mode.NATIVE)
public class PagesTabsTest {
    static JSONObject config() throws Exception {
        JSONObject c = Rig.config(false);
        JSONArray pages = c.getJSONArray("pages");
        for (int i = 0; i < 4; i++) pages.getJSONObject(i).put("kind", "pdf").put("fileId", "f1").put("index", i);
        c.put("library", new JSONObject("{folders:[{id:'y',name:'Year 4',color:'#2e8b57',parentId:''},{id:'t',name:'Term 2',color:'#d7263d',parentId:'y'}],docs:[{id:'d1',title:'Pharmacology L8',folderId:'t',updatedAt:'2'},{id:'d2',title:'Hematology',folderId:'',updatedAt:'3'},{id:'d9',title:'Pharmacy law',folderId:'y',updatedAt:'1'}]}"));
        return c;
    }

    @Test public void tabsAndLists() throws Exception {
        Rig r = new Rig("tabs", false, config());
        r.shot("tabs");
        assertTrue(r.has("Open another notebook"));
        assertTrue(r.has("Close Pharmacology L8"));
        r.tap("Pages");
        assertEquals("f1", r.cmd("pdf-outline").getJSONArray("ids").getString(0));
        r.s.applyExtras(new JSONObject("{pdfOutline:{f1:[{t:'Receptors',l:0},{t:'Alpha',l:1,i:0},{t:'Beta blockers',l:1,i:2},{t:'Gone',l:0,i:40}]}}"));
        r.settle();
        r.tap("Contents");
        assertTrue(r.has("Receptors, page 1"));
        assertTrue(!r.has("Gone, page 41"));
        r.shot("contents0");
        r.tap("Beta blockers, page 3");
        assertEquals(2, r.s.pages.currentPage());
        r.shot("contents");
        r.tap("Open 3");
        assertTrue(r.has("Folder Year 4, open"));
        assertTrue(r.has("Pharmacology L8, open"));
        assertTrue(r.has("Pharmacy law"));
        r.shot("open");
        r.tap("Hematology, open");
        assertEquals("open:d2", r.closed);
    }

    @Test public void closingTheOneYouAreIn() throws Exception {
        Rig r = new Rig("tabs2", true, Rig.config(true));
        r.shot("dark");
        r.tap("Close Pharmacology L8");
        assertEquals("d1", r.cmd("close-open-doc").getString("id"));
        assertEquals("open:d2", r.closed);
    }

    @Test @Config(sdk = 34, qualifiers = "w390dp-h844dp-port-mdpi")
    public void phone() throws Exception {
        Rig r = new Rig("tabsp", false, config());
        r.shot("tabs");
        r.tap("Pages");
        r.tap("Open 3");
        r.shot("open");
        assertTrue(r.has("Search notebooks") || r.has("Folder Term 2, open"));
    }
}
