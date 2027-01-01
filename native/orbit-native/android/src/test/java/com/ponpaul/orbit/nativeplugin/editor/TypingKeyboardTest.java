package com.ponpaul.orbit.nativeplugin.editor;

import static org.junit.Assert.*;

import android.graphics.Insets;
import android.view.View;
import android.view.WindowInsets;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;
import org.robolectric.annotation.GraphicsMode;

/** Typing on a phone: the text bar sits on the keyboard and the line being typed stays in sight, whether the keyboard
 *  covers the editor or the window ends above it (then its height must not be counted a second time). */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 34, qualifiers = "w411dp-h882dp-420dpi")
@GraphicsMode(GraphicsMode.Mode.NATIVE)
public class TypingKeyboardTest {
    private static final int IME = 971, TOP = 98, NAV = 48;

    private void keyboard(Rig r, boolean shrinks, boolean up) {
        if (shrinks) ((View) r.s.getParent()).setPadding(0, 0, 0, up ? IME : 0);
        r.s.dispatchApplyWindowInsets(new WindowInsets.Builder().setInsets(WindowInsets.Type.systemBars(), Insets.of(0, TOP, 0, NAV)).setSystemWindowInsets(Insets.of(0, TOP, 0, NAV)).setInsets(WindowInsets.Type.ime(), Insets.of(0, 0, 0, up ? IME : 0)).build());
        r.settle();
        r.settle();
    }
    private int y(View v) { int[] a = new int[2]; v.getLocationInWindow(a); return a[1]; }

    private void check(boolean shrinks) throws Exception {
        Rig r = new Rig("keyboard-" + (shrinks ? "window" : "over"), false, Rig.config(false));
        keyboard(r, shrinks, false);
        int keys = r.h() - IME;
        for (double at : new double[] {120, 420, 800}) {
            r.s.typing.start(r.s.page(), 90, at, null);
            keyboard(r, shrinks, true);
            View bar = r.s.typing.barForTest(), box = r.s.typing.boxForTest();
            String words = "สวัสดีครับ";
            for (int i = 1; i <= words.length(); i++) { ((android.widget.EditText) box).setText(words.substring(0, i)); ((android.widget.EditText) box).setSelection(i); r.settle(); }
            assertEquals("the bar sits on the keyboard", keys, y(bar) + bar.getHeight());
            assertTrue("the words are above the bar: " + (y(box) + box.getHeight()) + " / " + y(bar), y(box) + box.getHeight() <= y(bar));
            assertTrue("and under the tabs: " + y(box), y(box) >= r.s.topBarBottom());
            if (at == 420) { r.shot("typing"); r.tap("More text settings"); r.shot("more"); r.tap("Middle"); r.s.ui.closeAll(); r.settle(); assertTrue(r.s.typing.on()); }
            r.s.typing.finish();
            keyboard(r, shrinks, false);
        }
        // nothing of the row is cut off
        r.s.typing.start(r.s.page(), 90, 200, null);
        keyboard(r, shrinks, true);
        View more = r.find(r.s, "More text settings"), bar = r.s.typing.barForTest();
        assertTrue(more.getWidth() >= r.s.ui.px(36));
        assertTrue(r.find(r.s, "Font").getWidth() >= r.s.ui.px(56));
        assertTrue(bar.getWidth() == r.w());
    }
    @Test public void keyboardOverTheEditor() throws Exception { check(false); }
    @Test public void windowEndsAtTheKeyboard() throws Exception { check(true); }

    @Test @Config(qualifiers = "w360dp-h780dp-xxhdpi") public void smallPhone() throws Exception { check(true); }

    @Test @Config(qualifiers = "w1280dp-h800dp-land-mdpi") public void tablet() throws Exception {
        Rig r = new Rig("keyboard-tablet", false, Rig.config(false));
        r.s.typing.start(r.s.page(), 90, 300, null);
        r.settle();
        View m = r.find(r.s, "More text settings"), f = r.find(r.s, "Font");
        assertTrue(f.getWidth() > 40 && m.getWidth() >= 36);
        r.shot("typing");
    }
}
