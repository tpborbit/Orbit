package com.ponpaul.orbit.nativeplugin.editor;

import android.app.Dialog;
import android.content.Context;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.ColorDrawable;
import android.graphics.drawable.GradientDrawable;
import android.text.Editable;
import android.text.TextWatcher;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.view.Window;
import android.view.inputmethod.EditorInfo;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.function.Consumer;

/** A card on the page for one of your tasks, projects, goals or notes, as on the iPad: pick it from a list (searchable)
 *  or make a new one. The web app sends the list (list-refs → refs) and makes new ones (create-ref → refCreated). */
final class RefPicker {
    static RefPicker open;

    final String kind;
    private final Context ctx;
    private final float dp;
    private final int ink, panel, accent;
    private final Consumer<JSONObject> send;
    private final Consumer<String> pick;
    private Dialog dlg;
    private LinearLayout list;
    private TextView status;
    private JSONArray items;
    private String query = "";

    RefPicker(Context ctx, String kind, float dp, int ink, int panel, int accent, Consumer<JSONObject> send, Consumer<String> pick) {
        this.ctx = ctx; this.kind = kind; this.dp = dp; this.ink = ink; this.panel = panel; this.accent = accent; this.send = send; this.pick = pick;
    }

    static String title(String kind) {
        switch (kind) {
            case "task": return "Task card";
            case "project": return "Project card";
            case "goal": return "Goal card";
            default: return "Note card";
        }
    }

    void show() {
        open = this;
        dlg = new Dialog(ctx);
        dlg.requestWindowFeature(Window.FEATURE_NO_TITLE);
        LinearLayout root = new LinearLayout(ctx);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setPadding(px(18), px(14), px(18), px(12));
        GradientDrawable bg = new GradientDrawable();
        bg.setColor(panel);
        bg.setCornerRadius(px(22));
        root.setBackground(bg);

        LinearLayout head = new LinearLayout(ctx);
        head.setGravity(Gravity.CENTER_VERTICAL);
        head.addView(text(title(kind), 19, true), new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1));
        TextView cancel = text("Cancel", 16, false);
        cancel.setTextColor(accent);
        cancel.setPadding(px(10), px(6), px(4), px(6));
        cancel.setOnClickListener(v -> dlg.dismiss());
        head.addView(cancel);
        root.addView(head);

        EditText search = new EditText(ctx);
        search.setHint(kind.equals("goal") ? "Search" : "Search, or type a name for a new one");
        search.setSingleLine(true);
        search.setTextColor(ink);
        search.setHintTextColor(Color.argb(110, Color.red(ink), Color.green(ink), Color.blue(ink)));
        search.setTextSize(TypedValue.COMPLEX_UNIT_SP, 15);
        GradientDrawable sb = new GradientDrawable();
        sb.setColor(Color.argb(16, Color.red(ink), Color.green(ink), Color.blue(ink)));
        sb.setCornerRadius(px(10));
        search.setBackground(sb);
        search.setPadding(px(12), px(8), px(12), px(8));
        search.setImeOptions(EditorInfo.IME_ACTION_DONE);
        search.addTextChangedListener(new TextWatcher() {
            @Override public void beforeTextChanged(CharSequence s, int a, int b, int c) {}
            @Override public void onTextChanged(CharSequence s, int a, int b, int c) {}
            @Override public void afterTextChanged(Editable s) { query = s.toString(); refresh(); }
        });
        LinearLayout.LayoutParams slp = new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        slp.topMargin = px(10);
        root.addView(search, slp);

        status = text("Loading…", 13, false);
        status.setAlpha(0.6f);
        status.setPadding(0, px(8), 0, px(4));
        root.addView(status);

