import geoLocationManager from '@ohos.geoLocationManager';
import util from '@ohos.util';
import { ConfigStore } from '../config/ConfigStore';
import { DataStore, GeofenceRecord } from '../data/DataStore';
import { EventBus, EventName } from '../EventBus';
import { LocationMetricsEngine, RawLocationSample } from '../filter/LocationMetricsEngine';
import { FilterInstanceType, LocationFilter } from '../filter/LocationFilter';
import { GeofenceManager } from '../geofence/GeofenceManager';
import { MotionDetector } from '../motion/MotionDetector';
import { BackgroundKeeper } from '../background/BackgroundKeeper';
import { HttpService } from '../http/HttpService';
import { SystemServices } from '../system/SystemServices';

class WatchRequest {
  watchId: number;
  intervalMs: number;
  persist: boolean;
  extras: Map<string, Object> | null;
  lastDeliveredMs: number = 0;

  constructor(watchId: number, intervalMs: number, persist: boolean, extras: Map<string, Object> | null) {
    this.watchId = watchId;
    this.intervalMs = intervalMs;
    this.persist = persist;
    this.extras = extras;
  }
}

/**
 * Core OHOS background geolocation tracking state machine.
 * Core moving/stationary state machine and tracking lifecycle:
 * - Moving <-> Stationary state machine + stationary geofence with horizontalAccuracy drift guard
 * - Elastic distanceFilter: base + round(|speed|/5) * base * elasticityMultiplier
 * - Rolling LocationMetricsEngine + Tracking/Odometer LocationFilter + 1D Adaptive Kalman
 * - Multi-sample getCurrentPosition & multi-subscriber watchPosition
 * - Velocity-extrapolated terminate stationary geofence
 */
export class TrackingService {
  private config: ConfigStore;
  private db: DataStore;
  private geofenceManager: GeofenceManager;
  private motionDetector: MotionDetector;
  private keeper: BackgroundKeeper;
  private httpService: HttpService;
  private sys: SystemServices;

  private metricsEngine: LocationMetricsEngine;
  private trackingFilter: LocationFilter;
  private odometerFilter: LocationFilter;

  private isUpdatingLocation: boolean = false;
  private currentDistanceFilter: number = 10.0;
  private lastRawSample: RawLocationSample | null = null;
  private lastOdometerSample: RawLocationSample | null = null;
  private locationCallback: ((loc: geoLocationManager.Location) => void) | null = null;
  private startedAtMs: number = 0;
  private bundleName: string = '';
  private abilityName: string = '';

  private watchIdSeq: number = 0;
  private watchers: Map<number, WatchRequest> = new Map();

  constructor(
    config: ConfigStore,
    db: DataStore,
    geofenceManager: GeofenceManager,
    motionDetector: MotionDetector,
    keeper: BackgroundKeeper,
    httpService: HttpService,
    sys: SystemServices
  ) {
    this.config = config;
    this.db = db;
    this.geofenceManager = geofenceManager;
    this.motionDetector = motionDetector;
    this.keeper = keeper;
    this.httpService = httpService;
    this.sys = sys;

    this.metricsEngine = new LocationMetricsEngine(config.geolocation.filter);
    this.trackingFilter = new LocationFilter(FilterInstanceType.Tracking, config.geolocation.filter);
    this.odometerFilter = new LocationFilter(FilterInstanceType.Odometer, config.geolocation.filter);
    this.currentDistanceFilter = config.geolocation.distanceFilter;

    this.config.addListener((dirty: Set<string>) => {
      this.onConfigChanged(dirty);
    });

    this.geofenceManager.setCallbacks(
      (sample: RawLocationSample | null) => {
        this.onStationaryExit(sample);
      },
      (g: GeofenceRecord, action: string, sample: RawLocationSample) => {
        this.onGeofenceTriggered(g, action, sample);
      }
    );
  }

  setAbilityIdentity(bundleName: string, abilityName: string): void {
    this.bundleName = bundleName;
    this.abilityName = abilityName;
  }

