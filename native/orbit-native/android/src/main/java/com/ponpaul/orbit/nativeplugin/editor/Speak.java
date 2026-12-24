package com.ponpaul.orbit.nativeplugin.editor;

import android.speech.tts.TextToSpeech;
import java.util.Locale;

/** read aloud, Thai or English by the words themselves; again: stop */
final class Speak {
    private Speak() {}
    private static TextToSpeech tts;
    static void say(EditorScreen s, String t) {
        if (t.trim().isEmpty()) return;
        if (tts != null && tts.isSpeaking()) { tts.stop(); return; }
        Runnable go = () -> { tts.setLanguage(t.matches("(?s).*[\\u0E00-\\u0E7F].*") ? new Locale("th", "TH") : Locale.ENGLISH); tts.speak(t.length() > 3900 ? t.substring(0, 3900) : t, TextToSpeech.QUEUE_FLUSH, null, "orbit"); };
        if (tts != null) { go.run(); return; }
        tts = new TextToSpeech(s.getContext().getApplicationContext(), st -> { if (st == TextToSpeech.SUCCESS) s.post(go); else { tts = null; s.post(() -> s.ui.toast("This device has no reading voice")); } });
    }
}
