package com.fluttercandies.background_geolocation;

import android.content.Context;
import android.content.SharedPreferences;
import android.content.res.AssetManager;
import android.util.Log;

import androidx.annotation.NonNull;

import com.fluttercandies.background_geolocation.engine.BGEventBus;
import com.fluttercandies.background_geolocation.engine.BGGeoEngine;
import com.fluttercandies.background_geolocation.engine.ConfigStore;

import org.json.JSONException;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.concurrent.atomic.AtomicBoolean;

import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.embedding.engine.dart.DartExecutor;
import io.flutter.embedding.engine.loader.ApplicationInfoLoader;
import io.flutter.embedding.engine.loader.FlutterApplicationInfo;
import io.flutter.plugin.common.JSONMethodCodec;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;
import io.flutter.view.FlutterCallbackInformation;

/**
 * Open-source Android HeadlessTask runner using FlutterEngine + FlutterCallbackInformation.
 * Includes stale-engine and unresolved-callback guards.
 */
public class HeadlessTask {
    private static final String KEY_REGISTRATION_CALLBACK_ID = "registrationCallbackId";
    private static final String KEY_CLIENT_CALLBACK_ID = "clientCallbackId";

    private static volatile HeadlessTask sInstance;
    private static volatile long sUnresolvedRegistrationCallbackId = -1L;
    private static MethodChannel sDispatchChannel;
    private static FlutterEngine sBackgroundFlutterEngine;
    private static final AtomicBoolean sHeadlessTaskRegistered = new AtomicBoolean(false);

    private static final class QueuedEvent {
        final String name;
        final Object params;

        QueuedEvent(String name, Object params) {
            this.name = name;
            this.params = params;
        }
    }

    private Context mContext;
    private volatile boolean mMainActivityAttached = false;
    private long mRegistrationCallbackId = -1L;
    private long mClientCallbackId = -1L;
    private final List<QueuedEvent> mEvents = new ArrayList<>();
    private final AtomicBoolean mSubscribed = new AtomicBoolean(false);

    public static HeadlessTask getInstance() {
        if (sInstance == null) {
            synchronized (HeadlessTask.class) {
                if (sInstance == null) sInstance = new HeadlessTask();
            }
        }
        return sInstance;
    }

    public void init(Context context) {
        mContext = context.getApplicationContext();
        if (mSubscribed.compareAndSet(false, true)) {
            String[] events = new String[]{
                    BGEventBus.LOCATION, BGEventBus.MOTIONCHANGE, BGEventBus.HTTP,
                    BGEventBus.PROVIDERCHANGE, BGEventBus.ACTIVITYCHANGE, BGEventBus.LOCATIONFILTER,
                    BGEventBus.SCHEDULE, BGEventBus.BOOT, BGEventBus.GEOFENCE,
                    BGEventBus.GEOFENCESCHANGE, BGEventBus.HEARTBEAT, BGEventBus.CONNECTIVITYCHANGE,
                    BGEventBus.POWERSAVECHANGE, BGEventBus.ENABLEDCHANGE, BGEventBus.AUTHORIZATION,
                    BGEventBus.TERMINATE
            };
            for (final String name : events) {
                BGEventBus.getInstance().on(name, payload -> onEngineEvent(name, payload));
            }
        }
    }

    public void setMainActivityAttached(boolean attached) {
        mMainActivityAttached = attached;
        if (attached) {
            destroyBackgroundIsolate();
        }
    }

    static boolean register(final Context context, final List<Object> callbacks) {
        if (callbacks == null || callbacks.size() < 2) return false;
        BGGeoEngine.getThreadPool().execute(() -> {
            SharedPreferences prefs = context.getSharedPreferences(HeadlessTask.class.getName(), Context.MODE_PRIVATE);
            long cb1 = ConfigStore.asLong(callbacks.get(0), -1L);
            long cb2 = ConfigStore.asLong(callbacks.get(1), -1L);
            prefs.edit()
                    .putLong(KEY_REGISTRATION_CALLBACK_ID, cb1)
                    .putLong(KEY_CLIENT_CALLBACK_ID, cb2)
                    .apply();
            HeadlessTask inst = getInstance();
            inst.mRegistrationCallbackId = cb1;
            inst.mClientCallbackId = cb2;
            sUnresolvedRegistrationCallbackId = -1L;
        });
        return true;
    }

