package com.ponpaul.orbit.nativeplugin.editor;

import android.graphics.Bitmap;
import android.graphics.RectF;
import android.view.Gravity;
import android.view.View;
import android.widget.FrameLayout;
import android.widget.HorizontalScrollView;
import android.widget.LinearLayout;
import android.widget.TextView;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import org.json.JSONObject;

/** the bar by what's selected (its colours, sizes, and everything you can do with it), and the menus for a long press */
final class Selection {
    private final EditorScreen s;
    private final Ui ui;
    private View bar;
    Selection(EditorScreen s) { this.s = s; ui = s.ui; }

    interface Change { EdObj on(EdObj o); }
    /** change every selected item it applies to (null: leave it), one undo step */
    void change(Change f) {
        Map<String, EdObj> ch = new LinkedHashMap<>();
        for (EdObj o : s.pages.selected()) { EdObj n = f.on(o); if (n != null) ch.put(n.id, n); }
        s.model.commit(ch);
        s.pages.refreshSelection();
    }
    private void data(String type, String k, Object v) { change(o -> !type.equals(o.type) ? null : o.with(d -> { if (v == null) d.remove(k); else d.put(k, v); })); }

    /** the selected underlines made again with a change */
    void underline(java.util.function.Consumer<Underline.Look> edit) {
        if (s.pages.selPage == null) return;
        List<String> keep = new java.util.ArrayList<>(s.pages.sel), added = new java.util.ArrayList<>(), gone = new java.util.ArrayList<>();
        Map<String, EdObj> ch = new LinkedHashMap<>();
        for (Underline.Look look : Underline.looks(s.pages.selected(), s.pages.selectionPageItems())) {
            Underline.Look next = Underline.copy(look);
            edit.accept(next);
            List<EdObj> put = new java.util.ArrayList<>();
            for (EdObj p : look.parts) keep.remove(p.id);
            added.addAll(Underline.remake(look, next, put, gone));
            for (EdObj o : put) ch.put(o.id, o);
        }
        if (ch.isEmpty()) return;
        for (String id : gone) ch.put(id, null);
        s.model.commit(ch);
        keep.addAll(added);
        s.pages.select(s.pages.selPage, keep);
    }

    // MARK: the bar

    boolean shown() { return bar != null; }
    /** My stickers › From this page is waiting for something to be circled */
    boolean stickerWanted;
    void show(RectF r) {
        if (bar != null) { s.removeView(bar); bar = null; }
        closeArea();
        if (r == null || s.pages.sel.isEmpty() || s.pages.tool.equals("connector")) return;
        if (stickerWanted) {
            stickerWanted = false;
            List<String> ids = new ArrayList<>(s.pages.sel);
            s.postDelayed(() -> { if (ids.equals(s.pages.sel)) Stickers.ask(s, s.pages.selected(), null); }, 250);
        }
        LinearLayout l = ui.row();
        l.setPadding(ui.px(6), 0, ui.px(6), 0);
        fill(l);
        HorizontalScrollView h = new HorizontalScrollView(s.getContext());
        h.setHorizontalScrollBarEnabled(false);
        h.setHorizontalFadingEdgeEnabled(true);
        h.setFadingEdgeLength(ui.px(22));
        h.addView(l, new FrameLayout.LayoutParams(-2, ui.px(48)));
        FrameLayout f = new FrameLayout(s.getContext());
        f.addView(h, new FrameLayout.LayoutParams(-2, ui.px(48)));
        f.setBackground(ui.round(ui.panel, 16, true));
        f.setClipToOutline(true);
        f.setElevation(ui.px(9));
        f.setClickable(true);
        bar = f;
        s.addView(f, new FrameLayout.LayoutParams(-2, ui.px(48)));
        follow();
        f.setAlpha(0);
        f.animate().alpha(1).setDuration(140).start();
    }

    /** beside the selection, clear of its handles and of the bars */
    void follow() {
        if (bar == null || s.pages.selPage == null || s.pages.sel.isEmpty() || s.pages.selectionBox() == null) return;
        RectF r = s.pages.screenBox();
        int W = s.getWidth(), g = ui.px(10);
        bar.measure(View.MeasureSpec.makeMeasureSpec(W - g * 2, View.MeasureSpec.AT_MOST), View.MeasureSpec.makeMeasureSpec(ui.px(48), View.MeasureSpec.EXACTLY));
        int w = Math.min(W - g * 2, bar.getMeasuredWidth()), h = ui.px(48);
        float top = s.pages.topInset + ui.px(8), low = s.getHeight() - s.pages.bottomInset - ui.px(8) - h;
        // under it; with no room there, above the turning handle; else at the foot of the screen
        float y = r.bottom + ui.px(18);
        if (y > low) y = r.top - ui.px(58) - h;
        if (y < top) y = low;
        FrameLayout.LayoutParams p = new FrameLayout.LayoutParams(w, h, Gravity.TOP | Gravity.LEFT);
        p.leftMargin = (int) Math.max(g, Math.min(W - g - w, r.centerX() - w / 2f));
        p.topMargin = (int) Math.max(top, Math.min(low, y));
        bar.setLayoutParams(p);
    }

