package com.ponpaul.orbit.nativeplugin.editor;

import android.annotation.SuppressLint;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.ContentResolver;
import android.content.Context;
import android.content.Intent;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Matrix;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.RectF;
import android.net.Uri;
import android.util.Base64;
import android.view.MotionEvent;
import android.view.View;
import android.widget.LinearLayout;
import androidx.activity.ComponentActivity;
import androidx.activity.result.ActivityResultLauncher;
import androidx.activity.result.contract.ActivityResultContract;
import androidx.activity.result.contract.ActivityResultContracts;
import androidx.core.content.FileProvider;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.function.Consumer;
import org.json.JSONArray;
import org.json.JSONObject;

/** pictures: from Photos or Files, the camera, scans, other apps; crop (box, shape, freehand), replace, share */
final class Pictures {
    private final EditorScreen s;
    private final Ui ui;
    Pictures(EditorScreen s) { this.s = s; ui = s.ui; }

    // MARK: getting them

    @SuppressWarnings("unchecked")
    <I, O> void launch(ActivityResultContract<I, O> c, I in, Consumer<O> then) {
        if (!(s.getContext() instanceof ComponentActivity)) return;
        ActivityResultLauncher<I>[] l = new ActivityResultLauncher[1];
        l[0] = ((ComponentActivity) s.getContext()).getActivityResultRegistry().register("orbit-" + System.nanoTime(), c, o -> { l[0].unregister(); then.accept(o); });
        try { l[0].launch(in); } catch (Exception e) { l[0].unregister(); ui.toast("Nothing on this device can do that"); }
    }

    void menu(View at) {
        List<Ui.Item> l = new ArrayList<>();
        l.add(new Ui.Item("camera", "Camera", this::camera));
        l.add(new Ui.Item("image", "Photos", this::photos).sub("Your recent photos are first"));
        l.add(new Ui.Item("folder", "Files", this::files));
        boolean bare = s.prefs.getBoolean("remove-background", false);
        l.add(new Ui.Item("wand-2", "Remove background before adding", () -> { s.prefs.edit().putBoolean("remove-background", !bare).apply(); menu(at); }).on(bare));
        if (!s.cfg.board) l.add(new Ui.Item("file-scan", "Scan pages", this::scan));
        l.add(new Ui.Item("sticker", "Stickers & GIFs", s::openStickers));
        l.add(new Ui.Item("clipboard-paste", "Paste", () -> s.clip.paste(null, 0, 0)).off(!s.clip.has()));
        ui.menu(at, null, l, 250);
    }
    /** self-test: what the next pick answers, without the system picker */
    static Uri proofPick;
    void pick(Consumer<Uri> then) { if (proofPick != null) { Uri u = proofPick; proofPick = null; then.accept(u); return; } launch(new ActivityResultContracts.GetContent(), "image/*", u -> { if (u != null) then.accept(u); }); }
    /** the phone's own photo picker (recent photos first), and any file */
    void photos() {
        launch(new ActivityResultContracts.PickVisualMedia(), new androidx.activity.result.PickVisualMediaRequest.Builder().setMediaType(ActivityResultContracts.PickVisualMedia.ImageOnly.INSTANCE).build(), u -> { if (u != null) add(u); });
    }
    void files() { launch(new ActivityResultContracts.OpenDocument(), new String[] {"image/*"}, u -> { if (u != null) add(u); }); }
    void camera() {
        File f = new File(s.getContext().getCacheDir(), "camera-" + System.currentTimeMillis() + ".jpg");
        Uri u = FileProvider.getUriForFile(s.getContext(), s.getContext().getPackageName() + ".fileprovider", f);
        launch(new ActivityResultContracts.TakePicture(), u, ok -> { if (Boolean.TRUE.equals(ok)) add(u); });
    }

