package com.ponpaul.orbit.nativeplugin;

import android.app.Activity;
import android.app.KeyguardManager;
import android.content.Context;
import android.content.Intent;
import java.util.HashSet;
import java.util.Set;

/** locked notebooks open with the phone's own fingerprint, face or screen lock (the iPad uses Face ID or its lock
 *  password). One that was opened stays open until Samut goes to the background. */
final class NotebookLock {
    private NotebookLock() {}
    static final Set<String> unlocked = new HashSet<>();

    interface Answer { void done(boolean ok); }

    /** is there a screen lock to ask for? */
    static boolean possible(Context c) {
        KeyguardManager k = (KeyguardManager) c.getSystemService(Context.KEYGUARD_SERVICE);
        return k != null && k.isDeviceSecure();
    }

    /** Android 11 and later: the system's own sheet */
    static void ask(Activity a, String title, Answer then) {
        if (android.os.Build.VERSION.SDK_INT < 30) return;
        new android.hardware.biometrics.BiometricPrompt.Builder(a)
            .setTitle("“" + title + "” is locked")
            .setSubtitle("Use your fingerprint, face or screen lock")
            .setAllowedAuthenticators(android.hardware.biometrics.BiometricManager.Authenticators.BIOMETRIC_WEAK | android.hardware.biometrics.BiometricManager.Authenticators.DEVICE_CREDENTIAL)
            .build()
            .authenticate(new android.os.CancellationSignal(), a.getMainExecutor(), new android.hardware.biometrics.BiometricPrompt.AuthenticationCallback() {
                @Override public void onAuthenticationSucceeded(android.hardware.biometrics.BiometricPrompt.AuthenticationResult r) { then.done(true); }
                @Override public void onAuthenticationError(int code, CharSequence text) { then.done(false); }
            });
    }

    /** older Android: the screen lock's own page */
    static Intent page(Context c, String title) {
        KeyguardManager k = (KeyguardManager) c.getSystemService(Context.KEYGUARD_SERVICE);
        return k == null ? null : k.createConfirmDeviceCredentialIntent("“" + title + "” is locked", "Use your screen lock");
    }
}
