import preferences from '@ohos.data.preferences';
import common from '@ohos.app.ability.common';

export class LocationFilterConfigState {
  policy: number = 1; // 0=PassThrough, 1=Adjust, 2=Conservative
  odometerPolicy: number = 1;
  useKalman: boolean = true;
  odometerUseKalmanFilter: boolean = true;
  kalmanProfile: number = 0; // 0=Default, 1=Aggressive, 2=Conservative
  kalmanDebug: boolean = false;
  filterDebug: boolean = false;
  rollingWindow: number = 5;
  burstWindow: number = 10.0;
  maxBurstDistance: number = 300.0;
  trackingAccuracyThreshold: number = 100.0;
  odometerAccuracyThreshold: number = 20.0;
  maxImpliedSpeed: number = 60.0;

  toMap(): Map<string, Object> {
    const m = new Map<string, Object>();
    m.set('policy', this.policy);
    m.set('odometerPolicy', this.odometerPolicy);
    m.set('useKalman', this.useKalman);
    m.set('odometerUseKalmanFilter', this.odometerUseKalmanFilter);
    m.set('kalmanProfile', this.kalmanProfile);
    m.set('kalmanDebug', this.kalmanDebug);
    m.set('filterDebug', this.filterDebug);
    m.set('rollingWindow', this.rollingWindow);
    m.set('burstWindow', this.burstWindow);
    m.set('maxBurstDistance', this.maxBurstDistance);
    m.set('trackingAccuracyThreshold', this.trackingAccuracyThreshold);
    m.set('odometerAccuracyThreshold', this.odometerAccuracyThreshold);
    m.set('maxImpliedSpeed', this.maxImpliedSpeed);
    return m;
  }
}

export class GeoConfigState {
  desiredAccuracy: number = -1; // HIGH
  distanceFilter: number = 10.0;
  stationaryRadius: number = 25.0;
  locationUpdateInterval: number = 1000;
  fastestLocationUpdateInterval: number = 500;
  locationTimeout: number = 60;
  deferTime: number = 0;
  disableElasticity: boolean = false;
  elasticityMultiplier: number = 1.0;
  allowIdenticalLocations: boolean = false;
  enableTimestampMeta: boolean = false;
  useSignificantChangesOnly: boolean = false;
  disableLocationAuthorizationAlert: boolean = false;
  locationAuthorizationRequest: string = 'Always';
  stopTimeout: number = 5; // minutes
  stopAfterElapsedMinutes: number = 0;
  geofenceProximityRadius: number = 1000;
  geofenceInitialTriggerEntry: boolean = true;
  geofenceModeHighAccuracy: boolean = false;
  pausesLocationUpdatesAutomatically: boolean = true;
  showsBackgroundLocationIndicator: boolean = false;
  activityType: number = 1;
  filter: LocationFilterConfigState = new LocationFilterConfigState();

  toMap(): Map<string, Object> {
    const m = new Map<string, Object>();
    m.set('desiredAccuracy', this.desiredAccuracy);
    m.set('distanceFilter', this.distanceFilter);
    m.set('stationaryRadius', this.stationaryRadius);
    m.set('locationUpdateInterval', this.locationUpdateInterval);
    m.set('fastestLocationUpdateInterval', this.fastestLocationUpdateInterval);
    m.set('locationTimeout', this.locationTimeout);
    m.set('deferTime', this.deferTime);
    m.set('disableElasticity', this.disableElasticity);
    m.set('elasticityMultiplier', this.elasticityMultiplier);
    m.set('allowIdenticalLocations', this.allowIdenticalLocations);
    m.set('enableTimestampMeta', this.enableTimestampMeta);
    m.set('useSignificantChangesOnly', this.useSignificantChangesOnly);
    m.set('disableLocationAuthorizationAlert', this.disableLocationAuthorizationAlert);
    m.set('locationAuthorizationRequest', this.locationAuthorizationRequest);
    m.set('stopTimeout', this.stopTimeout);
    m.set('stopAfterElapsedMinutes', this.stopAfterElapsedMinutes);
    m.set('geofenceProximityRadius', this.geofenceProximityRadius);
    m.set('geofenceInitialTriggerEntry', this.geofenceInitialTriggerEntry);
    m.set('geofenceModeHighAccuracy', this.geofenceModeHighAccuracy);
    m.set('pausesLocationUpdatesAutomatically', this.pausesLocationUpdatesAutomatically);
    m.set('showsBackgroundLocationIndicator', this.showsBackgroundLocationIndicator);
    m.set('activityType', this.activityType);
    m.set('filter', this.filter.toMap());
    return m;
  }
}

export class ActivityConfigState {
  activityRecognitionInterval: number = 10000;
  minimumActivityRecognitionConfidence: number = 75;
  disableStopDetection: boolean = false;
  stopDetectionDelay: number = 0; // minutes
  disableMotionActivityUpdates: boolean = false;
  stopOnStationary: boolean = false;
  motionTriggerDelay: number = 0; // ms
  triggerActivities: string = '';

  toMap(): Map<string, Object> {
    const m = new Map<string, Object>();
    m.set('activityRecognitionInterval', this.activityRecognitionInterval);
    m.set('minimumActivityRecognitionConfidence', this.minimumActivityRecognitionConfidence);
    m.set('disableStopDetection', this.disableStopDetection);
    m.set('stopDetectionDelay', this.stopDetectionDelay);
    m.set('disableMotionActivityUpdates', this.disableMotionActivityUpdates);
    m.set('stopOnStationary', this.stopOnStationary);
    m.set('motionTriggerDelay', this.motionTriggerDelay);
    m.set('triggerActivities', this.triggerActivities);
    return m;
  }
}

