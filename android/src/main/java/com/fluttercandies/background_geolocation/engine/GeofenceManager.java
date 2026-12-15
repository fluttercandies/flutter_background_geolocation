package com.fluttercandies.background_geolocation.engine;

import android.annotation.SuppressLint;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.location.Location;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;

import com.google.android.gms.location.Geofence;
import com.google.android.gms.location.GeofencingClient;
import com.google.android.gms.location.GeofencingRequest;
import com.google.android.gms.location.LocationServices;
import com.fluttercandies.background_geolocation.engine.service.FgsLaunchGate;

import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;

/**
 * Infinite Geofencing (MAX_GEOFENCES = 97 spatial proximity sliding window)
 * + Two-tier Polygon Geofencing (Miniball MEC + 16-point accuracy-circle PIP)
 * + GMS GeofencingClient with automatic AOSP software fallback.
 */
public final class GeofenceManager {
    public static final int MAX_GEOFENCES = 97;
    public static final String STATIONARY_GEOFENCE_ID = "BGGEO_STATIONARY_GEOFENCE";
    public static final float MINIMUM_STATIONARY_RADIUS = 150.0f;

    public interface StationaryExitCallback {
        void onStationaryExit(Location location);
    }

    public interface GeofenceTriggerCallback {
        void onGeofenceTriggered(DataStore.GeofenceRecord geofence, String action, Location location);
    }

    private final Context context;
    private final ConfigStore config;
    private final DataStore db;
    private final SystemServices sys;
    private final Handler handler = new Handler(Looper.getMainLooper());

    private final Map<String, DataStore.GeofenceRecord> activeFences = new ConcurrentHashMap<>();
    private final Set<String> activePolygonIds = Collections.newSetFromMap(new ConcurrentHashMap<>());
    private final Map<String, Runnable> dwellTimers = new ConcurrentHashMap<>();

    private volatile Location stationaryCenter;
    private volatile Location lastLocation;
    private volatile double stationaryRadiusM = MINIMUM_STATIONARY_RADIUS;
    private double lastEvalLat = Double.NaN;
    private double lastEvalLon = Double.NaN;

    private StationaryExitCallback stationaryExitCb;
    private GeofenceTriggerCallback geofenceTriggerCb;

    public GeofenceManager(Context context, ConfigStore config, DataStore db, SystemServices sys) {
        this.context = context.getApplicationContext();
        this.config = config;
        this.db = db;
        this.sys = sys;
    }

    public void setCallbacks(StationaryExitCallback stationaryCb, GeofenceTriggerCallback geofenceCb) {
        this.stationaryExitCb = stationaryCb;
        this.geofenceTriggerCb = geofenceCb;
    }

    public boolean hasActivePolygonMonitoring() {
        return !activePolygonIds.isEmpty();
    }

    public DataStore.GeofenceRecord addGeofence(Map<String, Object> raw) {
        DataStore.GeofenceRecord g = parseGeofence(raw);
        db.upsertGeofence(g);
        if (lastLocation != null) {
            evaluateProximity(lastLocation.getLatitude(), lastLocation.getLongitude(), true);
            if (config.geofenceInitialTriggerEntry) {
                evaluateLocation(lastLocation);
            }
        } else if (!Double.isNaN(lastEvalLat)) {
            evaluateProximity(lastEvalLat, lastEvalLon, true);
        }
        return g;
    }

    public void addGeofences(List<Map<String, Object>> list) {
        for (Map<String, Object> raw : list) {
            db.upsertGeofence(parseGeofence(raw));
        }
        if (lastLocation != null) {
            evaluateProximity(lastLocation.getLatitude(), lastLocation.getLongitude(), true);
            if (config.geofenceInitialTriggerEntry) {
                evaluateLocation(lastLocation);
            }
        } else if (!Double.isNaN(lastEvalLat)) {
            evaluateProximity(lastEvalLat, lastEvalLon, true);
        }
    }

    public boolean removeGeofence(String identifier) {
        cancelDwell(identifier);
        activePolygonIds.remove(identifier);
        boolean wasActive = activeFences.remove(identifier) != null;
        unregisterGmsFences(Collections.singletonList(identifier));
        boolean deleted = db.removeGeofence(identifier);
        if (wasActive) {
            emitGeofencesChange(Collections.emptyList(), Collections.singletonList(identifier));
        }
        return deleted;
    }

