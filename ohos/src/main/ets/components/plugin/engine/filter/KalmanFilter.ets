/**
 * Adaptive 1D Kalman Filter on step distance deltas.
 * Matches algorithm:
 * - Profiles: Default (q=0.25, r=4.0), Aggressive (q=0.5, r=6.0), Conservative (q=0.1, r=3.5), p0=10.0
 * - Dynamic R = clamp(accuracy, 2, 100)^2 in [4, 10000]
 * - Dynamic Q based on speed tier (<3: 1.0, <20: 2.0, >=20: 3.5) and max(distanceFilter, 5)*0.3, squared in [0.1, 400]
 * - Online NIS feedback: NIS > 1.2 => R *= 1.02; NIS < 0.8 => R *= 0.98
 */
export class KalmanTuning {
  q: number;
  r: number;
  p0: number;
  x0: number;

  constructor(q: number, r: number, p0: number, x0: number) {
    this.q = q;
    this.r = r;
    this.p0 = p0;
    this.x0 = x0;
  }

  static forProfile(profileId: number): KalmanTuning {
    if (profileId === 2) {
      // Conservative
      return new KalmanTuning(0.1, 3.5, 10.0, 0.0);
    }
    if (profileId === 1) {
      // Aggressive
      return new KalmanTuning(0.5, 6.0, 10.0, 0.0);
    }
    // Default
    return new KalmanTuning(0.25, 4.0, 10.0, 0.0);
  }
}

export class KalmanFilter {
  private x: number;
  private p: number;
  private q: number;
  private r: number;
  private coldStart: boolean = true;

  constructor(tuning: KalmanTuning) {
    this.x = tuning.x0;
    this.p = tuning.p0;
    this.q = tuning.q;
    this.r = tuning.r;
  }

  configureForSpeed(speed: number, accuracy: number, distanceFilter: number): void {
    let acc = accuracy <= 0 ? 2.0 : accuracy;
    if (acc < 2.0) {
      acc = 2.0;
    }
    if (acc > 100.0) {
      acc = 100.0;
    }
    let rVal = acc * acc;
    if (rVal < 4.0) {
      rVal = 4.0;
    }
    if (rVal > 10000.0) {
      rVal = 10000.0;
    }
    this.r = rVal;

    let speedScale: number;
    if (speed < 3.0) {
      speedScale = 1.0;
    } else if (speed < 20.0) {
      speedScale = 2.0;
    } else {
      speedScale = 3.5;
    }
    let qBase = Math.max(speedScale, Math.max(distanceFilter, 5.0) * 0.3);
    if (qBase < 1.0) {
      qBase = 1.0;
    }
    let qVal = qBase * qBase;
    if (qVal < 0.1) {
      qVal = 0.1;
    }
    if (qVal > 400.0) {
      qVal = 400.0;
    }
    this.q = qVal;
  }

  private effectiveR(accuracy: number): number {
    if (accuracy <= 0) {
      return this.r;
    }
    let acc = accuracy;
    if (acc < 2.0) {
      acc = 2.0;
    }
    if (acc > 100.0) {
      acc = 100.0;
    }
    let rVal = acc * acc;
    if (rVal < 4.0) {
      rVal = 4.0;
    }
    if (rVal > 10000.0) {
      rVal = 10000.0;
    }
    return rVal;
  }

  process(measurement: number, accuracy: number): number {
    if (this.coldStart) {
      this.coldStart = false;
      this.x = measurement;
      this.p = this.effectiveR(accuracy);
      return this.x;
    }
    const pPred = this.p + this.q;
    const rEff = this.effectiveR(accuracy);
    const s = pPred + rEff;
    const gain = pPred / Math.max(s, 1e-6);
    const residual = measurement - this.x;
    this.x = this.x + gain * residual;
    this.p = (1.0 - gain) * pPred;

    const nis = (residual * residual) / Math.max(s, 1e-6);
    if (nis > 1.2) {
      this.r = Math.min(this.r * 1.02, 10000.0);
    } else if (nis < 0.8) {
      this.r = Math.max(this.r * 0.98, 4.0);
    }
    return this.x;
  }

  reset(value: number = 0.0): void {
    this.x = value;
    this.coldStart = true;
  }
}