    private void add(LinearLayout l, String ic, String label, Runnable tap) { l.addView(ui.icon(ic, label, 19, ui.ink, tap), ui.size(42, 44)); }
    private void add(LinearLayout l, String ic, String label, java.util.function.Consumer<View> tap) { FrameLayout f = ui.icon(ic, label, 19, ui.ink, null); f.setOnClickListener(tap::accept); l.addView(f, ui.size(42, 44)); }
    private void line(LinearLayout l) { View v = new View(s.getContext()); v.setBackgroundColor(ui.line); l.addView(v, ui.m(ui.size(1, 26), 6, 0, 6, 0)); }

    private void fill(LinearLayout l) {
        List<EdObj> items = s.pages.selected();
        Set<String> types = new HashSet<>();
        for (EdObj o : items) types.add(o.type);
        EdObj one = items.size() == 1 ? items.get(0) : null;
        boolean ink = types.contains("stroke"), text = types.contains("text"), words = false;
        EdObj washi = null;
        for (EdObj o : items) {
            if (NotebookView.isWashi(o)) washi = o;
            words |= o.isStroke() && !"highlighter".equals(o.tool);
        }
        if (ink || types.contains("connector")) {
            colours(l, items);
            if (ink) {
                add(l, "minus", "Thinner", () -> change(o -> o.isStroke() ? o.with(d -> d.put("size", Math.max(0.3, o.size * 0.8))) : null));
                double avg = 0; int n = 0;
                for (EdObj o : items) if (o.isStroke()) { avg += o.size; n++; }
                TextView z = ui.chip(Ui.one(avg / Math.max(1, n)), false, null);
                z.setContentDescription("Ink size");
                z.setOnClickListener(v -> sizes(z));
                l.addView(z, ui.size(-2, 34));
                add(l, "plus", "Thicker", () -> change(o -> o.isStroke() ? o.with(d -> d.put("size", Math.min(80, o.size * 1.25))) : null));
            }
            line(l);
        }
        // underlines (and plain lines): style, height, spacing, colour and thickness in one panel
        Set<String> underlines = new HashSet<>();
        if (types.contains("shape")) {
            List<Underline.Look> looks = Underline.looks(items, s.pages.selectionPageItems());
            for (Underline.Look k : looks) if (!k.adopted) for (EdObj p : k.parts) underlines.add(p.id);
            if (!looks.isEmpty()) add(l, "underline", "Underline style", v -> new ToolPanels(s).underlineSelected(v));
        }
        boolean allUnderline = true;
        for (EdObj o : items) allUnderline &= underlines.contains(o.id);
        // shapes: line colour, fill, width, dashed
        if (types.contains("shape") && !allUnderline) {
            add(l, "pencil-line", "Line", v -> colourMenu(v, "Line colour", false, c -> data("shape", "stroke", c)));
            add(l, "droplet", "Fill", v -> colourMenu(v, "Fill", true, c -> data("shape", "fill", c.isEmpty() ? "" : c + "55")));
            add(l, "minus", "Line width", v -> {
                List<Ui.Item> w = new ArrayList<>();
                for (int z : new int[] {1, 2, 3, 4, 6, 8, 12}) w.add(new Ui.Item(null, String.valueOf(z), () -> data("shape", "strokeWidth", z)));
                ui.menu(v, "Line width", w, 180);
            });
            boolean dashed = false;
            for (EdObj o : items) if ("shape".equals(o.type)) dashed |= o.data().optBoolean("dash");
            final boolean was = dashed;
            add(l, "square-dashed", "Dashed line", () -> data("shape", "dash", !was));
        }
        // text: font, size, colour
        if (text) {
            ToolPanels tp = new ToolPanels(s);
            String f = "sans";
            for (EdObj o : items) if ("text".equals(o.type)) f = o.data().optString("font", "sans");
            final String ff = f;
            add(l, "type", "Font", v -> tp.fonts(v, ff, k -> resize(d -> d.put("font", k))));
            add(l, "minus", "Smaller text", () -> resize(d -> d.put("fontSize", Math.max(8, d.optDouble("fontSize", 20) - 2))));
            add(l, "plus", "Larger text", () -> resize(d -> d.put("fontSize", Math.min(200, d.optDouble("fontSize", 20) + 2))));
            add(l, "palette", "Text colour", v -> colourMenu(v, "Text colour", false, this::textColour));
            if (one != null) add(l, "square-pen", "Edit text", () -> { EdConfig.Page p = s.pages.selPage; s.pages.clearSelection(); s.typing.start(p, 0, 0, one); });
        }
        if (one != null && "image".equals(one.type)) {
            add(l, "crop", "Crop", () -> s.pictures.crop(one));
            add(l, "rotate-cw", "Rotate 90°", this::quarter);
            add(l, "replace", "Replace picture", () -> s.pictures.replace(one));
            if (one.data().optString("originalFileId").isEmpty()) add(l, "wand-2", "Cut out the background", () -> s.pictures.cutOut(one));
            else { add(l, "eraser", "Fix the cut-out", () -> s.pictures.fix(one)); add(l, "image", "Put the background back", () -> s.pictures.uncut(one)); }
            add(l, "scan-text", "Text in picture", () -> s.pictures.text(one));
        }
        if (types.contains("image") || types.contains("shape")) add(l, "contrast", "Opacity", this::opacity);
        if (words) add(l, "scan-text", "Read text", () -> new HandRead(s).read(s.pages.selected(), false));
        if (washi != null) { final EdObj w = washi; add(l, "sliders-horizontal", "Customise washi", v -> {
            Washi st = new Washi(w.data().optJSONObject("washi"));
            st.width = w.h;
            new ToolPanels(s).washi(v, st, n -> change(o -> { if (!NotebookView.isWashi(o)) return null; EdObj x = o.with(d -> { d.put("washi", n.json()); d.put("base", n.top.base); d.put("opacity", n.opacity); String png = n.previewPng((float) o.w, (float) n.width, o.id); if (png.isEmpty()) d.remove("preview"); else d.put("preview", png); });
                // wider or narrower about its middle line
                double th = Math.toRadians(o.rot), half = (o.h - n.width) / 2;
                x.x -= Math.sin(th) * half; x.y += Math.cos(th) * half; x.h = n.width; x.set("x", x.x); x.set("y", x.y); x.set("height", x.h); return x; }));
        }); }
        add(l, "copy", "Copy", () -> { s.clip.copy(); ui.toast("Copied"); });
        add(l, "scissors", "Cut", s.clip::cut);
        add(l, "files", "Duplicate", s.pages::duplicateSelection);
        add(l, "ellipsis", "More for the selection", v -> more(v, null));
        l.addView(ui.icon("trash-2", "Delete", 19, ui.red, s.pages::deleteSelection), ui.size(42, 44));
        add(l, "check", "Done", s.pages::clearSelection);
    }
    private void textColour(String c) {
        change(o -> !"text".equals(o.type) ? null : o.with(d -> { d.put("color", c); org.json.JSONArray sp = d.optJSONArray("spans"); if (sp != null) { org.json.JSONArray n = new org.json.JSONArray(sp.toString()); for (int i = 0; i < n.length(); i++) n.getJSONObject(i).remove("c"); d.put("spans", n); } }));
    }
    /** the palette's colours (and No fill), with the whole colour panel behind More */
    private void colourMenu(View at, String title, boolean none, java.util.function.Consumer<String> pick) {
        LinearLayout c = ui.col();
        c.addView(ui.head(title));
        Ui.Flow f = ui.flow(4);
        Ui.Pop[] p = new Ui.Pop[1];
        List<String> l = new ArrayList<>();
        if (none) l.add("");
        l.addAll(new ColorPanel(s, "ink").palette());
        for (String x : l) f.put(ui.dot(x, 28, false, x.isEmpty() ? "No fill" : title + " " + x, () -> { p[0].close(); pick.accept(x); }), ui.px(37), ui.px(38));
        FrameLayout any = ui.icon("plus", "More colours", 18, ui.ink, null);
        any.setOnClickListener(v -> { p[0].close(); new ColorPanel(s, "ink").open(at, "", -1, pick); });
        f.put(any, ui.px(37), ui.px(38));
        c.addView(f);
        p[0] = ui.pop(c, at, 300);
    }
    /** text boxes changed: as tall as their words need */
    private void resize(EdObj.Edit f) {
        change(o -> { if (!"text".equals(o.type)) return null; EdObj n = o.with(f); n.h = TextDraw.height(n.data(), n.w); return n; });
    }