    public void removeGeofences(List<String> identifiers) {
        if (identifiers == null || identifiers.isEmpty()) {
            List<String> removed = new ArrayList<>(activeFences.keySet());
            for (String id : removed) cancelDwell(id);
            unregisterGmsFences(removed);
            activeFences.clear();
            activePolygonIds.clear();
            db.removeAllGeofences();
            if (!removed.isEmpty()) {
                emitGeofencesChange(Collections.emptyList(), removed);
            }
            return;
        }
        List<String> removedActive = new ArrayList<>();
        for (String id : identifiers) {
            cancelDwell(id);
            activePolygonIds.remove(id);
            if (activeFences.remove(id) != null) removedActive.add(id);
            db.removeGeofence(id);
        }
        unregisterGmsFences(identifiers);
        if (!removedActive.isEmpty()) {
            emitGeofencesChange(Collections.emptyList(), removedActive);
        }
    }

    public void stopAllMonitoring() {
        disarmStationaryFence();
        List<String> ids = new ArrayList<>(activeFences.keySet());
        for (String id : ids) cancelDwell(id);
        unregisterGmsFences(ids);
        activeFences.clear();
        activePolygonIds.clear();
        lastEvalLat = Double.NaN;
        lastEvalLon = Double.NaN;
    }

    /**
     * Arms stationary geofence with min 150m + horizontalAccuracy drift guard.
     */
    @SuppressLint("MissingPermission")
    public void armStationaryFence(Location center, Double radiusOverride) {
        disarmStationaryFence();
        if (center == null) return;
        double radius = radiusOverride != null ? radiusOverride : config.stationaryRadius;
        if (radius < MINIMUM_STATIONARY_RADIUS) radius = MINIMUM_STATIONARY_RADIUS;
        if (center.hasAccuracy() && radius <= center.getAccuracy()) {
            radius += center.getAccuracy();
        }
        this.stationaryCenter = center;
        this.stationaryRadiusM = radius;

        if (sys.isGooglePlayServicesAvailable() && sys.hasFineLocation()) {
            try {
                GeofencingClient client = LocationServices.getGeofencingClient(context);
                Geofence fence = new Geofence.Builder()
                        .setRequestId(STATIONARY_GEOFENCE_ID)
                        .setCircularRegion(center.getLatitude(), center.getLongitude(), (float) radius)
                        .setExpirationDuration(Geofence.NEVER_EXPIRE)
                        .setTransitionTypes(Geofence.GEOFENCE_TRANSITION_EXIT)
                        .build();
                GeofencingRequest req = new GeofencingRequest.Builder()
                        .setInitialTrigger(0)
                        .addGeofence(fence)
                        .build();
                client.addGeofences(req, getStationaryPendingIntent());
            } catch (Throwable ignored) {
            }
        }
    }

    public void disarmStationaryFence() {
        stationaryCenter = null;
        if (sys.isGooglePlayServicesAvailable()) {
            try {
                LocationServices.getGeofencingClient(context)
                        .removeGeofences(Collections.singletonList(STATIONARY_GEOFENCE_ID));
            } catch (Throwable ignored) {
            }
        }
    }

    /**
     * StationaryDriftFilter :
     * Rejects spurious indoor GPS jumps where (distance - accuracy) < effectiveRadius
     * or accuracy >= 500m / >= 2 * radius.
     */
    public boolean isBeyondStationaryRegion(Location loc) {
        Location center = stationaryCenter;
        if (center == null || loc == null) return false;
        double acc = loc.hasAccuracy() ? Math.max(0.0, loc.getAccuracy()) : 0.0;
        if (acc >= 500.0 || acc >= stationaryRadiusM * 2.0) {
            return false;
        }
        double dist = GeoMath.haversineMeters(center.getLatitude(), center.getLongitude(), loc.getLatitude(), loc.getLongitude());
        double minPossibleDist = Math.max(0.0, dist - acc);
        return minPossibleDist >= stationaryRadiusM;
    }

