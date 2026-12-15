package com.fluttercandies.background_geolocation.engine;

import android.content.ContentValues;
import android.content.Context;
import android.database.Cursor;
import android.database.sqlite.SQLiteDatabase;
import android.database.sqlite.SQLiteOpenHelper;
import android.util.Log;

import org.json.JSONArray;
import org.json.JSONObject;

import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Date;
import java.util.HashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.TimeZone;

/**
 * SQLite persistence for locations (with row-locking), unlimited geofences, and rotating logs.
 */
public final class DataStore extends SQLiteOpenHelper {
    private static final String TAG = "BGGeo";
    private static final String DB_NAME = "bg_geolocation.db";
    private static final int DB_VERSION = 1;

    private static final String TABLE_LOCATIONS = "locations";
    private static final String TABLE_GEOFENCES = "geofences";
    private static final String TABLE_LOGS = "logs";

    public static final class StoredLocation {
        public final long id;
        public final String uuid;
        public final String timestamp;
        public final String data;

        public StoredLocation(long id, String uuid, String timestamp, String data) {
            this.id = id;
            this.uuid = uuid;
            this.timestamp = timestamp;
            this.data = data;
        }
    }

    public static final class GeofenceRecord {
        public String identifier = "";
        public double latitude = 0.0;
        public double longitude = 0.0;
        public double radius = 0.0;
        public boolean notifyOnEntry = false;
        public boolean notifyOnExit = false;
        public boolean notifyOnDwell = false;
        public int loiteringDelay = 0;
        public Map<String, Object> extras;
        public List<double[]> vertices;
        public int hits = 0;
        public int entryState = 0;
        public double stateUpdatedAt = 0.0;

        public boolean isPolygon() {
            return vertices != null && vertices.size() >= 3;
        }

        public Map<String, Object> toMap() {
            Map<String, Object> m = new HashMap<>();
            m.put("identifier", identifier);
            m.put("latitude", latitude);
            m.put("longitude", longitude);
            m.put("radius", radius);
            m.put("notifyOnEntry", notifyOnEntry);
            m.put("notifyOnExit", notifyOnExit);
            m.put("notifyOnDwell", notifyOnDwell);
            m.put("loiteringDelay", loiteringDelay);
            m.put("hits", hits);
            m.put("entryState", entryState);
            m.put("stateUpdatedAt", stateUpdatedAt);
            if (extras != null) m.put("extras", new HashMap<>(extras));
            if (vertices != null) {
                List<List<Double>> verts = new ArrayList<>();
                for (double[] pt : vertices) {
                    List<Double> p = new ArrayList<>(2);
                    p.add(pt[0]);
                    p.add(pt[1]);
                    verts.add(p);
                }
                m.put("vertices", verts);
            }
            return m;
        }
    }

    private final ConfigStore config;

    public DataStore(Context context, ConfigStore config) {
        super(context.getApplicationContext(), DB_NAME, null, DB_VERSION);
        this.config = config;
        unlockAllLocations();
        pruneExpired();
    }

    @Override
    public void onCreate(SQLiteDatabase db) {
        db.execSQL("CREATE TABLE IF NOT EXISTS " + TABLE_LOCATIONS + " ("
                + "id INTEGER PRIMARY KEY AUTOINCREMENT, "
                + "uuid TEXT UNIQUE NOT NULL, "
                + "timestamp TEXT NOT NULL, "
                + "created_at INTEGER NOT NULL, "
                + "data TEXT NOT NULL, "
                + "locked INTEGER DEFAULT 0)");
        db.execSQL("CREATE TABLE IF NOT EXISTS " + TABLE_GEOFENCES + " ("
                + "id INTEGER PRIMARY KEY AUTOINCREMENT, "
                + "identifier TEXT UNIQUE NOT NULL, "
                + "latitude REAL NOT NULL, "
                + "longitude REAL NOT NULL, "
                + "radius REAL NOT NULL, "
                + "notifyOnEntry INTEGER DEFAULT 0, "
                + "notifyOnExit INTEGER DEFAULT 0, "
                + "notifyOnDwell INTEGER DEFAULT 0, "
                + "loiteringDelay INTEGER DEFAULT 0, "
                + "extras TEXT, "
                + "vertices TEXT, "
                + "hits INTEGER DEFAULT 0, "
                + "entryState INTEGER DEFAULT 0, "
                + "stateUpdatedAt REAL DEFAULT 0)");
        db.execSQL("CREATE TABLE IF NOT EXISTS " + TABLE_LOGS + " ("
                + "id INTEGER PRIMARY KEY AUTOINCREMENT, "
                + "timestamp INTEGER NOT NULL, "
                + "level INTEGER NOT NULL, "
                + "tag TEXT NOT NULL, "
                + "message TEXT NOT NULL)");
    }

