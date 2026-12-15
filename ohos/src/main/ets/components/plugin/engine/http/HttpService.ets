import http from '@ohos.net.http';
import connection from '@ohos.net.connection';
import { ConfigStore } from '../config/ConfigStore';
import { DataStore, StoredLocationRecord } from '../data/DataStore';
import { EventBus, EventName } from '../EventBus';
import { BackgroundKeeper } from '../background/BackgroundKeeper';

export type RpcCommandHandler = (commands: Array<Object>) => void;

/**
 * Offline-first HTTP sync engine using pure @ohos.net.http + @ohos.net.connection.
 * Features: SQLite row-locking, single/batch upload, delete-on-2xx, 401/403 JWT/SAS token refresh,
 * network recovery auto-flush, and server-to-client JSON RPC.
 */
export class HttpService {
  private config: ConfigStore;
  private db: DataStore;
  private keeper: BackgroundKeeper;
  private busy: boolean = false;
  private connected: boolean = true;
  private netConn: connection.NetConnection | null = null;
  private rpcHandler: RpcCommandHandler | null = null;

  constructor(config: ConfigStore, db: DataStore, keeper: BackgroundKeeper) {
    this.config = config;
    this.db = db;
    this.keeper = keeper;
  }

  setRpcHandler(handler: RpcCommandHandler): void {
    this.rpcHandler = handler;
  }

  startConnectivityMonitoring(): void {
    if (this.netConn !== null) {
      return;
    }
    try {
      this.netConn = connection.createNetConnection();
      this.netConn.on('netAvailable', () => {
        const wasOffline = !this.connected;
        this.connected = true;
        this.emitConnectivity(true);
        if (wasOffline && this.config.enabled && this.config.http.autoSync && this.config.http.url.length > 0) {
          this.flush(true).catch(() => {});
        }
      });
      this.netConn.on('netLost', () => {
        this.connected = false;
        this.emitConnectivity(false);
      });
      this.netConn.register(() => {});
    } catch (_e) {
      this.netConn = null;
    }
  }

  stopConnectivityMonitoring(): void {
    if (this.netConn !== null) {
      try {
        this.netConn.unregister(() => {});
      } catch (_e) {
        // Ignore
      }
      this.netConn = null;
    }
  }

  private emitConnectivity(isConnected: boolean): void {
    const m = new Map<string, Object>();
    m.set('connected', isConnected);
    EventBus.getInstance().emit(EventName.CONNECTIVITYCHANGE, m);
  }

  async isCellularOnly(): Promise<boolean> {
    try {
      const netHandle = await connection.getDefaultNet();
      const caps = await connection.getNetCapabilities(netHandle);
      const bearers = caps.bearerTypes;
      let hasCellular = false;
      let hasWifi = false;
      for (let i = 0; i < bearers.length; i++) {
        if (bearers[i] === connection.NetBearType.BEARER_CELLULAR) {
          hasCellular = true;
        } else if (bearers[i] === connection.NetBearType.BEARER_WIFI) {
          hasWifi = true;
        }
      }
      return hasCellular && !hasWifi;
    } catch (_e) {
      return false;
    }
  }

  async flush(force: boolean = false): Promise<Array<Map<string, Object>>> {
    if (!this.connected) {
      if (force) {
        throw new Error('HTTP_SERVICE_NO_CONNECTION');
      }
      return [];
    }
    if (this.config.http.url.length === 0) {
      return [];
    }
    if (this.busy) {
      if (force) {
        throw new Error('HTTP_SERVICE_BUSY');
      }
      return [];
    }
    if (!force && this.config.http.disableAutoSyncOnCellular) {
      if (await this.isCellularOnly()) {
        return [];
      }
    }
    if (!force && this.config.http.autoSyncThreshold > 0) {
      const count = await this.db.getLocationCount();
      if (count < this.config.http.autoSyncThreshold) {
        return [];
      }
    }

    this.busy = true;
    const bgTaskId = this.keeper.startBackgroundTask('BGGeoHttpSync');
    const synced: Array<Map<string, Object>> = [];
    try {
      while (true) {
        const batchSize = this.config.http.batchSync
          ? (this.config.http.maxBatchSize > 0 ? this.config.http.maxBatchSize : 100)
          : 1;
        const records = await this.db.lockNextLocations(batchSize);
        if (records.length === 0) {
          break;
        }
        const ok = await this.uploadRecords(records, true);
        if (!ok) {
          break;
        }
        for (let i = 0; i < records.length; i++) {
          try {
            synced.push(ConfigStore.recordToMap(JSON.parse(records[i].data) as Record<string, Object>));
          } catch (_e) {
            // Skip
          }
        }
      }
    } finally {
      this.busy = false;
      this.keeper.finishBackgroundTask(bgTaskId);
    }
    return synced;
  }

