package com.ponpaul.orbit.nativeplugin.editor;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import org.json.JSONArray;
import org.json.JSONObject;

/** what the web app hands the editor when it opens a notebook (same JSON as the iPad's EditorConfig) */
final class EdConfig {
    static final String[] PENS = {"fountain", "pen", "ballpoint", "brush"};
    static final String[] INKS = {"fountain", "pen", "ballpoint", "brush", "pencil", "highlighter"};

    static final class Page {
        String id, owner, kind, template, fileId;
        double w, h;
        int index;
        boolean flagged;
        /** where it sits in the column (page units) */
        double top, left;
    }
    static final class InkOpt { String color; double size; double[] sizes = new double[3]; }

    JSONObject raw;
    String docId, title, paper, inputMode, accent, startPageId, tool, penType, eraserMode, eraserOnly;
    boolean dark, invert, board, highlighterStraight;
    double eraserSize;
    final List<Page> pages = new ArrayList<>();
    final Map<String, InkOpt> ink = new HashMap<>();
    final List<String> inkPalette = new ArrayList<>(), highlighterPalette = new ArrayList<>();
    /** the toolbar's tools in order (Settings › Toolbar), layers, open notebooks */
    JSONArray toolbar = new JSONArray(), layers = new JSONArray(), openDocs = new JSONArray();
    String toolbarSide = "top";
    boolean inputModeChanged;
    int pageClip;
    JSONObject options = new JSONObject(), text = new JSONObject(), shape = new JSONObject();
    /** the app theme's colours by name (accent, pDark, pMid…), for the bars */
    JSONObject palette;

    static EdConfig parse(JSONObject d) {
        EdConfig c = new EdConfig();
        c.raw = d;
        c.docId = d.optString("docId");
        c.title = d.optString("title");
        c.paper = d.optString("paper", "white");
        c.board = d.optBoolean("board", false);
        c.invert = d.optBoolean("invert", false);
        c.inputMode = d.optString("inputMode", "pencil-write-finger-nav");
        c.startPageId = d.has("startPageId") && !d.isNull("startPageId") ? d.optString("startPageId") : null;
        JSONArray ps = d.optJSONArray("pages");
        if (ps != null) for (int i = 0; i < ps.length(); i++) {
            JSONObject p = ps.optJSONObject(i);
            if (p == null) continue;
            Page g = new Page();
            g.id = p.optString("id");
            String own = p.optString("owner", "");
            g.owner = own.isEmpty() ? c.docId + ":" + g.id : own;
            g.w = p.optDouble("width", 595); g.h = p.optDouble("height", 842);
            g.kind = p.optString("kind", "template"); g.template = p.optString("template", "blank");
            g.fileId = p.has("fileId") && !p.isNull("fileId") ? p.optString("fileId") : null;
            g.index = p.optInt("index", 0); g.flagged = p.optBoolean("flagged", false);
            c.pages.add(g);
        }
        if (d.optJSONArray("toolbar") != null) c.toolbar = d.optJSONArray("toolbar");
        if (d.optJSONArray("layers") != null) c.layers = d.optJSONArray("layers");
        if (d.optJSONArray("openDocs") != null) c.openDocs = d.optJSONArray("openDocs");
        c.toolbarSide = d.optString("toolbarSide", "top");
        c.pageClip = d.optInt("pageClip", 0);
        JSONObject theme = d.optJSONObject("theme");
        c.accent = theme != null ? theme.optString("accent", "#ff5fa2") : "#ff5fa2";
        if (c.accent.isEmpty()) c.accent = "#ff5fa2";
        c.dark = theme != null && theme.optBoolean("dark", false);
        c.palette = theme != null ? theme.optJSONObject("palette") : null;
        JSONObject t = d.optJSONObject("tools");
        if (t == null) t = new JSONObject();
        c.tool = t.optString("tool", "fountain");
        c.penType = t.optString("penType", "fountain");
        JSONObject rawInk = t.optJSONObject("ink");
        for (String k : INKS) {
            JSONObject o = rawInk != null ? rawInk.optJSONObject(k) : null;
            InkOpt io = new InkOpt();
            double def = k.equals("highlighter") ? 16 : k.equals("brush") ? 7 : 2.2;
            io.color = o != null ? o.optString("color", k.equals("highlighter") ? "#ffcc00" : "#1d1d1f") : (k.equals("highlighter") ? "#ffcc00" : "#1d1d1f");
            io.size = o != null ? o.optDouble("size", def) : def;
            JSONArray s = o != null ? o.optJSONArray("sizes") : null;
            if (s != null && s.length() == 3) for (int i = 0; i < 3; i++) io.sizes[i] = s.optDouble(i, def);
            else { io.sizes[0] = def * 0.7; io.sizes[1] = def; io.sizes[2] = def * 1.6; }
            c.ink.put(k, io);
        }
        list(t.optJSONArray("inkPalette"), c.inkPalette, new String[]{"#1d1d1f", "#ff3b30", "#0a84ff", "#34c759", "#bf5af2", "#ff9500"});
        list(t.optJSONArray("highlighterPalette"), c.highlighterPalette, new String[]{"#ffcc00", "#34c759", "#5ac8fa", "#ff6482", "#bf5af2", "#ff9500"});
        JSONObject e = t.optJSONObject("eraser");
        c.eraserMode = e != null ? e.optString("mode", "stroke") : "stroke";
        c.eraserOnly = e != null ? e.optString("only", "all") : "all";
        c.eraserSize = e != null ? e.optDouble("size", 14) : 14;
        c.highlighterStraight = t.optBoolean("highlighterStraight", true);
        if (t.optJSONObject("options") != null) c.options = t.optJSONObject("options");
        if (t.optJSONObject("text") != null) c.text = t.optJSONObject("text");
        if (t.optJSONObject("shape") != null) c.shape = t.optJSONObject("shape");
        return c;
    }

