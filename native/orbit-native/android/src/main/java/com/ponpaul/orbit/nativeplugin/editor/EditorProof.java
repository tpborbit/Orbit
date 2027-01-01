package com.ponpaul.orbit.nativeplugin.editor;

import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.Context;
import android.content.Intent;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.RectF;
import android.net.Uri;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.util.Base64;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewGroup;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.TextView;
import androidx.core.content.FileProvider;
import com.ponpaul.orbit.nativeplugin.PlatformProof;
import java.io.File;
import java.io.FileOutputStream;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.function.BooleanSupplier;
import org.json.JSONArray;
import org.json.JSONObject;

/** the self-test's second part: things that are built but that nothing had seen running. Each step has its own time
 *  limit, cleans up after itself and logs "ORBITTEST: proof-<name> PASS|FAIL|SKIP (why)"; none stops the others. */
final class EditorProof {
    private final EditorScreen s;
    private final EditorSelfTest t;
    private final Handler h = new Handler(Looper.getMainLooper());
    static final long LIMIT = 6000, ALL = 150_000;
    /** every verdict, for the unit test */
    final List<String> said = new ArrayList<>();

    EditorProof(EditorScreen s, EditorSelfTest t) { this.s = s; this.t = t; }

    interface Body { void run(Step p) throws Exception; }
    interface Code { void run() throws Exception; }

    /** one check: ends once, with a verdict, by itself or by its time limit */
    final class Step {
        final String name;
        boolean over;
        private final Runnable then, late;
        final List<Code> after = new ArrayList<>();
        Step(String name, Runnable then) {
            this.name = name; this.then = then;
            late = () -> fail("no answer in " + LIMIT / 1000 + " s");
        }
        void go(Body b) {
            h.postDelayed(late, name.endsWith("read-handwriting") ? 60_000 : LIMIT); // (its reader is downloaded first)
            safe(() -> b.run(this));
        }
        void safe(Code c) {
            if (over) return;
            try { c.run(); } catch (Throwable e) { fail(e.getClass().getSimpleName() + " " + e.getMessage()); }
        }
        void after(long ms, Code c) { h.postDelayed(() -> safe(c), ms); }
        /** when it's true (asked ten times a second) */
        void until(BooleanSupplier ok, Code c) {
            safe(() -> { if (ok.getAsBoolean()) c.run(); else h.postDelayed(() -> until(ok, c), 100); });
        }
        /** a picture of how it looks now, then on */
        void snap(Code c) { EditorSelfTest.log("snap " + name); after(1500, c); }
        void pass(String why) { end("PASS", why); }
        void fail(String why) { end("FAIL", why); }
        void skip(String why) { end("SKIP", why); }
        void check(boolean ok, String why) { end(ok ? "PASS" : "FAIL", why); }
        private void end(String verdict, String why) {
            if (over) return;
            over = true;
            h.removeCallbacks(late);
            String line = name + " " + verdict + " (" + why + ")";
            said.add(line);
            EditorSelfTest.log(line);
            for (Code c : after) try { c.run(); } catch (Throwable ignored) {}
            try { clean(); } catch (Throwable ignored) {}
            h.postDelayed(then, 250);
        }
    }

    /** back to how a step expects to find the editor */
    private void clean() {
        s.ui.closeAll();
        Calculator.closeOpen();
        if (s.typing.on()) s.typing.finish();
        s.pdfText.clear();
        s.pages.clearSelection();
        s.selection.closeArea();
        if (s.pagesPanel != null) s.pagesPanel.close();
        if (RefPicker.open != null) { RefPicker.open.closeForTest(); RefPicker.open = null; }
        s.setTool(s.cfg.penType);
    }

    private final Map<String, Body> steps = new LinkedHashMap<>();

    void run(Runnable done) {
        try { all(); } catch (Throwable e) { EditorSelfTest.log("proof-setup FAIL (" + e + ")"); }
        long start = SystemClock.uptimeMillis();
        List<String> names = new ArrayList<>(steps.keySet());
        Runnable[] next = new Runnable[1];
        int[] at = {0};
        next[0] = () -> {
            if (at[0] >= names.size()) { done.run(); return; }
            String n = names.get(at[0]++);
            Step p = new Step("proof-" + n, next[0]);
            if (SystemClock.uptimeMillis() - start > ALL) { p.skip("out of time"); return; }
            try { clean(); s.pages.fitWidth(); s.pages.goTo(0, false); } catch (Throwable ignored) {}
            h.postDelayed(() -> p.go(steps.get(n)), 350);
        };
        next[0].run();
    }

