package com.ponpaul.orbit.nativeplugin.editor;

import android.annotation.SuppressLint;
import android.text.Editable;
import android.text.TextWatcher;
import android.view.Gravity;
import android.view.View;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import java.text.Normalizer;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import org.json.JSONArray;
import org.json.JSONObject;

/** the pages panel's other two tabs, as on the iPad: Open (your folders and notebooks, the open ones marked, with
 *  Search) and Contents (the PDF's own chapters, each going to the page that shows that PDF page now) */
@SuppressLint("ViewConstructor")
final class PagesLists extends LinearLayout {
    private final EditorScreen s;
    private final Ui ui;
    private final PagesPanel panel;
    private final EditText search;
    private final LinearLayout list;
    private final ScrollView scroll;
    private final Set<String> asked = new HashSet<>();
    /** the chapter you tapped stays marked until you move on: its line and the page */
    private int held = -1, heldPage = -1;

    static final class Line {
        final String title;
        final int level, page;
        Line(String t, int l, int p) { title = t; level = l; page = p; }
    }

    PagesLists(EditorScreen s, PagesPanel panel) {
        super(s.getContext());
        this.s = s;
        this.panel = panel;
        ui = s.ui;
        setOrientation(VERTICAL);
        setPadding(ui.px(6), 0, ui.px(6), ui.px(6));
        search = ui.field("Search", "");
        search.setContentDescription("Search notebooks");
        search.setTextSize(13);
        search.setSingleLine(true);
        addView(search, ui.size(-1, 44));
        list = ui.col();
        scroll = ui.scroll(list);
        addView(scroll, new LinearLayout.LayoutParams(-1, 0, 1));
        search.addTextChangedListener(new TextWatcher() {
            @Override public void beforeTextChanged(CharSequence c, int a, int b, int d) {}
            @Override public void onTextChanged(CharSequence c, int a, int b, int d) {}
            @Override public void afterTextChanged(Editable e) { tree(); }
        });
    }

    void show(int tab) {
        search.setVisibility(tab == 1 ? VISIBLE : GONE);
        if (tab == 1) tree(); else contents();
    }

    // MARK: Open

    private Set<String> expanded() { return new HashSet<>(s.prefs.getStringSet("editor-open-folders", new HashSet<>())); }

    private static List<JSONObject> objects(JSONArray a) {
        List<JSONObject> l = new ArrayList<>();
        if (a != null) for (int i = 0; i < a.length(); i++) l.add(a.optJSONObject(i));
        return l;
    }

    private static String plain(String t) { return Normalizer.normalize(t, Normalizer.Form.NFD).replaceAll("[\\u0300-\\u036f]", "").toLowerCase(java.util.Locale.ROOT); }

    private void tree() {
        list.removeAllViews();
        JSONObject lib = s.cfg.library;
        List<JSONObject> folders = objects(lib == null ? null : lib.optJSONArray("folders"));
        List<JSONObject> docs = objects(lib == null ? s.cfg.openDocs : lib.optJSONArray("docs"));
        docs.sort((a, b) -> b.optString("updatedAt").compareTo(a.optString("updatedAt")));
        folders.sort((a, b) -> a.optString("name").compareToIgnoreCase(b.optString("name")));
        Set<String> open = new HashSet<>(), ids = new HashSet<>();
        for (JSONObject o : objects(s.cfg.openDocs)) open.add(o.optString("id"));
        for (JSONObject f : folders) ids.add(f.optString("id"));
        String q = plain(search.getText().toString().trim());
        if (!q.isEmpty()) {
            int n = 0;
            for (JSONObject d : docs) if (n < 60 && plain(d.optString("title")).contains(q)) { doc(d, 0, open); n++; }
            if (n == 0) list.addView(note("No notebooks match"));
            return;
        }
        // the folders above the notebook you're in start open
        Set<String> exp = expanded();
        for (JSONObject d : docs) if (d.optString("id").equals(s.cfg.docId)) {
            String f = d.optString("folderId");
            for (int hop = 0; hop < 12 && ids.contains(f); hop++) {
                exp.add(f);
                String up = "";
                for (JSONObject x : folders) if (x.optString("id").equals(f)) up = x.optString("parentId");
                f = up;
            }
        }
        for (JSONObject f : folders) if (!ids.contains(f.optString("parentId"))) folder(f, 0, folders, docs, exp, open);
        boolean head = false;
        for (JSONObject d : docs) if (!ids.contains(d.optString("folderId"))) {
            if (!head) { list.addView(note("NOT IN A FOLDER")); head = true; }
            doc(d, 0, open);
        }
        if (list.getChildCount() == 0) list.addView(note("Documents you open appear here."));
    }

