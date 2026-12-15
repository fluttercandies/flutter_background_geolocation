package com.fluttercandies.background_geolocation.engine;

import android.content.Context;
import android.content.SharedPreferences;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.Iterator;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.CopyOnWriteArrayList;

/**
 * Unified Android Config & State store backed by SharedPreferences.
 * Emits compound configuration groups and flat aliases for cross-platform compatibility.
 */
public final class ConfigStore {
    private static final String PREFS = "bg_geolocation_config";
    private static final String KEY_CONFIG = "config_json";
    private static final String KEY_ENABLED = "enabled";
    private static final String KEY_IS_MOVING = "is_moving";
    private static final String KEY_TRACKING_MODE = "tracking_mode";
    private static final String KEY_SCHEDULER = "scheduler_enabled";
    private static final String KEY_ODOMETER = "odometer";
    private static final String KEY_FIRST_BOOT = "is_first_boot";

    public interface Listener {
        void onConfigChanged(Set<String> dirtyKeys);
    }

    private final SharedPreferences prefs;
    private final CopyOnWriteArrayList<Listener> listeners = new CopyOnWriteArrayList<>();

    // Geolocation
    public int desiredAccuracy = -1;
    public double distanceFilter = 10.0;
    public double stationaryRadius = 25.0;
    public long locationUpdateInterval = 1000;
    public long fastestLocationUpdateInterval = 500;
    public int locationTimeout = 60;
    public long deferTime = 0;
    public boolean disableElasticity = false;
    public double elasticityMultiplier = 1.0;
    public boolean allowIdenticalLocations = false;
    public boolean enableTimestampMeta = false;
    public boolean useSignificantChangesOnly = false;
    public boolean disableLocationAuthorizationAlert = false;
    public String locationAuthorizationRequest = "Always";
    public int stopTimeout = 5;
    public int stopAfterElapsedMinutes = 0;
    public int geofenceProximityRadius = 1000;
    public boolean geofenceInitialTriggerEntry = true;
    public boolean geofenceModeHighAccuracy = false;

    // Filter
    public int filterPolicy = 1;
    public int filterOdometerPolicy = 1;
    public boolean filterUseKalman = true;
    public boolean filterOdometerUseKalman = true;
    public int filterKalmanProfile = 0;
    public boolean filterKalmanDebug = false;
    public boolean filterDebug = false;
    public int filterRollingWindow = 5;
    public double filterBurstWindow = 10.0;
    public double filterMaxBurstDistance = 300.0;
    public double filterTrackingAccuracyThreshold = 100.0;
    public double filterOdometerAccuracyThreshold = 20.0;
    public double filterMaxImpliedSpeed = 60.0;

    // Activity
    public long activityRecognitionInterval = 10000;
    public int minimumActivityRecognitionConfidence = 75;
    public boolean disableStopDetection = false;
    public int stopDetectionDelay = 0;
    public boolean disableMotionActivityUpdates = false;
    public boolean stopOnStationary = false;
    public long motionTriggerDelay = 0;
    public String triggerActivities = "";

    // App
    public boolean stopOnTerminate = true;
    public boolean startOnBoot = false;
    public boolean enableHeadless = false;
    public int heartbeatInterval = -1;
    public boolean preventSuspend = false;
    public final List<String> schedule = new ArrayList<>();
    public boolean scheduleUseAlarmManager = false;
    public String notificationTitle = "";
    public String notificationText = "Location Service activated";
    public String notificationChannelName = "Background Geolocation";
    public String notificationChannelId = "BGGeoChannel";
    public boolean notificationSticky = false;
    public int notificationPriority = 0;

    // Http
    public String url = "";
    public String method = "POST";
    public boolean autoSync = true;
    public int autoSyncThreshold = 0;
    public boolean batchSync = false;
    public int maxBatchSize = -1;
    public String httpRootProperty = "location";
    public int httpTimeout = 60000;
    public boolean disableAutoSyncOnCellular = false;
    public Map<String, Object> headers = new HashMap<>();
    public Map<String, Object> params = new HashMap<>();

    // Authorization
    public String authStrategy = "JWT";
    public String authAccessToken = "";
    public String authRefreshToken = "";
    public String authRefreshUrl = "";
    public long authExpires = -1;
    public Map<String, Object> authRefreshPayload = new HashMap<>();
    public Map<String, Object> authRefreshHeaders = new HashMap<>();

