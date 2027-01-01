package com.ponpaul.orbit.nativeplugin.editor;

import static org.junit.Assert.*;

import org.json.JSONObject;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;
import org.robolectric.annotation.GraphicsMode;

/** the tool bar's tools, as the iPad and iPhone have them */
@RunWith(RobolectricTestRunner.class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = 34, qualifiers = "w412dp-h915dp-port-xhdpi")
public class EditorToolsTest {
    /** the Paper theme's bars, as the web app hands them over */
    static JSONObject paper() throws Exception {
        JSONObject c = Rig.config(false);
        c.getJSONObject("theme").put("accent", "#b5714a").put("palette", new JSONObject("{pDark:'#4a3b30',pMid:'#bac7cc',pLight:'#e8c9cc',pSand:'#c9b08a',accent:'#b5714a'}"));
        c.getJSONObject("tools").put("options", new JSONObject("{toolbarColor:'theme',toolbarInk:'',headerColor:'theme:pDark',headerInk:'',tabMode:'paper',barItems:{},barStyle:'paper'}"));
        return c;
    }

    @Test public void pens() throws Exception {
        Rig r = new Rig("pens", false, paper());
        r.tap("Pen"); r.tap("Pen"); r.shot("panel");
        r.tap("Save this pen as a favourite"); r.shot("saved");
        assertEquals(1, new ToolPanels(r.s).favs().length());
        r.s.ui.closeAll(); r.settle();
        r.tap("Pen"); r.tap("Ballpoint pen");
        assertEquals("ballpoint", r.s.cfg.penType);
        r.tap("Pen"); r.tap("Pen"); r.tap("Favourite pen 1");
        assertEquals("fountain", r.s.cfg.penType);
    }

    @Test public void colours() throws Exception {
        Rig r = new Rig("colours", false, paper());
        r.tap("Add colour"); r.shot("colours");
        r.tap("Colour #7a5230"); r.shot("added");
        assertEquals("#7a5230", r.s.cfg.ink.get("fountain").color);
        assertTrue(new ColorPanel(r.s, "ink").palette().contains("#7a5230"));
        r.tap("Custom"); r.shot("custom");
        r.tap("In presets"); r.shot("preset");
        // mix one by its code, and keep it as a preset
        ((android.widget.EditText) byLabel(r.s, "Colour code")).setText("#123456"); r.settle();
        r.tap("Add to presets");
        assertTrue(new ColorPanel(r.s, "ink").presets().contains("#123456"));
        assertTrue(new ColorPanel(r.s, "ink").palette().contains("#123456"));
        r.tap("Palettes"); r.shot("palettes");
        r.tap("More for Pastel"); r.shot("example-menu");
        r.tap("Add to my palettes"); r.shot("added-pastel");
        r.tap("More for Pastel"); r.shot("card-menu");
        r.tap("Duplicate");
        assertEquals(3, r.s.cfg.options.getJSONObject("paletteSets").getJSONArray("ink").length());
        // hold a colour of a palette: move it to another, then delete one
        int mine = new ColorPanel(r.s, "ink").palette().size();
        r.find(r.s, "Colour #ffadad").performLongClick(); r.settle(); r.shot("colour-menu");
        r.tap("Delete");
        assertEquals(mine - 1, new ColorPanel(r.s, "ink").palette().size());
        r.tap("New palette"); r.shot("new-menu");
        r.tap("From this page");
        assertEquals(4, r.s.cfg.options.getJSONObject("paletteSets").getJSONArray("ink").length());
        r.s.ui.closeAll(); r.settle();
        // palette files
        PaletteFile f = PaletteFile.of(ColorPanel.gpl("Mine", java.util.Arrays.asList("#ff0000", "#0a84ff")).getBytes("UTF-8"));
        assertEquals("Mine", f.name);
        assertEquals("[#ff0000, #0a84ff]", f.colours.toString());
        assertNull(PaletteFile.of(new byte[] {1, 2, 3}));
        android.graphics.Bitmap b = android.graphics.Bitmap.createBitmap(200, 100, android.graphics.Bitmap.Config.ARGB_8888);
        new android.graphics.Canvas(b).drawColor(0xff336699);
        new PaletteMaker(r.s, new ColorPanel(r.s, "ink"), b).open(); r.settle(); r.shot("maker");
        r.tap("Save");
        assertEquals(5, r.s.cfg.options.getJSONObject("paletteSets").getJSONArray("ink").length());
    }

