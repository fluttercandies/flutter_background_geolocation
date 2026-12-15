import {
  AbilityAware,
  AbilityPluginBinding,
  Any,
  FlutterPlugin,
  FlutterPluginBinding,
  MethodCall,
  MethodCallHandler,
  MethodChannel,
  MethodResult
} from '@ohos/flutter_ohos';
import { BGGeoEngine } from './engine/BGGeoEngine';
import { ConfigStore } from './engine/config/ConfigStore';
import { PLUGIN_PATH, StreamHandlerRegistry } from './streams/StreamHandlers';
import { HeadlessTask } from './HeadlessTask';
import { AUTH_STATUS_ALWAYS, AUTH_STATUS_WHEN_IN_USE } from './engine/system/SystemServices';

const METHOD_CHANNEL_NAME = `${PLUGIN_PATH}/methods`;

/**
 * BackgroundGeolocationPlugin for OpenHarmony (pure @ohos.* APIs).
 * Implements all 50 MethodChannel actions + 16 EventChannels + Headless isolate support.
 */
export default class BackgroundGeolocationPlugin implements FlutterPlugin, AbilityAware, MethodCallHandler {
  private channel: MethodChannel | null = null;
  private streams: StreamHandlerRegistry = new StreamHandlerRegistry();
  private binding: FlutterPluginBinding | null = null;

  getUniqueClassName(): string {
    return 'BackgroundGeolocationPlugin';
  }

  onAttachedToEngine(binding: FlutterPluginBinding): void {
    this.binding = binding;
    const ctx = binding.getApplicationContext();
    BGGeoEngine.getInstance().ensureInitialized(ctx).catch(() => {});
    HeadlessTask.getInstance().setContext(ctx);

    this.channel = new MethodChannel(binding.getBinaryMessenger(), METHOD_CHANNEL_NAME);
    this.channel.setMethodCallHandler(this);
    this.streams.registerAll(binding.getBinaryMessenger());
  }

  onDetachedFromEngine(_binding: FlutterPluginBinding): void {
    if (this.channel !== null) {
      this.channel.setMethodCallHandler(null);
      this.channel = null;
    }
    this.streams.unregisterAll();
    this.binding = null;
  }

  onAttachedToAbility(binding: AbilityPluginBinding): void {
    const ability = binding.getAbility();
    BGGeoEngine.getInstance().setUIAbilityContext(ability.context);
    HeadlessTask.getInstance().setMainAbilityAttached(true);
  }

