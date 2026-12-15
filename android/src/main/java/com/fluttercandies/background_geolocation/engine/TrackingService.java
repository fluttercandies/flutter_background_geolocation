package com.fluttercandies.background_geolocation.engine;

import android.annotation.SuppressLint;
import android.content.Context;
import android.location.Location;
import android.location.LocationListener;
import android.location.LocationManager;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;

import androidx.annotation.NonNull;

import com.google.android.gms.location.FusedLocationProviderClient;
import com.google.android.gms.location.LocationCallback;
import com.google.android.gms.location.LocationRequest;
import com.google.android.gms.location.LocationResult;
import com.google.android.gms.location.LocationServices;
import com.google.android.gms.location.Priority;
import com.fluttercandies.background_geolocation.engine.service.TrackingForegroundService;

import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.HashMap;
import java.util.Locale;
import java.util.Map;
import java.util.TimeZone;
import java.util.UUID;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicReference;

/**
 * Android TrackingService with GMS FusedLocationProviderClient + automatic AOSP LocationManager fallback.
 * Implements moving/stationary state machine, elastic distanceFilter, stationary geofence,
 * rolling LocationFilterPipeline + 1D Adaptive Kalman + Odometer, getCurrentPosition, and watchPosition.
 */
public final class TrackingService {
    private static final class WatchRequest {
        final int watchId;
        final long intervalMs;
        final boolean persist;
        final Map<String, Object> extras;
        long lastDeliveredMs = 0L;

        WatchRequest(int watchId, long intervalMs, boolean persist, Map<String, Object> extras) {
            this.watchId = watchId;
            this.intervalMs = intervalMs;
            this.persist = persist;
            this.extras = extras;
        }
    }

    private final Context context;
    private final ConfigStore config;
    private final DataStore db;
    private final GeofenceManager geofenceManager;
    private final MotionDetector motionDetector;
    private final HttpSyncService httpService;
    private final ScheduleManager scheduleManager;
    private final SystemServices sys;

    private final LocationFilterPipeline metricsPipeline = new LocationFilterPipeline();
    private final LocationFilterPipeline.FilterInstance trackingFilter = new LocationFilterPipeline.FilterInstance(LocationFilterPipeline.TYPE_TRACKING);
    private final LocationFilterPipeline.FilterInstance odometerFilter = new LocationFilterPipeline.FilterInstance(LocationFilterPipeline.TYPE_ODOMETER);

    private final Handler mainHandler = new Handler(Looper.getMainLooper());
    private final AtomicInteger watchIdSeq = new AtomicInteger(0);
    private final Map<Integer, WatchRequest> watchers = new ConcurrentHashMap<>();

    private volatile boolean isUpdatingLocation = false;
    private volatile double currentDistanceFilter;
    private volatile Location lastLocation;
    private volatile Location lastOdometerLocation;
    private volatile long startedAtMs = 0L;

    private FusedLocationProviderClient fusedClient;
    private LocationCallback gmsCallback;
    private LocationListener aospListener;

    public TrackingService(
            Context context,
            ConfigStore config,
            DataStore db,
            GeofenceManager geofenceManager,
            MotionDetector motionDetector,
            HttpSyncService httpService,
            ScheduleManager scheduleManager,
            SystemServices sys
    ) {
        this.context = context.getApplicationContext();
        this.config = config;
        this.db = db;
        this.geofenceManager = geofenceManager;
        this.motionDetector = motionDetector;
        this.httpService = httpService;
        this.scheduleManager = scheduleManager;
        this.sys = sys;
        this.currentDistanceFilter = config.distanceFilter;
        applyFilterConfig();

        config.addListener(dirty -> {
            applyFilterConfig();
            if (dirty.contains("geolocation.distanceFilter") || dirty.contains("geolocation.desiredAccuracy")
                    || dirty.contains("geolocation.locationUpdateInterval") || dirty.contains("*")) {
                currentDistanceFilter = config.distanceFilter;
                if (isUpdatingLocation) restartLocationUpdates();
            }
            if (dirty.contains("app.heartbeatInterval") || dirty.contains("*")) {
                if (config.enabled && config.heartbeatInterval > 0) startHeartbeat();
                else scheduleManager.stopHeartbeat();
            }
        });

        geofenceManager.setCallbacks(this::onStationaryExit, this::onGeofenceTriggered);
    }

