package com.fluttercandies.background_geolocation.engine;

import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.concurrent.atomic.AtomicLong;

public final class BGEventBus {
    public static final String LOCATION = "location";
    public static final String MOTIONCHANGE = "motionchange";
    public static final String LOCATIONFILTER = "locationfilter";
    public static final String ACTIVITYCHANGE = "activitychange";
    public static final String PROVIDERCHANGE = "providerchange";
    public static final String GEOFENCESCHANGE = "geofenceschange";
    public static final String GEOFENCE = "geofence";
    public static final String HEARTBEAT = "heartbeat";
    public static final String HTTP = "http";
    public static final String SCHEDULE = "schedule";
    public static final String POWERSAVECHANGE = "powersavechange";
    public static final String CONNECTIVITYCHANGE = "connectivitychange";
    public static final String ENABLEDCHANGE = "enabledchange";
    public static final String NOTIFICATIONACTION = "notificationaction";
    public static final String AUTHORIZATION = "authorization";
    public static final String WATCH_POSITION = "watchPosition";
    public static final String BOOT = "boot";
    public static final String TERMINATE = "terminate";

    public interface Listener {
        void onEvent(Object payload);
    }

    private static final class Entry {
        final String token;
        final Listener listener;

        Entry(String token, Listener listener) {
            this.token = token;
            this.listener = listener;
        }
    }

    private static final BGEventBus INSTANCE = new BGEventBus();
    private final Map<String, CopyOnWriteArrayList<Entry>> listeners = new ConcurrentHashMap<>();
    private final AtomicLong seq = new AtomicLong(0);

    public static BGEventBus getInstance() {
        return INSTANCE;
    }

    public AutoCloseable on(final String event, Listener listener) {
        final String token = event + "_" + seq.incrementAndGet();
        CopyOnWriteArrayList<Entry> list = listeners.get(event);
        if (list == null) {
            list = new CopyOnWriteArrayList<>();
            CopyOnWriteArrayList<Entry> existing = listeners.putIfAbsent(event, list);
            if (existing != null) {
                list = existing;
            }
        }
        list.add(new Entry(token, listener));
        return () -> off(event, token);
    }

    public void off(String event, String token) {
        CopyOnWriteArrayList<Entry> list = listeners.get(event);
        if (list == null) {
            return;
        }
        List<Entry> toRemove = new ArrayList<>();
        for (Entry e : list) {
            if (e.token.equals(token)) {
                toRemove.add(e);
            }
        }
        list.removeAll(toRemove);
    }

    public void emit(String event, Object payload) {
        CopyOnWriteArrayList<Entry> list = listeners.get(event);
        if (list == null || list.isEmpty()) {
            return;
        }
        for (Entry e : list) {
            try {
                e.listener.onEvent(payload);
            } catch (Throwable ignored) {
            }
        }
    }
}
