package com.ponpaul.orbit.nativeplugin.editor;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertTrue;

import org.json.JSONObject;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;
import org.robolectric.annotation.GraphicsMode;

/** choosing a PDF's words on every page, and searching only some kinds of result */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 34, qualifiers = "w1280dp-h800dp-land-mdpi")
@GraphicsMode(GraphicsMode.Mode.NATIVE)
public class PdfSearchTest {
    @Test public void allPages() throws Exception {
        Rig r = new Rig("pdfall", false, PagesTabsTest.config());
        r.s.pdfText.allPages();
        for (int i = 1; i <= 4; i++) r.s.pdfText.words(new JSONObject("{pageId:'p" + i + "',runs:[{t:'Page " + i + " words about receptors',x:60,y:400,w:300,h:16}]}"));
        r.settle();
        r.shot("all");
        assertTrue(r.s.pdfText.text().contains("Page 4 words"));
        int before = r.count("shape");
        r.tap("Highlight");
        assertEquals(before + 4, r.count("shape"));
    }

    @Test public void forms() throws Exception {
        Rig r = new Rig("forms", false, PagesTabsTest.config());
        r.s.applyExtras(new JSONObject("{fields:{p1:[{name:'agree',kind:'check',x:60,y:500,width:16,height:16,options:[]},{name:'who',kind:'text',x:60,y:540,width:200,height:22,options:[]}]}}"));
        r.settle();
        r.s.openLink(r.s.pdfText.linkAt(r.s.cfg.pages.get(0), 68, 508));
        r.settle();
        assertEquals("✓", r.last("text").data().optString("text"));
        r.s.openLink(r.s.pdfText.linkAt(r.s.cfg.pages.get(0), 100, 550));
        r.settle();
        r.s.typing.type("Ploy");
        r.shot("filled");
        r.s.typing.finish();
        r.settle();
        assertEquals("who", r.last("text").data().optString("formField"));
        assertEquals("Ploy", r.last("text").data().optString("text"));
        r.s.openLink(r.s.pdfText.linkAt(r.s.cfg.pages.get(0), 68, 508));
        r.settle();
        for (EdObj o : r.s.model.objs.values()) assertTrue(!o.data().optString("formField").equals("agree"));
    }

    @Test public void kinds() throws Exception {
        Rig r = new Rig("kinds", false, Rig.config(false));
        r.s.openSearch();
        r.settle();
        r.s.search.typeForTest("beta");
        r.settle();
        r.settle();
        assertTrue(r.has("Handwriting"));
        r.shot("search");
        r.tap("PDF");
        r.shot("pdfonly");
    }
}
