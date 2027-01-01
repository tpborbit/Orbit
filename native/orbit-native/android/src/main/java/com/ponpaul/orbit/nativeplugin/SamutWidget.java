package com.ponpaul.orbit.nativeplugin;

import android.appwidget.AppWidgetManager;
import android.appwidget.AppWidgetProvider;
import android.content.Context;
import android.os.Bundle;

/** The Home screen widgets, one provider each (what they look like: OrbitWidgets). */
public abstract class SamutWidget extends AppWidgetProvider {
    abstract String kind();

    @Override
    public void onUpdate(Context c, AppWidgetManager m, int[] ids) {
        for (int id : ids) OrbitWidgets.update(c, m, id, kind());
    }

    @Override
    public void onAppWidgetOptionsChanged(Context c, AppWidgetManager m, int id, Bundle options) {
        OrbitWidgets.update(c, m, id, kind());
    }

    public static class Today extends SamutWidget { String kind() { return "today"; } }
    public static class Plan extends SamutWidget { String kind() { return "plan"; } }
    public static class Exam extends SamutWidget { String kind() { return "exam"; } }
    public static class Cards extends SamutWidget { String kind() { return "cards"; } }
    public static class Continue extends SamutWidget { String kind() { return "continue"; } }
    public static class Focus extends SamutWidget { String kind() { return "focus"; } }
    public static class Week extends SamutWidget { String kind() { return "week"; } }
}