    private void applyFilterConfig() {
        metricsPipeline.configure(config.filterRollingWindow, config.filterMaxImpliedSpeed,
                config.filterMaxBurstDistance, config.filterBurstWindow);
        trackingFilter.configure(config.filterPolicy, config.filterTrackingAccuracyThreshold,
                config.filterUseKalman, config.filterKalmanProfile, config.filterMaxImpliedSpeed);
        odometerFilter.configure(config.filterOdometerPolicy, config.filterOdometerAccuracyThreshold,
                config.filterOdometerUseKalman, config.filterKalmanProfile, config.filterMaxImpliedSpeed);
    }

    public Location getLastKnownLocation() {
        if (lastLocation != null) return lastLocation;
        return fetchBestLastKnown();
    }

    public void start(int trackingMode) {
        config.setTrackingMode(trackingMode);
        config.setEnabled(true);
        startedAtMs = System.currentTimeMillis();
        httpService.startConnectivityMonitoring();
        BGEventBus.getInstance().emit(BGEventBus.ENABLEDCHANGE, true);
        db.log(3, "TrackingService", "Started (trackingMode=" + trackingMode + ")");

        if (trackingMode == 1) {
            motionDetector.start(moving -> {
                if (config.enabled && config.isMoving != moving) {
                    changePace(moving);
                }
            });
            changePace(config.isMoving);
        } else {
            enterGeofencesOnlyMode();
        }
        if (config.heartbeatInterval > 0) {
            startHeartbeat();
        }
        if (config.autoSync && !config.url.isEmpty()) {
            BGGeoEngine.getThreadPool().execute(() -> {
                try { httpService.flush(false); } catch (Exception ignored) {}
            });
        }
    }

    public void stop() {
        config.setEnabled(false);
        config.setIsMoving(false);
        startedAtMs = 0L;
        motionDetector.stop();
        scheduleManager.stopHeartbeat();
        stopLocationUpdates();
        geofenceManager.stopAllMonitoring();
        TrackingForegroundService.stopServiceSafe(context);
        metricsPipeline.reset();
        trackingFilter.reset();
        odometerFilter.reset();
        BGEventBus.getInstance().emit(BGEventBus.ENABLEDCHANGE, false);
        db.log(3, "TrackingService", "Stopped");
    }

    public Map<String, Object> changePace(boolean isMoving) {
        config.setIsMoving(isMoving);
        motionDetector.cancelTimers();
        metricsPipeline.onMotionChange(isMoving);
        trackingFilter.onMotionChange(isMoving);
        odometerFilter.onMotionChange(isMoving);

        Location sample = getLastKnownLocation();
        if (sample == null) {
            sample = new Location("fallback");
            sample.setTime(System.currentTimeMillis());
        }

        if (isMoving) {
            geofenceManager.disarmStationaryFence();
            currentDistanceFilter = config.distanceFilter;
            startLocationUpdates(currentDistanceFilter);
        } else {
            geofenceManager.armStationaryFence(sample, null);
            if (config.preventSuspend || !watchers.isEmpty() || geofenceManager.hasActivePolygonMonitoring()) {
                startLocationUpdates(Math.max(1000.0, config.stationaryRadius));
            } else {
                stopLocationUpdates();
                TrackingForegroundService.stopServiceSafe(context);
            }
            if (config.stopOnStationary) {
                stop();
            }
        }
        geofenceManager.evaluateLocation(sample);
        Map<String, Object> locMap = recordAndBuildLocation(sample, "motionchange", true, null, null);
        BGEventBus.getInstance().emit(BGEventBus.MOTIONCHANGE, locMap);
        return locMap;
    }

