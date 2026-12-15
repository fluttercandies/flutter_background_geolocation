/// Desired location accuracy presets.
enum DesiredAccuracy {
  navigation(-2),
  high(-1),
  medium(10),
  low(100),
  veryLow(1000),
  lowest(3000);

  const DesiredAccuracy(this.value);
  final int value;

  static DesiredAccuracy fromValue(num? raw) {
    final int v = raw?.toInt() ?? -1;
    for (final DesiredAccuracy item in values) {
      if (item.value == v) return item;
    }
    return DesiredAccuracy.high;
  }
}

/// SQLite persistence mode for locations and geofence events.
enum PersistMode {
  none(0),
  location(1),
  geofence(-1),
  all(2);

  const PersistMode(this.value);
  final int value;

  static PersistMode fromValue(num? raw) {
    final int v = raw?.toInt() ?? 2;
    for (final PersistMode item in values) {
      if (item.value == v) return item;
    }
    return PersistMode.all;
  }
}

/// Internal native logger verbosity level.
enum LogLevel {
  off(0),
  error(1),
  warning(2),
  info(3),
  debug(4),
  verbose(5);

  const LogLevel(this.value);
  final int value;

  static LogLevel fromValue(num? raw) {
    final int v = raw?.toInt() ?? 3;
    for (final LogLevel item in values) {
      if (item.value == v) return item;
    }
    return LogLevel.info;
  }
}

/// HTTP upload method.
enum HttpMethod {
  post('POST'),
  put('PUT');

  const HttpMethod(this.value);
  final String value;

  static HttpMethod fromValue(String? raw) {
    return (raw?.toUpperCase() == 'PUT') ? HttpMethod.put : HttpMethod.post;
  }
}

/// iOS CoreLocation activity hint.
enum ActivityType {
  other(1),
  automotiveNavigation(2),
  fitness(3),
  otherNavigation(4),
  airborne(5);

  const ActivityType(this.value);
  final int value;

  static ActivityType fromValue(num? raw) {
    final int v = raw?.toInt() ?? 1;
    for (final ActivityType item in values) {
      if (item.value == v) return item;
    }
    return ActivityType.other;
  }
}

/// Filtering strictness policy for location & odometer pipelines.
enum LocationFilterPolicy {
  passThrough(0),
  adjust(1),
  conservative(2);

  const LocationFilterPolicy(this.value);
  final int value;

  static LocationFilterPolicy fromValue(num? raw) {
    final int v = raw?.toInt() ?? 1;
    for (final LocationFilterPolicy item in values) {
      if (item.value == v) return item;
    }
    return LocationFilterPolicy.adjust;
  }
}

/// Adaptive 1D Kalman smoothing profile.
enum KalmanProfile {
  defaultProfile(0),
  aggressive(1),
  conservative(2);

  const KalmanProfile(this.value);
  final int value;

  static KalmanProfile fromValue(num? raw) {
    final int v = raw?.toInt() ?? 0;
    for (final KalmanProfile item in values) {
      if (item.value == v) return item;
    }
    return KalmanProfile.defaultProfile;
  }
}

/// Android foreground service notification priority.
enum NotificationPriority {
  defaultPriority(0),
  high(1),
  low(-1),
  max(2),
  min(-2);

  const NotificationPriority(this.value);
  final int value;

  static NotificationPriority fromValue(num? raw) {
    final int v = raw?.toInt() ?? 0;
    for (final NotificationPriority item in values) {
      if (item.value == v) return item;
    }
    return NotificationPriority.defaultPriority;
  }
}

/// Authorization request level for location permissions.
enum LocationAuthorizationRequest {
  always('Always'),
  whenInUse('WhenInUse'),
  any('Any');

  const LocationAuthorizationRequest(this.value);
  final String value;

  static LocationAuthorizationRequest fromValue(String? raw) {
    for (final LocationAuthorizationRequest item in values) {
      if (item.value.toLowerCase() == raw?.toLowerCase()) return item;
    }
    return LocationAuthorizationRequest.always;
  }
}

/// Custom rationale copy shown when requesting background location permission.
class PermissionRationale {
  const PermissionRationale({
    this.title,
    this.message,
    this.positiveAction,
    this.negativeAction,
  });

  final String? title;
  final String? message;
  final String? positiveAction;
  final String? negativeAction;

