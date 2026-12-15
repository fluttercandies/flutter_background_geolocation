import sensor from '@ohos.sensor';
import { ConfigStore } from '../config/ConfigStore';
import { DataStore } from '../data/DataStore';
import { EventBus, EventName } from '../EventBus';

export class ActivityReading {
  type: string = 'unknown';
  confidence: number = 100;

  constructor(type: string, confidence: number) {
    this.type = type;
    this.confidence = confidence;
  }

  toMap(): Map<string, Object> {
    const m = new Map<string, Object>();
    m.set('type', this.type);
    m.set('confidence', this.confidence);
    return m;
  }
}

export type MotionStateCallback = (isMoving: boolean) => void;

/**
 * Pure @ohos.sensor motion & activity classifier (accelerometer variance + pedometer + GPS speed fusion)
 * with stop-detection hysteresis timers (stopDetectionDelay, stopTimeout, motionTriggerDelay).
 */
export class MotionDetector {
  private config: ConfigStore;
  private db: DataStore;
  private currentActivity: ActivityReading = new ActivityReading('unknown', 100);
  private running: boolean = false;
  private motionCb: MotionStateCallback | null = null;

  private accelMagnitudes: Array<number> = [];
  private lastStepTimestamp: number = 0;
  private lastGpsSpeed: number = 0.0;
  private evalTimerId: number = -1;
  private stopTimeoutTimerId: number = -1;
  private stopDelayTimerId: number = -1;
  private motionTriggerTimerId: number = -1;

  private accelCb: ((data: sensor.AccelerometerResponse) => void) | null = null;
  private pedometerCb: ((data: sensor.PedometerDetectionResponse) => void) | null = null;

  constructor(config: ConfigStore, db: DataStore) {
    this.config = config;
    this.db = db;
  }

  getCurrentActivity(): ActivityReading {
    return this.currentActivity;
  }

  updateGpsSpeed(speedMetersPerSec: number): void {
    if (speedMetersPerSec >= 0) {
      this.lastGpsSpeed = speedMetersPerSec;
    }
  }

  start(cb: MotionStateCallback): void {
    if (this.running) {
      return;
    }
    this.motionCb = cb;
    if (this.config.activity.disableMotionActivityUpdates) {
      return;
    }
    this.running = true;

    this.accelCb = (data: sensor.AccelerometerResponse) => {
      const mag = Math.sqrt(data.x * data.x + data.y * data.y + data.z * data.z);
      this.accelMagnitudes.push(mag);
      if (this.accelMagnitudes.length > 40) {
        this.accelMagnitudes.shift();
      }
    };
    try {
      sensor.on(sensor.SensorId.ACCELEROMETER, this.accelCb, { interval: 200000000 }); // 200ms
    } catch (_e) {
      this.accelCb = null;
    }

    this.pedometerCb = (data: sensor.PedometerDetectionResponse) => {
      if (data.scalar > 0) {
        this.lastStepTimestamp = Date.now();
      }
    };
    try {
      sensor.on(sensor.SensorId.PEDOMETER_DETECTION, this.pedometerCb);
    } catch (_e) {
      this.pedometerCb = null;
    }

    const intervalMs = Math.max(2000, this.config.activity.activityRecognitionInterval);
    this.evalTimerId = setInterval(() => {
      this.classifyAndEmit();
    }, intervalMs);
  }

  stop(): void {
    this.running = false;
    this.cancelTimers();
    if (this.evalTimerId !== -1) {
      clearInterval(this.evalTimerId);
      this.evalTimerId = -1;
    }
    if (this.accelCb) {
      try {
        sensor.off(sensor.SensorId.ACCELEROMETER, this.accelCb);
      } catch (_e) {
        // Ignore
      }
      this.accelCb = null;
    }
    if (this.pedometerCb) {
      try {
        sensor.off(sensor.SensorId.PEDOMETER_DETECTION, this.pedometerCb);
      } catch (_e) {
        // Ignore
      }
      this.pedometerCb = null;
    }
    this.accelMagnitudes = [];
  }

  cancelTimers(): void {
    if (this.stopTimeoutTimerId !== -1) {
      clearTimeout(this.stopTimeoutTimerId);
      this.stopTimeoutTimerId = -1;
    }
    if (this.stopDelayTimerId !== -1) {
      clearTimeout(this.stopDelayTimerId);
      this.stopDelayTimerId = -1;
    }
    if (this.motionTriggerTimerId !== -1) {
      clearTimeout(this.motionTriggerTimerId);
      this.motionTriggerTimerId = -1;
    }
  }