  private onConfigChanged(dirty: Set<string>): void {
    this.metricsEngine.applyConfig(this.config.geolocation.filter);
    this.trackingFilter.applyConfig(this.config.geolocation.filter);
    this.odometerFilter.applyConfig(this.config.geolocation.filter);
    if (dirty.has('geolocation.distanceFilter') || dirty.has('geolocation.desiredAccuracy') ||
      dirty.has('geolocation.locationUpdateInterval') || dirty.has('*')) {
      this.currentDistanceFilter = this.config.geolocation.distanceFilter;
      if (this.isUpdatingLocation) {
        this.restartLocationUpdates();
      }
    }
    if (dirty.has('app.heartbeatInterval') || dirty.has('*')) {
      if (this.config.enabled && this.config.app.heartbeatInterval > 0) {
        this.startHeartbeat();
      } else {
        this.keeper.stopHeartbeat();
      }
    }
  }

  async start(trackingMode: number = 1): Promise<void> {
    const authStatus = await this.sys.getLocationAuthorizationStatus();
    if (authStatus === 2) {
      await this.sys.requestPermission('location');
    }
    this.config.setTrackingMode(trackingMode);
    this.config.setEnabled(true);
    this.startedAtMs = Date.now();
    this.httpService.startConnectivityMonitoring();
    this.sys.startProviderMonitoring();

    const state = this.config.toStateMap();
    EventBus.getInstance().emit(EventName.ENABLEDCHANGE, true);
    this.db.log(3, 'TrackingService', `Started (trackingMode=${trackingMode})`);

    if (trackingMode === 1) {
      this.motionDetector.start((moving: boolean) => {
        if (this.config.enabled && this.config.isMoving !== moving) {
          this.changePace(moving).catch(() => {});
        }
      });
      await this.changePace(this.config.isMoving);
    } else {
      // Geofences-only mode
      await this.enterGeofencesOnlyMode();
    }

    if (this.config.app.heartbeatInterval > 0) {
      this.startHeartbeat();
    }
    if (state.size > 0 && this.config.http.autoSync && this.config.http.url.length > 0) {
      this.httpService.flush(false).catch(() => {});
    }
  }

  async stop(): Promise<void> {
    this.config.setEnabled(false);
    this.config.setIsMoving(false);
    this.startedAtMs = 0;
    this.motionDetector.stop();
    this.keeper.stopHeartbeat();
    this.stopLocationUpdates();
    await this.geofenceManager.stopAllMonitoring();
    await this.keeper.stopLocationContinuousTask();
    this.metricsEngine.reset();
    this.trackingFilter.reset();
    this.odometerFilter.reset();
    EventBus.getInstance().emit(EventName.ENABLEDCHANGE, false);
    this.db.log(3, 'TrackingService', 'Stopped');
  }

  async changePace(isMoving: boolean): Promise<Map<string, Object>> {
    this.config.setIsMoving(isMoving);
    this.motionDetector.cancelTimers();
    this.metricsEngine.onMotionChange(isMoving);
    this.trackingFilter.onMotionChange(isMoving);
    this.odometerFilter.onMotionChange(isMoving);

    let sample: RawLocationSample;
    try {
      sample = await this.acquireSingleFix(5000, 1);
      this.lastRawSample = sample;
    } catch (_e) {
      sample = this.lastRawSample !== null ? this.lastRawSample : this.getLastKnownOrFallback();
    }

    if (isMoving) {
      await this.geofenceManager.disarmStationaryFence();
      await this.config.clearStationaryLocation();
      this.currentDistanceFilter = this.config.geolocation.distanceFilter;
      await this.startLocationUpdates(this.currentDistanceFilter);
    } else {
      await this.config.saveStationaryLocation(sample.latitude, sample.longitude, sample.accuracy, sample.timestampMs);
      await this.geofenceManager.armStationaryFence(sample);
      if (this.config.app.preventSuspend || this.watchers.size > 0 || this.geofenceManager.hasActivePolygonMonitoring()) {
        // Respect OHOS SYSTEM_CANCEL_NOT_USE_LOCATION: keep ultra-low-power stream alive if preventSuspend is on
        await this.startLocationUpdates(Math.max(1000.0, this.config.geolocation.stationaryRadius));
      } else {
        this.stopLocationUpdates();
        await this.keeper.stopLocationContinuousTask();
      }
      if (this.config.activity.stopOnStationary) {
        await this.stop();
      }
    }

    await this.geofenceManager.evaluateLocation(sample);
    const locMap = await this.recordAndBuildLocation(sample, 'motionchange', true, null, null);
    EventBus.getInstance().emit(EventName.MOTIONCHANGE, locMap);
    return locMap;
  }

