import relationalStore from '@ohos.data.relationalStore';
import common from '@ohos.app.ability.common';
import hilog from '@ohos.hilog';
import { ConfigStore } from '../config/ConfigStore';

export class StoredLocationRecord {
  id: number = 0;
  uuid: string = '';
  timestamp: string = '';
  data: string = '';
  locked: number = 0;
}

export class GeofenceRecord {
  identifier: string = '';
  latitude: number = 0.0;
  longitude: number = 0.0;
  radius: number = 0.0;
  notifyOnEntry: boolean = true;
  notifyOnExit: boolean = false;
  notifyOnDwell: boolean = false;
  loiteringDelay: number = 0;
  extras: Map<string, Object> | null = null;
  vertices: Array<Array<number>> | null = null;
  hits: number = 0;
  entryState: number = 0; // 0=OUTSIDE, 1=INSIDE
  stateUpdatedAt: number = 0;

  isPolygon(): boolean {
    return this.vertices !== null && this.vertices.length >= 3;
  }

  toMap(): Map<string, Object> {
    const m = new Map<string, Object>();
    m.set('identifier', this.identifier);
    m.set('latitude', this.latitude);
    m.set('longitude', this.longitude);
    m.set('radius', this.radius);
    m.set('notifyOnEntry', this.notifyOnEntry);
    m.set('notifyOnExit', this.notifyOnExit);
    m.set('notifyOnDwell', this.notifyOnDwell);
    m.set('loiteringDelay', this.loiteringDelay);
    m.set('hits', this.hits);
    m.set('entryState', this.entryState);
    m.set('stateUpdatedAt', this.stateUpdatedAt);
    if (this.extras !== null) {
      m.set('extras', this.extras);
    }
    if (this.vertices !== null) {
      m.set('vertices', this.vertices);
    }
    return m;
  }
}

const DB_NAME = 'bg_geolocation.db';
const TABLE_LOCATIONS = 'locations';
const TABLE_GEOFENCES = 'geofences';
const TABLE_LOGS = 'logs';
const LOG_DOMAIN = 0x0001;
const LOG_TAG = 'BGGeo';

/**
 * SQLite persistence via pure @ohos.data.relationalStore.
 * Implements row-locked location queue, unlimited geofence store, rotating logs, and template renderer.
 */
export class DataStore {
  private store: relationalStore.RdbStore | null = null;
  private config: ConfigStore;

  constructor(config: ConfigStore) {
    this.config = config;
  }

  async init(context: common.Context): Promise<void> {
    if (this.store !== null) {
      return;
    }
    const cfg: relationalStore.StoreConfig = {
      name: DB_NAME,
      securityLevel: relationalStore.SecurityLevel.S1
    };
    this.store = await relationalStore.getRdbStore(context, cfg);
    await this.store.executeSql(
      `CREATE TABLE IF NOT EXISTS ${TABLE_LOCATIONS} (` +
      `id INTEGER PRIMARY KEY AUTOINCREMENT, ` +
      `uuid TEXT UNIQUE NOT NULL, ` +
      `timestamp TEXT NOT NULL, ` +
      `created_at INTEGER NOT NULL, ` +
      `data TEXT NOT NULL, ` +
      `locked INTEGER DEFAULT 0, ` +
      `encrypted INTEGER DEFAULT 0)`
    );
    await this.store.executeSql(
      `CREATE TABLE IF NOT EXISTS ${TABLE_GEOFENCES} (` +
      `id INTEGER PRIMARY KEY AUTOINCREMENT, ` +
      `identifier TEXT UNIQUE NOT NULL, ` +
      `latitude REAL NOT NULL, ` +
      `longitude REAL NOT NULL, ` +
      `radius REAL NOT NULL, ` +
      `notifyOnEntry INTEGER DEFAULT 1, ` +
      `notifyOnExit INTEGER DEFAULT 0, ` +
      `notifyOnDwell INTEGER DEFAULT 0, ` +
      `loiteringDelay INTEGER DEFAULT 0, ` +
      `extras TEXT, ` +
      `vertices TEXT, ` +
      `hits INTEGER DEFAULT 0, ` +
      `entryState INTEGER DEFAULT 0, ` +
      `stateUpdatedAt REAL DEFAULT 0)`
    );
    await this.store.executeSql(
      `CREATE TABLE IF NOT EXISTS ${TABLE_LOGS} (` +
      `id INTEGER PRIMARY KEY AUTOINCREMENT, ` +
      `timestamp INTEGER NOT NULL, ` +
      `level INTEGER NOT NULL, ` +
      `tag TEXT NOT NULL, ` +
      `message TEXT NOT NULL)`
    );
    await this.unlockAllLocations();
    await this.pruneExpired();
  }