    // Persistence
    public int persistMode = 2;
    public int maxDaysToPersist = 1;
    public int maxRecordsToPersist = -1;
    public String locationsOrderDirection = "ASC";
    public String locationTemplate = "";
    public String geofenceTemplate = "";
    public Map<String, Object> extras = new HashMap<>();

    // Logger
    public boolean debug = false;
    public int logLevel = 3;
    public int logMaxDays = 3;

    // Runtime state
    public volatile boolean enabled = false;
    public volatile boolean isMoving = false;
    public volatile int trackingMode = 1;
    public volatile boolean schedulerEnabled = false;
    public volatile double odometer = 0.0;
    public volatile boolean didLaunchInBackground = false;
    public volatile boolean didDeviceReboot = false;
    public volatile boolean isFirstBoot = true;

    public ConfigStore(Context context) {
        this.prefs = context.getApplicationContext().getSharedPreferences(PREFS, Context.MODE_PRIVATE);
        this.isFirstBoot = prefs.getBoolean(KEY_FIRST_BOOT, true);
        if (this.isFirstBoot) {
            prefs.edit().putBoolean(KEY_FIRST_BOOT, false).apply();
        }
        this.enabled = prefs.getBoolean(KEY_ENABLED, false);
        this.isMoving = prefs.getBoolean(KEY_IS_MOVING, false);
        this.trackingMode = prefs.getInt(KEY_TRACKING_MODE, 1);
        this.schedulerEnabled = prefs.getBoolean(KEY_SCHEDULER, false);
        this.odometer = Double.longBitsToDouble(prefs.getLong(KEY_ODOMETER, Double.doubleToRawLongBits(0.0)));
        String saved = prefs.getString(KEY_CONFIG, "");
        if (saved != null && !saved.isEmpty()) {
            try {
                applyMap(jsonToMap(new JSONObject(saved)), false);
            } catch (Exception ignored) {
            }
        }
    }

    public void addListener(Listener l) {
        listeners.add(l);
    }

    public synchronized void reset(Map<String, Object> newConfig) {
        desiredAccuracy = -1;
        distanceFilter = 10.0;
        stationaryRadius = 25.0;
        locationUpdateInterval = 1000;
        fastestLocationUpdateInterval = 500;
        locationTimeout = 60;
        deferTime = 0;
        disableElasticity = false;
        elasticityMultiplier = 1.0;
        stopTimeout = 5;
        stopAfterElapsedMinutes = 0;
        geofenceProximityRadius = 1000;
        geofenceInitialTriggerEntry = true;
        geofenceModeHighAccuracy = false;
        filterPolicy = 1;
        filterOdometerPolicy = 1;
        filterUseKalman = true;
        filterOdometerUseKalman = true;
        filterKalmanProfile = 0;
        filterRollingWindow = 5;
        filterBurstWindow = 10.0;
        filterMaxBurstDistance = 300.0;
        filterTrackingAccuracyThreshold = 100.0;
        filterOdometerAccuracyThreshold = 20.0;
        filterMaxImpliedSpeed = 60.0;
        stopOnTerminate = true;
        startOnBoot = false;
        enableHeadless = false;
        heartbeatInterval = -1;
        preventSuspend = false;
        schedule.clear();
        url = "";
        method = "POST";
        autoSync = true;
        autoSyncThreshold = 0;
        batchSync = false;
        maxBatchSize = -1;
        httpRootProperty = "location";
        httpTimeout = 60000;
        disableAutoSyncOnCellular = false;
        headers.clear();
        params.clear();
        authAccessToken = "";
        authRefreshToken = "";
        authRefreshUrl = "";
        authExpires = -1;
        persistMode = 2;
        maxDaysToPersist = 1;
        maxRecordsToPersist = -1;
        locationsOrderDirection = "ASC";
        locationTemplate = "";
        geofenceTemplate = "";
        extras.clear();
        debug = false;
        logLevel = 3;
        logMaxDays = 3;
        if (newConfig != null && !newConfig.isEmpty()) {
            applyMap(newConfig, true);
        } else {
            persistConfig();
            Set<String> all = new HashSet<>();
            all.add("*");
            notifyListeners(all);
        }
    }

