import 'dart:async';

import 'config.dart';

/// Location authorization status codes returned across all platforms.
enum AuthorizationStatus {
  notDetermined(0),
  restricted(1),
  denied(2),
  always(3),
  whenInUse(4),
  deniedAlways(5);

  const AuthorizationStatus(this.value);
  final int value;

  static AuthorizationStatus fromValue(num? raw) {
    final int v = raw?.toInt() ?? 0;
    for (final AuthorizationStatus item in values) {
      if (item.value == v) return item;
    }
    return AuthorizationStatus.notDetermined;
  }
}

/// System location accuracy authorization level.
enum AccuracyAuthorization {
  full(0),
  reduced(1);

  const AccuracyAuthorization(this.value);
  final int value;

  static AccuracyAuthorization fromValue(num? raw) {
    return (raw?.toInt() == 1)
        ? AccuracyAuthorization.reduced
        : AccuracyAuthorization.full;
  }
}

/// Active native tracking mode.
enum TrackingMode {
  geofences(0),
  location(1);

  const TrackingMode(this.value);
  final int value;

  static TrackingMode fromValue(num? raw) {
    return (raw?.toInt() == 0) ? TrackingMode.geofences : TrackingMode.location;
  }
}

/// Coordinates payload inside a [Location].
class Coords {
  const Coords({
    required this.latitude,
    required this.longitude,
    required this.accuracy,
    this.altitude = 0.0,
    this.ellipsoidalAltitude,
    this.altitudeAccuracy = -1.0,
    this.heading = -1.0,
    this.headingAccuracy = -1.0,
    this.speed = -1.0,
    this.speedAccuracy = -1.0,
    this.floor,
  });

  final double latitude;
  final double longitude;
  final double accuracy;
  final double altitude;
  final double? ellipsoidalAltitude;
  final double altitudeAccuracy;
  final double heading;
  final double headingAccuracy;
  final double speed;
  final double speedAccuracy;
  final int? floor;

  factory Coords.fromMap(Map<String, dynamic> map) {
    return Coords(
      latitude: (map['latitude'] as num?)?.toDouble() ?? 0.0,
      longitude: (map['longitude'] as num?)?.toDouble() ?? 0.0,
      accuracy: (map['accuracy'] as num?)?.toDouble() ?? 0.0,
      altitude: (map['altitude'] as num?)?.toDouble() ?? 0.0,
      ellipsoidalAltitude: (map['ellipsoidal_altitude'] as num?)?.toDouble(),
      altitudeAccuracy: (map['altitude_accuracy'] as num?)?.toDouble() ?? -1.0,
      heading: (map['heading'] as num?)?.toDouble() ?? -1.0,
      headingAccuracy: (map['heading_accuracy'] as num?)?.toDouble() ?? -1.0,
      speed: (map['speed'] as num?)?.toDouble() ?? -1.0,
      speedAccuracy: (map['speed_accuracy'] as num?)?.toDouble() ?? -1.0,
      floor: (map['floor'] as num?)?.toInt(),
    );
  }

  Map<String, dynamic> toMap() => <String, dynamic>{
        'latitude': latitude,
        'longitude': longitude,
        'accuracy': accuracy,
        'altitude': altitude,
        if (ellipsoidalAltitude != null)
          'ellipsoidal_altitude': ellipsoidalAltitude,
        'altitude_accuracy': altitudeAccuracy,
        'heading': heading,
        'heading_accuracy': headingAccuracy,
        'speed': speed,
        'speed_accuracy': speedAccuracy,
        if (floor != null) 'floor': floor,
      };
}

/// Detected motion activity attached to a [Location].
class Activity {
  const Activity({
    required this.type,
    required this.confidence,
  });

  final String type;
  final int confidence;

  factory Activity.fromMap(Map<String, dynamic> map) {
    return Activity(
      type: (map['type'] ?? map['activity'] ?? 'unknown').toString(),
      confidence: (map['confidence'] as num?)?.toInt() ?? 100,
    );
  }

  Map<String, dynamic> toMap() => <String, dynamic>{
        'type': type,
        'confidence': confidence,
      };
}

/// Device battery snapshot attached to a [Location].
class Battery {
  const Battery({
    required this.level,
    required this.isCharging,
  });

  final double level;
  final bool isCharging;