  // ---- Locations ----

  async insertLocation(uuid: string, timestamp: string, payloadJson: string): Promise<number> {
    if (!this.store) {
      return -1;
    }
    const bucket: relationalStore.ValuesBucket = {
      'uuid': uuid,
      'timestamp': timestamp,
      'created_at': Date.now(),
      'data': payloadJson,
      'locked': 0,
      'encrypted': 0
    };
    const rowId = await this.store.insert(TABLE_LOCATIONS, bucket);
    await this.enforceMaxRecords();
    return rowId;
  }

  async getLocations(limit: number = -1, offset: number = 0, order: string = ''): Promise<Array<Map<string, Object>>> {
    if (!this.store) {
      return [];
    }
    const dir = (order.length > 0 ? order : this.config.persistence.locationsOrderDirection).toUpperCase() === 'DESC'
      ? 'DESC' : 'ASC';
    let sql = `SELECT data FROM ${TABLE_LOCATIONS} ORDER BY id ${dir}`;
    if (limit > 0) {
      sql += ` LIMIT ${limit} OFFSET ${Math.max(0, offset)}`;
    }
    const rs = await this.store.querySql(sql);
    const out: Array<Map<string, Object>> = [];
    try {
      while (rs.goToNextRow()) {
        const raw = rs.getString(0);
        try {
          const parsed = JSON.parse(raw) as Record<string, Object>;
          out.push(ConfigStore.recordToMap(parsed));
        } catch (_e) {
          // Skip malformed record
        }
      }
    } finally {
      rs.close();
    }
    return out;
  }

  async getLocationCount(): Promise<number> {
    if (!this.store) {
      return 0;
    }
    const rs = await this.store.querySql(`SELECT COUNT(*) FROM ${TABLE_LOCATIONS}`);
    try {
      if (rs.goToFirstRow()) {
        return rs.getLong(0);
      }
      return 0;
    } finally {
      rs.close();
    }
  }

  async lockNextLocations(maxCount: number): Promise<Array<StoredLocationRecord>> {
    if (!this.store) {
      return [];
    }
    const dir = this.config.persistence.locationsOrderDirection.toUpperCase() === 'DESC' ? 'DESC' : 'ASC';
    const lim = maxCount > 0 ? ` LIMIT ${maxCount}` : '';
    const rs = await this.store.querySql(
      `SELECT id, uuid, timestamp, data FROM ${TABLE_LOCATIONS} WHERE locked = 0 ORDER BY id ${dir}${lim}`
    );
    const records: Array<StoredLocationRecord> = [];
    try {
      while (rs.goToNextRow()) {
        const r = new StoredLocationRecord();
        r.id = rs.getLong(0);
        r.uuid = rs.getString(1);
        r.timestamp = rs.getString(2);
        r.data = rs.getString(3);
        r.locked = 1;
        records.push(r);
      }
    } finally {
      rs.close();
    }
    if (records.length > 0) {
      const ids: Array<string> = [];
      for (let i = 0; i < records.length; i++) {
        ids.push(String(records[i].id));
      }
      await this.store.executeSql(`UPDATE ${TABLE_LOCATIONS} SET locked = 1 WHERE id IN (${ids.join(',')})`);
    }
    return records;
  }

