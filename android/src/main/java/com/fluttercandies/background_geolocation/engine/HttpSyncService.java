package com.fluttercandies.background_geolocation.engine;

import android.content.Context;
import android.net.ConnectivityManager;
import android.net.Network;
import android.net.NetworkCapabilities;
import android.net.NetworkRequest;

import androidx.annotation.NonNull;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;

import okhttp3.MediaType;
import okhttp3.OkHttpClient;
import okhttp3.Request;
import okhttp3.RequestBody;
import okhttp3.Response;

/**
 * Offline-first OkHttp sync engine:
 * row-locked single/batch upload, delete-on-2xx, connectivity recovery auto-flush,
 * 401/403 JWT/SAS token refresh, and server-to-client RPC.
 */
public final class HttpSyncService {
    private static final MediaType JSON = MediaType.parse("application/json; charset=utf-8");
    private static final MediaType TEXT = MediaType.parse("text/plain; charset=utf-8");

    public interface RpcHandler {
        void onRpcCommands(JSONArray commands);
    }

    private final Context context;
    private final ConfigStore config;
    private final DataStore db;
    private final AtomicBoolean busy = new AtomicBoolean(false);
    private volatile boolean connected = true;
    private volatile OkHttpClient client;
    private ConnectivityManager.NetworkCallback netCallback;
    private RpcHandler rpcHandler;

    public HttpSyncService(Context context, ConfigStore config, DataStore db) {
        this.context = context.getApplicationContext();
        this.config = config;
        this.db = db;
        rebuildClient();
        config.addListener(dirty -> {
            if (dirty.contains("http.timeout") || dirty.contains("*")) {
                rebuildClient();
            }
        });
    }

    private void rebuildClient() {
        int timeout = Math.max(5000, config.httpTimeout);
        this.client = new OkHttpClient.Builder()
                .connectTimeout(timeout, TimeUnit.MILLISECONDS)
                .readTimeout(timeout, TimeUnit.MILLISECONDS)
                .writeTimeout(timeout, TimeUnit.MILLISECONDS)
                .followRedirects(false)
                .build();
    }

    public void setRpcHandler(RpcHandler handler) {
        this.rpcHandler = handler;
    }

    public void startConnectivityMonitoring() {
        if (netCallback != null) return;
        ConnectivityManager cm = (ConnectivityManager) context.getSystemService(Context.CONNECTIVITY_SERVICE);
        if (cm == null) return;
        netCallback = new ConnectivityManager.NetworkCallback() {
            @Override
            public void onAvailable(@NonNull Network network) {
                boolean wasOffline = !connected;
                connected = true;
                emitConnectivity(true);
                if (wasOffline && config.enabled && config.autoSync && !config.url.isEmpty()) {
                    BGGeoEngine.getThreadPool().execute(() -> {
                        try { flush(false); } catch (Exception ignored) {}
                    });
                }
            }

            @Override
            public void onLost(@NonNull Network network) {
                connected = false;
                emitConnectivity(false);
            }
        };
        try {
            cm.registerNetworkCallback(new NetworkRequest.Builder().build(), netCallback);
        } catch (Exception ignored) {
        }
    }

    public void stopConnectivityMonitoring() {
        if (netCallback == null) return;
        ConnectivityManager cm = (ConnectivityManager) context.getSystemService(Context.CONNECTIVITY_SERVICE);
        if (cm != null) {
            try { cm.unregisterNetworkCallback(netCallback); } catch (Exception ignored) {}
        }
        netCallback = null;
    }

    private void emitConnectivity(boolean isConnected) {
        Map<String, Object> m = new HashMap<>();
        m.put("connected", isConnected);
        BGEventBus.getInstance().emit(BGEventBus.CONNECTIVITYCHANGE, m);
    }