  factory PermissionRationale.fromMap(Map<String, dynamic> map) {
    return PermissionRationale(
      title: map['title'] as String?,
      message: map['message'] as String?,
      positiveAction: map['positiveAction'] as String?,
      negativeAction: map['negativeAction'] as String?,
    );
  }

  Map<String, dynamic> toMap() {
    final Map<String, dynamic> out = <String, dynamic>{};
    if (title != null) out['title'] = title;
    if (message != null) out['message'] = message;
    if (positiveAction != null) out['positiveAction'] = positiveAction;
    if (negativeAction != null) out['negativeAction'] = negativeAction;
    return out;
  }
}

/// Location filtering and Kalman smoothing configuration.
class LocationFilterConfig {
  const LocationFilterConfig({
    this.policy,
    this.odometerPolicy,
    this.useKalman,
    this.odometerUseKalmanFilter,
    this.kalmanProfile,
    this.rollingWindow,
    this.burstWindow,
    this.maxBurstDistance,
    this.trackingAccuracyThreshold,
    this.odometerAccuracyThreshold,
    this.maxImpliedSpeed,
  });

  final LocationFilterPolicy? policy;
  final LocationFilterPolicy? odometerPolicy;
  final bool? useKalman;
  final bool? odometerUseKalmanFilter;
  final KalmanProfile? kalmanProfile;
  final int? rollingWindow;
  final double? burstWindow;
  final double? maxBurstDistance;
  final double? trackingAccuracyThreshold;
  final double? odometerAccuracyThreshold;
  final double? maxImpliedSpeed;

  factory LocationFilterConfig.fromMap(Map<String, dynamic> map) {
    return LocationFilterConfig(
      policy: map['policy'] != null
          ? LocationFilterPolicy.fromValue(map['policy'] as num?)
          : null,
      odometerPolicy: map['odometerPolicy'] != null
          ? LocationFilterPolicy.fromValue(map['odometerPolicy'] as num?)
          : null,
      useKalman: map['useKalman'] as bool?,
      odometerUseKalmanFilter: map['odometerUseKalmanFilter'] as bool?,
      kalmanProfile: map['kalmanProfile'] != null
          ? KalmanProfile.fromValue(map['kalmanProfile'] as num?)
          : null,
      rollingWindow: (map['rollingWindow'] as num?)?.toInt(),
      burstWindow: (map['burstWindow'] as num?)?.toDouble(),
      maxBurstDistance: (map['maxBurstDistance'] as num?)?.toDouble(),
      trackingAccuracyThreshold:
          (map['trackingAccuracyThreshold'] as num?)?.toDouble(),
      odometerAccuracyThreshold:
          (map['odometerAccuracyThreshold'] as num?)?.toDouble(),
      maxImpliedSpeed: (map['maxImpliedSpeed'] as num?)?.toDouble(),
    );
  }

  Map<String, dynamic> toMap() {
    final Map<String, dynamic> out = <String, dynamic>{};
    if (policy != null) out['policy'] = policy!.value;
    if (odometerPolicy != null) out['odometerPolicy'] = odometerPolicy!.value;
    if (useKalman != null) out['useKalman'] = useKalman;
    if (odometerUseKalmanFilter != null) {
      out['odometerUseKalmanFilter'] = odometerUseKalmanFilter;
    }
    if (kalmanProfile != null) out['kalmanProfile'] = kalmanProfile!.value;
    if (rollingWindow != null) out['rollingWindow'] = rollingWindow;
    if (burstWindow != null) out['burstWindow'] = burstWindow;
    if (maxBurstDistance != null) out['maxBurstDistance'] = maxBurstDistance;
    if (trackingAccuracyThreshold != null) {
      out['trackingAccuracyThreshold'] = trackingAccuracyThreshold;
    }
    if (odometerAccuracyThreshold != null) {
      out['odometerAccuracyThreshold'] = odometerAccuracyThreshold;
    }
    if (maxImpliedSpeed != null) out['maxImpliedSpeed'] = maxImpliedSpeed;
    return out;
  }
}