    @SuppressWarnings("unchecked")
    public synchronized Set<String> applyMap(Map<String, Object> map, boolean notify) {
        Set<String> dirty = new HashSet<>();
        if (map == null) return dirty;
        if (map.get("geolocation") instanceof Map) applyGeo((Map<String, Object>) map.get("geolocation"), dirty);
        if (map.get("app") instanceof Map) applyApp((Map<String, Object>) map.get("app"), dirty);
        if (map.get("http") instanceof Map) applyHttp((Map<String, Object>) map.get("http"), dirty);
        if (map.get("activity") instanceof Map) applyActivity((Map<String, Object>) map.get("activity"), dirty);
        if (map.get("persistence") instanceof Map) applyPersistence((Map<String, Object>) map.get("persistence"), dirty);
        if (map.get("logger") instanceof Map) applyLogger((Map<String, Object>) map.get("logger"), dirty);
        if (map.get("authorization") instanceof Map) applyAuthorization((Map<String, Object>) map.get("authorization"), dirty);

        applyGeo(map, dirty);
        applyApp(map, dirty);
        applyHttp(map, dirty);
        applyActivity(map, dirty);
        applyPersistence(map, dirty);
        applyLogger(map, dirty);

        persistConfig();
        if (notify && !dirty.isEmpty()) {
            notifyListeners(dirty);
        }
        return dirty;
    }

    @SuppressWarnings("unchecked")
    private void applyGeo(Map<String, Object> m, Set<String> dirty) {
        if (m.containsKey("desiredAccuracy")) { desiredAccuracy = asInt(m.get("desiredAccuracy"), desiredAccuracy); dirty.add("geolocation.desiredAccuracy"); }
        if (m.containsKey("distanceFilter")) { distanceFilter = asDouble(m.get("distanceFilter"), distanceFilter); dirty.add("geolocation.distanceFilter"); }
        if (m.containsKey("stationaryRadius")) { stationaryRadius = asDouble(m.get("stationaryRadius"), stationaryRadius); dirty.add("geolocation.stationaryRadius"); }
        if (m.containsKey("locationUpdateInterval")) { locationUpdateInterval = asLong(m.get("locationUpdateInterval"), locationUpdateInterval); dirty.add("geolocation.locationUpdateInterval"); }
        if (m.containsKey("fastestLocationUpdateInterval")) { fastestLocationUpdateInterval = asLong(m.get("fastestLocationUpdateInterval"), fastestLocationUpdateInterval); dirty.add("geolocation.fastestLocationUpdateInterval"); }
        if (m.containsKey("locationTimeout")) { locationTimeout = asInt(m.get("locationTimeout"), locationTimeout); dirty.add("geolocation.locationTimeout"); }
        if (m.containsKey("deferTime")) { deferTime = asLong(m.get("deferTime"), deferTime); dirty.add("geolocation.deferTime"); }
        if (m.containsKey("disableElasticity")) { disableElasticity = asBool(m.get("disableElasticity"), disableElasticity); dirty.add("geolocation.disableElasticity"); }
        if (m.containsKey("elasticityMultiplier")) { elasticityMultiplier = asDouble(m.get("elasticityMultiplier"), elasticityMultiplier); dirty.add("geolocation.elasticityMultiplier"); }
        if (m.containsKey("allowIdenticalLocations")) { allowIdenticalLocations = asBool(m.get("allowIdenticalLocations"), allowIdenticalLocations); dirty.add("geolocation.allowIdenticalLocations"); }
        if (m.containsKey("useSignificantChangesOnly")) { useSignificantChangesOnly = asBool(m.get("useSignificantChangesOnly"), useSignificantChangesOnly); dirty.add("geolocation.useSignificantChangesOnly"); }
        if (m.containsKey("stopTimeout")) { stopTimeout = asInt(m.get("stopTimeout"), stopTimeout); dirty.add("geolocation.stopTimeout"); }
        if (m.containsKey("stopAfterElapsedMinutes")) { stopAfterElapsedMinutes = asInt(m.get("stopAfterElapsedMinutes"), stopAfterElapsedMinutes); dirty.add("geolocation.stopAfterElapsedMinutes"); }
        if (m.containsKey("geofenceProximityRadius")) { geofenceProximityRadius = asInt(m.get("geofenceProximityRadius"), geofenceProximityRadius); dirty.add("geolocation.geofenceProximityRadius"); }
        if (m.containsKey("geofenceInitialTriggerEntry")) { geofenceInitialTriggerEntry = asBool(m.get("geofenceInitialTriggerEntry"), geofenceInitialTriggerEntry); dirty.add("geolocation.geofenceInitialTriggerEntry"); }
        if (m.containsKey("geofenceModeHighAccuracy")) { geofenceModeHighAccuracy = asBool(m.get("geofenceModeHighAccuracy"), geofenceModeHighAccuracy); dirty.add("geolocation.geofenceModeHighAccuracy"); }
        if (m.get("filter") instanceof Map) {
            Map<String, Object> f = (Map<String, Object>) m.get("filter");
            if (f.containsKey("policy")) { filterPolicy = asInt(f.get("policy"), filterPolicy); dirty.add("geolocation.filter"); }
            if (f.containsKey("odometerPolicy")) { filterOdometerPolicy = asInt(f.get("odometerPolicy"), filterOdometerPolicy); dirty.add("geolocation.filter"); }
            if (f.containsKey("useKalman")) { filterUseKalman = asBool(f.get("useKalman"), filterUseKalman); dirty.add("geolocation.filter"); }
            if (f.containsKey("odometerUseKalmanFilter")) { filterOdometerUseKalman = asBool(f.get("odometerUseKalmanFilter"), filterOdometerUseKalman); dirty.add("geolocation.filter"); }
            if (f.containsKey("kalmanProfile")) { filterKalmanProfile = asInt(f.get("kalmanProfile"), filterKalmanProfile); dirty.add("geolocation.filter"); }
            if (f.containsKey("rollingWindow")) { filterRollingWindow = asInt(f.get("rollingWindow"), filterRollingWindow); dirty.add("geolocation.filter"); }
            if (f.containsKey("burstWindow")) { filterBurstWindow = asDouble(f.get("burstWindow"), filterBurstWindow); dirty.add("geolocation.filter"); }
            if (f.containsKey("maxBurstDistance")) { filterMaxBurstDistance = asDouble(f.get("maxBurstDistance"), filterMaxBurstDistance); dirty.add("geolocation.filter"); }
            if (f.containsKey("trackingAccuracyThreshold")) { filterTrackingAccuracyThreshold = asDouble(f.get("trackingAccuracyThreshold"), filterTrackingAccuracyThreshold); dirty.add("geolocation.filter"); }
            if (f.containsKey("odometerAccuracyThreshold")) { filterOdometerAccuracyThreshold = asDouble(f.get("odometerAccuracyThreshold"), filterOdometerAccuracyThreshold); dirty.add("geolocation.filter"); }
            if (f.containsKey("maxImpliedSpeed")) { filterMaxImpliedSpeed = asDouble(f.get("maxImpliedSpeed"), filterMaxImpliedSpeed); dirty.add("geolocation.filter"); }
        }
    }