    void add(Uri u) { double[] at = new double[2]; EdConfig.Page p = s.pages.centrePage(at); if (p != null) addAt(u, p, at[0], at[1]); }
    void addAt(Uri u, EdConfig.Page p, double x, double y) {
        ui.toast("Adding picture…");
        read(u, (d, type) -> {
            if (!s.prefs.getBoolean("remove-background", false) || "image/gif".equals(type)) { store(d, type, p, x, y, 0); return; }
            ui.toast("Finding the subject…");
            Bitmap b = BitmapFactory.decodeByteArray(d, 0, d.length);
            try {
                CutOut.of(b, cut -> {
                    if (cut == null) { ui.toast("No clear subject · added as it is"); store(d, type, p, x, y, 0); }
                    else store(cut, p, x, y, 0);
                }, e -> { ui.toast("Couldn't remove the background · added as it is"); store(d, type, p, x, y, 0); });
            } catch (Throwable e) { store(d, type, p, x, y, 0); }
        });
    }
    void sticker(Uri u) { read(u, (d, type) -> s.cmd("store-file", "reqId", "", "data", b64(d), "name", "Sticker", "type", type, "sticker", true)); }
    private void store(byte[] d, String type, EdConfig.Page p, double x, double y, double width) {
        boolean png = "image/png".equals(type), gif = "image/gif".equals(type);
        try {
            JSONObject o = new JSONObject().put("cmd", "store-image").put("pageId", p.id).put("data", b64(d)).put("name", gif ? "Picture.gif" : png ? "Picture.png" : "Photo.jpg").put("type", type).put("ownerId", p.owner).put("x", x).put("y", y).put("pageWidth", p.w);
            if (width > 0) o.put("width", width);
            s.send(o);
            if (s.test != null) s.test.pictureSent();
        } catch (Exception ignored) {}
    }
    void store(Bitmap b, EdConfig.Page p, double x, double y, double width) { store(png(b), "image/png", p, x, y, width); }
    interface Got { void on(byte[] d, String type); }
    void read(Uri u, Got then) {
        ContentResolver cr = s.getContext().getContentResolver();
        new Thread(() -> {
            byte[] d = null;
            String type = cr.getType(u);
            if (type == null) type = "image/jpeg";
            try {
                if (type.equals("image/gif")) try (InputStream in = cr.openInputStream(u)) { ByteArrayOutputStream o = new ByteArrayOutputStream(); byte[] b = new byte[65536]; int n; while ((n = in.read(b)) > 0) o.write(b, 0, n); d = o.toByteArray(); }
                else { d = bytes(cr, u, type, 2400); if (!type.equals("image/png")) type = "image/jpeg"; }
            } catch (Exception ignored) {}
            final byte[] r = d;
            final String t = type;
            s.post(() -> { if (r == null) ui.toast("That picture can't be read"); else then.on(r, t); });
        }, "orbit-picture").start();
    }
    static String b64(byte[] d) { return Base64.encodeToString(d, Base64.NO_WRAP); }
    static byte[] png(Bitmap b) { ByteArrayOutputStream o = new ByteArrayOutputStream(); b.compress(Bitmap.CompressFormat.PNG, 100, o); return o.toByteArray(); }

    /** the picture's bytes, at most `most` px on its long side, upright (camera photos carry their turn in EXIF) */
    static byte[] bytes(ContentResolver cr, Uri uri, String type, int most) throws Exception {
        BitmapFactory.Options b = new BitmapFactory.Options();
        b.inJustDecodeBounds = true;
        try (InputStream in = cr.openInputStream(uri)) { BitmapFactory.decodeStream(in, null, b); }
        if (b.outWidth <= 0 || b.outHeight <= 0) return null;
        int sample = 1;
        while (Math.max(b.outWidth, b.outHeight) / (sample * 2) >= most) sample *= 2;
        BitmapFactory.Options o = new BitmapFactory.Options();
        o.inSampleSize = sample;
        Bitmap bm;
        try (InputStream in = cr.openInputStream(uri)) { bm = BitmapFactory.decodeStream(in, null, o); }
        if (bm == null) return null;
        int turn = 0;
        try (InputStream in = cr.openInputStream(uri)) {
            int or = new android.media.ExifInterface(in).getAttributeInt(android.media.ExifInterface.TAG_ORIENTATION, 1);
            turn = or == 6 ? 90 : or == 3 ? 180 : or == 8 ? 270 : 0;
        } catch (Exception ignored) {}
        double k = Math.min(1, (double) most / Math.max(bm.getWidth(), bm.getHeight()));
        if (turn != 0 || k < 1) {
            Matrix m = new Matrix();
            m.postScale((float) k, (float) k);
            m.postRotate(turn);
            bm = Bitmap.createBitmap(bm, 0, 0, bm.getWidth(), bm.getHeight(), m, true);
        }
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        boolean png = "image/png".equals(type);
        bm.compress(png ? Bitmap.CompressFormat.PNG : Bitmap.CompressFormat.JPEG, png ? 100 : 88, out);
        return out.toByteArray();
    }