    @Override
    public void onUpgrade(SQLiteDatabase db, int oldVersion, int newVersion) {
    }

    public synchronized long insertLocation(String uuid, String timestamp, String jsonData) {
        SQLiteDatabase db = getWritableDatabase();
        ContentValues cv = new ContentValues();
        cv.put("uuid", uuid);
        cv.put("timestamp", timestamp);
        cv.put("created_at", System.currentTimeMillis());
        cv.put("data", jsonData);
        cv.put("locked", 0);
        long id = db.insertWithOnConflict(TABLE_LOCATIONS, null, cv, SQLiteDatabase.CONFLICT_REPLACE);
        enforceMaxRecords(db);
        return id;
    }

    private void enforceMaxRecords(SQLiteDatabase db) {
        int max = config.maxRecordsToPersist;
        if (max == 0) {
            db.delete(TABLE_LOCATIONS, null, null);
        } else if (max > 0) {
            db.execSQL("DELETE FROM " + TABLE_LOCATIONS + " WHERE id NOT IN (SELECT id FROM "
                    + TABLE_LOCATIONS + " ORDER BY id DESC LIMIT " + max + ")");
        }
    }

    public synchronized void pruneExpired() {
        try {
            SQLiteDatabase db = getWritableDatabase();
            if (config.maxDaysToPersist > 0) {
                long cutoff = System.currentTimeMillis() - (config.maxDaysToPersist * 86400000L);
                db.delete(TABLE_LOCATIONS, "created_at < ?", new String[]{String.valueOf(cutoff)});
            }
            if (config.logMaxDays > 0) {
                long logCutoff = System.currentTimeMillis() - (config.logMaxDays * 86400000L);
                db.delete(TABLE_LOGS, "timestamp < ?", new String[]{String.valueOf(logCutoff)});
            }
        } catch (Exception ignored) {
        }
    }

    public synchronized List<Map<String, Object>> getLocations(int limit, int offset, String order) {
        List<Map<String, Object>> out = new ArrayList<>();
        String dir = ((order != null && !order.isEmpty()) ? order : config.locationsOrderDirection);
        dir = "DESC".equalsIgnoreCase(dir) ? "DESC" : "ASC";
        String sql = "SELECT data FROM " + TABLE_LOCATIONS + " ORDER BY id " + dir;
        if (limit > 0) {
            sql += " LIMIT " + limit + " OFFSET " + Math.max(0, offset);
        }
        try (Cursor c = getReadableDatabase().rawQuery(sql, null)) {
            while (c.moveToNext()) {
                try {
                    out.add(ConfigStore.jsonToMap(new JSONObject(c.getString(0))));
                } catch (Exception ignored) {
                }
            }
        }
        return out;
    }

    public synchronized int getLocationCount() {
        try (Cursor c = getReadableDatabase().rawQuery("SELECT COUNT(*) FROM " + TABLE_LOCATIONS, null)) {
            return c.moveToFirst() ? c.getInt(0) : 0;
        }
    }

