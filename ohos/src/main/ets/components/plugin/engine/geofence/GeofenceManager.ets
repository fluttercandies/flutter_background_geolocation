import geoLocationManager from '@ohos.geoLocationManager';
import { ConfigStore } from '../config/ConfigStore';
import { DataStore, GeofenceRecord } from '../data/DataStore';
import { EventBus, EventName } from '../EventBus';
import { GeoMath } from './GeoMath';
import { RawLocationSample } from '../filter/LocationMetricsEngine';

const MAX_ACTIVE_GNSS_FENCES = 60;
const STATIONARY_FENCE_KEY = '__BGGEO_STATIONARY__';

export type StationaryExitCallback = (location: RawLocationSample | null) => void;
export type GeofenceTriggerCallback = (geofence: GeofenceRecord, action: string, sample: RawLocationSample) => void;

/**
 * Infinite Geofencing (spatial proximity window) + Two-tier Polygon Geofencing
 * (Miniball MEC hardware trigger + 16-point accuracy-circle Ray-Casting PIP) + custom Dwell timers.
 * Uses pure @ohos.geoLocationManager.addGnssGeofence with full software fallback.
 */
export class GeofenceManager {
  private config: ConfigStore;
  private db: DataStore;
  private activeFences: Map<string, GeofenceRecord> = new Map();
  private gnssFenceIds: Map<string, number> = new Map();
  private dwellTimers: Map<string, number> = new Map();
  private activePolygonIds: Set<string> = new Set();
  private stationaryGnssId: number = -1;
  private stationaryCenter: RawLocationSample | null = null;
  private stationaryRadiusM: number = 150.0;

  private lastEvaluatedLat: number = Number.NaN;
  private lastEvaluatedLon: number = Number.NaN;
  private lastSample: RawLocationSample | null = null;
  private stationaryExitCb: StationaryExitCallback | null = null;
  private geofenceTriggerCb: GeofenceTriggerCallback | null = null;

  constructor(config: ConfigStore, db: DataStore) {
    this.config = config;
    this.db = db;
  }

  setCallbacks(onStationaryExit: StationaryExitCallback, onGeofenceTrigger: GeofenceTriggerCallback): void {
    this.stationaryExitCb = onStationaryExit;
    this.geofenceTriggerCb = onGeofenceTrigger;
  }

  hasActivePolygonMonitoring(): boolean {
    return this.activePolygonIds.size > 0;
  }

  async addGeofence(rawMap: Map<string, Object>): Promise<GeofenceRecord> {
    const g = this.parseGeofenceMap(rawMap);
    await this.db.upsertGeofence(g);
    if (this.lastSample !== null) {
      await this.evaluateProximity(this.lastSample.latitude, this.lastSample.longitude, true);
      if (this.config.geolocation.geofenceInitialTriggerEntry) {
        await this.evaluateLocation(this.lastSample);
      }
    } else if (!Number.isNaN(this.lastEvaluatedLat)) {
      await this.evaluateProximity(this.lastEvaluatedLat, this.lastEvaluatedLon, true);
    }
    return g;
  }

  async addGeofences(rawList: Array<Map<string, Object>>): Promise<void> {
    for (let i = 0; i < rawList.length; i++) {
      const g = this.parseGeofenceMap(rawList[i]);
      await this.db.upsertGeofence(g);
    }
    if (this.lastSample !== null) {
      await this.evaluateProximity(this.lastSample.latitude, this.lastSample.longitude, true);
      if (this.config.geolocation.geofenceInitialTriggerEntry) {
        await this.evaluateLocation(this.lastSample);
      }
    } else if (!Number.isNaN(this.lastEvaluatedLat)) {
      await this.evaluateProximity(this.lastEvaluatedLat, this.lastEvaluatedLon, true);
    }
  }

  async removeGeofence(identifier: string): Promise<boolean> {
    this.cancelDwellTimer(identifier);
    this.activePolygonIds.delete(identifier);
    await this.unregisterGnssFence(identifier);
    const wasActive = this.activeFences.delete(identifier);
    const deleted = await this.db.removeGeofence(identifier);
    if (wasActive) {
      this.emitGeofencesChange([], [identifier]);
    }
    return deleted;
  }