    @SuppressWarnings("unchecked")
    private void applyApp(Map<String, Object> m, Set<String> dirty) {
        if (m.containsKey("stopOnTerminate")) { stopOnTerminate = asBool(m.get("stopOnTerminate"), stopOnTerminate); dirty.add("app.stopOnTerminate"); }
        if (m.containsKey("startOnBoot")) { startOnBoot = asBool(m.get("startOnBoot"), startOnBoot); dirty.add("app.startOnBoot"); }
        if (m.containsKey("enableHeadless")) { enableHeadless = asBool(m.get("enableHeadless"), enableHeadless); dirty.add("app.enableHeadless"); }
        if (m.containsKey("heartbeatInterval")) { heartbeatInterval = asInt(m.get("heartbeatInterval"), heartbeatInterval); dirty.add("app.heartbeatInterval"); }
        if (m.containsKey("preventSuspend")) { preventSuspend = asBool(m.get("preventSuspend"), preventSuspend); dirty.add("app.preventSuspend"); }
        if (m.containsKey("scheduleUseAlarmManager")) { scheduleUseAlarmManager = asBool(m.get("scheduleUseAlarmManager"), scheduleUseAlarmManager); dirty.add("app.scheduleUseAlarmManager"); }
        if (m.get("schedule") instanceof List) {
            schedule.clear();
            for (Object item : (List<?>) m.get("schedule")) {
                if (item != null) schedule.add(String.valueOf(item));
            }
            dirty.add("app.schedule");
        }
        if (m.get("notification") instanceof Map) {
            Map<String, Object> n = (Map<String, Object>) m.get("notification");
            if (n.containsKey("title")) notificationTitle = asStr(n.get("title"), notificationTitle);
            if (n.containsKey("text")) notificationText = asStr(n.get("text"), notificationText);
            if (n.containsKey("channelName")) notificationChannelName = asStr(n.get("channelName"), notificationChannelName);
            if (n.containsKey("channelId")) notificationChannelId = asStr(n.get("channelId"), notificationChannelId);
            if (n.containsKey("sticky")) notificationSticky = asBool(n.get("sticky"), notificationSticky);
            if (n.containsKey("priority")) notificationPriority = asInt(n.get("priority"), notificationPriority);
            dirty.add("app.notification");
        }
    }

