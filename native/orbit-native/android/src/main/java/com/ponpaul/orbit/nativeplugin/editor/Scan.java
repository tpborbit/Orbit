package com.ponpaul.orbit.nativeplugin.editor;

import android.net.Uri;
import androidx.activity.ComponentActivity;
import androidx.activity.result.IntentSenderRequest;
import androidx.activity.result.contract.ActivityResultContracts;
import com.google.mlkit.vision.documentscanner.GmsDocumentScannerOptions;
import com.google.mlkit.vision.documentscanner.GmsDocumentScanning;
import com.google.mlkit.vision.documentscanner.GmsDocumentScanningResult;
import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.util.function.Consumer;

/** Google's document scanner (part of Play services): one PDF of the pages scanned */
final class Scan {
    private Scan() {}
    static void start(ComponentActivity a, Pictures p, Consumer<byte[]> pdf, Runnable no) {
        GmsDocumentScannerOptions o = new GmsDocumentScannerOptions.Builder().setGalleryImportAllowed(true).setPageLimit(30).setResultFormats(GmsDocumentScannerOptions.RESULT_FORMAT_PDF).setScannerMode(GmsDocumentScannerOptions.SCANNER_MODE_FULL).build();
        GmsDocumentScanning.getClient(o).getStartScanIntent(a)
            .addOnSuccessListener(i -> p.launch(new ActivityResultContracts.StartIntentSenderForResult(), new IntentSenderRequest.Builder(i).build(), r -> {
                GmsDocumentScanningResult d = r.getResultCode() == android.app.Activity.RESULT_OK ? GmsDocumentScanningResult.fromActivityResultIntent(r.getData()) : null;
                if (d == null || d.getPdf() == null) return;
                Uri u = d.getPdf().getUri();
                new Thread(() -> {
                    try (InputStream in = a.getContentResolver().openInputStream(u)) {
                        ByteArrayOutputStream out = new ByteArrayOutputStream();
                        byte[] b = new byte[65536];
                        int n;
                        while ((n = in.read(b)) > 0) out.write(b, 0, n);
                        a.runOnUiThread(() -> pdf.accept(out.toByteArray()));
                    } catch (Exception ignored) {}
                }).start();
            }))
            .addOnFailureListener(e -> no.run());
    }
}
