import { GeoMath } from '../geofence/GeoMath';
import { LocationFilterConfigState } from '../config/ConfigStore';

export class RawLocationSample {
  latitude: number = 0.0;
  longitude: number = 0.0;
  altitude: number = 0.0;
  accuracy: number = 0.0;
  speed: number = -1.0;
  heading: number = -1.0;
  timestampMs: number = 0;
  altitudeAccuracy: number = -1.0;
  speedAccuracy: number = -1.0;
  headingAccuracy: number = -1.0;
  isMock: boolean = false;
}

export class LocationMetrics {
  current: RawLocationSample = new RawLocationSample();
  previous: RawLocationSample | null = null;
  raw: number = 0.0;
  effective: number = 0.0;
  dt: number = 0.0;
  speed: number = 0.0;
  impliedSpeed: number = 0.0;
  accuracyCurrent: number = 0.0;
  accuracyPrev: number = 0.0;
  distanceFilter: number = 0.0;
  rollingAverage: number = 0.0;
  impliedAnomaly: boolean = false;
  accCap: number = 0.0;
  kinCap: number = 0.0;
  burstCap: number = 0.0;
  capCandidate: number = 0.0;
  bearing: number = Number.NaN;
  course: number = Number.NaN;
  deltaHeading: number = 0.0;
  headingChangeRate: number = 0.0;
  headingQuality: number = 0.0;
  jerk: number = 0.0;
  speedStability: number = 0.0;
  bearingStability: number = 0.0;
  isStationary: boolean = false;
  stationaryConfidence: number = 0.0;
  isOscillating: boolean = false;
}

/**
 * Rolling-window kinematic & drift metrics engine matching LocationMetricsEngine.
 */
export class LocationMetricsEngine {
  private maxImpliedSpeed: number = 60.0;
  private maxBurstDistance: number = 300.0;
  private burstWindow: number = 10.0;
  private rollingWindow: number = 5;

  private lastSample: RawLocationSample | null = null;
  private rbHead: number = 0;
  private rbCount: number = 0;
  private rbEffectiveSum: number = 0.0;
  private rbSpeedSum: number = 0.0;
  private rbEffective: Array<number> = new Array<number>(20).fill(0);
  private rbSpeed: Array<number> = new Array<number>(20).fill(0);
  private rbBearing: Array<number> = new Array<number>(20).fill(0);
  private lastBearingValid: boolean = false;
  private lastBearingDeg: number = Number.NaN;

  constructor(cfg: LocationFilterConfigState) {
    this.applyConfig(cfg);
  }

  private static clamp(v: number, lo: number, hi: number): number {
    if (v < lo) {
      return lo;
    }
    return v > hi ? hi : v;
  }

  applyConfig(cfg: LocationFilterConfigState): void {
    const newWindow = Math.max(3, Math.min(Math.floor(cfg.rollingWindow), 20));
    this.maxImpliedSpeed = LocationMetricsEngine.clamp(cfg.maxImpliedSpeed, 1.0, 200.0);
    this.maxBurstDistance = LocationMetricsEngine.clamp(cfg.maxBurstDistance, 5.0, 2000.0);
    this.burstWindow = LocationMetricsEngine.clamp(cfg.burstWindow, 0.2, 120.0);
    this.rollingWindow = newWindow;
  }

  reset(): void {
    this.lastSample = null;
    this.clearRingBuffer();
  }

  onMotionChange(isMoving: boolean): void {
    if (!isMoving) {
      this.clearRingBuffer();
    }
  }

  private clearRingBuffer(): void {
    this.rbHead = 0;
    this.rbCount = 0;
    this.rbEffectiveSum = 0.0;
    this.rbSpeedSum = 0.0;
    for (let i = 0; i < 20; i++) {
      this.rbEffective[i] = 0.0;
      this.rbSpeed[i] = 0.0;
      this.rbBearing[i] = 0.0;
    }
    this.lastBearingValid = false;
    this.lastBearingDeg = Number.NaN;
  }

