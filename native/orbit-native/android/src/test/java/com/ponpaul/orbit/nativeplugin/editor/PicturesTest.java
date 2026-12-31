package com.ponpaul.orbit.nativeplugin.editor;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertTrue;

import android.graphics.Bitmap;
import android.graphics.Color;
import android.graphics.RectF;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;
import org.robolectric.annotation.GraphicsMode;

/** pictures, signature, flash card covers */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 34, qualifiers = "w1280dp-h800dp-land-mdpi")
@GraphicsMode(GraphicsMode.Mode.NATIVE)
public class PicturesTest {
    @Test public void fixCut() throws Exception {
        Rig r = new Rig("fix", false, Rig.config(false));
        Bitmap whole = Bitmap.createBitmap(200, 200, Bitmap.Config.ARGB_8888), cut = Bitmap.createBitmap(200, 200, Bitmap.Config.ARGB_8888);
        whole.eraseColor(Color.RED);
        for (int x = 50; x < 150; x++) for (int y = 50; y < 150; y++) cut.setPixel(x, y, Color.RED);
        FixCut v = FixCut.open(r.s, cut, whole, b -> {});
        r.settle();
        v.stroke(100, 100, 101, 100);
        assertEquals(0, Color.alpha(v.cut.getPixel(100, 100)));
        v.restore = true;
        v.stroke(10, 10, 12, 10);
        assertEquals(Color.RED, v.cut.getPixel(10, 10));
        r.shot("fix");
    }

    @Test public void signatures() throws Exception {
        Rig r = new Rig("sign", false, Rig.config(false));
        r.s.prefs.edit().putString("signature", "[[10,10,0.5,60,40,0.5,90,20,0.5]]").apply();
        new Signature(r.s).open();
        r.settle();
        assertTrue(r.has("Signature"));
        assertTrue(r.has("New signature"));
        r.shot("saved");
        int before = r.count("stroke");
        r.tap("Signature");
        assertTrue(r.count("stroke") > before);
    }

    @Test public void coverAll() throws Exception {
        PictureText.pretend = (b, done) -> done.accept(new ArrayList<>(Arrays.asList(
            new PictureText.Line("Aorta", new RectF(20, 20, 120, 50)), new PictureText.Line("Atrium", new RectF(20, 90, 140, 120)))));
        Rig r = new Rig("cover", false, Rig.config(false));
        r.s.pages.select(r.s.cfg.pages.get(0), java.util.Arrays.asList("t1"));
        r.settle();
        new FlashCard(r.s).open();
        r.settle();
        r.tap("Cover all 2 labels");
        assertTrue(r.has("Clear"));
        r.shot("all");
        r.tap("Make flash cards");
        assertEquals("Aorta", r.cmd("card-picture").getJSONArray("cards").getJSONObject(0).getString("back"));
        PictureText.pretend = null;
    }
}
