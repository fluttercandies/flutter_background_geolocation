import { LocationFilterConfigState } from '../config/ConfigStore';
import { KalmanFilter, KalmanTuning } from './KalmanFilter';
import { LocationMetrics } from './LocationMetricsEngine';

export enum FilterInstanceType {
  Tracking = 0,
  Geofence = 1,
  Odometer = 2
}

export enum FilterDecision {
  Accept = 'accept',
  Adjust = 'adjust',
  Reject = 'reject'
}

export class LocationFilterResult {
  decision: FilterDecision;
  reason: string;
  distance: number;
  metrics: LocationMetrics;
  accumulatedAccuracySq: number;

  constructor(
    decision: FilterDecision,
    reason: string,
    distance: number,
    metrics: LocationMetrics,
    accumulatedAccuracySq: number
  ) {
    this.decision = decision;
    this.reason = reason;
    this.distance = distance;
    this.metrics = metrics;
    this.accumulatedAccuracySq = accumulatedAccuracySq;
  }

  isRejected(): boolean {
    return this.decision === FilterDecision.Reject;
  }
}

/**
 * Multi-policy location filter + Kalman smoothing matching LocationFilter.
 */
export class LocationFilter {
  private instanceType: FilterInstanceType;
  private policy: number = 1; // 0=PassThrough, 1=Adjust, 2=Conservative
  private accuracyThreshold: number = 100.0;
  private useKalman: boolean = true;
  private kalmanProfile: number = 0;
  private maxImpliedSpeed: number = 60.0;
  private kalman: KalmanFilter | null = null;
  private accumulatedAccSq: number = 0.0;

  constructor(type: FilterInstanceType, cfg: LocationFilterConfigState) {
    this.instanceType = type;
    this.applyConfig(cfg);
  }

  applyConfig(cfg: LocationFilterConfigState): void {
    if (this.instanceType === FilterInstanceType.Odometer) {
      this.accuracyThreshold = cfg.odometerAccuracyThreshold;
      this.policy = cfg.odometerPolicy;
      this.useKalman = cfg.odometerUseKalmanFilter;
    } else {
      this.accuracyThreshold = cfg.trackingAccuracyThreshold;
      this.policy = cfg.policy;
      this.useKalman = cfg.useKalman;
    }
    this.maxImpliedSpeed = cfg.maxImpliedSpeed;
    if (this.kalmanProfile !== cfg.kalmanProfile) {
      this.kalmanProfile = cfg.kalmanProfile;
      this.kalman = null;
    }
  }

  getAccuracyThreshold(): number {
    return this.accuracyThreshold;
  }

  getAccumulatedAccuracy(): number {
    return Math.sqrt(Math.max(0.0, this.accumulatedAccSq));
  }

  reset(): void {
    if (this.kalman !== null) {
      this.kalman.reset(0.0);
    }
    this.accumulatedAccSq = 0.0;
  }

  onMotionChange(isMoving: boolean): void {
    if (!isMoving && this.kalman !== null) {
      this.kalman.reset(0.0);
    }
  }

  evaluate(m: LocationMetrics): LocationFilterResult {
    if (this.accuracyThreshold > 0 && m.accuracyCurrent > this.accuracyThreshold) {
      return new LocationFilterResult(FilterDecision.Reject, 'low-accuracy', 0.0, m, this.accumulatedAccSq);
    }

    if (this.instanceType === FilterInstanceType.Odometer && m.isStationary) {
      if (m.effective > 0.0) {
        const dMax = Math.max(m.accuracyCurrent, 3.0);
        this.accumulatedAccSq += dMax * dMax;
      }
      return new LocationFilterResult(FilterDecision.Adjust, 'stationary-drift', m.effective, m, this.accumulatedAccSq);
    }

    let dist = this.instanceType === FilterInstanceType.Odometer ? m.raw : m.effective;
    if (dist < 0.0) {
      dist = 0.0;
    }

    const bypassKalman = this.instanceType === FilterInstanceType.Odometer &&
      m.distanceFilter <= 0.0 && !m.impliedAnomaly;

    if (this.useKalman && !bypassKalman) {
      if (this.kalman === null) {
        this.kalman = new KalmanFilter(KalmanTuning.forProfile(this.kalmanProfile));
      }
      const df = (m.distanceFilter > 0 && m.distanceFilter < 5.0) ? 5.0 : m.distanceFilter;
      this.kalman.configureForSpeed(m.speed, m.accuracyCurrent, df);
      dist = this.kalman.process(dist, m.accuracyCurrent);
    }

    let adjusted = false;
    let reason = '';
    const exceedsCap = dist > m.capCandidate;

    if (this.policy === 0) {
      // PassThrough
      if (m.impliedAnomaly) {
        reason = 'implied-speed';
      }
    } else if (this.policy === 1) {
      // Adjust
      if (this.instanceType !== FilterInstanceType.Odometer) {
        if (m.distanceFilter > 0.0) {
          if (dist > m.distanceFilter) {
            dist = m.distanceFilter;
            adjusted = true;
            reason = 'distance-filter-cap';
          }
        } else if (exceedsCap) {
          dist = m.capCandidate;
          adjusted = true;
          reason = 'kinematic-cap';
        }
      } else if (m.impliedAnomaly) {
        const cap = Math.max(m.accCap, m.kinCap);
        if (dist > cap) {
          dist = cap;
          adjusted = true;
          reason = 'kinematic-cap';
        }
      }
    } else {
      // Conservative (2)
      if (m.impliedAnomaly || m.raw > m.capCandidate * 1.5) {
        return new LocationFilterResult(
          FilterDecision.Reject,
          m.impliedAnomaly ? 'implied-speed' : 'outlier-capped',
          0.0,
          m,
          this.accumulatedAccSq
        );
      }
      if (exceedsCap) {
        dist = m.capCandidate;
        adjusted = true;
        reason = m.distanceFilter > 0.0 ? 'distance-filter-cap' : 'kinematic-cap';
      }
    }

    if (m.dt > 0.0 && this.maxImpliedSpeed > 0.0 && (dist / m.dt) > this.maxImpliedSpeed) {
      dist = this.maxImpliedSpeed * m.dt;
      adjusted = true;
      reason = 'implied-speed';
    }
    if (!adjusted && m.impliedAnomaly) {
      reason = 'implied-speed';
    }
    if (dist < 0.0) {
      dist = 0.0;
    }

    if (dist > 0.0) {
      const dMax = Math.max(m.accuracyCurrent, 3.0);
      this.accumulatedAccSq += dMax * dMax;
    }

    return new LocationFilterResult(
      adjusted ? FilterDecision.Adjust : FilterDecision.Accept,
      reason,
      dist,
      m,
      this.accumulatedAccSq
    );
  }
}