    private void enterGeofencesOnlyMode() {
        Location sample = getLastKnownLocation();
        if (sample != null) {
            geofenceManager.evaluateProximity(sample.getLatitude(), sample.getLongitude(), true);
            double prox = Math.max(150.0, config.geofenceProximityRadius * 0.5);
            geofenceManager.armStationaryFence(sample, prox);
        }
        if (config.geofenceModeHighAccuracy || config.preventSuspend) {
            startLocationUpdates(config.distanceFilter);
        } else {
            stopLocationUpdates();
        }
    }

    public double calculateElasticDistanceFilter(double speedMetersPerSec) {
        double base = config.distanceFilter;
        if (config.disableElasticity) return base;
        int bucket = Math.max(0, (int) (Math.abs(speedMetersPerSec) / 5.0 + 0.5));
        return base + bucket * base * config.elasticityMultiplier;
    }

    public void onActivityDestroy() {
        if (!config.enabled) return;
        if (config.stopOnTerminate) {
            stop();
            return;
        }
        if (config.isMoving && lastLocation != null) {
            double ageSec = Math.max(0.0, (System.currentTimeMillis() - lastLocation.getTime()) / 1000.0);
            double radius = Math.max(150.0, config.stationaryRadius);
            if (lastLocation.hasSpeed() && lastLocation.getSpeed() > 0f) {
                radius = Math.min(1000.0, config.stationaryRadius + lastLocation.getSpeed() * ageSec);
            }
            geofenceManager.armStationaryFence(lastLocation, radius);
        }
    }

    @SuppressLint("MissingPermission")
    public Map<String, Object> getCurrentPosition(Map<String, Object> options) throws Exception {
        int timeoutSec = options != null ? ConfigStore.asInt(options.get("timeout"), 30) : 30;
        long maxAgeMs = options != null ? ConfigStore.asLong(options.get("maximumAge"), 0) : 0;
        int samples = options != null ? Math.max(1, ConfigStore.asInt(options.get("samples"), 1)) : 1;
        boolean persist = options != null ? ConfigStore.asBool(options.get("persist"), config.enabled) : config.enabled;
        @SuppressWarnings("unchecked")
        Map<String, Object> extras = (options != null && options.get("extras") instanceof Map)
                ? (Map<String, Object>) options.get("extras") : null;

        if (!sys.hasFineLocation() && !sys.hasCoarseLocation()) {
            throw new IllegalStateException("1");
        }
        if (maxAgeMs > 0 && lastLocation != null && (System.currentTimeMillis() - lastLocation.getTime()) <= maxAgeMs) {
            return recordAndBuildLocation(lastLocation, "", persist, extras, null);
        }

        Location fix = acquireFreshFix(timeoutSec * 1000L, samples);
        if (fix == null) {
            Location cached = fetchBestLastKnown();
            if (cached != null && (maxAgeMs <= 0 || (System.currentTimeMillis() - cached.getTime()) <= maxAgeMs)) {
                fix = cached;
            } else {
                throw new IllegalStateException("408");
            }
        }
        lastLocation = fix;
        return recordAndBuildLocation(fix, "", persist, extras, null);
    }