  async removeGeofences(identifiers: Array<string> | null): Promise<void> {
    if (identifiers === null || identifiers.length === 0) {
      const removed: Array<string> = [];
      this.activeFences.forEach((_v: GeofenceRecord, id: string) => {
        removed.push(id);
      });
      for (let i = 0; i < removed.length; i++) {
        this.cancelDwellTimer(removed[i]);
        await this.unregisterGnssFence(removed[i]);
      }
      this.activeFences.clear();
      this.activePolygonIds.clear();
      await this.db.removeAllGeofences();
      if (removed.length > 0) {
        this.emitGeofencesChange([], removed);
      }
      return;
    }
    const removedActive: Array<string> = [];
    for (let i = 0; i < identifiers.length; i++) {
      const id = identifiers[i];
      this.cancelDwellTimer(id);
      this.activePolygonIds.delete(id);
      await this.unregisterGnssFence(id);
      if (this.activeFences.delete(id)) {
        removedActive.push(id);
      }
      await this.db.removeGeofence(id);
    }
    if (removedActive.length > 0) {
      this.emitGeofencesChange([], removedActive);
    }
  }

  async stopAllMonitoring(): Promise<void> {
    await this.disarmStationaryFence();
    const keys: Array<string> = [];
    this.activeFences.forEach((_v: GeofenceRecord, k: string) => {
      keys.push(k);
    });
    for (let i = 0; i < keys.length; i++) {
      this.cancelDwellTimer(keys[i]);
      await this.unregisterGnssFence(keys[i]);
    }
    this.activeFences.clear();
    this.activePolygonIds.clear();
    this.lastEvaluatedLat = Number.NaN;
    this.lastEvaluatedLon = Number.NaN;
  }

  /**
   * Arms hardware + software stationary geofence matching radius & drift guard:
   * r = max(150, stationaryRadius); if (r <= horizontalAccuracy) r += horizontalAccuracy.
   */
  async armStationaryFence(center: RawLocationSample, radiusOverride?: number): Promise<void> {
    await this.disarmStationaryFence();
    let radius = radiusOverride !== undefined ? radiusOverride : this.config.geolocation.stationaryRadius;
    if (radius < 150.0) {
      radius = 150.0;
    }
    if (radius <= center.accuracy) {
      radius += center.accuracy;
    }
    this.stationaryCenter = center;
    this.stationaryRadiusM = radius;
    if (center.latitude === 0 && center.longitude === 0) {
      return;
    }
    try {
      const req: geoLocationManager.GnssGeofenceRequest = {
        geofence: {
          latitude: center.latitude,
          longitude: center.longitude,
          coordinateSystemType: geoLocationManager.CoordinateSystemType.WGS84,
          radius: radius,
          expiration: 86400000
        },
        monitorTransitionEvents: [
          geoLocationManager.GeofenceTransitionEvent.GEOFENCE_TRANSITION_EVENT_EXIT
        ],
        geofenceTransitionCallback: (_err, transition) => {
          if (transition && transition.transitionEvent === geoLocationManager.GeofenceTransitionEvent.GEOFENCE_TRANSITION_EVENT_EXIT) {
            if (this.stationaryExitCb) {
              this.stationaryExitCb(null);
            }
          }
        }
      };
      this.stationaryGnssId = await geoLocationManager.addGnssGeofence(req);
      this.db.log(3, 'GeofenceManager', `Armed stationary GNSS fence (id=${this.stationaryGnssId}, r=${radius.toFixed(1)}m)`);
    } catch (err) {
      this.stationaryGnssId = -1;
      this.db.log(4, 'GeofenceManager', `Stationary GNSS fence fallback to software (${String(err)})`);
    }
  }

  async disarmStationaryFence(): Promise<void> {
    this.stationaryCenter = null;
    if (this.stationaryGnssId >= 0) {
      const id = this.stationaryGnssId;
      this.stationaryGnssId = -1;
      try {
        await geoLocationManager.removeGnssGeofence(id);
      } catch (_e) {
        // Ignore
      }
    }
  }