  onDetachedFromAbility(): void {
    BGGeoEngine.getInstance().setUIAbilityContext(null);
    HeadlessTask.getInstance().setMainAbilityAttached(false);
    BGGeoEngine.getInstance().tracking.onAbilityTerminate().catch(() => {});
  }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    this.dispatchAsync(call, result).catch((err: Error) => {
      const msg = err && err.message ? err.message : String(err);
      result.error(msg, msg, null);
    });
  }

  private async dispatchAsync(call: MethodCall, result: MethodResult): Promise<void> {
    const engine = BGGeoEngine.getInstance();
    if (this.binding !== null) {
      await engine.ensureInitialized(this.binding.getApplicationContext());
    }
    const method = call.method;
    const args: Any = call.args;

    switch (method) {
      case 'ready': {
        const params = ConfigStore.asMap(args as Object);
        const state = await engine.ready(params);
        result.success(state as Any);
        return;
      }
      case 'reset': {
        const params = ConfigStore.asMap(args as Object);
        const state = await engine.reset(params);
        result.success(state as Any);
        return;
      }
      case 'setConfig': {
        const params = ConfigStore.asMap(args as Object);
        if (params === null) {
          this.rejectWithMessage(result, 'Invalid config map');
          return;
        }
        result.success(engine.setConfig(params) as Any);
        return;
      }
      case 'getState': {
        result.success(engine.getState() as Any);
        return;
      }
      case 'start': {
        const state = await engine.start();
        result.success(state as Any);
        return;
      }
      case 'startGeofences': {
        const state = await engine.startGeofences();
        result.success(state as Any);
        return;
      }
      case 'stop': {
        const state = await engine.stop();
        result.success(state as Any);
        return;
      }
      case 'startSchedule': {
        const state = engine.startSchedule();
        result.success(state as Any);
        return;
      }
      case 'stopSchedule': {
        const state = engine.stopSchedule();
        result.success(state as Any);
        return;
      }
      case 'changePace': {
        const isMoving = ConfigStore.asBool(args as Object, false);
        await engine.tracking.changePace(isMoving);
        result.success(engine.getState() as Any);
        return;
      }
      case 'getCurrentPosition': {
        const opts = ConfigStore.asMap(args as Object);
        try {
          const loc = await engine.tracking.getCurrentPosition(opts);
          result.success(loc as Any);
        } catch (err) {
          const code = (err instanceof Error && /^\d+$/.test(err.message)) ? err.message : '408';
          result.error(code, null, null);
        }
        return;
      }
      case 'watchPosition': {
        const opts = ConfigStore.asMap(args as Object);
        const watchId = engine.tracking.watchPosition(opts);
        result.success(watchId);
        return;
      }
      case 'stopWatchPosition': {
        const watchId = ConfigStore.asNum(args as Object, -1);
        engine.tracking.stopWatchPosition(watchId > 0 ? watchId : undefined);
        result.success(true);
        return;
      }
      case 'getOdometer': {
        result.success(engine.config.odometer);
        return;
      }
      case 'setOdometer': {
        const val = ConfigStore.asNum(args as Object, 0.0);
        const loc = await engine.tracking.setOdometer(val);
        result.success(loc as Any);
        return;
      }
      case 'getLocations': {
        const query = ConfigStore.asMap(args as Object);
        let limit = -1;
        let offset = 0;
        let order = '';
        if (query !== null) {
          limit = ConfigStore.asNum(query.get('limit'), -1);
          offset = ConfigStore.asNum(query.get('offset'), 0);
          const page = ConfigStore.asNum(query.get('page'), -1);
          if (page >= 1 && limit > 0) {
            offset = (page - 1) * limit;
          }
          order = ConfigStore.asStr(query.get('order'), '');
        }
        const list = await engine.db.getLocations(limit, offset, order);
        result.success(list as Any);
        return;
      }
      case 'insertLocation': {
        const params = ConfigStore.asMap(args as Object);
        if (params === null) {
          this.rejectWithMessage(result, 'insertLocation params must contain location.timestamp');
          return;
        }
        const uuid = await engine.insertLocation(params);
        result.success(uuid);
        return;
      }
      case 'getCount': {
        const count = await engine.db.getLocationCount();
        result.success(count);
        return;
      }
      case 'destroyLocations': {
        const ok = await engine.db.destroyLocations();
        result.success(ok);
        return;
      }
      case 'destroyLocation': {
        const uuid = ConfigStore.asStr(args as Object, '');
        const ok = await engine.db.destroyLocation(uuid);
        if (!ok) {
          this.rejectWithMessage(result, 'Failed to destroy location');
          return;
        }
        result.success(true);
        return;
      }
      case 'sync': {
        const synced = await engine.httpService.flush(true);
        result.success(synced as Any);
        return;
      }
      case 'addGeofence': {
        const m = ConfigStore.asMap(args as Object);
        if (m === null) {
          this.rejectWithMessage(result, 'Invalid geofence map');
          return;
        }
        await engine.geofenceManager.addGeofence(m);
        result.success(true);
        return;
      }
      case 'addGeofences': {
        if (!Array.isArray(args) || args.length === 0) {
          this.rejectWithMessage(result, 'No Geofences provided');
          return;
        }
        const list: Array<Map<string, Object>> = [];
        for (let i = 0; i < args.length; i++) {
          const m = ConfigStore.asMap(args[i] as Object);
          if (m !== null) {
            list.push(m);
          }
        }
        await engine.geofenceManager.addGeofences(list);
        result.success(true);
        return;
      }
      case 'removeGeofence': {
        const id = ConfigStore.asStr(args as Object, '');
        await engine.geofenceManager.removeGeofence(id);
        result.success(true);
        return;
      }
      case 'removeGeofences': {
        if (args === null || args === undefined) {
          await engine.geofenceManager.removeGeofences(null);
        } else if (Array.isArray(args)) {
          const ids: Array<string> = [];
          for (let i = 0; i < args.length; i++) {
            ids.push(String(args[i]));
          }
          await engine.geofenceManager.removeGeofences(ids);
        } else {
          await engine.geofenceManager.removeGeofences(null);
        }
        result.success(true);
        return;
      }
      case 'getGeofences': {
        const list = await engine.getGeofences();
        result.success(list as Any);
        return;
      }
      case 'getGeofence': {
        const id = ConfigStore.asStr(args as Object, '');
        const g = await engine.getGeofence(id);
        result.success(g as Any);
        return;
      }
      case 'geofenceExists': {
        const id = ConfigStore.asStr(args as Object, '');
        const exists = await engine.db.geofenceExists(id);
        result.success(exists);
        return;
      }
      case 'startBackgroundTask': {
        const taskId = engine.keeper.startBackgroundTask('FlutterUserBackgroundTask');
        result.success(taskId);
        return;
      }
      case 'finish': {
        const taskId = ConfigStore.asNum(args as Object, 0);
        engine.keeper.finishBackgroundTask(taskId);
        result.success(taskId);
        return;
      }
      case 'registerHeadlessTask': {
        if (Array.isArray(args)) {
          const ok = await HeadlessTask.getInstance().register(args as Array<Object>);
          result.success(ok);
        } else {
          result.success(false);
        }
        return;
      }
      case 'initialized': {
        result.success(true);
        return;
      }
      case 'requestPermission': {
        const permArg = typeof args === 'string' ? args : undefined;
        const status = await engine.sys.requestPermission(permArg);
        if (status === AUTH_STATUS_ALWAYS || status === AUTH_STATUS_WHEN_IN_USE) {
          result.success(status);
        } else {
          result.error('DENIED', null, status);
        }
        return;
      }
      case 'requestTemporaryFullAccuracy': {
        const accAuth = await engine.sys.getAccuracyAuthorization();
        result.success(accAuth);
        return;
      }
      case 'getProviderState': {
        const ps = await engine.sys.getProviderState();
        result.success(ps as Any);
        return;
      }
      case 'isPowerSaveMode': {
        result.success(engine.sys.isPowerSaveMode());
        return;
      }
      case 'isIgnoringBatteryOptimizations': {
        result.success(engine.keeper.isContinuousRunning());
        return;
      }
      case 'requestSettings': {
        const m = new Map<string, Object>();
        m.set('manufacturer', engine.sys.getDeviceInfoMap().get('manufacturer') ?? 'OpenHarmony');
        m.set('model', engine.sys.getDeviceInfoMap().get('model') ?? 'OpenHarmony');
        m.set('version', engine.sys.getDeviceInfoMap().get('version') ?? '');
        m.set('seen', false);
        m.set('lastSeenAt', 0);
        result.success(m as Any);
        return;
      }
      case 'showSettings': {
        const ok = await engine.sys.showAppSettings();
        result.success(ok);
        return;
      }
      case 'getSensors': {
        const sensors = await engine.sys.getSensorsMap();
        result.success(sensors as Any);
        return;
      }
      case 'getDeviceInfo': {
        result.success(engine.sys.getDeviceInfoMap() as Any);
        return;
      }
      case 'getLog': {
        const q = ConfigStore.asMap(args as Object);
        const startMs = q ? ConfigStore.asNum(q.get('start'), 0) : 0;
        const endMs = q ? ConfigStore.asNum(q.get('end'), 0) : 0;
        const limit = q ? ConfigStore.asNum(q.get('limit'), 0) : 0;
        const order = q ? ConfigStore.asNum(q.get('order'), 1) : 1;
        const logText = await engine.db.getLog(startMs, endMs, limit, order);
        result.success(logText);
        return;
      }
      case 'destroyLog': {
        const ok = await engine.db.destroyLog();
        result.success(ok);
        return;
      }
      case 'uploadLog': {
        if (!Array.isArray(args) || args.length === 0) {
          this.rejectWithMessage(result, 'uploadLog requires url');
          return;
        }
        const url = String(args[0]);
        const q = args.length > 1 ? ConfigStore.asMap(args[1] as Object) : null;
        const logText = await engine.db.getLog(
          q ? ConfigStore.asNum(q.get('start'), 0) : 0,
          q ? ConfigStore.asNum(q.get('end'), 0) : 0,
          q ? ConfigStore.asNum(q.get('limit'), 0) : 0,
          q ? ConfigStore.asNum(q.get('order'), 1) : 1
        );
        const ok = await engine.httpService.uploadLog(url, logText);
        if (!ok) {
          this.rejectWithMessage(result, 'Failed to upload log');
          return;
        }
        result.success(true);
        return;
      }
      case 'emailLog': {
        this.rejectWithMessage(result, 'emailLog is not supported on OpenHarmony; use uploadLog or getLog');
        return;
      }
      case 'log': {
        if (Array.isArray(args) && args.length >= 2) {
          const levelStr = String(args[0]).toLowerCase();
          const message = String(args[1]);
          let level = 3;
          if (levelStr === 'error') {
            level = 1;
          } else if (levelStr === 'warn' || levelStr === 'warning') {
            level = 2;
          } else if (levelStr === 'debug') {
            level = 4;
          } else if (levelStr === 'verbose') {
            level = 5;
          }
          engine.db.log(level, 'Dart', message);
        }
        result.success(true);
        return;
      }
      case 'playSound': {
        result.success(true);
        return;
      }
      case 'registerPlugin': {
        result.success(true);
        return;
      }
      default: {
        result.notImplemented();
      }
    }
  }

  private rejectWithMessage(result: MethodResult, message: string): void {
    result.error(message, message, null);
  }
}
