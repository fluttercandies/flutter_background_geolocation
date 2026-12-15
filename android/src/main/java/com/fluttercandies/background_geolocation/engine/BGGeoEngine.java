package com.fluttercandies.background_geolocation.engine;

import android.content.Context;
import android.os.Handler;
import android.os.Looper;
import android.os.PowerManager;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.atomic.AtomicInteger;

/**
 * Process-wide open-source Android BackgroundGeolocation engine facade.
 */
public final class BGGeoEngine {
    public static final String TAG = "BGGeo";
    private static volatile BGGeoEngine INSTANCE;
    private static final ExecutorService POOL = Executors.newCachedThreadPool();
    private static final Handler UI_HANDLER = new Handler(Looper.getMainLooper());

    public final Context context;
    public final ConfigStore config;
    public final DataStore db;
    public final SystemServices sys;
    public final ScheduleManager scheduleManager;
    public final GeofenceManager geofenceManager;
    public final MotionDetector motionDetector;
    public final HttpSyncService httpService;
    public final TrackingService tracking;

    private final AtomicInteger bgTaskSeq = new AtomicInteger(0);
    private final Map<Integer, PowerManager.WakeLock> wakeLocks = new ConcurrentHashMap<>();
    private volatile boolean readyCalled = false;

    private BGGeoEngine(Context appContext) {
        this.context = appContext.getApplicationContext();
        this.config = new ConfigStore(this.context);
        this.db = new DataStore(this.context, this.config);
        this.sys = new SystemServices(this.context, this.config);
        this.scheduleManager = new ScheduleManager(this.config);
        this.geofenceManager = new GeofenceManager(this.context, this.config, this.db, this.sys);
        this.motionDetector = new MotionDetector(this.context, this.config);
        this.httpService = new HttpSyncService(this.context, this.config, this.db);
        this.tracking = new TrackingService(
                this.context, this.config, this.db, this.geofenceManager,
                this.motionDetector, this.httpService, this.scheduleManager, this.sys);
        this.httpService.setRpcHandler(this::executeRpc);
    }

    public static BGGeoEngine getInstance(Context context) {
        if (INSTANCE == null) {
            synchronized (BGGeoEngine.class) {
                if (INSTANCE == null) {
                    INSTANCE = new BGGeoEngine(context);
                }
            }
        }
        return INSTANCE;
    }

    public static ExecutorService getThreadPool() {
        return POOL;
    }

    public static Handler getUiHandler() {
        return UI_HANDLER;
    }

    public Map<String, Object> ready(Map<String, Object> params) {
        if (params != null) {
            boolean shouldReset = ConfigStore.asBool(params.get("reset"), true);
            if (shouldReset || config.isFirstBoot || !readyCalled) {
                config.applyMap(params, true);
            }
        }
        readyCalled = true;
        BGEventBus.getInstance().emit(BGEventBus.PROVIDERCHANGE, sys.getProviderState());
        if (config.schedulerEnabled && !config.schedule.isEmpty()) {
            startSchedule();
        } else if (config.enabled) {
            tracking.start(config.trackingMode);
        }
        return config.toStateMap();
    }

    public Map<String, Object> start() {
        tracking.start(1);
        return config.toStateMap();
    }

    public Map<String, Object> startGeofences() {
        tracking.start(0);
        return config.toStateMap();
    }

    public Map<String, Object> stop() {
        tracking.stop();
        return config.toStateMap();
    }

    public Map<String, Object> startSchedule() {
        boolean ok = scheduleManager.startSchedule((shouldEnable, mode) -> {
            if (shouldEnable) {
                tracking.start(mode);
            } else {
                tracking.stop();
            }
            BGEventBus.getInstance().emit(BGEventBus.SCHEDULE, config.toStateMap());
        });
        if (!ok) {
            throw new IllegalStateException("Failed to start schedule.  Did you configure a #schedule?");
        }
        return config.toStateMap();
    }

    public Map<String, Object> stopSchedule() {
        scheduleManager.stopSchedule();
        return config.toStateMap();
    }

    public String insertLocation(Map<String, Object> params) {
        String ts = ConfigStore.asStr(params.get("timestamp"), "");
        if (ts.isEmpty()) {
            throw new IllegalArgumentException("insertLocation params must contain location.timestamp");
        }
        String uuid = ConfigStore.asStr(params.get("uuid"), "");
        if (uuid.isEmpty()) {
            uuid = UUID.randomUUID().toString();
            params.put("uuid", uuid);
        }
        db.insertLocation(uuid, ts, ConfigStore.mapToJson(params).toString());
        if (config.autoSync && !config.url.isEmpty()) {
            POOL.execute(() -> {
                try { httpService.flush(false); } catch (Exception ignored) {}
            });
        }
        return uuid;
    }

    public List<Map<String, Object>> getGeofences() {
        List<DataStore.GeofenceRecord> all = db.getAllGeofences();
        List<Map<String, Object>> out = new ArrayList<>(all.size());
        for (DataStore.GeofenceRecord g : all) out.add(g.toMap());
        return out;
    }

    public Map<String, Object> getGeofence(String identifier) {
        DataStore.GeofenceRecord g = db.getGeofence(identifier);
        if (g == null) throw new IllegalStateException("404");
        return g.toMap();
    }

    public int startBackgroundTask() {
        int id = bgTaskSeq.incrementAndGet();
        try {
            PowerManager pm = (PowerManager) context.getSystemService(Context.POWER_SERVICE);
            if (pm != null) {
                PowerManager.WakeLock wl = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "BGGeo:Task" + id);
                wl.setReferenceCounted(false);
                wl.acquire(180000L);
                wakeLocks.put(id, wl);
            }
        } catch (Exception ignored) {
        }
        return id;
    }

    public void finishBackgroundTask(int id) {
        PowerManager.WakeLock wl = wakeLocks.remove(id);
        if (wl != null && wl.isHeld()) {
            try { wl.release(); } catch (Exception ignored) {}
        }
    }

    private void executeRpc(JSONArray commands) {
        for (int i = 0; i < commands.length(); i++) {
            JSONArray cmd = commands.optJSONArray(i);
            if (cmd == null || cmd.length() == 0) continue;
            String name = cmd.optString(0, "");
            Object arg = cmd.length() > 1 ? cmd.opt(1) : null;
            db.log(3, "RPC", "Executing server command: " + name);
            if ("setConfig".equals(name) && arg instanceof JSONObject) {
                config.applyMap(ConfigStore.jsonToMap((JSONObject) arg), true);
            } else if ("stop".equals(name)) {
                stop();
            } else if ("start".equals(name)) {
                start();
            } else if ("startGeofences".equals(name)) {
                startGeofences();
            } else if ("changePace".equals(name)) {
                boolean target = ConfigStore.asBool(arg, false);
                if (config.isMoving != target) {
                    tracking.changePace(target);
                }
            } else if ("sync".equals(name)) {
                POOL.execute(() -> {
                    try { httpService.flush(true); } catch (Exception ignored) {}
                });
            } else if ("uploadLog".equals(name) && arg instanceof String) {
                String url = (String) arg;
                POOL.execute(() -> httpService.uploadLog(url, db.getLog(0, 0, 0, 1)));
            }
        }
    }
}
