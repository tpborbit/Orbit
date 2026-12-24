package com.ponpaul.orbit.nativeplugin.editor;

import android.graphics.Bitmap;
import com.google.mlkit.vision.common.InputImage;
import com.google.mlkit.vision.segmentation.subject.SubjectSegmentation;
import com.google.mlkit.vision.segmentation.subject.SubjectSegmenter;
import com.google.mlkit.vision.segmentation.subject.SubjectSegmenterOptions;
import java.util.function.Consumer;

/** the subject of a picture without its background, worked out on the device (part of Play services) */
final class CutOut {
    private CutOut() {}
    /** null: no subject found; an error: not on this device (or still being fetched) */
    static void of(Bitmap b, Consumer<Bitmap> done, Consumer<Exception> no) {
        SubjectSegmenter g = SubjectSegmentation.getClient(new SubjectSegmenterOptions.Builder().enableForegroundBitmap().build());
        g.process(InputImage.fromBitmap(b, 0)).addOnSuccessListener(r -> { done.accept(r.getForegroundBitmap()); g.close(); }).addOnFailureListener(e -> { no.accept(e); g.close(); });
    }
}