    static synchronized void destroyBackgroundIsolate() {
        if (sBackgroundFlutterEngine != null) {
            Log.d(BGGeoEngine.TAG, "[HeadlessTask] destroying background isolate (main engine attaching)");
            sBackgroundFlutterEngine.destroy();
            sBackgroundFlutterEngine = null;
        }
        sHeadlessTaskRegistered.set(false);
        sDispatchChannel = null;
    }

    private void onEngineEvent(String eventName, Object payload) {
        if (mContext == null || mMainActivityAttached) return;
        BGGeoEngine engine = BGGeoEngine.getInstance(mContext);
        if (!engine.config.enableHeadless) return;
        synchronized (mEvents) {
            mEvents.add(new QueuedEvent(eventName, payload));
        }
        BGGeoEngine.getUiHandler().post(this::dispatch);
    }

    private void onMethodCall(FlutterEngine engine, MethodCall call, @NonNull MethodChannel.Result result) {
        if ("initialized".equalsIgnoreCase(call.method)) {
            if (engine != sBackgroundFlutterEngine) {
                result.success(null);
                return;
            }
            sHeadlessTaskRegistered.set(true);
            dispatch();
            result.success(true);
        } else {
            result.notImplemented();
        }
    }

    private void dispatch() {
        if (mContext == null) return;
        if (mRegistrationCallbackId == -1L || mClientCallbackId == -1L) {
            SharedPreferences prefs = mContext.getSharedPreferences(HeadlessTask.class.getName(), Context.MODE_PRIVATE);
            mRegistrationCallbackId = prefs.getLong(KEY_REGISTRATION_CALLBACK_ID, -1L);
            mClientCallbackId = prefs.getLong(KEY_CLIENT_CALLBACK_ID, -1L);
        }
        if (mRegistrationCallbackId == -1L || mClientCallbackId == -1L) {
            dropEvents("headless callbacks not registered");
            return;
        }
        if (sBackgroundFlutterEngine == null) {
            sHeadlessTaskRegistered.set(false);
            startBackgroundIsolate();
            if (sBackgroundFlutterEngine == null) return;
        }
        if (!sHeadlessTaskRegistered.get() || sDispatchChannel == null) {
            return;
        }
        MethodChannel ch = sDispatchChannel;
        synchronized (mEvents) {
            for (QueuedEvent ev : mEvents) {
                JSONObject resp = new JSONObject();
                try {
                    resp.put("callbackId", mClientCallbackId);
                    resp.put("event", ev.name);
                    resp.put("params", ev.params instanceof Map ? ConfigStore.mapToJson((Map<?, ?>) ev.params) : ev.params);
                    ch.invokeMethod("", resp);
                } catch (JSONException | IllegalStateException e) {
                    Log.w(BGGeoEngine.TAG, "[HeadlessTask] dispatch failed: " + e.getMessage());
                }
            }
            mEvents.clear();
        }
    }

    private void startBackgroundIsolate() {
        if (sBackgroundFlutterEngine != null || mContext == null) return;
        if (mRegistrationCallbackId == sUnresolvedRegistrationCallbackId) {
            dropEvents("headless callback not found: " + mRegistrationCallbackId);
            return;
        }
        FlutterApplicationInfo info = ApplicationInfoLoader.load(mContext);
        if (info.flutterAssetsDir == null) return;

        AssetManager assets = mContext.getAssets();
        final FlutterEngine engine = new FlutterEngine(mContext);
        sBackgroundFlutterEngine = engine;
        DartExecutor executor = engine.getDartExecutor();
        sDispatchChannel = new MethodChannel(executor, BackgroundGeolocationModule.PLUGIN_ID + "/headless", JSONMethodCodec.INSTANCE);
        sDispatchChannel.setMethodCallHandler((call, result) -> onMethodCall(engine, call, result));

        FlutterCallbackInformation cbInfo = FlutterCallbackInformation.lookupCallbackInformation(mRegistrationCallbackId);
        if (cbInfo == null) {
            sDispatchChannel = null;
            engine.destroy();
            sBackgroundFlutterEngine = null;
            sUnresolvedRegistrationCallbackId = mRegistrationCallbackId;
            dropEvents("failed to find callback: " + mRegistrationCallbackId);
            return;
        }
        executor.executeDartCallback(new DartExecutor.DartCallback(assets, info.flutterAssetsDir, cbInfo));
    }

    private void dropEvents(String reason) {
        synchronized (mEvents) {
            Log.e(BGGeoEngine.TAG, "[HeadlessTask] " + reason + "; dropping " + mEvents.size() + " event(s)");
            mEvents.clear();
        }
    }
}