  factory Battery.fromMap(Map<String, dynamic> map) {
    return Battery(
      level: (map['level'] as num?)?.toDouble() ?? -1.0,
      isCharging: (map['is_charging'] as bool?) ?? false,
    );
  }

  Map<String, dynamic> toMap() => <String, dynamic>{
        'level': level,
        'is_charging': isCharging,
      };
}

/// Geofence transition metadata embedded in a geofence-triggered [Location].
class GeofenceTrigger {
  const GeofenceTrigger({
    required this.identifier,
    this.action,
    this.timestamp,
    this.extras,
  });

  final String identifier;
  final String? action;
  final String? timestamp;
  final Map<String, dynamic>? extras;

  factory GeofenceTrigger.fromMap(Map<String, dynamic> map) {
    return GeofenceTrigger(
      identifier: (map['identifier'] ?? '').toString(),
      action: map['action']?.toString(),
      timestamp: map['timestamp']?.toString(),
      extras: map['extras'] is Map
          ? Map<String, dynamic>.from(map['extras'] as Map)
          : null,
    );
  }

  Map<String, dynamic> toMap() => <String, dynamic>{
        'identifier': identifier,
        if (action != null) 'action': action,
        if (timestamp != null) 'timestamp': timestamp,
        if (extras != null) 'extras': extras,
      };
}

/// Recorded location point emitted by tracking, `getCurrentPosition`, or geofences.
class Location {
  const Location({
    required this.uuid,
    required this.timestamp,
    required this.coords,
    required this.activity,
    required this.battery,
    this.age = 0,
    this.event = '',
    this.isMoving = false,
    this.odometer = 0.0,
    this.odometerError = 0.0,
    this.mock = false,
    this.sample = false,
    this.extras,
    this.geofence,
    this.raw = const <String, dynamic>{},
  });

  final String uuid;
  final String timestamp;
  final int age;
  final String event;
  final bool isMoving;
  final double odometer;
  final double odometerError;
  final bool mock;
  final bool sample;
  final Coords coords;
  final Activity activity;
  final Battery battery;
  final Map<String, dynamic>? extras;
  final GeofenceTrigger? geofence;
  final Map<String, dynamic> raw;

  factory Location.fromMap(Map<String, dynamic> map) {
    final Map<String, dynamic> coordsMap = map['coords'] is Map
        ? Map<String, dynamic>.from(map['coords'] as Map)
        : <String, dynamic>{};
    final Map<String, dynamic> activityMap = map['activity'] is Map
        ? Map<String, dynamic>.from(map['activity'] as Map)
        : <String, dynamic>{};
    final Map<String, dynamic> batteryMap = map['battery'] is Map
        ? Map<String, dynamic>.from(map['battery'] as Map)
        : <String, dynamic>{};
    return Location(
      uuid: (map['uuid'] ?? '').toString(),
      timestamp: (map['timestamp'] ?? '').toString(),
      age: (map['age'] as num?)?.toInt() ?? 0,
      event: (map['event'] ?? '').toString(),
      isMoving: (map['is_moving'] as bool?) ?? false,
      odometer: (map['odometer'] as num?)?.toDouble() ?? 0.0,
      odometerError: (map['odometer_error'] as num?)?.toDouble() ?? 0.0,
      mock: (map['mock'] as bool?) ?? false,
      sample: (map['sample'] as bool?) ?? false,
      coords: Coords.fromMap(coordsMap),
      activity: Activity.fromMap(activityMap),
      battery: Battery.fromMap(batteryMap),
      extras: map['extras'] is Map
          ? Map<String, dynamic>.from(map['extras'] as Map)
          : null,
      geofence: map['geofence'] is Map
          ? GeofenceTrigger.fromMap(
              Map<String, dynamic>.from(map['geofence'] as Map),
            )
          : null,
      raw: Map<String, dynamic>.from(map),
    );
  }

  Map<String, dynamic> toMap() => <String, dynamic>{
        'uuid': uuid,
        'timestamp': timestamp,
        'age': age,
        'event': event,
        'is_moving': isMoving,
        'odometer': odometer,
        'odometer_error': odometerError,
        'mock': mock,
        'sample': sample,
        'coords': coords.toMap(),
        'activity': activity.toMap(),
        'battery': battery.toMap(),
        if (extras != null) 'extras': extras,
        if (geofence != null) 'geofence': geofence!.toMap(),
      };