    @SuppressLint("MissingPermission")
    private Location acquireFreshFix(long timeoutMs, int targetSamples) {
        final AtomicReference<Location> best = new AtomicReference<>(null);
        final CountDownLatch latch = new CountDownLatch(targetSamples);

        if (sys.isGooglePlayServicesAvailable()) {
            FusedLocationProviderClient client = LocationServices.getFusedLocationProviderClient(context);
            LocationRequest req = new LocationRequest.Builder(Priority.PRIORITY_HIGH_ACCURACY, 1000L)
                    .setMaxUpdates(targetSamples)
                    .build();
            LocationCallback cb = new LocationCallback() {
                @Override
                public void onLocationResult(@NonNull LocationResult result) {
                    Location loc = result.getLastLocation();
                    if (loc != null) {
                        Location cur = best.get();
                        if (cur == null || loc.getAccuracy() < cur.getAccuracy()) {
                            best.set(loc);
                        }
                        latch.countDown();
                    }
                }
            };
            mainHandler.post(() -> {
                try { client.requestLocationUpdates(req, cb, Looper.getMainLooper()); } catch (Exception ignored) {}
            });
            try {
                latch.await(Math.max(2000L, timeoutMs), TimeUnit.MILLISECONDS);
            } catch (InterruptedException ignored) {
            } finally {
                mainHandler.post(() -> {
                    try { client.removeLocationUpdates(cb); } catch (Exception ignored) {}
                });
            }
            return best.get();
        } else {
            LocationManager lm = (LocationManager) context.getSystemService(Context.LOCATION_SERVICE);
            if (lm == null) return null;
            LocationListener listener = new LocationListener() {
                @Override
                public void onLocationChanged(@NonNull Location loc) {
                    Location cur = best.get();
                    if (cur == null || loc.getAccuracy() < cur.getAccuracy()) best.set(loc);
                    latch.countDown();
                }
                @Override public void onStatusChanged(String p, int s, Bundle e) {}
                @Override public void onProviderEnabled(@NonNull String p) {}
                @Override public void onProviderDisabled(@NonNull String p) {}
            };
            mainHandler.post(() -> {
                try {
                    if (lm.isProviderEnabled(LocationManager.GPS_PROVIDER)) {
                        lm.requestLocationUpdates(LocationManager.GPS_PROVIDER, 500L, 0f, listener, Looper.getMainLooper());
                    } else if (lm.isProviderEnabled(LocationManager.NETWORK_PROVIDER)) {
                        lm.requestLocationUpdates(LocationManager.NETWORK_PROVIDER, 500L, 0f, listener, Looper.getMainLooper());
                    }
                } catch (Exception ignored) {}
            });
            try {
                latch.await(Math.max(2000L, timeoutMs), TimeUnit.MILLISECONDS);
            } catch (InterruptedException ignored) {
            } finally {
                mainHandler.post(() -> {
                    try { lm.removeUpdates(listener); } catch (Exception ignored) {}
                });
            }
            return best.get();
        }
    }

    @SuppressWarnings("unchecked")
    public int watchPosition(Map<String, Object> options) {
        int id = watchIdSeq.incrementAndGet();
        long interval = options != null ? Math.max(1000L, ConfigStore.asLong(options.get("interval"), 1000L)) : 1000L;
        boolean persist = options != null && ConfigStore.asBool(options.get("persist"), false);
        Map<String, Object> extras = (options != null && options.get("extras") instanceof Map)
                ? (Map<String, Object>) options.get("extras") : null;
        watchers.put(id, new WatchRequest(id, interval, persist, extras));
        if (!isUpdatingLocation) {
            startLocationUpdates(0.0);
        }
        return id;
    }

    public void stopWatchPosition(int watchId) {
        if (watchId > 0) watchers.remove(watchId);
        else watchers.clear();
        if (watchers.isEmpty() && (!config.enabled || !config.isMoving)) {
            stopLocationUpdates();
        }
    }

    public Map<String, Object> setOdometer(double value) {
        config.setOdometer(value);
        odometerFilter.reset();
        Location sample = getLastKnownLocation();
        if (sample == null) {
            sample = new Location("odometer");
            sample.setTime(System.currentTimeMillis());
        }
        lastOdometerLocation = sample;
        return recordAndBuildLocation(sample, "", config.enabled, null, null);
    }