/// Core geolocation, distance filter, stationary radius, and geofence settings.
class GeoConfig {
  const GeoConfig({
    this.desiredAccuracy,
    this.distanceFilter,
    this.stationaryRadius,
    this.locationUpdateInterval,
    this.fastestLocationUpdateInterval,
    this.deferTime,
    this.locationTimeout,
    this.disableElasticity,
    this.elasticityMultiplier,
    this.allowIdenticalLocations,
    this.useSignificantChangesOnly,
    this.locationAuthorizationRequest,
    this.backgroundPermissionRationale,
    this.stopTimeout,
    this.stopAfterElapsedMinutes,
    this.geofenceProximityRadius,
    this.geofenceInitialTriggerEntry,
    this.geofenceModeHighAccuracy,
    this.pausesLocationUpdatesAutomatically,
    this.showsBackgroundLocationIndicator,
    this.activityType,
    this.filter,
  });

  final DesiredAccuracy? desiredAccuracy;
  final double? distanceFilter;
  final double? stationaryRadius;
  final int? locationUpdateInterval;
  final int? fastestLocationUpdateInterval;
  final int? deferTime;
  final int? locationTimeout;
  final bool? disableElasticity;
  final double? elasticityMultiplier;
  final bool? allowIdenticalLocations;
  final bool? useSignificantChangesOnly;
  final LocationAuthorizationRequest? locationAuthorizationRequest;
  final PermissionRationale? backgroundPermissionRationale;
  final int? stopTimeout;
  final int? stopAfterElapsedMinutes;
  final double? geofenceProximityRadius;
  final bool? geofenceInitialTriggerEntry;
  final bool? geofenceModeHighAccuracy;
  final bool? pausesLocationUpdatesAutomatically;
  final bool? showsBackgroundLocationIndicator;
  final ActivityType? activityType;
  final LocationFilterConfig? filter;

  factory GeoConfig.fromMap(Map<String, dynamic> map) {
    return GeoConfig(
      desiredAccuracy: map['desiredAccuracy'] != null
          ? DesiredAccuracy.fromValue(map['desiredAccuracy'] as num?)
          : null,
      distanceFilter: (map['distanceFilter'] as num?)?.toDouble(),
      stationaryRadius: (map['stationaryRadius'] as num?)?.toDouble(),
      locationUpdateInterval: (map['locationUpdateInterval'] as num?)?.toInt(),
      fastestLocationUpdateInterval:
          (map['fastestLocationUpdateInterval'] as num?)?.toInt(),
      deferTime: (map['deferTime'] as num?)?.toInt(),
      locationTimeout: (map['locationTimeout'] as num?)?.toInt(),
      disableElasticity: map['disableElasticity'] as bool?,
      elasticityMultiplier: (map['elasticityMultiplier'] as num?)?.toDouble(),
      allowIdenticalLocations: map['allowIdenticalLocations'] as bool?,
      useSignificantChangesOnly: map['useSignificantChangesOnly'] as bool?,
      locationAuthorizationRequest: map['locationAuthorizationRequest'] is String
          ? LocationAuthorizationRequest.fromValue(
              map['locationAuthorizationRequest'] as String?,
            )
          : null,
      backgroundPermissionRationale: map['backgroundPermissionRationale'] is Map
          ? PermissionRationale.fromMap(
              Map<String, dynamic>.from(
                map['backgroundPermissionRationale'] as Map,
              ),
            )
          : null,
      stopTimeout: (map['stopTimeout'] as num?)?.toInt(),
      stopAfterElapsedMinutes:
          (map['stopAfterElapsedMinutes'] as num?)?.toInt(),
      geofenceProximityRadius:
          (map['geofenceProximityRadius'] as num?)?.toDouble(),
      geofenceInitialTriggerEntry: map['geofenceInitialTriggerEntry'] as bool?,
      geofenceModeHighAccuracy: map['geofenceModeHighAccuracy'] as bool?,
      pausesLocationUpdatesAutomatically:
          map['pausesLocationUpdatesAutomatically'] as bool?,
      showsBackgroundLocationIndicator:
          map['showsBackgroundLocationIndicator'] as bool?,
      activityType: map['activityType'] != null
          ? ActivityType.fromValue(map['activityType'] as num?)
          : null,
      filter: map['filter'] is Map
          ? LocationFilterConfig.fromMap(
              Map<String, dynamic>.from(map['filter'] as Map),
            )
          : null,
    );
  }