  /**
   * StationaryDriftFilter :
   * Rejects spurious indoor GPS jumps where (distance - accuracy) < effectiveRadius
   * or accuracy >= 500m / >= 2 * radius.
   */
  isBeyondStationaryRegion(sample: RawLocationSample): boolean {
    if (this.stationaryCenter === null) {
      return false;
    }
    const acc = Math.max(0.0, sample.accuracy);
    if (acc >= 500.0 || acc >= this.stationaryRadiusM * 2.0) {
      return false;
    }
    const dist = GeoMath.haversineMeters(
      this.stationaryCenter.latitude,
      this.stationaryCenter.longitude,
      sample.latitude,
      sample.longitude
    );
    const minPossibleDist = Math.max(0.0, dist - acc);
    return minPossibleDist >= this.stationaryRadiusM;
  }

  /**
   * Spatial proximity sliding window: keeps at most MAX_ACTIVE_GNSS_FENCES nearest geofences
   * within geofenceProximityRadius active at once.
   */
  async evaluateProximity(lat: number, lon: number, force: boolean = false): Promise<void> {
    const proximity = Math.max(100.0, this.config.geolocation.geofenceProximityRadius);
    if (!force && !Number.isNaN(this.lastEvaluatedLat)) {
      const moved = GeoMath.haversineMeters(this.lastEvaluatedLat, this.lastEvaluatedLon, lat, lon);
      if (moved < proximity * 0.5) {
        return;
      }
    }
    this.lastEvaluatedLat = lat;
    this.lastEvaluatedLon = lon;

    const all = await this.db.getAllGeofences();
    const candidates: Array<GeofenceDistance> = [];
    for (let i = 0; i < all.length; i++) {
      const g = all[i];
      const dist = GeoMath.haversineMeters(lat, lon, g.latitude, g.longitude) - g.radius;
      if (dist <= proximity) {
        candidates.push(new GeofenceDistance(g, dist));
      }
    }
    candidates.sort((a: GeofenceDistance, b: GeofenceDistance) => a.distance - b.distance);

    const desired = new Map<string, GeofenceRecord>();
    const maxCount = Math.min(candidates.length, MAX_ACTIVE_GNSS_FENCES);
    for (let i = 0; i < maxCount; i++) {
      desired.set(candidates[i].geofence.identifier, candidates[i].geofence);
    }

    const activated: Array<Map<string, Object>> = [];
    const deactivated: Array<string> = [];

    // Deactivate out-of-range fences
    const currentKeys: Array<string> = [];
    this.activeFences.forEach((_v: GeofenceRecord, k: string) => {
      currentKeys.push(k);
    });
    for (let i = 0; i < currentKeys.length; i++) {
      const k = currentKeys[i];
      if (!desired.has(k)) {
        this.cancelDwellTimer(k);
        this.activePolygonIds.delete(k);
        await this.unregisterGnssFence(k);
        this.activeFences.delete(k);
        deactivated.push(k);
      }
    }

    // Activate newly in-range fences
    const desiredList: Array<GeofenceRecord> = [];
    desired.forEach((v: GeofenceRecord) => {
      desiredList.push(v);
    });
    for (let i = 0; i < desiredList.length; i++) {
      const g = desiredList[i];
      if (!this.activeFences.has(g.identifier)) {
        this.activeFences.set(g.identifier, g);
        await this.registerGnssFence(g);
        activated.push(g.toMap());
      } else {
        this.activeFences.set(g.identifier, g);
      }
    }

    if (activated.length > 0 || deactivated.length > 0) {
      this.emitGeofencesChange(activated, deactivated);
    }
  }