    // MARK: replace

    private final Map<String, Consumer<JSONObject>> waiting = new HashMap<>();
    void stored(JSONObject o) { Consumer<JSONObject> c = waiting.remove(o.optString("reqId")); if (c != null) c.accept(o); }
    void replace(EdObj o) {
        pick(u -> read(u, (d, type) -> {
            String id = EdObj.newId();
            waiting.put(id, r -> {
                EdObj now = s.model.objs.get(o.id);
                if (now == null) return;
                double nw = r.optDouble("width", 1), nh = r.optDouble("height", 1);
                EdObj n = now.with(x -> { x.put("fileId", r.optString("fileId")); x.put("naturalWidth", nw); x.put("naturalHeight", nh); for (String k : new String[] {"crop", "clip", "clipShape", "clipRound", "originalFileId"}) x.remove(k); });
                n.h = n.w * nh / nw;
                s.pages.snaps.remove(n.id);
                s.pages.one(n);
                s.pages.refreshSelection();
            });
            s.cmd("store-file", "reqId", id, "data", b64(d), "name", "Picture", "type", type);
        }));
    }

    // MARK: out of Orbit

    private Uri file(Bitmap b, String name) throws Exception {
        File dir = new File(s.getContext().getCacheDir(), "exports");
        dir.mkdirs();
        File f = new File(dir, name.replaceAll("[\\\\/:*?\"<>|]", "-"));
        try (FileOutputStream o = new FileOutputStream(f)) { o.write(png(b)); }
        return FileProvider.getUriForFile(s.getContext(), s.getContext().getPackageName() + ".fileprovider", f);
    }
    void share(Bitmap b, String name) {
        try {
            Uri u = file(b, name);
            Intent i = new Intent(Intent.ACTION_SEND).setType("image/png").putExtra(Intent.EXTRA_STREAM, u).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
            i.setClipData(ClipData.newRawUri(name, u));
            s.getContext().startActivity(Intent.createChooser(i, name));
        } catch (Exception e) { ui.toast("Couldn't share the picture"); }
    }
    void copy(Bitmap b) {
        try { ((ClipboardManager) s.getContext().getSystemService(Context.CLIPBOARD_SERVICE)).setPrimaryClip(ClipData.newUri(s.getContext().getContentResolver(), "Samut picture", file(b, "Samut screenshot.png"))); ui.toast("Copied as a picture"); } catch (Exception e) { ui.toast("Couldn't copy it"); }
    }

    // MARK: scan (Google's document scanner: finds the page's edges, straightens it)

    void scan() {
        if (!(s.getContext() instanceof ComponentActivity)) return;
        String pid = s.pageId();
        try { Scan.start((ComponentActivity) s.getContext(), this, pdf -> { ui.toast("Adding the scanned pages…"); s.cmd("scan-pages", "pageId", pid, "data", b64(pdf), "count", 1); }, () -> { ui.toast("Scanning needs Google Play services. Take a photo instead"); camera(); }); }
        catch (Throwable e) { ui.toast("Take a photo of the page instead"); camera(); }
    }

    // MARK: crop