export class AuthorizationConfigState {
  strategy: string = 'JWT';
  accessToken: string = '';
  refreshToken: string = '';
  refreshUrl: string = '';
  refreshPayload: Map<string, Object> = new Map();
  refreshHeaders: Map<string, Object> = new Map();
  expires: number = -1;

  toMap(): Map<string, Object> {
    const m = new Map<string, Object>();
    m.set('strategy', this.strategy);
    m.set('accessToken', this.accessToken);
    m.set('refreshToken', this.refreshToken);
    m.set('refreshUrl', this.refreshUrl);
    m.set('refreshPayload', this.refreshPayload);
    m.set('refreshHeaders', this.refreshHeaders);
    m.set('expires', this.expires);
    return m;
  }
}

export class HttpConfigState {
  url: string = '';
  method: string = 'POST';
  autoSync: boolean = true;
  autoSyncThreshold: number = 0;
  batchSync: boolean = false;
  maxBatchSize: number = -1;
  headers: Map<string, Object> = new Map();
  params: Map<string, Object> = new Map();
  rootProperty: string = 'location';
  timeout: number = 60000;
  disableAutoSyncOnCellular: boolean = false;

  toMap(): Map<string, Object> {
    const m = new Map<string, Object>();
    m.set('url', this.url);
    m.set('method', this.method);
    m.set('autoSync', this.autoSync);
    m.set('autoSyncThreshold', this.autoSyncThreshold);
    m.set('batchSync', this.batchSync);
    m.set('maxBatchSize', this.maxBatchSize);
    m.set('headers', this.headers);
    m.set('params', this.params);
    m.set('rootProperty', this.rootProperty);
    m.set('timeout', this.timeout);
    m.set('disableAutoSyncOnCellular', this.disableAutoSyncOnCellular);
    return m;
  }
}

export class PersistenceConfigState {
  persistMode: number = 2; // 2=ALL, 1=LOCATION, -1=GEOFENCE, 0=NONE
  maxDaysToPersist: number = 1;
  maxRecordsToPersist: number = -1;
  locationsOrderDirection: string = 'ASC';
  extras: Map<string, Object> = new Map();
  locationTemplate: string = '';
  geofenceTemplate: string = '';
  disableAutoSyncOnCellular: boolean = false;

  toMap(): Map<string, Object> {
    const m = new Map<string, Object>();
    m.set('persistMode', this.persistMode);
    m.set('maxDaysToPersist', this.maxDaysToPersist);
    m.set('maxRecordsToPersist', this.maxRecordsToPersist);
    m.set('locationsOrderDirection', this.locationsOrderDirection);
    m.set('extras', this.extras);
    m.set('locationTemplate', this.locationTemplate);
    m.set('geofenceTemplate', this.geofenceTemplate);
    return m;
  }
}

export class NotificationConfigState {
  title: string = '';
  text: string = 'Location Service activated';
  channelName: string = 'Background Geolocation';
  channelId: string = 'BGGeoEngine';
  sticky: boolean = false;
  priority: number = 0;

  toMap(): Map<string, Object> {
    const m = new Map<string, Object>();
    m.set('title', this.title);
    m.set('text', this.text);
    m.set('channelName', this.channelName);
    m.set('channelId', this.channelId);
    m.set('sticky', this.sticky);
    m.set('priority', this.priority);
    return m;
  }
}

export class AppConfigState {
  stopOnTerminate: boolean = true;
  startOnBoot: boolean = false;
  enableHeadless: boolean = false;
  heartbeatInterval: number = -1;
  preventSuspend: boolean = false;
  schedule: Array<string> = [];
  scheduleUseAlarmManager: boolean = false;
  notification: NotificationConfigState = new NotificationConfigState();

  toMap(): Map<string, Object> {
    const m = new Map<string, Object>();
    m.set('stopOnTerminate', this.stopOnTerminate);
    m.set('startOnBoot', this.startOnBoot);
    m.set('enableHeadless', this.enableHeadless);
    m.set('heartbeatInterval', this.heartbeatInterval);
    m.set('preventSuspend', this.preventSuspend);
    m.set('schedule', this.schedule.slice());
    m.set('scheduleUseAlarmManager', this.scheduleUseAlarmManager);
    m.set('notification', this.notification.toMap());
    return m;
  }
}

export class LoggerConfigState {
  debug: boolean = false;
  logLevel: number = 3; // INFO
  logMaxDays: number = 3;

  toMap(): Map<string, Object> {
    const m = new Map<string, Object>();
    m.set('debug', this.debug);
    m.set('logLevel', this.logLevel);
    m.set('logMaxDays', this.logMaxDays);
    return m;
  }
}

export type ConfigChangeCallback = (dirtyKeys: Set<string>) => void;

const PREFS_NAME = 'bg_geo_config_store';
const KEY_CONFIG_JSON = 'config_json';
const KEY_ODOMETER = 'odometer';
const KEY_ENABLED = 'enabled';
const KEY_IS_MOVING = 'is_moving';
const KEY_TRACKING_MODE = 'tracking_mode';
const KEY_SCHEDULER_ENABLED = 'scheduler_enabled';
const KEY_IS_FIRST_BOOT = 'is_first_boot';
const KEY_STATIONARY_LOC = 'stationary_location';
const KEY_HEADLESS_REG_ID = 'headless_reg_id';
const KEY_HEADLESS_CLIENT_ID = 'headless_client_id';

/**
 * Unified Config & State store persisted via @ohos.data.preferences.
 * Accepts both compound configuration maps and flat configuration maps.
 */