  computeFor(current: RawLocationSample, previous: RawLocationSample | null, distanceFilter: number): LocationMetrics {
    const m = new LocationMetrics();
    m.distanceFilter = distanceFilter > 0 ? distanceFilter : 0.0;
    m.current = current;

    const prev = previous !== null ? previous : this.lastSample;
    this.lastSample = current;
    m.previous = prev;
    m.accuracyCurrent = Math.max(current.accuracy, 0.0);
    m.course = current.heading >= 0 ? current.heading : Number.NaN;

    if (prev === null) {
      m.speed = current.speed >= 0 ? current.speed : 0.0;
      return m;
    }

    let dt = Math.max(0.0, (current.timestampMs - prev.timestampMs) / 1000.0);
    if (dt < 0.001) {
      dt = 0.0;
    }
    m.dt = dt;
    m.accuracyPrev = Math.max(prev.accuracy, 0.0);

    const rawDist = GeoMath.haversineMeters(prev.latitude, prev.longitude, current.latitude, current.longitude);
    m.raw = rawDist;
    if (rawDist <= 0.0) {
      m.speed = current.speed >= 0 ? current.speed : 0.0;
      return m;
    }

    const impliedSpeed = dt > 0 ? rawDist / dt : 0.0;
    m.impliedSpeed = impliedSpeed;

    const prevSpeed = prev.speed >= 0 ? prev.speed : 0.0;
    const speed = current.speed >= 0 ? current.speed : impliedSpeed;
    m.speed = speed;
    m.jerk = dt > 0 ? (speed - prevSpeed) / dt : 0.0;

    const combinedAcc = Math.hypot(m.accuracyCurrent, m.accuracyPrev);
    const effective = Math.max(0.0, rawDist - combinedAcc);
    m.effective = effective;

    const bearing = GeoMath.initialBearingDeg(prev.latitude, prev.longitude, current.latitude, current.longitude);
    m.bearing = bearing;
    let deltaHeading = 0.0;
    let headingRate = 0.0;
    if (this.lastBearingValid && dt > 0) {
      deltaHeading = GeoMath.deltaBearingDeg(bearing, this.lastBearingDeg);
      headingRate = Math.abs(deltaHeading) / dt;
    }
    this.lastBearingDeg = bearing;
    this.lastBearingValid = true;
    m.deltaHeading = deltaHeading;
    m.headingChangeRate = headingRate;

    const denom = combinedAcc > 0 ? combinedAcc : 1.0;
    m.headingQuality = LocationMetricsEngine.clamp(rawDist / (effective + denom), 0.0, 1.0);

    const impliedAnomaly = impliedSpeed > this.maxImpliedSpeed ||
      (rawDist > this.maxBurstDistance && dt <= this.burstWindow);
    m.impliedAnomaly = impliedAnomaly;

    const prevAvg = this.rbCount > 0 ? this.rbEffectiveSum / this.rbCount : (m.distanceFilter > 0 ? rawDist : 5.0);
    const accCap = Math.max(m.accuracyCurrent, m.accuracyPrev) * 3.0;
    const kinCap = Math.max(Math.max(prevSpeed, speed), 0.0) * 2.0 * dt;
    const avgCap = prevAvg * 3.0;
    const rawCap = rawDist * 3.0;
    const capCandidate = m.distanceFilter > 0
      ? Math.max(Math.max(avgCap, rawCap), kinCap)
      : Math.max(5.0, Math.max(avgCap, Math.max(accCap, kinCap)));

    this.pushSample(effective, speed, bearing);

    m.rollingAverage = this.rbCount > 0 ? this.rbEffectiveSum / this.rbCount : 0.0;
    m.accCap = accCap;
    m.kinCap = kinCap;
    m.burstCap = this.maxBurstDistance;
    m.capCandidate = capCandidate;
    m.speedStability = this.computeSpeedStability();
    m.bearingStability = this.computeBearingStability();

    this.evaluateStationary(m, current);
    return m;
  }

