import 'dart:async';
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show WidgetsFlutterBinding;

import 'channels.dart';
import 'config.dart';
import 'models.dart';

typedef HeadlessTaskCallback = FutureOr<void> Function(HeadlessEvent event);

@pragma('vm:entry-point')
void _headlessDispatcher() {
  WidgetsFlutterBinding.ensureInitialized();
  BgGeoChannels.headlessChannel.setMethodCallHandler((MethodCall call) async {
    final dynamic args = call.arguments;
    if (args is! Map) return;
    final int? handleRaw = (args['callbackId'] as num?)?.toInt();
    final String name = (args['event'] ?? '').toString();
    final dynamic rawPayload = args['params'];
    if (handleRaw == null) return;
    final Function? callback = PluginUtilities.getCallbackFromHandle(
      CallbackHandle.fromRawHandle(handleRaw),
    );
    if (callback == null) return;
    final dynamic parsed = _parseHeadlessPayload(name, rawPayload);
    await (callback as HeadlessTaskCallback)(
      HeadlessEvent(name: name, event: parsed),
    );
  });
  BgGeoChannels.headlessChannel.invokeMethod<void>('initialized');
}

dynamic _parseHeadlessPayload(String name, dynamic raw) {
  final Map<String, dynamic>? map = raw is Map
      ? Map<String, dynamic>.from(raw)
      : null;
  switch (name) {
    case BgGeoEventName.location:
    case BgGeoEventName.motionChange:
      return map != null ? Location.fromMap(map) : raw;
    case BgGeoEventName.geofence:
      return map != null ? GeofenceEvent.fromMap(map) : raw;
    case BgGeoEventName.geofencesChange:
      return map != null ? GeofencesChangeEvent.fromMap(map) : raw;
    case BgGeoEventName.activityChange:
      return map != null ? ActivityChangeEvent.fromMap(map) : raw;
    case BgGeoEventName.providerChange:
      return map != null ? ProviderChangeEvent.fromMap(map) : raw;
    case BgGeoEventName.http:
      return map != null ? HttpEvent.fromMap(map) : raw;
    case BgGeoEventName.heartbeat:
      return map != null ? HeartbeatEvent.fromMap(map) : raw;
    case BgGeoEventName.connectivityChange:
      return map != null ? ConnectivityChangeEvent.fromMap(map) : raw;
    case BgGeoEventName.authorization:
      return map != null ? AuthorizationEvent.fromMap(map) : raw;
    case BgGeoEventName.locationFilter:
      return map != null ? LocationFilterEvent.fromMap(map) : raw;
    case BgGeoEventName.schedule:
      return map != null ? State.fromMap(map) : raw;
    default:
      return raw;
  }
}

/// Primary entry point for configuring, controlling, and observing
/// cross-platform background geolocation.
abstract final class BackgroundGeolocation {
  static final Map<String, Stream<dynamic>> _broadcastStreams =
      <String, Stream<dynamic>>{};
  static final List<StreamSubscription<dynamic>> _activeSubscriptions =
      <StreamSubscription<dynamic>>[];

  static Map<String, dynamic> _asMap(Object? raw) {
    if (raw is Map) {
      return raw.map((Object? k, Object? v) => MapEntry('$k', v));
    }
    return <String, dynamic>{};
  }

  static Stream<dynamic> _streamFor(String eventName) {
    return _broadcastStreams.putIfAbsent(
      eventName,
      () => BgGeoChannels.eventChannel(eventName)
          .receiveBroadcastStream()
          .asBroadcastStream(),
    );
  }

  static Subscription _listen(
    String eventName,
    void Function(dynamic raw) onData, [
    Function? onError,
  ]) {
    final StreamSubscription<dynamic> sub =
        _streamFor(eventName).listen(onData, onError: onError);
    _activeSubscriptions.add(sub);
    return Subscription(() async {
      _activeSubscriptions.remove(sub);
      await sub.cancel();
    });
  }

  // ---- Lifecycle & Configuration ----

