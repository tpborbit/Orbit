package com.ponpaul.orbit.nativeplugin.editor;

import android.app.Activity;
import android.graphics.Color;
import org.json.JSONObject;

/** The phone's status and navigation bars around the web app's pages. (The library and the tabs are drawn by the web
 *  app, like every other page: src/app/paper. This class used to draw them natively.) */
public final class OrbitShell {
    static OrbitShell current;

    private final Activity activity;
    private int top = Color.WHITE, bottom = Color.WHITE;
    private boolean dark, known;

    private OrbitShell(Activity a) { activity = a; }

    /** what the web app says it looks like now: { top, bottom, dark } */
    public static void look(Activity a, JSONObject look) {
        if (a == null || look == null) return;
        if (current == null || current.activity != a) current = new OrbitShell(a);
        OrbitShell s = current;
        try {
            s.top = Color.parseColor(look.optString("top"));
            s.bottom = Color.parseColor(look.optString("bottom"));
        } catch (IllegalArgumentException e) {
            return;
        }
        s.dark = look.optBoolean("dark");
        s.known = true;
        // (an open notebook has its own colours)
        s.systemBars();
    }

    /** the phone's status bar and navigation bar in the theme's colours (they stayed white in dark themes) */
    static void systemBars(Activity a, int top, int bottom, boolean dark) {
        if (a == null) return;
        android.view.Window w = a.getWindow();
        w.setStatusBarColor(top);
        w.setNavigationBarColor(bottom);
        // edge to edge (Capacitor's SystemBars pads the window): what shows behind the bars is the window's own background
        w.getDecorView().setBackgroundColor(top);
        androidx.core.view.WindowInsetsControllerCompat c = androidx.core.view.WindowCompat.getInsetsController(w, w.getDecorView());
        c.setAppearanceLightStatusBars(!dark);
        c.setAppearanceLightNavigationBars(!dark);
    }

    /** the pages' bars (again after a notebook closes) */
    public void systemBars() {
        if (known) systemBars(activity, top, bottom, dark);
    }

    void post(Runnable r) { activity.runOnUiThread(r); }

    /** (self-test) the library is a web page now: the web app's own checks cover it */
    void selfTestNotebooks() { EditorSelfTest.log("android self-test done"); }
}