  Map<String, dynamic> toMap() {
    final Map<String, dynamic> out = <String, dynamic>{};
    if (desiredAccuracy != null) {
      out['desiredAccuracy'] = desiredAccuracy!.value;
    }
    if (distanceFilter != null) out['distanceFilter'] = distanceFilter;
    if (stationaryRadius != null) out['stationaryRadius'] = stationaryRadius;
    if (locationUpdateInterval != null) {
      out['locationUpdateInterval'] = locationUpdateInterval;
    }
    if (fastestLocationUpdateInterval != null) {
      out['fastestLocationUpdateInterval'] = fastestLocationUpdateInterval;
    }
    if (deferTime != null) out['deferTime'] = deferTime;
    if (locationTimeout != null) out['locationTimeout'] = locationTimeout;
    if (disableElasticity != null) out['disableElasticity'] = disableElasticity;
    if (elasticityMultiplier != null) {
      out['elasticityMultiplier'] = elasticityMultiplier;
    }
    if (allowIdenticalLocations != null) {
      out['allowIdenticalLocations'] = allowIdenticalLocations;
    }
    if (useSignificantChangesOnly != null) {
      out['useSignificantChangesOnly'] = useSignificantChangesOnly;
    }
    if (locationAuthorizationRequest != null) {
      out['locationAuthorizationRequest'] = locationAuthorizationRequest!.value;
    }
    if (backgroundPermissionRationale != null) {
      out['backgroundPermissionRationale'] =
          backgroundPermissionRationale!.toMap();
    }
    if (stopTimeout != null) out['stopTimeout'] = stopTimeout;
    if (stopAfterElapsedMinutes != null) {
      out['stopAfterElapsedMinutes'] = stopAfterElapsedMinutes;
    }
    if (geofenceProximityRadius != null) {
      out['geofenceProximityRadius'] = geofenceProximityRadius;
    }
    if (geofenceInitialTriggerEntry != null) {
      out['geofenceInitialTriggerEntry'] = geofenceInitialTriggerEntry;
    }
    if (geofenceModeHighAccuracy != null) {
      out['geofenceModeHighAccuracy'] = geofenceModeHighAccuracy;
    }
    if (pausesLocationUpdatesAutomatically != null) {
      out['pausesLocationUpdatesAutomatically'] =
          pausesLocationUpdatesAutomatically;
    }
    if (showsBackgroundLocationIndicator != null) {
      out['showsBackgroundLocationIndicator'] =
          showsBackgroundLocationIndicator;
    }
    if (activityType != null) out['activityType'] = activityType!.value;
    if (filter != null) out['filter'] = filter!.toMap();
    return out;
  }
}

/// Foreground notification appearance for Android / OpenHarmony background tracking.
class NotificationConfig {
  const NotificationConfig({
    this.title,
    this.text,
    this.color,
    this.channelName,
    this.channelId,
    this.smallIcon,
    this.largeIcon,
    this.priority,
    this.sticky,
    this.actions,
  });

  final String? title;
  final String? text;
  final String? color;
  final String? channelName;
  final String? channelId;
  final String? smallIcon;
  final String? largeIcon;
  final NotificationPriority? priority;
  final bool? sticky;
  final List<String>? actions;

  factory NotificationConfig.fromMap(Map<String, dynamic> map) {
    return NotificationConfig(
      title: map['title'] as String?,
      text: map['text'] as String?,
      color: map['color'] as String?,
      channelName: map['channelName'] as String?,
      channelId: map['channelId'] as String?,
      smallIcon: map['smallIcon'] as String?,
      largeIcon: map['largeIcon'] as String?,
      priority: map['priority'] != null
          ? NotificationPriority.fromValue(map['priority'] as num?)
          : null,
      sticky: map['sticky'] as bool?,
      actions: (map['actions'] as List?)?.map((Object? e) => '$e').toList(),
    );
  }

  Map<String, dynamic> toMap() {
    final Map<String, dynamic> out = <String, dynamic>{};
    if (title != null) out['title'] = title;
    if (text != null) out['text'] = text;
    if (color != null) out['color'] = color;
    if (channelName != null) out['channelName'] = channelName;
    if (channelId != null) out['channelId'] = channelId;
    if (smallIcon != null) out['smallIcon'] = smallIcon;
    if (largeIcon != null) out['largeIcon'] = largeIcon;
    if (priority != null) out['priority'] = priority!.value;
    if (sticky != null) out['sticky'] = sticky;
    if (actions != null) out['actions'] = actions;
    return out;
  }
}

/// Application lifecycle, background survival, heartbeat, and schedule settings.
class AppConfig {
  const AppConfig({
    this.stopOnTerminate,
    this.startOnBoot,
    this.enableHeadless,
    this.heartbeatInterval,
    this.preventSuspend,
    this.schedule,
    this.notification,
  });