export class ConfigStore {
  app: AppConfigState = new AppConfigState();
  geolocation: GeoConfigState = new GeoConfigState();
  http: HttpConfigState = new HttpConfigState();
  activity: ActivityConfigState = new ActivityConfigState();
  persistence: PersistenceConfigState = new PersistenceConfigState();
  logger: LoggerConfigState = new LoggerConfigState();
  authorization: AuthorizationConfigState = new AuthorizationConfigState();

  enabled: boolean = false;
  isMoving: boolean = false;
  trackingMode: number = 1; // 1=LOCATION, 0=GEOFENCES
  schedulerEnabled: boolean = false;
  odometer: number = 0.0;
  didLaunchInBackground: boolean = false;
  didDeviceReboot: boolean = false;
  isFirstBoot: boolean = true;

  private prefs: preferences.Preferences | null = null;
  private listeners: Array<ConfigChangeCallback> = [];

  async init(context: common.Context): Promise<void> {
    if (this.prefs !== null) {
      return;
    }
    this.prefs = await preferences.getPreferences(context, PREFS_NAME);
    const firstBootVal = await this.prefs.get(KEY_IS_FIRST_BOOT, true);
    this.isFirstBoot = Boolean(firstBootVal);
    if (this.isFirstBoot) {
      await this.prefs.put(KEY_IS_FIRST_BOOT, false);
    }
    this.enabled = Boolean(await this.prefs.get(KEY_ENABLED, false));
    this.isMoving = Boolean(await this.prefs.get(KEY_IS_MOVING, false));
    this.trackingMode = Number(await this.prefs.get(KEY_TRACKING_MODE, 1));
    this.schedulerEnabled = Boolean(await this.prefs.get(KEY_SCHEDULER_ENABLED, false));
    this.odometer = Number(await this.prefs.get(KEY_ODOMETER, 0.0));

    const savedJson = String(await this.prefs.get(KEY_CONFIG_JSON, ''));
    if (savedJson.length > 0) {
      try {
        const parsed = JSON.parse(savedJson) as Record<string, Object>;
        const map = ConfigStore.recordToMap(parsed);
        this.applyConfigMap(map, false);
      } catch (_e) {
        // Keep defaults on corrupted preferences.
      }
    }
    await this.prefs.flush();
  }

  addListener(cb: ConfigChangeCallback): void {
    this.listeners.push(cb);
  }

  reset(newConfig?: Map<string, Object>): void {
    this.app = new AppConfigState();
    this.geolocation = new GeoConfigState();
    this.http = new HttpConfigState();
    this.activity = new ActivityConfigState();
    this.persistence = new PersistenceConfigState();
    this.logger = new LoggerConfigState();
    this.authorization = new AuthorizationConfigState();
    if (newConfig && newConfig.size > 0) {
      this.applyConfigMap(newConfig, true);
    } else {
      this.saveAsync();
      this.notifyListeners(new Set<string>(['*']));
    }
  }

  applyConfigMap(input: Map<string, Object>, notify: boolean = true): Set<string> {
    const dirty = new Set<string>();

    // Compound groups first
    const geoGroup = ConfigStore.asMap(input.get('geolocation'));
    if (geoGroup) {
      this.applyGeo(geoGroup, dirty);
    }
    const appGroup = ConfigStore.asMap(input.get('app'));
    if (appGroup) {
      this.applyApp(appGroup, dirty);
    }
    const httpGroup = ConfigStore.asMap(input.get('http'));
    if (httpGroup) {
      this.applyHttp(httpGroup, dirty);
    }
    const actGroup = ConfigStore.asMap(input.get('activity'));
    if (actGroup) {
      this.applyActivity(actGroup, dirty);
    }
    const persGroup = ConfigStore.asMap(input.get('persistence'));
    if (persGroup) {
      this.applyPersistence(persGroup, dirty);
    }
    const logGroup = ConfigStore.asMap(input.get('logger'));
    if (logGroup) {
      this.applyLogger(logGroup, dirty);
    }
    const authGroup = ConfigStore.asMap(input.get('authorization'));
    if (authGroup) {
      this.applyAuthorization(authGroup, dirty);
    }

    // Legacy flat keys
    this.applyGeo(input, dirty);
    this.applyApp(input, dirty);
    this.applyHttp(input, dirty);
    this.applyActivity(input, dirty);
    this.applyPersistence(input, dirty);
    this.applyLogger(input, dirty);

    this.saveAsync();
    if (notify && dirty.size > 0) {
      this.notifyListeners(dirty);
    }
    return dirty;
  }

