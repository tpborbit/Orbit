package com.ponpaul.orbit.nativeplugin.editor;

import android.content.Context;
import android.graphics.Typeface;
import android.net.Uri;
import android.text.Editable;
import android.text.TextWatcher;
import android.view.Gravity;
import android.view.View;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.TextView;
import androidx.activity.result.contract.ActivityResultContracts;
import java.io.File;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.io.OutputStream;
import java.io.RandomAccessFile;
import java.nio.charset.StandardCharsets;
import java.util.LinkedHashMap;
import java.util.Locale;
import java.util.Map;
import java.util.TreeMap;
import java.util.function.Consumer;

/** fonts beyond the app's own list: the phone's, and .ttf / .otf files you import. A chosen one is saved as
 *  "ps:<its PostScript name>", the same key as on the iPad. */
final class Fonts {
    private Fonts() {}
    /** PostScript name to the file it's in */
    private static final Map<String, File> imported = new LinkedHashMap<>();
    private static final Map<String, Typeface> faces = new java.util.HashMap<>();
    private static Map<String, File> phone;
    /** PostScript name to the family name shown */
    private static final Map<String, String> families = new java.util.HashMap<>();

    static File folder(Context c) { return new File(c.getFilesDir(), "OrbitFonts"); }

    static void register(Context c) {
        imported.clear();
        File[] l = folder(c).listFiles();
        if (l != null) for (File f : l) { String[] n = names(f); if (n != null) { imported.put(n[0], f); families.put(n[0], n[1]); } }
    }

    static Typeface face(String key, boolean bold, boolean italic) {
        String ps = key.substring(3);
        Typeface f = faces.get(ps);
        if (f == null) {
            File file = imported.containsKey(ps) ? imported.get(ps) : phone().get(ps);
            if (file != null) try { f = Typeface.createFromFile(file); faces.put(ps, f); } catch (Exception ignored) {}
        }
        return Typeface.create(f == null ? Typeface.DEFAULT : f, (bold ? Typeface.BOLD : 0) | (italic ? Typeface.ITALIC : 0));
    }

    /** a font key's name to show */
    static String label(String key) {
        String ps = key.substring(3);
        if (!imported.containsKey(ps)) phone();
        if (families.containsKey(ps)) return families.get(ps);
        int dash = ps.lastIndexOf('-');
        return (dash > 0 && ps.endsWith("-Regular") ? ps.substring(0, dash) : ps).replaceAll("([a-z])([A-Z])", "$1 $2");
    }

    private static Map<String, File> phone() {
        if (phone != null) return phone;
        phone = new TreeMap<>(String.CASE_INSENSITIVE_ORDER);
        File[] l = new File("/system/fonts").listFiles();
        if (l != null) for (File f : l) {
            // one face for each family is enough (the plain one), and no emoji or symbol sets
            if (!f.getName().matches("(?i).*\\.(ttf|otf)") || f.getName().matches("(?i).*(emoji|symbol|-bold|italic|-light|-medium|-thin|-black|clock).*")) continue;
            String[] n = names(f);
            if (n != null) { phone.put(n[0], f); families.put(n[0], n[1]); }
        }
        return phone;
    }

    /** {PostScript name, family} from a font file's name table; null: not a .ttf / .otf font */
    static String[] names(File file) {
        try (RandomAccessFile f = new RandomAccessFile(file, "r")) {
            int version = f.readInt();
            if (version != 0x00010000 && version != 0x4F54544F && version != 0x74727565) return null;
            int tables = f.readUnsignedShort();
            long at = -1;
            for (int i = 0; i < tables; i++) {
                f.seek(12 + i * 16L);
                int tag = f.readInt();
                f.readInt();
                long off = f.readInt() & 0xffffffffL;
                if (tag == 0x6E616D65) at = off;
            }
            if (at < 0) return null;
            f.seek(at + 2);
            int count = f.readUnsignedShort(), strings = f.readUnsignedShort();
            String ps = null, family = null;
            for (int i = 0; i < count; i++) {
                f.seek(at + 6 + i * 12L);
                int platform = f.readUnsignedShort();
                f.readInt();
                int id = f.readUnsignedShort(), len = f.readUnsignedShort(), off = f.readUnsignedShort();
                if (id != 1 && id != 6) continue;
                byte[] b = new byte[len];
                f.seek(at + strings + off);
                f.readFully(b);
                String v = new String(b, platform == 1 ? StandardCharsets.ISO_8859_1 : StandardCharsets.UTF_16BE);
                if (id == 6 && ps == null) ps = v;
                if (id == 1 && (family == null || platform == 3)) family = v;
            }
            return ps == null || ps.isEmpty() ? null : new String[] {ps, family == null ? ps : family};
        } catch (Exception e) { return null; }
    }

