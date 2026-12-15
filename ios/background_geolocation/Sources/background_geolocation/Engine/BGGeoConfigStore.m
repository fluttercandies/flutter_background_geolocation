#import "BGGeoConfigStore.h"

static NSString *const kBGGeoPrefsKey = @"bg_geolocation_config_v1";
static NSString *const kBGGeoFirstBootKey = @"bg_geolocation_first_boot";

@implementation BGGeoConfigStore {
    NSMutableArray<BGConfigChangeBlock> *_listeners;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _listeners = [NSMutableArray array];
        [self loadDefaults];
        NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
        if (![ud objectForKey:kBGGeoFirstBootKey]) {
            _isFirstBoot = YES;
            [ud setBool:NO forKey:kBGGeoFirstBootKey];
        } else {
            _isFirstBoot = NO;
        }
        NSDictionary *saved = [ud dictionaryForKey:kBGGeoPrefsKey];
        if (saved) {
            _enabled = [saved[@"enabled"] boolValue];
            _isMoving = [saved[@"isMoving"] boolValue];
            _trackingMode = saved[@"trackingMode"] ? [saved[@"trackingMode"] integerValue] : 1;
            _schedulerEnabled = [saved[@"schedulerEnabled"] boolValue];
            _odometer = [saved[@"odometer"] doubleValue];
            [self applyDictionary:saved notify:NO];
        }
    }
    return self;
}

- (void)loadDefaults {
    _desiredAccuracy = -1;
    _distanceFilter = 10.0;
    _stationaryRadius = 25.0;
    _locationTimeout = 60;
    _disableElasticity = NO;
    _elasticityMultiplier = 1.0;
    _allowIdenticalLocations = NO;
    _useSignificantChangesOnly = NO;
    _locationAuthorizationRequest = @"Always";
    _stopTimeout = 5;
    _stopAfterElapsedMinutes = 0;
    _geofenceProximityRadius = 1000.0;
    _geofenceInitialTriggerEntry = YES;
    _geofenceModeHighAccuracy = NO;
    _pausesLocationUpdatesAutomatically = YES;
    _showsBackgroundLocationIndicator = NO;
    _activityType = 1;

    _filterPolicy = 1;
    _filterOdometerPolicy = 1;
    _filterUseKalman = YES;
    _filterOdometerUseKalman = YES;
    _filterKalmanProfile = 0;
    _filterRollingWindow = 5;
    _filterBurstWindow = 10.0;
    _filterMaxBurstDistance = 300.0;
    _filterTrackingAccuracyThreshold = 100.0;
    _filterOdometerAccuracyThreshold = 20.0;
    _filterMaxImpliedSpeed = 60.0;

    _activityRecognitionInterval = 10000;
    _minimumActivityRecognitionConfidence = 75;
    _disableStopDetection = NO;
    _stopDetectionDelay = 0;
    _disableMotionActivityUpdates = NO;
    _stopOnStationary = NO;
    _motionTriggerDelay = 0;
    _triggerActivities = @"";

    _stopOnTerminate = YES;
    _startOnBoot = NO;
    _enableHeadless = NO;
    _heartbeatInterval = -1;
    _preventSuspend = NO;
    _schedule = [NSMutableArray array];

    _url = @"";
    _method = @"POST";
    _autoSync = YES;
    _autoSyncThreshold = 0;
    _batchSync = NO;
    _maxBatchSize = -1;
    _httpRootProperty = @"location";
    _httpTimeout = 60000;
    _disableAutoSyncOnCellular = NO;
    _headers = [NSMutableDictionary dictionary];
    _params = [NSMutableDictionary dictionary];

    _authStrategy = @"JWT";
    _authAccessToken = @"";
    _authRefreshToken = @"";
    _authRefreshUrl = @"";
    _authExpires = -1;
    _authRefreshPayload = [NSMutableDictionary dictionary];
    _authRefreshHeaders = [NSMutableDictionary dictionary];

    _persistMode = 2;
    _maxDaysToPersist = 1;
    _maxRecordsToPersist = -1;
    _locationsOrderDirection = @"ASC";
    _locationTemplate = @"";
    _geofenceTemplate = @"";
    _extras = [NSMutableDictionary dictionary];

    _debug = NO;
    _logLevel = 3;
    _logMaxDays = 3;
    _trackingMode = 1;
}

