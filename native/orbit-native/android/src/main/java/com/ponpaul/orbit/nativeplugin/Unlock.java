package com.ponpaul.orbit.nativeplugin;

import android.app.Activity;
import android.app.AlertDialog;
import android.app.KeyguardManager;
import android.graphics.pdf.LoadParams;
import android.graphics.pdf.PdfRenderer;
import android.hardware.biometrics.BiometricManager;
import android.hardware.biometrics.BiometricPrompt;
import android.os.Build;
import android.os.CancellationSignal;
import android.os.ParcelFileDescriptor;
import android.text.InputType;
import android.util.Base64;
import android.widget.EditText;
import android.widget.FrameLayout;

import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.util.function.Consumer;

/** The two locks: the phone's own (for a locked notebook) and a PDF's password. */
final class Unlock {
    private Unlock() {}

    /** fingerprint, face or the screen lock; false when the phone has no lock, or the person gave up */
    static void device(Activity a, String title, Consumer<Boolean> done) {
        KeyguardManager km = a.getSystemService(KeyguardManager.class);
        if (Build.VERSION.SDK_INT < 29 || km == null || !km.isDeviceSecure()) {
            done.accept(false);
            return;
        }
        BiometricPrompt.Builder b = new BiometricPrompt.Builder(a).setTitle(title);
        if (Build.VERSION.SDK_INT >= 30) b.setAllowedAuthenticators(BiometricManager.Authenticators.BIOMETRIC_WEAK | BiometricManager.Authenticators.DEVICE_CREDENTIAL);
        else allowScreenLock(b);
        b.build().authenticate(new CancellationSignal(), a.getMainExecutor(), new BiometricPrompt.AuthenticationCallback() {
            @Override public void onAuthenticationSucceeded(BiometricPrompt.AuthenticationResult result) { done.accept(true); }
            @Override public void onAuthenticationError(int code, CharSequence text) { done.accept(false); }
        });
    }

    @SuppressWarnings("deprecation")
    private static void allowScreenLock(BiometricPrompt.Builder b) {
        b.setDeviceCredentialAllowed(true);
    }

    /** asks for the password until it fits; `done` gets the unlocked copy as base64, "" when cancelled */
    static void pdf(Activity a, String data, String name, Consumer<String> done, Consumer<String> failed) {
        if (Build.VERSION.SDK_INT < 35) {
            failed.accept("This PDF is password-protected. Unlocking one needs Android 15 or later; remove the password in another app first.");
            return;
        }
        try {
            File in = File.createTempFile("locked", ".pdf", a.getCacheDir());
            try (FileOutputStream o = new FileOutputStream(in)) {
                o.write(Base64.decode(data, Base64.DEFAULT));
            }
            ask(a, in, name, false, done, failed);
        } catch (Exception e) {
            failed.accept("That PDF couldn’t be read.");
        }
    }

    private static void ask(Activity a, File in, String name, boolean wrong, Consumer<String> done, Consumer<String> failed) {
        EditText field = new EditText(a);
        field.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD);
        field.setHint("Password");
        FrameLayout box = new FrameLayout(a);
        int pad = Math.round(20 * a.getResources().getDisplayMetrics().density);
        box.setPadding(pad, 0, pad, 0);
        box.addView(field);
        new AlertDialog.Builder(a)
            .setTitle(wrong ? "Wrong password" : "Password-protected PDF")
            .setMessage("Type the password of “" + name + "”.")
            .setView(box)
            .setNegativeButton("Cancel", (d, w) -> { in.delete(); done.accept(""); })
            .setPositiveButton("Unlock", (d, w) -> open(a, in, name, field.getText().toString(), done, failed))
            .setOnCancelListener(d -> { in.delete(); done.accept(""); })
            .show();
    }

    private static void open(Activity a, File in, String name, String password, Consumer<String> done, Consumer<String> failed) {
        if (Build.VERSION.SDK_INT < 35) return;
        try {
            File out = File.createTempFile("unlocked", ".pdf", a.getCacheDir());
            try (ParcelFileDescriptor from = ParcelFileDescriptor.open(in, ParcelFileDescriptor.MODE_READ_ONLY);
                 PdfRenderer r = new PdfRenderer(from, new LoadParams.Builder().setPassword(password).build());
                 ParcelFileDescriptor to = ParcelFileDescriptor.open(out, ParcelFileDescriptor.MODE_READ_WRITE | ParcelFileDescriptor.MODE_TRUNCATE)) {
                r.write(to, true);
            }
            byte[] bytes = new byte[(int) out.length()];
            try (FileInputStream i = new FileInputStream(out); java.io.DataInputStream d = new java.io.DataInputStream(i)) {
                d.readFully(bytes);
            }
            in.delete();
            out.delete();
            done.accept(Base64.encodeToString(bytes, Base64.NO_WRAP));
        } catch (SecurityException e) {
            ask(a, in, name, true, done, failed);
        } catch (Exception e) {
            in.delete();
            failed.accept("That PDF couldn’t be unlocked.");
        }
    }
}
