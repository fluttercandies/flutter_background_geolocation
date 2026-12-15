package com.fluttercandies.background_geolocation.engine.service;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.os.Handler;
import android.os.Looper;

import com.google.android.gms.location.Geofence;
import com.google.android.gms.location.GeofencingEvent;
import com.fluttercandies.background_geolocation.engine.BGGeoEngine;

import java.util.List;
import java.util.concurrent.atomic.AtomicBoolean;

/**
 * Cold-start foreground service launch gate proxy.
 * Shields PendingIntent bursts from starving the main thread during Android's 5s startForeground SLA.
 */
public final class FgsLaunchGate extends BroadcastReceiver {
    public static final String ACTION_GEOFENCE = "bggeo.action.GEOFENCE";
    private static final AtomicBoolean gateClosed = new AtomicBoolean(false);
    private static final Handler watchdog = new Handler(Looper.getMainLooper());
    private static Runnable watchdogTask;

    public static void notifyServiceReady() {
        if (gateClosed.compareAndSet(true, false)) {
            if (watchdogTask != null) {
                watchdog.removeCallbacks(watchdogTask);
                watchdogTask = null;
            }
        }
    }

    @Override
    public void onReceive(final Context context, final Intent intent) {
        if (intent == null) return;
        final PendingResult pending = goAsync();
        if (gateClosed.compareAndSet(false, true)) {
            watchdogTask = () -> gateClosed.set(false);
            watchdog.postDelayed(watchdogTask, 30000L);
        }
        BGGeoEngine.getThreadPool().execute(() -> {
            try {
                GeofencingEvent event = GeofencingEvent.fromIntent(intent);
                if (event != null && !event.hasError()) {
                    BGGeoEngine engine = BGGeoEngine.getInstance(context.getApplicationContext());
                    List<Geofence> triggering = event.getTriggeringGeofences();
                    if (triggering != null) {
                        for (Geofence gf : triggering) {
                            engine.geofenceManager.handleExternalGeofenceTransition(
                                    gf.getRequestId(), event.getGeofenceTransition(), event.getTriggeringLocation());
                        }
                    }
                }
            } finally {
                pending.finish();
            }
        });
    }
}