- (void)addListener:(BGConfigChangeBlock)listener {
    @synchronized (_listeners) {
        [_listeners addObject:[listener copy]];
    }
}

- (void)resetWithDictionary:(NSDictionary *)dict {
    [self loadDefaults];
    if (dict && dict.count > 0) {
        [self applyDictionary:dict notify:YES];
    } else {
        [self commit];
        [self notifyListeners:[NSSet setWithObject:@"*"]];
    }
}

- (NSSet<NSString *> *)applyDictionary:(NSDictionary *)dict notify:(BOOL)notify {
    NSMutableSet<NSString *> *dirty = [NSMutableSet set];
    if (![dict isKindOfClass:[NSDictionary class]]) return dirty;

    if ([dict[@"geolocation"] isKindOfClass:[NSDictionary class]]) [self applyGeo:dict[@"geolocation"] dirty:dirty];
    if ([dict[@"app"] isKindOfClass:[NSDictionary class]]) [self applyApp:dict[@"app"] dirty:dirty];
    if ([dict[@"http"] isKindOfClass:[NSDictionary class]]) [self applyHttp:dict[@"http"] dirty:dirty];
    if ([dict[@"activity"] isKindOfClass:[NSDictionary class]]) [self applyActivity:dict[@"activity"] dirty:dirty];
    if ([dict[@"persistence"] isKindOfClass:[NSDictionary class]]) [self applyPersistence:dict[@"persistence"] dirty:dirty];
    if ([dict[@"logger"] isKindOfClass:[NSDictionary class]]) [self applyLogger:dict[@"logger"] dirty:dirty];
    if ([dict[@"authorization"] isKindOfClass:[NSDictionary class]]) [self applyAuthorization:dict[@"authorization"] dirty:dirty];

    [self applyGeo:dict dirty:dirty];
    [self applyApp:dict dirty:dirty];
    [self applyHttp:dict dirty:dirty];
    [self applyActivity:dict dirty:dirty];
    [self applyPersistence:dict dirty:dirty];
    [self applyLogger:dict dirty:dirty];

    [self commit];
    if (notify && dirty.count > 0) {
        [self notifyListeners:dirty];
    }
    return dirty;
}