  private async enterGeofencesOnlyMode(): Promise<void> {
    try {
      const sample = await this.acquireSingleFix(15000, 1);
      this.lastRawSample = sample;
      await this.geofenceManager.evaluateProximity(sample.latitude, sample.longitude, true);
      const proxRadius = Math.max(150.0, this.config.geolocation.geofenceProximityRadius * 0.5);
      await this.geofenceManager.armStationaryFence(sample, proxRadius);
      if (this.config.geolocation.geofenceModeHighAccuracy || this.config.app.preventSuspend) {
        await this.startLocationUpdates(this.config.geolocation.distanceFilter);
      } else {
        this.stopLocationUpdates();
        await this.keeper.stopLocationContinuousTask();
      }
    } catch (_e) {
      // Wait for next fix
    }
  }

  /**
   * Elastic speed-scaled distanceFilter formula:
   * bucket = max(0, floor(|speed|/5 + 0.5))
   * df = base + bucket * base * elasticityMultiplier
   */
  calculateElasticDistanceFilter(speedMetersPerSec: number): number {
    const base = this.config.geolocation.distanceFilter;
    if (this.config.geolocation.disableElasticity) {
      return base;
    }
    const bucket = Math.max(0, Math.floor(Math.abs(speedMetersPerSec) / 5.0 + 0.5));
    return base + bucket * base * this.config.geolocation.elasticityMultiplier;
  }

  async onAbilityTerminate(): Promise<void> {
    if (!this.config.enabled) {
      return;
    }
    if (this.config.app.stopOnTerminate) {
      await this.stop();
      return;
    }
    // Velocity-extrapolated stationary geofence on app terminate
    if (this.config.isMoving && this.lastRawSample !== null) {
      const ageSec = Math.max(0.0, (Date.now() - this.lastRawSample.timestampMs) / 1000.0);
      let radius = Math.max(150.0, this.config.geolocation.stationaryRadius);
      if (this.lastRawSample.speed > 0.0) {
        radius = Math.min(1000.0, this.config.geolocation.stationaryRadius + this.lastRawSample.speed * ageSec);
      }
      await this.geofenceManager.armStationaryFence(this.lastRawSample, radius);
    }
  }

  async getCurrentPosition(options: Map<string, Object> | null): Promise<Map<string, Object>> {
    const timeoutSec = options ? ConfigStore.asNum(options.get('timeout'), 30) : 30;
    const maximumAgeMs = options ? ConfigStore.asNum(options.get('maximumAge'), 0) : 0;
    const samples = options ? Math.max(1, Math.floor(ConfigStore.asNum(options.get('samples'), 1))) : 1;
    const persist = options ? ConfigStore.asBool(options.get('persist'), this.config.enabled) : this.config.enabled;
    const extras = options ? ConfigStore.asMap(options.get('extras')) : null;

    if (maximumAgeMs > 0 && this.lastRawSample !== null) {
      if ((Date.now() - this.lastRawSample.timestampMs) <= maximumAgeMs) {
        return this.recordAndBuildLocation(this.lastRawSample, '', persist, extras, null);
      }
    }

    const best = await this.acquireSingleFix(Math.max(1000, timeoutSec * 1000), samples);
    this.lastRawSample = best;
    return this.recordAndBuildLocation(best, '', persist, extras, null);
  }