  final bool? stopOnTerminate;
  final bool? startOnBoot;
  final bool? enableHeadless;
  final int? heartbeatInterval;
  final bool? preventSuspend;
  final List<String>? schedule;
  final NotificationConfig? notification;

  factory AppConfig.fromMap(Map<String, dynamic> map) {
    return AppConfig(
      stopOnTerminate: map['stopOnTerminate'] as bool?,
      startOnBoot: map['startOnBoot'] as bool?,
      enableHeadless: map['enableHeadless'] as bool?,
      heartbeatInterval: (map['heartbeatInterval'] as num?)?.toInt(),
      preventSuspend: map['preventSuspend'] as bool?,
      schedule: (map['schedule'] as List?)?.map((Object? e) => '$e').toList(),
      notification: map['notification'] is Map
          ? NotificationConfig.fromMap(
              Map<String, dynamic>.from(map['notification'] as Map),
            )
          : null,
    );
  }

  Map<String, dynamic> toMap() {
    final Map<String, dynamic> out = <String, dynamic>{};
    if (stopOnTerminate != null) out['stopOnTerminate'] = stopOnTerminate;
    if (startOnBoot != null) out['startOnBoot'] = startOnBoot;
    if (enableHeadless != null) out['enableHeadless'] = enableHeadless;
    if (heartbeatInterval != null) out['heartbeatInterval'] = heartbeatInterval;
    if (preventSuspend != null) out['preventSuspend'] = preventSuspend;
    if (schedule != null) out['schedule'] = schedule;
    if (notification != null) out['notification'] = notification!.toMap();
    return out;
  }
}

/// JWT / SAS token authorization and automatic 401/403 refresh settings.
class AuthorizationConfig {
  const AuthorizationConfig({
    this.strategy = 'JWT',
    this.accessToken,
    this.refreshToken,
    this.refreshUrl,
    this.expires,
    this.refreshPayload,
    this.refreshHeaders,
  });

  final String strategy;
  final String? accessToken;
  final String? refreshToken;
  final String? refreshUrl;
  final int? expires;
  final Map<String, dynamic>? refreshPayload;
  final Map<String, String>? refreshHeaders;

  factory AuthorizationConfig.fromMap(Map<String, dynamic> map) {
    return AuthorizationConfig(
      strategy: (map['strategy'] as String?) ?? 'JWT',
      accessToken: map['accessToken'] as String?,
      refreshToken: map['refreshToken'] as String?,
      refreshUrl: map['refreshUrl'] as String?,
      expires: (map['expires'] as num?)?.toInt(),
      refreshPayload: map['refreshPayload'] is Map
          ? Map<String, dynamic>.from(map['refreshPayload'] as Map)
          : null,
      refreshHeaders: map['refreshHeaders'] is Map
          ? (map['refreshHeaders'] as Map).map(
              (Object? k, Object? v) => MapEntry('$k', '$v'),
            )
          : null,
    );
  }

  Map<String, dynamic> toMap() {
    final Map<String, dynamic> out = <String, dynamic>{'strategy': strategy};
    if (accessToken != null) out['accessToken'] = accessToken;
    if (refreshToken != null) out['refreshToken'] = refreshToken;
    if (refreshUrl != null) out['refreshUrl'] = refreshUrl;
    if (expires != null) out['expires'] = expires;
    if (refreshPayload != null) out['refreshPayload'] = refreshPayload;
    if (refreshHeaders != null) out['refreshHeaders'] = refreshHeaders;
    return out;
  }
}

/// Offline-first HTTP sync configuration.
class HttpConfig {
  const HttpConfig({
    this.url,
    this.method,
    this.autoSync,
    this.autoSyncThreshold,
    this.batchSync,
    this.maxBatchSize,
    this.rootProperty,
    this.timeout,
    this.disableAutoSyncOnCellular,
    this.headers,
    this.params,
  });

  final String? url;
  final HttpMethod? method;
  final bool? autoSync;
  final int? autoSyncThreshold;
  final bool? batchSync;
  final int? maxBatchSize;
  final String? rootProperty;
  final int? timeout;
  final bool? disableAutoSyncOnCellular;
  final Map<String, dynamic>? headers;
  final Map<String, dynamic>? params;