    private String colourOf(List<EdObj> items) {
        String c = null;
        for (EdObj o : items) { String h = "connector".equals(o.type) ? o.data().optString("color") : NotebookView.hue(o); if (h.isEmpty()) continue; if (c == null) c = h.toLowerCase(); else if (!c.equalsIgnoreCase(h)) return ""; }
        return c == null ? "" : c;
    }
    void colour(String c) {
        change(o -> {
            if (o.isStroke() || "connector".equals(o.type)) return o.with(d -> d.put("color", c));
            if ("text".equals(o.type)) return o.with(d -> { d.put("color", c); org.json.JSONArray sp = d.optJSONArray("spans"); if (sp != null) { org.json.JSONArray n = new org.json.JSONArray(sp.toString()); for (int i = 0; i < n.length(); i++) n.getJSONObject(i).remove("c"); d.put("spans", n); } });
            if ("shape".equals(o.type) && !NotebookView.isWashi(o)) return o.with(d -> {
                String f = d.optString("fill", ""), was = d.optString("stroke", "");
                if ("tape".equals(d.optString("kind"))) { d.put("fill", c); return; }
                d.put("stroke", c);
                if (!f.isEmpty() && f.toLowerCase().startsWith(was.toLowerCase()) && was.length() == 7) d.put("fill", c + f.substring(7));
            });
            return null;
        });
    }
    private void colours(LinearLayout l, List<EdObj> items) {
        ColorPanel cp = new ColorPanel(s, "ink");
        String now = colourOf(items);
        List<String> p = cp.palette();
        for (String c : p) l.addView(ui.dot(c, 22, c.equalsIgnoreCase(now), "Ink colour " + c, () -> colour(c)), ui.size(33, 44));
        add(l, "plus", "More colours", v -> cp.open(v, now, -1, this::colour));
    }
    private void sizes(View at) {
        LinearLayout c = ui.col();
        Ui.Flow f = ui.flow(6);
        Ui.Pop[] p = new Ui.Pop[1];
        for (double z : new double[] {0.5, 1, 1.5, 2, 3, 4, 6, 8, 12, 16, 24}) f.put(ui.chip(Ui.one(z), false, () -> { p[0].close(); change(o -> o.isStroke() ? o.with(d -> d.put("size", z)) : null); }), ui.px(52), ui.px(40));
        c.addView(ui.head("One size for all"));
        c.addView(f);
        p[0] = ui.pop(c, at, 270);
    }
    private void opacity(View at) {
        List<Ui.Item> l = new ArrayList<>();
        for (int z : new int[] {100, 75, 50, 25}) l.add(new Ui.Item(null, z + "%", () -> change(o -> "image".equals(o.type) || "shape".equals(o.type) ? o.with(d -> d.put("opacity", z / 100.0)) : null)));
        ui.menu(at, "Opacity", l, 180);
    }
    /** any angle, about its middle */
    private void rotation(View at, String id) {
        EdObj o = s.model.objs.get(id);
        if (o == null) return;
        LinearLayout c = ui.slider("Rotation", ((o.rot % 360) + 540) % 360 - 180, -180, 180, v -> Math.round(v) + "°", v -> {});
        Ui.Slide sl = (Ui.Slide) c.getTag();
        sl.done = () -> change(x -> turned(x, Math.round(sl.value)));
        ui.pop(c, at, 280);
    }
    private static EdObj turned(EdObj o, double to) {
        EdObj n = o.dup();
        double[] m = o.toPage(o.w / 2, o.h / 2);
        n.rot = (to + 360) % 360;
        double[] q = n.toPage(o.w / 2, o.h / 2);
        n.x += m[0] - q[0]; n.y += m[1] - q[1];
        n.stamp();
        return n;
    }
    /** a quarter turn about its middle */
    void quarter() {
        change(o -> {
            if ("connector".equals(o.type)) return null;
            EdObj n = o.dup();
            double[] m = o.toPage(o.w / 2, o.h / 2);
            n.rot = (o.rot + 90) % 360;
            double[] q = n.toPage(o.w / 2, o.h / 2);
            n.x += m[0] - q[0]; n.y += m[1] - q[1];
            n.stamp();
            return n;
        });
    }

