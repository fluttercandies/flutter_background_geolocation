import common from '@ohos.app.ability.common';
import util from '@ohos.util';
import { ConfigStore } from './config/ConfigStore';
import { DataStore, GeofenceRecord } from './data/DataStore';
import { EventBus, EventName } from './EventBus';
import { GeofenceManager } from './geofence/GeofenceManager';
import { MotionDetector } from './motion/MotionDetector';
import { BackgroundKeeper } from './background/BackgroundKeeper';
import { HttpService } from './http/HttpService';
import { SystemServices } from './system/SystemServices';
import { TrackingService } from './tracking/TrackingService';

/**
 * Process-wide OpenHarmony BackgroundGeolocation core engine facade.
 * Wires all 10 open-source subsystems and handles Server-to-Client RPC commands.
 */
export class BGGeoEngine {
  private static instance: BGGeoEngine | null = null;

  readonly config: ConfigStore;
  readonly db: DataStore;
  readonly keeper: BackgroundKeeper;
  readonly sys: SystemServices;
  readonly geofenceManager: GeofenceManager;
  readonly motionDetector: MotionDetector;
  readonly httpService: HttpService;
  readonly tracking: TrackingService;

  private initialized: boolean = false;
  private readyCalled: boolean = false;

  private constructor() {
    this.config = new ConfigStore();
    this.db = new DataStore(this.config);
    this.keeper = new BackgroundKeeper(this.config, this.db);
    this.sys = new SystemServices();
    this.geofenceManager = new GeofenceManager(this.config, this.db);
    this.motionDetector = new MotionDetector(this.config, this.db);
    this.httpService = new HttpService(this.config, this.db, this.keeper);
    this.tracking = new TrackingService(
      this.config,
      this.db,
      this.geofenceManager,
      this.motionDetector,
      this.keeper,
      this.httpService,
      this.sys
    );

    this.httpService.setRpcHandler((commands: Array<Object>) => {
      this.executeRpcCommands(commands);
    });
  }

  static getInstance(): BGGeoEngine {
    if (BGGeoEngine.instance === null) {
      BGGeoEngine.instance = new BGGeoEngine();
    }
    return BGGeoEngine.instance;
  }

  async ensureInitialized(context: common.Context): Promise<void> {
    this.sys.setContext(context);
    this.keeper.setContext(context);
    if (this.initialized) {
      return;
    }
    await this.config.init(context);
    await this.db.init(context);
    this.initialized = true;
    this.sys.startProviderMonitoring();
  }

  setUIAbilityContext(uiContext: common.UIAbilityContext | null): void {
    this.sys.setUIAbilityContext(uiContext);
    this.keeper.setUIAbilityContext(uiContext);
    if (uiContext !== null) {
      this.tracking.setAbilityIdentity(
        uiContext.abilityInfo.bundleName,
        uiContext.abilityInfo.name
      );
    }
  }

  async ready(params: Map<string, Object> | null): Promise<Map<string, Object>> {
    if (params !== null) {
      const shouldReset = ConfigStore.asBool(params.get('reset'), true);
      if (shouldReset || this.config.isFirstBoot || !this.readyCalled) {
        this.config.applyConfigMap(params, true);
      }
    }
    this.readyCalled = true;

    // Emit initial providerchange as required by Dart docs
    this.sys.getProviderState().then((ps: Map<string, Object>) => {
      EventBus.getInstance().emit(EventName.PROVIDERCHANGE, ps);
    }).catch(() => {});

    if (this.config.schedulerEnabled && this.config.app.schedule.length > 0) {
      this.startSchedule();
    } else if (this.config.enabled) {
      await this.tracking.start(this.config.trackingMode);
    }
    return this.config.toStateMap();
  }

  async reset(params: Map<string, Object> | null): Promise<Map<string, Object>> {
    this.config.reset(params !== null ? params : undefined);
    return this.config.toStateMap();
  }

  setConfig(params: Map<string, Object>): Map<string, Object> {
    this.config.applyConfigMap(params, true);
    return this.config.toStateMap();
  }