    private Consumer<Bitmap> wanting;
    private String wantId;
    void file(JSONObject o) {
        byte[] d = Base64.decode(o.optString("b64"), Base64.DEFAULT);
        if (wanting == null || !o.optString("fileId").equals(wantId)) { s.pages.gifs.file(o.optString("fileId"), d); return; }
        Bitmap b = BitmapFactory.decodeByteArray(d, 0, d.length);
        Consumer<Bitmap> w = wanting;
        wanting = null;
        if (b == null) ui.toast("This picture's file can't be read"); else w.accept(b);
    }
    /** the subject alone, its background gone; the whole picture is kept (Put the background back) */
    void cutOut(EdObj o) {
        ui.toast("Finding the subject…");
        String fid = o.data().optString("fileId"), whole = o.data().optString("originalFileId", fid);
        wantId = fid;
        wanting = b -> {
            try {
                CutOut.of(b.getConfig() == Bitmap.Config.ARGB_8888 ? b : b.copy(Bitmap.Config.ARGB_8888, false), cut -> {
                    if (cut == null) { ui.toast("No clear subject in this picture"); return; }
                    String id = EdObj.newId();
                    waiting.put(id, r -> swap(o.id, r.optString("fileId"), r.optDouble("width", 0), whole));
                    s.cmd("store-file", "reqId", id, "data", b64(png(cut)), "name", "Cut-out.png", "type", "image/png");
                }, e -> ui.toast("The cut-out is being fetched from Google Play services. Try again in a minute"));
            } catch (Throwable e) { ui.toast("Cutting out needs Google Play services"); }
        };
        s.cmd("image-file", "fileId", wantId, "raw", true);
    }
    void uncut(EdObj o) {
        String whole = o.data().optString("originalFileId");
        wantId = whole;
        wanting = b -> swap(o.id, whole, b.getWidth(), "");
        s.cmd("image-file", "fileId", whole, "raw", true);
    }
    /** another file for the same picture: its crop and outline stay where they are */
    private void swap(String id, String fid, double wide, String whole) {
        EdObj now = s.model.objs.get(id);
        if (now == null || fid.isEmpty()) return;
        double nw = now.data().optDouble("naturalWidth", wide), k = wide > 0 && nw > 0 ? wide / nw : 1;
        EdObj n = now.with(x -> {
            x.put("fileId", fid);
            if (whole.isEmpty()) x.remove("originalFileId"); else x.put("originalFileId", whole);
            if (Math.abs(k - 1) < 0.002) return;
            x.put("naturalWidth", wide); x.put("naturalHeight", x.optDouble("naturalHeight") * k);
            JSONObject c = x.optJSONObject("crop");
            if (c != null) { JSONObject q = new JSONObject(); for (String z : new String[] {"x", "y", "width", "height"}) q.put(z, c.optDouble(z) * k); x.put("crop", q); }
            JSONArray l = x.optJSONArray("clip");
            if (l != null) { JSONArray q = new JSONArray(); for (int i = 0; i < l.length(); i++) q.put(l.optDouble(i) * k); x.put("clip", q); }
        });
        s.pages.one(n);
        s.pages.refreshSelection();
    }
    /** Fix: the cut-out and the whole picture side by side under the brush */
    void fix(EdObj o) {
        String fid = o.data().optString("fileId"), whole = o.data().optString("originalFileId");
        wantId = fid;
        wanting = cut -> {
            wantId = whole;
            wanting = all -> FixCut.open(s, cut, all, fixed -> {
                String id = EdObj.newId();
                waiting.put(id, r -> swap(o.id, r.optString("fileId"), r.optDouble("width", 0), whole));
                s.cmd("store-file", "reqId", id, "data", b64(png(fixed)), "name", "Cut-out.png", "type", "image/png");
            });
            s.cmd("image-file", "fileId", whole, "raw", true);
        };
        s.cmd("image-file", "fileId", fid, "raw", true);
    }