    // MARK: everything else

    void more(View at, float[] xy) {
        List<EdObj> items = s.pages.selected();
        if (items.isEmpty()) return;
        EdObj one = items.size() == 1 ? items.get(0) : null;
        boolean ink = false, text = false;
        Set<String> groups = new HashSet<>();
        for (EdObj o : items) { ink |= o.isStroke() && !"highlighter".equals(o.tool); text |= "text".equals(o.type); groups.add(o.group()); }
        boolean grouped = groups.size() == 1 && !groups.contains("");
        List<Ui.Item> l = new ArrayList<>();
        if (xy != null && !Stickers.usable(items).isEmpty()) l.add(new Ui.Item("sticker", "Save as sticker…", () -> Stickers.ask(s, items, null)));
        else if (!Stickers.usable(items).isEmpty()) l.add(new Ui.Item("sticker", "Save as sticker", () -> Stickers.ask(s, items, at)));
        if (ink) {
            l.add(new Ui.Item("scan-text", "Read text", () -> new HandRead(s).read(items, false)));
            l.add(new Ui.Item("text-cursor-input", "Convert to text", () -> new HandRead(s).read(items, true)));
            l.add(new Ui.Item("square-pen", "Edit words", () -> editWords(items)));
            l.add(new Ui.Item("sticker", "Save as sticker", () -> {
                android.graphics.RectF box = s.pages.selectionBox();
                if (box == null) return;
                box.inset(-4, -4);
                s.cmd("store-file", "reqId", "", "data", Pictures.b64(Pictures.png(s.pages.picture(s.pages.selPage, box, 3, true))), "name", "Sticker", "type", "image/png", "sticker", true);
                ui.toast("Saved to My stickers");
            }));
        }
        if (text) l.add(new Ui.Item("signature", "Turn into my handwriting", () -> toHandwriting(items)));
        if (s.cfg.layers.length() > 0) l.add(new Ui.Item("layers", "Move to layer", () -> layers(at)));
        l.add(new Ui.Item("scissors", "Cut", s.clip::cut));
        l.add(new Ui.Item("copy", "Copy", () -> { s.clip.copy(); ui.toast("Copied"); }));
        l.add(new Ui.Item("files", "Duplicate", s.pages::duplicateSelection));
        l.add(new Ui.Item("link-2", one != null && one.link() != null ? "Edit link…" : "Add link…", () -> link(items.get(0))));
        if (items.size() > 1 || grouped) l.add(new Ui.Item(grouped ? "ungroup" : "group", grouped ? "Ungroup" : "Group", () -> { String g = EdObj.newId(); change(o -> { EdObj n = o.dup(); n.set("groupId", grouped ? null : g); n.stamp(); return n; }); }));
        if (items.size() > 1) l.add(new Ui.Item("between-horizontal-start", "Line up…", () -> align(at)));
        l.add(new Ui.Item("rotate-cw", "Rotate 90°", this::quarter));
        if (one != null && !"connector".equals(one.type)) l.add(new Ui.Item("rotate-cw", "Rotation…", () -> rotation(at, one.id)));
        l.add(new Ui.Item("bring-to-front", "Bring to front", () -> order(true)));
        l.add(new Ui.Item("send-to-back", "Send to back", () -> order(false)));
        l.add(new Ui.Item("lock", "Lock", () -> { change(o -> { EdObj n = o.dup(); n.set("locked", true); n.stamp(); return n; }); s.pages.clearSelection(); ui.toast("Locked. Hold it to unlock"); }));
        if (!s.cfg.board) l.add(new Ui.Item("graduation-cap", "Flash card…", () -> new FlashCard(s).open()));
        l.add(new Ui.Item("camera", "Screenshot", () -> shot(at)));
        if (one != null && "image".equals(one.type)) {
            l.add(new Ui.Item("scan-text", "Text in picture (OCR)", () -> { RectF r = one.pageBounds(); EdConfig.Page p = s.pages.selPage; Bitmap b = s.pages.picture(p, r, 3, false); ui.toast("Reading the text…"); ReadArea.read(s, b, t -> ReadArea.show(s, t, p, r)); }));
            l.add(new Ui.Item("scaling", "Original size", () -> change(o -> { EdObj n = o.dup(); JSONObject c = o.data().optJSONObject("crop"); double nw = c != null ? c.optDouble("width") : o.data().optDouble("naturalWidth", o.w), nh = c != null ? c.optDouble("height") : o.data().optDouble("naturalHeight", o.h), k = Math.min(1, s.pages.selPage.w * 0.95 / nw); n.w = nw * k; n.h = nh * k; n.stamp(); return n; })));
        }
        if (xy != null) {
            if (one != null) l.add(new Ui.Item("message-square-plus", "Comment", () -> { RectF r = one.pageBounds(); addComment(s.pages.selPage, r.right + 4, r.top - 30, null); }));
            if (one != null && "text".equals(one.type) && !one.data().optString("text").isEmpty()) l.add(new Ui.Item("book-a", "Look Up", () -> PdfText.lookUp(s, one.data().optString("text"))));
            l.add(Ui.LINE);
            l.add(new Ui.Item("trash-2", "Delete", s.pages::deleteSelection).danger());
        }
        if (xy != null) ui.menuAt(xy[0], xy[1], null, l); else ui.menu(at, null, l, 280);
    }