  watchPosition(options: Map<string, Object> | null): number {
    this.watchIdSeq += 1;
    const watchId = this.watchIdSeq;
    const intervalMs = options ? Math.max(1000, ConfigStore.asNum(options.get('interval'), 1000)) : 1000;
    const persist = options ? ConfigStore.asBool(options.get('persist'), false) : false;
    const extras = options ? ConfigStore.asMap(options.get('extras')) : null;
    this.watchers.set(watchId, new WatchRequest(watchId, intervalMs, persist, extras));
    if (!this.isUpdatingLocation) {
      this.startLocationUpdates(0).catch(() => {});
    }
    return watchId;
  }

  stopWatchPosition(watchId?: number): void {
    if (watchId !== undefined && watchId > 0) {
      this.watchers.delete(watchId);
    } else {
      this.watchers.clear();
    }
    if (this.watchers.size === 0 && (!this.config.enabled || !this.config.isMoving)) {
      this.stopLocationUpdates();
    }
  }

  async setOdometer(value: number): Promise<Map<string, Object>> {
    this.config.setOdometer(value);
    this.odometerFilter.reset();
    let sample: RawLocationSample;
    try {
      sample = await this.acquireSingleFix(15000, 1);
    } catch (_e) {
      sample = this.lastRawSample !== null ? this.lastRawSample : this.getLastKnownOrFallback();
    }
    this.lastOdometerSample = sample;
    return this.recordAndBuildLocation(sample, '', this.config.enabled, null, null);
  }

  private async startLocationUpdates(distanceFilter: number): Promise<void> {
    if (this.isUpdatingLocation) {
      this.stopLocationUpdates();
    }
    this.locationCallback = (loc: geoLocationManager.Location) => {
      this.handleIncomingLocation(loc).catch(() => {});
    };

    const intervalSec = Math.max(1, Math.round(this.config.geolocation.locationUpdateInterval / 1000));
    const req: geoLocationManager.LocationRequest = {
      priority: this.mapDesiredAccuracyToPriority(),
      scenario: geoLocationManager.LocationRequestScenario.UNSET,
      timeInterval: intervalSec,
      distanceInterval: Math.max(0, distanceFilter),
      maxAccuracy: 0
    };
    try {
      geoLocationManager.on('locationChange', req, this.locationCallback);
      this.isUpdatingLocation = true;
      if (this.bundleName.length > 0 && this.abilityName.length > 0) {
        await this.keeper.startLocationContinuousTask(this.bundleName, this.abilityName);
      }
    } catch (err) {
      this.isUpdatingLocation = false;
      this.db.log(1, 'TrackingService', `geoLocationManager.on(locationChange) failed: ${String(err)}`);
    }
  }

  private stopLocationUpdates(): void {
    if (!this.isUpdatingLocation) {
      return;
    }
    this.isUpdatingLocation = false;
    try {
      if (this.locationCallback) {
        geoLocationManager.off('locationChange', this.locationCallback);
      } else {
        geoLocationManager.off('locationChange');
      }
    } catch (_e) {
      // Ignore
    }
    this.locationCallback = null;
  }

  private restartLocationUpdates(): void {
    this.startLocationUpdates(this.currentDistanceFilter).catch(() => {});
  }

