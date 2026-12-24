package com.ponpaul.orbit.nativeplugin.editor;

import android.app.Activity;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.os.SystemClock;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewGroup;
import java.io.File;
import java.io.FileOutputStream;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.TimeUnit;
import org.json.JSONArray;
import org.json.JSONObject;
import org.robolectric.Robolectric;
import org.robolectric.shadows.ShadowLooper;

/** an editor on a pretend screen: press things by their label, write with a pretend pen, take pictures */
final class Rig {
    final Activity a;
    final EditorScreen s;
    final List<JSONObject> cmds = new ArrayList<>();
    final List<String> saves = new ArrayList<>();
    String closed;
    final String tag;

    Rig(String tag, boolean dark, JSONObject cfg) throws Exception {
        this.tag = tag;
        org.robolectric.android.controller.ActivityController<androidx.activity.ComponentActivity> ac = Robolectric.buildActivity(androidx.activity.ComponentActivity.class);
        a = ac.get();
        a.setTheme(android.R.style.Theme_Material_Light_NoActionBar);
        ac.setup();
        // (the pretend keyboard and springs would never settle)
        org.robolectric.Shadows.shadowOf(android.os.Looper.getMainLooper()).idle();
        s = EditorScreen.open(a, cfg, new EditorScreen.Host() {
            public void save(String j) { saves.add(j); }
            public void command(JSONObject c) { cmds.add(c); }
            public void closed(String r, String p, JSONObject t) { closed = r; }
        });
        s.prefs.edit().putBoolean("orbit-pen-seen", true).apply();
        a.getWindow().getDecorView().measure(View.MeasureSpec.makeMeasureSpec(w(), View.MeasureSpec.EXACTLY), View.MeasureSpec.makeMeasureSpec(h(), View.MeasureSpec.EXACTLY));
        settle();
    }
    int w() { return a.getResources().getDisplayMetrics().widthPixels; }
    int h() { return a.getResources().getDisplayMetrics().heightPixels; }
    private void layout() {
        View d = a.getWindow().getDecorView();
        d.measure(View.MeasureSpec.makeMeasureSpec(w(), View.MeasureSpec.EXACTLY), View.MeasureSpec.makeMeasureSpec(h(), View.MeasureSpec.EXACTLY));
        d.layout(0, 0, w(), h());
    }
    void where(String t) { System.out.println("CHECK " + t + " top " + s.pages.topInset + " page " + s.pages.toScreen(s.cfg.pages.get(0), 0, 0)[1]); }
    void settle() { for (int i = 0; i < 4; i++) { layout(); ShadowLooper.idleMainLooper(260, TimeUnit.MILLISECONDS); } layout(); }

    static JSONObject config(boolean dark) throws Exception {
        JSONArray pages = new JSONArray();
        String[] t = {"lined", "grid", "dotted", "cornell", "blank", "lined"};
        for (int i = 0; i < 6; i++) pages.put(new JSONObject().put("id", "p" + (i + 1)).put("width", 595.28).put("height", 841.89).put("kind", "template").put("template", t[i]).put("flagged", i == 2));
        JSONObject ink = new JSONObject();
        return new JSONObject().put("docId", "d1").put("title", "Pharmacology L8").put("paper", dark ? "dark" : "white").put("pages", pages).put("objects", things())
            .put("theme", new JSONObject().put("accent", "#2f6fed").put("dark", dark)).put("openDocs", new JSONArray().put(new JSONObject().put("id", "d1").put("title", "Pharmacology L8").put("color", "#e0a030")).put(new JSONObject().put("id", "d2").put("title", "Hematology").put("color", "#d7263d")).put(new JSONObject().put("id", "d3").put("title", "ชีวเคมี").put("color", "#2e8b57")))
            .put("tools", new JSONObject().put("tool", "fountain").put("penType", "fountain").put("ink", ink).put("options", new JSONObject()));
    }
    static JSONObject obj(String id, String type, double x, double y, double w, double h, JSONObject d) throws Exception {
        String n = EdObj.isoNow();
        return new JSONObject().put("id", id).put("ownerId", "d1:p1").put("type", type).put("x", x).put("y", y).put("width", w).put("height", h).put("rotation", 0).put("z", 1).put("locked", false).put("data", d).put("createdAt", n).put("updatedAt", n);
    }
    static JSONArray things() throws Exception {
        JSONArray l = new JSONArray();
        l.put(obj("t1", "text", 60, 60, 420, 50, new JSONObject("{variant:'heading',text:'Beta blockers ยาลดความดัน',fontSize:30,color:'#1d1d1f',fill:'',align:'left',bold:true}")));
        l.put(obj("t2", "text", 60, 120, 300, 60, new JSONObject("{variant:'text',text:'Propranolol is non-selective; Atenolol is β1 selective',fontSize:16,color:'#1b5fc1',fill:'',align:'left',bold:false,spans:[{s:0,e:11,b:true,c:'#d7263d'}]}")));
        l.put(obj("t3", "text", 60, 190, 260, 110, new JSONObject("{variant:'checklist',text:'',fontSize:16,color:'#1d1d1f',fill:'',align:'left',bold:false,items:[{id:'a',text:'Read chapter 4',done:true},{id:'b',text:'Flash cards',done:false},{id:'c',text:'ทำโจทย์',done:false}]}")));
        l.put(obj("t4", "text", 370, 190, 170, 128, new JSONObject("{variant:'sticky',text:'Ask about asthma!',fontSize:16,color:'#1d1d1f',fill:'#ffe680',align:'left',bold:false}")));
        l.put(obj("s1", "shape", 70, 330, 120, 70, new JSONObject("{kind:'rect',stroke:'#0a84ff',fill:'#0a84ff33',strokeWidth:2,radius:8}")));
        l.put(obj("s2", "shape", 320, 340, 110, 60, new JSONObject("{kind:'ellipse',stroke:'#d7263d',fill:'',strokeWidth:2,dash:true}")));
        l.put(obj("c1", "connector", 0, 0, 0, 0, new JSONObject("{fromId:'s1',toId:'s2',color:'#1d1d1f',arrow:true}")));
        l.put(obj("k1", "shape", 70, 430, 180, 24, new JSONObject("{kind:'tape',stroke:'',fill:'#ff9f0a',strokeWidth:0,radius:4,revealed:false}")));
        return l;
    }