    public void notifyExternalStationaryExit(Location loc) {
        if (stationaryExitCb != null) {
            stationaryExitCb.onStationaryExit(loc);
        }
    }

    public synchronized void evaluateProximity(double lat, double lon, boolean force) {
        double prox = Math.max(100.0, config.geofenceProximityRadius);
        if (!force && !Double.isNaN(lastEvalLat)) {
            if (GeoMath.haversineMeters(lastEvalLat, lastEvalLon, lat, lon) < prox * 0.5) {
                return;
            }
        }
        lastEvalLat = lat;
        lastEvalLon = lon;

        List<DataStore.GeofenceRecord> all = db.getAllGeofences();
        List<DistHolder> candidates = new ArrayList<>();
        for (DataStore.GeofenceRecord g : all) {
            double d = GeoMath.haversineMeters(lat, lon, g.latitude, g.longitude) - g.radius;
            if (d <= prox) candidates.add(new DistHolder(g, d));
        }
        Collections.sort(candidates, Comparator.comparingDouble(a -> a.dist));

        Map<String, DataStore.GeofenceRecord> desired = new HashMap<>();
        int lim = Math.min(candidates.size(), MAX_GEOFENCES);
        for (int i = 0; i < lim; i++) {
            DataStore.GeofenceRecord g = candidates.get(i).g;
            desired.put(g.identifier, g);
        }

        List<String> off = new ArrayList<>();
        for (String id : new ArrayList<>(activeFences.keySet())) {
            if (!desired.containsKey(id)) {
                cancelDwell(id);
                activePolygonIds.remove(id);
                activeFences.remove(id);
                off.add(id);
            }
        }
        if (!off.isEmpty()) unregisterGmsFences(off);

        List<Map<String, Object>> onMaps = new ArrayList<>();
        List<DataStore.GeofenceRecord> toRegister = new ArrayList<>();
        for (DataStore.GeofenceRecord g : desired.values()) {
            if (!activeFences.containsKey(g.identifier)) {
                activeFences.put(g.identifier, g);
                onMaps.add(g.toMap());
                toRegister.add(g);
            } else {
                activeFences.put(g.identifier, g);
            }
        }
        if (!toRegister.isEmpty()) registerGmsFences(toRegister);

        if (!onMaps.isEmpty() || !off.isEmpty()) {
            emitGeofencesChange(onMaps, off);
        }
    }

    public void evaluateLocation(Location loc) {
        if (loc == null) return;
        this.lastLocation = loc;
        evaluateProximity(loc.getLatitude(), loc.getLongitude(), false);
        for (DataStore.GeofenceRecord g : new ArrayList<>(activeFences.values())) {
            double dist = GeoMath.haversineMeters(loc.getLatitude(), loc.getLongitude(), g.latitude, g.longitude);
            boolean inCircle = dist <= g.radius;
            if (g.isPolygon()) {
                if (inCircle) {
                    activePolygonIds.add(g.identifier);
                    GeoMath.PolygonHit hit = GeoMath.evaluateLocationInPolygon(
                            loc.getLatitude(), loc.getLongitude(), loc.getAccuracy(), g.vertices);
                    boolean inside = hit.centerInside || hit.overlapRatio >= 0.5f;
                    handleTransition(g, inside, loc);
                } else {
                    activePolygonIds.remove(g.identifier);
                    if (g.entryState == 1) handleTransition(g, false, loc);
                }
            } else {
                handleTransition(g, inCircle, loc);
            }
        }
    }

    public void handleExternalGeofenceTransition(String id, int transitionType, Location loc) {
        if (STATIONARY_GEOFENCE_ID.equals(id)) {
            if (transitionType == Geofence.GEOFENCE_TRANSITION_EXIT) {
                notifyExternalStationaryExit(loc);
            }
            return;
        }
        DataStore.GeofenceRecord g = activeFences.get(id);
        if (g == null) g = db.getGeofence(id);
        if (g == null) return;
        boolean entering = transitionType == Geofence.GEOFENCE_TRANSITION_ENTER || transitionType == Geofence.GEOFENCE_TRANSITION_DWELL;
        if (g.isPolygon()) {
            if (entering) activePolygonIds.add(id);
            else activePolygonIds.remove(id);
            if (loc != null) evaluateLocation(loc);
            return;
        }
        Location effectiveLoc = loc;
        if (effectiveLoc == null) {
            effectiveLoc = new Location("geofence");
            effectiveLoc.setLatitude(g.latitude);
            effectiveLoc.setLongitude(g.longitude);
            effectiveLoc.setAccuracy((float) Math.min(g.radius, 25.0));
            effectiveLoc.setTime(System.currentTimeMillis());
        }
        handleTransition(g, entering, effectiveLoc);
    }

