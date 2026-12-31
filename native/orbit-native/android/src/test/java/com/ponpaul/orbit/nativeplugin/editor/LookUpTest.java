package com.ponpaul.orbit.nativeplugin.editor;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;

import android.content.Context;
import java.nio.charset.StandardCharsets;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;
import org.robolectric.annotation.GraphicsMode;

/** Look Up: the online sheet (a pretend web) and Wikipedia without internet (the real medicine pack) */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 34, qualifiers = "w1280dp-h800dp-land-mdpi")
@GraphicsMode(GraphicsMode.Mode.NATIVE)
public class LookUpTest {
    private static void web(boolean online) {
        LookUp.pool = Runnable::run;
        LookUp.net = new LookUp.Net() {
            @Override public boolean online(Context c) { return online; }
            @Override public byte[] get(String url, String body) {
                String j = url.contains("wiktionary") ? "{en:[{partOfSpeech:'Noun',definitions:[{definition:'A <b>drug</b> that lowers blood pressure.',examples:['She takes it daily.']}]}]}"
                    : url.contains("wikipedia") ? "{title:'Propranolol',extract:'Propranolol is a medication of the beta blocker class.'}"
                    : url.contains("translate.googleapis") ? "[[['โพรพราโนลอล','propranolol']]]" : null;
                return j == null ? null : j.getBytes(StandardCharsets.UTF_8);
            }
        };
    }

    @Test public void online() throws Exception {
        web(true);
        Rig r = new Rig("look", false, Rig.config(false));
        LookUp.open(r.s, "Propranolol");
        r.settle();
        r.shot("online");
        assertTrue(r.has("Pronounce"));
        assertTrue(r.has("Translate to Thai"));
        assertTrue(r.has("Download for offline"));
        r.tap("Download for offline");
        r.shot("downloads");
    }

    @Test public void withoutInternet() throws Exception {
        web(false);
        Rig r = new Rig("lookoff", true, Rig.config(true));
        OfflineWiki.Result found = OfflineWiki.find(r.s.getContext(), "Propranolol.");
        assertNotNull(found.found);
        assertEquals("Propranolol", found.found.title);
        assertTrue(found.found.text.toLowerCase().contains("beta"));
        assertNotNull(OfflineWiki.find(r.s.getContext(), "antibiotics").found);
        assertTrue(!OfflineWiki.find(r.s.getContext(), "propran").near.isEmpty());
        LookUp.open(r.s, "Propranolol");
        r.settle();
        r.shot("offline");
        assertEquals("โพรพราโนลอล", LookUp.parse("[[['โพรพราโนลอล','x']]]".getBytes(StandardCharsets.UTF_8)));
    }
}
