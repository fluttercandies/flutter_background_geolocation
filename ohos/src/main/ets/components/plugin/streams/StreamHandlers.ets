import {
  Any,
  BinaryMessenger,
  EventChannel,
  EventSink,
  StreamHandler
} from '@ohos/flutter_ohos';
import { EventBus, EventName } from '../engine/EventBus';

export const PLUGIN_PATH = 'com.fluttercandies/background_geolocation';

class BusStreamHandler implements StreamHandler {
  private eventName: string;
  private token: string | null = null;
  private sink: EventSink | null = null;

  constructor(eventName: string) {
    this.eventName = eventName;
  }

  onListen(_args: Any, events: EventSink): void {
    this.sink = events;
    this.token = EventBus.getInstance().on(this.eventName, (payload: Object) => {
      if (this.sink !== null) {
        this.sink.success(payload as Any);
      }
    });
  }

  onCancel(_args: Any): void {
    if (this.token !== null) {
      EventBus.getInstance().off(this.eventName, this.token);
      this.token = null;
    }
    this.sink = null;
  }
}

export class StreamHandlerRegistry {
  private channels: Array<EventChannel> = [];
  private handlers: Array<BusStreamHandler> = [];

  registerAll(messenger: BinaryMessenger): void {
    const events: Array<string> = [
      EventName.LOCATION,
      EventName.MOTIONCHANGE,
      EventName.LOCATIONFILTER,
      EventName.ACTIVITYCHANGE,
      EventName.PROVIDERCHANGE,
      EventName.GEOFENCESCHANGE,
      EventName.GEOFENCE,
      EventName.HEARTBEAT,
      EventName.HTTP,
      EventName.SCHEDULE,
      EventName.POWERSAVECHANGE,
      EventName.CONNECTIVITYCHANGE,
      EventName.ENABLEDCHANGE,
      EventName.NOTIFICATIONACTION,
      EventName.AUTHORIZATION,
      EventName.WATCH_POSITION
    ];

    for (let i = 0; i < events.length; i++) {
      const name = events[i];
      const channel = new EventChannel(messenger, `${PLUGIN_PATH}/events/${name}`);
      const handler = new BusStreamHandler(name);
      channel.setStreamHandler(handler);
      this.channels.push(channel);
      this.handlers.push(handler);
    }
  }

  unregisterAll(): void {
    for (let i = 0; i < this.handlers.length; i++) {
      this.handlers[i].onCancel(null);
    }
    this.handlers = [];
    this.channels = [];
  }
}