  async unlockLocations(ids: Array<number>): Promise<void> {
    if (!this.store || ids.length === 0) {
      return;
    }
    const strIds: Array<string> = [];
    for (let i = 0; i < ids.length; i++) {
      strIds.push(String(ids[i]));
    }
    await this.store.executeSql(`UPDATE ${TABLE_LOCATIONS} SET locked = 0 WHERE id IN (${strIds.join(',')})`);
  }

  async unlockAllLocations(): Promise<void> {
    if (!this.store) {
      return;
    }
    await this.store.executeSql(`UPDATE ${TABLE_LOCATIONS} SET locked = 0 WHERE locked != 0`);
  }

  async deleteLocationsByIds(ids: Array<number>): Promise<void> {
    if (!this.store || ids.length === 0) {
      return;
    }
    const strIds: Array<string> = [];
    for (let i = 0; i < ids.length; i++) {
      strIds.push(String(ids[i]));
    }
    await this.store.executeSql(`DELETE FROM ${TABLE_LOCATIONS} WHERE id IN (${strIds.join(',')})`);
  }

  async destroyLocation(uuid: string): Promise<boolean> {
    if (!this.store) {
      return false;
    }
    const pred = new relationalStore.RdbPredicates(TABLE_LOCATIONS);
    pred.equalTo('uuid', uuid);
    const rows = await this.store.delete(pred);
    return rows > 0;
  }

  async destroyLocations(): Promise<boolean> {
    if (!this.store) {
      return false;
    }
    await this.store.executeSql(`DELETE FROM ${TABLE_LOCATIONS}`);
    return true;
  }

  private async enforceMaxRecords(): Promise<void> {
    if (!this.store) {
      return;
    }
    const maxRec = this.config.persistence.maxRecordsToPersist;
    if (maxRec === 0) {
      await this.destroyLocations();
      return;
    }
    if (maxRec > 0) {
      await this.store.executeSql(
        `DELETE FROM ${TABLE_LOCATIONS} WHERE id NOT IN (SELECT id FROM ${TABLE_LOCATIONS} ORDER BY id DESC LIMIT ${maxRec})`
      );
    }
  }

  async pruneExpired(): Promise<void> {
    if (!this.store) {
      return;
    }
    const maxDays = this.config.persistence.maxDaysToPersist;
    if (maxDays > 0) {
      const cutoff = Date.now() - maxDays * 86400000;
      await this.store.executeSql(`DELETE FROM ${TABLE_LOCATIONS} WHERE created_at < ${cutoff}`);
    }
    const logMaxDays = this.config.logger.logMaxDays;
    if (logMaxDays > 0) {
      const logCutoff = Date.now() - logMaxDays * 86400000;
      await this.store.executeSql(`DELETE FROM ${TABLE_LOGS} WHERE timestamp < ${logCutoff}`);
    }
  }

  // ---- Geofences ----

  async upsertGeofence(g: GeofenceRecord): Promise<void> {
    if (!this.store) {
      return;
    }
    const pred = new relationalStore.RdbPredicates(TABLE_GEOFENCES);
    pred.equalTo('identifier', g.identifier);
    await this.store.delete(pred);

    const extrasJson = g.extras !== null ? JSON.stringify(ConfigStore.mapToPlainObject(g.extras)) : '';
    const verticesJson = g.vertices !== null ? JSON.stringify(g.vertices) : '';

    const bucket: relationalStore.ValuesBucket = {
      'identifier': g.identifier,
      'latitude': g.latitude,
      'longitude': g.longitude,
      'radius': g.radius,
      'notifyOnEntry': g.notifyOnEntry ? 1 : 0,
      'notifyOnExit': g.notifyOnExit ? 1 : 0,
      'notifyOnDwell': g.notifyOnDwell ? 1 : 0,
      'loiteringDelay': g.loiteringDelay,
      'extras': extrasJson,
      'vertices': verticesJson,
      'hits': g.hits,
      'entryState': g.entryState,
      'stateUpdatedAt': g.stateUpdatedAt
    };
    await this.store.insert(TABLE_GEOFENCES, bucket);
  }

