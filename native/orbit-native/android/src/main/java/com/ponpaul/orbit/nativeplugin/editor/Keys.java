package com.ponpaul.orbit.nativeplugin.editor;

import android.view.KeyEvent;
import java.util.LinkedHashMap;
import java.util.Map;

/** a hardware keyboard, with the iPad's shortcuts (EditorKeys.swift): Ctrl for Cmd */
final class Keys {
    private Keys() {}

    /** the tool a single letter picks ("" = the pen in use's own letter) */
    static String tool(int k) {
        switch (k) {
            case KeyEvent.KEYCODE_P: return "fountain";
            case KeyEvent.KEYCODE_N: return "ballpoint";
            case KeyEvent.KEYCODE_R: return "brush";
            case KeyEvent.KEYCODE_B: return "pencil";
            case KeyEvent.KEYCODE_I: return "highlighter";
            case KeyEvent.KEYCODE_E: return "eraser";
            case KeyEvent.KEYCODE_T: return "text";
            case KeyEvent.KEYCODE_S: return "shape";
            case KeyEvent.KEYCODE_K: return "laser";
            case KeyEvent.KEYCODE_L: case KeyEvent.KEYCODE_V: return "lasso";
            case KeyEvent.KEYCODE_H: case KeyEvent.KEYCODE_SPACE: return "hand";
            case KeyEvent.KEYCODE_C: return "connector";
            default: return null;
        }
    }

    static boolean handle(EditorScreen s, KeyEvent e) {
        boolean c = e.isCtrlPressed(), sh = e.isShiftPressed(), some = !s.pages.sel.isEmpty();
        int k = e.getKeyCode();
        if (c) switch (k) {
            case KeyEvent.KEYCODE_Z: if (sh) s.redo(); else s.undo(); return true;
            case KeyEvent.KEYCODE_Y: s.redo(); return true;
            case KeyEvent.KEYCODE_C: if (some) s.clip.copy(); else if (s.pdfText.has()) s.pdfText.copy(); return true;
            case KeyEvent.KEYCODE_X: s.clip.cut(); return true;
            case KeyEvent.KEYCODE_V: s.clip.paste(null, 0, 0); return true;
            case KeyEvent.KEYCODE_D: if (some) s.pages.duplicateSelection(); return true;
            case KeyEvent.KEYCODE_A: s.selectAll(); return true;
            case KeyEvent.KEYCODE_G:
                // with things chosen, group and ungroup; with nothing chosen, go to a page
                if (!some) s.goToPage(); else group(s, !sh);
                return true;
            case KeyEvent.KEYCODE_RIGHT_BRACKET: if (some) s.selection.order(true); return true;
            case KeyEvent.KEYCODE_LEFT_BRACKET: if (some) s.selection.order(false); return true;
            case KeyEvent.KEYCODE_F: s.openSearch(); return true;
            case KeyEvent.KEYCODE_P: ExportSheet.open(s); return true;
            case KeyEvent.KEYCODE_EQUALS: case KeyEvent.KEYCODE_PLUS: s.pages.zoomBy(1.25f); return true;
            case KeyEvent.KEYCODE_MINUS: s.pages.zoomBy(0.8f); return true;
            case KeyEvent.KEYCODE_0: s.pages.fitWidth(); return true;
            default: return false;
        }
        if (e.isAltPressed() || e.isMetaPressed()) return false;
        if (sh && k == KeyEvent.KEYCODE_1) { s.pages.fitPage(); return true; }
        float d = sh ? 10 : 1;
        switch (k) {
            case KeyEvent.KEYCODE_FORWARD_DEL: case KeyEvent.KEYCODE_DEL: if (!some) return false; s.pages.deleteSelection(); return true;
            case KeyEvent.KEYCODE_ESCAPE: if (s.full) s.setFull(false); else if (s.pdfText.has()) s.pdfText.clear(); else s.pages.clearSelection(); return true;
            case KeyEvent.KEYCODE_DPAD_LEFT: if (!some) return false; move(s, -d, 0); return true;
            case KeyEvent.KEYCODE_DPAD_RIGHT: if (!some) return false; move(s, d, 0); return true;
            case KeyEvent.KEYCODE_DPAD_UP: if (!some) return false; move(s, 0, -d); return true;
            case KeyEvent.KEYCODE_DPAD_DOWN: if (!some) return false; move(s, 0, d); return true;
            case KeyEvent.KEYCODE_PAGE_DOWN: s.pages.goTo(s.pages.currentPage() + 1, true); return true;
            case KeyEvent.KEYCODE_PAGE_UP: s.pages.goTo(s.pages.currentPage() - 1, true); return true;
            case KeyEvent.KEYCODE_MOVE_HOME: s.pages.goTo(0, true); return true;
            case KeyEvent.KEYCODE_MOVE_END: s.pages.goTo(s.cfg.pages.size() - 1, true); return true;
            default:
                String t = tool(k);
                if (t == null) return false;
                if (ToolBar.isPen(t)) s.cfg.penType = t;
                s.setTool(t);
                return true;
        }
    }

    private static void group(EditorScreen s, boolean on) {
        if (on && s.pages.sel.size() < 2) return;
        String g = EdObj.newId();
        s.selection.change(o -> { EdObj n = o.dup(); n.set("groupId", on ? g : null); n.stamp(); return n; });
    }
    private static void move(EditorScreen s, float dx, float dy) {
        Map<String, EdObj> ch = new LinkedHashMap<>();
        for (EdObj o : s.pages.selected()) {
            if (o.locked || "connector".equals(o.type)) continue;
            EdObj n = o.dup();
            n.x += dx; n.y += dy;
            n.stamp();
            ch.put(n.id, n);
        }
        s.model.commit(ch);
        s.pages.refreshSelection();
    }
}