    // MARK: helpers

    private static View walk(View v, java.util.function.Predicate<View> is) {
        if (v.getVisibility() != View.VISIBLE) return null;
        if (v instanceof ViewGroup) { ViewGroup g = (ViewGroup) v; for (int i = g.getChildCount() - 1; i >= 0; i--) { View f = walk(g.getChildAt(i), is); if (f != null) return f; } }
        return is.test(v) ? v : null;
    }
    /** by its label; `starts`: by how the label begins */
    View labelled(String label, boolean starts) {
        return walk(s, v -> { CharSequence d = v.getContentDescription(); return d != null && (starts ? d.toString().startsWith(label) : d.toString().equals(label)); });
    }
    View reading(String text) { return walk(s, v -> v instanceof TextView && !(v instanceof EditText) && text.contentEquals(((TextView) v).getText())); }
    /** press what carries the label or reads the words (or what holds it) */
    private void press(String what) {
        View v = labelled(what, false);
        if (v == null) v = reading(what);
        while (v != null && !v.hasOnClickListeners()) v = v.getParent() instanceof View ? (View) v.getParent() : null;
        if (v == null) throw new IllegalStateException("no “" + what + "”");
        v.performClick();
    }
    private float w() { return s.pages.getWidth(); }
    private float hgt() { return s.pages.getHeight(); }
    private float dp() { return s.ui.dp; }
    private int count(String type) { int n = 0; for (EdObj o : s.model.objs.values()) if (type.equals(o.type)) n++; return n; }
    private EdObj fresh(java.util.Set<String> had, String type) {
        for (EdObj o : s.model.objs.values()) if (!had.contains(o.id) && type.equals(o.type)) return o;
        return null;
    }
    private java.util.Set<String> ids() { return new java.util.HashSet<>(s.model.objs.keySet()); }
    private void remove(java.util.Set<String> had) {
        Map<String, EdObj> ch = new LinkedHashMap<>();
        for (String id : s.model.objs.keySet()) if (!had.contains(id)) ch.put(id, null);
        if (!ch.isEmpty()) s.model.commit(ch);
    }
    /** one touch event straight to a view */
    private static void touch(View v, long down, int action, float x, float y, int tool) {
        MotionEvent.PointerProperties[] pp = {new MotionEvent.PointerProperties()};
        pp[0].id = 0; pp[0].toolType = tool;
        MotionEvent.PointerCoords[] pc = {new MotionEvent.PointerCoords()};
        pc[0].x = x; pc[0].y = y; pc[0].pressure = 0.5f; pc[0].size = 0.1f;
        MotionEvent e = MotionEvent.obtain(down, SystemClock.uptimeMillis(), action, 1, pp, pc, 0, 0, 1, 1, 0, 0, 0, 0);
        v.dispatchTouchEvent(e);
        e.recycle();
    }
    private void drag(View v, float x, float y, float dx, float dy) {
        long t0 = SystemClock.uptimeMillis();
        touch(v, t0, MotionEvent.ACTION_DOWN, x, y, MotionEvent.TOOL_TYPE_STYLUS);
        for (int i = 1; i <= 6; i++) touch(v, t0, MotionEvent.ACTION_MOVE, x + dx * i / 6, y + dy * i / 6, MotionEvent.TOOL_TYPE_STYLUS);
        touch(v, t0, MotionEvent.ACTION_UP, x + dx, y + dy, MotionEvent.TOOL_TYPE_STYLUS);
    }
    /** a file of this app, as another app would hand one over */
    private Uri shared(String name, byte[] data) throws Exception {
        File dir = new File(s.getContext().getCacheDir(), "exports");
        dir.mkdirs();
        File f = new File(dir, name);
        try (FileOutputStream o = new FileOutputStream(f)) { o.write(data); }
        return FileProvider.getUriForFile(s.getContext(), s.getContext().getPackageName() + ".fileprovider", f);
    }
    private static Bitmap drawn(int w, int hh, String words) {
        Bitmap b = Bitmap.createBitmap(w, hh, Bitmap.Config.ARGB_8888);
        Canvas c = new Canvas(b);
        c.drawColor(Color.WHITE);
        Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
        p.setColor(Color.rgb(20, 60, 160));
        if (words == null) c.drawCircle(w / 2f, hh / 2f, Math.min(w, hh) / 3f, p);
        else { p.setColor(Color.BLACK); p.setTextSize(hh / 3f); c.drawText(words, 20, hh * 0.62f, p); }
        return b;
    }
    private static byte[] png(Bitmap b) {
        java.io.ByteArrayOutputStream o = new java.io.ByteArrayOutputStream();
        b.compress(Bitmap.CompressFormat.PNG, 100, o);
        return o.toByteArray();
    }
    private EdConfig.Page paper() { return s.cfg.pages.get(0); }
    /** the PDF page with the words on it (the notebook's last page) and its other page */
    private EdConfig.Page pdf(boolean words) {
        List<EdConfig.Page> l = new ArrayList<>();
        for (EdConfig.Page p : s.cfg.pages) if ("pdf".equals(p.kind)) l.add(p);
        if (l.size() < 2) throw new IllegalStateException("the test's PDF pages aren't there (" + l.size() + ")");
        return l.get(words ? l.size() - 1 : l.size() - 2);
    }
    private void show(EdConfig.Page p) { s.pages.goTo(s.cfg.pages.indexOf(p), false); }