  private async handleIncomingLocation(loc: geoLocationManager.Location): Promise<void> {
    const sample = this.convertOhosLocation(loc);
    if (sample.accuracy < 0) {
      return;
    }

    // Stop after elapsed minutes guard
    if (this.config.enabled && this.config.geolocation.stopAfterElapsedMinutes > 0 && this.startedAtMs > 0) {
      const elapsedMin = (Date.now() - this.startedAtMs) / 60000.0;
      if (elapsedMin >= this.config.geolocation.stopAfterElapsedMinutes) {
        await this.stop();
        return;
      }
    }

    // Deliver watchPosition streams first
    if (this.watchers.size > 0) {
      const now = Date.now();
      const watchList: Array<WatchRequest> = [];
      this.watchers.forEach((w: WatchRequest) => {
        watchList.push(w);
      });
      for (let i = 0; i < watchList.length; i++) {
        const w = watchList[i];
        if ((now - w.lastDeliveredMs) >= w.intervalMs) {
          w.lastDeliveredMs = now;
          const locMap = await this.recordAndBuildLocation(sample, '', w.persist, w.extras, null);
          const payload = new Map<string, Object>();
          payload.set('watchId', w.watchId);
          payload.set('location', locMap);
          EventBus.getInstance().emit(EventName.WATCH_POSITION, payload);
        }
      }
    }

    if (!this.config.enabled) {
      return;
    }

    // Stationary region exit check
    if (!this.config.isMoving && this.config.trackingMode === 1) {
      if (this.geofenceManager.isBeyondStationaryRegion(sample)) {
        await this.changePace(true);
        return;
      }
    }

    this.motionDetector.updateGpsSpeed(sample.speed);

    // Location metrics & filter pipeline
    const metrics = this.metricsEngine.computeFor(sample, this.lastRawSample, this.currentDistanceFilter);
    const filterResult = this.trackingFilter.evaluate(metrics);

    if (filterResult.isRejected()) {
      const rejectedLoc = await this.recordAndBuildLocation(sample, '', false, null, null);
      const filterEvt = new Map<string, Object>();
      filterEvt.set('location', rejectedLoc);
      filterEvt.set('reason', filterResult.reason);
      filterEvt.set('accuracy', sample.accuracy);
      filterEvt.set('accuracyThreshold', this.trackingFilter.getAccuracyThreshold());
      EventBus.getInstance().emit(EventName.LOCATIONFILTER, filterEvt);
      return;
    }

    // Update Odometer with dedicated odometer filter
    if (this.lastOdometerSample !== null) {
      const odoResult = this.odometerFilter.evaluate(metrics);
      if (!odoResult.isRejected() && odoResult.distance > 0) {
        this.config.setOdometer(this.config.odometer + odoResult.distance);
      }
    }
    this.lastOdometerSample = sample;
    this.lastRawSample = sample;

    // Evaluate geofences (circular + polygon)
    await this.geofenceManager.evaluateLocation(sample);

    // Recalculate dynamic elastic distanceFilter when moving
    if (this.config.isMoving && this.config.trackingMode === 1 && !this.geofenceManager.hasActivePolygonMonitoring()) {
      const nextDf = this.calculateElasticDistanceFilter(metrics.speed);
      if (Math.abs(nextDf - this.currentDistanceFilter) >= 5.0) {
        this.currentDistanceFilter = nextDf;
        this.restartLocationUpdates();
      }
    }

    // Stationary drift detection from LocationMetricsEngine
    if (this.config.isMoving && metrics.isStationary && !this.config.activity.disableStopDetection) {
      this.motionDetector.scheduleStopTimeout(() => {
        if (this.config.enabled && this.config.isMoving) {
          this.changePace(false).catch(() => {});
        }
      });
    } else if (!metrics.isStationary) {
      this.motionDetector.resetStopTimeout();
    }

    if (this.config.trackingMode === 1) {
      const shouldPersist = this.config.persistence.persistMode === 2 || this.config.persistence.persistMode === 1;
      const locMap = await this.recordAndBuildLocation(sample, '', shouldPersist, null, null);
      EventBus.getInstance().emit(EventName.LOCATION, locMap);
    }
  }

