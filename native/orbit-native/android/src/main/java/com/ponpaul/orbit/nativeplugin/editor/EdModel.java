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
    static final class Step { final Map<String, EdObj> before = new LinkedHashMap<>(), after = new LinkedHashMap<>(); String pageToken; }
    private final List<Step> undo = new ArrayList<>(), redo = new ArrayList<>();
    private Step gesture;
    Saver saver;
    /** the items that changed, as they were and as they are now (null = anything may have) */
    interface Change { void run(List<EdObj> touched); }
    Change onChange;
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
            for (EdObj o : objs.values()) if (owner.equals(o.owner) && !hidden.contains(o.layer())) l.add(o);
            Collections.sort(l, (a, b) -> {
                int p = order.getOrDefault(a.layer(), 0), q = order.getOrDefault(b.layer(), 0);
                return p != q ? p - q : Double.compare(a.z, b.z);
            });
            byOwner.put(owner, l);
        }
        return l;
    }

    // layers (⋯ › Layers): "" is the first one
    final Map<String, Integer> order = new HashMap<>();
    final Set<String> hidden = new java.util.HashSet<>(), lockedLayers = new java.util.HashSet<>();
    String currentLayer = "";
    void applyLayers(JSONArray l) {
        boolean h0 = hidden.contains(""), k0 = lockedLayers.contains("");
        order.clear(); hidden.clear(); lockedLayers.clear();
        order.put("", 0);
        if (h0) hidden.add("");
        if (k0) lockedLayers.add("");
        for (int i = 0; l != null && i < l.length(); i++) {
            JSONObject o = l.optJSONObject(i);
            if (o == null) continue;
            String id = o.optString("id");
            order.put(id, i + 1);
            if (o.optBoolean("hidden")) hidden.add(id);
            if (o.optBoolean("locked")) lockedLayers.add(id);
        }
        byOwner.clear();
        if (onChange != null) onChange.run(null);
    }
    /** can't be picked, erased or moved */
    boolean fixed(EdObj o) { return o.locked || lockedLayers.contains(o.layer()); }

    double nextZ(String owner) {
        double z = 0;
        for (EdObj o : objs.values()) if (owner.equals(o.owner)) z = Math.max(z, o.z);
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
        if (standIn != null) {
            // the box and the ink behind it change only by closing the words
            changes = new LinkedHashMap<>(changes);
            changes.keySet().removeIf(k -> k.equals(standIn) || away.containsKey(k));
        }
        if (changes.isEmpty()) return;
        boolean own = gesture == null;
        Step s = own ? new Step() : gesture;
        List<EdObj> touched = new ArrayList<>();
        for (Map.Entry<String, EdObj> c : changes.entrySet()) {
            EdObj was = objs.get(c.getKey()), now = c.getValue();
            if (was != null) touched.add(was);
            if (now != null) {
                touched.add(now);
                // new items go on the layer in use
                if (was == null && !currentLayer.isEmpty() && now.layer().isEmpty()) try { now.j.getJSONObject("data").put("layer", currentLayer); } catch (Exception ignored) {}
            }
            if (!s.before.containsKey(c.getKey())) s.before.put(c.getKey(), objs.get(c.getKey()));
            s.after.put(c.getKey(), c.getValue());
            apply(c.getKey(), c.getValue());
        }
        if (own) { undo.add(s); redo.clear(); if (undo.size() > 200) undo.remove(0); }
        changed(touched);
    }

    /** from the web app (another device, a picker): not an undo step, not sent back */
    void applyRemote(JSONArray put, JSONArray del) {
        if (put != null) for (int i = 0; i < put.length(); i++) {
            JSONObject o = put.optJSONObject(i);
            if (o != null) { EdObj e = EdObj.from(o); objs.put(e.id, e); }
        }
        if (del != null) for (int i = 0; i < del.length(); i++) objs.remove(del.optString(i));
        byOwner.clear();
        if (onChange != null) onChange.run(null);
    }

    /** something you put on the page that the web app stored (a picture, a sticker): undo takes it away */
    void applyAdded(JSONArray put, String instead) {
        Step s = new Step();
        // (handwriting takes a text box's place: the web app has already let the box go)
        if (instead != null) for (String id : instead.split(",")) if (objs.containsKey(id)) { s.before.put(id, objs.remove(id)); s.after.put(id, null); }
        for (int i = 0; i < put.length(); i++) {
            JSONObject o = put.optJSONObject(i);
            if (o == null) continue;
            EdObj e = EdObj.from(o);
            if (!objs.containsKey(e.id)) s.before.put(e.id, null);
            s.after.put(e.id, e);
            objs.put(e.id, e);
        }
        if (!s.before.isEmpty()) { undo.add(s); redo.clear(); }
        byOwner.clear();
        if (onChange != null) onChange.run(null);
    }

    // typed handwriting with its words open: the box you type in stands in for the ink. Nothing of this is saved (the
    // saved page keeps the ink until the new one is there), so a crash or a closed notebook loses nothing
    private String standIn;
    private final Map<String, EdObj> away = new LinkedHashMap<>();
    boolean wordsOpen() { return standIn != null; }
    void openWords(EdObj box, List<EdObj> ink) {
        closeWords();
        standIn = box.id;
        for (EdObj o : ink) { away.put(o.id, o); objs.remove(o.id); }
        objs.put(box.id, box);
        redrawAll();
    }
    /** the ink back in place of the box */
    void closeWords() {
        if (standIn == null) return;
        objs.remove(standIn);
        objs.putAll(away);
        away.clear();
        standIn = null;
        redrawAll();
    }
    /** the open box as it is now, still not saved */
    void swapQuietly(EdObj box) { if (box.id.equals(standIn)) { objs.put(box.id, box); redrawAll(); } }
    /** changed here after it came from the web app: saved once more */
    void resave(String id) {
        EdObj o = objs.get(id);
        if (o == null) return;
        o.stamp();
        pendingPut.put(id, o);
        main.removeCallbacks(flushLater);
        main.postDelayed(flushLater, 350);
    }
    private void redrawAll() {
        byOwner.clear();
        if (onChange != null) onChange.run(null);
    }

    private void apply(String id, EdObj o) {
        EdObj old = objs.get(id);
        if (old != null) byOwner.remove(old.owner);
        if (o == null) { objs.remove(id); pendingPut.remove(id); pendingDel.add(id); }
        else { objs.put(id, o); byOwner.remove(o.owner); pendingDel.remove(id); pendingPut.put(id, o); }
    }

    private static List<EdObj> both(Step s) {
        List<EdObj> t = new ArrayList<>();
        for (EdObj o : s.before.values()) if (o != null) t.add(o);
        for (EdObj o : s.after.values()) if (o != null) t.add(o);
        return t;
    }
    /** put back by undo / redo: a newer change than the one it undoes (sync and the web keep the newest) */
    private static EdObj again(EdObj o) {
        if (o == null) return null;
        EdObj n = o.dup();
        n.stamp();
        return n;
    }
    int undoCount() { return undo.size(); }
    boolean canUndo() { return !undo.isEmpty(); }
    boolean canRedo() { return !redo.isEmpty(); }

    void undo() {
        if (undo.isEmpty()) return;
        Step s = undo.remove(undo.size() - 1);
        List<EdObj> t = both(s);
        for (Map.Entry<String, EdObj> b : s.before.entrySet()) apply(b.getKey(), again(b.getValue()));
        redo.add(s);
        if (s.pageToken != null && onPages != null) onPages.accept("pages-restore", s.pageToken);
        changed(t);
    }

    void redo() {
        if (redo.isEmpty()) return;
        Step s = redo.remove(redo.size() - 1);
        List<EdObj> t = both(s);
        for (Map.Entry<String, EdObj> a : s.after.entrySet()) apply(a.getKey(), again(a.getValue()));
        undo.add(s);
        if (s.pageToken != null && onPages != null) onPages.accept("pages-redelete", s.pageToken);
        changed(t);
    }

    /** removed pages undo too (the web app puts them back) */
    java.util.function.BiConsumer<String, String> onPages;
    void addPageStep(String token) {
        for (Step s : undo) if (token.equals(s.pageToken)) return;
        for (Step s : redo) if (token.equals(s.pageToken)) return;
        Step s = new Step();
        s.pageToken = token;
        undo.add(s);
        redo.clear();
        if (onChange != null) onChange.run(new ArrayList<>());
    }

    private void changed(List<EdObj> touched) {
        main.removeCallbacks(flushLater);
        main.postDelayed(flushLater, 350);
        if (onChange != null) onChange.run(touched);
    }

    /** send what changed to the web app now */
    /** something not yet handed to the app to save */
    boolean unsaved() { return !pendingPut.isEmpty() || !pendingDel.isEmpty(); }
    void flush() { flush(false); }
    void flush(boolean force) {
        main.removeCallbacks(flushLater);
        if (gesture != null) { main.postDelayed(flushLater, 350); if (!force) return; }
        if (pendingPut.isEmpty() && pendingDel.isEmpty()) return;
        JSONArray put = new JSONArray(), del = new JSONArray();
        for (EdObj o : pendingPut.values()) put.put(o.json());
        for (String id : pendingDel) del.put(id);
        pendingPut.clear();
        pendingDel.clear();
        if (saver != null) saver.save(put, del);
    }
}
