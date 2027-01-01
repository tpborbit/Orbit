package com.ponpaul.orbit.nativeplugin.editor;

import android.graphics.Color;
import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.List;
import java.util.zip.ZipEntry;
import java.util.zip.ZipInputStream;
import org.json.JSONArray;
import org.json.JSONObject;

/** a palette file: .gpl (GIMP, Inkscape), .ase (Adobe), .swatches (Procreate), as the iPad reads them */
final class PaletteFile {
    final String name;
    final List<String> colours;
    private PaletteFile(String name, List<String> colours) { this.name = name; this.colours = colours; }

    /** null: not a palette file (or one with no colours) */
    static PaletteFile of(byte[] d) {
        try {
            PaletteFile f = null;
            if (d.length > 12 && d[0] == 'A' && d[1] == 'S' && d[2] == 'E' && d[3] == 'F') f = ase(d);
            else if (d.length > 4 && d[0] == 'P' && d[1] == 'K') f = swatches(d);
            else if (d.length > 12 && new String(d, 0, 12, StandardCharsets.US_ASCII).equals("GIMP Palette")) f = gpl(new String(d, StandardCharsets.UTF_8));
            return f == null || f.colours.isEmpty() ? null : f;
        } catch (Exception e) { return null; }
    }
    private static String hex(double r, double g, double b) { return ColorPanel.hex(Color.rgb(byteOf(r), byteOf(g), byteOf(b))); }
    private static int byteOf(double v) { return (int) Math.max(0, Math.min(255, Math.round(v * 255))); }

    private static PaletteFile gpl(String t) {
        String name = "";
        List<String> l = new ArrayList<>();
        for (String line : t.split("\n")) {
            line = line.trim();
            if (line.startsWith("Name:")) { name = line.substring(5).trim(); continue; }
            String[] a = line.split("\\s+");
            if (a.length < 3 || !a[0].matches("\\d+") || !a[1].matches("\\d+") || !a[2].matches("\\d+")) continue;
            l.add(hex(Integer.parseInt(a[0]) / 255.0, Integer.parseInt(a[1]) / 255.0, Integer.parseInt(a[2]) / 255.0));
        }
        return new PaletteFile(name, l);
    }
    private static String utf16(ByteBuffer b) {
        int n = b.getShort() & 0xffff;
        byte[] s = new byte[n * 2];
        b.get(s);
        return new String(s, StandardCharsets.UTF_16BE).replace("\u0000", "");
    }
    private static PaletteFile ase(byte[] d) {
        ByteBuffer b = ByteBuffer.wrap(d);
        b.position(8);
        int blocks = b.getInt();
        String name = "";
        List<String> l = new ArrayList<>();
        for (int i = 0; i < blocks && b.remaining() >= 6; i++) {
            int type = b.getShort() & 0xffff, len = b.getInt(), next = b.position() + len;
            if (type == 0xc001) name = utf16(b);
            if (type == 1) {
                utf16(b);
                byte[] m = new byte[4];
                b.get(m);
                String model = new String(m, StandardCharsets.US_ASCII);
                if (model.equals("RGB ")) l.add(hex(b.getFloat(), b.getFloat(), b.getFloat()));
                else if (model.equals("Gray")) { float g = b.getFloat(); l.add(hex(g, g, g)); }
                else if (model.equals("CMYK")) { float c = b.getFloat(), mm = b.getFloat(), y = b.getFloat(), k = b.getFloat(); l.add(hex((1 - c) * (1 - k), (1 - mm) * (1 - k), (1 - y) * (1 - k))); }
                else if (model.equals("LAB ")) { float ll = b.getFloat() * 100, a = b.getFloat(), bb = b.getFloat(); l.add(lab(ll, a, bb)); }
            }
            b.position(Math.min(next, d.length));
        }
        return new PaletteFile(name, l);
    }
    private static String lab(double l, double a, double b) {
        double y = (l + 16) / 116, x = a / 500 + y, z = y - b / 200;
        x = 0.95047 * cube(x); y = cube(y); z = 1.08883 * cube(z);
        return hex(gamma(3.2406 * x - 1.5372 * y - 0.4986 * z), gamma(-0.9689 * x + 1.8758 * y + 0.0415 * z), gamma(0.0557 * x - 0.204 * y + 1.057 * z));
    }
    private static double cube(double v) { return v * v * v > 0.008856 ? v * v * v : (v - 16.0 / 116) / 7.787; }
    private static double gamma(double v) { return v > 0.0031308 ? 1.055 * Math.pow(v, 1 / 2.4) - 0.055 : 12.92 * v; }

    private static PaletteFile swatches(byte[] d) throws Exception {
        try (ZipInputStream z = new ZipInputStream(new ByteArrayInputStream(d))) {
            ZipEntry e;
            while ((e = z.getNextEntry()) != null) {
                if (!e.getName().endsWith("Swatches.json")) continue;
                ByteArrayOutputStream o = new ByteArrayOutputStream();
                byte[] buf = new byte[8192];
                int n;
                while ((n = z.read(buf)) > 0 && o.size() < 2_000_000) o.write(buf, 0, n);
                String t = new String(o.toByteArray(), StandardCharsets.UTF_8).trim();
                JSONObject p = t.startsWith("[") ? new JSONArray(t).getJSONObject(0) : new JSONObject(t);
                List<String> l = new ArrayList<>();
                JSONArray a = p.optJSONArray("swatches");
                for (int i = 0; a != null && i < a.length(); i++) {
                    JSONObject c = a.optJSONObject(i);
                    if (c != null) l.add(ColorPanel.hex(Color.HSVToColor(new float[] {(float) (c.optDouble("hue") * 360 % 360), (float) c.optDouble("saturation"), (float) c.optDouble("brightness")})));
                }
                return new PaletteFile(p.optString("name"), l);
            }
        }
        return null;
    }
}
