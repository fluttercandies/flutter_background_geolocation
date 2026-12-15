import common from '@ohos.app.ability.common';
import {
  Any,
  ApplicationInfoLoader,
  DartCallback,
  FlutterCallbackInformation,
  FlutterEngine,
  JSONMethodCodec,
  MethodCall,
  MethodCallHandler,
  MethodChannel,
  MethodResult
} from '@ohos/flutter_ohos';
import { BGGeoEngine } from './engine/BGGeoEngine';
import { EventBus, EventName } from './engine/EventBus';
import { PLUGIN_PATH } from './streams/StreamHandlers';

class QueuedHeadlessEvent {
  name: string;
  params: Object;

  constructor(name: string, params: Object) {
    this.name = name;
    this.params = params;
  }
}

/**
 * OpenHarmony Headless Dart Isolate runner using verified @ohos/flutter_ohos APIs:
 * FlutterEngine + DartExecutor + FlutterCallbackInformation.
 * Manages headless background execution lifecycle with stale-engine guard.
 */
export class HeadlessTask implements MethodCallHandler {
  private static instance: HeadlessTask | null = null;

  private context: common.Context | null = null;
  private backgroundEngine: FlutterEngine | null = null;
  private dispatchChannel: MethodChannel | null = null;
  private initialized: boolean = false;
  private mainAbilityAttached: boolean = false;
  private registrationCallbackId: string = '';
  private clientCallbackId: string = '';
  private unresolvedRegId: string = '';
  private queue: Array<QueuedHeadlessEvent> = [];
  private busTokens: Map<string, string> = new Map();

  static getInstance(): HeadlessTask {
    if (HeadlessTask.instance === null) {
      HeadlessTask.instance = new HeadlessTask();
    }
    return HeadlessTask.instance;
  }

  setContext(context: common.Context): void {
    this.context = context;
    this.attachEventListeners();
  }

  setMainAbilityAttached(attached: boolean): void {
    this.mainAbilityAttached = attached;
    if (attached) {
      this.destroyBackgroundIsolate();
    }
  }

  async register(callbacks: Array<Object>): Promise<boolean> {
    if (callbacks.length < 2) {
      return false;
    }
    this.registrationCallbackId = String(callbacks[0]);
    this.clientCallbackId = String(callbacks[1]);
    this.unresolvedRegId = '';
    await BGGeoEngine.getInstance().config.saveHeadlessCallbacks(
      this.registrationCallbackId,
      this.clientCallbackId
    );
    return true;
  }

  destroyBackgroundIsolate(): void {
    if (this.backgroundEngine !== null) {
      try {
        this.backgroundEngine.destroy();
      } catch (_e) {
        // Ignore
      }
      this.backgroundEngine = null;
    }
    this.initialized = false;
    this.dispatchChannel = null;
  }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    if (call.method === 'initialized') {
      if (this.backgroundEngine === null) {
        result.success(null);
        return;
      }
      this.initialized = true;
      this.flushQueue();
      result.success(true);
    } else {
      result.notImplemented();
    }
  }

  private attachEventListeners(): void {
    if (this.busTokens.size > 0) {
      return;
    }
    const headlessEvents: Array<string> = [
      EventName.LOCATION,
      EventName.MOTIONCHANGE,
      EventName.HTTP,
      EventName.PROVIDERCHANGE,
      EventName.ACTIVITYCHANGE,
      EventName.LOCATIONFILTER,
      EventName.SCHEDULE,
      EventName.GEOFENCE,
      EventName.GEOFENCESCHANGE,
      EventName.HEARTBEAT,
      EventName.CONNECTIVITYCHANGE,
      EventName.POWERSAVECHANGE,
      EventName.ENABLEDCHANGE,
      EventName.AUTHORIZATION
    ];
    for (let i = 0; i < headlessEvents.length; i++) {
      const evtName = headlessEvents[i];
      const token = EventBus.getInstance().on(evtName, (payload: Object) => {
        this.onEngineEvent(evtName, payload);
      });
      this.busTokens.set(evtName, token);
    }
  }

  private onEngineEvent(eventName: string, payload: Object): void {
    const engine = BGGeoEngine.getInstance();
    if (this.mainAbilityAttached || !engine.config.app.enableHeadless) {
      return;
    }
    this.queue.push(new QueuedHeadlessEvent(eventName, payload));
    this.dispatch().catch(() => {});
  }

  private async dispatch(): Promise<void> {
    if (this.registrationCallbackId.length === 0 || this.clientCallbackId.length === 0) {
      const saved = await BGGeoEngine.getInstance().config.loadHeadlessCallbacks();
      this.registrationCallbackId = saved[0];
      this.clientCallbackId = saved[1];
    }
    if (this.registrationCallbackId.length === 0 || this.clientCallbackId.length === 0) {
      this.queue = [];
      return;
    }
    if (this.registrationCallbackId === this.unresolvedRegId) {
      this.queue = [];
      return;
    }
    if (this.backgroundEngine === null) {
      this.initialized = false;
      this.startBackgroundIsolate();
      if (this.backgroundEngine === null) {
        return;
      }
    }
    if (!this.initialized) {
      return;
    }
    this.flushQueue();
  }

  private startBackgroundIsolate(): void {
    if (!this.context || this.backgroundEngine !== null) {
      return;
    }
    try {
      const appInfo = ApplicationInfoLoader.load(this.context);
      const bundlePath = appInfo.flutterAssetsDir;
      if (!bundlePath) {
        return;
      }
      const engine = new FlutterEngine(this.context, null, null, null);
      this.backgroundEngine = engine;
      const executor = engine.dartExecutor;
      this.dispatchChannel = new MethodChannel(executor, `${PLUGIN_PATH}/headless`, JSONMethodCodec.INSTANCE);
      this.dispatchChannel.setMethodCallHandler(this);

      let cbInfo: FlutterCallbackInformation | null = null;
      try {
        cbInfo = FlutterCallbackInformation.lookupCallbackInformationBigInt(BigInt(this.registrationCallbackId));
      } catch (_e) {
        cbInfo = FlutterCallbackInformation.lookupCallbackInformation(Number(this.registrationCallbackId));
      }
      if (cbInfo === null) {
        this.unresolvedRegId = this.registrationCallbackId;
        this.destroyBackgroundIsolate();
        this.queue = [];
        return;
      }
      const dartCallback = new DartCallback(this.context.resourceManager, bundlePath, cbInfo);
      executor.executeDartCallback(dartCallback);
    } catch (_e) {
      this.destroyBackgroundIsolate();
    }
  }

  private flushQueue(): void {
    if (!this.dispatchChannel || !this.initialized) {
      return;
    }
    const pending = this.queue.slice();
    this.queue = [];
    for (let i = 0; i < pending.length; i++) {
      const item = pending[i];
      const payload = new Map<string, Object>();
      payload.set('callbackId', Number(this.clientCallbackId));
      payload.set('event', item.name);
      payload.set('params', item.params);
      this.dispatchChannel.invokeMethod('', payload as Any);
    }
  }
}
