package com.ponpaul.orbit.nativeplugin.editor;

import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;
import org.robolectric.annotation.GraphicsMode;

/** the same tools at a tablet's width: panels open beside their buttons */
@RunWith(RobolectricTestRunner.class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = 34, qualifiers = "w1280dp-h800dp-land-mdpi")
public class EditorToolsTabletTest {
    @Test public void tablet() throws Exception {
        Rig r = new Rig("tab", false, EditorToolsTest.paper());
        r.shot("bars");
        r.tap("Pen"); r.shot("pen");
        r.s.ui.closeAll(); r.settle();
        r.tap("Add colour"); r.tap("Palettes"); r.shot("colours");
        r.s.ui.closeAll(); r.settle();
        r.tap("Underline"); r.tap("Underline style"); r.shot("underline");
        r.s.ui.closeAll(); r.settle();
        r.tap("Washi tape"); r.tap("Customise washi"); r.shot("tape");
    }
}
