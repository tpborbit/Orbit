package com.ponpaul.orbit.nativeplugin.editor;

import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.util.Log;
import android.view.MotionEvent;
import java.util.ArrayList;
import java.util.List;

/** the Android emulator's self-test (CI only, launched with --ez orbit_selftest true): writes, erases, undoes and
 *  zooms with made-up S Pen touches through the real touch code, and logs "ORBITTEST" lines */
final class EditorSelfTest {
    static boolean on;
    private final EditorScreen s;
    private final Handler h = new Handler(Looper.getMainLooper());
    private int saves;

    EditorSelfTest(EditorScreen s) { this.s = s; }

    static void log(String m) { Log.i("ORBITTEST", m); }

    void saved() { saves++; }

    private int strokes() {
        int n = 0;
        for (EdObj o : s.model.objs.values()) if (o.isStroke()) n++;
        return n;
    }

    /** a stylus line across the screen, through NotebookView.onTouchEvent */
    private void swipe(float x1, float y1, float x2, float y2, int steps, int toolType) {
        long t0 = SystemClock.uptimeMillis();
        MotionEvent.PointerProperties[] pp = {new MotionEvent.PointerProperties()};
        pp[0].id = 0;
        pp[0].toolType = toolType;
        for (int i = 0; i <= steps; i++) {
            float k = (float) i / steps;
            MotionEvent.PointerCoords[] pc = {new MotionEvent.PointerCoords()};
            pc[0].x = x1 + (x2 - x1) * k;
            pc[0].y = y1 + (y2 - y1) * k + (float) Math.sin(k * 12) * 18;
            pc[0].pressure = 0.3f + 0.5f * (float) Math.sin(k * Math.PI);
            pc[0].size = 0.1f;
            int action = i == 0 ? MotionEvent.ACTION_DOWN : i == steps ? MotionEvent.ACTION_UP : MotionEvent.ACTION_MOVE;
            MotionEvent e = MotionEvent.obtain(t0, t0 + i * 8L, action, 1, pp, pc, 0, 0, 1, 1, 0, 0, 0, 0);
            s.pages.dispatchTouchEvent(e);
            e.recycle();
        }
    }

    void run() {
        log("android editor open: " + s.cfg.pages.size() + " pages, " + s.model.objs.size() + " items");
        final int w = s.pages.getWidth(), hgt = s.pages.getHeight();
        final List<Runnable> steps = new ArrayList<>();
        final int[] before = new int[1];
        steps.add(() -> {
            log("step write");
            before[0] = strokes();
            s.pages.tool = s.cfg.penType;
            swipe(w * 0.25f, hgt * 0.45f, w * 0.7f, hgt * 0.47f, 40, MotionEvent.TOOL_TYPE_STYLUS);
            swipe(w * 0.25f, hgt * 0.55f, w * 0.7f, hgt * 0.57f, 40, MotionEvent.TOOL_TYPE_STYLUS);
            int n = strokes() - before[0];
            log(n == 2 ? "write PASS (2 strokes)" : "write FAIL (" + n + " strokes)");
        });
        steps.add(() -> {
            s.pages.tool = "highlighter";
            int b = strokes();
            swipe(w * 0.25f, hgt * 0.65f, w * 0.7f, hgt * 0.65f, 30, MotionEvent.TOOL_TYPE_STYLUS);
            log(strokes() == b + 1 ? "highlighter PASS" : "highlighter FAIL");
            log(saves > 0 ? "saved to the web app PASS (" + saves + " batches)" : "saved to the web app FAIL");
        });
        steps.add(() -> {
            log("step erase");
            s.cfg.eraserMode = "stroke";
            s.pages.tool = "eraser";
            int b = strokes();
            swipe(w * 0.45f, hgt * 0.40f, w * 0.47f, hgt * 0.60f, 30, MotionEvent.TOOL_TYPE_STYLUS);
            int n = b - strokes();
            log(n >= 1 ? "erase PASS (" + n + " gone)" : "erase FAIL (" + n + ")");
            s.model.undo();
            log(strokes() == b ? "undo erase PASS" : "undo erase FAIL (" + strokes() + " vs " + b + ")");
        });
        steps.add(() -> {
            s.cfg.eraserMode = "partial";
            s.pages.tool = "eraser";
            int b = strokes();
            swipe(w * 0.47f, hgt * 0.43f, w * 0.48f, hgt * 0.50f, 20, MotionEvent.TOOL_TYPE_STYLUS);
            int n = strokes() - b;
            log(n >= 1 ? "partial erase PASS (+" + n + " pieces)" : "partial erase FAIL (" + n + ")");
            s.pages.tool = s.cfg.penType;
        });
        steps.add(() -> {
            // a finger scrolls (it doesn't write) with the default setting
            int b = strokes();
            swipe(w * 0.5f, hgt * 0.7f, w * 0.5f, hgt * 0.4f, 20, MotionEvent.TOOL_TYPE_FINGER);
            log(strokes() == b ? "finger scrolls PASS" : "finger scrolls FAIL (it wrote)");
            s.pages.goTo(0, false);
        });
        steps.add(() -> {
            s.model.flush();
            log("android self-test done");
        });
        for (int i = 0; i < steps.size(); i++) h.postDelayed(steps.get(i), 3000L + i * 2500L);
    }
}