    @SuppressLint("MissingPermission")
    private void startLocationUpdates(final double distanceFilter) {
        mainHandler.post(() -> {
            if (!sys.hasFineLocation() && !sys.hasCoarseLocation()) {
                db.log(2, "TrackingService", "Missing location permissions; cannot start updates");
                return;
            }
            stopLocationUpdatesInternal();
            TrackingForegroundService.startServiceSafe(context);

            long interval = Math.max(500L, config.locationUpdateInterval);
            if (sys.isGooglePlayServicesAvailable()) {
                fusedClient = LocationServices.getFusedLocationProviderClient(context);
                int priority = config.desiredAccuracy <= 10 ? Priority.PRIORITY_HIGH_ACCURACY
                        : (config.desiredAccuracy <= 100 ? Priority.PRIORITY_BALANCED_POWER_ACCURACY : Priority.PRIORITY_LOW_POWER);
                LocationRequest req = new LocationRequest.Builder(priority, interval)
                        .setMinUpdateIntervalMillis(Math.max(250L, config.fastestLocationUpdateInterval))
                        .setMinUpdateDistanceMeters((float) Math.max(0.0, distanceFilter))
                        .setMaxUpdateDelayMillis(Math.max(0L, config.deferTime))
                        .build();
                gmsCallback = new LocationCallback() {
                    @Override
                    public void onLocationResult(@NonNull LocationResult result) {
                        Location loc = result.getLastLocation();
                        if (loc != null) {
                            BGGeoEngine.getThreadPool().execute(() -> handleIncomingLocation(loc));
                        }
                    }
                };
                try {
                    fusedClient.requestLocationUpdates(req, gmsCallback, Looper.getMainLooper());
                    isUpdatingLocation = true;
                } catch (Exception e) {
                    db.log(1, "TrackingService", "FLP requestLocationUpdates failed: " + e.getMessage());
                }
            } else {
                // Automatic AOSP LocationManager fallback for non-GMS Android devices
                LocationManager lm = (LocationManager) context.getSystemService(Context.LOCATION_SERVICE);
                if (lm == null) return;
                aospListener = new LocationListener() {
                    @Override
                    public void onLocationChanged(@NonNull Location loc) {
                        BGGeoEngine.getThreadPool().execute(() -> handleIncomingLocation(loc));
                    }
                    @Override public void onStatusChanged(String p, int s, Bundle e) {}
                    @Override public void onProviderEnabled(@NonNull String p) {}
                    @Override public void onProviderDisabled(@NonNull String p) {}
                };
                try {
                    if (lm.isProviderEnabled(LocationManager.GPS_PROVIDER)) {
                        lm.requestLocationUpdates(LocationManager.GPS_PROVIDER, interval, (float) Math.max(0.0, distanceFilter), aospListener, Looper.getMainLooper());
                    }
                    if (lm.isProviderEnabled(LocationManager.NETWORK_PROVIDER)) {
                        lm.requestLocationUpdates(LocationManager.NETWORK_PROVIDER, interval, (float) Math.max(0.0, distanceFilter), aospListener, Looper.getMainLooper());
                    }
                    isUpdatingLocation = true;
                } catch (Exception e) {
                    db.log(1, "TrackingService", "AOSP LocationManager failed: " + e.getMessage());
                }
            }
        });
    }

    private void stopLocationUpdates() {
        mainHandler.post(this::stopLocationUpdatesInternal);
    }

    private void stopLocationUpdatesInternal() {
        isUpdatingLocation = false;
        if (fusedClient != null && gmsCallback != null) {
            try { fusedClient.removeLocationUpdates(gmsCallback); } catch (Exception ignored) {}
            gmsCallback = null;
        }
        if (aospListener != null) {
            LocationManager lm = (LocationManager) context.getSystemService(Context.LOCATION_SERVICE);
            if (lm != null) {
                try { lm.removeUpdates(aospListener); } catch (Exception ignored) {}
            }
            aospListener = null;
        }
    }

    private void restartLocationUpdates() {
        startLocationUpdates(currentDistanceFilter);
    }

    @SuppressLint("MissingPermission")
    private Location fetchBestLastKnown() {
        LocationManager lm = (LocationManager) context.getSystemService(Context.LOCATION_SERVICE);
        if (lm == null || (!sys.hasFineLocation() && !sys.hasCoarseLocation())) return null;
        Location best = null;
        for (String provider : lm.getProviders(true)) {
            try {
                Location l = lm.getLastKnownLocation(provider);
                if (l != null && (best == null || l.getTime() > best.getTime())) {
                    best = l;
                }
            } catch (Exception ignored) {}
        }
        return best;
    }