    static void list(JSONArray a, List<String> out, String[] def) {
        if (a != null && a.length() > 0) for (int i = 0; i < a.length(); i++) out.add(a.optString(i));
        else for (String s : def) out.add(s);
    }

    /** the Tape tool lays study tape (covers answers) rather than washi */
    boolean studyTape() { return "tape".equals(shape.optString("tapeKind", "tape")); }
    static final double[] UL_SIZES = {1.5, 3, 5};
    double[] underlineSizes() {
        JSONObject all = shape.optJSONObject("ulSizes");
        JSONArray v = all == null ? null : all.optJSONArray(shape.optString("underline", "straight"));
        return v != null && v.length() == 3 ? new double[] {v.optDouble(0, 1.5), v.optDouble(1, 3), v.optDouble(2, 5)} : UL_SIZES.clone();
    }
    double underlineWidth() { return underlineSizes()[Math.max(0, Math.min(2, shape.optInt("ulSize", 1)))]; }

    boolean isInk(String t) { for (String k : INKS) if (k.equals(t)) return true; return false; }

    /** the tool settings to remember (sent back when the editor closes) */
    JSONObject toolsJSON() {
        try {
            JSONObject inkJ = new JSONObject();
            for (Map.Entry<String, InkOpt> k : ink.entrySet()) {
                JSONObject o = new JSONObject();
                o.put("color", k.getValue().color);
                o.put("size", k.getValue().size);
                JSONArray s = new JSONArray();
                for (double v : k.getValue().sizes) s.put(v);
                o.put("sizes", s);
                inkJ.put(k.getKey(), o);
            }
            JSONObject er = new JSONObject();
            er.put("mode", eraserMode); er.put("size", eraserSize); er.put("only", eraserOnly);
            JSONObject r = new JSONObject();
            r.put("tool", tool); r.put("penType", penType); r.put("ink", inkJ); r.put("eraser", er);
            r.put("text", text); r.put("shape", shape); r.put("options", options);
            if (toolbar.length() > 0) r.put("toolbar", toolbar);
            if (inputModeChanged) r.put("inputMode", inputMode);
            return r;
        } catch (Exception ex) {
            return new JSONObject();
        }
    }
}