    /** copies a font file in; its PostScript name, or null if it isn't a font */
    static String add(Context c, InputStream in, String name) {
        folder(c).mkdirs();
        File to = new File(folder(c), name.replaceAll("[^A-Za-z0-9._ \\-\\u0E00-\\u0E7F]", "_"));
        try (InputStream src = in; OutputStream out = new FileOutputStream(to)) {
            byte[] b = new byte[1 << 16];
            for (int n, all = 0; (n = src.read(b)) > 0;) { out.write(b, 0, n); if ((all += n) > 40_000_000) throw new java.io.IOException(); }
        } catch (Exception e) { to.delete(); return null; }
        String[] n = names(to);
        if (n == null) { to.delete(); return null; }
        faces.remove(n[0]);
        register(c);
        return n[0];
    }

    /** More fonts…: search, the fonts you imported (with a bin to remove one), the phone's, and Import font */
    static void more(EditorScreen s, String now, Consumer<String> pick) {
        Ui ui = s.ui;
        Context c = s.getContext();
        register(c);
        LinearLayout col = ui.col();
        col.setPadding(ui.px(16), 0, ui.px(16), ui.px(16));
        EditText search = ui.field("Search fonts", "");
        col.addView(search, Ui.full());
        LinearLayout list = ui.col();
        col.addView(ui.scroll(list), new LinearLayout.LayoutParams(-1, 0, 1));
        Ui.Pop[] pop = new Ui.Pop[1];
        Runnable[] fill = new Runnable[1];
        fill[0] = () -> {
            list.removeAllViews();
            String q = search.getText().toString().trim().toLowerCase(Locale.ROOT);
            if (!imported.isEmpty()) list.addView(ui.head("Imported"));
            for (String ps : imported.keySet()) if (label("ps:" + ps).toLowerCase(Locale.ROOT).contains(q)) {
                LinearLayout r = row(s, ps, now, pop, pick);
                r.addView(ui.icon("trash-2", "Remove font " + label("ps:" + ps), 17, ui.red, () -> { imported.get(ps).delete(); faces.remove(ps); register(c); fill[0].run(); }), ui.size(48, 48));
                list.addView(r);
            }
            list.addView(ui.head("On this phone"));
            for (String ps : phone().keySet()) if (!imported.containsKey(ps) && label("ps:" + ps).toLowerCase(Locale.ROOT).contains(q)) list.addView(row(s, ps, now, pop, pick));
        };
        col.addView(ui.button("Import font…", false, () -> s.pictures.launch(new ActivityResultContracts.OpenDocument(), new String[] {"font/*", "application/*"}, (Uri u) -> {
            if (u == null) return;
            String name = "font.ttf";
            try (android.database.Cursor q = c.getContentResolver().query(u, new String[] {android.provider.OpenableColumns.DISPLAY_NAME}, null, null, null)) { if (q != null && q.moveToFirst()) name = q.getString(0); } catch (Exception ignored) {}
            String ps = null;
            try { ps = add(c, c.getContentResolver().openInputStream(u), name); } catch (Exception ignored) {}
            if (ps == null) { ui.toast("That isn’t a .ttf or .otf font"); return; }
            pick.accept("ps:" + ps);
            fill[0].run();
        })), Ui.full());
        search.addTextChangedListener(new TextWatcher() {
            @Override public void beforeTextChanged(CharSequence a, int b, int d, int e) {}
            @Override public void onTextChanged(CharSequence a, int b, int d, int e) {}
            @Override public void afterTextChanged(Editable e) { fill[0].run(); }
        });
        fill[0].run();
        pop[0] = ui.sheet("Font", col, 420, 620);
    }

    private static LinearLayout row(EditorScreen s, String ps, String now, Ui.Pop[] pop, Consumer<String> pick) {
        Ui ui = s.ui;
        String key = "ps:" + ps, name = label(key);
        LinearLayout r = ui.row();
        r.setMinimumHeight(ui.px(48));
        TextView t = ui.text(name + "  กขค", 17, key.equals(now) ? ui.accent : ui.ink);
        t.setTypeface(face(key, false, false));
        t.setGravity(Gravity.CENTER_VERTICAL);
        t.setContentDescription("Font " + name);
        t.setOnClickListener((View v) -> { pop[0].close(); pick.accept(key); });
        r.addView(t, ui.grow(48));
        return r;
    }
}
