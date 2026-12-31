package com.ponpaul.orbit.nativeplugin.editor;

import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.PorterDuff;
import android.graphics.PorterDuffColorFilter;
import android.graphics.RectF;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;

/** your own stickers from what is on the page (EditorSticker.swift): a drawing, a picture, or several things
 *  together, without the paper behind them. They go to Stickers › My stickers, for every notebook. */
final class Stickers {
    private Stickers() {}

    /** cards, comments and lines between things aren't pictures */
    static boolean can(EdObj o) { return o.isStroke() || "image".equals(o.type) || "shape".equals(o.type) || "text".equals(o.type); }

    static List<EdObj> usable(List<EdObj> items) {
        List<EdObj> l = new ArrayList<>();
        for (EdObj o : items) if (can(o)) l.add(o);
        return l;
    }

    /** "As it is" or "With a white edge" */
    static void ask(EditorScreen s, List<EdObj> items, android.view.View at) {
        List<Ui.Item> l = Arrays.asList(
            new Ui.Item("pencil", "As it is", () -> save(s, items, false)),
            new Ui.Item("circle", "With a white edge", () -> save(s, items, true)));
        if (at != null) s.ui.menu(at, "Save as sticker", l, 250);
        else {
            RectF r = s.pages.screenBox();
            s.ui.menuAt(r.centerX(), r.centerY(), "Save as sticker", l);
        }
    }

    static void save(EditorScreen s, List<EdObj> all, boolean edge) {
        List<EdObj> items = usable(all);
        if (items.isEmpty()) { s.ui.toast("Choose a drawing or a picture first"); return; }
        StickerPanel.tab = 1;
        // one whole picture: its own file, so a GIF goes on moving
        EdObj o = items.get(0);
        if (!edge && items.size() == 1 && "image".equals(o.type) && o.rot == 0 && o.data().optJSONObject("crop") == null && !o.data().optString("fileId").isEmpty()) {
            s.cmd("save-sticker", "fileId", o.data().optString("fileId"));
            return;
        }
        Bitmap b = picture(s, items, edge);
        if (b == null) { s.ui.toast("That couldn’t be made into a sticker"); return; }
        s.cmd("store-file", "reqId", EdObj.newId(), "data", Pictures.b64(Pictures.png(b)), "name", "Sticker", "type", "image/png", "sticker", true);
    }

    static Bitmap picture(EditorScreen s, List<EdObj> items, boolean edge) {
        if (s.pages.selPage == null || items.isEmpty()) return null;
        RectF box = null;
        for (EdObj o : items) {
            RectF r = o.pageBounds();
            float m = o.isStroke() ? (float) o.size : 1;
            r.inset(-m, -m);
            if (box == null) box = r; else box.union(r);
        }
        if (box.width() <= 1 || box.height() <= 1) return null;
        float w = Math.max(3, Math.min(9, Math.max(box.width(), box.height()) * 0.03f));
        float in = edge ? -w - 2 : -2;
        box.inset(in, in);
        // sharp when made bigger, and never huge
        float k = Math.min(4, 1600 / Math.max(box.width(), box.height()));
        Bitmap plain = s.pages.alone(box, k, items);
        if (!edge) return plain;
        Bitmap out = Bitmap.createBitmap(plain.getWidth(), plain.getHeight(), Bitmap.Config.ARGB_8888);
        Canvas c = new Canvas(out);
        Paint white = new Paint(Paint.ANTI_ALIAS_FLAG | Paint.FILTER_BITMAP_FLAG);
        white.setColorFilter(new PorterDuffColorFilter(Color.WHITE, PorterDuff.Mode.SRC_IN));
        for (float ring : new float[] {w * k, w * k * 0.5f}) for (int i = 0; i < 28; i++) {
            double a = i / 28.0 * 2 * Math.PI;
            c.drawBitmap(plain, (float) (Math.cos(a) * ring), (float) (Math.sin(a) * ring), white);
        }
        c.drawBitmap(plain, 0, 0, null);
        return out;
    }
}