  factory HttpConfig.fromMap(Map<String, dynamic> map) {
    return HttpConfig(
      url: map['url'] as String?,
      method: map['method'] is String
          ? HttpMethod.fromValue(map['method'] as String?)
          : null,
      autoSync: map['autoSync'] as bool?,
      autoSyncThreshold: (map['autoSyncThreshold'] as num?)?.toInt(),
      batchSync: map['batchSync'] as bool?,
      maxBatchSize: (map['maxBatchSize'] as num?)?.toInt(),
      rootProperty:
          (map['rootProperty'] ?? map['httpRootProperty']) as String?,
      timeout: ((map['timeout'] ?? map['httpTimeout']) as num?)?.toInt(),
      disableAutoSyncOnCellular: map['disableAutoSyncOnCellular'] as bool?,
      headers: map['headers'] is Map
          ? Map<String, dynamic>.from(map['headers'] as Map)
          : null,
      params: map['params'] is Map
          ? Map<String, dynamic>.from(map['params'] as Map)
          : null,
    );
  }

  Map<String, dynamic> toMap() {
    final Map<String, dynamic> out = <String, dynamic>{};
    if (url != null) out['url'] = url;
    if (method != null) out['method'] = method!.value;
    if (autoSync != null) out['autoSync'] = autoSync;
    if (autoSyncThreshold != null) {
      out['autoSyncThreshold'] = autoSyncThreshold;
    }
    if (batchSync != null) out['batchSync'] = batchSync;
    if (maxBatchSize != null) out['maxBatchSize'] = maxBatchSize;
    if (rootProperty != null) {
      out['rootProperty'] = rootProperty;
      out['httpRootProperty'] = rootProperty;
    }
    if (timeout != null) {
      out['timeout'] = timeout;
      out['httpTimeout'] = timeout;
    }
    if (disableAutoSyncOnCellular != null) {
      out['disableAutoSyncOnCellular'] = disableAutoSyncOnCellular;
    }
    if (headers != null) out['headers'] = headers;
    if (params != null) out['params'] = params;
    return out;
  }
}

/// Motion / activity recognition and stop-detection settings.
class ActivityConfig {
  const ActivityConfig({
    this.activityRecognitionInterval,
    this.minimumActivityRecognitionConfidence,
    this.disableStopDetection,
    this.stopDetectionDelay,
    this.disableMotionActivityUpdates,
    this.stopOnStationary,
    this.motionTriggerDelay,
    this.triggerActivities,
  });

  final int? activityRecognitionInterval;
  final int? minimumActivityRecognitionConfidence;
  final bool? disableStopDetection;
  final int? stopDetectionDelay;
  final bool? disableMotionActivityUpdates;
  final bool? stopOnStationary;
  final int? motionTriggerDelay;
  final String? triggerActivities;

  factory ActivityConfig.fromMap(Map<String, dynamic> map) {
    return ActivityConfig(
      activityRecognitionInterval:
          (map['activityRecognitionInterval'] as num?)?.toInt(),
      minimumActivityRecognitionConfidence:
          (map['minimumActivityRecognitionConfidence'] as num?)?.toInt(),
      disableStopDetection: map['disableStopDetection'] as bool?,
      stopDetectionDelay: (map['stopDetectionDelay'] as num?)?.toInt(),
      disableMotionActivityUpdates:
          map['disableMotionActivityUpdates'] as bool?,
      stopOnStationary: map['stopOnStationary'] as bool?,
      motionTriggerDelay: (map['motionTriggerDelay'] as num?)?.toInt(),
      triggerActivities: map['triggerActivities'] as String?,
    );
  }

  Map<String, dynamic> toMap() {
    final Map<String, dynamic> out = <String, dynamic>{};
    if (activityRecognitionInterval != null) {
      out['activityRecognitionInterval'] = activityRecognitionInterval;
    }
    if (minimumActivityRecognitionConfidence != null) {
      out['minimumActivityRecognitionConfidence'] =
          minimumActivityRecognitionConfidence;
    }
    if (disableStopDetection != null) {
      out['disableStopDetection'] = disableStopDetection;
    }
    if (stopDetectionDelay != null) {
      out['stopDetectionDelay'] = stopDetectionDelay;
    }
    if (disableMotionActivityUpdates != null) {
      out['disableMotionActivityUpdates'] = disableMotionActivityUpdates;
    }
    if (stopOnStationary != null) out['stopOnStationary'] = stopOnStationary;
    if (motionTriggerDelay != null) {
      out['motionTriggerDelay'] = motionTriggerDelay;
    }
    if (triggerActivities != null) out['triggerActivities'] = triggerActivities;
    return out;
  }
}