    // MARK: an area with nothing of yours in it: Read text, Copy, Share, Flash card

    private View areaBar;
    boolean closeArea() { if (areaBar == null) return false; s.removeView(areaBar); areaBar = null; return true; }
    void area(EdConfig.Page p, RectF box) {
        closeArea();
        LinearLayout row = ui.row();
        row.setPadding(ui.px(6), ui.px(2), ui.px(6), ui.px(2));
        java.util.function.Supplier<Bitmap> pic = () -> s.pages.picture(p, box, 3, false);
        row.addView(ui.button("Read text", false, () -> {
            closeArea();
            String words = s.pdfText.within(p, box);
            if (!words.isEmpty()) ReadArea.show(s, words, p, box);
            else { ui.toast("Reading the text…"); ReadArea.read(s, pic.get(), t -> ReadArea.show(s, t, p, box)); }
        }), ui.size(-2, 44));
        row.addView(ui.button("Copy", false, () -> { closeArea(); s.pictures.copy(pic.get()); }), ui.size(-2, 44));
        row.addView(ui.button("Share", false, () -> { closeArea(); s.pictures.share(pic.get(), s.cfg.title + ".png"); }), ui.size(-2, 44));
        if (!s.cfg.board) row.addView(ui.button("Flash card", false, () -> { closeArea(); new FlashCard(s).open(pic.get()); }), ui.size(-2, 44));
        row.addView(ui.icon("x", "Close", 18, ui.ink, this::closeArea), ui.size(44, 44));
        HorizontalScrollView h = new HorizontalScrollView(s.getContext());
        h.setHorizontalScrollBarEnabled(false);
        h.addView(row);
        h.setBackground(ui.round(ui.panel, 14, true));
        h.setElevation(ui.px(9));
        areaBar = h;
        FrameLayout.LayoutParams at = new FrameLayout.LayoutParams(-2, -2, Gravity.TOP | Gravity.CENTER_HORIZONTAL);
        at.topMargin = (int) s.pages.topInset + ui.px(10);
        at.leftMargin = at.rightMargin = ui.px(10);
        s.addView(h, at);
    }

