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
/** the emulator's own self-test, on the pretend screen (what needs the web app fails here; the rest must pass) */
public class EditorSelfTestTest {
    @Test public void run() throws Exception {
        org.robolectric.shadows.ShadowLog.stream = null;
        Rig r = new Rig("self", false, Rig.config(false).put("objects", new org.json.JSONArray()));
        r.s.test = new EditorSelfTest(r.s);
        r.s.test.run();
        for (int i = 0; i < 260; i++) org.robolectric.shadows.ShadowLooper.idleMainLooper(250, java.util.concurrent.TimeUnit.MILLISECONDS);
        int bad = 0;
        for (org.robolectric.shadows.ShadowLog.LogItem l : org.robolectric.shadows.ShadowLog.getLogsForTag("ORBITTEST")) {
            System.out.println("CHECK " + l.msg);
            for (String k : new String[] {"write", "highlighter", "erase", "undo erase", "partial erase", "shape", "washi tape", "lasso", "lasso move", "text", "palm rejection", "scratch erase", "scratch undo", "finger scrolls"}) if (l.msg.startsWith(k + " FAIL")) bad++;
        }
        org.junit.Assert.assertEquals(0, bad);
    }
}