    private void handleIncomingLocation(Location loc) {
        if (loc == null || loc.getAccuracy() < 0f) return;

        if (config.enabled && config.stopAfterElapsedMinutes > 0 && startedAtMs > 0L) {
            if ((System.currentTimeMillis() - startedAtMs) / 60000.0 >= config.stopAfterElapsedMinutes) {
                stop();
                return;
            }
        }

        if (!watchers.isEmpty()) {
            long now = System.currentTimeMillis();
            for (WatchRequest w : watchers.values()) {
                if ((now - w.lastDeliveredMs) >= w.intervalMs) {
                    w.lastDeliveredMs = now;
                    Map<String, Object> locMap = recordAndBuildLocation(loc, "", w.persist, w.extras, null);
                    Map<String, Object> payload = new HashMap<>();
                    payload.put("watchId", w.watchId);
                    payload.put("location", locMap);
                    BGEventBus.getInstance().emit(BGEventBus.WATCH_POSITION, payload);
                }
            }
        }

        if (!config.enabled) return;

        if (!config.isMoving && config.trackingMode == 1 && geofenceManager.isBeyondStationaryRegion(loc)) {
            changePace(true);
            return;
        }

        if (loc.hasSpeed()) motionDetector.updateGpsSpeed(loc.getSpeed());

        LocationFilterPipeline.Metrics metrics = metricsPipeline.compute(loc, lastLocation, currentDistanceFilter);
        LocationFilterPipeline.FilterResult res = trackingFilter.evaluate(metrics);
        if (res.rejected) {
            Map<String, Object> rejectedLoc = recordAndBuildLocation(loc, "", false, null, null);
            Map<String, Object> evt = new HashMap<>();
            evt.put("location", rejectedLoc);
            evt.put("reason", res.reason);
            evt.put("accuracy", (double) loc.getAccuracy());
            evt.put("accuracyThreshold", trackingFilter.getAccuracyThreshold());
            BGEventBus.getInstance().emit(BGEventBus.LOCATIONFILTER, evt);
            return;
        }

        if (lastOdometerLocation != null) {
            LocationFilterPipeline.FilterResult odoRes = odometerFilter.evaluate(metrics);
            if (!odoRes.rejected && odoRes.distance > 0.0) {
                config.setOdometer(config.odometer + odoRes.distance);
            }
        }
        lastOdometerLocation = loc;
        lastLocation = loc;

        geofenceManager.evaluateLocation(loc);

        if (config.isMoving && config.trackingMode == 1 && !geofenceManager.hasActivePolygonMonitoring()) {
            double nextDf = calculateElasticDistanceFilter(metrics.speed);
            if (Math.abs(nextDf - currentDistanceFilter) >= 5.0) {
                currentDistanceFilter = nextDf;
                restartLocationUpdates();
            }
        }

        if (config.isMoving && metrics.isStationary && !config.disableStopDetection) {
            motionDetector.scheduleStopTimeout(() -> {
                if (config.enabled && config.isMoving) changePace(false);
            });
        } else if (!metrics.isStationary) {
            motionDetector.resetStopTimeout();
        }

        if (config.trackingMode == 1) {
            boolean shouldPersist = config.persistMode == 2 || config.persistMode == 1;
            Map<String, Object> locMap = recordAndBuildLocation(loc, "", shouldPersist, null, null);
            BGEventBus.getInstance().emit(BGEventBus.LOCATION, locMap);
        }
    }

    private void onStationaryExit(Location loc) {
        if (!config.enabled) return;
        if (config.trackingMode == 0) {
            Location ref = loc != null ? loc : getLastKnownLocation();
            if (ref != null) {
                geofenceManager.evaluateProximity(ref.getLatitude(), ref.getLongitude(), true);
                geofenceManager.armStationaryFence(ref, Math.max(150.0, config.geofenceProximityRadius * 0.5));
            }
            return;
        }
        if (!config.isMoving && motionDetector.isTriggerActivityAllowed(motionDetector.getCurrentActivityType())) {
            if (loc != null) lastLocation = loc;
            changePace(true);
        }
    }