  private async uploadRecords(records: Array<StoredLocationRecord>, allowAuthRefresh: boolean): Promise<boolean> {
    const ids: Array<number> = [];
    const renderedItems: Array<Object> = [];
    for (let i = 0; i < records.length; i++) {
      ids.push(records[i].id);
      try {
        const rawObj = JSON.parse(records[i].data) as Record<string, Object>;
        const tmpl = (rawObj['geofence'] !== undefined && this.config.persistence.geofenceTemplate.length > 0)
          ? this.config.persistence.geofenceTemplate
          : this.config.persistence.locationTemplate;
        if (tmpl.length > 0) {
          const renderedStr = DataStore.renderTemplate(tmpl, rawObj);
          try {
            renderedItems.push(JSON.parse(renderedStr) as Object);
          } catch (_e) {
            renderedItems.push(renderedStr);
          }
        } else {
          renderedItems.push(rawObj);
        }
      } catch (_e) {
        renderedItems.push(records[i].data);
      }
    }

    // httpRootProperty root-wrapping and merge semantics:
    // When rootProperty == ".", batchSync posts a raw JSON array; single mode merges params into the root object.
    const rootProp = this.config.http.rootProperty.length > 0 ? this.config.http.rootProperty : 'location';
    let serializedBody: string;
    if (rootProp === '.') {
      if (this.config.http.batchSync) {
        serializedBody = JSON.stringify(renderedItems);
      } else {
        const firstItem = renderedItems[0];
        if (firstItem !== null && typeof firstItem === 'object' && !Array.isArray(firstItem)) {
          const merged: Record<string, Object> = ConfigStore.mapToPlainObject(this.config.http.params);
          const itemRec = firstItem as Record<string, Object>;
          const itemKeys = Object.keys(itemRec);
          for (let i = 0; i < itemKeys.length; i++) {
            merged[itemKeys[i]] = itemRec[itemKeys[i]];
          }
          serializedBody = JSON.stringify(merged);
        } else {
          serializedBody = JSON.stringify(firstItem);
        }
      }
    } else {
      const bodyObj: Record<string, Object> = ConfigStore.mapToPlainObject(this.config.http.params);
      bodyObj[rootProp] = this.config.http.batchSync ? renderedItems : renderedItems[0];
      serializedBody = JSON.stringify(bodyObj);
    }

    const headers: Record<string, string> = {};
    headers['Content-Type'] = 'application/json; charset=utf-8';
    this.config.http.headers.forEach((val: Object, key: string) => {
      headers[key] = String(val);
    });
    if (this.config.authorization.accessToken.length > 0) {
      const prefix = this.config.authorization.strategy.toUpperCase() === 'SAS' ? 'SharedAccessSignature' : 'Bearer';
      headers['Authorization'] = `${prefix} ${this.config.authorization.accessToken}`;
    }

    const client = http.createHttp();
    try {
      const method = this.config.http.method.toUpperCase() === 'PUT'
        ? http.RequestMethod.PUT
        : http.RequestMethod.POST;
      const resp = await client.request(this.config.http.url, {
        method: method,
        header: headers,
        extraData: serializedBody,
        connectTimeout: this.config.http.timeout,
        readTimeout: this.config.http.timeout,
        expectDataType: http.HttpDataType.STRING
      });

      const status = resp.responseCode;
      const responseText = typeof resp.result === 'string' ? resp.result : String(resp.result ?? '');
      const success = status >= 200 && status < 300;

      const evt = new Map<string, Object>();
      evt.set('status', status);
      evt.set('success', success);
      evt.set('responseText', responseText);
      EventBus.getInstance().emit(EventName.HTTP, evt);

      if (success) {
        await this.db.deleteLocationsByIds(ids);
        this.processServerRpc(responseText);
        return true;
      }

      if ((status === 401 || status === 403) && allowAuthRefresh && this.config.authorization.refreshUrl.length > 0) {
        const refreshed = await this.refreshAuthorizationToken();
        if (refreshed) {
          return this.uploadRecords(records, false);
        }
      }

      await this.db.unlockLocations(ids);
      return false;
    } catch (err) {
      await this.db.unlockLocations(ids);
      const evt = new Map<string, Object>();
      evt.set('status', 0);
      evt.set('success', false);
      evt.set('responseText', String(err));
      EventBus.getInstance().emit(EventName.HTTP, evt);
      return false;
    } finally {
      client.destroy();
    }
  }