    @Test public void selectionAndStickers() throws Exception {
        Rig r = new Rig("sel", false, paper());
        r.draw(true, 90, 620, 300, 640);
        EdObj ink = r.last("stroke");
        r.s.setTool("lasso");
        r.s.pages.select(r.s.page(), new java.util.ArrayList<>(java.util.Arrays.asList(ink.id))); r.settle();
        r.shot("ink-bar");
        r.tap("More for the selection"); r.shot("more"); r.tap("Save as sticker"); r.shot("sticker-menu");
        android.graphics.Bitmap plain = Stickers.picture(r.s, r.s.pages.selected(), false), edged = Stickers.picture(r.s, r.s.pages.selected(), true);
        double a = covered(plain), b = covered(edged);
        assertTrue(a + " " + b, a > 0.01 && a < 0.7 && b > a);
        assertEquals(0, plain.getPixel(0, 0) >>> 24);
        r.s.ui.closeAll(); r.settle();
        r.tap("Done");
        assertTrue(r.s.pages.sel.isEmpty());
        // a loop round nothing: the area itself
        r.s.selection.area(r.s.page(), new android.graphics.RectF(20, 20, 200, 120)); r.settle();
        r.shot("area");
        r.tap("Close");
        // a shape's bar
        r.s.setTool("shape");
        r.draw(true, 90, 620, 300, 720);
        EdObj sh = r.last("shape");
        r.s.setTool("lasso");
        r.s.pages.select(r.s.page(), new java.util.ArrayList<>(java.util.Arrays.asList(sh.id))); r.settle();
        r.shot("shape-bar");
        r.tap("Dashed line");
        assertTrue(r.s.model.objs.get(sh.id).data().getBoolean("dash"));
        r.tap("Opacity"); r.tap("50%");
        assertEquals(0.5, r.s.model.objs.get(sh.id).data().getDouble("opacity"), 0.01);
    }
    static double covered(android.graphics.Bitmap b) {
        int n = 0, all = 0;
        for (int y = 0; y < b.getHeight(); y += 4) for (int x = 0; x < b.getWidth(); x += 4) { all++; if ((b.getPixel(x, y) >>> 24) > 40) n++; }
        return (double) n / all;
    }