  /**
   * Evaluates every active circular & polygon geofence against an incoming location fix.
   */
  async evaluateLocation(sample: RawLocationSample): Promise<void> {
    this.lastSample = sample;
    await this.evaluateProximity(sample.latitude, sample.longitude, false);

    const list: Array<GeofenceRecord> = [];
    this.activeFences.forEach((g: GeofenceRecord) => {
      list.push(g);
    });

    for (let i = 0; i < list.length; i++) {
      const g = list[i];
      const distToCenter = GeoMath.haversineMeters(sample.latitude, sample.longitude, g.latitude, g.longitude);
      const insideCircle = distToCenter <= g.radius;

      if (g.isPolygon()) {
        if (insideCircle) {
          this.activePolygonIds.add(g.identifier);
          const hit = GeoMath.evaluateLocationInPolygon(
            sample.latitude,
            sample.longitude,
            sample.accuracy,
            g.vertices!
          );
          // Match high-confidence polygon entry/exit using both center + 16-pt overlap ratio
          const insidePolygon = hit.centerInside || hit.overlapRatio >= 0.5;
          await this.handleTransition(g, insidePolygon, sample);
        } else {
          if (this.activePolygonIds.has(g.identifier)) {
            this.activePolygonIds.delete(g.identifier);
          }
          if (g.entryState === 1) {
            await this.handleTransition(g, false, sample);
          }
        }
      } else {
        await this.handleTransition(g, insideCircle, sample);
      }
    }
  }

  private async handleTransition(g: GeofenceRecord, isInside: boolean, sample: RawLocationSample): Promise<void> {
    const newState = isInside ? 1 : 0;
    if (g.entryState === newState) {
      return;
    }
    // GeofenceExitFilter :
    // Reject untrusted circular EXIT on awful accuracy (>=200m) or wild outlier jump (>=300m beyond margin)
    if (!isInside && !g.isPolygon()) {
      const acc = Math.max(0.0, sample.accuracy);
      if (acc >= 200.0) {
        this.db.log(4, 'GeofenceExitFilter', `Deferred untrusted EXIT for ${g.identifier} (awfulAccuracy=${acc.toFixed(1)}m)`);
        return;
      }
      const dist = GeoMath.haversineMeters(sample.latitude, sample.longitude, g.latitude, g.longitude);
      const outsideBy = (dist - g.radius) - Math.max(50.0, acc);
      if (outsideBy >= 300.0) {
        this.db.log(4, 'GeofenceExitFilter', `Deferred untrusted EXIT for ${g.identifier} (wildlyOutside=${outsideBy.toFixed(1)}m)`);
        return;
      }
    }
    const nowSec = Date.now() / 1000.0;
    g.entryState = newState;
    g.hits += 1;
    g.stateUpdatedAt = nowSec;
    await this.db.updateGeofenceRuntimeState(g.identifier, g.hits, g.entryState, g.stateUpdatedAt);

    if (isInside) {
      if (g.notifyOnEntry && this.geofenceTriggerCb) {
        this.geofenceTriggerCb(g, 'ENTER', sample);
      }
      if (g.notifyOnDwell) {
        this.startDwellTimer(g, sample);
      }
    } else {
      this.cancelDwellTimer(g.identifier);
      if (g.notifyOnExit && this.geofenceTriggerCb) {
        this.geofenceTriggerCb(g, 'EXIT', sample);
      }
    }
  }

  private startDwellTimer(g: GeofenceRecord, sample: RawLocationSample): void {
    this.cancelDwellTimer(g.identifier);
    const delayMs = Math.max(0, g.loiteringDelay);
    const timerId = setTimeout(() => {
      this.dwellTimers.delete(g.identifier);
      const current = this.activeFences.get(g.identifier);
      if (current && current.entryState === 1 && this.geofenceTriggerCb) {
        this.geofenceTriggerCb(current, 'DWELL', sample);
      }
    }, delayMs);
    this.dwellTimers.set(g.identifier, timerId);
  }

  private cancelDwellTimer(identifier: string): void {
    const t = this.dwellTimers.get(identifier);
    if (t !== undefined) {
      clearTimeout(t);
      this.dwellTimers.delete(identifier);
    }
  }

