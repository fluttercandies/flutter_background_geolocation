package com.fluttercandies.background_geolocation;

import android.app.Activity;
import android.app.Application;
import android.content.Context;
import android.os.Bundle;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import com.fluttercandies.background_geolocation.engine.BGEventBus;
import com.fluttercandies.background_geolocation.engine.BGGeoEngine;
import com.fluttercandies.background_geolocation.engine.ConfigStore;
import com.fluttercandies.background_geolocation.engine.SystemServices;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.EventChannel;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;
import io.flutter.plugin.common.PluginRegistry;

/**
 * Pure open-source Android MethodChannel & 16-EventChannel Flutter bridge.
 * Pure Java background geolocation engine module.
 */
public class BackgroundGeolocationModule implements MethodChannel.MethodCallHandler, Application.ActivityLifecycleCallbacks, PluginRegistry.RequestPermissionsResultListener {
    public static final String PLUGIN_ID = "com.fluttercandies/background_geolocation";
    private static final String METHOD_CHANNEL_NAME = PLUGIN_ID + "/methods";

    private static volatile BackgroundGeolocationModule sInstance;

    public static BackgroundGeolocationModule getInstance() {
        if (sInstance == null) {
            synchronized (BackgroundGeolocationModule.class) {
                if (sInstance == null) sInstance = new BackgroundGeolocationModule();
            }
        }
        return sInstance;
    }

    private final Map<BinaryMessenger, MethodChannel> methodChannels = new HashMap<>();
    private final Map<BinaryMessenger, List<BusStreamHandler>> streamHandlers = new HashMap<>();
    private Context appContext;
    private Activity currentActivity;

    void onAttachedToEngine(Context context, BinaryMessenger messenger) {
        this.appContext = context.getApplicationContext();
        BGGeoEngine.getInstance(this.appContext);
        HeadlessTask.getInstance().init(this.appContext);

        MethodChannel ch = new MethodChannel(messenger, METHOD_CHANNEL_NAME);
        ch.setMethodCallHandler(this);
        methodChannels.put(messenger, ch);
        registerStreams(messenger);
    }

    void onDetachedFromEngine(BinaryMessenger messenger) {
        MethodChannel ch = methodChannels.remove(messenger);
        if (ch != null) ch.setMethodCallHandler(null);
        List<BusStreamHandler> handlers = streamHandlers.remove(messenger);
        if (handlers != null) {
            for (BusStreamHandler h : handlers) h.onCancel(null);
        }
    }

    void setActivity(@Nullable Activity activity) {
        if (activity != null) {
            if (currentActivity != null && currentActivity != activity) {
                currentActivity.getApplication().unregisterActivityLifecycleCallbacks(this);
            }
            currentActivity = activity;
            activity.getApplication().registerActivityLifecycleCallbacks(this);
            HeadlessTask.getInstance().setMainActivityAttached(true);
            if (appContext != null) {
                BGGeoEngine.getInstance(appContext).sys.setActivity(activity);
            }
        } else {
            if (currentActivity != null) {
                currentActivity.getApplication().unregisterActivityLifecycleCallbacks(this);
                currentActivity = null;
            }
            HeadlessTask.getInstance().setMainActivityAttached(false);
            if (appContext != null) {
                BGGeoEngine.getInstance(appContext).sys.setActivity(null);
            }
        }
    }

    void reattachActivity(Activity activity) {
        setActivity(activity);
    }

    @Override
    public boolean onRequestPermissionsResult(int requestCode, @NonNull String[] permissions, @NonNull int[] grantResults) {
        if (appContext != null) {
            return BGGeoEngine.getInstance(appContext).sys.onRequestPermissionsResult(requestCode, permissions, grantResults);
        }
        return false;
    }

    private void registerStreams(BinaryMessenger messenger) {
        String[] events = new String[]{
                BGEventBus.LOCATION, BGEventBus.MOTIONCHANGE, BGEventBus.LOCATIONFILTER,
                BGEventBus.ACTIVITYCHANGE, BGEventBus.PROVIDERCHANGE, BGEventBus.GEOFENCESCHANGE,
                BGEventBus.GEOFENCE, BGEventBus.HEARTBEAT, BGEventBus.HTTP,
                BGEventBus.SCHEDULE, BGEventBus.POWERSAVECHANGE, BGEventBus.CONNECTIVITYCHANGE,
                BGEventBus.ENABLEDCHANGE, BGEventBus.NOTIFICATIONACTION, BGEventBus.AUTHORIZATION,
                BGEventBus.WATCH_POSITION
        };
        List<BusStreamHandler> list = new ArrayList<>();
        for (String name : events) {
            BusStreamHandler h = new BusStreamHandler(name);
            new EventChannel(messenger, PLUGIN_ID + "/events/" + name).setStreamHandler(h);
            list.add(h);
        }
        streamHandlers.put(messenger, list);
    }