    @Test public void keysPenButtonAndSwipe() throws Exception {
        Rig r = new Rig("keys", false, paper());
        key(r, android.view.KeyEvent.KEYCODE_N, 0); assertEquals("ballpoint", r.s.pages.tool);
        key(r, android.view.KeyEvent.KEYCODE_I, 0); assertEquals("highlighter", r.s.pages.tool);
        key(r, android.view.KeyEvent.KEYCODE_H, 0); assertEquals("hand", r.s.pages.tool);
        key(r, android.view.KeyEvent.KEYCODE_P, 0); assertEquals("fountain", r.s.pages.tool);
        r.draw(true, 90, 620, 300, 640);
        r.draw(true, 90, 660, 300, 680);
        java.util.List<String> ids = new java.util.ArrayList<>();
        for (EdObj o : r.s.model.objs.values()) if (o.isStroke() && o.y > 100) ids.add(o.id);
        r.s.setTool("lasso"); r.s.pages.select(r.s.page(), ids); r.settle();
        EdObj first = r.s.model.objs.get(ids.get(0));
        double x = first.x, y = first.y;
        key(r, android.view.KeyEvent.KEYCODE_DPAD_RIGHT, android.view.KeyEvent.META_SHIFT_ON);
        key(r, android.view.KeyEvent.KEYCODE_DPAD_UP, 0);
        assertEquals(x + 10, r.s.model.objs.get(ids.get(0)).x, 0.01);
        assertEquals(y - 1, r.s.model.objs.get(ids.get(0)).y, 0.01);
        key(r, android.view.KeyEvent.KEYCODE_G, android.view.KeyEvent.META_CTRL_ON);
        assertFalse(r.s.model.objs.get(ids.get(0)).group().isEmpty());
        key(r, android.view.KeyEvent.KEYCODE_G, android.view.KeyEvent.META_CTRL_ON | android.view.KeyEvent.META_SHIFT_ON);
        assertTrue(r.s.model.objs.get(ids.get(0)).group().isEmpty());
        // the S Pen's button: once to the eraser and back, twice for the picker
        r.s.setTool("fountain");
        click(r); Thread.sleep(400); r.settle(); assertEquals("eraser", r.s.pages.tool);
        click(r); Thread.sleep(400); r.settle(); assertEquals("fountain", r.s.pages.tool);
        click(r); click(r); r.settle(); r.shot("picker");
        r.tap("Highlighter"); assertEquals("highlighter", r.s.pages.tool);
        // a finger in from the left edge
        r.draw(false, 4, 400, 300, 410);
        r.shot("pages");
        assertNotNull(r.s.pagesPanel);
        r.s.pagesPanel.close(); r.settle();
        // pressure, and the setting
        r.tap("Toolbar settings"); r.shot("settings");
        r.tap("Soft");
        assertEquals(1.4f, r.s.pages.pressureGain, 0.01f);
    }
    private static void key(Rig r, int code, int meta) {
        long t = android.os.SystemClock.uptimeMillis();
        r.s.dispatchKeyEvent(new android.view.KeyEvent(t, t, android.view.KeyEvent.ACTION_DOWN, code, 0, meta));
        r.settle();
    }
    private static void click(Rig r) { r.s.pages.penButton(true, 300, 500); r.s.pages.penButton(false, 300, 500); }

    @Test public void barSizeColoursAndHeld() throws Exception {
        Rig r = new Rig("bar", false, paper());
        r.tap("Toolbar settings");
        r.tap("Fewer tools at once"); r.shot("fewer");
        assertTrue(r.s.cfg.options.getInt("toolbarVisibleTools") >= 3);
        r.tap("Left"); r.s.ui.closeAll(); r.settle(); r.shot("left");
        assertEquals("left", r.s.cfg.toolbarSide);
        r.tap("Toolbar settings"); r.tap("Top"); r.tap("Minimise toolbar"); r.s.ui.closeAll(); r.settle(); r.shot("mini");
        r.tap("Show the toolbar");
        // hold a colour and drag it two along
        java.util.List<String> before = new ColorPanel(r.s, "ink").palette();
        android.view.View dot = r.find(r.s, "Colour " + before.get(0));
        long t = android.os.SystemClock.uptimeMillis();
        send(dot, t, android.view.MotionEvent.ACTION_DOWN, 10);
        r.settle(); Thread.sleep(350); r.settle();
        send(dot, t, android.view.MotionEvent.ACTION_MOVE, 10 + dot.getWidth() * 2);
        send(dot, t, android.view.MotionEvent.ACTION_UP, 10 + dot.getWidth() * 2);
        r.settle();
        assertEquals(before.get(0), new ColorPanel(r.s, "ink").palette().get(2));
        // the chosen colour tapped again is edited, and follows at once
        r.tap("Colour " + before.get(1));
        r.tap("Colour " + before.get(1));
        r.tap("Colours"); r.tap("Colour #7a5230");
        assertTrue(new ColorPanel(r.s, "ink").palette().contains("#7a5230"));
        assertFalse(new ColorPanel(r.s, "ink").palette().contains(before.get(1)));
        r.s.ui.closeAll(); r.settle();
        // a held item offers a comment
        float[] q = r.s.pages.toScreen(r.s.page(), 100, 330);
        r.s.selection.heldAt(r.s.page(), 100, 330, r.s.model.objs.get("s1"), q[0], q[1]); r.settle(); r.shot("held");
        r.tap("Comment"); r.shot("comment");
    }
    private static android.view.View byLabel(android.view.View v, String label) {
        if (label.contentEquals(v.getContentDescription() == null ? "" : v.getContentDescription())) return v;
        if (v instanceof android.view.ViewGroup) for (int i = 0; i < ((android.view.ViewGroup) v).getChildCount(); i++) { android.view.View f = byLabel(((android.view.ViewGroup) v).getChildAt(i), label); if (f != null) return f; }
        return null;
    }
    private static void send(android.view.View v, long down, int action, float x) {
        android.view.MotionEvent e = android.view.MotionEvent.obtain(down, android.os.SystemClock.uptimeMillis(), action, x, 10, 0);
        e.offsetLocation(0, 0);
        v.dispatchTouchEvent(e);
        e.recycle();
    }