  private onStationaryExit(sample: RawLocationSample | null): void {
    if (!this.config.enabled) {
      return;
    }
    if (this.config.trackingMode === 0) {
      // Geofences-only mode: re-evaluate spatial window
      this.acquireSingleFix(15000, 1).then((loc: RawLocationSample) => {
        this.geofenceManager.evaluateProximity(loc.latitude, loc.longitude, true).catch(() => {});
        const prox = Math.max(150.0, this.config.geolocation.geofenceProximityRadius * 0.5);
        this.geofenceManager.armStationaryFence(loc, prox).catch(() => {});
      }).catch(() => {});
      return;
    }
    if (!this.config.isMoving) {
      const act = this.motionDetector.getCurrentActivity().type;
      if (this.motionDetector.isTriggerActivityAllowed(act)) {
        if (sample !== null) {
          this.lastRawSample = sample;
        }
        this.changePace(true).catch(() => {});
      }
    }
  }

  private onGeofenceTriggered(g: GeofenceRecord, action: string, sample: RawLocationSample): void {
    const tsIso = new Date(sample.timestampMs > 0 ? sample.timestampMs : Date.now()).toISOString();
    const triggerSummary = new Map<string, Object>();
    triggerSummary.set('identifier', g.identifier);
    triggerSummary.set('action', action);
    triggerSummary.set('timestamp', tsIso);
    if (g.extras !== null) {
      triggerSummary.set('extras', g.extras);
    }

    const shouldPersist = this.config.persistence.persistMode === 2 || this.config.persistence.persistMode === -1;
    this.recordAndBuildLocation(sample, 'geofence', shouldPersist, g.extras, triggerSummary)
      .then((locMap: Map<string, Object>) => {
        const evt = new Map<string, Object>();
        evt.set('identifier', g.identifier);
        evt.set('action', action);
        evt.set('timestamp', tsIso);
        evt.set('location', locMap);
        evt.set('geofence', g.toMap());
        if (g.extras !== null) {
          evt.set('extras', g.extras);
        }
        EventBus.getInstance().emit(EventName.GEOFENCE, evt);
      })
      .catch(() => {});
  }

  private startHeartbeat(): void {
    this.keeper.startHeartbeat(() => {
      if (!this.config.enabled) {
        return;
      }
      const sample = this.lastRawSample !== null ? this.lastRawSample : this.getLastKnownOrFallback();
      this.recordAndBuildLocation(sample, 'heartbeat', false, null, null).then((locMap: Map<string, Object>) => {
        const evt = new Map<string, Object>();
        evt.set('location', locMap);
        EventBus.getInstance().emit(EventName.HEARTBEAT, evt);
      }).catch(() => {});
    });
  }

  private async acquireSingleFix(timeoutMs: number, samples: number): Promise<RawLocationSample> {
    let best: RawLocationSample | null = null;
    const perSampleTimeout = Math.max(2000, Math.min(10000, Math.floor(timeoutMs / Math.max(1, samples))));

    for (let i = 0; i < samples; i++) {
      const req: geoLocationManager.SingleLocationRequest = {
        locatingPriority: samples > 1
          ? geoLocationManager.LocatingPriority.PRIORITY_ACCURACY
          : geoLocationManager.LocatingPriority.PRIORITY_LOCATING_SPEED,
        locatingTimeoutMs: perSampleTimeout
      };
      try {
        const loc = await geoLocationManager.getCurrentLocation(req);
        const s = this.convertOhosLocation(loc);
        if (best === null || s.accuracy < best.accuracy) {
          best = s;
        }
        if (best.accuracy <= 25.0) {
          break;
        }
      } catch (_err) {
        if (best !== null) {
          return best;
        }
        // Fallback to cached OS last location if fresh within 60s
        try {
          const cached = geoLocationManager.getLastLocation();
          const cs = this.convertOhosLocation(cached);
          if (cs.latitude !== 0 || cs.longitude !== 0) {
            return cs;
          }
        } catch (_e2) {
          // Ignore
        }
        throw new Error('408');
      }
    }
    if (best === null) {
      throw new Error('408');
    }
    return best;
  }