    /** a picture's words for Search (empty when there are none or it can't be read) */
    void words(String fileId, Consumer<String> done) {
        boolean[] said = {false};
        Consumer<String> once = t -> { if (!said[0]) { said[0] = true; done.accept(t); } };
        wantId = fileId;
        wanting = b -> PictureText.read(b, lines -> {
            StringBuilder t = new StringBuilder();
            for (PictureText.Line l : lines) t.append(l.text).append('\n');
            once.accept(t.toString().trim());
        }, () -> once.accept(""));
        s.cmd("image-file", "fileId", fileId, "raw", true);
        // (a file that isn't on this device: on to the next)
        s.postDelayed(() -> once.accept(""), 8000);
    }

    /** Text: the words in the picture, to copy or to put on the page */
    void text(EdObj o) {
        wantId = o.data().optString("fileId");
        wanting = b -> {
            ui.toast("Reading the picture…");
            PictureText.read(b, lines -> {
                StringBuilder t = new StringBuilder();
                for (PictureText.Line l : lines) t.append(t.length() > 0 ? "\n" : "").append(l.text);
                if (t.length() == 0) { ui.toast("No words found (Thai isn't read on Android)"); return; }
                LinearLayout c = ui.col();
                c.setPadding(ui.px(20), 0, ui.px(20), ui.px(18));
                android.widget.TextView words = ui.text(t.toString(), 16, ui.ink);
                words.setTextIsSelectable(true);
                c.addView(ui.scroll(words), new LinearLayout.LayoutParams(-1, 0, 1));
                Ui.Pop[] pop = new Ui.Pop[1];
                LinearLayout r = ui.row();
                r.addView(ui.button("Copy", false, () -> { s.clip.text(t.toString()); pop[0].close(); }));
                r.addView(new View(s.getContext()), ui.grow(1));
                r.addView(ui.button("Put on the page", true, () -> { pop[0].close(); s.pages.clearSelection(); s.typing.insert(t.toString()); }));
                c.addView(r, ui.m(Ui.full(), 0, 12, 0, 0));
                pop[0] = ui.sheet("Text in picture", c, 520, 520);
            }, () -> ui.toast("The reader is being fetched from Google Play services. Try again in a minute"));
        };
        s.cmd("image-file", "fileId", wantId);
    }

    void crop(EdObj o) {
        wantId = o.data().optString("fileId");
        wanting = b -> new Crop(o, b);
        s.cmd("image-file", "fileId", wantId);
    }

    static final String[][] SHAPES = {{"", "Box"}, {"rounded", "Rounded"}, {"circle", "Circle"}, {"heart", "Heart"}, {"star", "Star"}, {"hexagon", "Hexagon"}, {"triangle", "Triangle"}, {"free", "Draw"}};
    /** a shape's outline in a 0…1 box (cropShapes.ts) */
    static double[] unit(String k, double round) {
        List<double[]> p = new ArrayList<>();
        switch (k) {
            case "circle": for (int i = 0; i < 90; i++) { double t = i / 90.0 * 2 * Math.PI; p.add(new double[] {Math.cos(t), Math.sin(t)}); } break;
            case "rounded": {
                double[][] c = {{1 - round, round, -Math.PI / 2}, {1 - round, 1 - round, 0}, {round, 1 - round, Math.PI / 2}, {round, round, Math.PI}};
                for (double[] q : c) for (int i = 0; i <= 12; i++) { double a = q[2] + i / 12.0 * Math.PI / 2; p.add(new double[] {q[0] + round * Math.cos(a), q[1] + round * Math.sin(a)}); }
                break;
            }
            case "heart": for (int i = 0; i < 120; i++) { double t = i / 120.0 * 2 * Math.PI; p.add(new double[] {16 * Math.pow(Math.sin(t), 3), -(13 * Math.cos(t) - 5 * Math.cos(2 * t) - 2 * Math.cos(3 * t) - Math.cos(4 * t))}); } break;
            case "star": for (int i = 0; i < 10; i++) { double a = -Math.PI / 2 + i * Math.PI / 5, r = i % 2 == 0 ? 1 : 0.45; p.add(new double[] {Math.cos(a) * r, Math.sin(a) * r}); } break;
            case "hexagon": for (int i = 0; i < 6; i++) { double a = i * Math.PI / 3; p.add(new double[] {Math.cos(a), Math.sin(a)}); } break;
            case "triangle": p.add(new double[] {0.5, 0}); p.add(new double[] {1, 1}); p.add(new double[] {0, 1}); break;
            default: return new double[] {0, 0, 1, 0, 1, 1, 0, 1};
        }
        double x0 = 1e9, y0 = 1e9, x1 = -1e9, y1 = -1e9;
        for (double[] q : p) { x0 = Math.min(x0, q[0]); x1 = Math.max(x1, q[0]); y0 = Math.min(y0, q[1]); y1 = Math.max(y1, q[1]); }
        double[] o = new double[p.size() * 2];
        for (int i = 0; i < p.size(); i++) { o[i * 2] = (p.get(i)[0] - x0) / (x1 - x0); o[i * 2 + 1] = (p.get(i)[1] - y0) / (y1 - y0); }
        return o;
    }