  /// Initializes the native engine with [config] and returns its current [State].
  static Future<State> ready([Config? config]) async {
    final Object? res = await BgGeoChannels.methodChannel.invokeMethod<Object?>(
      'ready',
      config?.toMap() ?? <String, dynamic>{},
    );
    return State.fromMap(_asMap(res));
  }

  /// Resets persisted configuration to defaults and optionally applies [config].
  static Future<State> reset([Config? config]) async {
    final Object? res = await BgGeoChannels.methodChannel.invokeMethod<Object?>(
      'reset',
      config?.toMap(),
    );
    return State.fromMap(_asMap(res));
  }

  /// Applies partial runtime configuration updates.
  static Future<State> setConfig(Config config) async {
    final Object? res = await BgGeoChannels.methodChannel.invokeMethod<Object?>(
      'setConfig',
      config.toMap(),
    );
    return State.fromMap(_asMap(res));
  }

  /// Returns the current engine [State].
  static Future<State> get state async {
    final Object? res =
        await BgGeoChannels.methodChannel.invokeMethod<Object?>('getState');
    return State.fromMap(_asMap(res));
  }

  /// Starts full background location & geofence tracking.
  static Future<State> start() async {
    final Object? res =
        await BgGeoChannels.methodChannel.invokeMethod<Object?>('start');
    return State.fromMap(_asMap(res));
  }

  /// Starts low-power geofences-only monitoring mode.
  static Future<State> startGeofences() async {
    final Object? res = await BgGeoChannels.methodChannel
        .invokeMethod<Object?>('startGeofences');
    return State.fromMap(_asMap(res));
  }

  /// Stops location tracking and geofence monitoring.
  static Future<State> stop() async {
    final Object? res =
        await BgGeoChannels.methodChannel.invokeMethod<Object?>('stop');
    return State.fromMap(_asMap(res));
  }

  /// Enables automatic tracking schedules configured in `AppConfig.schedule`.
  static Future<State> startSchedule() async {
    final Object? res = await BgGeoChannels.methodChannel
        .invokeMethod<Object?>('startSchedule');
    return State.fromMap(_asMap(res));
  }

  /// Disables automatic tracking schedules.
  static Future<State> stopSchedule() async {
    final Object? res =
        await BgGeoChannels.methodChannel.invokeMethod<Object?>('stopSchedule');
    return State.fromMap(_asMap(res));
  }

  /// Manually toggles the engine between moving (`true`) and stationary (`false`).
  static Future<State> changePace(bool isMoving) async {
    final Object? res = await BgGeoChannels.methodChannel.invokeMethod<Object?>(
      'changePace',
      isMoving,
    );
    return State.fromMap(_asMap(res));
  }

  // ---- Single & Continuous Position ----

  /// Acquires the current position on demand.
  static Future<Location> getCurrentPosition([
    CurrentPositionOptions options = const CurrentPositionOptions(),
  ]) async {
    try {
      final Object? res =
          await BgGeoChannels.methodChannel.invokeMethod<Object?>(
        'getCurrentPosition',
        options.toMap(),
      );
      return Location.fromMap(_asMap(res));
    } on PlatformException catch (e) {
      final int code = int.tryParse(e.code) ?? LocationError.unknown;
      throw LocationError(code, e.message ?? e.code);
    }
  }

  /// Starts a continuous foreground position stream and returns its [Subscription].
  static Future<Subscription> watchPosition(
    void Function(Location location) onLocation, {
    WatchPositionOptions options = const WatchPositionOptions(),
    void Function(Object error)? onError,
  }) async {
    final int? watchId = await BgGeoChannels.methodChannel.invokeMethod<int>(
      'watchPosition',
      options.toMap(),
    );
    final StreamSubscription<dynamic> sub =
        _streamFor(BgGeoEventName.watchPosition).listen((dynamic raw) {
      final Map<String, dynamic> map = _asMap(raw);
      final int? id = (map['watchId'] as num?)?.toInt();
      if (watchId != null && id != null && id != watchId) return;
      final Object? locRaw = map['location'] ?? map;
      onLocation(Location.fromMap(_asMap(locRaw)));
    }, onError: onError);
    _activeSubscriptions.add(sub);
    return Subscription(() async {
      _activeSubscriptions.remove(sub);
      await sub.cancel();
      if (watchId != null) {
        await stopWatchPosition(watchId);
      }
    });
  }