        ScrollView sc = new ScrollView(ctx);
        list = new LinearLayout(ctx);
        list.setOrientation(LinearLayout.VERTICAL);
        sc.addView(list);
        root.addView(sc, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, (int) (ctx.getResources().getDisplayMetrics().heightPixels * 0.45f)));

        dlg.setContentView(root);
        Window w = dlg.getWindow();
        if (w != null) {
            w.setBackgroundDrawable(new ColorDrawable(Color.TRANSPARENT));
            int sw = ctx.getResources().getDisplayMetrics().widthPixels;
            w.setLayout(Math.min(sw - px(24), px(480)), ViewGroup.LayoutParams.WRAP_CONTENT);
        }
        dlg.setOnDismissListener(d -> { if (open == this) open = null; });
        dlg.show();
        JSONObject c = new JSONObject();
        try { c.put("cmd", "list-refs"); c.put("kind", kind); } catch (Exception ignored) {}
        send.accept(c);
    }

    void onRefs(JSONObject r) {
        if (!kind.equals(r.optString("kind"))) return;
        items = r.optJSONArray("items");
        refresh();
    }

    /** a new one the web app made: on the page, and the sheet closes */
    void created(String id) {
        pick.accept(id);
        if (dlg != null) dlg.dismiss();
    }

    private void refresh() {
        if (list == null) return;
        list.removeAllViews();
        String q = query.trim().toLowerCase();
        if (!q.isEmpty() && !kind.equals("goal")) {
            TextView make = row("+ New " + kind + " “" + query.trim() + "”", "", true);
            make.setOnClickListener(v -> {
                JSONObject c = new JSONObject();
                try { c.put("cmd", "create-ref"); c.put("kind", kind); c.put("title", query.trim()); } catch (Exception ignored) {}
                send.accept(c);
            });
            list.addView(make);
        }
        if (items == null) { status.setText("Loading…"); return; }
        int shown = 0;
        for (int i = 0; i < items.length(); i++) {
            JSONObject it = items.optJSONObject(i);
            if (it == null) continue;
            String t = it.optString("title");
            if (!q.isEmpty() && !t.toLowerCase().contains(q)) continue;
            TextView r = row(t, it.optString("subtitle", ""), false);
            r.setOnClickListener(v -> { pick.accept(it.optString("id")); dlg.dismiss(); });
            list.addView(r);
            if (++shown >= 200) break;
        }
        status.setText(shown == 0 ? (items.length() == 0 ? "Nothing here yet" + (kind.equals("goal") ? "." : ": type a name to make one.") : "No matches") : "Tap one to put its card on the page.");
    }

    private TextView row(String title, String sub, boolean action) {
        TextView t = new TextView(ctx);
        t.setText(sub.isEmpty() ? title : title + "\n" + sub);
        t.setTextColor(action ? accent : ink);
        t.setTextSize(TypedValue.COMPLEX_UNIT_SP, 15);
        if (action) t.setTypeface(Typeface.create("sans-serif-medium", Typeface.NORMAL));
        t.setPadding(px(4), px(11), px(4), px(11));
        t.setMaxLines(3);
        View.OnClickListener none = null;
        t.setOnClickListener(none);
        return t;
    }

    private TextView text(String s, int sp, boolean bold) {
        TextView t = new TextView(ctx);
        t.setText(s);
        t.setTextColor(ink);
        t.setTextSize(TypedValue.COMPLEX_UNIT_SP, sp);
        if (bold) t.setTypeface(Typeface.create("sans-serif-medium", Typeface.NORMAL));
        return t;
    }

    private int px(float v) { return (int) (v * dp); }

    void closeForTest() { if (dlg != null) dlg.dismiss(); }

    /** the self-test: the first item, or a new one when the list is empty */
    boolean pickFirstForTest() {
        if (items == null) return false;
        if (items.length() > 0) { pick.accept(items.optJSONObject(0).optString("id")); dlg.dismiss(); return true; }
        JSONObject c = new JSONObject();
        try { c.put("cmd", "create-ref"); c.put("kind", kind); c.put("title", "Self-test task"); } catch (Exception ignored) {}
        send.accept(c);
        return true;
    }
}
