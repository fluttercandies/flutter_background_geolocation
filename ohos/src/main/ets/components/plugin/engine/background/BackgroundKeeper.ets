import backgroundTaskManager from '@ohos.resourceschedule.backgroundTaskManager';
import wantAgent from '@ohos.app.ability.wantAgent';
import common from '@ohos.app.ability.common';
import { ConfigStore } from '../config/ConfigStore';
import { DataStore } from '../data/DataStore';

export class ScheduleRule {
  days: Array<number> = []; // 1=Sun .. 7=Sat (matches Java Calendar / iOS NSDateComponents)
  isLiteralDate: boolean = false;
  onYear: number = 0;
  onMonth: number = 0;
  onDay: number = 0;
  offYear: number = 0;
  offMonth: number = 0;
  offDay: number = 0;
  onHour: number = 0;
  onMinute: number = 0;
  offHour: number = 0;
  offMinute: number = 0;
  trackingMode: number = 1; // 1=location, 0=geofence

  static parse(raw: string): ScheduleRule | null {
    const parts = raw.trim().split(/\s+/);
    if (parts.length < 2) {
      return null;
    }
    const rule = new ScheduleRule();
    const dateRegex = /^\d{4}-\d{2}-\d{2}/;

    let timeRangeStr = parts[1];
    if (dateRegex.test(parts[0])) {
      rule.isLiteralDate = true;
      const onTokens = parts[0].split('-');
      if (onTokens.length < 3) {
        return null;
      }
      rule.onYear = parseInt(onTokens[0], 10);
      rule.onMonth = parseInt(onTokens[1], 10) - 1;
      rule.onDay = parseInt(onTokens[2], 10);
      if (dateRegex.test(parts[1])) {
        const offTokens = parts[1].split('-');
        rule.offYear = parseInt(offTokens[0], 10);
        rule.offMonth = parseInt(offTokens[1], 10) - 1;
        rule.offDay = parseInt(offTokens[2], 10);
        const startHm = onTokens.length > 3 ? onTokens[3] : '00:00';
        const endHm = offTokens.length > 3 ? offTokens[3] : '23:59';
        timeRangeStr = `${startHm}-${endHm}`;
      } else {
        rule.offYear = rule.onYear;
        rule.offMonth = rule.onMonth;
        rule.offDay = rule.onDay;
      }
    } else if (parts[0].includes('-')) {
      const range = parts[0].split('-');
      const startDay = parseInt(range[0], 10);
      const endDay = parseInt(range[1], 10);
      for (let d = startDay; d <= endDay; d++) {
        rule.days.push(d);
      }
    } else {
      const list = parts[0].split(',');
      for (let i = 0; i < list.length; i++) {
        const d = parseInt(list[i], 10);
        if (!Number.isNaN(d)) {
          rule.days.push(d);
        }
      }
    }

    const times = timeRangeStr.split('-');
    if (times.length < 2) {
      return null;
    }
    const onHm = times[0].split(':');
    const offHm = times[1].split(':');
    rule.onHour = parseInt(onHm[0], 10);
    rule.onMinute = parseInt(onHm[1], 10);
    rule.offHour = parseInt(offHm[0], 10);
    rule.offMinute = parseInt(offHm[1], 10);

    if (parts.length > 2 && parts[2].toLowerCase().includes('geofence')) {
      rule.trackingMode = 0;
    } else {
      rule.trackingMode = 1;
    }
    return rule;
  }

