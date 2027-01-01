package com.ponpaul.orbit.nativeplugin.editor;

import android.graphics.Bitmap;
import android.graphics.RectF;
import com.google.mlkit.vision.common.InputImage;
import com.google.mlkit.vision.text.Text;
import com.google.mlkit.vision.text.TextRecognition;
import com.google.mlkit.vision.text.TextRecognizer;
import com.google.mlkit.vision.text.latin.TextRecognizerOptions;
import java.util.ArrayList;
import java.util.List;
import java.util.function.BiConsumer;
import java.util.function.Consumer;

/** the printed words in a picture, read on the device (Google's reader, part of Play services). It reads English
 *  and other Latin lettering; it has no Thai. */
final class PictureText {
    private PictureText() {}

    static final class Line { final String text; final RectF box; Line(String t, RectF r) { text = t; box = r; } }

    /** tests answer for it */
    static BiConsumer<Bitmap, Consumer<List<Line>>> pretend;

    static void read(Bitmap b, Consumer<List<Line>> done, Runnable no) {
        if (pretend != null) { pretend.accept(b, done); return; }
        try {
            TextRecognizer r = TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS);
            r.process(InputImage.fromBitmap(b, 0)).addOnSuccessListener((Text t) -> {
                List<Line> l = new ArrayList<>();
                for (Text.TextBlock k : t.getTextBlocks()) for (Text.Line x : k.getLines()) if (x.getBoundingBox() != null) l.add(new Line(x.getText(), new RectF(x.getBoundingBox())));
                done.accept(l);
                r.close();
            }).addOnFailureListener(e -> { no.run(); r.close(); });
        } catch (Throwable e) { no.run(); }
    }
}