- (void)applyGeo:(NSDictionary *)m dirty:(NSMutableSet<NSString *> *)dirty {
    if (m[@"desiredAccuracy"]) { _desiredAccuracy = [m[@"desiredAccuracy"] doubleValue]; [dirty addObject:@"geolocation.desiredAccuracy"]; }
    if (m[@"distanceFilter"]) { _distanceFilter = [m[@"distanceFilter"] doubleValue]; [dirty addObject:@"geolocation.distanceFilter"]; }
    if (m[@"stationaryRadius"]) { _stationaryRadius = [m[@"stationaryRadius"] doubleValue]; [dirty addObject:@"geolocation.stationaryRadius"]; }
    if (m[@"locationTimeout"]) { _locationTimeout = [m[@"locationTimeout"] integerValue]; [dirty addObject:@"geolocation.locationTimeout"]; }
    if (m[@"disableElasticity"]) { _disableElasticity = [m[@"disableElasticity"] boolValue]; [dirty addObject:@"geolocation.disableElasticity"]; }
    if (m[@"elasticityMultiplier"]) { _elasticityMultiplier = [m[@"elasticityMultiplier"] doubleValue]; [dirty addObject:@"geolocation.elasticityMultiplier"]; }
    if (m[@"allowIdenticalLocations"]) { _allowIdenticalLocations = [m[@"allowIdenticalLocations"] boolValue]; [dirty addObject:@"geolocation.allowIdenticalLocations"]; }
    if (m[@"useSignificantChangesOnly"]) { _useSignificantChangesOnly = [m[@"useSignificantChangesOnly"] boolValue]; [dirty addObject:@"geolocation.useSignificantChangesOnly"]; }
    if ([m[@"locationAuthorizationRequest"] isKindOfClass:[NSString class]]) { _locationAuthorizationRequest = m[@"locationAuthorizationRequest"]; [dirty addObject:@"geolocation.locationAuthorizationRequest"]; }
    if (m[@"stopTimeout"]) { _stopTimeout = [m[@"stopTimeout"] integerValue]; [dirty addObject:@"geolocation.stopTimeout"]; }
    if (m[@"stopAfterElapsedMinutes"]) { _stopAfterElapsedMinutes = [m[@"stopAfterElapsedMinutes"] integerValue]; [dirty addObject:@"geolocation.stopAfterElapsedMinutes"]; }
    if (m[@"geofenceProximityRadius"]) { _geofenceProximityRadius = [m[@"geofenceProximityRadius"] doubleValue]; [dirty addObject:@"geolocation.geofenceProximityRadius"]; }
    if (m[@"geofenceInitialTriggerEntry"]) { _geofenceInitialTriggerEntry = [m[@"geofenceInitialTriggerEntry"] boolValue]; [dirty addObject:@"geolocation.geofenceInitialTriggerEntry"]; }
    if (m[@"geofenceModeHighAccuracy"]) { _geofenceModeHighAccuracy = [m[@"geofenceModeHighAccuracy"] boolValue]; [dirty addObject:@"geolocation.geofenceModeHighAccuracy"]; }
    if (m[@"pausesLocationUpdatesAutomatically"]) { _pausesLocationUpdatesAutomatically = [m[@"pausesLocationUpdatesAutomatically"] boolValue]; [dirty addObject:@"geolocation.pausesLocationUpdatesAutomatically"]; }
    if (m[@"showsBackgroundLocationIndicator"]) { _showsBackgroundLocationIndicator = [m[@"showsBackgroundLocationIndicator"] boolValue]; [dirty addObject:@"geolocation.showsBackgroundLocationIndicator"]; }
    if (m[@"activityType"]) { _activityType = [m[@"activityType"] integerValue]; [dirty addObject:@"geolocation.activityType"]; }

    if ([m[@"filter"] isKindOfClass:[NSDictionary class]]) {
        NSDictionary *f = m[@"filter"];
        if (f[@"policy"]) _filterPolicy = [f[@"policy"] integerValue];
        if (f[@"odometerPolicy"]) _filterOdometerPolicy = [f[@"odometerPolicy"] integerValue];
        if (f[@"useKalman"]) _filterUseKalman = [f[@"useKalman"] boolValue];
        if (f[@"odometerUseKalmanFilter"]) _filterOdometerUseKalman = [f[@"odometerUseKalmanFilter"] boolValue];
        if (f[@"kalmanProfile"]) _filterKalmanProfile = [f[@"kalmanProfile"] integerValue];
        if (f[@"rollingWindow"]) _filterRollingWindow = [f[@"rollingWindow"] integerValue];
        if (f[@"burstWindow"]) _filterBurstWindow = [f[@"burstWindow"] doubleValue];
        if (f[@"maxBurstDistance"]) _filterMaxBurstDistance = [f[@"maxBurstDistance"] doubleValue];
        if (f[@"trackingAccuracyThreshold"]) _filterTrackingAccuracyThreshold = [f[@"trackingAccuracyThreshold"] doubleValue];
        if (f[@"odometerAccuracyThreshold"]) _filterOdometerAccuracyThreshold = [f[@"odometerAccuracyThreshold"] doubleValue];
        if (f[@"maxImpliedSpeed"]) _filterMaxImpliedSpeed = [f[@"maxImpliedSpeed"] doubleValue];
        [dirty addObject:@"geolocation.filter"];
    }
}

- (void)applyApp:(NSDictionary *)m dirty:(NSMutableSet<NSString *> *)dirty {
    if (m[@"stopOnTerminate"]) { _stopOnTerminate = [m[@"stopOnTerminate"] boolValue]; [dirty addObject:@"app.stopOnTerminate"]; }
    if (m[@"startOnBoot"]) { _startOnBoot = [m[@"startOnBoot"] boolValue]; [dirty addObject:@"app.startOnBoot"]; }
    if (m[@"enableHeadless"]) { _enableHeadless = [m[@"enableHeadless"] boolValue]; [dirty addObject:@"app.enableHeadless"]; }
    if (m[@"heartbeatInterval"]) { _heartbeatInterval = [m[@"heartbeatInterval"] doubleValue]; [dirty addObject:@"app.heartbeatInterval"]; }
    if (m[@"preventSuspend"]) { _preventSuspend = [m[@"preventSuspend"] boolValue]; [dirty addObject:@"app.preventSuspend"]; }
    if ([m[@"schedule"] isKindOfClass:[NSArray class]]) {
        _schedule = [NSMutableArray arrayWithArray:m[@"schedule"]];
        [dirty addObject:@"app.schedule"];
    }
}