    public synchronized List<StoredLocation> lockNextLocations(int maxCount) {
        List<StoredLocation> out = new ArrayList<>();
        SQLiteDatabase db = getWritableDatabase();
        String dir = "DESC".equalsIgnoreCase(config.locationsOrderDirection) ? "DESC" : "ASC";
        String lim = maxCount > 0 ? " LIMIT " + maxCount : "";
        db.beginTransaction();
        try {
            try (Cursor c = db.rawQuery("SELECT id, uuid, timestamp, data FROM " + TABLE_LOCATIONS
                    + " WHERE locked = 0 ORDER BY id " + dir + lim, null)) {
                while (c.moveToNext()) {
                    out.add(new StoredLocation(c.getLong(0), c.getString(1), c.getString(2), c.getString(3)));
                }
            }
            if (!out.isEmpty()) {
                StringBuilder sb = new StringBuilder();
                for (int i = 0; i < out.size(); i++) {
                    if (i > 0) sb.append(',');
                    sb.append(out.get(i).id);
                }
                db.execSQL("UPDATE " + TABLE_LOCATIONS + " SET locked = 1 WHERE id IN (" + sb + ")");
            }
            db.setTransactionSuccessful();
        } finally {
            db.endTransaction();
        }
        return out;
    }

    public synchronized void unlockLocations(List<Long> ids) {
        if (ids == null || ids.isEmpty()) return;
        StringBuilder sb = new StringBuilder();
        for (int i = 0; i < ids.size(); i++) {
            if (i > 0) sb.append(',');
            sb.append(ids.get(i));
        }
        getWritableDatabase().execSQL("UPDATE " + TABLE_LOCATIONS + " SET locked = 0 WHERE id IN (" + sb + ")");
    }

    public synchronized void unlockAllLocations() {
        try {
            getWritableDatabase().execSQL("UPDATE " + TABLE_LOCATIONS + " SET locked = 0 WHERE locked != 0");
        } catch (Exception ignored) {
        }
    }

    public synchronized void deleteLocationsByIds(List<Long> ids) {
        if (ids == null || ids.isEmpty()) return;
        StringBuilder sb = new StringBuilder();
        for (int i = 0; i < ids.size(); i++) {
            if (i > 0) sb.append(',');
            sb.append(ids.get(i));
        }
        getWritableDatabase().execSQL("DELETE FROM " + TABLE_LOCATIONS + " WHERE id IN (" + sb + ")");
    }

    public synchronized boolean destroyLocation(String uuid) {
        return getWritableDatabase().delete(TABLE_LOCATIONS, "uuid = ?", new String[]{uuid}) > 0;
    }

    public synchronized boolean destroyLocations() {
        getWritableDatabase().delete(TABLE_LOCATIONS, null, null);
        return true;
    }

    // ---- Geofences ----

    public synchronized void upsertGeofence(GeofenceRecord g) {
        ContentValues cv = new ContentValues();
        cv.put("identifier", g.identifier);
        cv.put("latitude", g.latitude);
        cv.put("longitude", g.longitude);
        cv.put("radius", g.radius);
        cv.put("notifyOnEntry", g.notifyOnEntry ? 1 : 0);
        cv.put("notifyOnExit", g.notifyOnExit ? 1 : 0);
        cv.put("notifyOnDwell", g.notifyOnDwell ? 1 : 0);
        cv.put("loiteringDelay", g.loiteringDelay);
        cv.put("extras", g.extras != null ? ConfigStore.mapToJson(g.extras).toString() : "");
        if (g.vertices != null && !g.vertices.isEmpty()) {
            JSONArray arr = new JSONArray();
            for (double[] pt : g.vertices) {
                JSONArray p = new JSONArray();
                try {
                    p.put(pt[0]);
                    p.put(pt[1]);
                } catch (Exception ignored) {}
                arr.put(p);
            }
            cv.put("vertices", arr.toString());
        } else {
            cv.put("vertices", "");
        }
        cv.put("hits", g.hits);
        cv.put("entryState", g.entryState);
        cv.put("stateUpdatedAt", g.stateUpdatedAt);
        getWritableDatabase().insertWithOnConflict(TABLE_GEOFENCES, null, cv, SQLiteDatabase.CONFLICT_REPLACE);
    }