  private applyGeo(m: Map<string, Object>, dirty: Set<string>): void {
    if (m.has('desiredAccuracy')) {
      this.geolocation.desiredAccuracy = ConfigStore.asNum(m.get('desiredAccuracy'), this.geolocation.desiredAccuracy);
      dirty.add('geolocation.desiredAccuracy');
    }
    if (m.has('distanceFilter')) {
      this.geolocation.distanceFilter = ConfigStore.asNum(m.get('distanceFilter'), this.geolocation.distanceFilter);
      dirty.add('geolocation.distanceFilter');
    }
    if (m.has('stationaryRadius')) {
      this.geolocation.stationaryRadius = ConfigStore.asNum(m.get('stationaryRadius'), this.geolocation.stationaryRadius);
      dirty.add('geolocation.stationaryRadius');
    }
    if (m.has('locationUpdateInterval')) {
      this.geolocation.locationUpdateInterval = ConfigStore.asNum(m.get('locationUpdateInterval'), this.geolocation.locationUpdateInterval);
      dirty.add('geolocation.locationUpdateInterval');
    }
    if (m.has('fastestLocationUpdateInterval')) {
      this.geolocation.fastestLocationUpdateInterval = ConfigStore.asNum(m.get('fastestLocationUpdateInterval'), this.geolocation.fastestLocationUpdateInterval);
      dirty.add('geolocation.fastestLocationUpdateInterval');
    }
    if (m.has('locationTimeout')) {
      this.geolocation.locationTimeout = ConfigStore.asNum(m.get('locationTimeout'), this.geolocation.locationTimeout);
      dirty.add('geolocation.locationTimeout');
    }
    if (m.has('deferTime')) {
      this.geolocation.deferTime = ConfigStore.asNum(m.get('deferTime'), this.geolocation.deferTime);
      dirty.add('geolocation.deferTime');
    }
    if (m.has('disableElasticity')) {
      this.geolocation.disableElasticity = ConfigStore.asBool(m.get('disableElasticity'), this.geolocation.disableElasticity);
      dirty.add('geolocation.disableElasticity');
    }
    if (m.has('elasticityMultiplier')) {
      this.geolocation.elasticityMultiplier = ConfigStore.asNum(m.get('elasticityMultiplier'), this.geolocation.elasticityMultiplier);
      dirty.add('geolocation.elasticityMultiplier');
    }
    if (m.has('allowIdenticalLocations')) {
      this.geolocation.allowIdenticalLocations = ConfigStore.asBool(m.get('allowIdenticalLocations'), this.geolocation.allowIdenticalLocations);
      dirty.add('geolocation.allowIdenticalLocations');
    }
    if (m.has('enableTimestampMeta')) {
      this.geolocation.enableTimestampMeta = ConfigStore.asBool(m.get('enableTimestampMeta'), this.geolocation.enableTimestampMeta);
      dirty.add('geolocation.enableTimestampMeta');
    }
    if (m.has('useSignificantChangesOnly')) {
      this.geolocation.useSignificantChangesOnly = ConfigStore.asBool(m.get('useSignificantChangesOnly'), this.geolocation.useSignificantChangesOnly);
      dirty.add('geolocation.useSignificantChangesOnly');
    }
    if (m.has('disableLocationAuthorizationAlert')) {
      this.geolocation.disableLocationAuthorizationAlert = ConfigStore.asBool(m.get('disableLocationAuthorizationAlert'), this.geolocation.disableLocationAuthorizationAlert);
      dirty.add('geolocation.disableLocationAuthorizationAlert');
    }
    if (m.has('locationAuthorizationRequest')) {
      this.geolocation.locationAuthorizationRequest = ConfigStore.asStr(m.get('locationAuthorizationRequest'), this.geolocation.locationAuthorizationRequest);
      dirty.add('geolocation.locationAuthorizationRequest');
    }
    if (m.has('stopTimeout')) {
      this.geolocation.stopTimeout = ConfigStore.asNum(m.get('stopTimeout'), this.geolocation.stopTimeout);
      dirty.add('geolocation.stopTimeout');
    }
    if (m.has('stopAfterElapsedMinutes')) {
      this.geolocation.stopAfterElapsedMinutes = ConfigStore.asNum(m.get('stopAfterElapsedMinutes'), this.geolocation.stopAfterElapsedMinutes);
      dirty.add('geolocation.stopAfterElapsedMinutes');
    }
    if (m.has('geofenceProximityRadius')) {
      this.geolocation.geofenceProximityRadius = ConfigStore.asNum(m.get('geofenceProximityRadius'), this.geolocation.geofenceProximityRadius);
      dirty.add('geolocation.geofenceProximityRadius');
    }
    if (m.has('geofenceInitialTriggerEntry')) {
      this.geolocation.geofenceInitialTriggerEntry = ConfigStore.asBool(m.get('geofenceInitialTriggerEntry'), this.geolocation.geofenceInitialTriggerEntry);
      dirty.add('geolocation.geofenceInitialTriggerEntry');
    }
    if (m.has('geofenceModeHighAccuracy')) {
      this.geolocation.geofenceModeHighAccuracy = ConfigStore.asBool(m.get('geofenceModeHighAccuracy'), this.geolocation.geofenceModeHighAccuracy);
      dirty.add('geolocation.geofenceModeHighAccuracy');
    }
    if (m.has('pausesLocationUpdatesAutomatically')) {
      this.geolocation.pausesLocationUpdatesAutomatically = ConfigStore.asBool(m.get('pausesLocationUpdatesAutomatically'), this.geolocation.pausesLocationUpdatesAutomatically);
      dirty.add('geolocation.pausesLocationUpdatesAutomatically');
    }
    if (m.has('showsBackgroundLocationIndicator')) {
      this.geolocation.showsBackgroundLocationIndicator = ConfigStore.asBool(m.get('showsBackgroundLocationIndicator'), this.geolocation.showsBackgroundLocationIndicator);
      dirty.add('geolocation.showsBackgroundLocationIndicator');
    }
    if (m.has('activityType')) {
      this.geolocation.activityType = ConfigStore.asNum(m.get('activityType'), this.geolocation.activityType);
      dirty.add('geolocation.activityType');
    }
    const filterMap = ConfigStore.asMap(m.get('filter'));
    if (filterMap) {
      this.applyFilter(filterMap, dirty);
    }
  }