  @override
  String toString() =>
      'Location(uuid: $uuid, lat: ${coords.latitude.toStringAsFixed(6)}, '
      'lng: ${coords.longitude.toStringAsFixed(6)}, acc: ${coords.accuracy.toStringAsFixed(1)}m, '
      'moving: $isMoving, event: $event)';
}

/// Circular or polygon geofence definition.
class Geofence {
  const Geofence({
    required this.identifier,
    this.latitude,
    this.longitude,
    this.radius,
    this.vertices,
    this.notifyOnEntry = true,
    this.notifyOnExit = false,
    this.notifyOnDwell = false,
    this.loiteringDelay = 0,
    this.extras,
  });

  final String identifier;
  final double? latitude;
  final double? longitude;
  final double? radius;
  final List<List<double>>? vertices;
  final bool notifyOnEntry;
  final bool notifyOnExit;
  final bool notifyOnDwell;
  final int loiteringDelay;
  final Map<String, dynamic>? extras;

  bool get isPolygon => vertices != null && vertices!.length >= 3;

  factory Geofence.fromMap(Map<String, dynamic> map) {
    List<List<double>>? verts;
    if (map['vertices'] is List) {
      verts = (map['vertices'] as List)
          .whereType<List>()
          .where((List pair) => pair.length >= 2)
          .map(
            (List pair) => <double>[
              (pair[0] as num).toDouble(),
              (pair[1] as num).toDouble(),
            ],
          )
          .toList();
    }
    return Geofence(
      identifier: (map['identifier'] ?? '').toString(),
      latitude: (map['latitude'] as num?)?.toDouble(),
      longitude: (map['longitude'] as num?)?.toDouble(),
      radius: (map['radius'] as num?)?.toDouble(),
      vertices: (verts != null && verts.isNotEmpty) ? verts : null,
      notifyOnEntry: (map['notifyOnEntry'] as bool?) ?? false,
      notifyOnExit: (map['notifyOnExit'] as bool?) ?? false,
      notifyOnDwell: (map['notifyOnDwell'] as bool?) ?? false,
      loiteringDelay: (map['loiteringDelay'] as num?)?.toInt() ?? 0,
      extras: map['extras'] is Map
          ? Map<String, dynamic>.from(map['extras'] as Map)
          : null,
    );
  }

  Map<String, dynamic> toMap() => <String, dynamic>{
        'identifier': identifier,
        if (latitude != null) 'latitude': latitude,
        if (longitude != null) 'longitude': longitude,
        if (radius != null) 'radius': radius,
        if (vertices != null) 'vertices': vertices,
        'notifyOnEntry': notifyOnEntry,
        'notifyOnExit': notifyOnExit,
        'notifyOnDwell': notifyOnDwell,
        'loiteringDelay': loiteringDelay,
        if (extras != null) 'extras': extras,
      };
}

/// Emitted when entering, exiting, or dwelling inside a [Geofence].
class GeofenceEvent {
  const GeofenceEvent({
    required this.identifier,
    required this.action,
    required this.location,
    this.timestamp,
    this.geofence,
    this.extras,
  });

  final String identifier;
  final String action;
  final Location location;
  final String? timestamp;
  final Geofence? geofence;
  final Map<String, dynamic>? extras;

  factory GeofenceEvent.fromMap(Map<String, dynamic> map) {
    final Map<String, dynamic> locMap = map['location'] is Map
        ? Map<String, dynamic>.from(map['location'] as Map)
        : <String, dynamic>{};
    return GeofenceEvent(
      identifier: (map['identifier'] ?? '').toString(),
      action: (map['action'] ?? '').toString(),
      timestamp: map['timestamp']?.toString(),
      location: Location.fromMap(locMap),
      geofence: map['geofence'] is Map
          ? Geofence.fromMap(Map<String, dynamic>.from(map['geofence'] as Map))
          : null,
      extras: map['extras'] is Map
          ? Map<String, dynamic>.from(map['extras'] as Map)
          : null,
    );
  }

  @override
  String toString() =>
      'GeofenceEvent(identifier: $identifier, action: $action, timestamp: $timestamp)';
}