  /// Stops a specific [watchId], or all active watchers if omitted.
  static Future<void> stopWatchPosition([int? watchId]) async {
    await BgGeoChannels.methodChannel
        .invokeMethod<Object?>('stopWatchPosition', watchId);
  }

  // ---- Odometer & SQLite Persistence ----

  /// Returns accumulated traveled distance in meters.
  static Future<double> get odometer async {
    final num? val =
        await BgGeoChannels.methodChannel.invokeMethod<num>('getOdometer');
    return val?.toDouble() ?? 0.0;
  }

  /// Resets the odometer to [value] meters and returns the anchor [Location].
  static Future<Location> setOdometer(double value) async {
    final Object? res = await BgGeoChannels.methodChannel
        .invokeMethod<Object?>('setOdometer', value);
    return Location.fromMap(_asMap(res));
  }

  /// Returns all queued locations currently persisted in native SQLite.
  static Future<List<Location>> get locations async {
    final List<Object?>? list = await BgGeoChannels.methodChannel
        .invokeListMethod<Object?>('getLocations');
    if (list == null) return <Location>[];
    return list.map((Object? item) => Location.fromMap(_asMap(item))).toList();
  }

  /// Returns the number of persisted location records in native SQLite.
  static Future<int> get count async {
    final int? val =
        await BgGeoChannels.methodChannel.invokeMethod<int>('getCount');
    return val ?? 0;
  }

  /// Manually inserts a location payload into the SQLite queue and returns its UUID.
  static Future<String> insertLocation(Map<String, dynamic> params) async {
    final String? uuid = await BgGeoChannels.methodChannel
        .invokeMethod<String>('insertLocation', params);
    return uuid ?? '';
  }

  /// Deletes all persisted location records from SQLite.
  static Future<bool> destroyLocations() async {
    final bool? ok = await BgGeoChannels.methodChannel
        .invokeMethod<bool>('destroyLocations');
    return ok ?? false;
  }

  /// Deletes a single persisted location by [uuid].
  static Future<bool> destroyLocation(String uuid) async {
    final bool? ok = await BgGeoChannels.methodChannel
        .invokeMethod<bool>('destroyLocation', uuid);
    return ok ?? false;
  }

  /// Forces an immediate HTTP upload of all queued locations.
  static Future<List<Location>> sync() async {
    final List<Object?>? list =
        await BgGeoChannels.methodChannel.invokeListMethod<Object?>('sync');
    if (list == null) return <Location>[];
    return list.map((Object? item) => Location.fromMap(_asMap(item))).toList();
  }

  // ---- Geofences ----

  /// Adds or updates a single circular or polygon [geofence].
  static Future<bool> addGeofence(Geofence geofence) async {
    final bool? ok = await BgGeoChannels.methodChannel
        .invokeMethod<bool>('addGeofence', geofence.toMap());
    return ok ?? false;
  }

  /// Adds or updates a batch of [geofences].
  static Future<bool> addGeofences(List<Geofence> geofences) async {
    final bool? ok = await BgGeoChannels.methodChannel.invokeMethod<bool>(
      'addGeofences',
      geofences.map((Geofence g) => g.toMap()).toList(),
    );
    return ok ?? false;
  }

  /// Removes a single geofence by [identifier].
  static Future<bool> removeGeofence(String identifier) async {
    final bool? ok = await BgGeoChannels.methodChannel
        .invokeMethod<bool>('removeGeofence', identifier);
    return ok ?? false;
  }

  /// Removes geofences matching [identifiers], or all geofences when `null`.
  static Future<bool> removeGeofences([List<String>? identifiers]) async {
    if (identifiers != null && identifiers.isEmpty) return true;
    final bool? ok = await BgGeoChannels.methodChannel
        .invokeMethod<bool>('removeGeofences', identifiers);
    return ok ?? false;
  }