    @SuppressWarnings("unchecked")
    private void applyHttp(Map<String, Object> m, Set<String> dirty) {
        if (m.containsKey("url")) { url = asStr(m.get("url"), url); dirty.add("http.url"); }
        if (m.containsKey("method")) { method = asStr(m.get("method"), method); dirty.add("http.method"); }
        if (m.containsKey("autoSync")) { autoSync = asBool(m.get("autoSync"), autoSync); dirty.add("http.autoSync"); }
        if (m.containsKey("autoSyncThreshold")) { autoSyncThreshold = asInt(m.get("autoSyncThreshold"), autoSyncThreshold); dirty.add("http.autoSyncThreshold"); }
        if (m.containsKey("batchSync")) { batchSync = asBool(m.get("batchSync"), batchSync); dirty.add("http.batchSync"); }
        if (m.containsKey("maxBatchSize")) { maxBatchSize = asInt(m.get("maxBatchSize"), maxBatchSize); dirty.add("http.maxBatchSize"); }
        if (m.containsKey("httpRootProperty")) { httpRootProperty = asStr(m.get("httpRootProperty"), httpRootProperty); dirty.add("http.rootProperty"); }
        if (m.containsKey("rootProperty")) { httpRootProperty = asStr(m.get("rootProperty"), httpRootProperty); dirty.add("http.rootProperty"); }
        if (m.containsKey("httpTimeout")) { httpTimeout = asInt(m.get("httpTimeout"), httpTimeout); dirty.add("http.timeout"); }
        if (m.containsKey("timeout")) { httpTimeout = asInt(m.get("timeout"), httpTimeout); dirty.add("http.timeout"); }
        if (m.containsKey("disableAutoSyncOnCellular")) { disableAutoSyncOnCellular = asBool(m.get("disableAutoSyncOnCellular"), disableAutoSyncOnCellular); dirty.add("http.disableAutoSyncOnCellular"); }
        if (m.get("headers") instanceof Map) { headers = new HashMap<>((Map<String, Object>) m.get("headers")); dirty.add("http.headers"); }
        if (m.get("params") instanceof Map) { params = new HashMap<>((Map<String, Object>) m.get("params")); dirty.add("http.params"); }
    }

    private void applyActivity(Map<String, Object> m, Set<String> dirty) {
        if (m.containsKey("activityRecognitionInterval")) { activityRecognitionInterval = asLong(m.get("activityRecognitionInterval"), activityRecognitionInterval); dirty.add("activity.interval"); }
        if (m.containsKey("minimumActivityRecognitionConfidence")) { minimumActivityRecognitionConfidence = asInt(m.get("minimumActivityRecognitionConfidence"), minimumActivityRecognitionConfidence); dirty.add("activity.confidence"); }
        if (m.containsKey("disableStopDetection")) { disableStopDetection = asBool(m.get("disableStopDetection"), disableStopDetection); dirty.add("activity.disableStopDetection"); }
        if (m.containsKey("stopDetectionDelay")) { stopDetectionDelay = asInt(m.get("stopDetectionDelay"), stopDetectionDelay); dirty.add("activity.stopDetectionDelay"); }
        if (m.containsKey("disableMotionActivityUpdates")) { disableMotionActivityUpdates = asBool(m.get("disableMotionActivityUpdates"), disableMotionActivityUpdates); dirty.add("activity.disableMotionActivityUpdates"); }
        if (m.containsKey("stopOnStationary")) { stopOnStationary = asBool(m.get("stopOnStationary"), stopOnStationary); dirty.add("activity.stopOnStationary"); }
        if (m.containsKey("motionTriggerDelay")) { motionTriggerDelay = asLong(m.get("motionTriggerDelay"), motionTriggerDelay); dirty.add("activity.motionTriggerDelay"); }
        if (m.containsKey("triggerActivities")) { triggerActivities = asStr(m.get("triggerActivities"), triggerActivities); dirty.add("activity.triggerActivities"); }
    }