    @SuppressLint("ViewConstructor")
    final class Crop extends View {
        final EdObj o;
        final Bitmap b;
        /** the crop, 0…1 of the whole picture; a freehand loop likewise */
        final RectF r = new RectF(0, 0, 1, 1);
        String shape = "";
        double round = 0.16;
        final List<float[]> free = new ArrayList<>();
        private final RectF at = new RectF();
        private final Paint p = new Paint(Paint.ANTI_ALIAS_FLAG | Paint.FILTER_BITMAP_FLAG);
        private int handle = -1;
        private float lx, ly;

        Crop(EdObj o, Bitmap b) {
            super(s.getContext());
            this.o = o; this.b = b;
            JSONObject d = o.data(), c = d.optJSONObject("crop");
            double nw = d.optDouble("naturalWidth", b.getWidth()), nh = d.optDouble("naturalHeight", b.getHeight());
            if (c != null) r.set((float) (c.optDouble("x") / nw), (float) (c.optDouble("y") / nh), (float) ((c.optDouble("x") + c.optDouble("width")) / nw), (float) ((c.optDouble("y") + c.optDouble("height")) / nh));
            shape = d.optString("clipShape", "");
            round = d.optDouble("clipRound", 0.16);
            JSONArray q = d.optJSONArray("clip");
            if (q != null && shape.isEmpty()) { shape = "free"; for (int i = 0; i + 1 < q.length(); i += 2) free.add(new float[] {(float) (q.optDouble(i) / nw), (float) (q.optDouble(i + 1) / nh)}); }
            setContentDescription("Picture to crop");
            LinearLayout l = ui.col();
            l.setPadding(ui.px(16), 0, ui.px(16), ui.px(16));
            l.addView(this, new LinearLayout.LayoutParams(-1, 0, 1));
            Ui.Flow f = ui.flow(6);
            Runnable[] again = new Runnable[1];
            again[0] = () -> {
                f.removeAllViews();
                for (String[] k : SHAPES) f.put(ui.chip(k[1], k[0].equals(shape), () -> { shape = k[0]; free.clear(); if (shape.equals("free")) { r.set(0, 0, 1, 1); ui.toast("Draw round what you want to keep"); } invalidate(); again[0].run(); }), -2, ui.px(38));
            };
            again[0].run();
            l.addView(f, ui.m(Ui.full(), 0, 12, 0, 0));
            LinearLayout br = ui.row();
            Ui.Pop[] pop = new Ui.Pop[1];
            br.addView(ui.button("Whole picture", false, () -> { shape = ""; free.clear(); r.set(0, 0, 1, 1); invalidate(); again[0].run(); }));
            br.addView(new View(s.getContext()), ui.grow(1));
            br.addView(ui.button("Crop", true, () -> { done(); pop[0].close(); }));
            l.addView(br, ui.m(Ui.full(), 0, 12, 0, 0));
            pop[0] = ui.sheet("Crop", l, 640, 720);
        }

