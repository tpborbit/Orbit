package com.ponpaul.orbit.nativeplugin.editor;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertTrue;

import org.json.JSONObject;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;
import org.robolectric.annotation.GraphicsMode;

/** Convert text: words into My handwriting (the web app writes the ink; here it is pretended) */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 34, qualifiers = "w1280dp-h800dp-land-mdpi")
@GraphicsMode(GraphicsMode.Mode.NATIVE)
public class ConvertTest {
    @Test public void sheet() throws Exception {
        Rig r = new Rig("convert", false, Rig.config(false));
        ConvertText.sheet(r.s, "Beta blockers", null, r.s.page());
        r.settle();
        r.tap("Compare");
        String id = r.cmd("handwrite").getString("requestId");
        assertTrue(r.cmd("handwrite").getBoolean("preview"));
        r.s.applyExtras(new JSONObject("{handwritten:{requestId:'" + id + "',ok:true,preview:true,strokes:[{points:[0,0,0.5,40,30,0.5,80,5,0.5]},{points:[90,0,0.5,130,30,0.5]}],missing:[]}}"));
        r.settle();
        r.shot("compare");
        r.tap("Put on this page");
        JSONObject c = r.cmd("handwrite");
        assertEquals("Beta blockers", c.getString("text"));
        assertTrue(!c.optBoolean("preview"));
    }
}