  async updateGeofenceRuntimeState(identifier: string, hits: number, entryState: number, stateUpdatedAt: number): Promise<void> {
    if (!this.store) {
      return;
    }
    const pred = new relationalStore.RdbPredicates(TABLE_GEOFENCES);
    pred.equalTo('identifier', identifier);
    const bucket: relationalStore.ValuesBucket = {
      'hits': hits,
      'entryState': entryState,
      'stateUpdatedAt': stateUpdatedAt
    };
    await this.store.update(bucket, pred);
  }

  async getAllGeofences(): Promise<Array<GeofenceRecord>> {
    if (!this.store) {
      return [];
    }
    const rs = await this.store.querySql(
      `SELECT identifier, latitude, longitude, radius, notifyOnEntry, notifyOnExit, notifyOnDwell, loiteringDelay, extras, vertices, hits, entryState, stateUpdatedAt FROM ${TABLE_GEOFENCES}`
    );
    const out: Array<GeofenceRecord> = [];
    try {
      while (rs.goToNextRow()) {
        out.push(this.readGeofenceRow(rs));
      }
    } finally {
      rs.close();
    }
    return out;
  }

  async getGeofence(identifier: string): Promise<GeofenceRecord | null> {
    if (!this.store) {
      return null;
    }
    const pred = new relationalStore.RdbPredicates(TABLE_GEOFENCES);
    pred.equalTo('identifier', identifier);
    const rs = await this.store.query(pred, [
      'identifier', 'latitude', 'longitude', 'radius',
      'notifyOnEntry', 'notifyOnExit', 'notifyOnDwell', 'loiteringDelay',
      'extras', 'vertices', 'hits', 'entryState', 'stateUpdatedAt'
    ]);
    try {
      if (rs.goToFirstRow()) {
        return this.readGeofenceRow(rs);
      }
      return null;
    } finally {
      rs.close();
    }
  }

  async geofenceExists(identifier: string): Promise<boolean> {
    return (await this.getGeofence(identifier)) !== null;
  }

  async removeGeofence(identifier: string): Promise<boolean> {
    if (!this.store) {
      return false;
    }
    const pred = new relationalStore.RdbPredicates(TABLE_GEOFENCES);
    pred.equalTo('identifier', identifier);
    const rows = await this.store.delete(pred);
    return rows > 0;
  }

  async removeAllGeofences(): Promise<void> {
    if (!this.store) {
      return;
    }
    await this.store.executeSql(`DELETE FROM ${TABLE_GEOFENCES}`);
  }

  private readGeofenceRow(rs: relationalStore.ResultSet): GeofenceRecord {
    const g = new GeofenceRecord();
    g.identifier = rs.getString(0);
    g.latitude = rs.getDouble(1);
    g.longitude = rs.getDouble(2);
    g.radius = rs.getDouble(3);
    g.notifyOnEntry = rs.getLong(4) !== 0;
    g.notifyOnExit = rs.getLong(5) !== 0;
    g.notifyOnDwell = rs.getLong(6) !== 0;
    g.loiteringDelay = rs.getLong(7);
    const extrasStr = rs.getString(8);
    if (extrasStr && extrasStr.length > 0) {
      try {
        g.extras = ConfigStore.recordToMap(JSON.parse(extrasStr) as Record<string, Object>);
      } catch (_e) {
        g.extras = null;
      }
    }
    const verticesStr = rs.getString(9);
    if (verticesStr && verticesStr.length > 0) {
      try {
        const arr = JSON.parse(verticesStr) as Array<Array<number>>;
        if (Array.isArray(arr) && arr.length >= 3) {
          g.vertices = arr;
        }
      } catch (_e) {
        g.vertices = null;
      }
    }
    g.hits = rs.getLong(10);
    g.entryState = rs.getLong(11);
    g.stateUpdatedAt = rs.getDouble(12);
    return g;
  }

  // ---- Logger ----