  /// Lists all persisted geofences.
  static Future<List<Geofence>> get geofences async {
    final List<Object?>? list = await BgGeoChannels.methodChannel
        .invokeListMethod<Object?>('getGeofences');
    if (list == null) return <Geofence>[];
    return list.map((Object? item) => Geofence.fromMap(_asMap(item))).toList();
  }

  /// Looks up a single geofence by [identifier], or returns `null` if absent.
  static Future<Geofence?> getGeofence(String identifier) async {
    try {
      final Object? raw = await BgGeoChannels.methodChannel
          .invokeMethod<Object?>('getGeofence', identifier);
      if (raw == null) return null;
      return Geofence.fromMap(_asMap(raw));
    } on PlatformException catch (e) {
      if (e.code == '404') return null;
      rethrow;
    }
  }

  /// Returns `true` if a geofence with [identifier] exists.
  static Future<bool> geofenceExists(String identifier) async {
    final bool? ok = await BgGeoChannels.methodChannel
        .invokeMethod<bool>('geofenceExists', identifier);
    return ok ?? false;
  }

  // ---- Background Tasks, Permissions & Device Info ----

  /// Begins a short-lived OS background task and returns its handle.
  static Future<int> startBackgroundTask() async {
    final int? id = await BgGeoChannels.methodChannel
        .invokeMethod<int>('startBackgroundTask');
    return id ?? 0;
  }

  /// Finishes a background task previously started with [startBackgroundTask].
  static Future<int> stopBackgroundTask(int taskId) async {
    final int? id =
        await BgGeoChannels.methodChannel.invokeMethod<int>('finish', taskId);
    return id ?? taskId;
  }

  /// Returns current location provider & permission status.
  static Future<ProviderChangeEvent> get providerState async {
    final Object? res = await BgGeoChannels.methodChannel
        .invokeMethod<Object?>('getProviderState');
    return ProviderChangeEvent.fromMap(_asMap(res));
  }

  /// Requests location (or `'motion'`) authorization from the OS.
  static Future<AuthorizationStatus> requestPermission([
    String? selector,
  ]) async {
    final int? status = await BgGeoChannels.methodChannel
        .invokeMethod<int>('requestPermission', selector);
    return AuthorizationStatus.fromValue(status);
  }

  /// Requests temporary full location accuracy on iOS 14+.
  static Future<AccuracyAuthorization> requestTemporaryFullAccuracy(
    String purposeKey,
  ) async {
    final int? status = await BgGeoChannels.methodChannel
        .invokeMethod<int>('requestTemporaryFullAccuracy', purposeKey);
    return AccuracyAuthorization.fromValue(status);
  }

  /// Returns `true` if device power-saving / low-power mode is currently active.
  static Future<bool> isPowerSaveMode() async {
    final bool? val = await BgGeoChannels.methodChannel
        .invokeMethod<bool>('isPowerSaveMode');
    return val ?? false;
  }

  /// Returns hardware sensor availability on this device.
  static Future<Sensors> get sensors async {
    final Object? res =
        await BgGeoChannels.methodChannel.invokeMethod<Object?>('getSensors');
    return Sensors.fromMap(_asMap(res));
  }

  /// Returns OS and device model metadata.
  static Future<DeviceInfo> get deviceInfo async {
    final Object? res = await BgGeoChannels.methodChannel
        .invokeMethod<Object?>('getDeviceInfo');
    return DeviceInfo.fromMap(_asMap(res));
  }

  /// Registers a top-level Dart callback for headless background execution.
  static Future<bool> registerHeadlessTask(
    HeadlessTaskCallback callback,
  ) async {
    final CallbackHandle? dispatcherHandle =
        PluginUtilities.getCallbackHandle(_headlessDispatcher);
    final CallbackHandle? callbackHandle =
        PluginUtilities.getCallbackHandle(callback);
    if (dispatcherHandle == null || callbackHandle == null) return false;
    final bool? ok = await BgGeoChannels.methodChannel.invokeMethod<bool>(
      'registerHeadlessTask',
      <int>[dispatcherHandle.toRawHandle(), callbackHandle.toRawHandle()],
    );
    return ok ?? false;
  }

  // ---- Event Subscriptions ----