  private applyFilter(m: Map<string, Object>, dirty: Set<string>): void {
    const f = this.geolocation.filter;
    if (m.has('policy')) {
      f.policy = ConfigStore.asNum(m.get('policy'), f.policy);
      dirty.add('geolocation.filter.policy');
    }
    if (m.has('odometerPolicy')) {
      f.odometerPolicy = ConfigStore.asNum(m.get('odometerPolicy'), f.odometerPolicy);
      dirty.add('geolocation.filter.odometerPolicy');
    }
    if (m.has('useKalman')) {
      f.useKalman = ConfigStore.asBool(m.get('useKalman'), f.useKalman);
      dirty.add('geolocation.filter.useKalman');
    }
    if (m.has('odometerUseKalmanFilter')) {
      f.odometerUseKalmanFilter = ConfigStore.asBool(m.get('odometerUseKalmanFilter'), f.odometerUseKalmanFilter);
      dirty.add('geolocation.filter.odometerUseKalmanFilter');
    }
    if (m.has('kalmanProfile')) {
      f.kalmanProfile = ConfigStore.asNum(m.get('kalmanProfile'), f.kalmanProfile);
      dirty.add('geolocation.filter.kalmanProfile');
    }
    if (m.has('kalmanDebug')) {
      f.kalmanDebug = ConfigStore.asBool(m.get('kalmanDebug'), f.kalmanDebug);
      dirty.add('geolocation.filter.kalmanDebug');
    }
    if (m.has('filterDebug')) {
      f.filterDebug = ConfigStore.asBool(m.get('filterDebug'), f.filterDebug);
      dirty.add('geolocation.filter.filterDebug');
    }
    if (m.has('rollingWindow')) {
      f.rollingWindow = ConfigStore.asNum(m.get('rollingWindow'), f.rollingWindow);
      dirty.add('geolocation.filter.rollingWindow');
    }
    if (m.has('burstWindow')) {
      f.burstWindow = ConfigStore.asNum(m.get('burstWindow'), f.burstWindow);
      dirty.add('geolocation.filter.burstWindow');
    }
    if (m.has('maxBurstDistance')) {
      f.maxBurstDistance = ConfigStore.asNum(m.get('maxBurstDistance'), f.maxBurstDistance);
      dirty.add('geolocation.filter.maxBurstDistance');
    }
    if (m.has('trackingAccuracyThreshold')) {
      f.trackingAccuracyThreshold = ConfigStore.asNum(m.get('trackingAccuracyThreshold'), f.trackingAccuracyThreshold);
      dirty.add('geolocation.filter.trackingAccuracyThreshold');
    }
    if (m.has('odometerAccuracyThreshold')) {
      f.odometerAccuracyThreshold = ConfigStore.asNum(m.get('odometerAccuracyThreshold'), f.odometerAccuracyThreshold);
      dirty.add('geolocation.filter.odometerAccuracyThreshold');
    }
    if (m.has('maxImpliedSpeed')) {
      f.maxImpliedSpeed = ConfigStore.asNum(m.get('maxImpliedSpeed'), f.maxImpliedSpeed);
      dirty.add('geolocation.filter.maxImpliedSpeed');
    }
  }

  private applyApp(m: Map<string, Object>, dirty: Set<string>): void {
    if (m.has('stopOnTerminate')) {
      this.app.stopOnTerminate = ConfigStore.asBool(m.get('stopOnTerminate'), this.app.stopOnTerminate);
      dirty.add('app.stopOnTerminate');
    }
    if (m.has('startOnBoot')) {
      this.app.startOnBoot = ConfigStore.asBool(m.get('startOnBoot'), this.app.startOnBoot);
      dirty.add('app.startOnBoot');
    }
    if (m.has('enableHeadless')) {
      this.app.enableHeadless = ConfigStore.asBool(m.get('enableHeadless'), this.app.enableHeadless);
      dirty.add('app.enableHeadless');
    }
    if (m.has('heartbeatInterval')) {
      this.app.heartbeatInterval = ConfigStore.asNum(m.get('heartbeatInterval'), this.app.heartbeatInterval);
      dirty.add('app.heartbeatInterval');
    }
    if (m.has('preventSuspend')) {
      this.app.preventSuspend = ConfigStore.asBool(m.get('preventSuspend'), this.app.preventSuspend);
      dirty.add('app.preventSuspend');
    }
    if (m.has('schedule')) {
      const sched = m.get('schedule');
      if (Array.isArray(sched)) {
        const list: Array<string> = [];
        for (let i = 0; i < sched.length; i++) {
          list.push(String(sched[i]));
        }
        this.app.schedule = list;
        dirty.add('app.schedule');
      }
    }
    if (m.has('scheduleUseAlarmManager')) {
      this.app.scheduleUseAlarmManager = ConfigStore.asBool(m.get('scheduleUseAlarmManager'), this.app.scheduleUseAlarmManager);
      dirty.add('app.scheduleUseAlarmManager');
    }
    const notifMap = ConfigStore.asMap(m.get('notification'));
    if (notifMap) {
      if (notifMap.has('title')) {
        this.app.notification.title = ConfigStore.asStr(notifMap.get('title'), this.app.notification.title);
      }
      if (notifMap.has('text')) {
        this.app.notification.text = ConfigStore.asStr(notifMap.get('text'), this.app.notification.text);
      }
      if (notifMap.has('channelName')) {
        this.app.notification.channelName = ConfigStore.asStr(notifMap.get('channelName'), this.app.notification.channelName);
      }
      if (notifMap.has('channelId')) {
        this.app.notification.channelId = ConfigStore.asStr(notifMap.get('channelId'), this.app.notification.channelId);
      }
      if (notifMap.has('sticky')) {
        this.app.notification.sticky = ConfigStore.asBool(notifMap.get('sticky'), this.app.notification.sticky);
      }
      if (notifMap.has('priority')) {
        this.app.notification.priority = ConfigStore.asNum(notifMap.get('priority'), this.app.notification.priority);
      }
      dirty.add('app.notification');
    }
  }

