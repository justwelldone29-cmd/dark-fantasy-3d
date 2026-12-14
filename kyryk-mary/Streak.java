package com.kyrykmry.learn;

import android.app.AlarmManager;
import android.app.PendingIntent;
import android.content.BroadcastReceiver;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.webkit.JavascriptInterface;
import android.webkit.WebView;
import java.util.Calendar;
import java.util.Locale;
import java.text.SimpleDateFormat;

public final class Streak extends BroadcastReceiver {
    public static void attach(WebView view) {
        view.addJavascriptInterface(new Bridge(view.getContext().getApplicationContext()), "StreakIcon");
    }

    public static final class Bridge {
        private final Context app;
        Bridge(Context app) { this.app = app; }
        @JavascriptInterface public void update(String date) {
            if (date == null || !date.matches("[0-9]{4}-[0-9]{2}-[0-9]{2}|")) return;
            app.getSharedPreferences("series", 0).edit().putString("last", date).apply();
            refresh(app);
        }
    }

    @Override public void onReceive(Context context, Intent intent) { refresh(context); }

    private static void set(Context context, String name, boolean enabled) {
        PackageManager pm = context.getPackageManager();
        ComponentName alias = new ComponentName(context, context.getPackageName() + "." + name);
        int current = pm.getComponentEnabledSetting(alias);
        boolean active = current == PackageManager.COMPONENT_ENABLED_STATE_DEFAULT
            ? name.equals("Day") : current == PackageManager.COMPONENT_ENABLED_STATE_ENABLED;
        if (active != enabled) {
            pm.setComponentEnabledSetting(alias, enabled ? PackageManager.COMPONENT_ENABLED_STATE_ENABLED
                : PackageManager.COMPONENT_ENABLED_STATE_DISABLED, PackageManager.DONT_KILL_APP);
        }
    }

    private static synchronized void refresh(Context context) {
        String last = context.getSharedPreferences("series", 0).getString("last", "");
        Schedule plan = schedule(Calendar.getInstance(), last);
        set(context, plan.night ? "Night" : "Day", true);
        set(context, plan.night ? "Day" : "Night", false);
        AlarmManager alarms = (AlarmManager) context.getSystemService(Context.ALARM_SERVICE);
        PendingIntent tick = PendingIntent.getBroadcast(context, 1, new Intent(context, Streak.class),
                PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT);
        if (plan.next == 0) alarms.cancel(tick);
        else alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, plan.next, tick);
    }

    static final class Schedule {
        final boolean night;
        final long next;
        Schedule(boolean night, long next) { this.night = night; this.next = next; }
    }

    static Schedule schedule(Calendar now, String last) {
        SimpleDateFormat iso = new SimpleDateFormat("yyyy-MM-dd", Locale.US);
        iso.setTimeZone(now.getTimeZone());
        Calendar alarm = (Calendar) now.clone();
        alarm.add(Calendar.DATE,-1);
        boolean yesterday = last.equals(iso.format(alarm.getTime()));
        boolean today = last.equals(iso.format(now.getTime()));
        if (!today && !yesterday) return new Schedule(false,0);
        boolean night = yesterday && now.get(Calendar.HOUR_OF_DAY) >= 20;
        alarm.add(Calendar.DATE, (today || night) ? 2 : 1);
        alarm.set(Calendar.HOUR_OF_DAY, night ? 0 : 20);
        alarm.set(Calendar.MINUTE,0);
        alarm.set(Calendar.SECOND,0);
        alarm.set(Calendar.MILLISECOND,0);
        return new Schedule(night,alarm.getTimeInMillis());
    }
}
