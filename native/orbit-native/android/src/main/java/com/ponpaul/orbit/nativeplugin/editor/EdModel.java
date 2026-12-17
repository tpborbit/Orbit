package com.ponpaul.orbit.nativeplugin.editor;

import android.os.Handler;
import android.os.Looper;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import org.json.JSONArray;
import org.json.JSONObject;

/** the notebook's items, undo / redo, and saving back to the web app in small batches (like the iPad's) */
final class EdModel {
    interface Saver { void save(JSONArray put, JSONArray del); }

    final Map<String, EdObj> objs = new HashMap<>();
    private final Map<String, List<EdObj>> byOwner = new HashMap<>();
    /** one step of undo: the items before and after (null = not there) */
    static final class Step { final Map<String, EdObj> before = new LinkedHashMap<>(), after = new LinkedHashMap<>(); }
    private final List<Step> undo = new ArrayList<>(), redo = new ArrayList<>();
    private Step gesture;
    Saver saver;
    Runnable onChange;
    private final Map<String, EdObj> pendingPut = new LinkedHashMap<>();
    private final Set<String> pendingDel = new LinkedHashSet<>();
    private final Handler main = new Handler(Looper.getMainLooper());
    private final Runnable flushLater = this::flush;

    void load(JSONArray list) {
        for (int i = 0; i < list.length(); i++) {
            JSONObject o = list.optJSONObject(i);
            if (o == null) continue;
            EdObj e = EdObj.from(o);
            objs.put(e.id, e);
        }
        byOwner.clear();
    }

    /** the items of a page, bottom to top */
    List<EdObj> on(String owner) {
        List<EdObj> l = byOwner.get(owner);
        if (l == null) {
            l = new ArrayList<>();
            for (EdObj o : objs.values()) if (owner.equals(o.owner)) l.add(o);
            Collections.sort(l, (a, b) -> Double.compare(a.z, b.z));
            byOwner.put(owner, l);
        }
        return l;
    }

    double nextZ(String owner) {
        double z = 0;
        for (EdObj o : on(owner)) z = Math.max(z, o.z);
        return z + 1;
    }

    /** a group of changes that undo together (one stroke of the eraser) */
    void beginGesture() { if (gesture == null) gesture = new Step(); }
    void endGesture() {
        if (gesture == null) return;
        Step s = gesture;
        gesture = null;
        if (!s.after.isEmpty()) { undo.add(s); redo.clear(); if (undo.size() > 200) undo.remove(0); }
    }

    /** change items (null = remove), as one undo step unless inside a gesture */
    void commit(Map<String, EdObj> changes) {
        boolean own = gesture == null;
        Step s = own ? new Step() : gesture;
        for (Map.Entry<String, EdObj> c : changes.entrySet()) {
            if (!s.before.containsKey(c.getKey())) s.before.put(c.getKey(), objs.get(c.getKey()));
            s.after.put(c.getKey(), c.getValue());
            apply(c.getKey(), c.getValue());
        }
        if (own && !changes.isEmpty()) { undo.add(s); redo.clear(); if (undo.size() > 200) undo.remove(0); }
        changed();
    }

    /** from the web app (another device, a picker): not an undo step, not sent back */
    void applyRemote(JSONArray put, JSONArray del) {
        if (put != null) for (int i = 0; i < put.length(); i++) {
            JSONObject o = put.optJSONObject(i);
            if (o != null) { EdObj e = EdObj.from(o); objs.put(e.id, e); }
        }
        if (del != null) for (int i = 0; i < del.length(); i++) objs.remove(del.optString(i));
        byOwner.clear();
        if (onChange != null) onChange.run();
    }

    private void apply(String id, EdObj o) {
        EdObj old = objs.get(id);
        if (old != null) byOwner.remove(old.owner);
        if (o == null) { objs.remove(id); pendingPut.remove(id); pendingDel.add(id); }
        else { objs.put(id, o); byOwner.remove(o.owner); pendingDel.remove(id); pendingPut.put(id, o); }
    }

    boolean canUndo() { return !undo.isEmpty(); }
    boolean canRedo() { return !redo.isEmpty(); }

    void undo() {
        if (undo.isEmpty()) return;
        Step s = undo.remove(undo.size() - 1);
        for (Map.Entry<String, EdObj> b : s.before.entrySet()) apply(b.getKey(), b.getValue());
        redo.add(s);
        changed();
    }

    void redo() {
        if (redo.isEmpty()) return;
        Step s = redo.remove(redo.size() - 1);
        for (Map.Entry<String, EdObj> a : s.after.entrySet()) apply(a.getKey(), a.getValue());
        undo.add(s);
        changed();
    }

    private void changed() {
        main.removeCallbacks(flushLater);
        main.postDelayed(flushLater, 350);
        if (onChange != null) onChange.run();
    }

    /** send what changed to the web app now */
    void flush() {
        main.removeCallbacks(flushLater);
        if (pendingPut.isEmpty() && pendingDel.isEmpty()) return;
        JSONArray put = new JSONArray(), del = new JSONArray();
        for (EdObj o : pendingPut.values()) put.put(o.json());
        for (String id : pendingDel) del.put(id);
        pendingPut.clear();
        pendingDel.clear();
        if (saver != null) saver.save(put, del);
    }
}