  private applyHttp(m: Map<string, Object>, dirty: Set<string>): void {
    if (m.has('url')) {
      this.http.url = ConfigStore.asStr(m.get('url'), this.http.url);
      dirty.add('http.url');
    }
    if (m.has('method')) {
      this.http.method = ConfigStore.asStr(m.get('method'), this.http.method);
      dirty.add('http.method');
    }
    if (m.has('autoSync')) {
      this.http.autoSync = ConfigStore.asBool(m.get('autoSync'), this.http.autoSync);
      dirty.add('http.autoSync');
    }
    if (m.has('autoSyncThreshold')) {
      this.http.autoSyncThreshold = ConfigStore.asNum(m.get('autoSyncThreshold'), this.http.autoSyncThreshold);
      dirty.add('http.autoSyncThreshold');
    }
    if (m.has('batchSync')) {
      this.http.batchSync = ConfigStore.asBool(m.get('batchSync'), this.http.batchSync);
      dirty.add('http.batchSync');
    }
    if (m.has('maxBatchSize')) {
      this.http.maxBatchSize = ConfigStore.asNum(m.get('maxBatchSize'), this.http.maxBatchSize);
      dirty.add('http.maxBatchSize');
    }
    if (m.has('httpRootProperty')) {
      this.http.rootProperty = ConfigStore.asStr(m.get('httpRootProperty'), this.http.rootProperty);
      dirty.add('http.rootProperty');
    }
    if (m.has('rootProperty')) {
      this.http.rootProperty = ConfigStore.asStr(m.get('rootProperty'), this.http.rootProperty);
      dirty.add('http.rootProperty');
    }
    if (m.has('httpTimeout')) {
      this.http.timeout = ConfigStore.asNum(m.get('httpTimeout'), this.http.timeout);
      dirty.add('http.timeout');
    }
    if (m.has('timeout')) {
      this.http.timeout = ConfigStore.asNum(m.get('timeout'), this.http.timeout);
      dirty.add('http.timeout');
    }
    if (m.has('disableAutoSyncOnCellular')) {
      this.http.disableAutoSyncOnCellular = ConfigStore.asBool(m.get('disableAutoSyncOnCellular'), this.http.disableAutoSyncOnCellular);
      dirty.add('http.disableAutoSyncOnCellular');
    }
    const headersMap = ConfigStore.asMap(m.get('headers'));
    if (headersMap) {
      this.http.headers = headersMap;
      dirty.add('http.headers');
    }
    const paramsMap = ConfigStore.asMap(m.get('params'));
    if (paramsMap) {
      this.http.params = paramsMap;
      dirty.add('http.params');
    }
  }

  private applyActivity(m: Map<string, Object>, dirty: Set<string>): void {
    if (m.has('activityRecognitionInterval')) {
      this.activity.activityRecognitionInterval = ConfigStore.asNum(m.get('activityRecognitionInterval'), this.activity.activityRecognitionInterval);
      dirty.add('activity.activityRecognitionInterval');
    }
    if (m.has('minimumActivityRecognitionConfidence')) {
      this.activity.minimumActivityRecognitionConfidence = ConfigStore.asNum(m.get('minimumActivityRecognitionConfidence'), this.activity.minimumActivityRecognitionConfidence);
      dirty.add('activity.minimumActivityRecognitionConfidence');
    }
    if (m.has('disableStopDetection')) {
      this.activity.disableStopDetection = ConfigStore.asBool(m.get('disableStopDetection'), this.activity.disableStopDetection);
      dirty.add('activity.disableStopDetection');
    }
    if (m.has('stopDetectionDelay')) {
      this.activity.stopDetectionDelay = ConfigStore.asNum(m.get('stopDetectionDelay'), this.activity.stopDetectionDelay);
      dirty.add('activity.stopDetectionDelay');
    }
    if (m.has('disableMotionActivityUpdates')) {
      this.activity.disableMotionActivityUpdates = ConfigStore.asBool(m.get('disableMotionActivityUpdates'), this.activity.disableMotionActivityUpdates);
      dirty.add('activity.disableMotionActivityUpdates');
    }
    if (m.has('stopOnStationary')) {
      this.activity.stopOnStationary = ConfigStore.asBool(m.get('stopOnStationary'), this.activity.stopOnStationary);
      dirty.add('activity.stopOnStationary');
    }
    if (m.has('motionTriggerDelay')) {
      this.activity.motionTriggerDelay = ConfigStore.asNum(m.get('motionTriggerDelay'), this.activity.motionTriggerDelay);
      dirty.add('activity.motionTriggerDelay');
    }
    if (m.has('triggerActivities')) {
      this.activity.triggerActivities = ConfigStore.asStr(m.get('triggerActivities'), this.activity.triggerActivities);
      dirty.add('activity.triggerActivities');
    }
  }

  private applyPersistence(m: Map<string, Object>, dirty: Set<string>): void {
    if (m.has('persistMode')) {
      this.persistence.persistMode = ConfigStore.asNum(m.get('persistMode'), this.persistence.persistMode);
      dirty.add('persistence.persistMode');
    }
    if (m.has('maxDaysToPersist')) {
      this.persistence.maxDaysToPersist = ConfigStore.asNum(m.get('maxDaysToPersist'), this.persistence.maxDaysToPersist);
      dirty.add('persistence.maxDaysToPersist');
    }
    if (m.has('maxRecordsToPersist')) {
      this.persistence.maxRecordsToPersist = ConfigStore.asNum(m.get('maxRecordsToPersist'), this.persistence.maxRecordsToPersist);
      dirty.add('persistence.maxRecordsToPersist');
    }
    if (m.has('locationsOrderDirection')) {
      this.persistence.locationsOrderDirection = ConfigStore.asStr(m.get('locationsOrderDirection'), this.persistence.locationsOrderDirection);
      dirty.add('persistence.locationsOrderDirection');
    }
    if (m.has('locationTemplate')) {
      this.persistence.locationTemplate = ConfigStore.asStr(m.get('locationTemplate'), this.persistence.locationTemplate);
      dirty.add('persistence.locationTemplate');
    }
    if (m.has('geofenceTemplate')) {
      this.persistence.geofenceTemplate = ConfigStore.asStr(m.get('geofenceTemplate'), this.persistence.geofenceTemplate);
      dirty.add('persistence.geofenceTemplate');
    }
    const extrasMap = ConfigStore.asMap(m.get('extras'));
    if (extrasMap) {
      this.persistence.extras = extrasMap;
      dirty.add('persistence.extras');
    }
  }

