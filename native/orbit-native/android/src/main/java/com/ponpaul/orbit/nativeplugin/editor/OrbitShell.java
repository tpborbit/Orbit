package com.ponpaul.orbit.nativeplugin.editor;

import android.annotation.SuppressLint;
import android.app.Activity;
import android.app.AlertDialog;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.text.InputType;
import android.util.Base64;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.HorizontalScrollView;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.PopupMenu;
import android.widget.ScrollView;
import android.widget.TextView;
import android.widget.Toast;
import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.TimeZone;
import org.json.JSONArray;
import org.json.JSONObject;

/** Orbit's library, laid out like the iPad's native shell: the sidebar (Library, Plan, Study, Review, open notebooks)
 *  and the Notebooks page drawn natively; every other page is the web app's, beside the sidebar. It speaks the
 *  iPad's messages (shellStart / shellState / shellReply in, shellCommand out). On a phone the sidebar slides in
 *  from a menu button in a top bar. */
@SuppressLint("ViewConstructor")
public final class OrbitShell extends FrameLayout {
    public interface Send { void command(JSONObject c); }

    private final Send send;
    private final float dp;
    private JSONObject st = new JSONObject();
    private String route = "/";
    private boolean phone, drawerOpen;
    private final LinearLayout sidebar = new LinearLayout(getContext());
    private final FrameLayout content = new FrameLayout(getContext());
    private final FrameLayout topBar = new FrameLayout(getContext());
    private final View scrim = new View(getContext());
    private String folder = "";
    private String lastLayout = "";
    private final Map<String, Bitmap> covers = new HashMap<>();
    private final Set<String> asked = new HashSet<>();
    private int insetTop, insetBottom;
    // theme
    private int bg, panel, text, text2, text3, sep, accent, accentText, accentSoft, sideBg;
    private boolean dark;

    static OrbitShell current;