  log(level: number, tag: string, message: string): void {
    if (level > this.config.logger.logLevel) {
      return;
    }
    if (level <= 1) {
      hilog.error(LOG_DOMAIN, LOG_TAG, '[%{public}s] %{public}s', tag, message);
    } else if (level === 2) {
      hilog.warn(LOG_DOMAIN, LOG_TAG, '[%{public}s] %{public}s', tag, message);
    } else if (level === 3) {
      hilog.info(LOG_DOMAIN, LOG_TAG, '[%{public}s] %{public}s', tag, message);
    } else {
      hilog.debug(LOG_DOMAIN, LOG_TAG, '[%{public}s] %{public}s', tag, message);
    }
    if (this.store) {
      const bucket: relationalStore.ValuesBucket = {
        'timestamp': Date.now(),
        'level': level,
        'tag': tag,
        'message': message
      };
      this.store.insert(TABLE_LOGS, bucket).catch(() => {});
    }
  }

  async getLog(startMs: number = 0, endMs: number = 0, limit: number = 0, order: number = 1): Promise<string> {
    if (!this.store) {
      return '';
    }
    const clauses: Array<string> = [];
    if (startMs > 0) {
      clauses.push(`timestamp >= ${startMs}`);
    }
    if (endMs > 0) {
      clauses.push(`timestamp <= ${endMs}`);
    }
    const where = clauses.length > 0 ? ` WHERE ${clauses.join(' AND ')}` : '';
    const dir = order === -1 ? 'DESC' : 'ASC';
    const lim = limit > 0 ? ` LIMIT ${limit}` : '';
    const rs = await this.store.querySql(`SELECT timestamp, level, tag, message FROM ${TABLE_LOGS}${where} ORDER BY id ${dir}${lim}`);
    const lines: Array<string> = [];
    try {
      while (rs.goToNextRow()) {
        const ts = new Date(rs.getLong(0)).toISOString();
        const lvl = DataStore.levelName(rs.getLong(1));
        const tg = rs.getString(2);
        const msg = rs.getString(3);
        lines.push(`${ts} ${lvl} [${tg}] ${msg}`);
      }
    } finally {
      rs.close();
    }
    return lines.join('\n');
  }

  async destroyLog(): Promise<boolean> {
    if (!this.store) {
      return false;
    }
    await this.store.executeSql(`DELETE FROM ${TABLE_LOGS}`);
    return true;
  }

  private static levelName(level: number): string {
    switch (level) {
      case 1:
        return 'ERROR';
      case 2:
        return 'WARN';
      case 3:
        return 'INFO';
      case 4:
        return 'DEBUG';
      default:
        return 'VERBOSE';
    }
  }

  // ---- Template Engine ----

  static renderTemplate(template: string, locationObj: Record<string, Object>): string {
    if (!template || template.length === 0) {
      return JSON.stringify(locationObj);
    }
    const coords = (locationObj['coords'] as Record<string, Object>) || {};
    const activity = (locationObj['activity'] as Record<string, Object>) || {};
    const battery = (locationObj['battery'] as Record<string, Object>) || {};
    const tokens = new Map<string, string>();
    tokens.set('latitude', String(coords['latitude'] ?? 0));
    tokens.set('longitude', String(coords['longitude'] ?? 0));
    tokens.set('accuracy', String(coords['accuracy'] ?? 0));
    tokens.set('speed', String(coords['speed'] ?? -1));
    tokens.set('heading', String(coords['heading'] ?? -1));
    tokens.set('altitude', String(coords['altitude'] ?? 0));
    tokens.set('timestamp', String(locationObj['timestamp'] ?? ''));
    tokens.set('uuid', String(locationObj['uuid'] ?? ''));
    tokens.set('event', String(locationObj['event'] ?? ''));
    tokens.set('is_moving', String(locationObj['is_moving'] ?? false));
    tokens.set('odometer', String(locationObj['odometer'] ?? 0));
    tokens.set('activity.type', String(activity['type'] ?? 'unknown'));
    tokens.set('activity.confidence', String(activity['confidence'] ?? 100));
    tokens.set('battery.level', String(battery['level'] ?? -1));
    tokens.set('battery.is_charging', String(battery['is_charging'] ?? false));

    let rendered = template;
    tokens.forEach((val: string, key: string) => {
      rendered = rendered.split(`<%= ${key} %>`).join(val);
      rendered = rendered.split(`<%=${key}%>`).join(val);
    });
    return rendered;
  }
}
