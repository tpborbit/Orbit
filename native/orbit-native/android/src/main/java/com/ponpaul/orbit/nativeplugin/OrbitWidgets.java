package com.ponpaul.orbit.nativeplugin;

import android.app.PendingIntent;
import android.appwidget.AppWidgetManager;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.res.Configuration;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.RectF;
import android.graphics.drawable.Icon;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.SystemClock;
import android.view.View;
import android.widget.RemoteViews;

import org.json.JSONArray;
import org.json.JSONObject;

import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Date;
import java.util.List;
import java.util.Locale;

/** Draws the seven widgets (the iPad's Widgets/WidgetViews.swift): a Paper page with its folder tab, or a plain page in
 *  the other styles, light and dark. As many rows as fit the widget's size. */
final class OrbitWidgets {
    private OrbitWidgets() {}

    static final String[] KINDS = {"today", "plan", "exam", "cards", "continue", "focus", "week"};

    static Class<?> provider(String kind) {
        switch (kind) {
            case "today": return SamutWidget.Today.class;
            case "plan": return SamutWidget.Plan.class;
            case "exam": return SamutWidget.Exam.class;
            case "cards": return SamutWidget.Cards.class;
            case "continue": return SamutWidget.Continue.class;
            case "focus": return SamutWidget.Focus.class;
            default: return SamutWidget.Week.class;
        }
    }

    /** draw every widget there is again */
    static void updateAll(Context c) {
        AppWidgetManager m = AppWidgetManager.getInstance(c);
        if (m == null) return;
        for (String k : KINDS) {
            int[] ids = m.getAppWidgetIds(new ComponentName(c, provider(k)));
            if (ids != null) for (int id : ids) update(c, m, id, k);
        }
    }