    private void layers(View at) {
        List<Ui.Item> l = new ArrayList<>();
        for (int i = s.cfg.layers.length() - 1; i >= -1; i--) {
            JSONObject o = i < 0 ? null : s.cfg.layers.optJSONObject(i);
            String id = o == null ? "" : o.optString("id"), name = o == null ? "Layer 1" : o.optString("name", "Layer");
            l.add(new Ui.Item("layers", name, () -> { change(x -> x.with(d -> { if (id.isEmpty()) d.remove("layer"); else d.put("layer", id); })); s.pages.all(); ui.toast("Moved to " + name); }));
        }
        ui.menu(at, "Move to layer", l);
    }
    void order(boolean front) {
        double z = 0, lo = 0;
        for (EdObj o : s.model.on(s.pages.selPage.owner)) { z = Math.max(z, o.z); lo = Math.min(lo, o.z); }
        double[] at = {front ? z + 1 : lo - s.pages.sel.size()};
        change(o -> { EdObj n = o.dup(); n.z = at[0]++; n.stamp(); return n; });
    }
    private void align(View at) {
        String[][] a = {{"left", "Left edges", "align-left"}, {"centre", "Centres", "align-center"}, {"right", "Right edges", "align-right"}, {"top", "Tops", "arrow-up"}, {"middle", "Middles", "minus"}, {"bottom", "Bottoms", "arrow-down"}, {"across", "Space evenly across", "move-horizontal"}, {"down", "Space evenly down", "arrow-down-up"}};
        List<Ui.Item> l = new ArrayList<>();
        for (String[] k : a) l.add(new Ui.Item(k[2], k[1], () -> alignTo(k[0])));
        ui.menu(at, "Line up", l, 260);
    }
    void alignTo(String k) {
        // things that belong together (groups) move as one
        Map<String, List<EdObj>> sets = new LinkedHashMap<>();
        for (EdObj o : s.pages.selected()) if (!"connector".equals(o.type)) sets.computeIfAbsent(o.group().isEmpty() ? o.id : o.group(), x -> new ArrayList<>()).add(o);
        List<List<EdObj>> g = new ArrayList<>(sets.values());
        List<RectF> b = new ArrayList<>();
        for (List<EdObj> x : g) { RectF r = null; for (EdObj o : x) if (r == null) r = o.pageBounds(); else r.union(o.pageBounds()); b.add(r); }
        RectF all = s.pages.selectionBox();
        Map<String, EdObj> ch = new LinkedHashMap<>();
        Integer[] ord = new Integer[g.size()];
        for (int i = 0; i < ord.length; i++) ord[i] = i;
        boolean across = k.equals("across"), down = k.equals("down");
        java.util.Arrays.sort(ord, (i, j) -> Float.compare(down ? b.get(i).top : b.get(i).left, down ? b.get(j).top : b.get(j).left));
        float sum = 0;
        for (RectF r : b) sum += down ? r.height() : r.width();
        float gap = ord.length > 1 ? ((down ? all.height() : all.width()) - sum) / (ord.length - 1) : 0, at = down ? all.top : all.left;
        for (int i : ord) {
            RectF r = b.get(i);
            float dx = 0, dy = 0;
            switch (k) {
                case "left": dx = all.left - r.left; break; case "centre": dx = all.centerX() - r.centerX(); break; case "right": dx = all.right - r.right; break;
                case "top": dy = all.top - r.top; break; case "middle": dy = all.centerY() - r.centerY(); break; case "bottom": dy = all.bottom - r.bottom; break;
                case "across": dx = at - r.left; at += r.width() + gap; break;
                default: dy = at - r.top; at += r.height() + gap;
            }
            for (EdObj o : g.get(i)) { EdObj n = o.dup(); n.x += dx; n.y += dy; n.stamp(); ch.put(n.id, n); }
        }
        s.model.commit(ch);
        s.pages.refreshSelection();
    }