    private void folder(JSONObject f, int depth, List<JSONObject> folders, List<JSONObject> docs, Set<String> exp, Set<String> open) {
        if (depth > 12) return;
        String id = f.optString("id"), name = f.optString("name");
        boolean isOpen = exp.contains(id);
        int count = 0;
        for (JSONObject k : folders) if (k.optString("parentId").equals(id)) count++;
        for (JSONObject d : docs) if (d.optString("folderId").equals(id)) count++;
        LinearLayout r = ui.row();
        int c = NotebookView.parseColor(f.optString("color", "#8e8e93"), 1);
        r.setBackground(ui.ripple(ui.round((c & 0x00ffffff) | 0x47000000, 9, false), 9));
        r.setPadding(ui.px(8 + Math.min(depth, 3) * 10), 0, ui.px(10), 0);
        r.addView(mark(isOpen ? "chevron-down" : "chevron-right", ui.ink), ui.m(ui.size(12, 12), 0, 0, 8, 0));
        TextView t = one(name, 13, ui.ink);
        t.setTypeface(Ui.MEDIUM);
        r.addView(t, ui.grow(-2));
        r.addView(ui.text("" + count, 11, ui.soft));
        r.setContentDescription("Folder " + name + ", " + (isOpen ? "open" : "closed"));
        r.setOnClickListener(v -> {
            Set<String> e = expanded();
            if (isOpen) { e.remove(id); exp.remove(id); } else e.add(id);
            s.prefs.edit().putStringSet("editor-open-folders", e).apply();
            tree();
        });
        list.addView(r, ui.m(ui.size(-1, 48), 0, 0, 0, 3));
        if (!isOpen) return;
        for (JSONObject k : folders) if (k.optString("parentId").equals(id)) folder(k, depth + 1, folders, docs, exp, open);
        for (JSONObject d : docs) if (d.optString("folderId").equals(id)) doc(d, depth + 1, open);
    }

    private void doc(JSONObject d, int depth, Set<String> open) {
        String id = d.optString("id"), title = d.optString("title");
        boolean isOpen = open.contains(id), me = id.equals(s.cfg.docId);
        LinearLayout r = ui.row();
        r.setBackground(me ? ui.round(ui.wash(0.18), 10, false) : ui.ripple(ui.round(0, 10, false), 10));
        r.setPadding(ui.px(8 + Math.min(depth, 3) * 10), 0, ui.px(4), 0);
        r.addView(mark(isOpen ? "book-open" : "notebook", isOpen ? ui.ink : ui.soft), ui.m(ui.size(13, 13), 0, 0, 6, 0));
        TextView t = one(me ? s.cfg.title : title, 13, isOpen ? ui.ink : ui.soft);
        if (isOpen) t.setTypeface(Ui.MEDIUM);
        r.addView(t, ui.grow(-2));
        r.setContentDescription(title + (isOpen ? ", open" : ""));
        r.setOnClickListener(v -> { if (!me) s.close("open:" + id); });
        list.addView(r, ui.size(-1, 48));
    }

    private View mark(String icon, int color) {
        View v = new View(getContext());
        v.setBackground(new Icon(icon, ui.px(13), color));
        return v;
    }

    private TextView one(String text, int size, int color) {
        TextView t = ui.text(text, size, color);
        t.setSingleLine(true);
        t.setEllipsize(android.text.TextUtils.TruncateAt.END);
        return t;
    }

    private TextView note(String text) {
        TextView t = ui.text(text, 11, ui.soft);
        t.setPadding(ui.px(8), ui.px(8), ui.px(8), ui.px(6));
        return t;
    }

    // MARK: Contents

    /** the PDFs of the pages, in the order they first come up */
    private List<String> files() {
        Set<String> seen = new java.util.LinkedHashSet<>();
        for (EdConfig.Page p : s.cfg.pages) if (p.fileId != null && p.kind.equals("pdf")) seen.add(p.fileId);
        return new ArrayList<>(seen);
    }

    void askContents() {
        if (s.cfg.board) return;
        JSONArray ids = new JSONArray();
        for (String f : files()) if (!s.outlines.containsKey(f) && asked.add(f)) ids.put(f);
        if (ids.length() > 0) s.cmd("pdf-outline", "ids", ids);
    }

