package com.ponpaul.orbit.nativeplugin;

import static org.junit.Assert.*;
import static org.robolectric.Shadows.shadowOf;

import android.app.AlarmManager;
import android.app.NotificationManager;
import android.content.Context;

import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.RuntimeEnvironment;
import org.robolectric.annotation.Config;

@RunWith(RobolectricTestRunner.class)
@Config(sdk = 34)
public class RemindersTest {
    private static String item(String id, long at) {
        return "{\"id\":\"" + id + "\",\"at\":" + at + ",\"title\":\"Read\",\"body\":\"Due now\",\"path\":\"/tasks\"}";
    }

    @Test public void onlyWhatIsToComeIsSetAndAChangedListReplacesIt() {
        Context c = RuntimeEnvironment.getApplication();
        AlarmManager am = c.getSystemService(AlarmManager.class);
        long later = System.currentTimeMillis() + 3_600_000;
        Reminders.set(c, "[" + item("past", 1000) + "," + item("a", later) + "," + item("b", later + 1000) + "]");
        assertEquals(2, shadowOf(am).getScheduledAlarms().size());
        Reminders.set(c, "[" + item("b", later + 2000) + "]");
        assertEquals(1, shadowOf(am).getScheduledAlarms().size());
        Reminders.set(c, "[]");
        assertEquals(0, shadowOf(am).getScheduledAlarms().size());
    }

    @Test public void aReminderShowsAsANotification() {
        Context c = RuntimeEnvironment.getApplication();
        new ReminderReceiver().onReceive(c, new android.content.Intent(c, ReminderReceiver.class)
            .putExtra(Reminders.EXTRA_ID, "a").putExtra("title", "Read").putExtra("body", "Due now · 14:00"));
        assertEquals(1, shadowOf(c.getSystemService(NotificationManager.class)).size());
    }

    @Test public void sharedNamesStayInTheirFolder() {
        assertEquals("-..-etc-passwd", ShareOut.safeName("../../etc/passwd"));
        assertEquals("Samut file", ShareOut.safeName("..."));
        assertTrue(WebImport.webLink("https://web.goodnotes.com/s/x"));
        assertFalse(WebImport.webLink("file:///data/x"));
    }
}