- (void)applyHttp:(NSDictionary *)m dirty:(NSMutableSet<NSString *> *)dirty {
    if ([m[@"url"] isKindOfClass:[NSString class]]) { _url = m[@"url"]; [dirty addObject:@"http.url"]; }
    if ([m[@"method"] isKindOfClass:[NSString class]]) { _method = m[@"method"]; [dirty addObject:@"http.method"]; }
    if (m[@"autoSync"]) { _autoSync = [m[@"autoSync"] boolValue]; [dirty addObject:@"http.autoSync"]; }
    if (m[@"autoSyncThreshold"]) { _autoSyncThreshold = [m[@"autoSyncThreshold"] integerValue]; [dirty addObject:@"http.autoSyncThreshold"]; }
    if (m[@"batchSync"]) { _batchSync = [m[@"batchSync"] boolValue]; [dirty addObject:@"http.batchSync"]; }
    if (m[@"maxBatchSize"]) { _maxBatchSize = [m[@"maxBatchSize"] integerValue]; [dirty addObject:@"http.maxBatchSize"]; }
    if ([m[@"httpRootProperty"] isKindOfClass:[NSString class]]) { _httpRootProperty = m[@"httpRootProperty"]; [dirty addObject:@"http.rootProperty"]; }
    if ([m[@"rootProperty"] isKindOfClass:[NSString class]]) { _httpRootProperty = m[@"rootProperty"]; [dirty addObject:@"http.rootProperty"]; }
    if (m[@"httpTimeout"]) { _httpTimeout = [m[@"httpTimeout"] integerValue]; [dirty addObject:@"http.timeout"]; }
    if (m[@"timeout"]) { _httpTimeout = [m[@"timeout"] integerValue]; [dirty addObject:@"http.timeout"]; }
    if (m[@"disableAutoSyncOnCellular"]) { _disableAutoSyncOnCellular = [m[@"disableAutoSyncOnCellular"] boolValue]; [dirty addObject:@"http.disableAutoSyncOnCellular"]; }
    if ([m[@"headers"] isKindOfClass:[NSDictionary class]]) { _headers = [m[@"headers"] mutableCopy]; [dirty addObject:@"http.headers"]; }
    if ([m[@"params"] isKindOfClass:[NSDictionary class]]) { _params = [m[@"params"] mutableCopy]; [dirty addObject:@"http.params"]; }
}

- (void)applyActivity:(NSDictionary *)m dirty:(NSMutableSet<NSString *> *)dirty {
    if (m[@"activityRecognitionInterval"]) _activityRecognitionInterval = [m[@"activityRecognitionInterval"] integerValue];
    if (m[@"minimumActivityRecognitionConfidence"]) _minimumActivityRecognitionConfidence = [m[@"minimumActivityRecognitionConfidence"] integerValue];
    if (m[@"disableStopDetection"]) _disableStopDetection = [m[@"disableStopDetection"] boolValue];
    if (m[@"stopDetectionDelay"]) _stopDetectionDelay = [m[@"stopDetectionDelay"] integerValue];
    if (m[@"disableMotionActivityUpdates"]) _disableMotionActivityUpdates = [m[@"disableMotionActivityUpdates"] boolValue];
    if (m[@"stopOnStationary"]) _stopOnStationary = [m[@"stopOnStationary"] boolValue];
    if (m[@"motionTriggerDelay"]) _motionTriggerDelay = [m[@"motionTriggerDelay"] integerValue];
    if ([m[@"triggerActivities"] isKindOfClass:[NSString class]]) _triggerActivities = m[@"triggerActivities"];
}