    boolean hasContents() { return !s.cfg.board && !lines().isEmpty(); }

    /** the iPad's PdfOutline.rows: a line goes where its PDF page is now; a title alone goes to its first part;
     *  a line whose pages are all gone is left out; several PDFs each come under their name */
    List<Line> lines() {
        List<List<Line>> parts = new ArrayList<>();
        List<String> from = new ArrayList<>();
        for (String f : files()) {
            JSONArray c = s.outlines.get(f);
            if (c == null || c.length() == 0) continue;
            Map<Integer, Integer> at = new HashMap<>();
            for (int i = 0; i < s.cfg.pages.size(); i++) {
                EdConfig.Page p = s.cfg.pages.get(i);
                if (f.equals(p.fileId) && !at.containsKey(p.index)) at.put(p.index, i);
            }
            List<Line> out = new ArrayList<>();
            for (int i = 0; i < c.length(); i++) {
                JSONObject e = c.optJSONObject(i);
                int level = e.optInt("l");
                Integer page = e.has("i") ? at.get(e.optInt("i")) : null;
                for (int j = i + 1; page == null && j < c.length() && c.optJSONObject(j).optInt("l") > level; j++)
                    if (c.optJSONObject(j).has("i")) page = at.get(c.optJSONObject(j).optInt("i"));
                if (page != null) out.add(new Line(e.optString("t"), level, page));
            }
            if (!out.isEmpty()) { parts.add(out); from.add(f); }
        }
        if (parts.size() < 2) return parts.isEmpty() ? new ArrayList<>() : parts.get(0);
        List<Line> all = new ArrayList<>();
        for (int k = 0; k < parts.size(); k++) {
            String name = s.pdfNames.get(from.get(k));
            all.add(new Line(name != null ? name : "PDF " + (k + 1), 0, -1));
            all.addAll(parts.get(k));
        }
        return all;
    }

    private void contents() {
        List<Line> lines = lines();
        JSONArray unnamed = new JSONArray();
        for (String f : files()) if (s.outlines.containsKey(f) && !s.pdfNames.containsKey(f) && asked.add("name:" + f)) unnamed.put(f);
        boolean several = false;
        for (Line l : lines) several |= l.page < 0;
        if (several && unnamed.length() > 0) s.cmd("pdf-names", "ids", unnamed);
        list.removeAllViews();
        int cur = s.pages.currentPage(), here = -1;
        if (heldPage == cur && held >= 0 && held < lines.size()) here = held;
        else for (int i = 0; i < lines.size(); i++) {
            int p = lines.get(i).page;
            if (p >= 0 && p <= cur && (here < 0 || lines.get(here).page <= p)) here = i;
        }
        View mark = null;
        for (int i = 0; i < lines.size(); i++) {
            Line l = lines.get(i);
            final int n = i;
            LinearLayout r = ui.row();
            r.setMinimumHeight(ui.px(48));
            r.setPadding(ui.px(10 + Math.min(l.level, 4) * 12), ui.px(7), ui.px(8), ui.px(7));
            TextView t = ui.text(l.title, 13, l.page < 0 ? ui.soft : ui.ink);
            t.setMaxLines(3);
            if (l.level == 0) t.setTypeface(Ui.MEDIUM);
            r.addView(t, ui.grow(-2));
            if (l.page >= 0) {
                TextView num = ui.text("" + (l.page + 1), 12, ui.soft);
                num.setGravity(Gravity.END);
                r.addView(num, ui.m(ui.size(-2, -2), 6, 0, 0, 0));
                r.setContentDescription(l.title + ", page " + (l.page + 1));
                r.setBackground(i == here ? ui.round(ui.wash(0.18), 10, false) : ui.ripple(ui.round(0, 10, false), 10));
                r.setOnClickListener(v -> { held = n; heldPage = l.page; s.pages.goTo(l.page, false); heldPage = s.pages.currentPage(); post(this::contents); });
                if (i == here) mark = r;
            }
            list.addView(r, ui.size(-1, -2));
        }
        final View m = mark;
        if (m != null) scroll.post(() -> { if (m.getTop() < scroll.getScrollY() || m.getBottom() > scroll.getScrollY() + scroll.getHeight()) scroll.scrollTo(0, Math.max(0, m.getTop() - scroll.getHeight() / 2)); });
    }
}