    private void handleTransition(DataStore.GeofenceRecord g, boolean inside, Location loc) {
        int newState = inside ? 1 : 0;
        if (g.entryState == newState) return;
        // GeofenceExitFilter 
        if (!inside && !g.isPolygon() && loc != null) {
            double acc = loc.hasAccuracy() ? Math.max(0.0, loc.getAccuracy()) : 0.0;
            if (acc >= 200.0) {
                db.log(4, "GeofenceExitFilter", "Deferred untrusted EXIT for " + g.identifier + " (awfulAccuracy=" + acc + "m)");
                return;
            }
            double dist = GeoMath.haversineMeters(loc.getLatitude(), loc.getLongitude(), g.latitude, g.longitude);
            double outsideBy = (dist - g.radius) - Math.max(50.0, acc);
            if (outsideBy >= 300.0) {
                db.log(4, "GeofenceExitFilter", "Deferred untrusted EXIT for " + g.identifier + " (wildlyOutside=" + outsideBy + "m)");
                return;
            }
        }
        g.entryState = newState;
        g.hits += 1;
        g.stateUpdatedAt = System.currentTimeMillis() / 1000.0;
        db.updateGeofenceRuntimeState(g.identifier, g.hits, g.entryState, g.stateUpdatedAt);

        if (inside) {
            if (g.notifyOnEntry && geofenceTriggerCb != null) {
                geofenceTriggerCb.onGeofenceTriggered(g, "ENTER", loc);
            }
            if (g.notifyOnDwell) {
                startDwell(g, loc);
            }
        } else {
            cancelDwell(g.identifier);
            if (g.notifyOnExit && geofenceTriggerCb != null) {
                geofenceTriggerCb.onGeofenceTriggered(g, "EXIT", loc);
            }
        }
    }

    private void startDwell(final DataStore.GeofenceRecord g, final Location loc) {
        cancelDwell(g.identifier);
        long delay = Math.max(0L, g.loiteringDelay);
        Runnable r = () -> {
            dwellTimers.remove(g.identifier);
            DataStore.GeofenceRecord cur = activeFences.get(g.identifier);
            if (cur != null && cur.entryState == 1 && geofenceTriggerCb != null) {
                geofenceTriggerCb.onGeofenceTriggered(cur, "DWELL", loc);
            }
        };
        dwellTimers.put(g.identifier, r);
        handler.postDelayed(r, delay);
    }

    private void cancelDwell(String id) {
        Runnable r = dwellTimers.remove(id);
        if (r != null) handler.removeCallbacks(r);
    }

    @SuppressLint("MissingPermission")
    private void registerGmsFences(List<DataStore.GeofenceRecord> list) {
        if (!sys.isGooglePlayServicesAvailable() || !sys.hasFineLocation() || list.isEmpty()) return;
        try {
            List<Geofence> gmsList = new ArrayList<>();
            for (DataStore.GeofenceRecord g : list) {
                int types = Geofence.GEOFENCE_TRANSITION_ENTER | Geofence.GEOFENCE_TRANSITION_EXIT;
                Geofence.Builder b = new Geofence.Builder()
                        .setRequestId(g.identifier)
                        .setCircularRegion(g.latitude, g.longitude, (float) Math.max(g.radius, 10.0))
                        .setExpirationDuration(Geofence.NEVER_EXPIRE)
                        .setTransitionTypes(types);
                gmsList.add(b.build());
            }
            GeofencingRequest req = new GeofencingRequest.Builder()
                    .setInitialTrigger(config.geofenceInitialTriggerEntry ? GeofencingRequest.INITIAL_TRIGGER_ENTER : 0)
                    .addGeofences(gmsList)
                    .build();
            LocationServices.getGeofencingClient(context).addGeofences(req, getGeofencePendingIntent());
        } catch (Throwable ignored) {
        }
    }