- (void)applyPersistence:(NSDictionary *)m dirty:(NSMutableSet<NSString *> *)dirty {
    if (m[@"persistMode"]) _persistMode = [m[@"persistMode"] integerValue];
    if (m[@"maxDaysToPersist"]) _maxDaysToPersist = [m[@"maxDaysToPersist"] integerValue];
    if (m[@"maxRecordsToPersist"]) _maxRecordsToPersist = [m[@"maxRecordsToPersist"] integerValue];
    if ([m[@"locationsOrderDirection"] isKindOfClass:[NSString class]]) _locationsOrderDirection = m[@"locationsOrderDirection"];
    if ([m[@"locationTemplate"] isKindOfClass:[NSString class]]) _locationTemplate = m[@"locationTemplate"];
    if ([m[@"geofenceTemplate"] isKindOfClass:[NSString class]]) _geofenceTemplate = m[@"geofenceTemplate"];
    if ([m[@"extras"] isKindOfClass:[NSDictionary class]]) _extras = [m[@"extras"] mutableCopy];
}

- (void)applyLogger:(NSDictionary *)m dirty:(NSMutableSet<NSString *> *)dirty {
    if (m[@"debug"]) _debug = [m[@"debug"] boolValue];
    if (m[@"logLevel"]) _logLevel = [m[@"logLevel"] integerValue];
    if (m[@"logMaxDays"]) _logMaxDays = [m[@"logMaxDays"] integerValue];
}

- (void)applyAuthorization:(NSDictionary *)m dirty:(NSMutableSet<NSString *> *)dirty {
    if ([m[@"strategy"] isKindOfClass:[NSString class]]) _authStrategy = m[@"strategy"];
    if ([m[@"accessToken"] isKindOfClass:[NSString class]]) _authAccessToken = m[@"accessToken"];
    if ([m[@"refreshToken"] isKindOfClass:[NSString class]]) _authRefreshToken = m[@"refreshToken"];
    if ([m[@"refreshUrl"] isKindOfClass:[NSString class]]) _authRefreshUrl = m[@"refreshUrl"];
    if (m[@"expires"]) _authExpires = [m[@"expires"] integerValue];
    if ([m[@"refreshPayload"] isKindOfClass:[NSDictionary class]]) _authRefreshPayload = [m[@"refreshPayload"] mutableCopy];
    if ([m[@"refreshHeaders"] isKindOfClass:[NSDictionary class]]) _authRefreshHeaders = [m[@"refreshHeaders"] mutableCopy];
}

