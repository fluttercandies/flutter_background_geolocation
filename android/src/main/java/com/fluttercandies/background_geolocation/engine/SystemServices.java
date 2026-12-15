package com.fluttercandies.background_geolocation.engine;

import android.Manifest;
import android.app.Activity;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.content.pm.PackageManager;
import android.hardware.Sensor;
import android.hardware.SensorManager;
import android.location.LocationManager;
import android.net.Uri;
import android.os.BatteryManager;
import android.os.Build;
import android.os.PowerManager;
import android.provider.Settings;

import androidx.core.app.ActivityCompat;
import androidx.core.app.NotificationCompat;
import androidx.core.content.ContextCompat;

import com.google.android.gms.common.ConnectionResult;
import com.google.android.gms.common.GoogleApiAvailability;

import java.util.HashMap;
import java.util.Map;

/**
 * Android system services: permissions, GMS availability probe, provider state, battery, power save, sensors, notifications.
 */
public final class SystemServices {
    public static final int AUTH_NOT_DETERMINED = 0;
    public static final int AUTH_RESTRICTED = 1;
    public static final int AUTH_DENIED = 2;
    public static final int AUTH_ALWAYS = 3;
    public static final int AUTH_WHEN_IN_USE = 4;
    public static final int AUTH_DENIED_ALWAYS = 5;

    private final Context context;
    private final ConfigStore config;
    private volatile Activity currentActivity;

    public SystemServices(Context context, ConfigStore config) {
        this.context = context.getApplicationContext();
        this.config = config;
    }

    public void setActivity(Activity activity) {
        this.currentActivity = activity;
    }

    public boolean isGooglePlayServicesAvailable() {
        try {
            return GoogleApiAvailability.getInstance().isGooglePlayServicesAvailable(context) == ConnectionResult.SUCCESS;
        } catch (Throwable t) {
            return false;
        }
    }

    public boolean hasFineLocation() {
        return ContextCompat.checkSelfPermission(context, Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED;
    }

    public boolean hasCoarseLocation() {
        return ContextCompat.checkSelfPermission(context, Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED;
    }

    public boolean hasBackgroundLocation() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            return hasFineLocation() || hasCoarseLocation();
        }
        return ContextCompat.checkSelfPermission(context, Manifest.permission.ACCESS_BACKGROUND_LOCATION) == PackageManager.PERMISSION_GRANTED;
    }

    public int getLocationAuthStatus() {
        if (hasBackgroundLocation() && (hasFineLocation() || hasCoarseLocation())) {
            return AUTH_ALWAYS;
        }
        if (hasFineLocation() || hasCoarseLocation()) {
            return AUTH_WHEN_IN_USE;
        }
        return AUTH_DENIED;
    }

    public interface PermissionCallback {
        void onResult(int status);
    }

    private volatile PermissionCallback pendingPermCallback;
    private volatile String pendingPermSelector;