  private pushSample(effective: number, speed: number, bearing: number): void {
    if (this.rbCount === this.rollingWindow) {
      this.rbEffectiveSum -= this.rbEffective[this.rbHead];
      this.rbSpeedSum -= this.rbSpeed[this.rbHead];
    } else {
      this.rbCount += 1;
    }
    this.rbEffective[this.rbHead] = effective;
    this.rbSpeed[this.rbHead] = speed;
    this.rbBearing[this.rbHead] = bearing;
    this.rbEffectiveSum += effective;
    this.rbSpeedSum += speed;
    this.rbHead = (this.rbHead + 1) % this.rollingWindow;
  }

  private computeSpeedStability(): number {
    if (this.rbCount <= 0) {
      return 0.0;
    }
    const mean = this.rbSpeedSum / this.rbCount;
    let varianceSum = 0.0;
    for (let i = 0; i < this.rbCount; i++) {
      const idx = (this.rbHead - 1 - i + this.rollingWindow) % this.rollingWindow;
      const diff = this.rbSpeed[idx] - mean;
      varianceSum += diff * diff;
    }
    const variance = varianceSum / this.rbCount;
    return Number.isNaN(variance) ? 0.0 : 1.0 / (variance + 1.0);
  }

  private computeBearingStability(): number {
    if (this.rbCount <= 0) {
      return 0.0;
    }
    let cosSum = 0.0;
    let sinSum = 0.0;
    for (let i = 0; i < this.rbCount; i++) {
      const idx = (this.rbHead - 1 - i + this.rollingWindow) % this.rollingWindow;
      const rad = this.rbBearing[idx] * Math.PI / 180.0;
      cosSum += Math.cos(rad);
      sinSum += Math.sin(rad);
    }
    const meanCos = cosSum / this.rbCount;
    const meanSin = sinSum / this.rbCount;
    if (Math.hypot(meanCos, meanSin) <= 1e-9) {
      return 0.0;
    }
    const meanRad = Math.atan2(meanSin, meanCos);
    let sqDiffSum = 0.0;
    for (let i = 0; i < this.rbCount; i++) {
      const idx = (this.rbHead - 1 - i + this.rollingWindow) % this.rollingWindow;
      let diff = (this.rbBearing[idx] * Math.PI / 180.0) - meanRad;
      if (diff > Math.PI) {
        diff -= 2.0 * Math.PI;
      }
      if (diff < -Math.PI) {
        diff += 2.0 * Math.PI;
      }
      sqDiffSum += diff * diff;
    }
    const variance = sqDiffSum / this.rbCount;
    return Number.isNaN(variance) ? 0.0 : 1.0 / (variance + 1.0);
  }

  private evaluateStationary(m: LocationMetrics, current: RawLocationSample): void {
    m.isStationary = false;
    m.stationaryConfidence = 0.0;
    m.isOscillating = false;
    if (this.rbCount < 3 || m.effective > 1.0) {
      return;
    }
    const speed = current.speed >= 0 ? current.speed : -1.0;
    const lowSpeed = speed >= 0.0 && speed < 1.0;
    const stableSpeed = m.speedStability > 0.7;
    const erraticBearing = m.bearingStability < 0.3;
    const withinAcc = m.raw < m.accuracyCurrent * 1.5;
    const lowJerk = Math.abs(m.jerk) < 0.5;
    const oscillating = erraticBearing && withinAcc && lowSpeed;
    m.isOscillating = oscillating;

    let conf = 0.0;
    if (lowSpeed) {
      conf += speed < 0.5 ? 0.4 : 0.3;
    }
    if (stableSpeed) {
      conf += m.speedStability * 0.2;
    }
    if (erraticBearing) {
      conf += (1.0 - m.bearingStability) * 0.15;
    }
    if (withinAcc) {
      conf += 0.15;
    }
    if (lowJerk) {
      conf += 0.1;
    }
    conf = LocationMetricsEngine.clamp(conf, 0.0, 1.0);
    m.stationaryConfidence = conf;
    m.isStationary = conf > 0.6 || (oscillating && conf > 0.5);
  }
}