  private applyLogger(m: Map<string, Object>, dirty: Set<string>): void {
    if (m.has('debug')) {
      this.logger.debug = ConfigStore.asBool(m.get('debug'), this.logger.debug);
      dirty.add('logger.debug');
    }
    if (m.has('logLevel')) {
      this.logger.logLevel = ConfigStore.asNum(m.get('logLevel'), this.logger.logLevel);
      dirty.add('logger.logLevel');
    }
    if (m.has('logMaxDays')) {
      this.logger.logMaxDays = ConfigStore.asNum(m.get('logMaxDays'), this.logger.logMaxDays);
      dirty.add('logger.logMaxDays');
    }
  }

  private applyAuthorization(m: Map<string, Object>, dirty: Set<string>): void {
    if (m.has('strategy')) {
      this.authorization.strategy = ConfigStore.asStr(m.get('strategy'), this.authorization.strategy);
      dirty.add('authorization.strategy');
    }
    if (m.has('accessToken')) {
      this.authorization.accessToken = ConfigStore.asStr(m.get('accessToken'), this.authorization.accessToken);
      dirty.add('authorization.accessToken');
    }
    if (m.has('refreshToken')) {
      this.authorization.refreshToken = ConfigStore.asStr(m.get('refreshToken'), this.authorization.refreshToken);
      dirty.add('authorization.refreshToken');
    }
    if (m.has('refreshUrl')) {
      this.authorization.refreshUrl = ConfigStore.asStr(m.get('refreshUrl'), this.authorization.refreshUrl);
      dirty.add('authorization.refreshUrl');
    }
    if (m.has('expires')) {
      this.authorization.expires = ConfigStore.asNum(m.get('expires'), this.authorization.expires);
      dirty.add('authorization.expires');
    }
    const rp = ConfigStore.asMap(m.get('refreshPayload'));
    if (rp) {
      this.authorization.refreshPayload = rp;
      dirty.add('authorization.refreshPayload');
    }
    const rh = ConfigStore.asMap(m.get('refreshHeaders'));
    if (rh) {
      this.authorization.refreshHeaders = rh;
      dirty.add('authorization.refreshHeaders');
    }
  }

  setEnabled(value: boolean): void {
    this.enabled = value;
    this.putPrefAsync(KEY_ENABLED, value);
  }

  setIsMoving(value: boolean): void {
    this.isMoving = value;
    this.putPrefAsync(KEY_IS_MOVING, value);
  }

  setTrackingMode(mode: number): void {
    this.trackingMode = mode;
    this.putPrefAsync(KEY_TRACKING_MODE, mode);
  }

  setSchedulerEnabled(value: boolean): void {
    this.schedulerEnabled = value;
    this.putPrefAsync(KEY_SCHEDULER_ENABLED, value);
  }

  setOdometer(value: number): void {
    this.odometer = value;
    this.putPrefAsync(KEY_ODOMETER, value);
  }

  async saveStationaryLocation(lat: number, lng: number, accuracy: number, timestamp: number): Promise<void> {
    const payload = JSON.stringify({ latitude: lat, longitude: lng, accuracy: accuracy, timestamp: timestamp });
    await this.putPref(KEY_STATIONARY_LOC, payload);
  }

  async loadStationaryLocation(): Promise<Map<string, Object> | null> {
    if (!this.prefs) {
      return null;
    }
    const raw = String(await this.prefs.get(KEY_STATIONARY_LOC, ''));
    if (raw.length === 0) {
      return null;
    }
    try {
      return ConfigStore.recordToMap(JSON.parse(raw) as Record<string, Object>);
    } catch (_e) {
      return null;
    }
  }

  async clearStationaryLocation(): Promise<void> {
    await this.putPref(KEY_STATIONARY_LOC, '');
  }

  async saveHeadlessCallbacks(registrationId: string, clientId: string): Promise<void> {
    await this.putPref(KEY_HEADLESS_REG_ID, registrationId);
    await this.putPref(KEY_HEADLESS_CLIENT_ID, clientId);
  }

  async loadHeadlessCallbacks(): Promise<Array<string>> {
    if (!this.prefs) {
      return ['', ''];
    }
    const reg = String(await this.prefs.get(KEY_HEADLESS_REG_ID, ''));
    const client = String(await this.prefs.get(KEY_HEADLESS_CLIENT_ID, ''));
    return [reg, client];
  }