/// Emitted when the active spatial proximity window of monitored geofences changes.
class GeofencesChangeEvent {
  const GeofencesChangeEvent({
    required this.on,
    required this.off,
  });

  final List<Geofence> on;
  final List<String> off;

  factory GeofencesChangeEvent.fromMap(Map<String, dynamic> map) {
    final List<Geofence> onList = (map['on'] as List? ?? const <Object?>[])
        .whereType<Map>()
        .map((Map m) => Geofence.fromMap(Map<String, dynamic>.from(m)))
        .toList();
    final List<String> offList = (map['off'] as List? ?? const <Object?>[])
        .map((Object? e) => '$e')
        .toList();
    return GeofencesChangeEvent(on: onList, off: offList);
  }
}

/// Emitted when detected user motion activity changes.
class ActivityChangeEvent {
  const ActivityChangeEvent({
    required this.activity,
    required this.confidence,
  });

  final String activity;
  final int confidence;

  factory ActivityChangeEvent.fromMap(Map<String, dynamic> map) {
    return ActivityChangeEvent(
      activity: (map['activity'] ?? map['type'] ?? 'unknown').toString(),
      confidence: (map['confidence'] as num?)?.toInt() ?? 100,
    );
  }

  @override
  String toString() =>
      'ActivityChangeEvent(activity: $activity, confidence: $confidence)';
}

/// Emitted when location provider availability or permission status changes.
class ProviderChangeEvent {
  const ProviderChangeEvent({
    required this.enabled,
    required this.status,
    required this.gps,
    required this.network,
    required this.accuracyAuthorization,
  });

  final bool enabled;
  final AuthorizationStatus status;
  final bool gps;
  final bool network;
  final AccuracyAuthorization accuracyAuthorization;

  factory ProviderChangeEvent.fromMap(Map<String, dynamic> map) {
    return ProviderChangeEvent(
      enabled: (map['enabled'] as bool?) ?? false,
      status: AuthorizationStatus.fromValue(map['status'] as num?),
      gps: (map['gps'] as bool?) ?? false,
      network: (map['network'] as bool?) ?? false,
      accuracyAuthorization: AccuracyAuthorization.fromValue(
        map['accuracyAuthorization'] as num?,
      ),
    );
  }

  @override
  String toString() =>
      'ProviderChangeEvent(enabled: $enabled, status: ${status.name}, '
      'gps: $gps, network: $network, accuracy: ${accuracyAuthorization.name})';
}

/// Emitted after each HTTP sync attempt.
class HttpEvent {
  const HttpEvent({
    required this.success,
    required this.status,
    required this.responseText,
  });

  final bool success;
  final int status;
  final String responseText;

  factory HttpEvent.fromMap(Map<String, dynamic> map) {
    return HttpEvent(
      success: (map['success'] as bool?) ?? false,
      status: (map['status'] as num?)?.toInt() ?? 0,
      responseText: (map['responseText'] ?? '').toString(),
    );
  }

  @override
  String toString() =>
      'HttpEvent(success: $success, status: $status, len: ${responseText.length})';
}

/// Emitted periodically when `AppConfig.heartbeatInterval` is active.
class HeartbeatEvent {
  const HeartbeatEvent({required this.location});

  final Location location;

  factory HeartbeatEvent.fromMap(Map<String, dynamic> map) {
    final Map<String, dynamic> locMap = map['location'] is Map
        ? Map<String, dynamic>.from(map['location'] as Map)
        : map;
    return HeartbeatEvent(location: Location.fromMap(locMap));
  }
}

/// Emitted when network reachability changes.
class ConnectivityChangeEvent {
  const ConnectivityChangeEvent({required this.connected});

  final bool connected;

  factory ConnectivityChangeEvent.fromMap(Map<String, dynamic> map) {
    return ConnectivityChangeEvent(
      connected: (map['connected'] as bool?) ?? false,
    );
  }
}

/// Emitted after an automatic token refresh attempt.
class AuthorizationEvent {
  const AuthorizationEvent({
    required this.success,
    required this.status,
    this.response,
    this.error,
  });

  final bool success;
  final int status;
  final Map<String, dynamic>? response;
  final String? error;

  factory AuthorizationEvent.fromMap(Map<String, dynamic> map) {
    return AuthorizationEvent(
      success: (map['success'] as bool?) ?? false,
      status: (map['status'] as num?)?.toInt() ?? 0,
      response: map['response'] is Map
          ? Map<String, dynamic>.from(map['response'] as Map)
          : null,
      error: map['error']?.toString(),
    );
  }
}

