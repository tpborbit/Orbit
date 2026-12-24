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
public class EditorTest {
    @Test public void look() throws Exception {
        Rig r = new Rig("tab", false, Rig.config(false));
        r.draw(true, 80, 500, 200, 480, 300, 520, 420, 490);
        r.shot("open");
        for (String side : new String[] {"bottom", "left", "right", "top"}) { r.s.bar.move(side); r.shot("bar-" + side); assertEquals(side, r.cmd("toolbar-side").optString("side")); }
        r.s.bar.shrink(true); r.shot("bar-mini"); r.tap("Show the tool bar");
    }
    @Test public void tools() throws Exception {
        Rig r = new Rig("tool", false, Rig.config(false));
        for (String t : new String[] {"Select", "Hand", "Pen", "Pencil", "Highlighter", "Eraser", "Text", "Shapes", "Underline", "Study tape", "Laser pointer", "Connector"}) {
            r.tap(t);
            r.shot(t.toLowerCase().replace(' ', '-'));
            if (t.equals("Hand")) continue;
            r.tap(t);
            r.shot(t.toLowerCase().replace(' ', '-') + "-panel");
            r.s.ui.closeAll(); r.settle();
        }
    }
    @Test @Config(sdk = 34, qualifiers = "w390dp-h844dp-port-xhdpi") public void phone() throws Exception {
        Rig r = new Rig("phone", false, Rig.config(false));
        r.shot("open");
        r.tap("More"); r.shot("more");
    }
    @Test public void dark() throws Exception {
        Rig r = new Rig("dark", true, Rig.config(true));
        r.shot("open");
        r.tap("More"); r.shot("more");
    }
}
