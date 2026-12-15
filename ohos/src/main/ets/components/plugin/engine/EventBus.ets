/**
 * Lightweight internal event bus for decoupling engine subsystems and EventChannel streams.
 */
export type EventListener = (payload: Object) => void;

export class EventName {
  static readonly LOCATION: string = 'location';
  static readonly MOTIONCHANGE: string = 'motionchange';
  static readonly LOCATIONFILTER: string = 'locationfilter';
  static readonly ACTIVITYCHANGE: string = 'activitychange';
  static readonly PROVIDERCHANGE: string = 'providerchange';
  static readonly GEOFENCESCHANGE: string = 'geofenceschange';
  static readonly GEOFENCE: string = 'geofence';
  static readonly HEARTBEAT: string = 'heartbeat';
  static readonly HTTP: string = 'http';
  static readonly SCHEDULE: string = 'schedule';
  static readonly POWERSAVECHANGE: string = 'powersavechange';
  static readonly CONNECTIVITYCHANGE: string = 'connectivitychange';
  static readonly ENABLEDCHANGE: string = 'enabledchange';
  static readonly NOTIFICATIONACTION: string = 'notificationaction';
  static readonly AUTHORIZATION: string = 'authorization';
  static readonly WATCH_POSITION: string = 'watchPosition';
  static readonly BOOT: string = 'boot';
  static readonly TERMINATE: string = 'terminate';
}

class SubscriptionEntry {
  token: string;
  listener: EventListener;

  constructor(token: string, listener: EventListener) {
    this.token = token;
    this.listener = listener;
  }
}

export class EventBus {
  private static instance: EventBus | null = null;
  private listeners: Map<string, Array<SubscriptionEntry>> = new Map();
  private seq: number = 0;

  static getInstance(): EventBus {
    if (EventBus.instance === null) {
      EventBus.instance = new EventBus();
    }
    return EventBus.instance;
  }

  on(event: string, listener: EventListener): string {
    this.seq += 1;
    const token = `${event}_${this.seq}`;
    let list = this.listeners.get(event);
    if (!list) {
      list = [];
      this.listeners.set(event, list);
    }
    list.push(new SubscriptionEntry(token, listener));
    return token;
  }

  off(event: string, token: string): void {
    const list = this.listeners.get(event);
    if (!list) {
      return;
    }
    const filtered: Array<SubscriptionEntry> = [];
    for (let i = 0; i < list.length; i++) {
      if (list[i].token !== token) {
        filtered.push(list[i]);
      }
    }
    if (filtered.length === 0) {
      this.listeners.delete(event);
    } else {
      this.listeners.set(event, filtered);
    }
  }

  hasListeners(event: string): boolean {
    const list = this.listeners.get(event);
    return list !== undefined && list.length > 0;
  }

  emit(event: string, payload: Object): void {
    const list = this.listeners.get(event);
    if (!list || list.length === 0) {
      return;
    }
    const snapshot = list.slice();
    for (let i = 0; i < snapshot.length; i++) {
      try {
        snapshot[i].listener(payload);
      } catch (_e) {
        // Isolate listener failures so other subscribers still receive events.
      }
    }
  }

  clear(): void {
    this.listeners.clear();
  }
}