    @SuppressWarnings("unchecked")
    private void applyPersistence(Map<String, Object> m, Set<String> dirty) {
        if (m.containsKey("persistMode")) { persistMode = asInt(m.get("persistMode"), persistMode); dirty.add("persistence.persistMode"); }
        if (m.containsKey("maxDaysToPersist")) { maxDaysToPersist = asInt(m.get("maxDaysToPersist"), maxDaysToPersist); dirty.add("persistence.maxDaysToPersist"); }
        if (m.containsKey("maxRecordsToPersist")) { maxRecordsToPersist = asInt(m.get("maxRecordsToPersist"), maxRecordsToPersist); dirty.add("persistence.maxRecordsToPersist"); }
        if (m.containsKey("locationsOrderDirection")) { locationsOrderDirection = asStr(m.get("locationsOrderDirection"), locationsOrderDirection); dirty.add("persistence.locationsOrderDirection"); }
        if (m.containsKey("locationTemplate")) { locationTemplate = asStr(m.get("locationTemplate"), locationTemplate); dirty.add("persistence.locationTemplate"); }
        if (m.containsKey("geofenceTemplate")) { geofenceTemplate = asStr(m.get("geofenceTemplate"), geofenceTemplate); dirty.add("persistence.geofenceTemplate"); }
        if (m.get("extras") instanceof Map) { extras = new HashMap<>((Map<String, Object>) m.get("extras")); dirty.add("persistence.extras"); }
    }

    private void applyLogger(Map<String, Object> m, Set<String> dirty) {
        if (m.containsKey("debug")) { debug = asBool(m.get("debug"), debug); dirty.add("logger.debug"); }
        if (m.containsKey("logLevel")) { logLevel = asInt(m.get("logLevel"), logLevel); dirty.add("logger.logLevel"); }
        if (m.containsKey("logMaxDays")) { logMaxDays = asInt(m.get("logMaxDays"), logMaxDays); dirty.add("logger.logMaxDays"); }
    }

    @SuppressWarnings("unchecked")
    private void applyAuthorization(Map<String, Object> m, Set<String> dirty) {
        if (m.containsKey("strategy")) { authStrategy = asStr(m.get("strategy"), authStrategy); dirty.add("authorization"); }
        if (m.containsKey("accessToken")) { authAccessToken = asStr(m.get("accessToken"), authAccessToken); dirty.add("authorization"); }
        if (m.containsKey("refreshToken")) { authRefreshToken = asStr(m.get("refreshToken"), authRefreshToken); dirty.add("authorization"); }
        if (m.containsKey("refreshUrl")) { authRefreshUrl = asStr(m.get("refreshUrl"), authRefreshUrl); dirty.add("authorization"); }
        if (m.containsKey("expires")) { authExpires = asLong(m.get("expires"), authExpires); dirty.add("authorization"); }
        if (m.get("refreshPayload") instanceof Map) { authRefreshPayload = new HashMap<>((Map<String, Object>) m.get("refreshPayload")); dirty.add("authorization"); }
        if (m.get("refreshHeaders") instanceof Map) { authRefreshHeaders = new HashMap<>((Map<String, Object>) m.get("refreshHeaders")); dirty.add("authorization"); }
    }

    public void setEnabled(boolean v) {
        this.enabled = v;
        prefs.edit().putBoolean(KEY_ENABLED, v).apply();
    }

    public void setIsMoving(boolean v) {
        this.isMoving = v;
        prefs.edit().putBoolean(KEY_IS_MOVING, v).apply();
    }

    public void setTrackingMode(int mode) {
        this.trackingMode = mode;
        prefs.edit().putInt(KEY_TRACKING_MODE, mode).apply();
    }

    public void setSchedulerEnabled(boolean v) {
        this.schedulerEnabled = v;
        prefs.edit().putBoolean(KEY_SCHEDULER, v).apply();
    }

    public void setOdometer(double v) {
        this.odometer = v;
        prefs.edit().putLong(KEY_ODOMETER, Double.doubleToRawLongBits(v)).apply();
    }