    private static final class BusStreamHandler implements EventChannel.StreamHandler {
        private final String eventName;
        private AutoCloseable sub;
        private volatile EventChannel.EventSink sink;

        BusStreamHandler(String eventName) {
            this.eventName = eventName;
        }

        @Override
        public void onListen(Object args, EventChannel.EventSink eventSink) {
            this.sink = eventSink;
            this.sub = BGEventBus.getInstance().on(eventName, payload -> {
                EventChannel.EventSink s = this.sink;
                if (s != null) {
                    BGGeoEngine.getUiHandler().post(() -> s.success(payload));
                }
            });
        }

        @Override
        public void onCancel(Object args) {
            this.sink = null;
            if (sub != null) {
                try { sub.close(); } catch (Exception ignored) {}
                sub = null;
            }
        }
    }

    @Override
    @SuppressWarnings("unchecked")
    public void onMethodCall(@NonNull MethodCall call, @NonNull final MethodChannel.Result result) {
        if (appContext == null) {
            result.error("NO_CONTEXT", "Plugin context not attached", null);
            return;
        }
        final BGGeoEngine engine = BGGeoEngine.getInstance(appContext);
        final String method = call.method;
        final Object args = call.arguments;

        BGGeoEngine.getThreadPool().execute(() -> {
            try {
                switch (method) {
                    case "ready": {
                        Map<String, Object> params = args instanceof Map ? (Map<String, Object>) args : null;
                        postSuccess(result, engine.ready(params));
                        break;
                    }
                    case "reset": {
                        Map<String, Object> params = args instanceof Map ? (Map<String, Object>) args : null;
                        engine.config.reset(params);
                        postSuccess(result, engine.config.toStateMap());
                        break;
                    }
                    case "setConfig": {
                        if (!(args instanceof Map)) {
                            postError(result, "Invalid config map", "Invalid config map", null);
                            return;
                        }
                        engine.config.applyMap((Map<String, Object>) args, true);
                        postSuccess(result, engine.config.toStateMap());
                        break;
                    }
                    case "getState": {
                        postSuccess(result, engine.config.toStateMap());
                        break;
                    }
                    case "start": {
                        postSuccess(result, engine.start());
                        break;
                    }
                    case "startGeofences": {
                        postSuccess(result, engine.startGeofences());
                        break;
                    }
                    case "stop": {
                        postSuccess(result, engine.stop());
                        break;
                    }
                    case "startSchedule": {
                        postSuccess(result, engine.startSchedule());
                        break;
                    }
                    case "stopSchedule": {
                        postSuccess(result, engine.stopSchedule());
                        break;
                    }
                    case "changePace": {
                        boolean isMoving = ConfigStore.asBool(args, false);
                        engine.tracking.changePace(isMoving);
                        postSuccess(result, engine.config.toStateMap());
                        break;
                    }
                    case "getCurrentPosition": {
                        Map<String, Object> opts = args instanceof Map ? (Map<String, Object>) args : null;
                        try {
                            postSuccess(result, engine.tracking.getCurrentPosition(opts));
                        } catch (IllegalStateException e) {
                            String code = (e.getMessage() != null && e.getMessage().matches("\\d+")) ? e.getMessage() : "408";
                            postError(result, code, null, null);
                        }
                        break;
                    }
                    case "watchPosition": {
                        Map<String, Object> opts = args instanceof Map ? (Map<String, Object>) args : null;
                        postSuccess(result, engine.tracking.watchPosition(opts));
                        break;
                    }
                    case "stopWatchPosition": {
                        int watchId = ConfigStore.asInt(args, -1);
                        engine.tracking.stopWatchPosition(watchId);
                        postSuccess(result, true);
                        break;
                    }
                    case "getOdometer": {
                        postSuccess(result, engine.config.odometer);
                        break;
                    }
                    case "setOdometer": {
                        postSuccess(result, engine.tracking.setOdometer(ConfigStore.asDouble(args, 0.0)));
                        break;
                    }
                    case "getLocations": {
                        int limit = -1, offset = 0;
                        String order = "";
                        if (args instanceof Map) {
                            Map<String, Object> q = (Map<String, Object>) args;
                            limit = ConfigStore.asInt(q.get("limit"), -1);
                            offset = ConfigStore.asInt(q.get("offset"), 0);
                            int page = ConfigStore.asInt(q.get("page"), -1);
                            if (page >= 1 && limit > 0) offset = (page - 1) * limit;
                            order = ConfigStore.asStr(q.get("order"), "");
                        }
                        postSuccess(result, engine.db.getLocations(limit, offset, order));
                        break;
                    }
                    case "insertLocation": {
                        if (!(args instanceof Map)) {
                            postError(result, "insertLocation params must contain location.timestamp",
                                    "insertLocation params must contain location.timestamp", null);
                            return;
                        }
                        postSuccess(result, engine.insertLocation((Map<String, Object>) args));
                        break;
                    }
                    case "getCount": {
                        postSuccess(result, engine.db.getLocationCount());
                        break;
                    }
                    case "destroyLocations": {
                        postSuccess(result, engine.db.destroyLocations());
                        break;
                    }
                    case "destroyLocation": {
                        boolean ok = engine.db.destroyLocation(ConfigStore.asStr(args, ""));
                        if (!ok) {
                            postError(result, "Failed to destroy location", "Failed to destroy location", null);
                            return;
                        }
                        postSuccess(result, true);
                        break;
                    }
                    case "sync": {
                        postSuccess(result, engine.httpService.flush(true));
                        break;
                    }
                    case "addGeofence": {
                        if (!(args instanceof Map)) {
                            postError(result, "Invalid geofence map", "Invalid geofence map", null);
                            return;
                        }
                        engine.geofenceManager.addGeofence((Map<String, Object>) args);
                        postSuccess(result, true);
                        break;
                    }
                    case "addGeofences": {
                        if (!(args instanceof List) || ((List<?>) args).isEmpty()) {
                            postError(result, "No Geofences provided", "No Geofences provided", null);
                            return;
                        }
                        List<Map<String, Object>> list = new ArrayList<>();
                        for (Object item : (List<?>) args) {
                            if (item instanceof Map) list.add((Map<String, Object>) item);
                        }
                        engine.geofenceManager.addGeofences(list);
                        postSuccess(result, true);
                        break;
                    }
                    case "removeGeofence": {
                        engine.geofenceManager.removeGeofence(ConfigStore.asStr(args, ""));
                        postSuccess(result, true);
                        break;
                    }
                    case "removeGeofences": {
                        if (args instanceof List) {
                            List<String> ids = new ArrayList<>();
                            for (Object o : (List<?>) args) ids.add(String.valueOf(o));
                            engine.geofenceManager.removeGeofences(ids);
                        } else {
                            engine.geofenceManager.removeGeofences(null);
                        }
                        postSuccess(result, true);
                        break;
                    }
                    case "getGeofences": {
                        postSuccess(result, engine.getGeofences());
                        break;
                    }
                    case "getGeofence": {
                        postSuccess(result, engine.getGeofence(ConfigStore.asStr(args, "")));
                        break;
                    }
                    case "geofenceExists": {
                        postSuccess(result, engine.db.geofenceExists(ConfigStore.asStr(args, "")));
                        break;
                    }
                    case "startBackgroundTask": {
                        postSuccess(result, engine.startBackgroundTask());
                        break;
                    }
                    case "finish": {
                        int id = ConfigStore.asInt(args, 0);
                        engine.finishBackgroundTask(id);
                        postSuccess(result, id);
                        break;
                    }
                    case "registerHeadlessTask": {
                        if (args instanceof List) {
                            postSuccess(result, HeadlessTask.register(appContext, (List<Object>) args));
                        } else {
                            postSuccess(result, false);
                        }
                        break;
                    }
                    case "initialized": {
                        postSuccess(result, true);
                        break;
                    }
                    case "requestPermission": {
                        String selector = args instanceof String ? (String) args : null;
                        BGGeoEngine.getUiHandler().post(() -> engine.sys.requestPermissionAsync(selector, status -> {
                            if (status == SystemServices.AUTH_ALWAYS || status == SystemServices.AUTH_WHEN_IN_USE) {
                                postSuccess(result, status);
                            } else {
                                postError(result, "DENIED", null, status);
                            }
                        }));
                        break;
                    }
                    case "requestTemporaryFullAccuracy": {
                        postSuccess(result, engine.sys.hasFineLocation() ? 0 : 1);
                        break;
                    }
                    case "getProviderState": {
                        postSuccess(result, engine.sys.getProviderState());
                        break;
                    }
                    case "isPowerSaveMode": {
                        postSuccess(result, engine.sys.isPowerSaveMode());
                        break;
                    }
                    case "isIgnoringBatteryOptimizations": {
                        postSuccess(result, engine.sys.isIgnoringBatteryOptimizations());
                        break;
                    }
                    case "requestSettings": {
                        Map<String, Object> m = new HashMap<>(engine.sys.getDeviceInfoMap());
                        m.put("seen", false);
                        m.put("lastSeenAt", 0L);
                        postSuccess(result, m);
                        break;
                    }
                    case "showSettings": {
                        String action = args instanceof String ? (String) args : "";
                        postSuccess(result, engine.sys.showSettings(action));
                        break;
                    }
                    case "getSensors": {
                        postSuccess(result, engine.sys.getSensorsMap());
                        break;
                    }
                    case "getDeviceInfo": {
                        postSuccess(result, engine.sys.getDeviceInfoMap());
                        break;
                    }
                    case "getLog": {
                        long start = 0, end = 0;
                        int limit = 0, order = 1;
                        if (args instanceof Map) {
                            Map<String, Object> q = (Map<String, Object>) args;
                            start = ConfigStore.asLong(q.get("start"), 0);
                            end = ConfigStore.asLong(q.get("end"), 0);
                            limit = ConfigStore.asInt(q.get("limit"), 0);
                            order = ConfigStore.asInt(q.get("order"), 1);
                        }
                        postSuccess(result, engine.db.getLog(start, end, limit, order));
                        break;
                    }
                    case "destroyLog": {
                        postSuccess(result, engine.db.destroyLog());
                        break;
                    }
                    case "uploadLog": {
                        if (!(args instanceof List) || ((List<?>) args).isEmpty()) {
                            postError(result, "uploadLog requires url", "uploadLog requires url", null);
                            return;
                        }
                        List<?> list = (List<?>) args;
                        String url = String.valueOf(list.get(0));
                        boolean ok = engine.httpService.uploadLog(url, engine.db.getLog(0, 0, 0, 1));
                        if (!ok) {
                            postError(result, "Failed to upload log", "Failed to upload log", null);
                            return;
                        }
                        postSuccess(result, true);
                        break;
                    }
                    case "emailLog": {
                        postError(result, "emailLog requires a mail client; use uploadLog or getLog",
                                "emailLog requires a mail client; use uploadLog or getLog", null);
                        break;
                    }
                    case "log": {
                        if (args instanceof List && ((List<?>) args).size() >= 2) {
                            List<?> list = (List<?>) args;
                            String lvl = String.valueOf(list.get(0)).toLowerCase();
                            int l = "error".equals(lvl) ? 1 : ("warn".equals(lvl) ? 2 : ("debug".equals(lvl) ? 4 : ("verbose".equals(lvl) ? 5 : 3)));
                            engine.db.log(l, "Dart", String.valueOf(list.get(1)));
                        }
                        postSuccess(result, true);
                        break;
                    }
                    case "playSound":
                    case "registerPlugin": {
                        postSuccess(result, true);
                        break;
                    }
                    default: {
                        BGGeoEngine.getUiHandler().post(result::notImplemented);
                        break;
                    }
                }
            } catch (Exception e) {
                String msg = e.getMessage() != null ? e.getMessage() : e.toString();
                postError(result, msg, msg, null);
            }
        });
    }

    private void postSuccess(final MethodChannel.Result result, final Object value) {
        BGGeoEngine.getUiHandler().post(() -> result.success(value));
    }

    private void postError(final MethodChannel.Result result, final String code, final String message, final Object details) {
        BGGeoEngine.getUiHandler().post(() -> result.error(code, message, details));
    }

    @Override public void onActivityCreated(@NonNull Activity a, @Nullable Bundle b) {}
    @Override public void onActivityStarted(@NonNull Activity a) {}
    @Override public void onActivityResumed(@NonNull Activity a) {}
    @Override public void onActivityPaused(@NonNull Activity a) {}
    @Override public void onActivityStopped(@NonNull Activity a) {}
    @Override public void onActivitySaveInstanceState(@NonNull Activity a, @NonNull Bundle b) {}

    @Override
    public void onActivityDestroyed(@NonNull Activity activity) {
        if (activity == currentActivity && appContext != null) {
            BGGeoEngine.getInstance(appContext).tracking.onActivityDestroy();
            HeadlessTask.getInstance().setMainActivityAttached(false);
        }
    }
}
