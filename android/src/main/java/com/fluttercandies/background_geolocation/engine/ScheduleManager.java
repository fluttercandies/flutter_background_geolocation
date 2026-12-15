package com.fluttercandies.background_geolocation.engine;

import android.os.Handler;
import android.os.Looper;

import java.util.ArrayList;
import java.util.Calendar;
import java.util.List;
import java.util.Locale;
import java.util.regex.Pattern;

/**
 * Schedule parser & timer + Heartbeat service matching Schedule.java.
 */
public final class ScheduleManager {
    public interface ScheduleCallback {
        void onScheduleTransition(boolean shouldEnable, int trackingMode);
    }

    public static final class Rule {
        private static final Pattern DATE_PATTERN = Pattern.compile("\\d{4}-\\d{2}-\\d{2}.*");
        final List<Integer> days = new ArrayList<>();
        boolean isLiteralDate = false;
        int onYear, onMonth, onDay, offYear, offMonth, offDay;
        int onHour, onMinute, offHour, offMinute;
        int trackingMode = 1;

        public static Rule parse(String raw) {
            if (raw == null || raw.trim().isEmpty()) return null;
            String[] parts = raw.trim().split("\\s+");
            if (parts.length < 2) return null;
            Rule r = new Rule();
            String timeRange = parts[1];
            if (DATE_PATTERN.matcher(parts[0]).matches()) {
                r.isLiteralDate = true;
                String[] onT = parts[0].split("-");
                r.onYear = Integer.parseInt(onT[0]);
                r.onMonth = Integer.parseInt(onT[1]) - 1;
                r.onDay = Integer.parseInt(onT[2]);
                if (DATE_PATTERN.matcher(parts[1]).matches()) {
                    String[] offT = parts[1].split("-");
                    r.offYear = Integer.parseInt(offT[0]);
                    r.offMonth = Integer.parseInt(offT[1]) - 1;
                    r.offDay = Integer.parseInt(offT[2]);
                    timeRange = (onT.length > 3 ? onT[3] : "00:00") + "-" + (offT.length > 3 ? offT[3] : "23:59");
                } else {
                    r.offYear = r.onYear;
                    r.offMonth = r.onMonth;
                    r.offDay = r.onDay;
                }
            } else if (parts[0].contains("-")) {
                String[] range = parts[0].split("-");
                int start = Integer.parseInt(range[0]);
                int end = Integer.parseInt(range[1]);
                for (int d = start; d <= end; d++) r.days.add(d);
            } else {
                for (String s : parts[0].split(",")) {
                    r.days.add(Integer.parseInt(s.trim()));
                }
            }
            String[] hm = timeRange.split("-");
            String[] onHm = hm[0].split(":");
            String[] offHm = hm[1].split(":");
            r.onHour = Integer.parseInt(onHm[0]);
            r.onMinute = Integer.parseInt(onHm[1]);
            r.offHour = Integer.parseInt(offHm[0]);
            r.offMinute = Integer.parseInt(offHm[1]);
            if (parts.length > 2 && parts[2].toLowerCase(Locale.US).contains("geofence")) {
                r.trackingMode = 0;
            }
            return r;
        }

        public boolean isActiveAt(Calendar now) {
            if (isLiteralDate) {
                Calendar on = Calendar.getInstance(Locale.US);
                on.set(onYear, onMonth, onDay, onHour, onMinute, 0);
                Calendar off = Calendar.getInstance(Locale.US);
                off.set(offYear, offMonth, offDay, offHour, offMinute, 0);
                if (off.before(on)) off.add(Calendar.DAY_OF_YEAR, 1);
                return !now.before(on) && now.before(off);
            }
            int dow = now.get(Calendar.DAY_OF_WEEK);
            if (!days.contains(dow)) return false;
            int nowMin = now.get(Calendar.HOUR_OF_DAY) * 60 + now.get(Calendar.MINUTE);
            int onMin = onHour * 60 + onMinute;
            int offMin = offHour * 60 + offMinute;
            return offMin >= onMin ? (nowMin >= onMin && nowMin < offMin) : (nowMin >= onMin || nowMin < offMin);
        }
    }

    private final ConfigStore config;
    private final Handler handler = new Handler(Looper.getMainLooper());
    private final List<Rule> rules = new ArrayList<>();
    private ScheduleCallback scheduleCb;
    private Boolean lastActive = null;
    private Runnable scheduleTicker;
    private Runnable heartbeatTicker;

    public ScheduleManager(ConfigStore config) {
        this.config = config;
    }

    public boolean startSchedule(ScheduleCallback cb) {
        if (config.schedule.isEmpty()) return false;
        rules.clear();
        for (String raw : config.schedule) {
            try {
                Rule r = Rule.parse(raw);
                if (r != null) rules.add(r);
            } catch (Exception ignored) {
            }
        }
        if (rules.isEmpty()) return false;
        this.scheduleCb = cb;
        this.lastActive = null;
        config.setSchedulerEnabled(true);
        stopScheduleTicker();
        scheduleTicker = new Runnable() {
            @Override
            public void run() {
                evaluateNow();
                handler.postDelayed(this, 30000L);
            }
        };
        handler.post(scheduleTicker);
        return true;
    }

    public void stopSchedule() {
        stopScheduleTicker();
        rules.clear();
        scheduleCb = null;
        lastActive = null;
        config.setSchedulerEnabled(false);
    }

    private void stopScheduleTicker() {
        if (scheduleTicker != null) {
            handler.removeCallbacks(scheduleTicker);
            scheduleTicker = null;
        }
    }

    public void evaluateNow() {
        Calendar now = Calendar.getInstance(Locale.US);
        Rule matched = null;
        for (Rule r : rules) {
            if (r.isActiveAt(now)) {
                matched = r;
                break;
            }
        }
        boolean active = matched != null;
        int mode = matched != null ? matched.trackingMode : 1;
        if (lastActive == null || lastActive != active) {
            lastActive = active;
            if (scheduleCb != null) {
                scheduleCb.onScheduleTransition(active, mode);
            }
        }
    }

    public void startHeartbeat(final Runnable onTick) {
        stopHeartbeat();
        if (config.heartbeatInterval <= 0) return;
        final long intervalMs = Math.max(1000L, config.heartbeatInterval * 1000L);
        heartbeatTicker = new Runnable() {
            @Override
            public void run() {
                onTick.run();
                handler.postDelayed(this, intervalMs);
            }
        };
        handler.postDelayed(heartbeatTicker, intervalMs);
    }

    public void stopHeartbeat() {
        if (heartbeatTicker != null) {
            handler.removeCallbacks(heartbeatTicker);
            heartbeatTicker = null;
        }
    }
}