  getState(): Map<string, Object> {
    return this.config.toStateMap();
  }

  async start(): Promise<Map<string, Object>> {
    await this.tracking.start(1);
    return this.config.toStateMap();
  }

  async startGeofences(): Promise<Map<string, Object>> {
    await this.tracking.start(0);
    return this.config.toStateMap();
  }

  async stop(): Promise<Map<string, Object>> {
    await this.tracking.stop();
    return this.config.toStateMap();
  }

  startSchedule(): Map<string, Object> {
    const ok = this.keeper.startSchedule((shouldEnable: boolean, trackingMode: number) => {
      if (shouldEnable) {
        this.tracking.start(trackingMode).then(() => {
          EventBus.getInstance().emit(EventName.SCHEDULE, this.config.toStateMap());
        }).catch(() => {});
      } else {
        this.tracking.stop().then(() => {
          EventBus.getInstance().emit(EventName.SCHEDULE, this.config.toStateMap());
        }).catch(() => {});
      }
    });
    if (!ok) {
      throw new Error('Failed to start schedule.  Did you configure a #schedule?');
    }
    return this.config.toStateMap();
  }

  stopSchedule(): Map<string, Object> {
    this.keeper.stopSchedule();
    return this.config.toStateMap();
  }

  async insertLocation(params: Map<string, Object>): Promise<string> {
    const ts = ConfigStore.asStr(params.get('timestamp'), '');
    if (ts.length === 0) {
      throw new Error('insertLocation params must contain location.timestamp');
    }
    let uuid = ConfigStore.asStr(params.get('uuid'), '');
    if (uuid.length === 0) {
      uuid = util.generateRandomUUID(true);
      params.set('uuid', uuid);
    }
    const jsonStr = JSON.stringify(ConfigStore.mapToPlainObject(params));
    await this.db.insertLocation(uuid, ts, jsonStr);
    if (this.config.http.autoSync && this.config.http.url.length > 0) {
      this.httpService.flush(false).catch(() => {});
    }
    return uuid;
  }

  async getGeofences(): Promise<Array<Map<string, Object>>> {
    const list = await this.db.getAllGeofences();
    const out: Array<Map<string, Object>> = [];
    for (let i = 0; i < list.length; i++) {
      out.push(list[i].toMap());
    }
    return out;
  }

  async getGeofence(identifier: string): Promise<Map<string, Object>> {
    const g: GeofenceRecord | null = await this.db.getGeofence(identifier);
    if (g === null) {
      throw new Error('404');
    }
    return g.toMap();
  }

  private executeRpcCommands(commands: Array<Object>): void {
    for (let i = 0; i < commands.length; i++) {
      const cmd = commands[i];
      if (!Array.isArray(cmd)) {
        continue;
      }
      const cmdArr: Array<Object> = cmd as Array<Object>;
      if (cmdArr.length === 0) {
        continue;
      }
      const name: string = String(cmdArr[0]);
      const arg: Object | null = cmdArr.length > 1 ? cmdArr[1] : null;
      this.db.log(3, 'RPC', `Executing server command: ${name}`);
      if (name === 'setConfig') {
        const m = ConfigStore.asMap(arg as Object);
        if (m !== null) {
          this.setConfig(m);
        }
      } else if (name === 'stop') {
        this.stop().catch(() => {});
      } else if (name === 'start') {
        this.start().catch(() => {});
      } else if (name === 'startGeofences') {
        this.startGeofences().catch(() => {});
      } else if (name === 'changePace') {
        const target = ConfigStore.asBool(arg as Object, false);
        if (this.config.isMoving !== target) {
          this.tracking.changePace(target).catch(() => {});
        }
      } else if (name === 'sync') {
        this.httpService.flush(true).catch(() => {});
      } else if (name === 'uploadLog' && typeof arg === 'string') {
        this.db.getLog().then((text: string) => {
          this.httpService.uploadLog(arg, text).catch(() => {});
        }).catch(() => {});
      }
    }
  }
}