- (NSMutableDictionary *)toStateDictionary {
    NSDictionary *filter = @{
        @"policy": @(_filterPolicy),
        @"odometerPolicy": @(_filterOdometerPolicy),
        @"useKalman": @(_filterUseKalman),
        @"odometerUseKalmanFilter": @(_filterOdometerUseKalman),
        @"kalmanProfile": @(_filterKalmanProfile),
        @"rollingWindow": @(_filterRollingWindow),
        @"burstWindow": @(_filterBurstWindow),
        @"maxBurstDistance": @(_filterMaxBurstDistance),
        @"trackingAccuracyThreshold": @(_filterTrackingAccuracyThreshold),
        @"odometerAccuracyThreshold": @(_filterOdometerAccuracyThreshold),
        @"maxImpliedSpeed": @(_filterMaxImpliedSpeed)
    };
    NSDictionary *geo = @{
        @"desiredAccuracy": @(_desiredAccuracy),
        @"distanceFilter": @(_distanceFilter),
        @"stationaryRadius": @(_stationaryRadius),
        @"locationTimeout": @(_locationTimeout),
        @"disableElasticity": @(_disableElasticity),
        @"elasticityMultiplier": @(_elasticityMultiplier),
        @"allowIdenticalLocations": @(_allowIdenticalLocations),
        @"useSignificantChangesOnly": @(_useSignificantChangesOnly),
        @"locationAuthorizationRequest": _locationAuthorizationRequest ?: @"Always",
        @"stopTimeout": @(_stopTimeout),
        @"stopAfterElapsedMinutes": @(_stopAfterElapsedMinutes),
        @"geofenceProximityRadius": @(_geofenceProximityRadius),
        @"geofenceInitialTriggerEntry": @(_geofenceInitialTriggerEntry),
        @"geofenceModeHighAccuracy": @(_geofenceModeHighAccuracy),
        @"pausesLocationUpdatesAutomatically": @(_pausesLocationUpdatesAutomatically),
        @"showsBackgroundLocationIndicator": @(_showsBackgroundLocationIndicator),
        @"activityType": @(_activityType),
        @"filter": filter
    };
    NSDictionary *app = @{
        @"stopOnTerminate": @(_stopOnTerminate),
        @"startOnBoot": @(_startOnBoot),
        @"enableHeadless": @(_enableHeadless),
        @"heartbeatInterval": @(_heartbeatInterval),
        @"preventSuspend": @(_preventSuspend),
        @"schedule": [_schedule copy]
    };
    NSDictionary *http = @{
        @"url": _url ?: @"",
        @"method": _method ?: @"POST",
        @"autoSync": @(_autoSync),
        @"autoSyncThreshold": @(_autoSyncThreshold),
        @"batchSync": @(_batchSync),
        @"maxBatchSize": @(_maxBatchSize),
        @"rootProperty": _httpRootProperty ?: @"location",
        @"timeout": @(_httpTimeout),
        @"disableAutoSyncOnCellular": @(_disableAutoSyncOnCellular),
        @"headers": [_headers copy],
        @"params": [_params copy]
    };
    NSDictionary *activity = @{
        @"activityRecognitionInterval": @(_activityRecognitionInterval),
        @"minimumActivityRecognitionConfidence": @(_minimumActivityRecognitionConfidence),
        @"disableStopDetection": @(_disableStopDetection),
        @"stopDetectionDelay": @(_stopDetectionDelay),
        @"disableMotionActivityUpdates": @(_disableMotionActivityUpdates),
        @"stopOnStationary": @(_stopOnStationary),
        @"motionTriggerDelay": @(_motionTriggerDelay),
        @"triggerActivities": _triggerActivities ?: @""
    };
    NSDictionary *persistence = @{
        @"persistMode": @(_persistMode),
        @"maxDaysToPersist": @(_maxDaysToPersist),
        @"maxRecordsToPersist": @(_maxRecordsToPersist),
        @"locationsOrderDirection": _locationsOrderDirection ?: @"ASC",
        @"locationTemplate": _locationTemplate ?: @"",
        @"geofenceTemplate": _geofenceTemplate ?: @"",
        @"extras": [_extras copy]
    };
    NSDictionary *logger = @{
        @"debug": @(_debug),
        @"logLevel": @(_logLevel),
        @"logMaxDays": @(_logMaxDays)
    };
    NSDictionary *auth = @{
        @"strategy": _authStrategy ?: @"JWT",
        @"accessToken": _authAccessToken ?: @"",
        @"refreshToken": _authRefreshToken ?: @"",
        @"refreshUrl": _authRefreshUrl ?: @"",
        @"expires": @(_authExpires),
        @"refreshPayload": [_authRefreshPayload copy],
        @"refreshHeaders": [_authRefreshHeaders copy]
    };

    return [@{
        @"enabled": @(_enabled),
        @"isMoving": @(_isMoving),
        @"trackingMode": @(_trackingMode),
        @"schedulerEnabled": @(_schedulerEnabled),
        @"odometer": @(_odometer),
        @"didLaunchInBackground": @(_didLaunchInBackground),
        @"didDeviceReboot": @(_didDeviceReboot),
        @"isFirstBoot": @(_isFirstBoot),
        @"geolocation": geo,
        @"app": app,
        @"http": http,
        @"activity": activity,
        @"persistence": persistence,
        @"logger": logger,
        @"authorization": auth,
        // Flat aliases
        @"distanceFilter": @(_distanceFilter),
        @"desiredAccuracy": @(_desiredAccuracy),
        @"stationaryRadius": @(_stationaryRadius),
        @"stopTimeout": @(_stopTimeout),
        @"stopOnTerminate": @(_stopOnTerminate),
        @"preventSuspend": @(_preventSuspend),
        @"url": _url ?: @"",
        @"autoSync": @(_autoSync),
        @"batchSync": @(_batchSync),
        @"debug": @(_debug),
        @"logLevel": @(_logLevel)
    } mutableCopy];
}

- (void)commit {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    [ud setObject:[self toStateDictionary] forKey:kBGGeoPrefsKey];
    [ud synchronize];
}



- (void)notifyListeners:(NSSet<NSString *> *)dirty {
    NSArray<BGConfigChangeBlock> *snap;
    @synchronized (_listeners) { snap = [_listeners copy]; }
    for (BGConfigChangeBlock cb in snap) {
        cb(dirty);
    }
}

@end
