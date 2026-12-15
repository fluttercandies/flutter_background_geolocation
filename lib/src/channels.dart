import 'package:flutter/services.dart';

/// Platform channel identifiers shared across Dart, Android, iOS, and OpenHarmony.
abstract final class BgGeoChannels {
  static const String prefix = 'com.fluttercandies/background_geolocation';
  static const String methods = '$prefix/methods';
  static const String headless = '$prefix/headless';
  static const String eventsPrefix = '$prefix/events';

  static const MethodChannel methodChannel = MethodChannel(methods);
  static const MethodChannel headlessChannel = MethodChannel(headless);

  static EventChannel eventChannel(String eventName) {
    return EventChannel('$eventsPrefix/$eventName');
  }
}

/// Supported native event stream names.
abstract final class BgGeoEventName {
  static const String location = 'location';
  static const String motionChange = 'motionchange';
  static const String activityChange = 'activitychange';
  static const String providerChange = 'providerchange';
  static const String geofence = 'geofence';
  static const String geofencesChange = 'geofenceschange';
  static const String heartbeat = 'heartbeat';
  static const String http = 'http';
  static const String schedule = 'schedule';
  static const String powerSaveChange = 'powersavechange';
  static const String connectivityChange = 'connectivitychange';
  static const String enabledChange = 'enabledchange';
  static const String notificationAction = 'notificationaction';
  static const String authorization = 'authorization';
  static const String locationFilter = 'locationfilter';
  static const String watchPosition = 'watchposition';
}