/// Diagnostic event emitted when a raw location fix is rejected by the filter pipeline.
class LocationFilterEvent {
  const LocationFilterEvent({
    required this.location,
    required this.reason,
    required this.accuracy,
    required this.accuracyThreshold,
  });

  final Location location;
  final String reason;
  final double accuracy;
  final double accuracyThreshold;

  factory LocationFilterEvent.fromMap(Map<String, dynamic> map) {
    return LocationFilterEvent(
      location: Location.fromMap(
        map['location'] is Map
            ? Map<String, dynamic>.from(map['location'] as Map)
            : <String, dynamic>{},
      ),
      reason: (map['reason'] ?? '').toString(),
      accuracy: (map['accuracy'] as num?)?.toDouble() ?? 0.0,
      accuracyThreshold: (map['accuracyThreshold'] as num?)?.toDouble() ?? 0.0,
    );
  }
}

/// Snapshot of runtime engine state plus active compound configuration.
class State {
  const State({
    required this.enabled,
    required this.isMoving,
    required this.trackingMode,
    required this.schedulerEnabled,
    required this.odometer,
    required this.isFirstBoot,
    required this.geolocation,
    required this.app,
    required this.http,
    required this.authorization,
    required this.activity,
    required this.persistence,
    required this.logger,
    this.raw = const <String, dynamic>{},
  });

  final bool enabled;
  final bool isMoving;
  final TrackingMode trackingMode;
  final bool schedulerEnabled;
  final double odometer;
  final bool isFirstBoot;
  final GeoConfig geolocation;
  final AppConfig app;
  final HttpConfig http;
  final AuthorizationConfig authorization;
  final ActivityConfig activity;
  final PersistenceConfig persistence;
  final LoggerConfig logger;
  final Map<String, dynamic> raw;

  factory State.fromMap(Map<String, dynamic> map) {
    Map<String, dynamic> section(String key) => map[key] is Map
        ? Map<String, dynamic>.from(map[key] as Map)
        : map;
    return State(
      enabled: (map['enabled'] as bool?) ?? false,
      isMoving: (map['isMoving'] as bool?) ?? false,
      trackingMode: TrackingMode.fromValue(map['trackingMode'] as num?),
      schedulerEnabled: (map['schedulerEnabled'] as bool?) ?? false,
      odometer: (map['odometer'] as num?)?.toDouble() ?? 0.0,
      isFirstBoot: (map['isFirstBoot'] as bool?) ?? false,
      geolocation: GeoConfig.fromMap(section('geolocation')),
      app: AppConfig.fromMap(section('app')),
      http: HttpConfig.fromMap(section('http')),
      authorization: AuthorizationConfig.fromMap(section('authorization')),
      activity: ActivityConfig.fromMap(section('activity')),
      persistence: PersistenceConfig.fromMap(section('persistence')),
      logger: LoggerConfig.fromMap(section('logger')),
      raw: Map<String, dynamic>.from(map),
    );
  }

  @override
  String toString() =>
      'State(enabled: $enabled, isMoving: $isMoving, mode: ${trackingMode.name}, '
      'odometer: ${odometer.toStringAsFixed(1)}m)';
}

/// Hardware motion sensor capabilities reported by the native host.
class Sensors {
  const Sensors({
    required this.platform,
    required this.accelerometer,
    required this.gyroscope,
    required this.magnetometer,
    required this.significantMotion,
  });

  final String platform;
  final bool accelerometer;
  final bool gyroscope;
  final bool magnetometer;
  final bool significantMotion;

  factory Sensors.fromMap(Map<String, dynamic> map) {
    return Sensors(
      platform: (map['platform'] ?? '').toString(),
      accelerometer: (map['accelerometer'] as bool?) ?? false,
      gyroscope: (map['gyroscope'] as bool?) ?? false,
      magnetometer: (map['magnetometer'] as bool?) ?? false,
      significantMotion: (map['significant_motion'] as bool?) ?? false,
    );
  }
}

/// Basic device model and OS version info.
class DeviceInfo {
  const DeviceInfo({
    required this.model,
    required this.manufacturer,
    required this.version,
    required this.platform,
    required this.framework,
  });