    public synchronized void updateGeofenceRuntimeState(String id, int hits, int entryState, double updatedAt) {
        ContentValues cv = new ContentValues();
        cv.put("hits", hits);
        cv.put("entryState", entryState);
        cv.put("stateUpdatedAt", updatedAt);
        getWritableDatabase().update(TABLE_GEOFENCES, cv, "identifier = ?", new String[]{id});
    }

    public synchronized List<GeofenceRecord> getAllGeofences() {
        List<GeofenceRecord> out = new ArrayList<>();
        try (Cursor c = getReadableDatabase().rawQuery(
                "SELECT identifier, latitude, longitude, radius, notifyOnEntry, notifyOnExit, notifyOnDwell, loiteringDelay, extras, vertices, hits, entryState, stateUpdatedAt FROM " + TABLE_GEOFENCES, null)) {
            while (c.moveToNext()) {
                out.add(readGeofence(c));
            }
        }
        return out;
    }

    public synchronized GeofenceRecord getGeofence(String identifier) {
        try (Cursor c = getReadableDatabase().rawQuery(
                "SELECT identifier, latitude, longitude, radius, notifyOnEntry, notifyOnExit, notifyOnDwell, loiteringDelay, extras, vertices, hits, entryState, stateUpdatedAt FROM " + TABLE_GEOFENCES + " WHERE identifier = ?",
                new String[]{identifier})) {
            return c.moveToFirst() ? readGeofence(c) : null;
        }
    }

    public synchronized boolean geofenceExists(String identifier) {
        return getGeofence(identifier) != null;
    }

    public synchronized boolean removeGeofence(String identifier) {
        return getWritableDatabase().delete(TABLE_GEOFENCES, "identifier = ?", new String[]{identifier}) > 0;
    }

    public synchronized void removeAllGeofences() {
        getWritableDatabase().delete(TABLE_GEOFENCES, null, null);
    }

    private GeofenceRecord readGeofence(Cursor c) {
        GeofenceRecord g = new GeofenceRecord();
        g.identifier = c.getString(0);
        g.latitude = c.getDouble(1);
        g.longitude = c.getDouble(2);
        g.radius = c.getDouble(3);
        g.notifyOnEntry = c.getInt(4) != 0;
        g.notifyOnExit = c.getInt(5) != 0;
        g.notifyOnDwell = c.getInt(6) != 0;
        g.loiteringDelay = c.getInt(7);
        String ex = c.getString(8);
        if (ex != null && !ex.isEmpty()) {
            try { g.extras = ConfigStore.jsonToMap(new JSONObject(ex)); } catch (Exception ignored) {}
        }
        String vs = c.getString(9);
        if (vs != null && !vs.isEmpty()) {
            try {
                JSONArray arr = new JSONArray(vs);
                List<double[]> list = new ArrayList<>();
                for (int i = 0; i < arr.length(); i++) {
                    JSONArray p = arr.getJSONArray(i);
                    list.add(new double[]{p.getDouble(0), p.getDouble(1)});
                }
                if (list.size() >= 3) g.vertices = list;
            } catch (Exception ignored) {}
        }
        g.hits = c.getInt(10);
        g.entryState = c.getInt(11);
        g.stateUpdatedAt = c.getDouble(12);
        return g;
    }

    // ---- Logger ----

    public void log(int level, String tag, String message) {
        if (level > config.logLevel) return;
        if (level <= 1) Log.e(TAG, "[" + tag + "] " + message);
        else if (level == 2) Log.w(TAG, "[" + tag + "] " + message);
        else if (level == 3) Log.i(TAG, "[" + tag + "] " + message);
        else Log.d(TAG, "[" + tag + "] " + message);
        try {
            ContentValues cv = new ContentValues();
            cv.put("timestamp", System.currentTimeMillis());
            cv.put("level", level);
            cv.put("tag", tag);
            cv.put("message", message);
            getWritableDatabase().insert(TABLE_LOGS, null, cv);
        } catch (Exception ignored) {
        }
    }