  private async registerGnssFence(g: GeofenceRecord): Promise<void> {
    if (this.gnssFenceIds.has(g.identifier)) {
      return;
    }
    try {
      const events: Array<geoLocationManager.GeofenceTransitionEvent> = [
        geoLocationManager.GeofenceTransitionEvent.GEOFENCE_TRANSITION_EVENT_ENTER,
        geoLocationManager.GeofenceTransitionEvent.GEOFENCE_TRANSITION_EVENT_EXIT
      ];
      const req: geoLocationManager.GnssGeofenceRequest = {
        geofence: {
          latitude: g.latitude,
          longitude: g.longitude,
          coordinateSystemType: geoLocationManager.CoordinateSystemType.WGS84,
          radius: Math.max(g.radius, 10.0),
          expiration: 86400000
        },
        monitorTransitionEvents: events,
        geofenceTransitionCallback: (_err, transition) => {
          if (!transition) {
            return;
          }
          const entered = transition.transitionEvent === geoLocationManager.GeofenceTransitionEvent.GEOFENCE_TRANSITION_EVENT_ENTER;
          if (g.isPolygon()) {
            if (entered) {
              this.activePolygonIds.add(g.identifier);
            } else {
              this.activePolygonIds.delete(g.identifier);
            }
          }
          const synth = new RawLocationSample();
          synth.latitude = g.latitude;
          synth.longitude = g.longitude;
          synth.accuracy = Math.min(g.radius, 25.0);
          synth.timestampMs = Date.now();
          if (!g.isPolygon()) {
            this.handleTransition(g, entered, synth).catch(() => {});
          }
        }
      };
      const gnssId = await geoLocationManager.addGnssGeofence(req);
      this.gnssFenceIds.set(g.identifier, gnssId);
    } catch (_e) {
      // Hardware GNSS geofencing unavailable on device; software evaluation remains active.
    }
  }

  private async unregisterGnssFence(identifier: string): Promise<void> {
    const gnssId = this.gnssFenceIds.get(identifier);
    if (gnssId === undefined) {
      return;
    }
    this.gnssFenceIds.delete(identifier);
    try {
      await geoLocationManager.removeGnssGeofence(gnssId);
    } catch (_e) {
      // Ignore
    }
  }

  private emitGeofencesChange(on: Array<Map<string, Object>>, off: Array<string>): void {
    const payload = new Map<string, Object>();
    payload.set('on', on);
    payload.set('off', off);
    EventBus.getInstance().emit(EventName.GEOFENCESCHANGE, payload);
  }

  private parseGeofenceMap(m: Map<string, Object>): GeofenceRecord {
    const g = new GeofenceRecord();
    g.identifier = ConfigStore.asStr(m.get('identifier'), '');
    if (g.identifier.length === 0) {
      throw new Error('Geofence identifier is required');
    }
    g.notifyOnEntry = ConfigStore.asBool(m.get('notifyOnEntry'), false);
    g.notifyOnExit = ConfigStore.asBool(m.get('notifyOnExit'), false);
    g.notifyOnDwell = ConfigStore.asBool(m.get('notifyOnDwell'), false);
    g.loiteringDelay = ConfigStore.asNum(m.get('loiteringDelay'), 0);
    g.extras = ConfigStore.asMap(m.get('extras'));

    const rawVertices = m.get('vertices');
    if (Array.isArray(rawVertices) && rawVertices.length >= 3) {
      const verts: Array<Array<number>> = [];
      for (let i = 0; i < rawVertices.length; i++) {
        const pt = rawVertices[i] as Array<Object>;
        if (Array.isArray(pt) && pt.length >= 2) {
          verts.push([ConfigStore.asNum(pt[0], 0.0), ConfigStore.asNum(pt[1], 0.0)]);
        }
      }
      if (verts.length >= 3) {
        g.vertices = verts;
        const mec = GeoMath.minimumEnclosingCircle(verts);
        g.latitude = mec.latitude;
        g.longitude = mec.longitude;
        g.radius = mec.radius;
        return g;
      }
    }

    g.latitude = ConfigStore.asNum(m.get('latitude'), Number.NaN);
    g.longitude = ConfigStore.asNum(m.get('longitude'), Number.NaN);
    g.radius = ConfigStore.asNum(m.get('radius'), Number.NaN);
    if (Number.isNaN(g.latitude) || Number.isNaN(g.longitude) || Number.isNaN(g.radius)) {
      throw new Error('Geofence requires latitude, longitude and radius (or >= 3 vertices)');
    }
    return g;
  }
}

class GeofenceDistance {
  geofence: GeofenceRecord;
  distance: number;

  constructor(geofence: GeofenceRecord, distance: number) {
    this.geofence = geofence;
    this.distance = distance;
  }
}