    private void onGeofenceTriggered(DataStore.GeofenceRecord g, String action, Location loc) {
        String tsIso = toIso(loc.getTime() > 0 ? loc.getTime() : System.currentTimeMillis());
        Map<String, Object> trigger = new HashMap<>();
        trigger.put("identifier", g.identifier);
        trigger.put("action", action);
        trigger.put("timestamp", tsIso);
        if (g.extras != null) trigger.put("extras", new HashMap<>(g.extras));

        boolean shouldPersist = config.persistMode == 2 || config.persistMode == -1;
        Map<String, Object> locMap = recordAndBuildLocation(loc, "geofence", shouldPersist, g.extras, trigger);

        Map<String, Object> evt = new HashMap<>();
        evt.put("identifier", g.identifier);
        evt.put("action", action);
        evt.put("timestamp", tsIso);
        evt.put("location", locMap);
        evt.put("geofence", g.toMap());
        if (g.extras != null) evt.put("extras", new HashMap<>(g.extras));
        BGEventBus.getInstance().emit(BGEventBus.GEOFENCE, evt);
    }

    private void startHeartbeat() {
        scheduleManager.startHeartbeat(() -> {
            if (!config.enabled) return;
            Location s = getLastKnownLocation();
            if (s == null) {
                s = new Location("heartbeat");
                s.setTime(System.currentTimeMillis());
            }
            Map<String, Object> locMap = recordAndBuildLocation(s, "heartbeat", false, null, null);
            Map<String, Object> evt = new HashMap<>();
            evt.put("location", locMap);
            BGEventBus.getInstance().emit(BGEventBus.HEARTBEAT, evt);
        });
    }

    public Map<String, Object> recordAndBuildLocation(
            Location sample,
            String eventName,
            boolean persist,
            Map<String, Object> extraOverride,
            Map<String, Object> geofenceTrigger
    ) {
        String uuid = UUID.randomUUID().toString();
        long tsMs = sample.getTime() > 0 ? sample.getTime() : System.currentTimeMillis();
        String tsIso = toIso(tsMs);

        Map<String, Object> coords = new HashMap<>();
        coords.put("latitude", sample.getLatitude());
        coords.put("longitude", sample.getLongitude());
        coords.put("accuracy", (double) sample.getAccuracy());
        coords.put("altitude", sample.getAltitude());
        coords.put("ellipsoidal_altitude", sample.getAltitude());
        coords.put("altitude_accuracy", -1.0);
        coords.put("heading", sample.hasBearing() ? (double) sample.getBearing() : -1.0);
        coords.put("heading_accuracy", -1.0);
        coords.put("speed", sample.hasSpeed() ? (double) sample.getSpeed() : -1.0);
        coords.put("speed_accuracy", -1.0);

        Map<String, Object> loc = new HashMap<>();
        loc.put("uuid", uuid);
        loc.put("timestamp", tsIso);
        loc.put("age", Math.max(0L, System.currentTimeMillis() - tsMs));
        loc.put("event", eventName);
        loc.put("is_moving", config.isMoving);
        loc.put("odometer", config.odometer);
        loc.put("odometer_error", odometerFilter.getAccumulatedAccuracy());
        loc.put("coords", coords);
        loc.put("activity", motionDetector.getCurrentActivityMap());
        loc.put("battery", sys.getBatteryMap());
        loc.put("mock", sample.isFromMockProvider());

        Map<String, Object> mergedExtras = new HashMap<>(config.extras);
        if (extraOverride != null) mergedExtras.putAll(extraOverride);
        if (!mergedExtras.isEmpty()) loc.put("extras", mergedExtras);
        if (geofenceTrigger != null) loc.put("geofence", geofenceTrigger);

        if (persist) {
            db.insertLocation(uuid, tsIso, ConfigStore.mapToJson(loc).toString());
            if (config.autoSync && !config.url.isEmpty()) {
                BGGeoEngine.getThreadPool().execute(() -> {
                    try { httpService.flush(false); } catch (Exception ignored) {}
                });
            }
        }
        return loc;
    }

    private static String toIso(long epochMs) {
        SimpleDateFormat sdf = new SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", Locale.US);
        sdf.setTimeZone(TimeZone.getTimeZone("UTC"));
        return sdf.format(new Date(epochMs));
    }
}