    public synchronized String getLog(long startMs, long endMs, int limit, int order) {
        List<String> clauses = new ArrayList<>();
        if (startMs > 0) clauses.add("timestamp >= " + startMs);
        if (endMs > 0) clauses.add("timestamp <= " + endMs);
        String where = clauses.isEmpty() ? "" : " WHERE " + String.join(" AND ", clauses);
        String dir = order == -1 ? "DESC" : "ASC";
        String lim = limit > 0 ? " LIMIT " + limit : "";
        SimpleDateFormat iso = new SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", Locale.US);
        iso.setTimeZone(TimeZone.getTimeZone("UTC"));
        StringBuilder sb = new StringBuilder();
        try (Cursor c = getReadableDatabase().rawQuery("SELECT timestamp, level, tag, message FROM " + TABLE_LOGS + where + " ORDER BY id " + dir + lim, null)) {
            while (c.moveToNext()) {
                if (sb.length() > 0) sb.append('\n');
                sb.append(iso.format(new Date(c.getLong(0)))).append(' ')
                        .append(levelName(c.getInt(1))).append(" [").append(c.getString(2)).append("] ")
                        .append(c.getString(3));
            }
        }
        return sb.toString();
    }

    public synchronized boolean destroyLog() {
        getWritableDatabase().delete(TABLE_LOGS, null, null);
        return true;
    }

    private static String levelName(int level) {
        switch (level) {
            case 1: return "ERROR";
            case 2: return "WARN";
            case 3: return "INFO";
            case 4: return "DEBUG";
            default: return "VERBOSE";
        }
    }

    public static String renderTemplate(String template, JSONObject loc) {
        if (template == null || template.isEmpty()) return loc.toString();
        JSONObject coords = loc.optJSONObject("coords");
        JSONObject act = loc.optJSONObject("activity");
        JSONObject bat = loc.optJSONObject("battery");
        Map<String, String> tokens = new HashMap<>();
        if (coords != null) {
            tokens.put("latitude", String.valueOf(coords.optDouble("latitude", 0.0)));
            tokens.put("longitude", String.valueOf(coords.optDouble("longitude", 0.0)));
            tokens.put("accuracy", String.valueOf(coords.optDouble("accuracy", 0.0)));
            tokens.put("speed", String.valueOf(coords.optDouble("speed", -1.0)));
            tokens.put("heading", String.valueOf(coords.optDouble("heading", -1.0)));
            tokens.put("altitude", String.valueOf(coords.optDouble("altitude", 0.0)));
        }
        tokens.put("timestamp", loc.optString("timestamp", ""));
        tokens.put("uuid", loc.optString("uuid", ""));
        tokens.put("event", loc.optString("event", ""));
        tokens.put("is_moving", String.valueOf(loc.optBoolean("is_moving", false)));
        tokens.put("odometer", String.valueOf(loc.optDouble("odometer", 0.0)));
        if (act != null) {
            tokens.put("activity.type", act.optString("type", "unknown"));
            tokens.put("activity.confidence", String.valueOf(act.optInt("confidence", 100)));
        }
        if (bat != null) {
            tokens.put("battery.level", String.valueOf(bat.optDouble("level", -1.0)));
            tokens.put("battery.is_charging", String.valueOf(bat.optBoolean("is_charging", false)));
        }
        String out = template;
        for (Map.Entry<String, String> e : tokens.entrySet()) {
            out = out.replace("<%= " + e.getKey() + " %>", e.getValue());
            out = out.replace("<%=" + e.getKey() + "%>", e.getValue());
        }
        return out;
    }
}