    @Test public void underlines() throws Exception {
        Rig r = new Rig("under", false, paper());
        r.shot("bars");
        r.tap("Underline");
        r.shot("underline-bar");
        r.tap("Underline style"); r.shot("underline-panel");
        r.tap("Wavy"); r.shot("underline-wavy");
        r.s.ui.closeAll(); r.settle();
        r.draw(true, 80, 560, 400, 560);
        EdObj o = r.last("shape");
        JSONObject ul = o.data().getJSONObject("ul");
        assertEquals("wavy", ul.getString("style"));
        assertEquals(1, ul.getInt("n"));
        assertTrue(o.data().getBoolean("curve"));
        // every style, and back again from its own note
        for (String[] a : Shapes.UNDERLINES) {
            for (EdObj made : Underline.make(r.s.cfg, "d1:p1", 50, 80, 400, 600)) assertNotNull(made.data().optJSONObject("ul"));
            r.s.cfg.shape.put("underline", a[0]);
        }
        // select it and turn it into a ring: the same line, more parts
        java.util.List<String> ids = new java.util.ArrayList<>(); ids.add(o.id);
        r.s.setTool("lasso"); r.s.pages.select(r.s.page(), ids); r.settle();
        r.s.selection.underline(l -> l.style = "ring"); r.settle();
        assertEquals(4, r.s.pages.sel.size());
        r.shot("underline-ring");
        java.util.List<Underline.Look> looks = Underline.looks(r.s.pages.selected(), r.s.pages.selectionPageItems());
        assertEquals(1, looks.size());
        assertEquals(80, looks.get(0).ax, 0.6);
        assertEquals(400, looks.get(0).bx, 0.6);
        assertEquals(560, looks.get(0).ay, 0.6);
    }

    @Test public void tape() throws Exception {
        Rig r = new Rig("tape", false, paper());
        r.tap("Washi tape"); r.shot("bar");
        r.draw(true, 80, 560, 400, 560);
        EdObj o = r.last("shape");
        assertEquals("washi", o.data().getString("kind"));
        assertTrue(o.data().getString("preview").length() > 100);
        r.tap("Customise washi"); r.shot("panel");
        r.tap("Two parts"); r.shot("two");
        assertEquals("#cfe8ff", r.s.pages.washiStyle().bottom.base);
        r.tap("Save to My tapes");
        r.tap("Wide"); r.shot("saved");
        r.s.ui.closeAll(); r.settle();
        assertEquals(1, new Tape(r.s).mine().size());
        r.tap("My tapes"); r.shot("mine"); r.tap("My tape 1");
        assertEquals(22, r.s.pages.washiStyle().width, 0.1);
        r.tap("Reveal all"); r.tap("Every page");
        assertTrue(r.last("shape").data().getBoolean("revealed"));
        // a photo as the pattern: a small strip, drawn along the tape
        android.graphics.Bitmap b = android.graphics.Bitmap.createBitmap(900, 600, android.graphics.Bitmap.Config.ARGB_8888);
        android.graphics.Canvas c = new android.graphics.Canvas(b); c.drawColor(0xff7bbf6a);
        android.graphics.Paint p = new android.graphics.Paint(); p.setColor(0xffe04557); c.drawCircle(450, 300, 200, p); b.setHasAlpha(false);
        String t = Tape.tileOf(b);
        assertTrue(t.length() > 100 && t.length() <= Tape.TILE_LIMIT);
        assertEquals(320, Washi.tileBitmap(t).getHeight());
        Washi w = r.s.pages.washiStyle(); w.bottom = null; w.width = 34; w.top.pattern = "photo"; w.top.tile = t; r.s.pages.setWashiStyle(w);
        r.draw(true, 80, 620, 400, 640); r.s.rebuild(); r.shot("photo");
        r.tap("Customise washi"); r.shot("photo-panel");
    }