  isActiveAt(now: Date): boolean {
    if (this.isLiteralDate) {
      const onDate = new Date(this.onYear, this.onMonth, this.onDay, this.onHour, this.onMinute, 0, 0);
      const offDate = new Date(this.offYear, this.offMonth, this.offDay, this.offHour, this.offMinute, 0, 0);
      if (offDate.getTime() < onDate.getTime()) {
        offDate.setDate(offDate.getDate() + 1);
      }
      return now.getTime() >= onDate.getTime() && now.getTime() < offDate.getTime();
    }
    const dayOfWeek = now.getDay() + 1; // JS 0=Sun..6=Sat => 1=Sun..7=Sat
    if (!this.days.includes(dayOfWeek)) {
      return false;
    }
    const nowMin = now.getHours() * 60 + now.getMinutes();
    const onMin = this.onHour * 60 + this.onMinute;
    const offMin = this.offHour * 60 + this.offMinute;
    if (offMin >= onMin) {
      return nowMin >= onMin && nowMin < offMin;
    }
    return nowMin >= onMin || nowMin < offMin;
  }
}

export type ScheduleTransitionCallback = (shouldEnable: boolean, trackingMode: number) => void;
export type HeartbeatCallback = () => void;

/**
 * Pure @ohos.resourceschedule.backgroundTaskManager continuous & transient task manager,
 * plus HeartbeatService and Scheduler.
 */
export class BackgroundKeeper {
  private context: common.Context | null = null;
  private uiContext: common.UIAbilityContext | null = null;
  private config: ConfigStore;
  private db: DataStore;
  private continuousRunning: boolean = false;
  private taskSeq: number = 0;
  private transientTasks: Map<number, number> = new Map(); // externalTaskId -> ohos requestId

  private heartbeatTimerId: number = -1;
  private heartbeatCb: HeartbeatCallback | null = null;

  private scheduleTimerId: number = -1;
  private scheduleRules: Array<ScheduleRule> = [];
  private scheduleCb: ScheduleTransitionCallback | null = null;
  private lastScheduleActive: boolean | null = null;

  constructor(config: ConfigStore, db: DataStore) {
    this.config = config;
    this.db = db;
  }

  setContext(context: common.Context): void {
    this.context = context;
  }

  setUIAbilityContext(uiContext: common.UIAbilityContext | null): void {
    this.uiContext = uiContext;
  }

  isContinuousRunning(): boolean {
    return this.continuousRunning;
  }

  /**
   * Starts @ohos.resourceschedule.backgroundTaskManager LOCATION continuous task.
   * NOTE: OpenHarmony enforces SYSTEM_CANCEL_NOT_USE_LOCATION (8) if no locationChange
   * listener is active while holding BackgroundMode.LOCATION, so TrackingService always
   * ensures location updates are running before/alongside calling this.
   */
  async startLocationContinuousTask(bundleName: string, abilityName: string): Promise<boolean> {
    const targetCtx: common.Context | null = this.uiContext !== null ? this.uiContext : this.context;
    if (this.continuousRunning || targetCtx === null) {
      return this.continuousRunning;
    }
    try {
      const wantAgentInfo: wantAgent.WantAgentInfo = {
        wants: [
          {
            bundleName: bundleName,
            abilityName: abilityName
          }
        ],
        actionType: wantAgent.OperationType.START_ABILITY,
        requestCode: 0,
        actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
      };
      const agent = await wantAgent.getWantAgent(wantAgentInfo);
      await backgroundTaskManager.startBackgroundRunning(
        targetCtx,
        backgroundTaskManager.BackgroundMode.LOCATION,
        agent
      );
      this.continuousRunning = true;
      this.db.log(3, 'BackgroundKeeper', 'Started LOCATION continuous background task');
      return true;
    } catch (err) {
      this.db.log(2, 'BackgroundKeeper', `startBackgroundRunning failed: ${String(err)}`);
      return false;
    }
  }

  async stopLocationContinuousTask(): Promise<void> {
    const targetCtx: common.Context | null = this.uiContext !== null ? this.uiContext : this.context;
    if (!this.continuousRunning || targetCtx === null) {
      return;
    }
    try {
      await backgroundTaskManager.stopBackgroundRunning(targetCtx);
      this.db.log(3, 'BackgroundKeeper', 'Stopped LOCATION continuous background task');
    } catch (err) {
      this.db.log(2, 'BackgroundKeeper', `stopBackgroundRunning error: ${String(err)}`);
    }
    this.continuousRunning = false;
  }

