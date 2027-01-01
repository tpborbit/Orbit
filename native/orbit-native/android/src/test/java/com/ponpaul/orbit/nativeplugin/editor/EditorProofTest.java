package com.ponpaul.orbit.nativeplugin.editor;

import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;
import org.robolectric.annotation.GraphicsMode;

@RunWith(RobolectricTestRunner.class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = 34, qualifiers = "w1280dp-h800dp-land-mdpi")
/** the emulator's proof steps on the pretend screen: every step must end, and what needs no web app or device passes */
public class EditorProofTest {
    @Test public void run() throws Exception {
        Rig r = new Rig("proof", false, Rig.config(false).put("objects", new org.json.JSONArray()));
        EditorProof proof = new EditorProof(r.s, new EditorSelfTest(r.s));
        boolean[] done = {false};
        proof.run(() -> done[0] = true);
        for (int i = 0; i < 1600 && !done[0]; i++) { r.settle(); }
        for (String l : proof.said) System.out.println("CHECK " + l);
        org.junit.Assert.assertTrue("never finished", done[0]);
        for (String n : new String[] {"text-panel", "drop", "switch-layer", "select-pages", "snap-to-grid", "adjust-shape", "calculator-move", "calculator-memory", "drag-tabs", "replay-ink", "crash-handler"}) {
            String got = null;
            for (String l : proof.said) if (l.startsWith("proof-" + n + " ")) got = l;
            if (!n.equals("crash-handler") && !n.equals("drop")) org.junit.Assert.assertTrue(n + ": " + got, got != null && got.startsWith("proof-" + n + " PASS"));
        }
    }
}