    public synchronized Map<String, Object> toStateMap() {
        Map<String, Object> state = new HashMap<>();
        state.put("enabled", enabled);
        state.put("isMoving", isMoving);
        state.put("trackingMode", trackingMode);
        state.put("schedulerEnabled", schedulerEnabled);
        state.put("odometer", odometer);
        state.put("didLaunchInBackground", didLaunchInBackground);
        state.put("didDeviceReboot", didDeviceReboot);
        state.put("isFirstBoot", isFirstBoot);

        Map<String, Object> filter = new HashMap<>();
        filter.put("policy", filterPolicy);
        filter.put("odometerPolicy", filterOdometerPolicy);
        filter.put("useKalman", filterUseKalman);
        filter.put("odometerUseKalmanFilter", filterOdometerUseKalman);
        filter.put("kalmanProfile", filterKalmanProfile);
        filter.put("kalmanDebug", filterKalmanDebug);
        filter.put("filterDebug", filterDebug);
        filter.put("rollingWindow", filterRollingWindow);
        filter.put("burstWindow", filterBurstWindow);
        filter.put("maxBurstDistance", filterMaxBurstDistance);
        filter.put("trackingAccuracyThreshold", filterTrackingAccuracyThreshold);
        filter.put("odometerAccuracyThreshold", filterOdometerAccuracyThreshold);
        filter.put("maxImpliedSpeed", filterMaxImpliedSpeed);

        Map<String, Object> geo = new HashMap<>();
        geo.put("desiredAccuracy", desiredAccuracy);
        geo.put("distanceFilter", distanceFilter);
        geo.put("stationaryRadius", stationaryRadius);
        geo.put("locationUpdateInterval", locationUpdateInterval);
        geo.put("fastestLocationUpdateInterval", fastestLocationUpdateInterval);
        geo.put("locationTimeout", locationTimeout);
        geo.put("deferTime", deferTime);
        geo.put("disableElasticity", disableElasticity);
        geo.put("elasticityMultiplier", elasticityMultiplier);
        geo.put("allowIdenticalLocations", allowIdenticalLocations);
        geo.put("enableTimestampMeta", enableTimestampMeta);
        geo.put("useSignificantChangesOnly", useSignificantChangesOnly);
        geo.put("stopTimeout", stopTimeout);
        geo.put("stopAfterElapsedMinutes", stopAfterElapsedMinutes);
        geo.put("geofenceProximityRadius", geofenceProximityRadius);
        geo.put("geofenceInitialTriggerEntry", geofenceInitialTriggerEntry);
        geo.put("geofenceModeHighAccuracy", geofenceModeHighAccuracy);
        geo.put("filter", filter);
        state.put("geolocation", geo);

        Map<String, Object> notif = new HashMap<>();
        notif.put("title", notificationTitle);
        notif.put("text", notificationText);
        notif.put("channelName", notificationChannelName);
        notif.put("channelId", notificationChannelId);
        notif.put("sticky", notificationSticky);
        notif.put("priority", notificationPriority);

        Map<String, Object> app = new HashMap<>();
        app.put("stopOnTerminate", stopOnTerminate);
        app.put("startOnBoot", startOnBoot);
        app.put("enableHeadless", enableHeadless);
        app.put("heartbeatInterval", heartbeatInterval);
        app.put("preventSuspend", preventSuspend);
        app.put("schedule", new ArrayList<>(schedule));
        app.put("scheduleUseAlarmManager", scheduleUseAlarmManager);
        app.put("notification", notif);
        state.put("app", app);

        Map<String, Object> http = new HashMap<>();
        http.put("url", url);
        http.put("method", method);
        http.put("autoSync", autoSync);
        http.put("autoSyncThreshold", autoSyncThreshold);
        http.put("batchSync", batchSync);
        http.put("maxBatchSize", maxBatchSize);
        http.put("rootProperty", httpRootProperty);
        http.put("timeout", httpTimeout);
        http.put("disableAutoSyncOnCellular", disableAutoSyncOnCellular);
        http.put("headers", new HashMap<>(headers));
        http.put("params", new HashMap<>(params));
        state.put("http", http);

        Map<String, Object> act = new HashMap<>();
        act.put("activityRecognitionInterval", activityRecognitionInterval);
        act.put("minimumActivityRecognitionConfidence", minimumActivityRecognitionConfidence);
        act.put("disableStopDetection", disableStopDetection);
        act.put("stopDetectionDelay", stopDetectionDelay);
        act.put("disableMotionActivityUpdates", disableMotionActivityUpdates);
        act.put("stopOnStationary", stopOnStationary);
        act.put("motionTriggerDelay", motionTriggerDelay);
        act.put("triggerActivities", triggerActivities);
        state.put("activity", act);

        Map<String, Object> pers = new HashMap<>();
        pers.put("persistMode", persistMode);
        pers.put("maxDaysToPersist", maxDaysToPersist);
        pers.put("maxRecordsToPersist", maxRecordsToPersist);
        pers.put("locationsOrderDirection", locationsOrderDirection);
        pers.put("locationTemplate", locationTemplate);
        pers.put("geofenceTemplate", geofenceTemplate);
        pers.put("extras", new HashMap<>(extras));
        state.put("persistence", pers);

        Map<String, Object> log = new HashMap<>();
        log.put("debug", debug);
        log.put("logLevel", logLevel);
        log.put("logMaxDays", logMaxDays);
        state.put("logger", log);

        Map<String, Object> auth = new HashMap<>();
        auth.put("strategy", authStrategy);
        auth.put("accessToken", authAccessToken);
        auth.put("refreshToken", authRefreshToken);
        auth.put("refreshUrl", authRefreshUrl);
        auth.put("expires", authExpires);
        auth.put("refreshPayload", new HashMap<>(authRefreshPayload));
        auth.put("refreshHeaders", new HashMap<>(authRefreshHeaders));
        state.put("authorization", auth);

        // Flat aliases
        state.put("distanceFilter", distanceFilter);
        state.put("desiredAccuracy", desiredAccuracy);
        state.put("stationaryRadius", stationaryRadius);
        state.put("stopTimeout", stopTimeout);
        state.put("stopOnTerminate", stopOnTerminate);
        state.put("startOnBoot", startOnBoot);
        state.put("enableHeadless", enableHeadless);
        state.put("url", url);
        state.put("autoSync", autoSync);
        state.put("batchSync", batchSync);
        state.put("debug", debug);
        state.put("logLevel", logLevel);
        return state;
    }