    void link(EdObj o) {
        JSONObject l = o.link();
        String now = "";
        if (l != null) { now = l.optString("url"); for (int i = 0; i < s.cfg.pages.size(); i++) if (s.cfg.pages.get(i).id.equals(l.optString("pageId"))) now = "" + (i + 1); }
        List<String> ids = s.pages.withGroup(o);
        java.util.function.Consumer<JSONObject> set = v -> { Map<String, EdObj> ch = new LinkedHashMap<>(); for (String id : ids) { EdObj n = s.model.objs.get(id); if (n == null) continue; n = n.dup(); n.set("link", v); n.stamp(); ch.put(id, n); } s.model.commit(ch); };
        ui.ask("Link", "A web address, or a page number of this notebook", "https://… or a page number", now, "Save", false, l == null ? null : "Remove", () -> set.accept(null), t -> {
            t = t.trim();
            if (t.isEmpty()) return;
            try {
                JSONObject n = new JSONObject();
                if (t.matches("\\d+") && Integer.parseInt(t) >= 1 && Integer.parseInt(t) <= s.cfg.pages.size()) n.put("pageId", s.cfg.pages.get(Integer.parseInt(t) - 1).id); else n.put("url", t.contains("://") ? t : "https://" + t);
                set.accept(n);
                ui.toast("Linked. Tap it to open");
            } catch (Exception ignored) {}
        });
    }

    private void shot(View at) {
        List<Ui.Item> l = new ArrayList<>();
        l.add(new Ui.Item("copy", "Copy as a picture", () -> { Bitmap b = shot(3); if (b != null) s.pictures.copy(b); }));
        l.add(new Ui.Item("share", "Save or share…", () -> { Bitmap b = shot(3); if (b != null) s.pictures.share(b, s.cfg.title + ".png"); }));
        l.add(new Ui.Item("clipboard-paste", "Paste into the page", () -> { RectF r = s.pages.selectionBox(); EdConfig.Page p = s.pages.selPage; Bitmap b = shot(3); if (b != null) { s.pages.clearSelection(); s.pictures.store(b, p, r.centerX() + 24, r.centerY() + 24, r.width()); } }));
        ui.menu(at, "Screenshot", l);
    }
    /** the page inside the selection's frame */
    Bitmap shot(float k) { RectF r = s.pages.selectionBox(); if (r == null) return null; r.inset(-6, -6); return s.pages.picture(s.pages.selPage, r, k, false); }