        @Override protected void onDraw(Canvas c) {
            float m = ui.px(16), k = Math.min((getWidth() - m * 2) / b.getWidth(), (getHeight() - m * 2) / b.getHeight()), w = b.getWidth() * k, h = b.getHeight() * k;
            at.set((getWidth() - w) / 2, (getHeight() - h) / 2, (getWidth() + w) / 2, (getHeight() + h) / 2);
            p.setAlpha(70);
            c.drawBitmap(b, null, at, p);
            p.setAlpha(255);
            Path q = path();
            c.save();
            c.clipPath(q);
            c.drawBitmap(b, null, at, p);
            c.restore();
            p.setStyle(Paint.Style.STROKE); p.setStrokeWidth(ui.px(2)); p.setColor(ui.accent);
            c.drawPath(q, p);
            if (!shape.equals("free")) {
                RectF x = box();
                p.setStrokeWidth(ui.px(1)); c.drawRect(x, p);
                p.setStyle(Paint.Style.FILL);
                for (float[] z : dots(x)) { p.setColor(Color.WHITE); c.drawCircle(z[0], z[1], ui.px(9), p); p.setColor(ui.accent); c.drawCircle(z[0], z[1], ui.px(6.5), p); }
            }
            p.setStyle(Paint.Style.FILL); p.setColor(Color.BLACK);
        }
        private RectF box() { return new RectF(at.left + r.left * at.width(), at.top + r.top * at.height(), at.left + r.right * at.width(), at.top + r.bottom * at.height()); }
        private float[][] dots(RectF x) { return new float[][] {{x.left, x.top}, {x.centerX(), x.top}, {x.right, x.top}, {x.right, x.centerY()}, {x.right, x.bottom}, {x.centerX(), x.bottom}, {x.left, x.bottom}, {x.left, x.centerY()}}; }
        private Path path() {
            Path q = new Path();
            if (shape.equals("free")) {
                if (free.size() < 3) { q.addRect(at, Path.Direction.CW); return q; }
                for (int i = 0; i < free.size(); i++) { float x = at.left + free.get(i)[0] * at.width(), y = at.top + free.get(i)[1] * at.height(); if (i == 0) q.moveTo(x, y); else q.lineTo(x, y); }
                q.close();
                return q;
            }
            RectF x = box();
            double[] u = unit(shape, round);
            for (int i = 0; i + 1 < u.length; i += 2) if (i == 0) q.moveTo((float) (x.left + u[0] * x.width()), (float) (x.top + u[1] * x.height())); else q.lineTo((float) (x.left + u[i] * x.width()), (float) (x.top + u[i + 1] * x.height()));
            q.close();
            return q;
        }
        @SuppressLint("ClickableViewAccessibility")
        @Override public boolean onTouchEvent(MotionEvent e) {
            float fx = Math.max(0, Math.min(1, (e.getX() - at.left) / at.width())), fy = Math.max(0, Math.min(1, (e.getY() - at.top) / at.height()));
            int a = e.getActionMasked();
            if (shape.equals("free")) { if (a == MotionEvent.ACTION_DOWN) free.clear(); if (a != MotionEvent.ACTION_CANCEL) free.add(new float[] {fx, fy}); invalidate(); return true; }
            if (a == MotionEvent.ACTION_DOWN) {
                handle = 8;
                float[][] z = dots(box());
                double best = ui.px(30);
                for (int i = 0; i < 8; i++) { double d = Math.hypot(z[i][0] - e.getX(), z[i][1] - e.getY()); if (d < best) { best = d; handle = i; } }
                lx = fx; ly = fy;
            } else if (a == MotionEvent.ACTION_MOVE) {
                float g = 0.04f;
                if (handle == 8) { float dx = Math.max(-r.left, Math.min(1 - r.right, fx - lx)), dy = Math.max(-r.top, Math.min(1 - r.bottom, fy - ly)); r.offset(dx, dy); lx = fx; ly = fy; }
                else {
                    if (handle == 0 || handle == 6 || handle == 7) r.left = Math.min(r.right - g, fx);
                    if (handle == 2 || handle == 3 || handle == 4) r.right = Math.max(r.left + g, fx);
                    if (handle <= 2) r.top = Math.min(r.bottom - g, fy);
                    if (handle >= 4 && handle <= 6) r.bottom = Math.max(r.top + g, fy);
                }
                invalidate();
            }
            return true;
        }