  /**
   * Starts stop-timeout countdown when device appears still while in moving state.
   */
  scheduleStopTimeout(onStopConfirmed: () => void): void {
    if (this.config.activity.disableStopDetection) {
      return;
    }
    if (this.stopTimeoutTimerId !== -1) {
      return;
    }
    const timeoutMs = Math.max(0, this.config.geolocation.stopTimeout) * 60000;
    const delayMs = Math.max(0, this.config.activity.stopDetectionDelay) * 60000;
    const totalMs = Math.max(timeoutMs, delayMs);
    if (totalMs <= 0) {
      onStopConfirmed();
      return;
    }
    this.db.log(4, 'MotionDetector', `Stop-timeout armed (${totalMs}ms)`);
    this.stopTimeoutTimerId = setTimeout(() => {
      this.stopTimeoutTimerId = -1;
      onStopConfirmed();
    }, totalMs);
  }

  resetStopTimeout(): void {
    if (this.stopTimeoutTimerId !== -1) {
      clearTimeout(this.stopTimeoutTimerId);
      this.stopTimeoutTimerId = -1;
    }
  }

  isTriggerActivityAllowed(activityType: string): boolean {
    const raw = this.config.activity.triggerActivities.trim();
    if (raw.length === 0) {
      return true;
    }
    const allowed = raw.toLowerCase().split(',');
    for (let i = 0; i < allowed.length; i++) {
      if (allowed[i].trim() === activityType.toLowerCase()) {
        return true;
      }
    }
    return false;
  }

  private classifyAndEmit(): void {
    const variance = this.computeAccelVariance();
    const recentStep = (Date.now() - this.lastStepTimestamp) < 8000;
    const speed = this.lastGpsSpeed;

    let type = 'still';
    let confidence = 85;

    if (speed >= 8.0) {
      type = 'in_vehicle';
      confidence = 90;
    } else if (speed >= 4.0) {
      type = variance > 4.0 ? 'running' : 'on_bicycle';
      confidence = 82;
    } else if (recentStep || variance > 1.8) {
      type = variance > 5.0 ? 'running' : 'walking';
      confidence = recentStep ? 92 : 80;
    } else if (variance > 0.45 || speed >= 0.8) {
      type = 'on_foot';
      confidence = 75;
    } else {
      type = 'still';
      confidence = 95;
    }

    const prevType = this.currentActivity.type;
    this.currentActivity = new ActivityReading(type, confidence);
    if (prevType !== type) {
      const evt = new Map<string, Object>();
      evt.set('activity', type);
      evt.set('type', type);
      evt.set('confidence', confidence);
      EventBus.getInstance().emit(EventName.ACTIVITYCHANGE, evt);
    }

    if (confidence < this.config.activity.minimumActivityRecognitionConfidence) {
      return;
    }

    if (type === 'still') {
      if (this.config.isMoving && !this.config.activity.disableStopDetection) {
        this.scheduleStopTimeout(() => {
          if (this.motionCb) {
            this.motionCb(false);
          }
        });
      }
    } else {
      this.resetStopTimeout();
      if (!this.config.isMoving && this.isTriggerActivityAllowed(type)) {
        const triggerDelay = Math.max(0, this.config.activity.motionTriggerDelay);
        if (triggerDelay > 0) {
          if (this.motionTriggerTimerId === -1) {
            this.motionTriggerTimerId = setTimeout(() => {
              this.motionTriggerTimerId = -1;
              if (this.motionCb && this.currentActivity.type !== 'still') {
                this.motionCb(true);
              }
            }, triggerDelay);
          }
        } else if (this.motionCb) {
          this.motionCb(true);
        }
      }
    }
  }

  private computeAccelVariance(): number {
    const n = this.accelMagnitudes.length;
    if (n < 3) {
      return 0.0;
    }
    let sum = 0.0;
    for (let i = 0; i < n; i++) {
      sum += this.accelMagnitudes[i];
    }
    const mean = sum / n;
    let sq = 0.0;
    for (let i = 0; i < n; i++) {
      const d = this.accelMagnitudes[i] - mean;
      sq += d * d;
    }
    return sq / n;
  }
}