    // MARK: pressing things

    View find(View v, String label) {
        if (v.getVisibility() != View.VISIBLE) return null;
        if (v instanceof ViewGroup) { ViewGroup g = (ViewGroup) v; for (int i = g.getChildCount() - 1; i >= 0; i--) { View f = find(g.getChildAt(i), label); if (f != null) return f; } }
        CharSequence d = v.getContentDescription();
        if (d != null && (d.toString().equals(label) || d.toString().startsWith(label + " (")) && v.hasOnClickListeners()) return v;
        return null;
    }
    boolean has(String l) { return find(s, l) != null; }
    void tap(String label) {
        View v = find(s, label);
        if (v == null) throw new AssertionError("nothing called “" + label + "” on screen: " + labels());
        v.performClick();
        settle();
    }
    List<String> labels() { List<String> l = new ArrayList<>(); labels(s, l); return l; }
    private void labels(View v, List<String> l) {
        if (v.getVisibility() != View.VISIBLE) return;
        if (v.hasOnClickListeners() && v.getContentDescription() != null) l.add(v.getContentDescription().toString());
        if (v instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) v).getChildCount(); i++) labels(((ViewGroup) v).getChildAt(i), l);
    }

    /** a pen (or finger) along page points of the page in view */
    void draw(boolean pen, double... pagePts) {
        float[] xy = new float[pagePts.length];
        for (int i = 0; i + 1 < pagePts.length; i += 2) { float[] q = s.pages.toScreen(s.page(), pagePts[i], pagePts[i + 1]); xy[i] = q[0]; xy[i + 1] = q[1]; }
        touch(pen, 0, xy);
    }
    void touch(boolean pen, long hold, float... xy) {
        long t0 = SystemClock.uptimeMillis();
        int n = xy.length / 2, per = 8;
        MotionEvent.PointerProperties[] pp = {new MotionEvent.PointerProperties()};
        pp[0].id = 0; pp[0].toolType = pen ? MotionEvent.TOOL_TYPE_STYLUS : MotionEvent.TOOL_TYPE_FINGER;
        long t = t0;
        for (int i = 0; i < n; i++) for (int k = 0; k < (i == n - 1 ? 1 : per); k++) {
            float f = (float) k / per, x = i == n - 1 ? xy[i * 2] : xy[i * 2] + (xy[i * 2 + 2] - xy[i * 2]) * f, y = i == n - 1 ? xy[i * 2 + 1] : xy[i * 2 + 1] + (xy[i * 2 + 3] - xy[i * 2 + 1]) * f;
            event(t0, t, i == 0 && k == 0 ? MotionEvent.ACTION_DOWN : MotionEvent.ACTION_MOVE, pp, x, y);
            t += 8;
            ShadowLooper.idleMainLooper(8, TimeUnit.MILLISECONDS);
        }
        if (hold > 0) { ShadowLooper.idleMainLooper(hold, TimeUnit.MILLISECONDS); t += hold; }
        event(t0, t, MotionEvent.ACTION_UP, pp, xy[n * 2 - 2], xy[n * 2 - 1]);
        settle();
    }
    private void event(long d, long t, int act, MotionEvent.PointerProperties[] pp, float x, float y) {
        MotionEvent.PointerCoords[] pc = {new MotionEvent.PointerCoords()};
        pc[0].x = x; pc[0].y = y; pc[0].pressure = 0.5f; pc[0].size = 0.1f;
        MotionEvent e = MotionEvent.obtain(d, t, act, 1, pp, pc, 0, 0, 1, 1, 0, 0, android.view.InputDevice.SOURCE_TOUCHSCREEN, 0);
        s.pages.dispatchTouchEvent(e);
        e.recycle();
    }
    int count(String type) { int n = 0; for (EdObj o : s.model.objs.values()) if (o.type.equals(type)) n++; return n; }
    EdObj last(String type) { EdObj b = null; for (EdObj o : s.model.objs.values()) if (o.type.equals(type) && (b == null || o.z > b.z)) b = o; return b; }
    JSONObject cmd(String name) { for (int i = cmds.size() - 1; i >= 0; i--) if (cmds.get(i).optString("cmd").equals(name)) return cmds.get(i); return null; }

    void shot(String name) throws Exception {
        settle();
        View v = a.getWindow().getDecorView();
        Bitmap b = Bitmap.createBitmap(w(), h(), Bitmap.Config.ARGB_8888);
        v.draw(new Canvas(b));
        File d = new File(System.getProperty("orbit.shots"));
        d.mkdirs();
        try (FileOutputStream o = new FileOutputStream(new File(d, tag + "-" + name + ".png"))) { b.compress(Bitmap.CompressFormat.PNG, 100, o); }
    }
}
