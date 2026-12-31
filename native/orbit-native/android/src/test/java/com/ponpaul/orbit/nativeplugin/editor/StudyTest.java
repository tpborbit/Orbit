package com.ponpaul.orbit.nativeplugin.editor;

import static org.junit.Assert.assertTrue;

import org.json.JSONObject;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;
import org.robolectric.annotation.GraphicsMode;

/** the Study With Me player over a notebook (without a real video here) */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 34, qualifiers = "w1280dp-h800dp-land-mdpi")
@GraphicsMode(GraphicsMode.Mode.NATIVE)
public class StudyTest {
    @Test public void player() throws Exception {
        Rig r = new Rig("video", false, Rig.config(false));
        r.s.study.update(new JSONObject("{yt:'abc',title:'Study with me 2h',size:'m',origin:'https://example.invalid',autoplay:false}"));
        r.settle();
        assertTrue(r.has("Player size L"));
        r.shot("player");
        r.tap("Put away in the timer");
        assertTrue(r.s.study.tucked());
        r.shot("tucked");
        r.tap("Focus timer");
        r.tap("Show the video player");
        assertTrue(!r.s.study.tucked());
    }
}
