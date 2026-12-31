package com.ponpaul.orbit.nativeplugin.editor;

import android.graphics.Bitmap;
import android.graphics.RectF;
import com.google.mlkit.vision.common.InputImage;
import com.google.mlkit.vision.text.TextRecognition;
import com.google.mlkit.vision.text.TextRecognizer;
import com.google.mlkit.vision.text.latin.TextRecognizerOptions;
import java.util.function.Consumer;

/** words in a picture of the page (ML Kit, on the device; Latin letters, not Thai) */
final class ReadArea {
    private ReadArea() {}

    static void read(EditorScreen s, Bitmap b, Consumer<String> done) {
        try {
            TextRecognizer r = TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS);
            r.process(InputImage.fromBitmap(b, 0))
                .addOnSuccessListener(t -> { done.accept(t.getText().trim()); r.close(); })
                .addOnFailureListener(e -> { s.ui.toast("Reading needs Google Play services. Try again when you're online"); r.close(); });
        } catch (Throwable e) { s.ui.toast("This device can't read text in pictures"); }
    }

    /** what was read, to check and use */
    static void show(EditorScreen s, String text, EdConfig.Page p, RectF at) {
        Ui ui = s.ui;
        if (text.isEmpty()) { ui.toast("No text found here"); return; }
        android.widget.LinearLayout c = ui.col();
        c.setPadding(ui.px(20), 0, ui.px(20), ui.px(18));
        android.widget.EditText e = ui.field("", text);
        e.setSingleLine(false);
        e.setGravity(android.view.Gravity.TOP);
        e.setPadding(ui.px(14), ui.px(12), ui.px(14), ui.px(12));
        e.setMinLines(3);
        c.addView(e, Ui.full());
        Ui.Flow f = ui.flow(8);
        Ui.Pop[] pop = new Ui.Pop[1];
        f.put(ui.button("Copy", true, () -> { s.clip.text(e.getText().toString()); pop[0].close(); }), -2, ui.px(44));
        f.put(ui.button("Add beside it", false, () -> { pop[0].close(); s.typing.put(p, Math.min(at.right + 12, p.w - 200), at.top, e.getText().toString()); }), -2, ui.px(44));
        f.put(ui.button("Look up", false, () -> { pop[0].close(); PdfText.lookUp(s, e.getText().toString().trim()); }), -2, ui.px(44));
        f.put(ui.button("Translate", false, () -> { pop[0].close(); PdfText.translate(s, e.getText().toString().trim()); }), -2, ui.px(44));
        f.put(ui.button("Read aloud", false, () -> Speak.say(s, e.getText().toString())), -2, ui.px(44));
        c.addView(f, ui.m(Ui.full(), 0, 14, 0, 0));
        pop[0] = ui.sheet("Text in this area", c, 500, 0);
    }
}