  private async refreshAuthorizationToken(): Promise<boolean> {
    const auth = this.config.authorization;
    const payloadObj: Record<string, Object> = ConfigStore.mapToPlainObject(auth.refreshPayload);
    const keys = Object.keys(payloadObj);
    for (let i = 0; i < keys.length; i++) {
      const k = keys[i];
      if (payloadObj[k] === '{refreshToken}') {
        payloadObj[k] = auth.refreshToken;
      } else if (payloadObj[k] === '{accessToken}') {
        payloadObj[k] = auth.accessToken;
      }
    }
    if (keys.length === 0 && auth.refreshToken.length > 0) {
      payloadObj['refresh_token'] = auth.refreshToken;
    }

    const headers: Record<string, string> = {};
    headers['Content-Type'] = 'application/json; charset=utf-8';
    auth.refreshHeaders.forEach((v: Object, k: string) => {
      headers[k] = String(v).split('{accessToken}').join(auth.accessToken);
    });

    const client = http.createHttp();
    try {
      const resp = await client.request(auth.refreshUrl, {
        method: http.RequestMethod.POST,
        header: headers,
        extraData: JSON.stringify(payloadObj),
        connectTimeout: this.config.http.timeout,
        readTimeout: this.config.http.timeout,
        expectDataType: http.HttpDataType.STRING
      });
      const status = resp.responseCode;
      const bodyStr = typeof resp.result === 'string' ? resp.result : '';
      const ok = status >= 200 && status < 300;
      const authEvent = new Map<string, Object>();
      authEvent.set('status', status);
      if (ok && bodyStr.length > 0) {
        const parsed = JSON.parse(bodyStr) as Record<string, Object>;
        const newAccess = String(parsed['access_token'] ?? parsed['accessToken'] ?? '');
        const newRefresh = String(parsed['refresh_token'] ?? parsed['refreshToken'] ?? auth.refreshToken);
        const newExpires = ConfigStore.asNum(parsed['expires'] ?? parsed['expires_in'], auth.expires);
        if (newAccess.length > 0) {
          auth.accessToken = newAccess;
          auth.refreshToken = newRefresh;
          auth.expires = newExpires;
          authEvent.set('response', ConfigStore.recordToMap(parsed));
          EventBus.getInstance().emit(EventName.AUTHORIZATION, authEvent);
          return true;
        }
      }
      authEvent.set('error', `Token refresh failed (status ${status})`);
      EventBus.getInstance().emit(EventName.AUTHORIZATION, authEvent);
      return false;
    } catch (err) {
      const authEvent = new Map<string, Object>();
      authEvent.set('status', 0);
      authEvent.set('error', String(err));
      EventBus.getInstance().emit(EventName.AUTHORIZATION, authEvent);
      return false;
    } finally {
      client.destroy();
    }
  }

  private processServerRpc(responseText: string): void {
    if (!responseText || responseText.length === 0 || !this.rpcHandler) {
      return;
    }
    try {
      const json = JSON.parse(responseText) as Record<string, Object>;
      const cmds = json['background_geolocation'];
      if (Array.isArray(cmds) && cmds.length > 0) {
        this.rpcHandler(cmds as Array<Object>);
      }
    } catch (_e) {
      // Response is not JSON or has no RPC commands.
    }
  }

  async uploadLog(url: string, logText: string): Promise<boolean> {
    const client = http.createHttp();
    try {
      const headers: Record<string, string> = {};
      headers['Content-Type'] = 'text/plain; charset=utf-8';
      this.config.http.headers.forEach((v: Object, k: string) => {
        headers[k] = String(v);
      });
      const resp = await client.request(url, {
        method: http.RequestMethod.POST,
        header: headers,
        extraData: logText,
        connectTimeout: this.config.http.timeout,
        readTimeout: this.config.http.timeout
      });
      return resp.responseCode >= 200 && resp.responseCode < 300;
    } finally {
      client.destroy();
    }
  }

}