    private void persistConfig() {
        try {
            prefs.edit().putString(KEY_CONFIG, mapToJson(toStateMap()).toString()).apply();
        } catch (Exception ignored) {
        }
    }

    private void notifyListeners(Set<String> dirty) {
        for (Listener l : listeners) {
            try {
                l.onConfigChanged(dirty);
            } catch (Throwable ignored) {
            }
        }
    }

    public static JSONObject mapToJson(Map<?, ?> map) {
        JSONObject obj = new JSONObject();
        if (map == null) return obj;
        for (Map.Entry<?, ?> e : map.entrySet()) {
            if (e.getKey() == null || e.getValue() == null) continue;
            try {
                Object v = e.getValue();
                if (v instanceof Map) {
                    obj.put(String.valueOf(e.getKey()), mapToJson((Map<?, ?>) v));
                } else if (v instanceof List) {
                    obj.put(String.valueOf(e.getKey()), listToJson((List<?>) v));
                } else {
                    obj.put(String.valueOf(e.getKey()), v);
                }
            } catch (Exception ignored) {
            }
        }
        return obj;
    }

    public static JSONArray listToJson(List<?> list) {
        JSONArray arr = new JSONArray();
        for (Object item : list) {
            if (item instanceof Map) {
                arr.put(mapToJson((Map<?, ?>) item));
            } else if (item instanceof List) {
                arr.put(listToJson((List<?>) item));
            } else {
                arr.put(item);
            }
        }
        return arr;
    }

    public static Map<String, Object> jsonToMap(JSONObject obj) {
        Map<String, Object> map = new HashMap<>();
        if (obj == null) return map;
        Iterator<String> keys = obj.keys();
        while (keys.hasNext()) {
            String k = keys.next();
            Object v = obj.opt(k);
            if (v == null || v == JSONObject.NULL) continue;
            if (v instanceof JSONObject) {
                map.put(k, jsonToMap((JSONObject) v));
            } else if (v instanceof JSONArray) {
                map.put(k, jsonToList((JSONArray) v));
            } else {
                map.put(k, v);
            }
        }
        return map;
    }

    public static List<Object> jsonToList(JSONArray arr) {
        List<Object> list = new ArrayList<>();
        for (int i = 0; i < arr.length(); i++) {
            Object v = arr.opt(i);
            if (v instanceof JSONObject) {
                list.add(jsonToMap((JSONObject) v));
            } else if (v instanceof JSONArray) {
                list.add(jsonToList((JSONArray) v));
            } else {
                list.add(v);
            }
        }
        return list;
    }

    public static int asInt(Object v, int fallback) {
        if (v instanceof Number) return ((Number) v).intValue();
        if (v instanceof String) {
            try { return Integer.parseInt((String) v); } catch (Exception ignored) {}
        }
        return fallback;
    }

    public static long asLong(Object v, long fallback) {
        if (v instanceof Number) return ((Number) v).longValue();
        if (v instanceof String) {
            try { return Long.parseLong((String) v); } catch (Exception ignored) {}
        }
        return fallback;
    }

    public static double asDouble(Object v, double fallback) {
        if (v instanceof Number) return ((Number) v).doubleValue();
        if (v instanceof String) {
            try { return Double.parseDouble((String) v); } catch (Exception ignored) {}
        }
        return fallback;
    }

    public static boolean asBool(Object v, boolean fallback) {
        if (v instanceof Boolean) return (Boolean) v;
        if (v instanceof Number) return ((Number) v).intValue() != 0;
        if (v instanceof String) return Boolean.parseBoolean((String) v);
        return fallback;
    }

    public static String asStr(Object v, String fallback) {
        return v instanceof String ? (String) v : fallback;
    }
}