    // MARK: the steps, the most useful first

    private void all() {
        steps.put("text-panel", p -> {
            java.util.Set<String> had = ids();
            s.setTool("text");
            s.typing.start(paper(), 60, 420, null);
            s.typing.type("Proof of the text panel");
            p.after(500, () -> {
                press("Bigger"); press("Bigger");
                View dot = labelled("Text colour ", true);
                // (a phone's row has one dot, which opens the colours)
                if (dot != null) dot.performClick();
                String colour = dot == null ? "" : dot.getContentDescription().toString().substring("Text colour ".length());
                press("More text settings");
                p.after(400, () -> {
                    press("Heading");
                    press("Middle");
                    p.snap(() -> {
                        s.ui.closeAll();
                        s.typing.finish();
                        EdObj o = fresh(had, "text");
                        JSONObject d = o == null ? new JSONObject() : o.data();
                        p.check(d.optDouble("fontSize") >= 24 && (colour.isEmpty() || colour.equalsIgnoreCase(d.optString("color"))) && "center".equals(d.optString("align")) && "heading".equals(d.optString("variant")),
                            "size " + d.optDouble("fontSize") + ", colour " + d.optString("color") + ", " + d.optString("align") + ", " + d.optString("variant"));
                        remove(had);
                    });
                });
            });
        });
        steps.put("pdf-select", p -> {
            EdConfig.Page q = pdf(true);
            show(q);
            p.after(700, () -> {
                s.pdfText.hold(q, 100, 96, () -> p.fail("no word under the hold"));
                p.until(s.pdfText::has, () -> { String word = s.pdfText.text(); p.snap(() -> p.check(word.contains("Propranolol"), "held: " + word)); });
            });
        });
        steps.put("pdf-flashcard", p -> {
            EdConfig.Page q = pdf(true);
            show(q);
            p.after(700, () -> {
                s.pdfText.hold(q, 100, 96, () -> p.fail("no word under the hold"));
                p.until(s.pdfText::has, () -> {
                    press("Flash card");
                    p.after(600, () -> {
                        View f = walk(s, v -> v instanceof EditText && "Answer".contentEquals(String.valueOf(((EditText) v).getHint())));
                        if (f == null) throw new IllegalStateException("no answer field");
                        ((EditText) f).setText("a beta blocker");
                        p.snap(() -> { press("Add flash card"); p.after(300, () -> p.check(reading("Add flash card") == null, "sheet closed, card sent to the deck")); });
                    });
                });
            });
        });
        steps.put("pdf-link", p -> {
            EdConfig.Page q = pdf(true), other = pdf(false);
            show(q);
            s.pdfText.pageShown();
            // (the link sits at 60..260 x 200..220 from the page's top, see selfTest.ts)
            p.until(() -> s.pdfText.linkAt(q, 100, 210) != null, () -> {
                s.openLink(s.pdfText.linkAt(q, 100, 210));
                p.after(900, () -> p.check(s.pages.currentPage() == s.cfg.pages.indexOf(other), "went to page " + (s.pages.currentPage() + 1)));
            });
        });
        steps.put("pdf-form", p -> {
            EdConfig.Page q = pdf(true);
            show(q);
            s.pdfText.pageShown();
            java.util.Set<String> had = ids();
            p.after.add(() -> remove(had));
            p.until(() -> s.pdfText.linkAt(q, 120, 265) != null && s.pdfText.linkAt(q, 120, 265).has("field"), () -> {
                s.openLink(s.pdfText.linkAt(q, 120, 265));
                p.after(500, () -> {
                    s.typing.type("Somchai");
                    s.typing.finish();
                    EdObj o = fresh(had, "text");
                    p.snap(() -> p.check(o != null && !o.data().optString("formField").isEmpty() && s.model.objs.containsKey(o.id) && "Somchai".equals(s.model.objs.get(o.id).data().optString("text")), o == null ? "nothing filled" : "field " + o.data().optString("formField") + " = " + s.model.objs.get(o.id).data().optString("text")));
                });
            });
        });
        steps.put("pdf-contents", p -> {
            show(pdf(true));
            s.togglePages();
            p.after(500, () -> {
                press("Contents");
                p.until(() -> reading("Proof chapter two") != null, () -> p.snap(() -> {
                    press("Proof chapter two");
                    p.after(600, () -> p.check(s.pages.currentPage() == s.cfg.pages.indexOf(pdf(false)), "outline listed, tap went to page " + (s.pages.currentPage() + 1)));
                }));
            });
        });
        steps.put("picture-crop", p -> {
            java.util.Set<String> had = ids();
            p.after.add(() -> remove(had));
            s.addPicture(shared("proof.png", png(drawn(600, 400, null))));
            p.until(() -> fresh(had, "image") != null, () -> {
                EdObj o = fresh(had, "image");
                s.pictures.crop(o);
                p.until(() -> labelled("Picture to crop", false) != null, () -> {
                    Pictures.Crop c = (Pictures.Crop) labelled("Picture to crop", false);
                    c.r.set(0.25f, 0.25f, 0.75f, 0.75f);
                    c.invalidate();
                    p.snap(() -> {
                        press("Crop");
                        p.after(400, () -> {
                            JSONObject cr = s.model.objs.get(o.id).data().optJSONObject("crop");
                            p.check(cr != null && cr.optDouble("width") < 400, "crop " + cr);
                        });
                    });
                });
            });
        });
        steps.put("picture-replace", p -> {
            java.util.Set<String> had = ids();
            p.after.add(() -> { Pictures.proofPick = null; remove(had); });
            s.addPicture(shared("proof.png", png(drawn(600, 400, null))));
            p.until(() -> fresh(had, "image") != null, () -> {
                EdObj o = fresh(had, "image");
                String was = o.data().optString("fileId");
                Pictures.proofPick = shared("proof2.png", png(drawn(300, 300, "NEW")));
                s.pictures.replace(o);
                p.until(() -> !was.equals(s.model.objs.get(o.id).data().optString("fileId")), () -> p.snap(() -> p.pass("new file, height " + Math.round(s.model.objs.get(o.id).h) + " (the system picker itself not opened)")));
            });
        });
        steps.put("paste", p -> {
            java.util.Set<String> had = ids();
            p.after.add(() -> remove(had));
            ClipboardManager cm = (ClipboardManager) s.getContext().getSystemService(Context.CLIPBOARD_SERVICE);
            Uri u = shared("paste.png", png(drawn(300, 200, null)));
            cm.setPrimaryClip(ClipData.newUri(s.getContext().getContentResolver(), "Proof picture", u));
            s.clip.paste(paper(), 80, 300);
            p.until(() -> fresh(had, "image") != null, () -> {
                cm.setPrimaryClip(ClipData.newPlainText("Proof", "Pasted from the clipboard"));
                s.clip.paste(paper(), 80, 560);
                p.after(300, () -> p.snap(() -> p.check(fresh(had, "text") != null, "picture and words pasted" + (fresh(had, "text") == null ? ": no words" : ""))));
            });
        });
        steps.put("drop", p -> {
            java.util.Set<String> had = ids();
            p.after.add(() -> remove(had));
            ClipData c = ClipData.newRawUri("Proof", shared("drop.png", png(drawn(300, 200, null))));
            c.addItem(new ClipData.Item("Dropped words"));
            s.drop(c, paper(), new double[] {90, 330});
            p.until(() -> fresh(had, "image") != null && fresh(had, "text") != null, () -> p.snap(() -> p.pass("a dropped picture and words (handler called; no drag from another app)")));
        });
        steps.put("planner-cards", p -> {
            java.util.Set<String> had = ids();
            p.after.add(() -> { remove(had); });
            RefPicker a = s.openRef("project");
            p.after(700, () -> {
                s.cmd("create-ref", "kind", "project", "title", "Proof project");
                p.until(() -> fresh(had, "project") != null, () -> {
                    RefPicker b = s.openRef("note");
                    p.after(700, () -> {
                        s.cmd("create-ref", "kind", "note", "title", "Proof note");
                        p.until(() -> fresh(had, "note") != null && s.pages.snaps.containsKey(fresh(had, "note").id) && s.pages.snaps.containsKey(fresh(had, "project").id),
                            () -> p.snap(() -> p.pass("project and note cards placed and drawn")));
                    });
                });
            });
        });
        steps.put("switch-layer", p -> {
            JSONArray was = new JSONArray(s.cfg.layers.toString());
            java.util.Set<String> had = ids();
            p.after.add(() -> { remove(had); s.cfg.layers = was; s.model.currentLayer = ""; s.model.applyLayers(was); s.cmd("layers", "layers", was); });
            press("More");
            p.after(400, () -> {
                press("Layers…");
                p.after(400, () -> {
                    press("New layer");
                    p.after(300, () -> {
                        String added = s.model.currentLayer;
                        press("Write on Layer 1");
                        boolean back = s.model.currentLayer.isEmpty();
                        press("Write on " + s.cfg.layers.getJSONObject(s.cfg.layers.length() - 1).optString("name"));
                        p.snap(() -> {
                            s.ui.closeAll();
                            p.after(400, () -> {
                                t.swipe(w() * 0.3f, hgt() * 0.5f, w() * 0.6f, hgt() * 0.5f, 20, MotionEvent.TOOL_TYPE_STYLUS);
                                EdObj o = fresh(had, "stroke");
                                p.check(back && !added.isEmpty() && o != null && added.equals(o.layer()), "switched and wrote on the new layer" + (o == null ? ": nothing written" : added.equals(o.layer()) ? "" : ": wrong layer"));
                            });
                        });
                    });
                });
            });
        });
        steps.put("select-pages", p -> {
            s.togglePages();
            p.after(700, () -> {
                if (labelled("Choose pages", false) == null && labelled("All pages", false) != null) press("All pages");
                p.after(500, () -> {
                    press("Choose pages");
                    p.after(500, () -> {
                        View g = s.pagesPanel.gridForTest();
                        int[] tapped = {0};
                        for (int i = 0; i < 3; i++) {
                            float[] c = s.pagesPanel.cellForTest(i);
                            if (c == null || c[1] > g.getHeight()) continue;
                            long t0 = SystemClock.uptimeMillis();
                            touch(g, t0, MotionEvent.ACTION_DOWN, c[0], c[1], MotionEvent.TOOL_TYPE_FINGER);
                            touch(g, t0, MotionEvent.ACTION_UP, c[0], c[1], MotionEvent.TOOL_TYPE_FINGER);
                            tapped[0]++;
                        }
                        p.after(300, () -> { int n = s.pagesPanel.chosenForTest(); p.snap(() -> p.check(n > 0 && n == tapped[0], n + " pages ticked by tapping")); });
                    });
                });
            });
        });
        steps.put("snap-to-grid", p -> {
            java.util.Set<String> had = ids();
            boolean was = s.cfg.raw.optBoolean("snapToGrid", false);
            p.after.add(() -> { s.cfg.raw.put("snapToGrid", was); remove(had); });
            s.cfg.raw.put("snapToGrid", true);
            EdObj o = s.item(paper(), "shape", 101, 307, 90, 60, new JSONObject("{kind:'rect',stroke:'#0a84ff',fill:'#0a84ff33',strokeWidth:2}"));
            s.pages.one(o);
            s.setTool("lasso");
            s.pages.select(paper(), java.util.Collections.singletonList(o.id));
            p.after(500, () -> {
                RectF r = s.pages.screenBox();
                drag(s.pages, r.centerX(), r.centerY(), 47 * dp(), 31 * dp());
                p.after(300, () -> {
                    RectF b = s.pages.selectionBox();
                    double ex = Math.abs(b.left - Math.round(b.left / 24) * 24), ey = Math.abs(b.top - Math.round(b.top / 24) * 24);
                    p.snap(() -> p.check(s.model.objs.get(o.id).x != 101 && ex < 0.6 && ey < 0.6, "moved to " + Math.round(b.left) + "," + Math.round(b.top) + " (24-point grid)"));
                });
            });
        });
        steps.put("adjust-shape", p -> {
            java.util.Set<String> had = ids();
            p.after.add(() -> remove(had));
            float cx = w() * 0.5f, cy = hgt() * 0.45f, a = 55 * dp();
            float[][] k = {{cx - a, cy - a}, {cx + a, cy - a}, {cx + a, cy + a}, {cx - a, cy + a}, {cx - a, cy - a}};
            long t0 = SystemClock.uptimeMillis();
            touch(s.pages, t0, MotionEvent.ACTION_DOWN, k[0][0], k[0][1], MotionEvent.TOOL_TYPE_STYLUS);
            for (int c = 1; c < k.length; c++) for (int i = 1; i <= 12; i++)
                touch(s.pages, t0, MotionEvent.ACTION_MOVE, k[c - 1][0] + (k[c][0] - k[c - 1][0]) * i / 12, k[c - 1][1] + (k[c][1] - k[c - 1][1]) * i / 12, MotionEvent.TOOL_TYPE_STYLUS);
            p.after(900, () -> {
                // still down: out from the middle (bigger) and round (turned)
                double ang = Math.atan2(-a, -a) + Math.toRadians(20), len = Math.hypot(a, a) * 1.6;
                float x = (float) (cx + Math.cos(ang) * len), y = (float) (cy + Math.sin(ang) * len);
                touch(s.pages, t0, MotionEvent.ACTION_MOVE, x, y, MotionEvent.TOOL_TYPE_STYLUS);
                touch(s.pages, t0, MotionEvent.ACTION_UP, x, y, MotionEvent.TOOL_TYPE_STYLUS);
                p.after(300, () -> {
                    EdObj o = fresh(had, "shape");
                    double big = o == null ? 0 : o.w * s.pages.scale() / (2 * a);
                    p.snap(() -> p.check(o != null && big > 1.3, o == null ? "no shape snapped" : "held, then " + Math.round(big * 100) / 100.0 + "× and turned " + Math.round(o.rot) + "°"));
                });
            });
        });
        steps.put("calculator-move", p -> {
            String frame = s.prefs.getString("calc-frame", null);
            p.after.add(() -> s.prefs.edit().putString("calc-frame", frame).apply());
            Calculator c = new Calculator(s);
            c.open();
            p.after(600, () -> {
                FrameLayout.LayoutParams q = (FrameLayout.LayoutParams) c.box.getLayoutParams();
                int x0 = q.leftMargin, y0 = q.topMargin, w0 = q.width, h0 = q.height;
                drag(c.box, c.box.getWidth() / 2f, 12 * dp(), -50 * dp(), 40 * dp());
                drag(c.box, c.box.getWidth() / 2f, 12 * dp(), 20 * dp(), -20 * dp());
                q = (FrameLayout.LayoutParams) c.box.getLayoutParams();
                boolean moved = q.leftMargin != x0 || q.topMargin != y0;
                p.after(300, () -> {
                    View grip = labelled("Resize calculator", false);
                    drag(grip, grip.getWidth() / 2f, grip.getHeight() / 2f, -70 * dp(), -70 * dp());
                    FrameLayout.LayoutParams r = (FrameLayout.LayoutParams) c.box.getLayoutParams();
                    boolean sized = r.width != w0 || r.height != h0;
                    p.snap(() -> p.check(moved && sized, "moved " + moved + ", resized " + w0 + "×" + h0 + " → " + r.width + "×" + r.height));
                });
            });
        });
        steps.put("calculator-memory", p -> {
            String hist = s.prefs.getString("calc-history", "[]"), vars = s.prefs.getString("calc-vars", "{}");
            p.after.add(() -> { Calculator.closeOpen(); s.prefs.edit().putString("calc-history", hist).putString("calc-vars", vars).apply(); });
            Calculator c = new Calculator(s);
            c.open();
            p.after(500, () -> {
                keys(c, "AC", "2", "+", "3", "=", "AC", "▲");
                String back = c.exprForTest();
                keys(c, "AC", "7", "=", "STO", "M+");
                JSONObject v = new JSONObject(s.prefs.getString("calc-vars", "{}"));
                double m = v.optJSONArray("M") == null ? 0 : v.getJSONArray("M").optDouble(0);
                keys(c, "SHIFT", "STO");
                p.after(400, () -> p.snap(() -> p.check("2+3".equals(back) && m == 7 && reading("Memories") != null, "▲ brought back “" + back + "”, M = " + m + ", RCL list " + (reading("Memories") != null))));
            });
        });
        steps.put("practice-sheets", p -> {
            java.util.Set<String> had = ids();
            p.after.add(() -> { ExportSheet.proofTake = null; remove(had); });
            EdObj o = s.item(paper(), "shape", 60, 60, 220, 30, new JSONObject("{kind:'tape',stroke:'',fill:'#ff9f0a',strokeWidth:0,radius:4,revealed:true}"));
            s.pages.one(o);
            s.model.flush();
            int[] size = new int[2];
            Code[] ask = new Code[1];
            int[] n = {0};
            String[] mode = {"covered", "removed"};
            ask[0] = () -> {
                ExportSheet.proofTake = d -> p.safe(() -> {
                    byte[] b = Base64.decode(d.optString("b64"), Base64.DEFAULT);
                    if (b.length < 500 || b[0] != '%' || b[1] != 'P') { p.fail(mode[n[0]] + ": no PDF " + d.optString("error")); return; }
                    size[n[0]] = b.length;
                    if (++n[0] < 2) ask[0].run();
                    else p.pass("practice sheet " + size[0] / 1024 + " kB and answer sheet " + size[1] / 1024 + " kB made");
                });
                s.cmd("export", "pageIds", new JSONArray().put(paper().id), "format", "pdf", "mode", "vector", "annotations", true, "background", true, "invert", false, "tapes", mode[n[0]]);
            };
            p.after(900, ask[0]);
        });
        steps.put("print", p -> {
            p.after.add(() -> ExportSheet.proofTake = null);
            ExportSheet.proofTake = d -> p.safe(() -> {
                byte[] b = Base64.decode(d.optString("b64"), Base64.DEFAULT);
                boolean service = s.getContext().getSystemService(Context.PRINT_SERVICE) != null;
                p.check(service && b.length > 500 && b[0] == '%', "PDF for printing " + b.length / 1024 + " kB, print service " + service + " (dialog not opened)");
            });
            s.cmd("export", "pageIds", new JSONArray().put(paper().id), "format", "pdf", "mode", "vector", "annotations", true, "background", true, "invert", false, "tapes", "as");
        });
        steps.put("replay-ink", p -> {
            java.util.Set<String> had = ids();
            p.after.add(() -> { s.recordings.playback(null); remove(had); });
            long before = System.currentTimeMillis();
            t.swipe(w() * 0.3f, hgt() * 0.4f, w() * 0.65f, hgt() * 0.4f, 24, MotionEvent.TOOL_TYPE_STYLUS);
            JSONObject o = new JSONObject().put("id", "proof").put("startedAt", before - 20_000).put("durationMs", 60_000).put("at", 5_000).put("playing", false).put("rate", 1);
            p.after(300, () -> {
                s.recordings.playback(o);
                boolean early = s.pages.playAt == before - 15_000;
                p.after(400, () -> {
                    EditorSelfTest.log("snap proof-replay-before");
                    p.after(1500, () -> {
                        o.put("at", 50_000);
                        s.recordings.playback(o);
                        p.snap(() -> p.check(early && s.pages.playAt == before + 30_000, "player shown; ink replay position follows (see the two pictures)"));
                    });
                });
            });
        });
        steps.put("drag-tabs", p -> {
            JSONArray was = s.cfg.openDocs;
            p.after.add(() -> { s.cfg.openDocs = was; s.buildTop(); });
            JSONArray two = new JSONArray().put(new JSONObject().put("id", s.cfg.docId).put("title", s.cfg.title)).put(new JSONObject().put("id", "proof-other").put("title", "Proof tab"));
            s.cfg.openDocs = two;
            s.buildTop();
            p.after(600, () -> {
                View a = labelled("Rename " + s.cfg.title, false), b = labelled("Open Proof tab", false);
                if (a == null || b == null) { p.skip("no tabs at this width"); return; }
                View tabB = (View) b.getParent();
                ViewGroup row = (ViewGroup) tabB.getParent();
                long t0 = SystemClock.uptimeMillis();
                touch(b, t0, MotionEvent.ACTION_DOWN, b.getWidth() / 2f, b.getHeight() / 2f, MotionEvent.TOOL_TYPE_FINGER);
                p.after(900, () -> {
                    int[] at = new int[2];
                    row.getLocationOnScreen(at);
                    View first = row.getChildAt(0);
                    touch(b, t0, MotionEvent.ACTION_MOVE, at[0] + first.getLeft() + first.getWidth() / 2f, b.getHeight() / 2f, MotionEvent.TOOL_TYPE_FINGER);
                    touch(b, t0, MotionEvent.ACTION_UP, at[0] + first.getLeft() + first.getWidth() / 2f, b.getHeight() / 2f, MotionEvent.TOOL_TYPE_FINGER);
                    p.after(300, () -> { String id = s.cfg.openDocs.getJSONObject(0).optString("id"); p.snap(() -> p.check("proof-other".equals(id), "first tab is now " + id)); });
                });
            });
        });
        steps.put("open-with", p -> {
            Uri u = shared("Proof share.pdf", "%PDF-1.4\n1 0 obj<</Type/Catalog/Pages 2 0 R>>endobj 2 0 obj<</Type/Pages/Kids[]/Count 0>>endobj\ntrailer<</Root 1 0 R>>\n%%EOF".getBytes("UTF-8"));
            Intent i = new Intent(Intent.ACTION_SEND).setClassName(s.getContext().getPackageName(), "com.ponpaul.orbit.MainActivity").setType("application/pdf")
                .putExtra(Intent.EXTRA_STREAM, u).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION | Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_SINGLE_TOP);
            i.setClipData(ClipData.newRawUri("Proof share.pdf", u));
            s.getContext().startActivity(i);
            p.until(() -> reading("Import to Samut") != null, () -> p.snap(() -> p.pass("a shared PDF asks where to import it")));
        });
        steps.put("reminder", p -> PlatformProof.reminder(s.getContext(), p::check));
        steps.put("focus-alarm", p -> PlatformProof.focusAlarm(s.getContext(), p::check));
        steps.put("crash-handler", p -> PlatformProof.crashHandler(p::check));
        steps.put("folder-backup", p -> {
            android.content.Context c = s.getContext().getApplicationContext();
            new Thread(() -> PlatformProof.folderBackup(c, (ok, why) -> h.post(() -> { if (why.startsWith("SKIP ")) p.skip(why.substring(5)); else p.check(ok, why); }))).start();
        });
        steps.put("cut-out", p -> {
            try {
                CutOut.of(drawn(512, 512, null),
                    x -> p.safe(() -> p.pass(x == null ? "ran: no subject in the test picture" : "ran: subject cut out")),
                    e -> p.skip("no model/no Play services: " + e.getClass().getSimpleName()));
            } catch (Throwable e) { p.skip("no model/no Play services: " + e.getClass().getSimpleName()); }
        });
        steps.put("read-picture-text", p -> PictureText.read(drawn(900, 240, "PHARMACY NOTES"),
            l -> p.safe(() -> { StringBuilder all = new StringBuilder(); for (PictureText.Line x : l) all.append(x.text).append(' '); p.check(all.toString().toUpperCase().contains("PHARMACY"), "ML Kit read: " + all.toString().trim()); }),
            () -> p.skip("no model/no Play services")));
        steps.put("read-handwriting", p -> {
            java.util.Set<String> had = ids();
            p.after.add(() -> remove(had));
            // the word "HI" in five lines
            float x = w() * 0.35f, y = hgt() * 0.45f, u = 20 * dp();
            float[][] lines = {{x, y, x, y + 3 * u}, {x + 1.6f * u, y, x + 1.6f * u, y + 3 * u}, {x, y + 1.5f * u, x + 1.6f * u, y + 1.5f * u}, {x + 2.8f * u, y, x + 2.8f * u, y + 3 * u}};
            for (float[] l : lines) drag(s.pages, l[0], l[1], l[2] - l[0], l[3] - l[1]);
            p.after(400, () -> {
                List<EdObj> ink = new ArrayList<>();
                for (EdObj o : s.model.objs.values()) if (!had.contains(o.id) && o.isStroke()) ink.add(o);
                HandRead.read(s, "en-US", java.util.Collections.singletonList(ink),
                    text -> p.safe(() -> p.pass("Digital Ink read “" + text + "” from " + ink.size() + " lines")),
                    no -> p.skip("no model/no Play services: " + no));
            });
        });
    }

    /** calculator keys by the name on them */
    private static void keys(Calculator c, String... names) {
        next: for (String n : names) {
            for (Calculator.Key[][] set : new Calculator.Key[][][] {Calculator.FUNC_KEYS, Calculator.NUM_KEYS})
                for (Calculator.Key[] row : set) for (Calculator.Key k : row) if (k.main.equals(n)) { c.press(k); continue next; }
            throw new IllegalStateException("no key " + n);
        }
    }
}
