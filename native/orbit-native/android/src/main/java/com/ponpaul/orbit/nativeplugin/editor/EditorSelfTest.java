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
    /** the checks run once; a notebook opened after them is for the walkthrough's proof (Walk presses Next by itself) */
    static boolean ran;
    private final EditorScreen s;
    private final Handler h = new Handler(Looper.getMainLooper());
    private int saves;

    EditorSelfTest(EditorScreen s) { this.s = s; }

    static void log(String m) { Log.i("ORBITTEST", m); }

    void saved() { saves++; }
    private int picturesSent;
    void pictureSent() { picturesSent++; }
    private final java.util.List<String> recStates = new java.util.ArrayList<>();
    void recordingSeen(String st) { recStates.add(st); }

    private int strokes() {
        int n = 0;
        for (EdObj o : s.model.objs.values()) if (o.isStroke()) n++;
        return n;
    }

    /** a stylus line across the screen, through NotebookView.onTouchEvent */
    void swipe(float x1, float y1, float x2, float y2, int steps, int toolType) {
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

    /** a scratch-out: legs back and forth between x1 and x2, working down over y (as a hand scribbles out a word) */
    private void scribble(float x1, float y, float x2, int legs, int toolType) {
        int per = 40;
        float[] xy = new float[legs * per * 2 + 2];
        int n = 0;
        xy[n++] = x1; xy[n++] = y - 24;
        for (int l = 0; l < legs; l++) {
            float fx = l % 2 == 0 ? x1 : x2, tx = l % 2 == 0 ? x2 : x1;
            float fy = y - 24 + l * 8, ty = fy + 8;
            for (int i = 1; i <= per; i++) { float k = (float) i / per; xy[n++] = fx + (tx - fx) * k; xy[n++] = fy + (ty - fy) * k; }
        }
        path(xy, toolType);
    }

    /** a touch along a list of points (x, y pairs) */
    private void path(float[] xy, int toolType) {
        long t0 = SystemClock.uptimeMillis();
        MotionEvent.PointerProperties[] pp = {new MotionEvent.PointerProperties()};
        pp[0].id = 0;
        pp[0].toolType = toolType;
        int n = xy.length / 2;
        for (int i = 0; i < n; i++) {
            MotionEvent.PointerCoords[] pc = {new MotionEvent.PointerCoords()};
            pc[0].x = xy[i * 2];
            pc[0].y = xy[i * 2 + 1];
            pc[0].pressure = 0.5f;
            int action = i == 0 ? MotionEvent.ACTION_DOWN : i == n - 1 ? MotionEvent.ACTION_UP : MotionEvent.ACTION_MOVE;
            MotionEvent e = MotionEvent.obtain(t0, t0 + i * 30L, action, 1, pp, pc, 0, 0, 1, 1, 0, 0, 0, 0);
            s.pages.dispatchTouchEvent(e);
            e.recycle();
        }
    }

    /** two touches at once: a palm (finger, still) and the S Pen (a line); palmFirst says which lands first */
    private void palmAndPen(float px, float py, float x1, float y1, float x2, float y2, boolean palmFirst) {
        long t0 = SystemClock.uptimeMillis();
        MotionEvent.PointerProperties palm = new MotionEvent.PointerProperties();
        palm.id = 0; palm.toolType = MotionEvent.TOOL_TYPE_FINGER;
        MotionEvent.PointerProperties pen = new MotionEvent.PointerProperties();
        pen.id = 1; pen.toolType = MotionEvent.TOOL_TYPE_STYLUS;
        MotionEvent.PointerCoords pc = new MotionEvent.PointerCoords();
        pc.x = px; pc.y = py; pc.pressure = 0.6f; pc.size = 0.4f;
        int steps = 24;
        long t = t0;
        MotionEvent.PointerProperties first = palmFirst ? palm : pen, second = palmFirst ? pen : palm;
        MotionEvent.PointerCoords penAt = new MotionEvent.PointerCoords();
        penAt.x = x1; penAt.y = y1; penAt.pressure = 0.5f;
        // the first one down
        send(t0, t, MotionEvent.ACTION_DOWN, new MotionEvent.PointerProperties[]{first}, new MotionEvent.PointerCoords[]{palmFirst ? pc : penAt});
        if (!palmFirst) for (int i = 1; i <= 3; i++) {
            // the pen writes a little before the palm lands
            penAt.x = x1 + (x2 - x1) * i / steps; penAt.y = y1 + (y2 - y1) * i / steps;
            send(t0, t += 8, MotionEvent.ACTION_MOVE, new MotionEvent.PointerProperties[]{pen}, new MotionEvent.PointerCoords[]{penAt});
        }
        MotionEvent.PointerProperties[] both = {first, second};
        send(t0, t += 8, MotionEvent.ACTION_POINTER_DOWN | (1 << MotionEvent.ACTION_POINTER_INDEX_SHIFT), both, palmFirst ? new MotionEvent.PointerCoords[]{pc, penAt} : new MotionEvent.PointerCoords[]{penAt, pc});
        for (int i = palmFirst ? 1 : 4; i <= steps; i++) {
            MotionEvent.PointerCoords q = new MotionEvent.PointerCoords();
            q.x = x1 + (x2 - x1) * i / steps; q.y = y1 + (y2 - y1) * i / steps + (float) Math.sin(i * 0.5) * 10; q.pressure = 0.5f;
            penAt = q;
            send(t0, t += 8, MotionEvent.ACTION_MOVE, both, palmFirst ? new MotionEvent.PointerCoords[]{pc, q} : new MotionEvent.PointerCoords[]{q, pc});
        }
        // the pen lifts, then the palm
        int penIndex = palmFirst ? 1 : 0;
        send(t0, t += 8, MotionEvent.ACTION_POINTER_UP | (penIndex << MotionEvent.ACTION_POINTER_INDEX_SHIFT), both, palmFirst ? new MotionEvent.PointerCoords[]{pc, penAt} : new MotionEvent.PointerCoords[]{penAt, pc});
        send(t0, t + 8, MotionEvent.ACTION_UP, new MotionEvent.PointerProperties[]{palm}, new MotionEvent.PointerCoords[]{pc});
    }

    void send(long down, long at, int action, MotionEvent.PointerProperties[] pp, MotionEvent.PointerCoords[] pc) {
        MotionEvent e = MotionEvent.obtain(down, at, action, pp.length, pp, pc, 0, 0, 1, 1, 0, 0, 0, 0);
        s.pages.dispatchTouchEvent(e);
        e.recycle();
    }

    private int count(String type) {
        int n = 0;
        for (EdObj o : s.model.objs.values()) if (type.equals(o.type)) n++;
        return n;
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
            // the laser: shows while drawing, saves nothing, fades away
            s.pages.tool = "laser";
            int b = s.model.objs.size();
            int sv = saves;
            swipe(w * 0.25f, hgt * 0.35f, w * 0.7f, hgt * 0.38f, 30, MotionEvent.TOOL_TYPE_STYLUS);
            int shown = s.pages.laserShown();
            boolean nothingSaved = s.model.objs.size() == b;
            h.postDelayed(() -> {
                int left = s.pages.laserShown();
                boolean ok = shown > 10 && nothingSaved && left == 0;
                log(ok ? "laser PASS (" + shown + " points, faded)" : "laser FAIL (shown " + shown + ", saved " + !nothingSaved + ", left " + left + ", saves " + (saves - sv) + ")");
                s.pages.tool = s.cfg.penType;
            }, 1300);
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
            // shapes: drag a box
            s.pages.tool = "shape";
            int b = count("shape");
            path(new float[]{w * 0.3f, hgt * 0.72f, w * 0.4f, hgt * 0.76f, w * 0.5f, hgt * 0.8f}, MotionEvent.TOOL_TYPE_STYLUS);
            log(count("shape") == b + 1 ? "shape PASS" : "shape FAIL");
        });
        steps.add(() -> {
            // washi tape: drag a tape (stars on pink, scalloped), drawn here and kept with a picture for exports
            s.pages.tool = "tape";
            try { s.cfg.shape.put("tapeKind", "washi"); } catch (Exception ignored) {}
            Washi st = new Washi();
            st.top.pattern = "stars"; st.top.base = "#f9c6d6"; st.top.ink = "#d9425f"; st.edgeTop = "scallop"; st.edgeBottom = "scallop"; st.stickers = "few";
            s.pages.setWashiStyle(st);
            int b = 0;
            for (EdObj o : s.model.objs.values()) if (NotebookView.isWashi(o)) b++;
            path(new float[]{w * 0.55f, hgt * 0.74f, w * 0.65f, hgt * 0.75f, w * 0.8f, hgt * 0.77f}, MotionEvent.TOOL_TYPE_STYLUS);
            int n = 0;
            boolean pic = false;
            for (EdObj o : s.model.objs.values()) if (NotebookView.isWashi(o)) { n++; org.json.JSONObject d = o.j.optJSONObject("data"); if (d != null && d.optString("preview").length() > 100) pic = true; }
            log(n == b + 1 && pic ? "washi tape PASS" : "washi tape FAIL (" + (n - b) + " tapes, picture " + pic + ")");
            s.pages.tool = s.cfg.penType;
        });
        steps.add(() -> {
            // lasso around the written lines, then move them
            s.pages.tool = "lasso";
            float l = w * 0.2f, r = w * 0.75f, t = hgt * 0.4f, bo = hgt * 0.62f;
            path(new float[]{l, t, r, t, r, bo, l, bo, l, t + 2}, MotionEvent.TOOL_TYPE_STYLUS);
            int n = s.pages.sel.size();
            log(n >= 2 ? "lasso PASS (" + n + " selected)" : "lasso FAIL (" + n + ")");
            if (n > 0) {
                String id = s.pages.sel.get(0);
                double x0 = s.model.objs.get(id).x;
                android.graphics.RectF box = s.pages.screenBox();
                path(new float[]{box.centerX(), box.centerY(), box.centerX() + 40, box.centerY() + 10, box.centerX() + 80, box.centerY() + 20}, MotionEvent.TOOL_TYPE_STYLUS);
                double x1 = s.model.objs.get(id).x;
                log(x1 > x0 + 5 ? "lasso move PASS" : "lasso move FAIL (" + x0 + " → " + x1 + ")");
            }
        });
        steps.add(() -> {
            // text: tap, type, done
            s.pages.clearSelection();
            s.pages.tool = "text";
            int b = count("text");
            path(new float[]{w * 0.3f, hgt * 0.3f, w * 0.3f, hgt * 0.3f}, MotionEvent.TOOL_TYPE_FINGER);
            s.typeForTest("Hello from Android");
            log(count("text") == b + 1 ? "text PASS" : "text FAIL (" + (count("text") - b) + ")");
            s.pages.tool = s.cfg.penType;
        });
        steps.add(() -> {
            // palm rejection: a palm resting first, then the S Pen writes; and a palm landing while the pen writes
            s.pages.tool = s.cfg.penType;
            int b = strokes();
            palmAndPen(w * 0.85f, hgt * 0.86f, w * 0.25f, hgt * 0.84f, w * 0.6f, hgt * 0.84f, true);
            int one = strokes() - b;
            palmAndPen(w * 0.85f, hgt * 0.9f, w * 0.25f, hgt * 0.88f, w * 0.6f, hgt * 0.88f, false);
            int two = strokes() - b;
            log(one == 1 && two == 2 ? "palm rejection PASS" : "palm rejection FAIL (palm first " + one + ", palm later " + (two - one) + ")");
        });
        steps.add(() -> {
            // a picture (as if picked from Photos): made here, stored by the web app, back on the page as a picture
            int b = count("image");
            try {
                java.io.File f = new java.io.File(s.getContext().getCacheDir(), "selftest-picture.jpg");
                android.graphics.Bitmap bm = android.graphics.Bitmap.createBitmap(1600, 1200, android.graphics.Bitmap.Config.ARGB_8888);
                android.graphics.Canvas c = new android.graphics.Canvas(bm);
                c.drawColor(android.graphics.Color.rgb(255, 214, 102));
                android.graphics.Paint pt = new android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG);
                pt.setColor(android.graphics.Color.rgb(52, 120, 246));
                c.drawCircle(800, 600, 400, pt);
                try (java.io.FileOutputStream out = new java.io.FileOutputStream(f)) { bm.compress(android.graphics.Bitmap.CompressFormat.JPEG, 90, out); }
                bm.recycle();
                s.addPicture(android.net.Uri.fromFile(f));
            } catch (Exception e) { log("picture FAIL " + e); return; }
            h.postDelayed(() -> log(count("image") == b + 1 ? "picture PASS" : "picture FAIL (sent " + picturesSent + ", added " + (count("image") - b) + ")"), 3000);
        });
        steps.add(() -> {
            // record: the button asks the web app to record; it answers recording (or a message if the microphone is off)
            recStates.clear();
            s.toggleRecordingForTest();
            h.postDelayed(() -> {
                boolean on = s.recording;
                if (on) s.toggleRecordingForTest();
                log(!recStates.isEmpty() ? "record PASS (" + String.join(",", recStates) + ")" : "record FAIL (no answer)");
            }, 6000);
        });
        steps.add(() -> {
            // scratch to erase: a word written, then scribbled out (back and forth over it) — both gone; a wavy line stays
            s.pages.clearSelection();
            s.pages.tool = s.cfg.penType;
            int b = strokes();
            float y = hgt * 0.62f;
            java.util.Set<String> had = new java.util.HashSet<>(s.model.objs.keySet());
            swipe(w * 0.3f, y, w * 0.5f, y, 20, MotionEvent.TOOL_TYPE_STYLUS);
            int written = strokes() - b;
            String word = null;
            for (String id : s.model.objs.keySet()) if (!had.contains(id) && s.model.objs.get(id).isStroke()) word = id;
            int sc = s.pages.scratched;
            scribble(w * 0.28f, y, w * 0.52f, 7, MotionEvent.TOOL_TYPE_STYLUS);
            // the word is gone and the scribble left nothing (ink written earlier under it may go too: on big screens it does)
            boolean gone = word != null && !s.model.objs.containsKey(word) && s.pages.scratched == sc + 1 && strokes() <= b;
            int afterScratch = strokes();
            swipe(w * 0.3f, y + 60, w * 0.6f, y + 60, 24, MotionEvent.TOOL_TYPE_STYLUS);
            boolean kept = strokes() == afterScratch + 1;
            log(written == 1 && gone && kept ? "scratch erase PASS" : "scratch erase FAIL (written " + written + ", word gone " + (word != null && !s.model.objs.containsKey(word)) + ", left " + (strokes() - b) + ", scratched " + (s.pages.scratched - sc) + ")");
            // undo twice: the wavy line goes, then the scratch-out (the word is back)
            s.model.undo();
            s.model.undo();
            log(strokes() == b + 1 ? "scratch undo PASS" : "scratch undo FAIL (" + (strokes() - b) + ")");
        });
        steps.add(() -> {
            // stickers: the sheet opens, Orbit's packs come from the web app, one tap puts a sticker on the page
            int b = count("image");
            waiting++;
            StickerPanel sp = s.openStickers();
            final int[] tries = {0};
            Runnable[] wait = new Runnable[1];
            wait[0] = () -> {
                if (sp.placeFirstForTest()) {
                    h.postDelayed(() -> log(count("image") == b + 1 ? "sticker PASS" : "sticker FAIL (added " + (count("image") - b) + ")"), 3000);
                    waiting--;
                } else if (++tries[0] < 75) h.postDelayed(wait[0], 400);
                else { log("sticker FAIL (no packs)"); s.ui.closeAll(); waiting--; }
            };
            h.postDelayed(wait[0], 400);
        });
        steps.add(() -> {
            // a calendar widget and a task card: made here, their pictures drawn by the web app
            String cal = s.insertItem("calendar", new org.json.JSONObject());
            RefPicker rp = s.openRef("task");
            final int[] tries = {0};
            Runnable[] wait = new Runnable[1];
            int tasksBefore = count("task");
            waiting++;
            wait[0] = () -> {
                if (rp.pickFirstForTest()) {
                    final int[] looks = {0};
                    Runnable[] look = new Runnable[1];
                    look[0] = () -> {
                        boolean calOk = cal != null && s.pages.snaps.containsKey(cal);
                        String made = null;
                        for (EdObj o : s.model.objs.values()) if ("task".equals(o.type)) made = o.id;
                        boolean cardOk = count("task") == tasksBefore + 1 && made != null && s.pages.snaps.containsKey(made);
                        if (!(calOk && cardOk) && ++looks[0] < 40) { h.postDelayed(look[0], 500); return; }
                        log(calOk && cardOk ? "cards and widgets PASS" : "cards and widgets FAIL (calendar " + (cal != null) + " drawn " + calOk + ", task cards +" + (count("task") - tasksBefore) + " drawn " + cardOk + ")");
                        waiting--;
                    };
                    h.postDelayed(look[0], 1500);
                } else if (++tries[0] < 60) h.postDelayed(wait[0], 400);
                else { log("cards and widgets FAIL (no task list)"); s.ui.closeAll(); waiting--; }
            };
            h.postDelayed(wait[0], 400);
        });
        steps.add(() -> {
            // a finger scrolls (it doesn't write) with the default setting
            int b = strokes();
            swipe(w * 0.5f, hgt * 0.7f, w * 0.5f, hgt * 0.4f, 20, MotionEvent.TOOL_TYPE_FINGER);
            log(strokes() == b ? "finger scrolls PASS" : "finger scrolls FAIL (it wrote)");
            s.pages.goTo(0, false);
            log(s.pages.currentPageTopVisible() ? "back to page 1 PASS" : "back to page 1 FAIL");
        });
        steps.add(() -> {
            s.model.flush();
            tourWhenReady();
        });
        for (int i = 0; i < steps.size(); i++) h.postDelayed(steps.get(i), 9000L + i * 3500L);
    }
    /** checks still waiting for the web app (stickers, cards) */
    private int waiting;
    private void tourWhenReady() {
        if (waiting > 0) { h.postDelayed(this::tourWhenReady, 500); return; }
        s.pages.clearSelection();
        tour();
    }
    private void finish() {
            ran = true;
            log("android editor checks done");
            // back to the library (the native sidebar), then its Notebooks page
            // (the workflow draws a real S Pen line once it sees "checks done", then this closes)
            h.postDelayed(() -> {
                s.model.flush();
                s.close("back");
                h.postDelayed(() -> { if (OrbitShell.current != null) OrbitShell.current.selfTestNotebooks(); }, 4000);
            }, 8000);
    }

    // MARK: every button and panel, pressed by its label, with a picture of each

    /** "tap:Label" presses it, "?Label" too if it's there, "snap:name" takes a picture, "close" closes what's open */
    private static final String[] TOUR = {
        "snap:page", "bar:bottom", "snap:bar-bottom", "bar:left", "snap:bar-left", "bar:right", "bar:mini", "snap:bar-mini", "tap:Show the toolbar", "bar:top", "snap:bar-top",
        "tap:Pen", "tap:Pen", "snap:pen", "close", "tap:Highlighter", "tap:Highlighter", "snap:highlighter", "close", "tap:Eraser", "tap:Eraser", "snap:eraser", "close",
        "tap:Shapes", "tap:Shapes", "snap:shapes", "close", "tap:Underline", "tap:Underline", "snap:underline", "close", "tap:Washi tape", "tap:Washi tape", "snap:tape", "close",
        "tap:Laser pointer", "snap:laser", "tap:Connector", "snap:connector", "tap:Ruler", "snap:ruler", "tap:Ruler", "tap:Text", "tap:Text", "snap:text", "close",
        "tap:Select", "tap:Select all on this page", "snap:selected", "more", "snap:selected-more", "close", "clear", "tap:Pan", "snap:hand", "tap:Pen", "tap:Add colour", "snap:colours", "close",
        "tap:Image", "snap:pictures", "close", "tap:Insert", "snap:insert", "tap:Signature", "snap:signature", "close", "tap:Insert", "tap:Calculator", "snap:calculator", "tap:MENU", "snap:calc-modes", "tap:Pharmacy", "wait", "snap:pharmacy", "tap:MENU", "tap:Calculate", "tap:Close calculator",
        "tap:Pages", "wait", "snap:pages", "?All pages", "wait", "snap:pages-grid", "tap:Choose pages", "snap:pages-choose", "tap:Done", "tap:Add pages", "snap:add-pages", "close", "tap:This page", "snap:page-menu", "close", "?Close pages",
        "tap:More", "snap:more", "tap:Export / Share…", "snap:export", "close", "tap:More", "tap:Layers…", "snap:layers", "close", "tap:More", "tap:Recordings…", "wait", "snap:recordings", "close",
        "tap:More", "tap:Focus", "wait", "snap:focus", "close", "tap:More", "tap:Toolbar settings…", "snap:bar-settings", "close", "tap:More", "tap:Search", "type:hello", "wait", "snap:search", "tap:Close search",
        "tap:More", "tap:Invert colours", "wait", "snap:inverted", "tap:More", "tap:Invert colours", "tap:More", "tap:Present", "snap:present", "back", "tap:More", "tap:Full screen", "snap:full", "tap:Leave full screen",
        "words", "snap:typing", "back", "zoom", "wait", "snap:zoomed", "fit", "video", "wait", "wait", "wait", "snap:video", "?Close player", "gif", "wait", "wait", "snap:gif-1", "snap:gif-2", "pdf", "wait", "wait", "snap:pdf", "pdfword", "wait", "wait", "snap:pdf-word", "tap:Highlight #ffcc00", "snap:pdf-marked"};
    private int at, pressed, missed;
    private void tour() { at = 0; next(); }
    private void next() {
        if (at >= TOUR.length) { log(missed == 0 ? "every button PASS (" + pressed + " pressed)" : "every button FAIL (" + missed + " missing)"); new EditorProof(s, this).run(this::finish); return; }
        String t = TOUR[at++];
        long wait = 420;
        try {
            if (t.startsWith("snap:")) { log("snap ed-" + t.substring(5)); wait = 2400; }
            else if (t.startsWith("bar:")) { if (t.endsWith("mini")) s.bar.shrink(true); else s.bar.move(t.substring(4)); }
            else if (t.equals("close")) s.ui.closeAll();
            else if (t.equals("back")) s.back();
            else if (t.equals("clear")) s.pages.clearSelection();
            else if (t.equals("more")) s.selection.more(s.bar, null);
            else if (t.equals("wait")) wait = 1600;
            else if (t.startsWith("type:")) s.search.typeForTest(t.substring(5));
            else if (t.equals("words")) { s.setTool("text"); s.typing.start(s.page(), 90, 300, null); s.typing.type("Typing ภาษาไทย on Android"); wait = 1500; }
            else if (t.equals("zoom")) { s.setTool(s.cfg.penType); s.pages.zoomBy(3.4f); }
            else if (t.equals("fit")) s.pages.fitWidth();
            else if (t.equals("video")) s.cmd("focus", "action", "video", "videoId", "selftest-video");
            else if (t.equals("gif")) { s.pages.clearSelection(); s.pages.goTo(1, false); }
            else if (t.equals("pdf")) { s.pages.clearSelection(); s.pages.goTo(s.cfg.pages.size() - 1, false); }
            else if (t.equals("pdfword")) s.pdfText.hold(s.cfg.pages.get(s.cfg.pages.size() - 1), 100, 96, () -> log("pdf words FAIL (no word there)"));
            else {
                boolean maybe = t.startsWith("?");
                String label = maybe ? t.substring(1) : t.substring(4);
                android.view.View v = find(s, label);
                if (v != null) { v.performClick(); pressed++; }
                else if (!maybe) { missed++; log("button missing FAIL " + label); }
            }
        } catch (Throwable e) { missed++; log("button FAIL " + t + " " + e); }
        h.postDelayed(this::next, wait);
    }
    private static android.view.View find(android.view.View v, String label) {
        if (v.getVisibility() != android.view.View.VISIBLE) return null;
        if (v instanceof android.view.ViewGroup) { android.view.ViewGroup g = (android.view.ViewGroup) v; for (int i = g.getChildCount() - 1; i >= 0; i--) { android.view.View f = find(g.getChildAt(i), label); if (f != null) return f; } }
        CharSequence d = v.getContentDescription();
        return d != null && (d.toString().equals(label) || d.toString().startsWith(label + " (")) && v.hasOnClickListeners() ? v : null;
    }
}