  static Subscription onLocation(
    void Function(Location location) onData, [
    void Function(Object error)? onError,
  ]) =>
      _listen(
        BgGeoEventName.location,
        (dynamic raw) => onData(Location.fromMap(_asMap(raw))),
        onError,
      );

  static Subscription onMotionChange(
    void Function(Location location) onData,
  ) =>
      _listen(
        BgGeoEventName.motionChange,
        (dynamic raw) => onData(Location.fromMap(_asMap(raw))),
      );

  static Subscription onActivityChange(
    void Function(ActivityChangeEvent event) onData,
  ) =>
      _listen(
        BgGeoEventName.activityChange,
        (dynamic raw) => onData(ActivityChangeEvent.fromMap(_asMap(raw))),
      );

  static Subscription onProviderChange(
    void Function(ProviderChangeEvent event) onData,
  ) =>
      _listen(
        BgGeoEventName.providerChange,
        (dynamic raw) => onData(ProviderChangeEvent.fromMap(_asMap(raw))),
      );

  static Subscription onGeofence(
    void Function(GeofenceEvent event) onData,
  ) =>
      _listen(
        BgGeoEventName.geofence,
        (dynamic raw) => onData(GeofenceEvent.fromMap(_asMap(raw))),
      );

  static Subscription onGeofencesChange(
    void Function(GeofencesChangeEvent event) onData,
  ) =>
      _listen(
        BgGeoEventName.geofencesChange,
        (dynamic raw) => onData(GeofencesChangeEvent.fromMap(_asMap(raw))),
      );

  static Subscription onHeartbeat(
    void Function(HeartbeatEvent event) onData,
  ) =>
      _listen(
        BgGeoEventName.heartbeat,
        (dynamic raw) => onData(HeartbeatEvent.fromMap(_asMap(raw))),
      );

  static Subscription onHttp(
    void Function(HttpEvent event) onData,
  ) =>
      _listen(
        BgGeoEventName.http,
        (dynamic raw) => onData(HttpEvent.fromMap(_asMap(raw))),
      );

  static Subscription onSchedule(
    void Function(State state) onData,
  ) =>
      _listen(
        BgGeoEventName.schedule,
        (dynamic raw) => onData(State.fromMap(_asMap(raw))),
      );

  static Subscription onPowerSaveChange(
    void Function(bool isPowerSaveMode) onData,
  ) =>
      _listen(
        BgGeoEventName.powerSaveChange,
        (dynamic raw) => onData(raw == true),
      );

  static Subscription onConnectivityChange(
    void Function(ConnectivityChangeEvent event) onData,
  ) =>
      _listen(
        BgGeoEventName.connectivityChange,
        (dynamic raw) => onData(ConnectivityChangeEvent.fromMap(_asMap(raw))),
      );

  static Subscription onEnabledChange(
    void Function(bool enabled) onData,
  ) =>
      _listen(
        BgGeoEventName.enabledChange,
        (dynamic raw) => onData(raw == true),
      );

  static Subscription onNotificationAction(
    void Function(String actionId) onData,
  ) =>
      _listen(
        BgGeoEventName.notificationAction,
        (dynamic raw) => onData('$raw'),
      );

  static Subscription onAuthorization(
    void Function(AuthorizationEvent event) onData,
  ) =>
      _listen(
        BgGeoEventName.authorization,
        (dynamic raw) => onData(AuthorizationEvent.fromMap(_asMap(raw))),
      );

  static Subscription onLocationFilter(
    void Function(LocationFilterEvent event) onData,
  ) =>
      _listen(
        BgGeoEventName.locationFilter,
        (dynamic raw) => onData(LocationFilterEvent.fromMap(_asMap(raw))),
      );

  /// Cancels all active Dart event subscriptions registered via this class.
  static Future<void> removeListeners() async {
    final List<StreamSubscription<dynamic>> copy =
        List<StreamSubscription<dynamic>>.of(_activeSubscriptions);
    _activeSubscriptions.clear();
    for (final StreamSubscription<dynamic> sub in copy) {
      await sub.cancel();
    }
  }
}