    static void update(Context c, AppWidgetManager m, int id, String kind) {
        Bundle o = m.getAppWidgetOptions(id);
        int w = o == null ? 0 : o.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH), h = o == null ? 0 : o.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT);
        m.updateAppWidget(id, draw(c, kind, w > 0 ? w : 250, h > 0 ? h : 250, System.currentTimeMillis()));
    }

    static RemoteViews draw(Context c, String kind, int wDp, int hDp, long now) {
        return new Page(c, kind, wDp, hDp, now).draw();
    }

    static PendingIntent open(Context c, String place, String id) {
        Intent i = c.getPackageManager().getLaunchIntentForPackage(c.getPackageName());
        if (i == null) i = new Intent().setPackage(c.getPackageName());
        i.setAction("samut.widget.OPEN").setData(Uri.parse("samut-widget://open/" + place + "/" + Uri.encode(id))).putExtra("samutWidget", place).putExtra("samutWidgetId", id)
            .setFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_SINGLE_TOP);
        return PendingIntent.getActivity(c, 0, i, PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT);
    }

    static PendingIntent act(Context c, String what, String arg, int n) {
        Intent i = new Intent(c, OrbitWidgetAct.class).setData(Uri.parse("samut-widget://act/" + what + "/" + Uri.encode(arg) + "/" + n))
            .putExtra("what", what).putExtra("arg", arg).putExtra("n", n);
        return PendingIntent.getBroadcast(c, 0, i, PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT);
    }

    /** one widget being drawn */
    private static final class Page {
        final Context c;
        final String kind, today;
        final int w, h;
        final boolean small, wide;
        final long now;
        final float density;
        final boolean night;
        JSONObject s;
        boolean paper = true, always;
        /** light, dark */
        int[] bg, ink, sub, line, soft, accent, onAccent, rose, roseInk;
        String[] tabs = {"#b9c7cb", "#4a3b30", "#c9b08a", "#e7c9cb", "#e0d8cb"};
        final RemoteViews root;
        /** dp of room left for rows */
        int room;

        Page(Context c, String kind, int w, int h, long now) {
            this.c = c;
            this.kind = kind;
            this.w = w;
            this.h = h;
            this.now = now;
            small = w < 230;
            wide = w >= 450;
            today = OrbitWidgetStore.day(now);
            density = c.getResources().getDisplayMetrics().density;
            night = (c.getResources().getConfiguration().uiMode & Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES;
            s = OrbitWidgetStore.read(c, now);
            look();
            root = new RemoteViews(c.getPackageName(), R.layout.samut_w_root);
            room = h - 40;
        }

        private static int[] pair(String light, String dark) {
            return new int[] {Color.parseColor(light), Color.parseColor(dark)};
        }

        private static int parse(String hex, int or) {
            try {
                return Color.parseColor(hex);
            } catch (RuntimeException e) {
                return or;
            }
        }

        private static boolean isLight(int c) {
            return 0.299 * Color.red(c) + 0.587 * Color.green(c) + 0.114 * Color.blue(c) > 0.56 * 255;
        }

        private void look() {
            JSONObject l = s == null ? null : s.optJSONObject("look");
            String a = "#a85636", d = "#d9805c";
            if (l != null) {
                paper = l.optBoolean("paper", true);
                always = l.optBoolean("night");
                a = l.optString("accent", a);
                d = l.optString("accentDark", d);
                JSONArray t = l.optJSONArray("tabs");
                for (int i = 0; t != null && i < Math.min(tabs.length, t.length()); i++) tabs[i] = t.optString(i, tabs[i]);
            }
            bg = paper ? pair("#faf8f4", "#212020") : pair("#ffffff", "#1c1c1e");
            ink = paper ? pair("#2b211b", "#f1ede7") : pair("#1d1d1f", "#f2f2f4");
            sub = paper ? pair("#6f635a", "#a69d94") : pair("#6a6a70", "#a1a1a8");
            line = paper ? pair("#d9d2c7", "#45403b") : pair("#d6d6db", "#434347");
            soft = paper ? pair("#efebe3", "#302d2b") : pair("#eeeef1", "#2d2d30");
            accent = new int[] {parse(a, 0xffa85636), parse(d, 0xffd9805c)};
            onAccent = new int[] {isLight(accent[0]) ? 0xff211a16 : Color.WHITE, isLight(accent[1]) ? 0xff211a16 : Color.WHITE};
            rose = pair("#f6dedb", "#4a2a28");
            roseInk = pair("#96342b", "#f0a79c");
            if (always) {
                bg = pair("#0f0f12", "#0f0f12");
                for (int[] x : new int[][] {ink, sub, line, soft, accent, onAccent, rose, roseInk}) x[0] = x[1];
            }
        }

        // ---- painting

        private void paint(RemoteViews v, int id, String method, int[] c2) {
            if (Build.VERSION.SDK_INT >= 31) v.setColorInt(id, method, c2[0], c2[1]);
            else v.setInt(id, method, c2[night ? 1 : 0]);
        }

        private void text(RemoteViews v, int id, CharSequence words, int[] colour) {
            v.setTextViewText(id, words);
            paint(v, id, "setTextColor", colour);
            v.setViewVisibility(id, words.length() == 0 ? View.GONE : View.VISIBLE);
        }

        private void fill(RemoteViews v, int id, int[] colour) {
            paint(v, id, "setColorFilter", colour);
        }

        private interface Drawing {
            void draw(Canvas canvas, boolean dark);
        }

        private void picture(RemoteViews v, int id, int wPx, int hPx, Drawing d) {
            Bitmap[] b = new Bitmap[2];
            for (int i = 0; i < 2; i++) {
                b[i] = Bitmap.createBitmap(Math.max(1, wPx), Math.max(1, hPx), Bitmap.Config.ARGB_8888);
                d.draw(new Canvas(b[i]), i == 1 || always);
            }
            if (Build.VERSION.SDK_INT >= 31) v.setIcon(id, "setImageIcon", Icon.createWithBitmap(b[0]), Icon.createWithBitmap(b[1]));
            else v.setImageViewBitmap(id, b[night ? 1 : 0]);
        }

        private int dp(float v) {
            return Math.round(v * density);
        }

        private void ring(RemoteViews v, int id, int size, float part, float width) {
            picture(v, id, dp(size), dp(size), (cv, dark) -> {
                Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
                p.setStyle(Paint.Style.STROKE);
                p.setStrokeWidth(dp(width));
                p.setStrokeCap(Paint.Cap.ROUND);
                RectF r = new RectF(dp(width), dp(width), dp(size) - dp(width), dp(size) - dp(width));
                p.setColor(soft[dark ? 1 : 0]);
                cv.drawArc(r, 0, 360, false, p);
                p.setColor(accent[dark ? 1 : 0]);
                if (part > 0.001f) cv.drawArc(r, -90, 360 * Math.min(1, part), false, p);
            });
        }

        /** columns with their number over them and their day under */
        private void bars(RemoteViews into, double[] values, String[] under, boolean numbers, int lit, int height) {
            RemoteViews v = new RemoteViews(c.getPackageName(), R.layout.samut_w_picture);
            int width = Math.max(100, (wide ? w / 2 : w) - 28);
            picture(v, R.id.w_picture, dp(width), dp(height), (cv, dark) -> {
                int m = dark ? 1 : 0;
                Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
                p.setTextAlign(Paint.Align.CENTER);
                p.setTextSize(dp(10));
                double most = 1;
                for (double x : values) most = Math.max(most, x);
                float step = dp(width) / (float) values.length, bottom = dp(height) - dp(14), top = dp(numbers ? 14 : 4);
                for (int i = 0; i < values.length; i++) {
                    float cx = step * i + step / 2, bh = Math.max(dp(2), (float) (values[i] / most) * (bottom - top));
                    p.setColor(i == lit ? accent[m] : soft[m]);
                    cv.drawRoundRect(cx - step * 0.33f, bottom - bh, cx + step * 0.33f, bottom, dp(3), dp(3), p);
                    p.setColor(sub[m]);
                    cv.drawText(under[i], cx, dp(height) - dp(2), p);
                    if (numbers) cv.drawText(String.valueOf(Math.round(values[i])), cx, bottom - bh - dp(3), p);
                }
            });
            into.addView(R.id.w_body, v);
        }

        // ---- the pieces

        private RemoteViews piece(int layout) {
            return new RemoteViews(c.getPackageName(), layout);
        }

        /** takes `need` dp of the room left; false when it doesn't fit */
        private boolean fits(int need) {
            if (room < need) return false;
            room -= need;
            return true;
        }

        private void head(RemoteViews into, int where, String left, String right) {
            RemoteViews v = piece(R.layout.samut_w_head);
            text(v, R.id.w_a, left.toUpperCase(Locale.getDefault()), sub);
            text(v, R.id.w_b, right.toUpperCase(Locale.getDefault()), sub);
            fill(v, R.id.w_rule, line);
            into.addView(where, v);
        }

        private void words(RemoteViews into, int where, String a, int[] colour) {
            RemoteViews v = piece(R.layout.samut_w_text);
            text(v, R.id.w_a, a, colour);
            into.addView(where, v);
        }

        private RemoteViews task(JSONObject t, String note) {
            RemoteViews v = piece(R.layout.samut_w_task);
            boolean done = t.optBoolean("done");
            v.setImageViewResource(R.id.w_tick, done ? R.drawable.samut_w_tick : R.drawable.samut_w_circle);
            fill(v, R.id.w_tick, done ? accent : sub);
            String title = t.optString("title");
            android.text.SpannableString shown = new android.text.SpannableString(title);
            if (done) shown.setSpan(new android.text.style.StrikethroughSpan(), 0, shown.length(), 0);
            text(v, R.id.w_a, shown, done ? sub : ink);
            text(v, R.id.w_b, note, sub);
            v.setContentDescription(R.id.w_tickbox, done ? title + ", done" : "Tick off " + title);
            v.setOnClickPendingIntent(R.id.w_tickbox, act(c, "tick", t.optString("id"), done ? 0 : 1));
            v.setOnClickPendingIntent(R.id.w_row, open(c, "tasks", ""));
            return v;
        }

        /** tasks into `where` while they fit; returns how many */
        private int taskRows(RemoteViews into, int where, List<JSONObject> list, int most) {
            int n = 0;
            for (JSONObject t : list) {
                if (n >= most) break;
                String due = t.optString("due"), time = t.optString("time");
                String note = !due.isEmpty() && due.compareTo(today) < 0 && !t.optBoolean("done") ? "Late" : time;
                if (!fits(note.isEmpty() ? 34 : 38)) break;
                into.addView(where, task(t, note));
                n++;
            }
            return n;
        }

        private RemoteViews event(JSONObject e) {
            RemoteViews v = piece(R.layout.samut_w_event);
            long start = e.optLong("start"), end = e.optLong("end");
            text(v, R.id.w_time, e.optBoolean("allDay") ? "All day" : time(start), sub);
            paint(v, R.id.w_stripe, "setColorFilter", new int[] {parse(e.optString("color"), 0xff8e8e93), parse(e.optString("color"), 0xff8e8e93)});
            text(v, R.id.w_a, e.optString("title"), ink);
            long m = (end - start) / 60_000;
            String length = e.optBoolean("allDay") || m <= 0 ? "" : m % 60 == 0 ? (m / 60) + " h" : OrbitWidgetStore.minutes(m);
            String place = e.optString("place");
            text(v, R.id.w_b, place.isEmpty() ? length : length.isEmpty() ? place : place + " · " + length, sub);
            v.setOnClickPendingIntent(R.id.w_row, open(c, "today", ""));
            return v;
        }

        private RemoteViews row(String a, String b, String right, PendingIntent tap) {
            RemoteViews v = piece(R.layout.samut_w_line);
            text(v, R.id.w_a, a, ink);
            text(v, R.id.w_b, b, sub);
            text(v, R.id.w_c, right, sub);
            if (tap != null) v.setOnClickPendingIntent(R.id.w_row, tap);
            return v;
        }

        private static final class Button {
            final String words;
            final PendingIntent tap;
            final boolean filled;

            Button(String words, PendingIntent tap, boolean filled) {
                this.words = words;
                this.tap = tap;
                this.filled = filled;
            }
        }

        private void buttons(RemoteViews into, int where, Button... list) {
            RemoteViews v = piece(R.layout.samut_w_buttons);
            int[][] ids = {{R.id.w_one, R.id.w_one_bg, R.id.w_one_text}, {R.id.w_two, R.id.w_two_bg, R.id.w_two_text}, {R.id.w_three, R.id.w_three_bg, R.id.w_three_text}};
            for (int i = 0; i < 3; i++) {
                Button b = i < list.length ? list[i] : null;
                v.setViewVisibility(ids[i][0], b == null ? View.GONE : View.VISIBLE);
                if (b == null) continue;
                fill(v, ids[i][1], b.filled ? accent : soft);
                text(v, ids[i][2], b.words, b.filled ? onAccent : ink);
                v.setOnClickPendingIntent(ids[i][0], b.tap);
            }
            into.addView(where, v);
        }

        private void big(RemoteViews into, String a, String b, String note, Float ring, String inRing) {
            RemoteViews v = piece(R.layout.samut_w_big);
            text(v, R.id.w_a, a, ink);
            text(v, R.id.w_b, b, ink);
            text(v, R.id.w_c, note, sub);
            v.setViewVisibility(R.id.w_ringbox, ring == null || w < 170 ? View.GONE : View.VISIBLE);
            if (ring != null) {
                ring(v, R.id.w_ring, 60, ring, 6);
                text(v, R.id.w_ringtext, inRing, ink);
            }
            into.addView(R.id.w_body, v);
        }

        // ---- the lists

        private static List<JSONObject> list(JSONObject s, String key) {
            List<JSONObject> out = new ArrayList<>();
            JSONArray a = s.optJSONArray(key);
            for (int i = 0; a != null && i < a.length(); i++) {
                JSONObject o = a.optJSONObject(i);
                if (o != null) out.add(o);
            }
            return out;
        }

        /** due today or late, and what was ticked off today (Today's rule) */
        private List<JSONObject> plan() {
            List<JSONObject> out = new ArrayList<>();
            for (JSONObject t : list(s, "tasks")) {
                String due = t.optString("due");
                if (t.optBoolean("done") ? t.optString("doneDay").equals(today) || due.equals(today) : !due.isEmpty() && due.compareTo(today) <= 0) out.add(t);
            }
            out.sort((a, b) -> key(a).compareTo(key(b)));
            return out;
        }

        private static String key(JSONObject t) {
            String time = t.optString("time");
            return (t.optBoolean("done") ? "1" : "0") + " " + (time.isEmpty() ? "~" : time) + " " + t.optString("due");
        }

        /** what is still to come today (the one going on too) */
        private List<JSONObject> next() {
            List<JSONObject> out = new ArrayList<>();
            for (JSONObject e : list(s, "events"))
                if (!e.optBoolean("allDay") && e.optLong("end") > now && OrbitWidgetStore.day(e.optLong("start")).compareTo(today) <= 0) out.add(e);
            return out;
        }

        private List<JSONObject> exams() {
            List<JSONObject> out = new ArrayList<>();
            for (JSONObject e : list(s, "exams")) if (e.optString("due").compareTo(today) >= 0) out.add(e);
            out.sort((a, b) -> a.optString("due").compareTo(b.optString("due")));
            return out;
        }

        private List<JSONObject> study(JSONObject exam) {
            List<JSONObject> mine = new ArrayList<>(), current = new ArrayList<>();
            for (JSONObject t : list(s, "tasks"))
                if (t.optString("exam").equals(exam.optString("id")) && (!t.optBoolean("done") || t.optString("doneDay").equals(today))) mine.add(t);
            mine.sort((a, b) -> ((a.optBoolean("done") ? "1" : "0") + a.optString("due")).compareTo((b.optBoolean("done") ? "1" : "0") + b.optString("due")));
            for (JSONObject t : mine) if (t.optBoolean("done") || t.optString("due").compareTo(today) <= 0) current.add(t);
            return current.isEmpty() ? mine : current;
        }

        private int[] cardsAhead() {
            JSONArray week = s.optJSONArray("week");
            int gone = Math.max(0, OrbitWidgetStore.between(s.optString("day", today), today));
            int len = week == null ? 0 : week.length();
            int due = 0;
            for (int i = 0; i <= gone && i < len; i++) due += week.optInt(i);
            int[] out = new int[Math.max(1, len - gone)];
            out[0] = due;
            for (int i = 1; i < out.length; i++) out[i] = week.optInt(gone + i);
            return out;
        }

        private static String time(long ms) {
            return new SimpleDateFormat("HH:mm", Locale.US).format(new Date(ms));
        }

        private static String date(String key, String pattern) {
            return new SimpleDateFormat(pattern, Locale.getDefault()).format(OrbitWidgetStore.calendar(key).getTime());
        }

        /** M T W: the day's first letter */
        private static String letter(String key) {
            String d = date(key, "EEE");
            return d.isEmpty() ? "" : d.substring(0, d.offsetByCodePoints(0, 1));
        }

        private static String days(int n) {
            return n == 0 ? "today" : n == 1 ? "tomorrow" : "in " + n + " days";
        }

        private static String plural(int n, String one) {
            return n + " " + one + (n == 1 ? "" : "s");
        }

        // ---- the widgets

        RemoteViews draw() {
            String[] name = {"Today", "Plan", "Exam", "Cards", "Continue", "Focus", "Insights"};
            int[] tabOf = {0, 2, 3, 1, 4, 4, 4};
            int k = java.util.Arrays.asList(KINDS).indexOf(kind);
            int[] tab = {parse(tabs[tabOf[k]], 0xffe0d8cb), parse(tabs[tabOf[k]], 0xffe0d8cb)};
            if (!paper) tab = new int[] {(accent[0] & 0xffffff) | 0x29000000, (accent[1] & 0xffffff) | 0x29000000};
            fill(root, R.id.w_bg, bg);
            fill(root, R.id.w_tab_bg, tab);
            text(root, R.id.w_tab, name[k].toUpperCase(Locale.US), paper ? new int[] {isLight(tab[0]) ? 0xff2b211b : Color.WHITE, isLight(tab[1]) ? 0xff2b211b : Color.WHITE} : ink);
            root.removeAllViews(R.id.w_body);
            if (s == null) {
                words(root, R.id.w_body, "Open Samut", ink);
                words(root, R.id.w_body, "Open it once and this widget fills in.", sub);
                root.setOnClickPendingIntent(android.R.id.background, open(c, "today", ""));
                return root;
            }
            String place;
            switch (kind) {
                case "today": place = "today"; today(); break;
                case "plan": place = "tasks"; plan(root); break;
                case "exam": place = exam(); break;
                case "cards": place = "cards"; cards(); break;
                case "continue": place = continued(); break;
                case "focus": place = "focus"; focus(); break;
                default: place = "week"; week(); break;
            }
            String id = "";
            if (place.equals("last")) {
                List<JSONObject> docs = list(s, "docs");
                id = docs.isEmpty() ? "" : docs.get(0).optString("id");
                if (id.isEmpty()) place = "notebooks";
            }
            root.setOnClickPendingIntent(android.R.id.background, open(c, place, id));
            return root;
        }

        private void title() {
            RemoteViews v = piece(R.layout.samut_w_title);
            text(v, R.id.w_a, date(today, small ? "EEE d MMM" : "EEEE d MMMM").toUpperCase(Locale.getDefault()), sub);
            text(v, R.id.w_serif, paper ? "Today" : "", ink);
            text(v, R.id.w_plain, paper ? "" : "Today", ink);
            List<JSONObject> exams = exams();
            boolean pill = !exams.isEmpty() && !small;
            v.setViewVisibility(R.id.w_pill, pill ? View.VISIBLE : View.GONE);
            if (pill) {
                JSONObject e = exams.get(0);
                fill(v, R.id.w_pill_bg, rose);
                text(v, R.id.w_pill_text, e.optString("title") + " " + days(OrbitWidgetStore.between(today, e.optString("due"))), roseInk);
                v.setOnClickPendingIntent(R.id.w_pill, open(c, "exam", e.optString("id")));
            }
            root.addView(R.id.w_body, v);
            room -= 46;
        }

        private void today() {
            title();
            List<JSONObject> plan = plan(), next = next();
            int done = 0;
            for (JSONObject t : plan) if (t.optBoolean("done")) done++;
            String count = plan.isEmpty() ? "" : done + " / " + plan.size();
            if (small) {
                head(root, R.id.w_body, "Plan", count);
                room -= 24;
                List<JSONObject> open = new ArrayList<>();
                for (JSONObject t : plan) if (!t.optBoolean("done")) open.add(t);
                if (open.isEmpty()) words(root, R.id.w_body, plan.isEmpty() ? "Nothing planned" : "All done today", sub);
                else taskRows(root, R.id.w_body, open, 3);
                return;
            }
            // room for the next class under the plan
            int keep = next.isEmpty() ? 0 : Math.min(next.size(), room > 190 ? 2 : 1) * 36 + 24;
            // (a task comes before the next class)
            if (keep > room - 24 - 38) keep = 0;
            head(root, R.id.w_body, "Plan", count);
            room -= 24 + keep;
            int shown = taskRows(root, R.id.w_body, plan, 8);
            if (plan.isEmpty()) words(root, R.id.w_body, "Nothing planned for today", sub);
            else if (shown < plan.size() && fits(20)) words(root, R.id.w_body, "+ " + (plan.size() - shown) + " more", sub);
            room += keep;
            if (!next.isEmpty() && fits(24 + 36)) {
                head(root, R.id.w_body, "Next", "");
                root.addView(R.id.w_body, event(next.get(0)));
                if (next.size() > 1 && fits(36)) root.addView(R.id.w_body, event(next.get(1)));
            }
        }

        private void plan(RemoteViews into) {
            List<JSONObject> plan = plan();
            int done = 0;
            for (JSONObject t : plan) if (t.optBoolean("done")) done++;
            head(into, R.id.w_body, "Today", plan.isEmpty() ? "" : done + " / " + plan.size());
            boolean add = !small && room >= 150;
            room -= 24 + (add ? 42 : 0);
            if (plan.isEmpty()) words(into, R.id.w_body, "Nothing planned for today", sub);
            int shown = taskRows(into, R.id.w_body, plan, 12);
            if (shown < plan.size() && fits(20)) words(into, R.id.w_body, "+ " + (plan.size() - shown) + " more", sub);
            if (add) {
                into.addView(R.id.w_body, piece(R.layout.samut_w_space));
                buttons(into, R.id.w_body, new Button("Add a task", open(c, "addtask", ""), false));
            }
        }

        private String exam() {
            List<JSONObject> exams = exams();
            if (exams.isEmpty()) {
                words(root, R.id.w_body, "No exam set", ink);
                words(root, R.id.w_body, "Add one to see the days left and a study plan.", sub);
                root.addView(R.id.w_body, piece(R.layout.samut_w_space));
                buttons(root, R.id.w_body, new Button("Add exam", open(c, "addexam", ""), true));
                return "addexam";
            }
            JSONObject e = exams.get(0);
            int n = OrbitWidgetStore.between(today, e.optString("due"));
            int planned = e.optInt("planned"), studied = e.optInt("studied");
            String when = date(e.optString("due"), "EEE d MMM") + (e.optString("time").isEmpty() ? "" : " · " + e.optString("time"));
            big(root, n == 0 ? "Today" : n + (n == 1 ? " day" : " days"), e.optString("title"), when,
                planned > 0 && !small ? (float) studied / planned : null, studied + "/" + planned);
            room -= 76;
            List<JSONObject> study = study(e);
            boolean plan = study.isEmpty() && planned == 0;
            if (!study.isEmpty() && fits(24 + 34)) {
                head(root, R.id.w_body, "To study", "");
                room += 34;
                taskRows(root, R.id.w_body, study, small ? 2 : 5);
            }
            if (exams.size() > 1 && !small && fits(24 + 36)) {
                head(root, R.id.w_body, "After that", "");
                room += 36;
                for (int i = 1; i < exams.size() && i < 3 && fits(36); i++) {
                    JSONObject x = exams.get(i);
                    root.addView(R.id.w_body, row(x.optString("title"), date(x.optString("due"), "EEE d MMM"), OrbitWidgetStore.between(today, x.optString("due")) + " days", open(c, "exam", x.optString("id"))));
                }
            }
            if (plan && fits(42)) {
                root.addView(R.id.w_body, piece(R.layout.samut_w_space));
                buttons(root, R.id.w_body, new Button("Plan study", open(c, "planexam", e.optString("id")), true));
            }
            return "exam";
        }

        private void cards() {
            int[] ahead = cardsAhead();
            int due = ahead[0], done = s.optString("day").equals(today) ? s.optInt("cardsDone") : 0;
            if (!s.optBoolean("hasCards")) {
                words(root, R.id.w_body, "No flashcards yet", ink);
                words(root, R.id.w_body, "Make a deck on Today in Samut.", sub);
                return;
            }
            float part = due + done == 0 ? 0 : (float) done / (due + done);
            big(root, String.valueOf(due), due == 1 ? "card today" : "cards today", due == 0 && done > 0 ? "All done for today" : "",
                small ? null : part, Math.round(part * 100) + "%");
            room -= 66;
            Button study = new Button("Study now", open(c, "cards", ""), true);
            boolean button = due > 0 && fits(42);
            List<JSONObject> decks = list(s, "decks");
            if (!small && !decks.isEmpty() && fits(24 + 30)) {
                head(root, R.id.w_body, "Decks", "");
                room += 30;
                int keep = ahead.length > 1 && room > 150 ? 100 : 0;
                room -= keep;
                for (int i = 0; i < decks.size() && i < 3 && fits(30); i++)
                    root.addView(R.id.w_body, row(decks.get(i).optString("name"), "", String.valueOf(decks.get(i).optInt("due")), null));
                room += keep;
            }
            if (!small && ahead.length > 1 && fits(100)) {
                head(root, R.id.w_body, "Next " + ahead.length + " days", "");
                double[] v = new double[ahead.length];
                String[] under = new String[ahead.length];
                for (int i = 0; i < ahead.length; i++) {
                    v[i] = ahead[i];
                    under[i] = letter(OrbitWidgetStore.add(today, i));
                }
                bars(root, v, under, true, 0, 70);
            }
            if (button) {
                root.addView(R.id.w_body, piece(R.layout.samut_w_space));
                buttons(root, R.id.w_body, study);
            }
        }

        private String continued() {
            List<JSONObject> docs = list(s, "docs");
            Button quick = new Button("QUICK NOTE +", open(c, "quicknote", ""), false);
            if (docs.isEmpty()) {
                words(root, R.id.w_body, "No notebooks yet", ink);
                words(root, R.id.w_body, "Your latest page shows here.", sub);
                root.addView(R.id.w_body, piece(R.layout.samut_w_space));
                buttons(root, R.id.w_body, quick);
                return "notebooks";
            }
            boolean button = room >= 100;
            if (button) room -= 42;
            int n = 0;
            for (JSONObject d : docs) {
                if (!fits(40)) break;
                if (n == 1 && small) break;
                root.addView(R.id.w_body, row(d.optString("title").isEmpty() ? "Untitled" : d.optString("title"), "Page " + d.optInt("page") + " of " + d.optInt("pages"), "", open(c, "last", d.optString("id"))));
                n++;
            }
            if (button) {
                root.addView(R.id.w_body, piece(R.layout.samut_w_space));
                buttons(root, R.id.w_body, quick);
            }
            return "last";
        }

        private void focus() {
            JSONObject f = s.optJSONObject("focus");
            if (f == null) return;
            String status = f.optString("status");
            boolean idle = status.equals("idle"), running = status.equals("running");
            int mine = f.optInt("minutes", 25);
            int[] lengths = OrbitWidgetStore.lengths(mine);
            int picked = OrbitWidgetStore.prefs(c).getInt("picked", mine);
            int length = mine;
            for (int l : lengths) if (l == picked) length = picked;
            long left = idle ? length * 60_000L : OrbitWidgetStore.left(f, now);
            boolean open = f.optBoolean("noLimit");
            RemoteViews v = piece(R.layout.samut_w_timer);
            float part = idle || open ? 0 : (float) OrbitWidgetStore.elapsed(f, now) / Math.max(1, f.optLong("planned"));
            ring(v, R.id.w_ring, 140, part, 9);
            v.setViewVisibility(R.id.w_clock, running ? View.VISIBLE : View.GONE);
            v.setViewVisibility(R.id.w_still, running ? View.GONE : View.VISIBLE);
            if (running) {
                // the phone counts by itself from here
                long base = SystemClock.elapsedRealtime() + (open ? -OrbitWidgetStore.elapsed(f, now) : OrbitWidgetStore.ends(f) - now);
                v.setChronometerCountDown(R.id.w_clock, !open);
                v.setChronometer(R.id.w_clock, base, null, true);
                paint(v, R.id.w_clock, "setTextColor", ink);
            } else {
                long sec = (long) Math.ceil((open && !idle ? OrbitWidgetStore.elapsed(f, now) : left) / 1000.0);
                text(v, R.id.w_still, String.format(Locale.US, "%02d:%02d", sec / 60, sec % 60), ink);
            }
            String mode = f.optString("mode").equals("focus") ? "Focus" : "Break";
            String note = f.optString("note");
            text(v, R.id.w_a, idle ? "Focus" : status.equals("paused") ? "Paused" : note.isEmpty() ? mode : note, sub);
            root.addView(R.id.w_body, v);
            if (idle) {
                // (a low one has room for the clock and Start only)
                if (!small && h >= 200) {
                    Button[] pick = new Button[3];
                    for (int i = 0; i < 3; i++) pick[i] = new Button(lengths[i] + " min", act(c, "pick", "", lengths[i]), lengths[i] == length);
                    buttons(root, R.id.w_body, pick);
                }
                buttons(root, R.id.w_body, new Button("Start focus", act(c, "start", "", length), true));
            } else {
                buttons(root, R.id.w_body, new Button(running ? "Pause" : "Resume", act(c, running ? "pause" : "resume", "", 0), false), new Button("Finish", act(c, "finish", "", 0), false));
            }
            room -= 160;
            JSONObject minutes = s.optJSONObject("minutes");
            List<JSONObject> sessions = new ArrayList<>();
            for (JSONObject x : list(s, "sessions")) if (x.optString("day").equals(today)) sessions.add(x);
            if (!small && !sessions.isEmpty() && fits(24 + 36)) {
                head(root, R.id.w_body, "Today", OrbitWidgetStore.minutes(minutes == null ? 0 : minutes.optDouble(today, 0)));
                room += 36;
                for (int i = 0; i < sessions.size() && i < 3 && fits(36); i++) {
                    JSONObject x = sessions.get(i);
                    root.addView(R.id.w_body, row(x.optString("title"), time(x.optLong("start")), OrbitWidgetStore.minutes(x.optDouble("minutes")), null));
                }
            }
        }

        private void week() {
            JSONObject m = s.optJSONObject("minutes");
            if (m == null) m = new JSONObject();
            String monday = OrbitWidgetStore.monday(today);
            int day = OrbitWidgetStore.between(monday, today);
            double[] v = new double[7];
            double total = 0, nowSum = 0, before = 0;
            for (int i = 0; i < 7; i++) {
                v[i] = m.optDouble(OrbitWidgetStore.add(monday, i), 0);
                total += v[i];
                if (i <= day) {
                    nowSum += v[i];
                    before += m.optDouble(OrbitWidgetStore.add(monday, i - 7), 0);
                }
            }
            int streak = OrbitWidgetStore.streak(s, today);
            head(root, R.id.w_body, "This week", streak > 0 ? streak + "-day streak" : "");
            double more = nowSum - before;
            String note = small || before == 0 && more == 0 ? "focused" : "focused, " + OrbitWidgetStore.minutes(Math.abs(more)) + (more >= 0 ? " more" : " less") + " than last week by now";
            big(root, OrbitWidgetStore.minutes(total), "", note, null, "");
            room -= 24 + 60;
            int height = Math.min(90, room);
            if (height >= 40) {
                String[] under = new String[7];
                for (int i = 0; i < 7; i++) under[i] = letter(OrbitWidgetStore.add(monday, i));
                bars(root, v, under, false, day, height);
                room -= height + 6;
            }
            List<JSONObject> subjects = list(s, "subjects");
            if (!small && s.optString("subjectsWeek").equals(monday) && !subjects.isEmpty() && fits(24 + 30)) {
                head(root, R.id.w_body, "By subject", "");
                room += 30;
                for (int i = 0; i < subjects.size() && fits(30); i++)
                    root.addView(R.id.w_body, row(subjects.get(i).optString("name"), "", OrbitWidgetStore.minutes(subjects.get(i).optDouble("minutes")), null));
            }
        }
    }
}