    public int requestPermission(String selector) {
        if ("motion".equals(selector)) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                boolean granted = ContextCompat.checkSelfPermission(context, Manifest.permission.ACTIVITY_RECOGNITION) == PackageManager.PERMISSION_GRANTED;
                return granted ? AUTH_ALWAYS : AUTH_DENIED;
            }
            return AUTH_ALWAYS;
        }
        return getLocationAuthStatus();
    }

    public void requestPermissionAsync(String selector, PermissionCallback callback) {
        if ("motion".equals(selector)) {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
                callback.onResult(AUTH_ALWAYS);
                return;
            }
            boolean granted = ContextCompat.checkSelfPermission(context, Manifest.permission.ACTIVITY_RECOGNITION) == PackageManager.PERMISSION_GRANTED;
            if (granted || currentActivity == null) {
                callback.onResult(granted ? AUTH_ALWAYS : AUTH_DENIED);
                return;
            }
            pendingPermSelector = "motion";
            pendingPermCallback = callback;
            ActivityCompat.requestPermissions(currentActivity, new String[]{Manifest.permission.ACTIVITY_RECOGNITION}, 9402);
            return;
        }

        int status = getLocationAuthStatus();
        boolean needsNotif = Build.VERSION.SDK_INT >= 33 &&
                ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED;
        if (currentActivity == null) {
            callback.onResult(status);
            return;
        }
        if (!hasFineLocation() && !hasCoarseLocation()) {
            pendingPermSelector = "location";
            pendingPermCallback = callback;
            String[] perms = needsNotif
                    ? new String[]{Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION, Manifest.permission.POST_NOTIFICATIONS}
                    : new String[]{Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION};
            ActivityCompat.requestPermissions(currentActivity, perms, 9401);
            return;
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && !hasBackgroundLocation() && !"WhenInUse".equalsIgnoreCase(config.locationAuthorizationRequest)) {
            pendingPermSelector = "location";
            pendingPermCallback = callback;
            ActivityCompat.requestPermissions(currentActivity, new String[]{Manifest.permission.ACCESS_BACKGROUND_LOCATION}, 9403);
            return;
        }
        if (needsNotif) {
            pendingPermSelector = "location";
            pendingPermCallback = callback;
            ActivityCompat.requestPermissions(currentActivity, new String[]{Manifest.permission.POST_NOTIFICATIONS}, 9404);
            return;
        }
        callback.onResult(status);
    }

    public boolean onRequestPermissionsResult(int requestCode, String[] permissions, int[] grantResults) {
        if (requestCode < 9401 || requestCode > 9404) {
            return false;
        }
        PermissionCallback cb = pendingPermCallback;
        String sel = pendingPermSelector;
        pendingPermCallback = null;
        pendingPermSelector = null;
        BGEventBus.getInstance().emit(BGEventBus.PROVIDERCHANGE, getProviderState());
        if (cb != null) {
            int status;
            if ("motion".equals(sel)) {
                boolean granted = Build.VERSION.SDK_INT < Build.VERSION_CODES.Q ||
                        ContextCompat.checkSelfPermission(context, Manifest.permission.ACTIVITY_RECOGNITION) == PackageManager.PERMISSION_GRANTED;
                status = granted ? AUTH_ALWAYS : AUTH_DENIED;
            } else {
                status = getLocationAuthStatus();
            }
            cb.onResult(status);
        }
        return true;
    }

    public Map<String, Object> getProviderState() {
        LocationManager lm = (LocationManager) context.getSystemService(Context.LOCATION_SERVICE);
        boolean gps = false;
        boolean network = false;
        if (lm != null) {
            try { gps = lm.isProviderEnabled(LocationManager.GPS_PROVIDER); } catch (Exception ignored) {}
            try { network = lm.isProviderEnabled(LocationManager.NETWORK_PROVIDER); } catch (Exception ignored) {}
        }
        Map<String, Object> m = new HashMap<>();
        m.put("enabled", gps || network);
        m.put("status", getLocationAuthStatus());
        m.put("gps", gps);
        m.put("network", network);
        m.put("accuracyAuthorization", hasFineLocation() ? 0 : 1);
        return m;
    }

    public boolean isPowerSaveMode() {
        PowerManager pm = (PowerManager) context.getSystemService(Context.POWER_SERVICE);
        return pm != null && pm.isPowerSaveMode();
    }

    public boolean isIgnoringBatteryOptimizations() {
        PowerManager pm = (PowerManager) context.getSystemService(Context.POWER_SERVICE);
        return pm != null && pm.isIgnoringBatteryOptimizations(context.getPackageName());
    }

    public boolean showSettings(String action) {
        try {
            Intent intent;
            if ("PowerManager".equalsIgnoreCase(action) || "IgnoreBatteryOptimizations".equalsIgnoreCase(action)) {
                intent = new Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS);
            } else if ("Location".equalsIgnoreCase(action)) {
                intent = new Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS);
            } else {
                intent = new Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                        Uri.fromParts("package", context.getPackageName(), null));
            }
            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
            context.startActivity(intent);
            return true;
        } catch (Exception e) {
            return false;
        }
    }

    public Map<String, Object> getBatteryMap() {
        Map<String, Object> m = new HashMap<>();
        try {
            Intent status = context.registerReceiver(null, new IntentFilter(Intent.ACTION_BATTERY_CHANGED));
            if (status != null) {
                int level = status.getIntExtra(BatteryManager.EXTRA_LEVEL, -1);
                int scale = status.getIntExtra(BatteryManager.EXTRA_SCALE, 100);
                int st = status.getIntExtra(BatteryManager.EXTRA_STATUS, -1);
                boolean charging = st == BatteryManager.BATTERY_STATUS_CHARGING || st == BatteryManager.BATTERY_STATUS_FULL;
                m.put("level", scale > 0 ? (double) level / scale : -1.0);
                m.put("is_charging", charging);
                return m;
            }
        } catch (Exception ignored) {
        }
        m.put("level", -1.0);
        m.put("is_charging", false);
        return m;
    }

    public Map<String, Object> getDeviceInfoMap() {
        Map<String, Object> m = new HashMap<>();
        m.put("model", Build.MODEL);
        m.put("manufacturer", Build.MANUFACTURER);
        m.put("version", Build.VERSION.RELEASE);
        m.put("platform", "Android");
        m.put("framework", "Flutter");
        return m;
    }

    public Map<String, Object> getSensorsMap() {
        SensorManager sm = (SensorManager) context.getSystemService(Context.SENSOR_SERVICE);
        Map<String, Object> m = new HashMap<>();
        m.put("platform", "android");
        m.put("accelerometer", sm != null && sm.getDefaultSensor(Sensor.TYPE_ACCELEROMETER) != null);
        m.put("gyroscope", sm != null && sm.getDefaultSensor(Sensor.TYPE_GYROSCOPE) != null);
        m.put("magnetometer", sm != null && sm.getDefaultSensor(Sensor.TYPE_MAGNETIC_FIELD) != null);
        m.put("significant_motion", sm != null && sm.getDefaultSensor(Sensor.TYPE_SIGNIFICANT_MOTION) != null);
        return m;
    }

    public Notification buildForegroundNotification() {
        String channelId = config.notificationChannelId.isEmpty() ? "BGGeoChannel" : config.notificationChannelId;
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            NotificationManager nm = (NotificationManager) context.getSystemService(Context.NOTIFICATION_SERVICE);
            if (nm != null && nm.getNotificationChannel(channelId) == null) {
                NotificationChannel ch = new NotificationChannel(
                        channelId,
                        config.notificationChannelName.isEmpty() ? "Background Geolocation" : config.notificationChannelName,
                        NotificationManager.IMPORTANCE_LOW
                );
                nm.createNotificationChannel(ch);
            }
        }
        String title = config.notificationTitle.isEmpty() ? context.getApplicationInfo().loadLabel(context.getPackageManager()).toString() : config.notificationTitle;
        return new NotificationCompat.Builder(context, channelId)
                .setContentTitle(title)
                .setContentText(config.notificationText)
                .setSmallIcon(context.getApplicationInfo().icon)
                .setOngoing(true)
                .setPriority(NotificationCompat.PRIORITY_LOW)
                .build();
    }
}