    public static OrbitShell start(Activity a, Send send) {
        OrbitShell s = new OrbitShell(a, send);
        current = s;
        ViewGroup root = a.findViewById(android.R.id.content);
        root.addView(s, new LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.MATCH_PARENT));
        return s;
    }

    private OrbitShell(Activity a, Send send) {
        super(a);
        this.send = send;
        dp = getResources().getDisplayMetrics().density;
        sidebar.setOrientation(LinearLayout.VERTICAL);
        setOnApplyWindowInsetsListener((v, ins) -> {
            insetTop = ins.getSystemWindowInsetTop();
            insetBottom = ins.getSystemWindowInsetBottom();
            render();
            return ins;
        });
        requestApplyInsets();
    }

    /** (self-test) open Notebooks and say what's there */
    void selfTestNotebooks() {
        EditorSelfTest.log("library: route " + route + ", sidebar " + (sidebar.getParent() != null || phone ? "shown" : "missing"));
        nav("/documents");
        postDelayed(() -> {
            JSONArray docs = st.optJSONArray("docs");
            int n = docs == null ? 0 : docs.length();
            EditorSelfTest.log(route.equals("/documents") && n > 0 && content.getParent() != null ? "notebooks page PASS (" + n + " notebooks, " + covers.size() + " covers)" : "notebooks page FAIL (route " + route + ", " + n + " notebooks)");
            EditorSelfTest.log("android self-test done");
        }, 6000);
    }

    // MARK: from the web app

    public void apply(JSONObject s) {
        st = s;
        route = s.optString("route", "/");
        JSONObject t = s.optJSONObject("theme");
        if (t != null) {
            dark = t.optBoolean("dark");
            bg = css(t.optString("bg"), dark ? Color.rgb(18, 18, 20) : Color.WHITE);
            panel = css(t.optString("panel"), dark ? Color.rgb(36, 36, 40) : Color.WHITE);
            text = css(t.optString("text"), dark ? Color.WHITE : Color.rgb(29, 29, 31));
            text2 = css(t.optString("text2"), Color.GRAY);
            text3 = css(t.optString("text3"), Color.GRAY);
            sep = css(t.optString("separator"), Color.argb(30, 0, 0, 0));
            accent = css(t.optString("accent"), Color.rgb(255, 95, 162));
            accentText = css(t.optString("accentText"), accent);
            accentSoft = css(t.optString("accentSoft"), Color.argb(40, Color.red(accent), Color.green(accent), Color.blue(accent)));
            sideBg = dark ? Color.rgb(28, 28, 31) : Color.rgb(242, 242, 245);
        }
        render();
    }

    /** a file, a cover, a message… answered by the web app */
    public void reply(JSONObject d) {
        String k = d.optString("kind");
        if ("cover".equals(k)) {
            try {
                byte[] b = Base64.decode(d.optString("data"), Base64.DEFAULT);
                Bitmap bmp = BitmapFactory.decodeByteArray(b, 0, b.length);
                if (bmp != null) { covers.put(d.optString("id") + "|" + d.optString("key"), bmp); render(); }
            } catch (Throwable ignored) {}
        } else if ("incoming".equals(k)) {
            // a file shared or opened from another app: which folder does it go in?
            String key = d.optString("key");
            JSONArray fs = st.optJSONArray("folders");
            List<String> names = new ArrayList<>(), ids = new ArrayList<>();
            names.add("Notebooks");
            ids.add("");
            if (fs != null) for (int i = 0; i < fs.length(); i++) { names.add(fs.optJSONObject(i).optString("name")); ids.add(fs.optJSONObject(i).optString("id")); }
            new AlertDialog.Builder(getContext()).setTitle("Where should “" + d.optString("name", "this file") + "” go?")
                    .setItems(names.toArray(new String[0]), (x, i) -> { cmd("importIncoming", "key", key, "folderId", ids.get(i)); Toast.makeText(getContext(), "Importing…", Toast.LENGTH_SHORT).show(); })
                    .setNegativeButton("Cancel", null).show();
        } else if ("toast".equals(k)) {
            Toast.makeText(getContext(), d.optString("text"), Toast.LENGTH_SHORT).show();
        }
    }

    static int css(String s, int def) {
        try {
            if (s == null || s.isEmpty()) return def;
            if (s.startsWith("#")) return NotebookView.parseColor(s, 1);
            String in = s.substring(s.indexOf('(') + 1, s.lastIndexOf(')'));
            if (s.startsWith("color(")) in = in.replaceFirst("^\\s*srgb\\s+", "");
            String[] p = in.split("[,\\s/]+");
            List<String> v = new ArrayList<>();
            for (String x : p) if (!x.trim().isEmpty()) v.add(x.trim());
            boolean unit = s.startsWith("color(");
            float r = Float.parseFloat(v.get(0)), g = Float.parseFloat(v.get(1)), b = Float.parseFloat(v.get(2));
            float al = v.size() > 3 ? Float.parseFloat(v.get(3).replace("%", "")) * (v.get(3).endsWith("%") ? 0.01f : 1) : 1;
            if (unit) { r *= 255; g *= 255; b *= 255; }
            return Color.argb(Math.round(al * 255), Math.round(r), Math.round(g), Math.round(b));
        } catch (Exception e) {
            return def;
        }
    }

    private void cmd(String name, Object... kv) {
        try {
            JSONObject o = new JSONObject();
            o.put("cmd", name);
            for (int i = 0; i + 1 < kv.length; i += 2) o.put((String) kv[i], kv[i + 1]);
            send.command(o);
        } catch (Exception ignored) {}
    }

    private void nav(String to) {
        drawerOpen = false;
        route = to;
        cmd("nav", "to", to);
        render();
    }

    // MARK: layout

    private boolean immersive() { return route.startsWith("/doc/") || route.startsWith("/board/"); }
    private boolean nativePage() { return route.equals("/documents"); }

    /** the phone's status bar and navigation bar in the theme's colours (they stayed white in dark themes) */
    static void systemBars(android.app.Activity a, int top, int bottom, boolean dark) {
        if (a == null) return;
        android.view.Window w = a.getWindow();
        w.setStatusBarColor(top);
        w.setNavigationBarColor(bottom);
        // edge to edge (Capacitor's SystemBars pads the window): what shows behind the bars is the window's own background
        w.getDecorView().setBackgroundColor(top);
        androidx.core.view.WindowInsetsControllerCompat c = androidx.core.view.WindowCompat.getInsetsController(w, w.getDecorView());
        c.setAppearanceLightStatusBars(!dark);
        c.setAppearanceLightNavigationBars(!dark);
    }

    /** the library's bars (again after a notebook closes) */
    public void systemBars() {
        if (st.length() == 0 || !(getContext() instanceof android.app.Activity)) return;
        boolean p = getWidth() > 0 && getWidth() / dp < 600;
        systemBars((android.app.Activity) getContext(), p ? sideBg : bg, p ? sideBg : bg, dark);
    }

    private void render() {
        if (st.length() == 0) return;
        phone = getWidth() > 0 && getWidth() / dp < 600;
        if (!immersive()) systemBars();
        removeAllViews();
        boolean imm = immersive();
        setVisibility(imm ? GONE : VISIBLE);
        int sideW = phone ? 0 : 260;
        int topH = phone ? 56 : 0;
        int tabsH = phone ? TABS_H : 0;
        int bottomPad = phone ? tabsH + Math.round(insetBottom / dp) : 0;
        // where the web app's pages go
        String k = (!imm) + "|" + nativePage() + "|" + sideW + "|" + topH + "|" + bottomPad;
        if (!k.equals(lastLayout)) {
            lastLayout = k;
            cmd("layout", "active", !imm, "width", imm ? 0 : sideW, "top", imm ? 0 : topH + Math.round(insetTop / dp), "bottom", imm ? 0 : bottomPad, "native", nativePage());
        }
        if (imm) return;
        // the Notebooks page (native); other pages: the web app shows through
        content.removeAllViews();
        if (nativePage()) {
            content.setBackgroundColor(bg);
            content.addView(notebooks(), new LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.MATCH_PARENT));
            LayoutParams cp = new LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.MATCH_PARENT);
            cp.leftMargin = (int) (sideW * dp);
            cp.topMargin = (int) (topH * dp) + insetTop;
            cp.bottomMargin = (int) (bottomPad * dp);
            addView(content, cp);
        }
        buildSidebar();
        if (!phone) {
            LayoutParams sp = new LayoutParams((int) (sideW * dp), LayoutParams.MATCH_PARENT);
            addView(sidebar, sp);
        } else {
            buildTopBar();
            LayoutParams tp = new LayoutParams(LayoutParams.MATCH_PARENT, (int) (topH * dp) + insetTop);
            addView(topBar, tp);
            addView(buildTabs(), new LayoutParams(LayoutParams.MATCH_PARENT, (int) (tabsH * dp) + insetBottom, Gravity.BOTTOM));
            if (drawerOpen) {
                scrim.setBackgroundColor(Color.argb(90, 0, 0, 0));
                scrim.setOnClickListener(v -> { drawerOpen = false; render(); });
                addView(scrim, new LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.MATCH_PARENT));
                sidebar.setElevation(16 * dp);
                addView(sidebar, new LayoutParams((int) (290 * dp), LayoutParams.MATCH_PARENT));
            }
        }
    }

    @Override protected void onSizeChanged(int w, int h, int ow, int oh) {
        super.onSizeChanged(w, h, ow, oh);
        post(this::render);
    }

    private GradientDrawable round(int fill, float r) {
        GradientDrawable g = new GradientDrawable();
        g.setColor(fill);
        g.setCornerRadius(r * dp);
        return g;
    }

    private TextView tv(String s, float sp, int color, boolean bold) {
        TextView t = new TextView(getContext());
        t.setText(s);
        t.setTextSize(TypedValue.COMPLEX_UNIT_SP, sp);
        t.setTextColor(color);
        t.setSingleLine(true);
        t.setEllipsize(android.text.TextUtils.TruncateAt.END);
        if (bold) t.setTypeface(Typeface.create("sans-serif-medium", Typeface.BOLD));
        return t;
    }

    private View icon(String name, int color, float size) {
        View v = new View(getContext());
        v.setBackground(new Icon(name, size * dp, color));
        return v;
    }

    private void buildTopBar() {
        topBar.removeAllViews();
        topBar.setBackgroundColor(sideBg);
        topBar.setPadding((int) (8 * dp), insetTop, (int) (8 * dp), 0);
        LinearLayout row = new LinearLayout(getContext());
        row.setGravity(Gravity.CENTER_VERTICAL);
        FrameLayout menu = new FrameLayout(getContext());
        menu.addView(icon("menu", text, 22), new LayoutParams((int) (22 * dp), (int) (22 * dp), Gravity.CENTER));
        menu.setContentDescription("Menu");
        menu.setOnClickListener(v -> { drawerOpen = true; render(); });
        row.addView(menu, new LinearLayout.LayoutParams((int) (44 * dp), (int) (44 * dp)));
        TextView t = tv(titleOf(route), 17, text, true);
        t.setPadding((int) (6 * dp), 0, 0, 0);
        row.addView(t);
        topBar.addView(row, new LayoutParams(LayoutParams.MATCH_PARENT, (int) (56 * dp), Gravity.BOTTOM));
    }

    static final int TABS_H = 62;
    /** a phone's tabs along the bottom: Today, Notebooks, Planner, Tasks, and More (the whole menu) */
    static final String[][] TABS = {
        {"/", "Today", "sun"},
        {"/documents", "Notebooks", "book-open"},
        {"/planner", "Planner", "calendar"},
        {"/tasks", "Tasks", "list-checks"},
        {"more", "More", "ellipsis"},
    };

    private View buildTabs() {
        LinearLayout bar = new LinearLayout(getContext());
        bar.setOrientation(LinearLayout.HORIZONTAL);
        bar.setBackgroundColor(sideBg);
        bar.setElevation(8 * dp);
        bar.setPadding((int) (4 * dp), (int) (4 * dp), (int) (4 * dp), insetBottom);
        boolean inTabs = false;
        for (String[] t : TABS) if (t[0].equals(route)) inTabs = true;
        for (String[] t : TABS) {
            boolean on = t[0].equals(route) || (t[0].equals("more") && (drawerOpen || !inTabs));
            LinearLayout b = new LinearLayout(getContext());
            b.setOrientation(LinearLayout.VERTICAL);
            b.setGravity(Gravity.CENTER);
            FrameLayout pill = new FrameLayout(getContext());
            if (on) pill.setBackground(round(accentSoft, 14));
            pill.addView(icon(t[2], on ? accentText : text2, 20), new LayoutParams((int) (20 * dp), (int) (20 * dp), Gravity.CENTER));
            b.addView(pill, new LinearLayout.LayoutParams((int) (56 * dp), (int) (30 * dp)));
            TextView l = tv(t[1], 11, on ? accentText : text2, on);
            l.setGravity(Gravity.CENTER);
            l.setPadding(0, (int) (3 * dp), 0, 0);
            b.addView(l);
            b.setContentDescription(t[1]);
            b.setOnClickListener(v -> {
                if (t[0].equals("more")) { drawerOpen = true; render(); }
                else { folder = ""; nav(t[0]); }
            });
            bar.addView(b, new LinearLayout.LayoutParams(0, (int) (TABS_H * dp - 8 * dp), 1));
        }
        return bar;
    }

    static final String[][] ITEMS = {
        {"LIBRARY", "", ""},
        {"/documents", "Notebooks", "book-open"},
        {"/workspace", "My Workspace", "layout-grid"},
        {"PLAN", "", ""},
        {"/", "Today", "sun"},
        {"/planner", "Planner", "calendar"},
        {"/tasks", "Tasks", "list-checks"},
        {"/projects", "Projects", "folder"},
        {"STUDY", "", ""},
        {"/focus", "Focus", "timer"},
        {"/study", "Study With Me", "circle-play"},
        {"REVIEW", "", ""},
        {"/analytics", "Insights", "chart-column"},
    };

    private String titleOf(String r) {
        for (String[] it : ITEMS) if (it[0].equals(r)) return it[1];
        if (r.equals("/settings")) return "Settings";
        if (r.equals("/trash")) return "Recently deleted";
        return "Orbit";
    }

    private void buildSidebar() {
        sidebar.removeAllViews();
        sidebar.setBackgroundColor(sideBg);
        sidebar.setPadding((int) (12 * dp), insetTop + (int) (14 * dp), (int) (12 * dp), insetBottom + (int) (8 * dp));
        // Orbit · settings
        LinearLayout head = new LinearLayout(getContext());
        head.setGravity(Gravity.CENTER_VERTICAL);
        TextView name = tv("Orbit", 22, text, true);
        head.addView(name, new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1));
        FrameLayout gear = new FrameLayout(getContext());
        gear.addView(icon("settings", route.equals("/settings") ? accentText : text2, 20), new LayoutParams((int) (20 * dp), (int) (20 * dp), Gravity.CENTER));
        if (route.equals("/settings")) gear.setBackground(round(accentSoft, 10));
        gear.setContentDescription("Settings");
        gear.setOnClickListener(v -> nav("/settings"));
        head.addView(gear, new LinearLayout.LayoutParams((int) (36 * dp), (int) (36 * dp)));
        sidebar.addView(head);
        ScrollView sc = new ScrollView(getContext());
        LinearLayout list = new LinearLayout(getContext());
        list.setOrientation(LinearLayout.VERTICAL);
        sc.addView(list);
        for (String[] it : ITEMS) {
            if (it[1].isEmpty()) {
                TextView h = tv(it[0], 11, text3, true);
                h.setPadding((int) (10 * dp), (int) (16 * dp), 0, (int) (4 * dp));
                list.addView(h);
                continue;
            }
            list.addView(row(it[1], it[2], route.equals(it[0]) && (folder.isEmpty() || !it[0].equals("/documents")), () -> { folder = ""; nav(it[0]); }, false));
            // folders under Notebooks
            if (it[0].equals("/documents")) {
                JSONArray fs = st.optJSONArray("folders");
                if (fs != null) for (int i = 0; i < fs.length(); i++) {
                    JSONObject f = fs.optJSONObject(i);
                    if (f == null || !f.optString("parentId").isEmpty()) continue;
                    String id = f.optString("id");
                    View r = row(f.optString("name"), "folder", route.equals("/documents") && folder.equals(id), () -> { folder = id; nav("/documents"); }, true);
                    list.addView(r);
                }
            }
        }
        // open notebooks
        JSONArray open = st.optJSONArray("open");
        if (open != null && open.length() > 0) {
            TextView h = tv("OPEN NOTEBOOKS", 11, text3, true);
            h.setPadding((int) (10 * dp), (int) (18 * dp), 0, (int) (4 * dp));
            list.addView(h);
            for (int i = 0; i < Math.min(6, open.length()); i++) {
                String id = open.optString(i);
                JSONObject d = doc(id);
                if (d == null) continue;
                list.addView(row(d.optString("title", "Untitled"), "notebook", false, () -> cmd("openDoc", "id", id), true));
            }
        }
        sidebar.addView(sc, new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1));
    }

    private View row(String label, String ic, boolean on, Runnable tap, boolean small) {
        LinearLayout r = new LinearLayout(getContext());
        r.setGravity(Gravity.CENTER_VERTICAL);
        r.setPadding((int) ((small ? 26 : 10) * dp), 0, (int) (10 * dp), 0);
        if (on) r.setBackground(round(accentSoft, 10));
        int c = on ? accentText : text;
        r.addView(icon(ic, on ? accentText : text2, small ? 16 : 18), new LinearLayout.LayoutParams((int) ((small ? 16 : 18) * dp), (int) ((small ? 16 : 18) * dp)));
        TextView t = tv(label, small ? 14 : 15, c, on);
        t.setPadding((int) (12 * dp), 0, 0, 0);
        r.addView(t);
        r.setOnClickListener(v -> tap.run());
        r.setLayoutParams(new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, (int) ((small ? 36 : 40) * dp)));
        return r;
    }

    private JSONObject doc(String id) {
        JSONArray docs = st.optJSONArray("docs");
        if (docs != null) for (int i = 0; i < docs.length(); i++) { JSONObject d = docs.optJSONObject(i); if (d != null && id.equals(d.optString("id"))) return d; }
        return null;
    }

    // MARK: Notebooks

    private View notebooks() {
        ScrollView sc = new ScrollView(getContext());
        LinearLayout col = new LinearLayout(getContext());
        col.setOrientation(LinearLayout.VERTICAL);
        int pad = (int) ((phone ? 16 : 28) * dp);
        col.setPadding(pad, (int) ((phone ? 12 : 24) * dp), pad, insetBottom + (int) (40 * dp));
        sc.addView(col);
        // title + buttons
        String title = "Notebooks";
        JSONArray fs = st.optJSONArray("folders");
        if (!folder.isEmpty() && fs != null) for (int i = 0; i < fs.length(); i++) if (folder.equals(fs.optJSONObject(i).optString("id"))) title = fs.optJSONObject(i).optString("name");
        LinearLayout head = new LinearLayout(getContext());
        head.setGravity(Gravity.CENTER_VERTICAL);
        if (!folder.isEmpty()) {
            FrameLayout back = new FrameLayout(getContext());
            back.addView(icon("chevron-left", accentText, 22), new LayoutParams((int) (22 * dp), (int) (22 * dp), Gravity.CENTER));
            back.setOnClickListener(v -> { folder = ""; render(); });
            head.addView(back, new LinearLayout.LayoutParams((int) (36 * dp), (int) (40 * dp)));
        }
        TextView h = tv(title, phone ? 28 : 34, text, true);
        head.addView(h, new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1));
        col.addView(head);
        LinearLayout btns = new LinearLayout(getContext());
        btns.setGravity(Gravity.CENTER_VERTICAL);
        btns.setPadding(0, (int) (12 * dp), 0, (int) (8 * dp));
        btns.addView(pill("New folder", "folder-plus", false, this::newFolder));
        btns.addView(space(8));
        btns.addView(pill("Import", "upload", false, () -> cmd("import")));
        btns.addView(space(8));
        btns.addView(pill("New notebook", "plus", true, this::newNotebook));
        HorizontalScrollView hs = new HorizontalScrollView(getContext());
        hs.setHorizontalScrollBarEnabled(false);
        hs.addView(btns);
        col.addView(hs);
        // folders inside this one
        List<JSONObject> sub = new ArrayList<>();
        if (fs != null) for (int i = 0; i < fs.length(); i++) { JSONObject f = fs.optJSONObject(i); if (f != null && f.optString("parentId").equals(folder)) sub.add(f); }
        if (!sub.isEmpty()) {
            col.addView(section("FOLDERS"));
            LinearLayout fr = new LinearLayout(getContext());
            fr.setOrientation(LinearLayout.VERTICAL);
            for (JSONObject f : sub) {
                String id = f.optString("id");
                LinearLayout r = new LinearLayout(getContext());
                r.setGravity(Gravity.CENTER_VERTICAL);
                r.setPadding((int) (14 * dp), 0, (int) (14 * dp), 0);
                r.setBackground(round(panel, 12));
                String fc = f.optString("color", "");
                r.addView(icon("folder", fc.isEmpty() ? accentText : NotebookView.parseColor(fc, 1), 20), new LinearLayout.LayoutParams((int) (20 * dp), (int) (20 * dp)));
                TextView n = tv(f.optString("name"), 15, text, false);
                n.setPadding((int) (12 * dp), 0, 0, 0);
                r.addView(n, new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1));
                r.addView(tv(count(id) + "", 13, text3, false));
                r.setOnClickListener(v -> { folder = id; render(); });
                r.setOnLongClickListener(v -> { folderMenu(v, f); return true; });
                LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, (int) (48 * dp));
                lp.bottomMargin = (int) (6 * dp);
                fr.addView(r, lp);
            }
            col.addView(fr);
        }
        // notebooks, newest change first
        List<JSONObject> list = new ArrayList<>();
        JSONArray docs = st.optJSONArray("docs");
        if (docs != null) for (int i = 0; i < docs.length(); i++) {
            JSONObject d = docs.optJSONObject(i);
            if (d != null && d.optString("folderId").equals(folder)) list.add(d);
        }
        Collections.sort(list, (a, b) -> b.optString("updatedAt").compareTo(a.optString("updatedAt")));
        col.addView(section(list.isEmpty() ? "NO NOTEBOOKS HERE YET" : "NOTEBOOKS"));
        int cols = Math.max(2, (int) ((getWidth() / dp - (phone ? 0 : 260) - (phone ? 32 : 56)) / 170));
        LinearLayout row = null;
        for (int i = 0; i < list.size(); i++) {
            if (i % cols == 0) {
                row = new LinearLayout(getContext());
                row.setWeightSum(cols);
                col.addView(row);
            }
            LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1);
            lp.setMargins((int) (6 * dp), (int) (6 * dp), (int) (6 * dp), (int) (14 * dp));
            row.addView(card(list.get(i)), lp);
        }
        return sc;
    }

    private int count(String folderId) {
        int n = 0;
        JSONArray docs = st.optJSONArray("docs");
        if (docs != null) for (int i = 0; i < docs.length(); i++) if (folderId.equals(docs.optJSONObject(i).optString("folderId"))) n++;
        return n;
    }

    private View space(float w) { View v = new View(getContext()); v.setLayoutParams(new LinearLayout.LayoutParams((int) (w * dp), 1)); return v; }

    private TextView section(String s) {
        TextView t = tv(s, 12, text3, true);
        t.setPadding((int) (4 * dp), (int) (18 * dp), 0, (int) (8 * dp));
        return t;
    }

    private View pill(String label, String ic, boolean primary, Runnable tap) {
        LinearLayout p = new LinearLayout(getContext());
        p.setGravity(Gravity.CENTER_VERTICAL);
        p.setPadding((int) (14 * dp), 0, (int) (16 * dp), 0);
        p.setBackground(round(primary ? accent : (dark ? Color.rgb(44, 44, 48) : Color.rgb(238, 238, 241)), 18));
        int c = primary ? Color.WHITE : text;
        p.addView(icon(ic, c, 16), new LinearLayout.LayoutParams((int) (16 * dp), (int) (16 * dp)));
        TextView t = tv(label, 14, c, true);
        t.setPadding((int) (8 * dp), 0, 0, 0);
        p.addView(t);
        p.setOnClickListener(v -> tap.run());
        p.setLayoutParams(new LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, (int) (36 * dp)));
        return p;
    }

    private View card(JSONObject d) {
        String id = d.optString("id");
        LinearLayout c = new LinearLayout(getContext());
        c.setOrientation(LinearLayout.VERTICAL);
        FrameLayout cover = new FrameLayout(getContext());
        JSONObject first = d.optJSONObject("first");
        double ratio = first != null && first.optDouble("w", 0) > 0 ? first.optDouble("h") / first.optDouble("w") : 1.41;
        cover.setBackground(round("dark".equals(d.optString("paper")) ? Color.rgb(28, 29, 33) : Color.WHITE, 8));
        cover.setElevation(3 * dp);
        cover.setClipToOutline(true);
        String key = d.optString("updatedAt");
        Bitmap b = covers.get(id + "|" + key);
        if (b == null) for (Map.Entry<String, Bitmap> e : covers.entrySet()) if (e.getKey().startsWith(id + "|")) b = e.getValue();
        if (b != null) {
            ImageView iv = new ImageView(getContext());
            iv.setImageBitmap(b);
            iv.setScaleType(ImageView.ScaleType.CENTER_CROP);
            cover.addView(iv, new LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.MATCH_PARENT));
        }
        if (!asked.contains(id + "|" + key)) { asked.add(id + "|" + key); cmd("cover", "id", id, "key", key); }
        if (d.optBoolean("locked")) {
            View lock = icon("lock", text2, 22);
            cover.addView(lock, new LayoutParams((int) (22 * dp), (int) (22 * dp), Gravity.CENTER));
        }
        final double rr = Math.min(1.6, Math.max(0.6, ratio));
        cover.addOnLayoutChangeListener((v, l, t, r, bo, ol, ot, or, ob) -> {
            int want = (int) ((r - l) * rr);
            if (v.getLayoutParams().height != want) { v.getLayoutParams().height = want; v.post(v::requestLayout); }
        });
        c.addView(cover, new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, (int) (200 * dp)));
        TextView t = tv(d.optString("title", "Untitled"), 14, text, true);
        t.setPadding(0, (int) (8 * dp), 0, 0);
        c.addView(t);
        int pages = d.optInt("pages", 1);
        TextView m = tv((d.optBoolean("favorite") ? "★ " : "") + pages + (pages == 1 ? " page · " : " pages · ") + when(d.optString("updatedAt")), 12, text3, false);
        c.addView(m);
        c.setOnClickListener(v -> cmd("openDoc", "id", id));
        c.setOnLongClickListener(v -> { docMenu(v, d); return true; });
        return c;
    }

    static String when(String iso) {
        try {
            SimpleDateFormat f = new SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss", Locale.US);
            f.setTimeZone(TimeZone.getTimeZone("UTC"));
            java.util.Date d = f.parse(iso.length() > 19 ? iso.substring(0, 19) : iso);
            long ago = System.currentTimeMillis() - d.getTime();
            if (ago < 60_000) return "just now";
            if (ago < 3_600_000) return (ago / 60_000) + " min ago";
            if (ago < 86_400_000) return (ago / 3_600_000) + " h ago";
            return new SimpleDateFormat("d MMM", Locale.getDefault()).format(d);
        } catch (Exception e) {
            return "";
        }
    }

    // MARK: menus and sheets

    private void docMenu(View anchor, JSONObject d) {
        String id = d.optString("id");
        PopupMenu m = new PopupMenu(getContext(), anchor);
        m.getMenu().add(0, 1, 0, "Open");
        m.getMenu().add(0, 2, 0, "Rename");
        m.getMenu().add(0, 3, 0, d.optBoolean("favorite") ? "Remove from favourites" : "Add to favourites");
        m.getMenu().add(0, 4, 0, "Duplicate");
        m.getMenu().add(0, 5, 0, "Move to…");
        m.getMenu().add(0, 6, 0, "Delete");
        m.setOnMenuItemClickListener(it -> {
            switch (it.getItemId()) {
                case 1: cmd("openDoc", "id", id); break;
                case 2: ask("Rename notebook", d.optString("title"), s -> cmd("renameDoc", "id", id, "title", s)); break;
                case 3: cmd("favoriteDoc", "id", id, "on", !d.optBoolean("favorite")); break;
                case 4: cmd("duplicateDoc", "id", id); break;
                case 5: moveTo(id); break;
                case 6:
                    new AlertDialog.Builder(getContext()).setTitle("Delete “" + d.optString("title") + "”?")
                            .setMessage("It goes to Recently deleted.")
                            .setPositiveButton("Delete", (x, y) -> cmd("deleteDoc", "id", id))
                            .setNegativeButton("Cancel", null).show();
                    break;
                default: break;
            }
            return true;
        });
        m.show();
    }

    private void folderMenu(View anchor, JSONObject f) {
        String id = f.optString("id");
        PopupMenu m = new PopupMenu(getContext(), anchor);
        m.getMenu().add(0, 1, 0, "Rename");
        m.getMenu().add(0, 2, 0, "Delete");
        m.setOnMenuItemClickListener(it -> {
            if (it.getItemId() == 1) ask("Rename folder", f.optString("name"), s -> cmd("renameFolder", "id", id, "name", s));
            else new AlertDialog.Builder(getContext()).setTitle("Delete “" + f.optString("name") + "”?")
                    .setPositiveButton("Delete", (x, y) -> cmd("deleteFolder", "id", id)).setNegativeButton("Cancel", null).show();
            return true;
        });
        m.show();
    }

    private void moveTo(String id) {
        JSONArray fs = st.optJSONArray("folders");
        List<String> names = new ArrayList<>(), ids = new ArrayList<>();
        names.add("Notebooks (no folder)");
        ids.add("");
        if (fs != null) for (int i = 0; i < fs.length(); i++) { names.add(fs.optJSONObject(i).optString("name")); ids.add(fs.optJSONObject(i).optString("id")); }
        new AlertDialog.Builder(getContext()).setTitle("Move to")
                .setItems(names.toArray(new String[0]), (x, i) -> cmd("moveDoc", "id", id, "folderId", ids.get(i))).show();
    }

    interface Answer { void got(String s); }

    private void ask(String title, String value, Answer a) {
        EditText e = new EditText(getContext());
        e.setText(value);
        e.setSingleLine(true);
        e.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_CAP_SENTENCES);
        e.setSelectAllOnFocus(true);
        FrameLayout f = new FrameLayout(getContext());
        f.setPadding((int) (20 * dp), (int) (8 * dp), (int) (20 * dp), 0);
        f.addView(e);
        new AlertDialog.Builder(getContext()).setTitle(title).setView(f)
                .setPositiveButton("Done", (x, y) -> a.got(e.getText().toString()))
                .setNegativeButton("Cancel", null).show();
        e.requestFocus();
    }

    private void newFolder() {
        ask("New folder", "", s -> cmd("newFolder", "name", s, "parentId", folder));
    }

    /** New notebook: a name and its paper (the iPad's sheet, shortened) */
    private void newNotebook() {
        LinearLayout c = new LinearLayout(getContext());
        c.setOrientation(LinearLayout.VERTICAL);
        c.setPadding((int) (20 * dp), (int) (8 * dp), (int) (20 * dp), 0);
        EditText name = new EditText(getContext());
        name.setHint("Untitled notebook");
        name.setSingleLine(true);
        c.addView(name);
        String[] tpl = {"lined", "dotted", "grid", "blank", "cornell"};
        String[] labels = {"Lined", "Dotted", "Grid", "Blank", "Cornell"};
        final int[] pick = {0};
        android.widget.RadioGroup g = new android.widget.RadioGroup(getContext());
        g.setOrientation(LinearLayout.HORIZONTAL);
        for (int i = 0; i < tpl.length; i++) {
            android.widget.RadioButton rb = new android.widget.RadioButton(getContext());
            rb.setText(labels[i]);
            rb.setId(1000 + i);
            g.addView(rb);
        }
        g.check(1000);
        g.setOnCheckedChangeListener((x, id) -> pick[0] = id - 1000);
        c.addView(g);
        new AlertDialog.Builder(getContext()).setTitle("New notebook").setView(c)
                .setPositiveButton("Create", (x, y) -> cmd("newNotebook", "title", name.getText().toString(), "template", tpl[pick[0]], "folderId", folder, "count", 10, "size", "a4"))
                .setNegativeButton("Cancel", null).show();
    }
}