  /**
   * Transient background task (equivalent to iOS beginBackgroundTask / Android WakeLock).
   */
  startBackgroundTask(reason: string = 'BGGeoTask'): number {
    this.taskSeq += 1;
    const taskId = this.taskSeq;
    try {
      const info = backgroundTaskManager.requestSuspendDelay(reason, () => {
        this.finishBackgroundTask(taskId);
      });
      this.transientTasks.set(taskId, info.requestId);
    } catch (_e) {
      // Transient task may be rejected in foreground; still return valid local taskId.
      this.transientTasks.set(taskId, -1);
    }
    return taskId;
  }

  finishBackgroundTask(taskId: number): void {
    const reqId = this.transientTasks.get(taskId);
    if (reqId === undefined) {
      return;
    }
    this.transientTasks.delete(taskId);
    if (reqId >= 0) {
      try {
        backgroundTaskManager.cancelSuspendDelay(reqId);
      } catch (_e) {
        // Already expired or cancelled.
      }
    }
  }

  // ---- Heartbeat ----

  startHeartbeat(cb: HeartbeatCallback): void {
    this.stopHeartbeat();
    const intervalSec = this.config.app.heartbeatInterval;
    if (intervalSec <= 0) {
      return;
    }
    this.heartbeatCb = cb;
    const ms = Math.max(1000, Math.floor(intervalSec * 1000));
    this.heartbeatTimerId = setInterval(() => {
      if (this.heartbeatCb) {
        this.heartbeatCb();
      }
    }, ms);
    this.db.log(4, 'BackgroundKeeper', `Heartbeat started every ${intervalSec}s`);
  }

  stopHeartbeat(): void {
    if (this.heartbeatTimerId !== -1) {
      clearInterval(this.heartbeatTimerId);
      this.heartbeatTimerId = -1;
    }
    this.heartbeatCb = null;
  }

  // ---- Scheduler ----

  startSchedule(cb: ScheduleTransitionCallback): boolean {
    const rawList = this.config.app.schedule;
    if (!rawList || rawList.length === 0) {
      return false;
    }
    this.scheduleRules = [];
    for (let i = 0; i < rawList.length; i++) {
      const parsed = ScheduleRule.parse(rawList[i]);
      if (parsed !== null) {
        this.scheduleRules.push(parsed);
      }
    }
    if (this.scheduleRules.length === 0) {
      return false;
    }
    this.scheduleCb = cb;
    this.lastScheduleActive = null;
    this.config.setSchedulerEnabled(true);
    this.evaluateScheduleNow();
    if (this.scheduleTimerId !== -1) {
      clearInterval(this.scheduleTimerId);
    }
    this.scheduleTimerId = setInterval(() => {
      this.evaluateScheduleNow();
    }, 30000);
    return true;
  }

  stopSchedule(): void {
    if (this.scheduleTimerId !== -1) {
      clearInterval(this.scheduleTimerId);
      this.scheduleTimerId = -1;
    }
    this.scheduleRules = [];
    this.scheduleCb = null;
    this.lastScheduleActive = null;
    this.config.setSchedulerEnabled(false);
  }

  private evaluateScheduleNow(): void {
    const now = new Date();
    let matchedRule: ScheduleRule | null = null;
    for (let i = 0; i < this.scheduleRules.length; i++) {
      if (this.scheduleRules[i].isActiveAt(now)) {
        matchedRule = this.scheduleRules[i];
        break;
      }
    }
    const shouldBeActive = matchedRule !== null;
    const mode = matchedRule !== null ? matchedRule.trackingMode : 1;
    if (this.lastScheduleActive !== shouldBeActive) {
      this.lastScheduleActive = shouldBeActive;
      if (this.scheduleCb) {
        this.scheduleCb(shouldBeActive, mode);
      }
    }
  }
}