/// Local SQLite database retention and custom JSON template settings.
class PersistenceConfig {
  const PersistenceConfig({
    this.persistMode,
    this.maxDaysToPersist,
    this.maxRecordsToPersist,
    this.locationsOrderDirection,
    this.locationTemplate,
    this.geofenceTemplate,
    this.extras,
  });

  final PersistMode? persistMode;
  final int? maxDaysToPersist;
  final int? maxRecordsToPersist;
  final String? locationsOrderDirection;
  final String? locationTemplate;
  final String? geofenceTemplate;
  final Map<String, dynamic>? extras;

  factory PersistenceConfig.fromMap(Map<String, dynamic> map) {
    return PersistenceConfig(
      persistMode: map['persistMode'] != null
          ? PersistMode.fromValue(map['persistMode'] as num?)
          : null,
      maxDaysToPersist: (map['maxDaysToPersist'] as num?)?.toInt(),
      maxRecordsToPersist: (map['maxRecordsToPersist'] as num?)?.toInt(),
      locationsOrderDirection: map['locationsOrderDirection'] as String?,
      locationTemplate: map['locationTemplate'] as String?,
      geofenceTemplate: map['geofenceTemplate'] as String?,
      extras: map['extras'] is Map
          ? Map<String, dynamic>.from(map['extras'] as Map)
          : null,
    );
  }

  Map<String, dynamic> toMap() {
    final Map<String, dynamic> out = <String, dynamic>{};
    if (persistMode != null) out['persistMode'] = persistMode!.value;
    if (maxDaysToPersist != null) out['maxDaysToPersist'] = maxDaysToPersist;
    if (maxRecordsToPersist != null) {
      out['maxRecordsToPersist'] = maxRecordsToPersist;
    }
    if (locationsOrderDirection != null) {
      out['locationsOrderDirection'] = locationsOrderDirection;
    }
    if (locationTemplate != null) out['locationTemplate'] = locationTemplate;
    if (geofenceTemplate != null) out['geofenceTemplate'] = geofenceTemplate;
    if (extras != null) out['extras'] = extras;
    return out;
  }
}

/// Native log level and retention configuration.
class LoggerConfig {
  const LoggerConfig({
    this.debug,
    this.logLevel,
    this.logMaxDays,
  });

  final bool? debug;
  final LogLevel? logLevel;
  final int? logMaxDays;

  factory LoggerConfig.fromMap(Map<String, dynamic> map) {
    return LoggerConfig(
      debug: map['debug'] as bool?,
      logLevel: map['logLevel'] != null
          ? LogLevel.fromValue(map['logLevel'] as num?)
          : null,
      logMaxDays: (map['logMaxDays'] as num?)?.toInt(),
    );
  }

  Map<String, dynamic> toMap() {
    final Map<String, dynamic> out = <String, dynamic>{};
    if (debug != null) out['debug'] = debug;
    if (logLevel != null) out['logLevel'] = logLevel!.value;
    if (logMaxDays != null) out['logMaxDays'] = logMaxDays;
    return out;
  }
}

/// Compound configuration object passed to `ready`, `reset`, and `setConfig`.
class Config {
  const Config({
    this.reset,
    this.geolocation,
    this.app,
    this.http,
    this.authorization,
    this.activity,
    this.persistence,
    this.logger,
  });

  final bool? reset;
  final GeoConfig? geolocation;
  final AppConfig? app;
  final HttpConfig? http;
  final AuthorizationConfig? authorization;
  final ActivityConfig? activity;
  final PersistenceConfig? persistence;
  final LoggerConfig? logger;

  Map<String, dynamic> toMap() {
    final Map<String, dynamic> out = <String, dynamic>{};
    if (reset != null) out['reset'] = reset;
    if (geolocation != null) out['geolocation'] = geolocation!.toMap();
    if (app != null) out['app'] = app!.toMap();
    if (http != null) out['http'] = http!.toMap();
    if (authorization != null) out['authorization'] = authorization!.toMap();
    if (activity != null) out['activity'] = activity!.toMap();
    if (persistence != null) out['persistence'] = persistence!.toMap();
    if (logger != null) out['logger'] = logger!.toMap();
    return out;
  }
}