  final String model;
  final String manufacturer;
  final String version;
  final String platform;
  final String framework;

  factory DeviceInfo.fromMap(Map<String, dynamic> map) {
    return DeviceInfo(
      model: (map['model'] ?? '').toString(),
      manufacturer: (map['manufacturer'] ?? '').toString(),
      version: (map['version'] ?? '').toString(),
      platform: (map['platform'] ?? '').toString(),
      framework: (map['framework'] ?? 'Flutter').toString(),
    );
  }
}

/// Request metadata returned by `DeviceSettings` helpers before opening OS settings.
class DeviceSettingsRequest {
  const DeviceSettingsRequest({
    required this.action,
    this.manufacturer = '',
    this.model = '',
    this.version = '',
    this.seen = false,
    this.lastSeenAt = 0,
  });

  final String action;
  final String manufacturer;
  final String model;
  final String version;
  final bool seen;
  final int lastSeenAt;

  factory DeviceSettingsRequest.fromMap(Map<String, dynamic> map) {
    return DeviceSettingsRequest(
      action: (map['action'] ?? '').toString(),
      manufacturer: (map['manufacturer'] ?? '').toString(),
      model: (map['model'] ?? '').toString(),
      version: (map['version'] ?? '').toString(),
      seen: (map['seen'] as bool?) ?? false,
      lastSeenAt: (map['lastSeenAt'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Query filter for native log retrieval (`Logger.getLog` / `Logger.uploadLog`).
class SqlQuery {
  const SqlQuery({
    this.start,
    this.end,
    this.limit,
    this.order = orderAsc,
  });

  static const int orderAsc = 1;
  static const int orderDesc = -1;

  final int? start;
  final int? end;
  final int? limit;
  final int order;

  Map<String, dynamic> toMap() => <String, dynamic>{
        if (start != null) 'start': start,
        if (end != null) 'end': end,
        if (limit != null) 'limit': limit,
        'order': order,
      };
}

/// Structured error thrown by geolocation requests such as `getCurrentPosition`.
class LocationError implements Exception {
  const LocationError(this.code, [this.message = '']);

  static const int unknown = 0;
  static const int permissionDenied = 1;
  static const int networkError = 2;
  static const int timeout = 408;

  final int code;
  final String message;

  @override
  String toString() => 'LocationError(code: $code, message: $message)';
}

/// Event delivered to a Dart headless background callback when the UI is terminated.
class HeadlessEvent {
  const HeadlessEvent({
    required this.name,
    required this.event,
  });

  final String name;
  final dynamic event;

  @override
  String toString() => 'HeadlessEvent(name: $name, event: $event)';
}

/// Options for `BackgroundGeolocation.getCurrentPosition`.
class CurrentPositionOptions {
  const CurrentPositionOptions({
    this.timeout = 30,
    this.maximumAge = 0,
    this.samples = 1,
    this.desiredAccuracy,
    this.persist,
    this.extras,
  });

  final int timeout;
  final int maximumAge;
  final int samples;
  final DesiredAccuracy? desiredAccuracy;
  final bool? persist;
  final Map<String, dynamic>? extras;

  Map<String, dynamic> toMap() => <String, dynamic>{
        'timeout': timeout,
        'maximumAge': maximumAge,
        'samples': samples,
        if (desiredAccuracy != null) 'desiredAccuracy': desiredAccuracy!.value,
        if (persist != null) 'persist': persist,
        if (extras != null) 'extras': extras,
      };
}

/// Options for `BackgroundGeolocation.watchPosition`.
class WatchPositionOptions {
  const WatchPositionOptions({
    this.interval = 1000,
    this.persist = false,
    this.extras,
  });

  final int interval;
  final bool persist;
  final Map<String, dynamic>? extras;

  Map<String, dynamic> toMap() => <String, dynamic>{
        'interval': interval,
        'persist': persist,
        if (extras != null) 'extras': extras,
      };
}

/// Handle returned by event listener registration APIs.
class Subscription {
  Subscription(this._cancel);

  final Future<void> Function() _cancel;
  bool _cancelled = false;

  bool get isCancelled => _cancelled;

  Future<void> cancel() async {
    if (_cancelled) return;
    _cancelled = true;
    await _cancel();
  }
}