  toStateMap(): Map<string, Object> {
    const state = new Map<string, Object>();
    state.set('enabled', this.enabled);
    state.set('isMoving', this.isMoving);
    state.set('trackingMode', this.trackingMode);
    state.set('schedulerEnabled', this.schedulerEnabled);
    state.set('odometer', this.odometer);
    state.set('didLaunchInBackground', this.didLaunchInBackground);
    state.set('didDeviceReboot', this.didDeviceReboot);
    state.set('isFirstBoot', this.isFirstBoot);

    state.set('app', this.app.toMap());
    state.set('geolocation', this.geolocation.toMap());
    state.set('http', this.http.toMap());
    state.set('activity', this.activity.toMap());
    state.set('persistence', this.persistence.toMap());
    state.set('logger', this.logger.toMap());
    state.set('authorization', this.authorization.toMap());

    // Flat aliases expected by legacy State readers
    state.set('distanceFilter', this.geolocation.distanceFilter);
    state.set('desiredAccuracy', this.geolocation.desiredAccuracy);
    state.set('stationaryRadius', this.geolocation.stationaryRadius);
    state.set('locationUpdateInterval', this.geolocation.locationUpdateInterval);
    state.set('fastestLocationUpdateInterval', this.geolocation.fastestLocationUpdateInterval);
    state.set('stopTimeout', this.geolocation.stopTimeout);
    state.set('disableElasticity', this.geolocation.disableElasticity);
    state.set('elasticityMultiplier', this.geolocation.elasticityMultiplier);
    state.set('geofenceProximityRadius', this.geolocation.geofenceProximityRadius);
    state.set('geofenceInitialTriggerEntry', this.geolocation.geofenceInitialTriggerEntry);
    state.set('geofenceModeHighAccuracy', this.geolocation.geofenceModeHighAccuracy);
    state.set('stopOnTerminate', this.app.stopOnTerminate);
    state.set('startOnBoot', this.app.startOnBoot);
    state.set('enableHeadless', this.app.enableHeadless);
    state.set('heartbeatInterval', this.app.heartbeatInterval);
    state.set('preventSuspend', this.app.preventSuspend);
    state.set('schedule', this.app.schedule.slice());
    state.set('url', this.http.url);
    state.set('method', this.http.method);
    state.set('autoSync', this.http.autoSync);
    state.set('autoSyncThreshold', this.http.autoSyncThreshold);
    state.set('batchSync', this.http.batchSync);
    state.set('maxBatchSize', this.http.maxBatchSize);
    state.set('httpRootProperty', this.http.rootProperty);
    state.set('httpTimeout', this.http.timeout);
    state.set('headers', this.http.headers);
    state.set('params', this.http.params);
    state.set('persistMode', this.persistence.persistMode);
    state.set('maxDaysToPersist', this.persistence.maxDaysToPersist);
    state.set('maxRecordsToPersist', this.persistence.maxRecordsToPersist);
    state.set('locationsOrderDirection', this.persistence.locationsOrderDirection);
    state.set('extras', this.persistence.extras);
    state.set('debug', this.logger.debug);
    state.set('logLevel', this.logger.logLevel);
    state.set('logMaxDays', this.logger.logMaxDays);
    return state;
  }

  private notifyListeners(dirty: Set<string>): void {
    for (let i = 0; i < this.listeners.length; i++) {
      try {
        this.listeners[i](dirty);
      } catch (_e) {
        // Ignore listener errors.
      }
    }
  }

  private saveAsync(): void {
    if (!this.prefs) {
      return;
    }
    const obj = ConfigStore.mapToPlainObject(this.toStateMap());
    const json = JSON.stringify(obj);
    this.putPrefAsync(KEY_CONFIG_JSON, json);
  }

  private putPrefAsync(key: string, value: preferences.ValueType): void {
    this.putPref(key, value).catch(() => {});
  }

  private async putPref(key: string, value: preferences.ValueType): Promise<void> {
    if (!this.prefs) {
      return;
    }
    await this.prefs.put(key, value);
    await this.prefs.flush();
  }

  static asMap(v: Object | undefined | null): Map<string, Object> | null {
    if (v === undefined || v === null) {
      return null;
    }
    if (v instanceof Map) {
      const out = new Map<string, Object>();
      v.forEach((val: Object, key: Object) => {
        if (val !== undefined && val !== null) {
          out.set(String(key), val);
        }
      });
      return out;
    }
    if (typeof v === 'object' && !Array.isArray(v)) {
      return ConfigStore.recordToMap(v as Record<string, Object>);
    }
    return null;
  }

  static recordToMap(rec: Record<string, Object>): Map<string, Object> {
    const out = new Map<string, Object>();
    const keys = Object.keys(rec);
    for (let i = 0; i < keys.length; i++) {
      const k = keys[i];
      const val = rec[k];
      if (val !== undefined && val !== null) {
        if (typeof val === 'object' && !Array.isArray(val) && !(val instanceof Map)) {
          out.set(k, ConfigStore.recordToMap(val as Record<string, Object>));
        } else {
          out.set(k, val);
        }
      }
    }
    return out;
  }

  static mapToPlainObject(m: Map<string, Object>): Record<string, Object> {
    const out: Record<string, Object> = {};
    m.forEach((val: Object, key: string) => {
      if (val instanceof Map) {
        out[key] = ConfigStore.mapToPlainObject(val as Map<string, Object>);
      } else if (Array.isArray(val)) {
        const arr: Array<Object> = [];
        for (let i = 0; i < val.length; i++) {
          const item: Object = val[i];
          if (item instanceof Map) {
            arr.push(ConfigStore.mapToPlainObject(item as Map<string, Object>));
          } else {
            arr.push(item);
          }
        }
        out[key] = arr;
      } else {
        out[key] = val;
      }
    });
    return out;
  }

  static asNum(v: Object | undefined | null, fallback: number): number {
    if (typeof v === 'number' && !Number.isNaN(v)) {
      return v;
    }
    if (typeof v === 'string') {
      const n = Number(v);
      if (!Number.isNaN(n)) {
        return n;
      }
    }
    return fallback;
  }

  static asBool(v: Object | undefined | null, fallback: boolean): boolean {
    if (typeof v === 'boolean') {
      return v;
    }
    if (typeof v === 'number') {
      return v !== 0;
    }
    if (typeof v === 'string') {
      const s = v.toLowerCase();
      if (s === 'true' || s === '1') {
        return true;
      }
      if (s === 'false' || s === '0') {
        return false;
      }
    }
    return fallback;
  }

  static asStr(v: Object | undefined | null, fallback: string): string {
    if (typeof v === 'string') {
      return v;
    }
    return fallback;
  }
}