    private boolean isCellularOnly() {
        ConnectivityManager cm = (ConnectivityManager) context.getSystemService(Context.CONNECTIVITY_SERVICE);
        if (cm == null) return false;
        Network active = cm.getActiveNetwork();
        if (active == null) return false;
        NetworkCapabilities caps = cm.getNetworkCapabilities(active);
        return caps != null && caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR)
                && !caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI);
    }

    public List<Map<String, Object>> flush(boolean force) throws Exception {
        if (!connected) {
            if (force) throw new IllegalStateException("HTTP_SERVICE_NO_CONNECTION");
            return new ArrayList<>();
        }
        if (config.url == null || config.url.isEmpty()) {
            return new ArrayList<>();
        }
        if (!busy.compareAndSet(false, true)) {
            if (force) throw new IllegalStateException("HTTP_SERVICE_BUSY");
            return new ArrayList<>();
        }
        List<Map<String, Object>> synced = new ArrayList<>();
        try {
            if (!force && config.disableAutoSyncOnCellular && isCellularOnly()) {
                return synced;
            }
            if (!force && config.autoSyncThreshold > 0 && db.getLocationCount() < config.autoSyncThreshold) {
                return synced;
            }
            while (true) {
                int batchSize = config.batchSync ? (config.maxBatchSize > 0 ? config.maxBatchSize : 100) : 1;
                List<DataStore.StoredLocation> records = db.lockNextLocations(batchSize);
                if (records.isEmpty()) break;
                boolean ok = uploadBatch(records, true);
                if (!ok) break;
                for (DataStore.StoredLocation r : records) {
                    try {
                        synced.add(ConfigStore.jsonToMap(new JSONObject(r.data)));
                    } catch (Exception ignored) {
                    }
                }
            }
        } finally {
            busy.set(false);
        }
        return synced;
    }

    private boolean uploadBatch(List<DataStore.StoredLocation> records, boolean allowRefresh) {
        List<Long> ids = new ArrayList<>(records.size());
        JSONArray items = new JSONArray();
        for (DataStore.StoredLocation r : records) {
            ids.add(r.id);
            try {
                JSONObject obj = new JSONObject(r.data);
                String tmpl = (obj.has("geofence") && !config.geofenceTemplate.isEmpty())
                        ? config.geofenceTemplate
                        : config.locationTemplate;
                if (!tmpl.isEmpty()) {
                    String rendered = DataStore.renderTemplate(tmpl, obj);
                    try { items.put(new JSONObject(rendered)); } catch (Exception e) { items.put(rendered); }
                } else {
                    items.put(obj);
                }
            } catch (Exception e) {
                items.put(r.data);
            }
        }

        try {
            // httpRootProperty root-wrapping and merge semantics
            String root = (config.httpRootProperty != null && !config.httpRootProperty.isEmpty()) ? config.httpRootProperty : "location";
            String payloadStr;
            if (".".equals(root)) {
                if (config.batchSync) {
                    payloadStr = items.toString();
                } else {
                    Object first = items.get(0);
                    if (first instanceof JSONObject) {
                        JSONObject merged = ConfigStore.mapToJson(config.params);
                        JSONObject firstObj = (JSONObject) first;
                        java.util.Iterator<String> keys = firstObj.keys();
                        while (keys.hasNext()) {
                            String k = keys.next();
                            merged.put(k, firstObj.get(k));
                        }
                        payloadStr = merged.toString();
                    } else {
                        payloadStr = String.valueOf(first);
                    }
                }
            } else {
                JSONObject body = ConfigStore.mapToJson(config.params);
                body.put(root, config.batchSync ? items : items.get(0));
                payloadStr = body.toString();
            }

            Request.Builder rb = new Request.Builder().url(config.url);
            for (Map.Entry<String, Object> h : config.headers.entrySet()) {
                if (h.getKey() != null && h.getValue() != null) {
                    rb.header(h.getKey(), String.valueOf(h.getValue()));
                }
            }
            if (config.authAccessToken != null && !config.authAccessToken.isEmpty()) {
                String prefix = "SAS".equalsIgnoreCase(config.authStrategy) ? "SharedAccessSignature" : "Bearer";
                rb.header("Authorization", prefix + " " + config.authAccessToken);
            }
            RequestBody reqBody = RequestBody.create(payloadStr, JSON);
            if ("PUT".equalsIgnoreCase(config.method)) {
                rb.put(reqBody);
            } else {
                rb.post(reqBody);
            }

            try (Response resp = client.newCall(rb.build()).execute()) {
                int code = resp.code();
                String text = resp.body() != null ? resp.body().string() : "";
                boolean ok = code >= 200 && code < 300;

                Map<String, Object> evt = new HashMap<>();
                evt.put("status", code);
                evt.put("success", ok);
                evt.put("responseText", text);
                BGEventBus.getInstance().emit(BGEventBus.HTTP, evt);

                if (ok) {
                    db.deleteLocationsByIds(ids);
                    processRpc(text);
                    return true;
                }
                if ((code == 401 || code == 403) && allowRefresh && !config.authRefreshUrl.isEmpty()) {
                    if (refreshToken()) {
                        return uploadBatch(records, false);
                    }
                }
                db.unlockLocations(ids);
                return false;
            }
        } catch (Exception e) {
            db.unlockLocations(ids);
            Map<String, Object> evt = new HashMap<>();
            evt.put("status", 0);
            evt.put("success", false);
            evt.put("responseText", e.getMessage() != null ? e.getMessage() : e.toString());
            BGEventBus.getInstance().emit(BGEventBus.HTTP, evt);
            return false;
        }
    }

    private boolean refreshToken() {
        try {
            JSONObject payload = new JSONObject();
            if (config.authRefreshPayload.isEmpty()) {
                payload.put("refresh_token", config.authRefreshToken);
            } else {
                for (Map.Entry<String, Object> e : config.authRefreshPayload.entrySet()) {
                    String val = String.valueOf(e.getValue())
                            .replace("{refreshToken}", config.authRefreshToken)
                            .replace("{accessToken}", config.authAccessToken);
                    payload.put(e.getKey(), val);
                }
            }
            Request.Builder rb = new Request.Builder()
                    .url(config.authRefreshUrl)
                    .post(RequestBody.create(payload.toString(), JSON));
            for (Map.Entry<String, Object> h : config.authRefreshHeaders.entrySet()) {
                rb.header(h.getKey(), String.valueOf(h.getValue()).replace("{accessToken}", config.authAccessToken));
            }
            try (Response resp = client.newCall(rb.build()).execute()) {
                int code = resp.code();
                String text = resp.body() != null ? resp.body().string() : "";
                Map<String, Object> evt = new HashMap<>();
                evt.put("status", code);
                if (code >= 200 && code < 300 && !text.isEmpty()) {
                    JSONObject obj = new JSONObject(text);
                    String newAccess = obj.optString("access_token", obj.optString("accessToken", ""));
                    String newRefresh = obj.optString("refresh_token", obj.optString("refreshToken", config.authRefreshToken));
                    if (!newAccess.isEmpty()) {
                        config.authAccessToken = newAccess;
                        config.authRefreshToken = newRefresh;
                        config.authExpires = obj.optLong("expires", obj.optLong("expires_in", config.authExpires));
                        evt.put("response", ConfigStore.jsonToMap(obj));
                        BGEventBus.getInstance().emit(BGEventBus.AUTHORIZATION, evt);
                        return true;
                    }
                }
                evt.put("error", "Token refresh failed (status " + code + ")");
                BGEventBus.getInstance().emit(BGEventBus.AUTHORIZATION, evt);
                return false;
            }
        } catch (Exception e) {
            Map<String, Object> evt = new HashMap<>();
            evt.put("status", 0);
            evt.put("error", e.getMessage() != null ? e.getMessage() : e.toString());
            BGEventBus.getInstance().emit(BGEventBus.AUTHORIZATION, evt);
            return false;
        }
    }

    private void processRpc(String responseText) {
        if (responseText == null || responseText.isEmpty() || rpcHandler == null) return;
        try {
            JSONObject obj = new JSONObject(responseText);
            JSONArray cmds = obj.optJSONArray("background_geolocation");
            if (cmds != null && cmds.length() > 0) {
                rpcHandler.onRpcCommands(cmds);
            }
        } catch (Exception ignored) {
        }
    }

    public boolean uploadLog(String url, String logText) {
        try {
            Request.Builder rb = new Request.Builder()
                    .url(url)
                    .post(RequestBody.create(logText != null ? logText : "", TEXT));
            for (Map.Entry<String, Object> h : config.headers.entrySet()) {
                if (h.getKey() != null && h.getValue() != null) {
                    rb.header(h.getKey(), String.valueOf(h.getValue()));
                }
            }
            try (Response resp = client.newCall(rb.build()).execute()) {
                return resp.isSuccessful();
            }
        } catch (Exception e) {
            return false;
        }
    }
}