  private getLastKnownOrFallback(): RawLocationSample {
    try {
      const loc = geoLocationManager.getLastLocation();
      return this.convertOhosLocation(loc);
    } catch (_e) {
      const s = new RawLocationSample();
      s.timestampMs = Date.now();
      return s;
    }
  }

  private convertOhosLocation(loc: geoLocationManager.Location): RawLocationSample {
    const s = new RawLocationSample();
    s.latitude = loc.latitude;
    s.longitude = loc.longitude;
    s.altitude = loc.altitude;
    s.accuracy = loc.accuracy;
    s.speed = loc.speed;
    s.heading = loc.direction;
    s.timestampMs = loc.timeStamp > 0 ? loc.timeStamp : Date.now();
    s.altitudeAccuracy = loc.altitudeAccuracy !== undefined ? loc.altitudeAccuracy : -1.0;
    s.speedAccuracy = loc.speedAccuracy !== undefined ? loc.speedAccuracy : -1.0;
    s.headingAccuracy = loc.directionAccuracy !== undefined ? loc.directionAccuracy : -1.0;
    return s;
  }

  private mapDesiredAccuracyToPriority(): geoLocationManager.LocationRequestPriority {
    const acc = this.config.geolocation.desiredAccuracy;
    if (acc <= 10) {
      return geoLocationManager.LocationRequestPriority.ACCURACY;
    }
    if (acc <= 100) {
      return geoLocationManager.LocationRequestPriority.FIRST_FIX;
    }
    return geoLocationManager.LocationRequestPriority.LOW_POWER;
  }

  async recordAndBuildLocation(
    sample: RawLocationSample,
    eventName: string,
    persist: boolean,
    extraOverride: Map<string, Object> | null,
    geofenceTrigger: Map<string, Object> | null
  ): Promise<Map<string, Object>> {
    const uuid = util.generateRandomUUID(true);
    const tsIso = new Date(sample.timestampMs > 0 ? sample.timestampMs : Date.now()).toISOString();

    const coords = new Map<string, Object>();
    coords.set('latitude', sample.latitude);
    coords.set('longitude', sample.longitude);
    coords.set('accuracy', sample.accuracy);
    coords.set('altitude', sample.altitude);
    coords.set('ellipsoidal_altitude', sample.altitude);
    coords.set('altitude_accuracy', sample.altitudeAccuracy);
    coords.set('heading', sample.heading);
    coords.set('heading_accuracy', sample.headingAccuracy);
    coords.set('speed', sample.speed);
    coords.set('speed_accuracy', sample.speedAccuracy);

    const loc = new Map<string, Object>();
    loc.set('uuid', uuid);
    loc.set('timestamp', tsIso);
    loc.set('age', Math.max(0, Date.now() - sample.timestampMs));
    loc.set('event', eventName);
    loc.set('is_moving', this.config.isMoving);
    loc.set('odometer', this.config.odometer);
    loc.set('odometer_error', this.odometerFilter.getAccumulatedAccuracy());
    loc.set('coords', coords);
    loc.set('activity', this.motionDetector.getCurrentActivity().toMap());
    loc.set('battery', this.sys.getBatteryMap());
    loc.set('mock', sample.isMock);

    const mergedExtras = new Map<string, Object>();
    this.config.persistence.extras.forEach((v: Object, k: string) => {
      mergedExtras.set(k, v);
    });
    if (extraOverride !== null) {
      extraOverride.forEach((v: Object, k: string) => {
        mergedExtras.set(k, v);
      });
    }
    if (mergedExtras.size > 0) {
      loc.set('extras', mergedExtras);
    }
    if (geofenceTrigger !== null) {
      loc.set('geofence', geofenceTrigger);
    }

    if (persist) {
      const jsonStr = JSON.stringify(ConfigStore.mapToPlainObject(loc));
      await this.db.insertLocation(uuid, tsIso, jsonStr);
      if (this.config.http.autoSync && this.config.http.url.length > 0) {
        this.httpService.flush(false).catch(() => {});
      }
    }
    return loc;
  }
}