    @Test public void eraserLaserShapes() throws Exception {
        Rig r = new Rig("els", false, paper());
        r.tap("Eraser"); r.shot("eraser-bar");
        r.tap("More for this tool"); r.shot("eraser-panel"); r.s.ui.closeAll(); r.settle();
        r.s.cfg.eraserOnly = "text"; r.s.rebuild();
        int texts = r.count("text"), shapes = r.count("shape");
        r.draw(true, 80, 70, 120, 90);
        assertTrue("the eraser set to Text takes a text box", r.count("text") < texts);
        assertEquals(shapes, r.count("shape"));
        // "Back to pen" after erasing
        r.tap("More for this tool"); r.shot("back-to-pen"); r.tap("Back to pen"); r.s.ui.closeAll(); r.settle();
        assertTrue("the choice is kept: " + r.labels(), r.s.pages.pref("eraser-back", false));
        r.s.cfg.eraserOnly = "all";
        r.draw(true, 60, 380, 400, 420);
        assertEquals("fountain", r.s.pages.tool);
        r.tap("Eraser");
        r.tap("More for this tool"); r.tap("Clear this page…"); r.shot("clear");
        r.tap("Clear everything (" + r.s.model.on("d1:p1").size() + ")");
        assertEquals(0, r.s.model.on("d1:p1").size());
        r.tap("Laser pointer"); r.shot("laser-bar");
        r.tap("More for this tool"); r.shot("laser-panel");
        r.tap("Pointer"); r.shot("pointer-panel"); r.tap("Spotlight"); r.shot("spot-panel"); r.tap("Dot"); r.s.ui.closeAll(); r.settle();
        assertEquals("dot", r.s.pages.laserLook());
        r.draw(true, 100, 200, 300, 300);
        assertEquals(0, r.count("stroke"));
        r.tap("Shapes"); r.shot("shape-bar");
        r.tap("More for this tool"); r.shot("shape-panel");
        r.tap("Arrow"); r.tap("Both"); r.s.ui.closeAll(); r.settle();
        r.draw(true, 80, 300, 300, 300);
        assertEquals("both", r.last("shape").data().getString("heads"));
        for (String[] k : Shapes.KINDS) { r.s.cfg.shape.put("kind", k[0]); int n = r.count("shape"); r.draw(true, 330, 430, 440, 520); assertEquals(k[0], n + 1, r.count("shape")); }
        r.s.cfg.shape.put("kind", "bubble"); r.s.cfg.shape.put("after", "pen");
        r.draw(true, 80, 560, 240, 660);
        assertEquals("polygon", r.last("shape").data().getString("kind"));
        assertEquals("fountain", r.s.pages.tool);
        r.shot("shapes-drawn");
        // hold still: a circle-ish loop becomes an oval; a box held and turned keeps its turn
        float[] c = r.s.pages.toScreen(r.s.page(), 300, 640);
        float[] xy = new float[2 * 41];
        for (int i = 0; i <= 40; i++) { double a = i * Math.PI / 20; xy[i * 2] = c[0] + (float) (70 * Math.cos(a)); xy[i * 2 + 1] = c[1] + (float) (45 * Math.sin(a)); }
        int n = r.count("shape");
        r.touch(true, 700, xy);
        assertEquals(n + 1, r.count("shape"));
    }
}
