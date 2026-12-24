package com.ponpaul.orbit.nativeplugin.editor;

import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.Context;
import android.net.Uri;
import java.util.ArrayList;
import java.util.List;

/** copy, cut and paste: items between pages and notebooks; words and pictures from other apps */
final class Clip {
    private final EditorScreen s;
    /** kept while Orbit runs, so it can be pasted in another notebook */
    private static final List<EdObj> items = new ArrayList<>();
    private static float cx, cy;
    private static final String MARK = "Orbit items";
    Clip(EditorScreen s) { this.s = s; }

    private ClipboardManager board() { return (ClipboardManager) s.getContext().getSystemService(Context.CLIPBOARD_SERVICE); }
    private boolean mine() { try { ClipData c = board().getPrimaryClip(); return !items.isEmpty() && (c == null || c.getDescription() != null && MARK.contentEquals(String.valueOf(c.getDescription().getLabel()))); } catch (Exception e) { return !items.isEmpty(); } }
    boolean has() { try { return !items.isEmpty() || board().hasPrimaryClip(); } catch (Exception e) { return !items.isEmpty(); } }

    int copy() {
        List<EdObj> l = s.pages.selected();
        if (l.isEmpty()) return 0;
        items.clear();
        StringBuilder t = new StringBuilder();
        for (EdObj o : l) { items.add(o.dup()); if ("text".equals(o.type)) t.append(t.length() > 0 ? "\n" : "").append(o.data().optString("text")); }
        android.graphics.RectF b = s.pages.selectionBox();
        cx = b.centerX(); cy = b.centerY();
        try { board().setPrimaryClip(ClipData.newPlainText(MARK, t)); } catch (Exception ignored) {}
        return l.size();
    }
    void cut() { if (copy() > 0) s.pages.deleteSelection(); }
    void text(String t) { try { board().setPrimaryClip(ClipData.newPlainText("Orbit", t)); s.ui.toast("Copied"); } catch (Exception ignored) {} }

    /** at a place on a page, or in the middle of the one in view */
    void paste(EdConfig.Page p, double x, double y) {
        double[] at = {x, y};
        boolean here = p != null;
        if (p == null) p = s.pages.centrePage(at);
        if (p == null) return;
        if (mine()) {
            // the same page and nowhere asked for: beside the original; else where you are
            boolean same = !here && items.get(0).owner.equals(p.owner);
            double dx = same ? 20 : at[0] - cx, dy = same ? 20 : at[1] - cy;
            s.pages.place(NotebookView.copies(items, p.owner, s.model.nextZ(p.owner), dx, dy), p);
            if (same) for (EdObj o : items) { o.x += 20; o.y += 20; }
            if (!s.pages.tool.equals("lasso")) { s.pages.tool = s.cfg.tool = "lasso"; s.rebuild(); }
            return;
        }
        try {
            ClipData c = board().getPrimaryClip();
            if (c == null || c.getItemCount() == 0) { s.ui.toast("Nothing to paste"); return; }
            Uri u = c.getItemAt(0).getUri();
            String type = u == null ? null : s.getContext().getContentResolver().getType(u);
            if (u != null && type != null && type.startsWith("image/")) { s.pictures.addAt(u, p, at[0], at[1]); return; }
            CharSequence t = c.getItemAt(0).coerceToText(s.getContext());
            if (t == null || t.toString().trim().isEmpty()) { s.ui.toast("Nothing to paste"); return; }
            s.typing.put(p, at[0], at[1], t.toString());
        } catch (Exception e) { s.ui.toast("Nothing to paste"); }
    }
}
