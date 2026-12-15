package com.fluttercandies.background_geolocation.engine.service;

import android.annotation.SuppressLint;
import android.app.PendingIntent;
import android.app.Service;
import android.content.Context;
import android.content.Intent;
import android.content.pm.ServiceInfo;
import android.location.Location;
import android.os.Build;
import android.os.IBinder;

import androidx.annotation.Nullable;

import com.google.android.gms.location.Geofence;
import com.google.android.gms.location.GeofencingEvent;
import com.google.android.gms.location.GeofencingRequest;
import com.google.android.gms.location.LocationServices;
import com.fluttercandies.background_geolocation.engine.BGGeoEngine;

import java.util.Collections;
import java.util.List;

/**
 * Location Foreground Service (foregroundServiceType="location") implementing
 * Android 12+ ForegroundServiceStartNotAllowedException recovery geofence trick (AbstractService.java).
 */
public final class TrackingForegroundService extends Service {
    public static final int NOTIFICATION_ID = 9942585;
    public static final String ACTION_START = "bggeo.action.START";
    public static final String ACTION_STOP = "bggeo.action.STOP";
    public static final String RECOVERY_GEOFENCE_ID = "BGGeo::FOREGROUND_SERVICE_GEOFENCE";

    private static volatile boolean running = false;

    public static boolean isRunning() {
        return running;
    }

    public static void startServiceSafe(Context context) {
        Context app = context.getApplicationContext();
        Intent intent = new Intent(app, TrackingForegroundService.class);
        intent.setAction(ACTION_START);
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                app.startForegroundService(intent);
            } else {
                app.startService(intent);
            }
        } catch (Exception e) {
            // Android 12+ ForegroundServiceStartNotAllowedException: arm temporary 2-minute
            // INITIAL_TRIGGER_ENTER geofence bound to PendingIntent.getForegroundService()
            armRecoveryGeofence(app, intent);
        }
    }

    public static void stopServiceSafe(Context context) {
        Context app = context.getApplicationContext();
        Intent intent = new Intent(app, TrackingForegroundService.class);
        intent.setAction(ACTION_STOP);
        try {
            app.stopService(intent);
        } catch (Exception ignored) {
        }
        running = false;
    }

    @SuppressLint("MissingPermission")
    private static void armRecoveryGeofence(Context context, Intent serviceIntent) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return;
        BGGeoEngine engine = BGGeoEngine.getInstance(context);
        if (!engine.sys.isGooglePlayServicesAvailable() || !engine.sys.hasFineLocation()) return;
        Location last = engine.tracking.getLastKnownLocation();
        if (last == null) return;
        try {
            float radius = last.hasAccuracy() ? (last.getAccuracy() + 200.0f) : 200.0f;
            Geofence fence = new Geofence.Builder()
                    .setRequestId(RECOVERY_GEOFENCE_ID)
                    .setCircularRegion(last.getLatitude(), last.getLongitude(), radius)
                    .setExpirationDuration(120000L)
                    .setTransitionTypes(Geofence.GEOFENCE_TRANSITION_ENTER)
                    .setLoiteringDelay(0)
                    .setNotificationResponsiveness(0)
                    .build();
            GeofencingRequest req = new GeofencingRequest.Builder()
                    .setInitialTrigger(GeofencingRequest.INITIAL_TRIGGER_ENTER)
                    .addGeofence(fence)
                    .build();
            int flags = PendingIntent.FLAG_UPDATE_CURRENT | (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S ? PendingIntent.FLAG_MUTABLE : 0);
            PendingIntent pi = PendingIntent.getForegroundService(context, 9910, serviceIntent, flags);
            LocationServices.getGeofencingClient(context).addGeofences(req, pi);
            engine.db.log(3, "TrackingFGS", "Armed Android 12+ recovery geofence to promote FGS");
        } catch (Throwable ignored) {
        }
    }

    @Override
    public void onCreate() {
        super.onCreate();
        promoteForeground();
    }

    @Override
    public int onStartCommand(Intent intent, int flags, int startId) {
        promoteForeground();
        if (intent != null && ACTION_STOP.equals(intent.getAction())) {
            stopSelf();
            return START_NOT_STICKY;
        }
        if (intent != null) {
            GeofencingEvent gf = GeofencingEvent.fromIntent(intent);
            if (gf != null && !gf.hasError()) {
                List<Geofence> list = gf.getTriggeringGeofences();
                if (list != null) {
                    for (Geofence g : list) {
                        if (RECOVERY_GEOFENCE_ID.equals(g.getRequestId())) {
                            try {
                                LocationServices.getGeofencingClient(getApplicationContext())
                                        .removeGeofences(Collections.singletonList(RECOVERY_GEOFENCE_ID));
                            } catch (Throwable ignored) {}
                        }
                    }
                }
            }
        }
        FgsLaunchGate.notifyServiceReady();
        return START_STICKY;
    }

    private void promoteForeground() {
        try {
            BGGeoEngine engine = BGGeoEngine.getInstance(getApplicationContext());
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(NOTIFICATION_ID, engine.sys.buildForegroundNotification(), ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION);
            } else {
                startForeground(NOTIFICATION_ID, engine.sys.buildForegroundNotification());
            }
            running = true;
        } catch (Exception ignored) {
        }
    }

    @Override
    public void onDestroy() {
        running = false;
        super.onDestroy();
    }

    @Nullable
    @Override
    public IBinder onBind(Intent intent) {
        return null;
    }
}
