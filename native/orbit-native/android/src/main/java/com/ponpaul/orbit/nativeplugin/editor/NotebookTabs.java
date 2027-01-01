package com.ponpaul.orbit.nativeplugin.editor;

import android.annotation.SuppressLint;
import android.content.Context;
import android.graphics.Color;
import android.view.GestureDetector;
import android.view.Gravity;
import android.view.HapticFeedbackConstants;
import android.view.MotionEvent;
import android.view.View;
import android.widget.HorizontalScrollView;
import android.widget.LinearLayout;
import android.widget.TextView;
import org.json.JSONArray;
import org.json.JSONObject;

/** the notebooks you have open, as tabs at the top (the iPad's NotebookTabs): tap to switch, the one you're in to
 *  rename it, x to close, hold and drag to put them in another order, + for the library. Few tabs share the width;
 *  many keep a readable width and scroll sideways. */
@SuppressLint("ViewConstructor")
final class NotebookTabs extends HorizontalScrollView {
    private final EditorScreen s;
    private final Ui ui;
    private final LinearLayout row;
    private View on;
    private boolean revealed;

    NotebookTabs(EditorScreen s) {
        super(s.getContext());
        this.s = s;
        ui = s.ui;
        setHorizontalScrollBarEnabled(false);
        setHorizontalFadingEdgeEnabled(true);
        setFadingEdgeLength(ui.px(16));
        row = ui.row();
        addView(row);
        for (int i = 0; i < s.cfg.openDocs.length(); i++) row.addView(tab(s.cfg.openDocs.optJSONObject(i), i), ui.m(ui.size(150, 40), 0, 0, 4, 0));
        View plus = ui.icon("plus", "Open another notebook", 16, ui.ink, () -> s.close("back"));
        plus.setBackground(ui.ripple(ui.round(ui.panel, 16, true), 16));
        row.addView(plus, ui.size(36, 36));
    }

    private View tab(JSONObject o, int at) {
        String id = o.optString("id");
        boolean me = id.equals(s.cfg.docId);
        String title = me ? s.cfg.title : o.optString("title");
        LinearLayout b = ui.row();
        // the bars' own colours (Paper, or what was chosen for this tab)
        int fill = s.chrome.tabFill(me, id, at), ink = s.chrome.tabInk(me, id, at);
        b.setBackground(me ? ui.round(fill, 11, true) : ui.ripple(ui.round(fill, 11, false), 11));
        TextView t = ui.text(title, 14, ink);
        if (me) t.setTypeface(Ui.MEDIUM);
        t.setSingleLine(true);
        t.setEllipsize(android.text.TextUtils.TruncateAt.END);
        t.setGravity(Gravity.CENTER_VERTICAL);
        t.setPadding(ui.px(12), 0, 0, 0);
        t.setContentDescription(me ? "Rename " + title : "Open " + title);
        b.addView(t, new LinearLayout.LayoutParams(0, ui.px(40), 1));
        b.addView(ui.icon("x", "Close " + title, 13, ink, () -> closeTab(id)), ui.size(32, 40));
        b.setTag(id);
        hold(t, b, () -> { if (me) s.rename(); else s.close("open:" + id); });
        if (me) on = b;
        return b;
    }

    /** a tap does its thing; a hold picks the tab up and the finger moves it along the bar */
    @SuppressLint("ClickableViewAccessibility")
    private void hold(View t, View tab, Runnable tap) {
        boolean[] dragging = {false};
        GestureDetector g = new GestureDetector(getContext(), new GestureDetector.SimpleOnGestureListener() {
            @Override public void onLongPress(MotionEvent e) {
                dragging[0] = true;
                tab.performHapticFeedback(HapticFeedbackConstants.LONG_PRESS);
                tab.animate().scaleX(1.05f).scaleY(1.05f).alpha(0.85f).setDuration(120).start();
                requestDisallowInterceptTouchEvent(true);
            }
        });
        t.setOnClickListener(v -> tap.run());
        t.setOnTouchListener((v, e) -> {
            g.onTouchEvent(e);
            int a = e.getActionMasked();
            if (!dragging[0]) return false;
            if (a == MotionEvent.ACTION_MOVE) {
                int[] at = new int[2];
                row.getLocationOnScreen(at);
                move(tab, e.getRawX() - at[0]);
            } else if (a == MotionEvent.ACTION_UP || a == MotionEvent.ACTION_CANCEL) {
                dragging[0] = false;
                tab.animate().scaleX(1).scaleY(1).alpha(1).setDuration(120).start();
                v.setPressed(false);
                keepOrder();
            }
            return true;
        });
    }

    private void move(View tab, float x) {
        int cur = row.indexOfChild(tab);
        for (int i = 0; i < row.getChildCount(); i++) {
            View c = row.getChildAt(i);
            if (c == tab || c.getTag() == null || x < c.getLeft() || x > c.getRight()) continue;
            row.removeViewAt(cur);
            row.addView(tab, i);
            return;
        }
    }

    private void keepOrder() {
        JSONArray ids = new JSONArray(), list = new JSONArray();
        boolean changed = false;
        for (int i = 0; i < row.getChildCount(); i++) {
            Object id = row.getChildAt(i).getTag();
            if (id == null) continue;
            for (int k = 0; k < s.cfg.openDocs.length(); k++) {
                JSONObject o = s.cfg.openDocs.optJSONObject(k);
                if (!o.optString("id").equals(id)) continue;
                changed |= k != list.length();
                list.put(o);
                ids.put(id);
            }
        }
        if (!changed) return;
        s.cfg.openDocs = list;
        s.cmd("order-open-docs", "ids", ids);
    }

    private void closeTab(String id) {
        JSONArray rest = new JSONArray();
        int at = 0;
        for (int k = 0; k < s.cfg.openDocs.length(); k++) {
            JSONObject o = s.cfg.openDocs.optJSONObject(k);
            if (o.optString("id").equals(id)) at = k; else rest.put(o);
        }
        s.cmd("close-open-doc", "id", id);
        s.cfg.openDocs = rest;
        // closing the notebook you're in: the next tab opens (or the library)
        if (id.equals(s.cfg.docId)) s.close(rest.length() == 0 ? "back" : "open:" + rest.optJSONObject(Math.min(at, rest.length() - 1)).optString("id"));
        else s.buildTop();
    }

    @Override
    protected void onMeasure(int w, int h) {
        int n = row.getChildCount() - 1;
        if (n > 0 && MeasureSpec.getMode(w) != MeasureSpec.UNSPECIFIED) {
            int avail = MeasureSpec.getSize(w) - ui.px(36) - ui.px(4) * n;
            int each = Math.max(ui.px(ui.phone() ? 130 : 150), Math.min(avail / n, ui.px(360)));
            for (int i = 0; i < n; i++) row.getChildAt(i).getLayoutParams().width = each;
        }
        super.onMeasure(w, h);
    }

    @Override
    protected void onLayout(boolean changed, int l, int t, int r, int b) {
        super.onLayout(changed, l, t, r, b);
        // the open notebook's tab in view
        if (!revealed && on != null) { revealed = true; scrollTo(Math.max(0, on.getLeft() - ui.px(24)), 0); }
    }
}