    private void unregisterGmsFences(List<String> ids) {
        if (!sys.isGooglePlayServicesAvailable() || ids == null || ids.isEmpty()) return;
        try {
            LocationServices.getGeofencingClient(context).removeGeofences(ids);
        } catch (Throwable ignored) {
        }
    }

    private PendingIntent getStationaryPendingIntent() {
        Intent i = new Intent(context, FgsLaunchGate.class);
        i.setAction(FgsLaunchGate.ACTION_GEOFENCE);
        int flags = PendingIntent.FLAG_UPDATE_CURRENT | (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S ? PendingIntent.FLAG_MUTABLE : 0);
        return PendingIntent.getBroadcast(context, 1000, i, flags);
    }

    private PendingIntent getGeofencePendingIntent() {
        Intent i = new Intent(context, FgsLaunchGate.class);
        i.setAction(FgsLaunchGate.ACTION_GEOFENCE);
        int flags = PendingIntent.FLAG_UPDATE_CURRENT | (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S ? PendingIntent.FLAG_MUTABLE : 0);
        return PendingIntent.getBroadcast(context, 1002, i, flags);
    }

    private void emitGeofencesChange(List<Map<String, Object>> on, List<String> off) {
        Map<String, Object> m = new HashMap<>();
        m.put("on", on);
        m.put("off", off);
        BGEventBus.getInstance().emit(BGEventBus.GEOFENCESCHANGE, m);
    }

    @SuppressWarnings("unchecked")
    private DataStore.GeofenceRecord parseGeofence(Map<String, Object> m) {
        DataStore.GeofenceRecord g = new DataStore.GeofenceRecord();
        g.identifier = ConfigStore.asStr(m.get("identifier"), "");
        if (g.identifier.isEmpty()) throw new IllegalArgumentException("Geofence identifier is required");
        g.notifyOnEntry = ConfigStore.asBool(m.get("notifyOnEntry"), false);
        g.notifyOnExit = ConfigStore.asBool(m.get("notifyOnExit"), false);
        g.notifyOnDwell = ConfigStore.asBool(m.get("notifyOnDwell"), false);
        g.loiteringDelay = ConfigStore.asInt(m.get("loiteringDelay"), 0);
        if (m.get("extras") instanceof Map) g.extras = new HashMap<>((Map<String, Object>) m.get("extras"));

        if (m.get("vertices") instanceof List) {
            List<?> rawV = (List<?>) m.get("vertices");
            List<double[]> verts = new ArrayList<>();
            for (Object item : rawV) {
                if (item instanceof List) {
                    List<?> pt = (List<?>) item;
                    if (pt.size() >= 2) {
                        verts.add(new double[]{ConfigStore.asDouble(pt.get(0), 0.0), ConfigStore.asDouble(pt.get(1), 0.0)});
                    }
                }
            }
            if (verts.size() >= 3) {
                g.vertices = verts;
                GeoMath.EnclosingCircle mec = GeoMath.minimumEnclosingCircle(verts);
                g.latitude = mec.latitude;
                g.longitude = mec.longitude;
                g.radius = mec.radius;
                return g;
            }
        }
        g.latitude = ConfigStore.asDouble(m.get("latitude"), Double.NaN);
        g.longitude = ConfigStore.asDouble(m.get("longitude"), Double.NaN);
        g.radius = ConfigStore.asDouble(m.get("radius"), Double.NaN);
        if (Double.isNaN(g.latitude) || Double.isNaN(g.longitude) || Double.isNaN(g.radius)) {
            throw new IllegalArgumentException("Geofence requires latitude, longitude and radius (or >= 3 vertices)");
        }
        return g;
    }

    private static final class DistHolder {
        final DataStore.GeofenceRecord g;
        final double dist;

        DistHolder(DataStore.GeofenceRecord g, double dist) {
            this.g = g;
            this.dist = dist;
        }
    }
}