    /** read what the writing says, correct it, write it again in My handwriting */
    private void editWords(List<EdObj> items) {
        List<List<EdObj>> lines = HandRead.lines(items);
        if (lines.isEmpty()) return;
        List<EdObj> ink = new ArrayList<>();
        for (List<EdObj> l : lines) ink.addAll(l);
        EdConfig.Page p = s.pages.selPage;
        ui.toast("Reading…");
        HandRead.reader(s.prefs.getString("read-lang", "en-US"), r -> HandRead.words(r, lines, 0, new StringBuilder(), t -> ConvertText.sheet(s, t, ink, p)), ui::toast);
    }

    private void toHandwriting(List<EdObj> items) { EdConfig.Page p = s.pages.selPage; s.pages.clearSelection(); toHandwriting(items, p); }
    /** text boxes being written by hand: request → the box */
    final Map<String, String> handwritten = new java.util.HashMap<>();
    void toHandwriting(List<EdObj> items, EdConfig.Page p) {
        for (EdObj o : items) if ("text".equals(o.type) && !o.data().optString("text").trim().isEmpty()) {
            JSONObject d = o.data();
            String rid = EdObj.newId();
            handwritten.put(rid, o.id);
            s.cmd("handwrite", "requestId", rid, "text", d.optString("text"), "pageId", p.id, "x", o.x + 4, "y", o.y + 4, "width", o.w - 8, "size", d.optDouble("fontSize", 20) * 1.2, "color", d.optString("color", "#1d1d1f"), "replaceIds", new org.json.JSONArray().put(o.id));
        }
        ui.toast("Writing it in your hand…");
    }

    // MARK: held still

    void heldAt(EdConfig.Page p, double x, double y, EdObj hit, float sx, float sy) {
        s.typing.finish();
        if (hit != null && hit.locked) {
            List<Ui.Item> l = new ArrayList<>();
            l.add(new Ui.Item("lock-open", "Unlock", () -> { EdObj n = hit.dup(); n.set("locked", false); n.stamp(); s.pages.one(n); }));
            ui.menuAt(sx, sy, null, l);
            return;
        }
        if (hit != null && !s.model.fixed(hit)) {
            if ("comment".equals(hit.type)) { comment(hit); return; }
            if (!s.pages.sel.contains(hit.id)) s.pages.select(p, s.pages.withGroup(hit));
            more(null, new float[] {sx, sy});
            return;
        }
        // words of a PDF: chosen like in any reader; anywhere else, the page's menu
        if ("pdf".equals(p.kind)) s.pdfText.hold(p, x, y, () -> pageMenu(p, x, y, sx, sy)); else pageMenu(p, x, y, sx, sy);
    }
    private void pageMenu(EdConfig.Page p, double x, double y, float sx, float sy) {
        List<Ui.Item> l = new ArrayList<>();
        l.add(new Ui.Item("clipboard-paste", "Paste", () -> s.clip.paste(p, x, y)).off(!s.clip.has()));
        l.add(new Ui.Item("type", "Type here", () -> s.typing.start(p, x, y, null)));
        l.add(new Ui.Item("message-square-plus", "Comment", () -> addComment(p, x, y, null)));
        l.add(new Ui.Item("text-select", "Select all", s::selectAll));
        l.add(Ui.LINE);
        if (!s.cfg.board) l.add(new Ui.Item("flag", p.flagged ? "Remove flag" : "Flag this page", () -> s.cmd("page-flag", "pageId", p.id)));
        l.add(new Ui.Item("search", "Search", s::openSearch));
        l.add(new Ui.Item("calculator", "Calculator", () -> new Calculator(s).open()));
        ui.menuAt(sx, sy, null, l);
    }

    // MARK: comments

    void addComment(EdConfig.Page p, double x, double y, String quote) {
        ui.ask("Comment", quote == null ? null : "“" + quote + "”", "Write a comment", "", "Add", true, null, null, t -> {
            if (t.trim().isEmpty() && quote == null) return;
            try {
                JSONObject d = new JSONObject().put("text", t.trim()).put("color", "#ffcc00");
                if (quote != null) d.put("quote", quote);
                s.pages.one(s.item(p, "comment", Math.max(0, Math.min(p.w - 30, x - 15)), Math.max(0, y - 15), 30, 30, d));
                s.model.flush();
            } catch (Exception ignored) {}
        });
    }
    void comment(EdObj o) {
        String q = o.data().optString("quote", "");
        ui.ask("Comment", q.isEmpty() ? null : "“" + q + "”", "Comment", o.data().optString("text"), "Save", true, "Delete", () -> { Map<String, EdObj> ch = new LinkedHashMap<>(); ch.put(o.id, null); s.model.commit(ch); }, t -> s.pages.one(o.with(d -> d.put("text", t))));
    }
}