        void done() {
            EdObj now = s.model.objs.get(o.id);
            if (now == null) return;
            JSONObject d = now.data(), c0 = d.optJSONObject("crop");
            double nw = d.optDouble("naturalWidth", b.getWidth()), nh = d.optDouble("naturalHeight", b.getHeight());
            // how big one natural pixel is on the page now
            double k = now.w / (c0 != null ? c0.optDouble("width") : nw);
            boolean loop = shape.equals("free") && free.size() > 2;
            if (loop) { r.set(1, 1, 0, 0); for (float[] q : free) { r.left = Math.min(r.left, q[0]); r.right = Math.max(r.right, q[0]); r.top = Math.min(r.top, q[1]); r.bottom = Math.max(r.bottom, q[1]); } }
            double x = r.left * nw, y = r.top * nh, w = Math.max(1, r.width() * nw), h = Math.max(1, r.height() * nh);
            boolean whole = r.left <= 0.001 && r.top <= 0.001 && r.right >= 0.999 && r.bottom >= 0.999;
            EdObj n = now.with(q -> {
                for (String z : new String[] {"crop", "clip", "clipShape", "clipRound"}) q.remove(z);
                if (!whole) q.put("crop", new JSONObject().put("x", x).put("y", y).put("width", w).put("height", h));
                JSONArray cl = new JSONArray();
                if (loop) for (float[] z : free) { cl.put(z[0] * nw); cl.put(z[1] * nh); }
                else if (!shape.isEmpty() && !shape.equals("free")) { double[] u = unit(shape, round); for (int i = 0; i + 1 < u.length; i += 2) { cl.put(x + u[i] * w); cl.put(y + u[i + 1] * h); } q.put("clipShape", shape); if (shape.equals("rounded")) q.put("clipRound", round); }
                if (cl.length() > 0) q.put("clip", cl);
            });
            double ox = c0 != null ? c0.optDouble("x") : 0, oy = c0 != null ? c0.optDouble("y") : 0;
            double[] corner = now.toPage((x - ox) * k, (y - oy) * k);
            n.x = corner[0]; n.y = corner[1]; n.w = w * k; n.h = h * k;
            // its new look at once, before the web's own picture comes
            preview(n, x / nw, y / nh, w / nw, h / nh);
            s.pages.one(n);
            s.pages.refreshSelection();
        }
        private void preview(EdObj n, double x, double y, double w, double h) {
            try {
                int bw = (int) Math.max(1, w * b.getWidth()), bh = (int) Math.max(1, h * b.getHeight());
                Bitmap out = Bitmap.createBitmap(bw, bh, Bitmap.Config.ARGB_8888);
                Canvas c = new Canvas(out);
                JSONArray cl = n.data().optJSONArray("clip");
                if (cl != null) {
                    double nw = n.data().optDouble("naturalWidth", b.getWidth()), nh = n.data().optDouble("naturalHeight", b.getHeight());
                    Path q = new Path();
                    for (int i = 0; i + 1 < cl.length(); i += 2) { float px = (float) ((cl.optDouble(i) / nw - x) * b.getWidth()), py = (float) ((cl.optDouble(i + 1) / nh - y) * b.getHeight()); if (i == 0) q.moveTo(px, py); else q.lineTo(px, py); }
                    c.clipPath(q);
                }
                c.drawBitmap(b, (float) (-x * b.getWidth()), (float) (-y * b.getHeight()), null);
                NotebookView.Snap sn = new NotebookView.Snap();
                sn.bmp = out;
                sn.at = "";
                sn.x = n.x; sn.y = n.y; sn.w = n.w; sn.h = n.h; sn.rot = n.rot; sn.placed = true;
                sn.r = new RectF((float) n.x, (float) n.y, (float) (n.x + n.w), (float) (n.y + n.h));
                if (n.rot == 0) s.pages.snaps.put(n.id, sn);
            } catch (OutOfMemoryError ignored) {}
        }
    }
}
