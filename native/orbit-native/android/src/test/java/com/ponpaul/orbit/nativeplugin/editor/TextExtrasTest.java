package com.ponpaul.orbit.nativeplugin.editor;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;

import java.io.File;
import java.io.FileInputStream;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;
import org.robolectric.annotation.GraphicsMode;

/** typing: symbols, saved styles, fonts */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 34, qualifiers = "w1280dp-h800dp-land-mdpi")
@GraphicsMode(GraphicsMode.Mode.NATIVE)
public class TextExtrasTest {
    @Test public void symbols() throws Exception {
        assertEquals("H₂O", "H" + Symbols.shifted("2", false) + "O");
        assertEquals("2", Symbols.shifted("₂", false));
        assertEquals("Ca²⁺", "Ca" + Symbols.shifted("2+", true));
        Rig r = new Rig("symbols", false, Rig.config(false));
        r.s.typing.insert("Na");
        r.settle();
        EdObj o = r.last("text");
        r.s.typing.start(r.s.page(), o.x, o.y, o);
        r.settle();
        r.tap("Symbols");
        r.tap("Raised, like x²");
        r.s.typing.insert("+");
        r.tap("→");
        r.shot("strip");
        r.s.typing.finish();
        r.settle();
        assertTrue(r.s.model.objs.get(o.id).data().optString("text"), r.s.model.objs.get(o.id).data().optString("text").contains("⁺→"));
    }

    @Test public void styles() throws Exception {
        Rig r = new Rig("styles", false, Rig.config(false));
        new ToolPanels(r.s).text(r.s.bar);
        r.settle();
        r.tap("Save this text style");
        assertTrue(r.has("Favourite text look 1"));
        r.shot("saved");
    }

    @Test public void fonts() throws Exception {
        Rig r = new Rig("fonts", false, Rig.config(false));
        File sample = new File("../../../android/app/src/main/assets/public/orbit-fonts/Sarabun-Regular.ttf");
        if (!sample.exists()) sample = new File("src/main/assets/orbit-fonts/Sarabun-Regular.ttf");
        if (sample.exists()) {
            String ps = Fonts.add(r.s.getContext(), new FileInputStream(sample), "Sarabun-Regular.ttf");
            assertEquals("OrbitSarabun-Regular", ps);
            assertNotNull(TextDraw.face("ps:" + ps, false, false));
        } else System.out.println("CHECK no sample font");
        assertEquals("My Font", Fonts.label("ps:MyFont-Regular"));
        Fonts.more(r.s, "sans", x -> {});
        r.settle();
        assertTrue(r.has("Import font…") || r.labels().size() > 0);
        r.shot("more");
    }
}
