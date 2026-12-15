#import "BGGeoEngine.h"
#import "BGGeoEventBus.h"
#import "BGGeoMath.h"
#import "BGGeoLocationFilter.h"
#import <CoreLocation/CoreLocation.h>
#import <CoreMotion/CoreMotion.h>
#import <sys/utsname.h>

static NSString *const kStationaryRegionId = @"BGGEO_STATIONARY_REGION";
static const NSInteger kMaxiOSMonitoredGeofences = 19; // Reserve 1 of CoreLocation's 20 slots for stationary region
static const NSInteger kAuthStatusDeniedAlways = 5;

@interface BGWatchRequest : NSObject
@property (nonatomic, assign) NSInteger watchId;
@property (nonatomic, assign) NSTimeInterval intervalSec;
@property (nonatomic, assign) BOOL persist;
@property (nonatomic, strong, nullable) NSDictionary *extras;
@property (nonatomic, assign) NSTimeInterval lastDeliveredAt;
@end
@implementation BGWatchRequest
@end

@interface BGCurrentPositionPending : NSObject
@property (nonatomic, assign) NSInteger targetSamples;
@property (nonatomic, assign) NSInteger receivedSamples;
@property (nonatomic, assign) BOOL persist;
@property (nonatomic, strong, nullable) NSDictionary *extras;
@property (nonatomic, strong, nullable) CLLocation *bestLocation;
@property (nonatomic, strong, nullable) NSTimer *timeoutTimer;
@property (nonatomic, copy) void (^completion)(NSDictionary * _Nullable, NSString * _Nullable);
@end
@implementation BGCurrentPositionPending
@end

@interface BGGeoEngine () <CLLocationManagerDelegate>
@property (nonatomic, strong) CLLocationManager *locationManager;
@property (nonatomic, strong) BGGeoLocationFilterPipeline *metricsPipeline;
@property (nonatomic, strong) BGGeoLocationFilter *trackingFilter;
@property (nonatomic, strong) BGGeoLocationFilter *odometerFilter;

@property (nonatomic, assign) BOOL readyCalled;
@property (nonatomic, assign) BOOL isUpdatingLocation;
@property (nonatomic, assign) double currentDistanceFilter;
@property (nonatomic, strong, nullable) CLLocation *lastLocation;
@property (nonatomic, strong, nullable) CLLocation *lastOdometerLocation;
@property (nonatomic, strong, nullable) CLCircularRegion *stationaryRegion;
@property (nonatomic, strong, nullable) NSDate *startedAt;
@property (nonatomic, assign) UIBackgroundTaskIdentifier preventSuspendTaskId;

@property (nonatomic, strong) NSMutableDictionary<NSString *, BGGeofenceRecord *> *activeFences;
@property (nonatomic, strong) NSMutableSet<NSString *> *activePolygonIds;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSTimer *> *dwellTimers;
@property (nonatomic, assign) double lastProximityLat;
@property (nonatomic, assign) double lastProximityLon;

@property (nonatomic, assign) NSInteger watchSeq;
@property (nonatomic, strong) NSMutableDictionary<NSNumber *, BGWatchRequest *> *watchers;
@property (nonatomic, strong) NSMutableArray<BGCurrentPositionPending *> *pendingPositionRequests;
@property (nonatomic, copy, nullable) void (^pendingAuthCompletion)(NSInteger status, BOOL granted);
@end

@implementation BGGeoEngine

+ (instancetype)sharedInstance {
    static BGGeoEngine *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[BGGeoEngine alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _config = [[BGGeoConfigStore alloc] init];
        _db = [[BGGeoDataStore alloc] initWithConfig:_config];
        _bgManager = [[BGGeoBackgroundTaskManager alloc] initWithConfig:_config];
        _httpService = [[BGGeoHttpService alloc] initWithConfig:_config dataStore:_db backgroundManager:_bgManager];
        _motionDetector = [[BGGeoMotionDetector alloc] initWithConfig:_config];
        _scheduler = [[BGGeoScheduler alloc] initWithConfig:_config];

        _metricsPipeline = [[BGGeoLocationFilterPipeline alloc] init];
        _trackingFilter = [[BGGeoLocationFilter alloc] initWithType:0];
        _odometerFilter = [[BGGeoLocationFilter alloc] initWithType:2];
        _currentDistanceFilter = _config.distanceFilter;
        _preventSuspendTaskId = UIBackgroundTaskInvalid;

        _activeFences = [NSMutableDictionary dictionary];
        _activePolygonIds = [NSMutableSet set];
        _dwellTimers = [NSMutableDictionary dictionary];
        _lastProximityLat = NAN;
        _lastProximityLon = NAN;
        _watchers = [NSMutableDictionary dictionary];
        _pendingPositionRequests = [NSMutableArray array];

        [self applyFilterConfig];
        __weak typeof(self) weakSelf = self;
        [_config addListener:^(NSSet<NSString *> *dirty) {
            [weakSelf onConfigChanged:dirty];
        }];
        [_httpService setRpcHandler:^(NSArray *commands) {
            [weakSelf executeRpcCommands:commands];
        }];

        dispatch_async(dispatch_get_main_queue(), ^{
            self.locationManager = [[CLLocationManager alloc] init];
            self.locationManager.delegate = self;
            self.locationManager.allowsBackgroundLocationUpdates = YES;
            self.locationManager.pausesLocationUpdatesAutomatically = self.config.pausesLocationUpdatesAutomatically;
            self.locationManager.showsBackgroundLocationIndicator = self.config.showsBackgroundLocationIndicator;
            [self applyCLLocationConfig];
        });

        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onAppTerminate) name:UIApplicationWillTerminateNotification object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onPowerSaveChanged) name:NSProcessInfoPowerStateDidChangeNotification object:nil];
    }
    return self;
}

- (void)applyFilterConfig {
    [self.metricsPipeline configureRollingWindow:self.config.filterRollingWindow
                                 maxImpliedSpeed:self.config.filterMaxImpliedSpeed
                                maxBurstDistance:self.config.filterMaxBurstDistance
                                     burstWindow:self.config.filterBurstWindow];
    [self.trackingFilter configurePolicy:self.config.filterPolicy
                       accuracyThreshold:self.config.filterTrackingAccuracyThreshold
                               useKalman:self.config.filterUseKalman
                           kalmanProfile:self.config.filterKalmanProfile
                         maxImpliedSpeed:self.config.filterMaxImpliedSpeed];
    [self.odometerFilter configurePolicy:self.config.filterOdometerPolicy
                       accuracyThreshold:self.config.filterOdometerAccuracyThreshold
                               useKalman:self.config.filterOdometerUseKalman
                           kalmanProfile:self.config.filterKalmanProfile
                         maxImpliedSpeed:self.config.filterMaxImpliedSpeed];
}

- (void)applyCLLocationConfig {
    if (!self.locationManager) return;
    double acc = self.config.desiredAccuracy;
    if (acc <= -2) self.locationManager.desiredAccuracy = kCLLocationAccuracyBestForNavigation;
    else if (acc <= -1) self.locationManager.desiredAccuracy = kCLLocationAccuracyBest;
    else if (acc <= 10) self.locationManager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters;
    else if (acc <= 100) self.locationManager.desiredAccuracy = kCLLocationAccuracyHundredMeters;
    else if (acc <= 1000) self.locationManager.desiredAccuracy = kCLLocationAccuracyKilometer;
    else self.locationManager.desiredAccuracy = kCLLocationAccuracyThreeKilometers;

    self.locationManager.distanceFilter = self.currentDistanceFilter > 0 ? self.currentDistanceFilter : kCLDistanceFilterNone;
    self.locationManager.pausesLocationUpdatesAutomatically = self.config.pausesLocationUpdatesAutomatically;
    self.locationManager.showsBackgroundLocationIndicator = self.config.showsBackgroundLocationIndicator;
    self.locationManager.activityType = (CLActivityType)MAX(1, MIN(5, self.config.activityType));
}

- (void)onConfigChanged:(NSSet<NSString *> *)dirty {
    [self applyFilterConfig];
    if ([dirty containsObject:@"geolocation.distanceFilter"] || [dirty containsObject:@"geolocation.desiredAccuracy"] || [dirty containsObject:@"*"]) {
        self.currentDistanceFilter = self.config.distanceFilter;
        dispatch_async(dispatch_get_main_queue(), ^{ [self applyCLLocationConfig]; });
    }
    if ([dirty containsObject:@"app.heartbeatInterval"] || [dirty containsObject:@"*"]) {
        if (self.config.enabled && self.config.heartbeatInterval > 0) [self startHeartbeat];
        else [self.scheduler stopHeartbeat];
    }
}

#pragma mark - Lifecycle & Tracking

- (NSDictionary *)ready:(NSDictionary *)params {
    if (params) {
        BOOL shouldReset = params[@"reset"] ? [params[@"reset"] boolValue] : YES;
        if (shouldReset || self.config.isFirstBoot || !self.readyCalled) {
            [self.config applyDictionary:params notify:YES];
        }
    }
    self.readyCalled = YES;
    [[BGGeoEventBus sharedInstance] emit:BGEventProviderChange payload:[self getProviderState]];
    if (self.config.schedulerEnabled && self.config.schedule.count > 0) {
        [self startScheduleWithError:nil];
    } else if (self.config.enabled) {
        if (self.config.trackingMode == 0) [self startGeofences];
        else [self start];
    }
    return [self.config toStateDictionary];
}

- (NSDictionary *)reset:(NSDictionary *)params {
    [self.config resetWithDictionary:params];
    return [self.config toStateDictionary];
}

- (NSDictionary *)setConfig:(NSDictionary *)params {
    [self.config applyDictionary:params notify:YES];
    return [self.config toStateDictionary];
}

- (NSDictionary *)getState {
    return [self.config toStateDictionary];
}

- (NSDictionary *)start {
    return [self startWithMode:1];
}

- (NSDictionary *)startGeofences {
    return [self startWithMode:0];
}

- (NSDictionary *)startWithMode:(NSInteger)mode {
    self.config.trackingMode = mode;
    self.config.enabled = YES;
    [self.config commit];
    self.startedAt = [NSDate date];
    [self.httpService startConnectivityMonitoring];
    [[BGGeoEventBus sharedInstance] emit:BGEventEnabledChange payload:@(YES)];
    [self.db logLevel:3 tag:@"Tracking" message:[NSString stringWithFormat:@"Started (mode=%ld)", (long)mode]];

    if (mode == 1) {
        __weak typeof(self) weakSelf = self;
        [self.motionDetector startWithCallback:^(BOOL moving) {
            __strong typeof(weakSelf) s = weakSelf;
            if (s && s.config.enabled && s.config.isMoving != moving) {
                [s changePace:moving];
            }
        }];
        [self changePace:self.config.isMoving];
        CLLocation *initLoc = self.lastLocation ?: self.locationManager.location;
        if (initLoc && (initLoc.coordinate.latitude != 0.0 || initLoc.coordinate.longitude != 0.0)) {
            [self evaluateProximityLat:initLoc.coordinate.latitude lon:initLoc.coordinate.longitude force:YES];
            if (self.config.geofenceInitialTriggerEntry) {
                [self evaluateGeofencesForLocation:initLoc];
            }
        }
    } else {
        CLLocation *loc = self.lastLocation ?: self.locationManager.location;
        if (loc) {
            [self evaluateProximityLat:loc.coordinate.latitude lon:loc.coordinate.longitude force:YES];
            [self startMonitoringStationaryRegionAt:loc radius:fmax(150.0, self.config.geofenceProximityRadius * 0.5)];
        }
        if (self.config.geofenceModeHighAccuracy || self.config.preventSuspend) {
            [self startUpdatingLocation];
        } else {
            [self stopUpdatingLocation];
        }
    }

    if (self.config.heartbeatInterval > 0) [self startHeartbeat];
    if (self.config.autoSync && self.config.url.length > 0) {
        [self.httpService flushForce:NO completion:nil];
    }
    return [self.config toStateDictionary];
}

- (NSDictionary *)stop {
    self.config.enabled = NO;
    self.config.isMoving = NO;
    [self.config commit];
    self.startedAt = nil;
    [self.motionDetector stop];
    [self.scheduler stopHeartbeat];
    [self stopUpdatingLocation];
    [self stopMonitoringStationaryRegion];
    [self stopAllGeofenceMonitoring];
    [self.bgManager stopAllPreventSuspend];
    self.preventSuspendTaskId = UIBackgroundTaskInvalid;
    dispatch_async(dispatch_get_main_queue(), ^{
        [self.locationManager stopMonitoringSignificantLocationChanges];
    });
    [self.metricsPipeline reset];
    [self.trackingFilter reset];
    [self.odometerFilter reset];
    [self.db logLevel:3 tag:@"Tracking" message:@"Stopped"];
    [[BGGeoEventBus sharedInstance] emit:BGEventEnabledChange payload:@(NO)];
    return [self.config toStateDictionary];
}

- (NSDictionary *)startScheduleWithError:(NSString * _Nullable * _Nullable)errorOut {
    __weak typeof(self) weakSelf = self;
    BOOL ok = [self.scheduler startScheduleWithCallback:^(BOOL shouldEnable, NSInteger trackingMode) {
        __strong typeof(weakSelf) s = weakSelf;
        if (!s) return;
        if (shouldEnable) [s startWithMode:trackingMode];
        else [s stop];
        [[BGGeoEventBus sharedInstance] emit:BGEventSchedule payload:[s.config toStateDictionary]];
    }];
    if (!ok) {
        if (errorOut) *errorOut = @"Failed to start schedule.  Did you configure a #schedule?";
        return nil;
    }
    return [self.config toStateDictionary];
}

- (NSDictionary *)stopSchedule {
    [self.scheduler stopSchedule];
    return [self.config toStateDictionary];
}

- (BOOL)changePace:(BOOL)isMoving {
    self.config.isMoving = isMoving;
    [self.config commit];
    [self.motionDetector cancelTimers];
    [self.metricsPipeline onMotionChange:isMoving];
    [self.trackingFilter onMotionChange:isMoving];
    [self.odometerFilter onMotionChange:isMoving];

    CLLocation *loc = self.lastLocation ?: self.locationManager.location;
    if (!loc) loc = [[CLLocation alloc] initWithLatitude:0 longitude:0];
    if (loc.coordinate.latitude != 0.0 || loc.coordinate.longitude != 0.0) {
        self.lastLocation = loc;
    }

    if (isMoving) {
        [self stopMonitoringStationaryRegion];
        self.currentDistanceFilter = self.config.distanceFilter;
        [self startUpdatingLocation];
    } else {
        [self startMonitoringStationaryRegionAt:loc radius:self.config.stationaryRadius];
        if (self.config.preventSuspend) {
            if (self.preventSuspendTaskId == UIBackgroundTaskInvalid) {
                self.preventSuspendTaskId = [self.bgManager startPreventSuspend];
            }
            [self startHeartbeat];
        } else {
            if (self.preventSuspendTaskId != UIBackgroundTaskInvalid) {
                [self.bgManager stopPreventSuspend:self.preventSuspendTaskId];
                self.preventSuspendTaskId = UIBackgroundTaskInvalid;
            }
        }
        if (self.watchers.count == 0 && self.activePolygonIds.count == 0) {
            [self stopUpdatingLocation];
        }
        if (self.config.stopOnStationary) {
            [self stop];
        }
    }

    [self.db logLevel:3 tag:@"Tracking" message:[NSString stringWithFormat:@"changePace(isMoving=%@)", isMoving ? @"YES" : @"NO"]];
    if (loc.coordinate.latitude != 0.0 || loc.coordinate.longitude != 0.0) {
        [self evaluateGeofencesForLocation:loc];
    }
    NSDictionary *locDict = [self recordAndBuildLocation:loc event:@"motionchange" persist:YES extrasOverride:nil geofenceTrigger:nil];
    [[BGGeoEventBus sharedInstance] emit:BGEventMotionChange payload:locDict];
    return isMoving;
}

// elastic distanceFilter 
- (double)calculateDistanceFilterForSpeed:(double)speed {
    double base = self.config.distanceFilter;
    if (self.config.disableElasticity) return base;
    int bucket = MAX(0, (int)(fabs(speed) / 5.0 + 0.5));
    return base + bucket * base * self.config.elasticityMultiplier;
}

// stationary region with horizontalAccuracy drift guard 
- (void)startMonitoringStationaryRegionAt:(CLLocation *)location radius:(double)radius {
    [self stopMonitoringStationaryRegion];
    double r = fmax(150.0, radius);
    if (location.horizontalAccuracy > 0 && r <= location.horizontalAccuracy) {
        r += location.horizontalAccuracy;
    }
    CLCircularRegion *region = [[CLCircularRegion alloc] initWithCenter:location.coordinate radius:r identifier:kStationaryRegionId];
    region.notifyOnExit = YES;
    region.notifyOnEntry = NO;
    self.stationaryRegion = region;
    dispatch_async(dispatch_get_main_queue(), ^{
        [self.locationManager startMonitoringForRegion:region];
    });
}

- (void)stopMonitoringStationaryRegion {
    if (self.stationaryRegion) {
        CLCircularRegion *reg = self.stationaryRegion;
        self.stationaryRegion = nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            [self.locationManager stopMonitoringForRegion:reg];
        });
    }
}

// terminate survival 
- (void)onAppTerminate {
    [self.scheduler stopHeartbeat];
    if (self.config.stopOnTerminate) {
        if (self.config.schedulerEnabled) [self.scheduler stopSchedule];
        [self stop];
    } else if (self.config.enabled) {
        if (self.config.isMoving && self.lastLocation) {
            NSTimeInterval age = MAX(0.0, [[NSDate date] timeIntervalSinceDate:self.lastLocation.timestamp]);
            double r = fmax(150.0, self.config.stationaryRadius);
            if (self.lastLocation.speed > 0.0) {
                r = fmin(1000.0, self.config.stationaryRadius + self.lastLocation.speed * age);
            }
            [self startMonitoringStationaryRegionAt:self.lastLocation radius:r];
        }
        if (self.config.trackingMode == 1) {
            [self.locationManager startMonitoringSignificantLocationChanges];
        }
    }
    [self.config commit];
}

- (void)onPowerSaveChanged {
    BOOL powerSave = [self isPowerSaveMode];
    [[BGGeoEventBus sharedInstance] emit:BGEventPowerSaveChange payload:@(powerSave)];
}

- (void)startUpdatingLocation {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self applyCLLocationConfig];
        self.isUpdatingLocation = YES;
        if (self.config.useSignificantChangesOnly && self.watchers.count == 0) {
            [self.locationManager startMonitoringSignificantLocationChanges];
        } else {
            [self.locationManager startUpdatingLocation];
        }
    });
}

- (void)stopUpdatingLocation {
    dispatch_async(dispatch_get_main_queue(), ^{
        self.isUpdatingLocation = NO;
        [self.locationManager stopUpdatingLocation];
    });
}

- (void)startHeartbeat {
    __weak typeof(self) weakSelf = self;
    [self.scheduler startHeartbeatWithCallback:^{
        __strong typeof(weakSelf) s = weakSelf;
        if (!s || !s.config.enabled) return;
        CLLocation *loc = s.lastLocation ?: s.locationManager.location ?: [[CLLocation alloc] initWithLatitude:0 longitude:0];
        NSDictionary *dict = [s recordAndBuildLocation:loc event:@"heartbeat" persist:NO extrasOverride:nil geofenceTrigger:nil];
        [[BGGeoEventBus sharedInstance] emit:BGEventHeartbeat payload:@{@"location": dict}];
    }];
}

#pragma mark - Single & Watch Position

- (void)getCurrentPosition:(NSDictionary *)options completion:(void (^)(NSDictionary *, NSString *))completion {
    double timeoutSec = options[@"timeout"] ? [options[@"timeout"] doubleValue] : 30.0;
    double maxAgeMs = options[@"maximumAge"] ? [options[@"maximumAge"] doubleValue] : 0.0;
    NSInteger samples = options[@"samples"] ? MAX(1, [options[@"samples"] integerValue]) : 1;
    BOOL persist = options[@"persist"] ? [options[@"persist"] boolValue] : self.config.enabled;
    NSDictionary *extras = [options[@"extras"] isKindOfClass:[NSDictionary class]] ? options[@"extras"] : nil;

    if (maxAgeMs > 0 && self.lastLocation) {
        double ageMs = [[NSDate date] timeIntervalSinceDate:self.lastLocation.timestamp] * 1000.0;
        if (ageMs <= maxAgeMs) {
            NSDictionary *dict = [self recordAndBuildLocation:self.lastLocation event:@"" persist:persist extrasOverride:extras geofenceTrigger:nil];
            completion(dict, nil);
            return;
        }
    }

    BGCurrentPositionPending *req = [[BGCurrentPositionPending alloc] init];
    req.targetSamples = samples;
    req.persist = persist;
    req.extras = extras;
    req.completion = completion;

    dispatch_async(dispatch_get_main_queue(), ^{
        [self.pendingPositionRequests addObject:req];
        req.timeoutTimer = [NSTimer scheduledTimerWithTimeInterval:MAX(1.0, timeoutSec) repeats:NO block:^(NSTimer * _Nonnull timer) {
            if (![self.pendingPositionRequests containsObject:req]) return;
            [self.pendingPositionRequests removeObject:req];
            if (req.bestLocation) {
                self.lastLocation = req.bestLocation;
                if (self.config.enabled) {
                    [self evaluateGeofencesForLocation:req.bestLocation];
                }
                NSDictionary *dict = [self recordAndBuildLocation:req.bestLocation event:@"" persist:req.persist extrasOverride:req.extras geofenceTrigger:nil];
                req.completion(dict, nil);
            } else {
                req.completion(nil, @"408");
            }
            if (!self.config.enabled && self.watchers.count == 0 && self.pendingPositionRequests.count == 0) {
                [self stopUpdatingLocation];
            }
        }];
        if (!self.isUpdatingLocation) {
            [self.locationManager startUpdatingLocation];
        }
    });
}

- (NSInteger)watchPosition:(NSDictionary *)options {
    self.watchSeq += 1;
    BGWatchRequest *w = [[BGWatchRequest alloc] init];
    w.watchId = self.watchSeq;
    w.intervalSec = options[@"interval"] ? MAX(1.0, [options[@"interval"] doubleValue] / 1000.0) : 1.0;
    w.persist = options[@"persist"] ? [options[@"persist"] boolValue] : NO;
    w.extras = [options[@"extras"] isKindOfClass:[NSDictionary class]] ? options[@"extras"] : nil;
    @synchronized (self.watchers) {
        self.watchers[@(w.watchId)] = w;
    }
    if (!self.isUpdatingLocation) [self startUpdatingLocation];
    return w.watchId;
}

- (void)stopWatchPosition:(NSInteger)watchId {
    @synchronized (self.watchers) {
        if (watchId > 0) [self.watchers removeObjectForKey:@(watchId)];
        else [self.watchers removeAllObjects];
    }
    if (self.watchers.count == 0 && (!self.config.enabled || !self.config.isMoving)) {
        [self stopUpdatingLocation];
    }
}

- (void)setOdometer:(double)value completion:(void (^)(NSDictionary *))completion {
    self.config.odometer = value;
    [self.config commit];
    [self.odometerFilter reset];
    CLLocation *loc = self.lastLocation ?: self.locationManager.location ?: [[CLLocation alloc] initWithLatitude:0 longitude:0];
    self.lastOdometerLocation = loc;
    NSDictionary *dict = [self recordAndBuildLocation:loc event:@"" persist:self.config.enabled extrasOverride:nil geofenceTrigger:nil];
    completion(dict);
}

- (NSString *)insertLocation:(NSDictionary *)params error:(NSString * _Nullable * _Nullable)errorOut {
    NSString *ts = [params[@"timestamp"] isKindOfClass:[NSString class]] ? params[@"timestamp"] : @"";
    if (ts.length == 0) {
        if (errorOut) *errorOut = @"insertLocation params must contain location.timestamp";
        return nil;
    }
    NSMutableDictionary *copy = [params mutableCopy];
    NSString *uuid = [copy[@"uuid"] isKindOfClass:[NSString class]] ? copy[@"uuid"] : @"";
    if (uuid.length == 0) {
        uuid = [[NSUUID UUID] UUIDString];
        copy[@"uuid"] = uuid;
    }
    NSData *d = [NSJSONSerialization dataWithJSONObject:copy options:0 error:nil];
    NSString *jsonStr = d ? ([[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] ?: @"{}") : @"{}";
    [self.db insertLocationUUID:uuid timestamp:ts jsonData:jsonStr];
    if (self.config.autoSync && self.config.url.length > 0) {
        [self.httpService flushForce:NO completion:nil];
    }
    return uuid;
}

#pragma mark - Geofences (Spatial Window <= 19 + Polygon MEC & 16-pt PIP + Dwell)

- (BGGeofenceRecord *)parseGeofence:(NSDictionary *)m error:(NSString * _Nullable * _Nullable)errorOut {
    NSString *identifier = [m[@"identifier"] isKindOfClass:[NSString class]] ? m[@"identifier"] : @"";
    if (identifier.length == 0) {
        if (errorOut) *errorOut = @"Geofence identifier is required";
        return nil;
    }
    BGGeofenceRecord *g = [[BGGeofenceRecord alloc] init];
    g.identifier = identifier;
    g.notifyOnEntry = [m[@"notifyOnEntry"] boolValue];
    g.notifyOnExit = [m[@"notifyOnExit"] boolValue];
    g.notifyOnDwell = [m[@"notifyOnDwell"] boolValue];
    g.loiteringDelay = [m[@"loiteringDelay"] integerValue];
    if ([m[@"extras"] isKindOfClass:[NSDictionary class]]) g.extras = m[@"extras"];

    if ([m[@"vertices"] isKindOfClass:[NSArray class]] && [(NSArray *)m[@"vertices"] count] >= 3) {
        g.vertices = m[@"vertices"];
        BGEnclosingCircle mec = [BGGeoMath minimumEnclosingCircle:g.vertices];
        g.latitude = mec.latitude;
        g.longitude = mec.longitude;
        g.radius = mec.radius;
        return g;
    }
    if (!m[@"latitude"] || !m[@"longitude"] || !m[@"radius"]) {
        if (errorOut) *errorOut = @"Geofence requires latitude, longitude and radius";
        return nil;
    }
    g.latitude = [m[@"latitude"] doubleValue];
    g.longitude = [m[@"longitude"] doubleValue];
    g.radius = [m[@"radius"] doubleValue];
    return g;
}

- (BOOL)addGeofence:(NSDictionary *)raw error:(NSString * _Nullable * _Nullable)errorOut {
    BGGeofenceRecord *g = [self parseGeofence:raw error:errorOut];
    if (!g) return NO;
    [self.db upsertGeofence:g];
    [self.db logLevel:3 tag:@"Geofence" message:[NSString stringWithFormat:@"Added %@ (r=%.1fm, polygon=%@)", g.identifier, g.radius, [g isPolygon] ? @"YES" : @"NO"]];
    CLLocation *loc = self.lastLocation ?: self.locationManager.location;
    if (loc && (loc.coordinate.latitude != 0.0 || loc.coordinate.longitude != 0.0)) {
        self.lastLocation = loc;
        [self evaluateProximityLat:loc.coordinate.latitude lon:loc.coordinate.longitude force:YES];
        if (self.config.geofenceInitialTriggerEntry) {
            [self evaluateGeofencesForLocation:loc];
        }
    } else if (!isnan(self.lastProximityLat)) {
        [self evaluateProximityLat:self.lastProximityLat lon:self.lastProximityLon force:YES];
    }
    return YES;
}

- (BOOL)addGeofences:(NSArray<NSDictionary *> *)rawList error:(NSString * _Nullable * _Nullable)errorOut {
    if (rawList.count == 0) {
        if (errorOut) *errorOut = @"No Geofences provided";
        return NO;
    }
    for (NSDictionary *raw in rawList) {
        BGGeofenceRecord *g = [self parseGeofence:raw error:errorOut];
        if (!g) return NO;
        [self.db upsertGeofence:g];
    }
    CLLocation *loc = self.lastLocation ?: self.locationManager.location;
    if (loc && (loc.coordinate.latitude != 0.0 || loc.coordinate.longitude != 0.0)) {
        self.lastLocation = loc;
        [self evaluateProximityLat:loc.coordinate.latitude lon:loc.coordinate.longitude force:YES];
        if (self.config.geofenceInitialTriggerEntry) {
            [self evaluateGeofencesForLocation:loc];
        }
    } else if (!isnan(self.lastProximityLat)) {
        [self evaluateProximityLat:self.lastProximityLat lon:self.lastProximityLon force:YES];
    }
    return YES;
}

- (BOOL)removeGeofence:(NSString *)identifier {
    [self cancelDwell:identifier];
    [self.activePolygonIds removeObject:identifier];
    BOOL wasActive = (self.activeFences[identifier] != nil);
    [self.activeFences removeObjectForKey:identifier];
    [self stopMonitoringRegionId:identifier];
    BOOL deleted = [self.db removeGeofence:identifier];
    if (wasActive) {
        [[BGGeoEventBus sharedInstance] emit:BGEventGeofencesChange payload:@{@"on": @[], @"off": @[identifier]}];
    }
    return deleted;
}

- (void)removeGeofences:(NSArray<NSString *> *)identifiers {
    if (!identifiers || identifiers.count == 0) {
        NSArray<NSString *> *removed = self.activeFences.allKeys;
        for (NSString *idStr in removed) {
            [self cancelDwell:idStr];
            [self stopMonitoringRegionId:idStr];
        }
        [self.activeFences removeAllObjects];
        [self.activePolygonIds removeAllObjects];
        [self.db removeAllGeofences];
        if (removed.count > 0) {
            [[BGGeoEventBus sharedInstance] emit:BGEventGeofencesChange payload:@{@"on": @[], @"off": removed}];
        }
        return;
    }
    NSMutableArray<NSString *> *removedActive = [NSMutableArray array];
    for (NSString *idStr in identifiers) {
        [self cancelDwell:idStr];
        [self.activePolygonIds removeObject:idStr];
        if (self.activeFences[idStr]) {
            [self.activeFences removeObjectForKey:idStr];
            [removedActive addObject:idStr];
        }
        [self stopMonitoringRegionId:idStr];
        [self.db removeGeofence:idStr];
    }
    if (removedActive.count > 0) {
        [[BGGeoEventBus sharedInstance] emit:BGEventGeofencesChange payload:@{@"on": @[], @"off": removedActive}];
    }
}

- (NSArray<NSDictionary *> *)getGeofences {
    NSArray<BGGeofenceRecord *> *all = [self.db getAllGeofences];
    NSMutableArray<NSDictionary *> *out = [NSMutableArray arrayWithCapacity:all.count];
    for (BGGeofenceRecord *g in all) [out addObject:[g toDictionary]];
    return out;
}

- (NSDictionary *)getGeofence:(NSString *)identifier {
    BGGeofenceRecord *g = [self.db getGeofence:identifier];
    return g ? [g toDictionary] : nil;
}

- (void)stopAllGeofenceMonitoring {
    for (NSString *idStr in self.activeFences.allKeys) {
        [self cancelDwell:idStr];
        [self stopMonitoringRegionId:idStr];
    }
    [self.activeFences removeAllObjects];
    [self.activePolygonIds removeAllObjects];
    self.lastProximityLat = NAN;
    self.lastProximityLon = NAN;
}

- (void)stopMonitoringRegionId:(NSString *)identifier {
    dispatch_async(dispatch_get_main_queue(), ^{
        for (CLRegion *reg in self.locationManager.monitoredRegions) {
            if ([reg.identifier isEqualToString:identifier]) {
                [self.locationManager stopMonitoringForRegion:reg];
            }
        }
    });
}

- (void)evaluateProximityLat:(double)lat lon:(double)lon force:(BOOL)force {
    double prox = fmax(100.0, self.config.geofenceProximityRadius);
    if (!force && !isnan(self.lastProximityLat)) {
        if ([BGGeoMath haversineMetersLat1:self.lastProximityLat lon1:self.lastProximityLon lat2:lat lon2:lon] < prox * 0.5) {
            return;
        }
    }
    self.lastProximityLat = lat;
    self.lastProximityLon = lon;

    NSArray<BGGeofenceRecord *> *all = [self.db getAllGeofences];
    NSMutableArray<NSDictionary *> *cands = [NSMutableArray array];
    for (BGGeofenceRecord *g in all) {
        double d = [BGGeoMath haversineMetersLat1:lat lon1:lon lat2:g.latitude lon2:g.longitude] - g.radius;
        if (d <= prox) [cands addObject:@{@"g": g, @"d": @(d)}];
    }
    [cands sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [a[@"d"] compare:b[@"d"]];
    }];

    NSMutableDictionary<NSString *, BGGeofenceRecord *> *desired = [NSMutableDictionary dictionary];
    NSInteger lim = MIN((NSInteger)cands.count, kMaxiOSMonitoredGeofences);
    for (NSInteger i = 0; i < lim; i++) {
        BGGeofenceRecord *g = cands[i][@"g"];
        desired[g.identifier] = g;
    }

    NSMutableArray<NSString *> *off = [NSMutableArray array];
    for (NSString *idStr in self.activeFences.allKeys) {
        if (!desired[idStr]) {
            [self cancelDwell:idStr];
            [self.activePolygonIds removeObject:idStr];
            [self.activeFences removeObjectForKey:idStr];
            [self stopMonitoringRegionId:idStr];
            [off addObject:idStr];
        }
    }

    NSMutableArray<NSDictionary *> *on = [NSMutableArray array];
    for (BGGeofenceRecord *g in desired.allValues) {
        if (!self.activeFences[g.identifier]) {
            self.activeFences[g.identifier] = g;
            [on addObject:[g toDictionary]];
            CLCircularRegion *reg = [[CLCircularRegion alloc] initWithCenter:CLLocationCoordinate2DMake(g.latitude, g.longitude)
                                                                      radius:fmax(g.radius, 10.0)
                                                                  identifier:g.identifier];
            reg.notifyOnEntry = YES;
            reg.notifyOnExit = YES;
            dispatch_async(dispatch_get_main_queue(), ^{
                [self.locationManager startMonitoringForRegion:reg];
            });
        } else {
            self.activeFences[g.identifier] = g;
        }
    }
    if (on.count > 0 || off.count > 0) {
        [[BGGeoEventBus sharedInstance] emit:BGEventGeofencesChange payload:@{@"on": on, @"off": off}];
    }
}

- (void)evaluateGeofencesForLocation:(CLLocation *)loc {
    [self evaluateProximityLat:loc.coordinate.latitude lon:loc.coordinate.longitude force:NO];
    for (BGGeofenceRecord *g in self.activeFences.allValues) {
        double d = [BGGeoMath haversineMetersLat1:loc.coordinate.latitude lon1:loc.coordinate.longitude lat2:g.latitude lon2:g.longitude];
        BOOL inCircle = (d <= g.radius);
        if ([g isPolygon]) {
            if (inCircle) {
                [self.activePolygonIds addObject:g.identifier];
                BGPolygonHit hit = [BGGeoMath evaluateLocationInPolygonLat:loc.coordinate.latitude
                                                                       lon:loc.coordinate.longitude
                                                                  accuracy:loc.horizontalAccuracy
                                                                  vertices:g.vertices];
                BOOL inside = hit.centerInside || hit.overlapRatio >= 0.5f;
                [self handleGeofenceTransition:g inside:inside location:loc];
            } else {
                [self.activePolygonIds removeObject:g.identifier];
                if (g.entryState == 1) [self handleGeofenceTransition:g inside:NO location:loc];
            }
        } else {
            [self handleGeofenceTransition:g inside:inCircle location:loc];
        }
    }
}

- (void)handleGeofenceTransition:(BGGeofenceRecord *)g inside:(BOOL)inside location:(CLLocation *)loc {
    NSInteger newState = inside ? 1 : 0;
    if (g.entryState == newState) return;
    // GeofenceExitFilter 
    if (!inside && ![g isPolygon] && loc) {
        double acc = MAX(0.0, loc.horizontalAccuracy);
        if (acc >= 200.0) {
            [self.db logLevel:4 tag:@"GeofenceExitFilter" message:[NSString stringWithFormat:@"Deferred untrusted EXIT for %@ (awfulAccuracy=%.1fm)", g.identifier, acc]];
            return;
        }
        double dist = [BGGeoMath haversineMetersLat1:loc.coordinate.latitude lon1:loc.coordinate.longitude lat2:g.latitude lon2:g.longitude];
        double outsideBy = (dist - g.radius) - MAX(50.0, acc);
        if (outsideBy >= 300.0) {
            [self.db logLevel:4 tag:@"GeofenceExitFilter" message:[NSString stringWithFormat:@"Deferred untrusted EXIT for %@ (wildlyOutside=%.1fm)", g.identifier, outsideBy]];
            return;
        }
    }
    g.entryState = newState;
    g.hits += 1;
    g.stateUpdatedAt = [[NSDate date] timeIntervalSince1970];
    [self.db updateGeofenceRuntimeState:g.identifier hits:g.hits entryState:g.entryState updatedAt:g.stateUpdatedAt];

    if (inside) {
        if (g.notifyOnEntry) [self emitGeofence:g action:@"ENTER" location:loc];
        if (g.notifyOnDwell) [self startDwell:g location:loc];
    } else {
        [self cancelDwell:g.identifier];
        if (g.notifyOnExit) [self emitGeofence:g action:@"EXIT" location:loc];
    }
}

- (void)startDwell:(BGGeofenceRecord *)g location:(CLLocation *)loc {
    [self cancelDwell:g.identifier];
    NSTimeInterval delay = MAX(0, g.loiteringDelay) / 1000.0;
    dispatch_async(dispatch_get_main_queue(), ^{
        NSTimer *t = [NSTimer scheduledTimerWithTimeInterval:delay repeats:NO block:^(NSTimer * _Nonnull timer) {
            [self.dwellTimers removeObjectForKey:g.identifier];
            BGGeofenceRecord *cur = self.activeFences[g.identifier];
            if (cur && cur.entryState == 1) [self emitGeofence:cur action:@"DWELL" location:loc];
        }];
        self.dwellTimers[g.identifier] = t;
    });
}

- (void)cancelDwell:(NSString *)identifier {
    dispatch_async(dispatch_get_main_queue(), ^{
        NSTimer *t = self.dwellTimers[identifier];
        if (t) { [t invalidate]; [self.dwellTimers removeObjectForKey:identifier]; }
    });
}

- (void)emitGeofence:(BGGeofenceRecord *)g action:(NSString *)action location:(CLLocation *)loc {
    NSISO8601DateFormatter *iso = [[NSISO8601DateFormatter alloc] init];
    NSString *tsIso = [iso stringFromDate:loc.timestamp ?: [NSDate date]];
    NSMutableDictionary *trigger = [@{@"identifier": g.identifier, @"action": action, @"timestamp": tsIso} mutableCopy];
    if (g.extras) trigger[@"extras"] = g.extras;

    BOOL persist = (self.config.persistMode == 2 || self.config.persistMode == -1);
    NSDictionary *locDict = [self recordAndBuildLocation:loc event:@"geofence" persist:persist extrasOverride:g.extras geofenceTrigger:trigger];
    NSMutableDictionary *evt = [@{
        @"identifier": g.identifier,
        @"action": action,
        @"timestamp": tsIso,
        @"location": locDict,
        @"geofence": [g toDictionary]
    } mutableCopy];
    if (g.extras) evt[@"extras"] = g.extras;
    [self.db logLevel:3 tag:@"Geofence" message:[NSString stringWithFormat:@"%@ %@ (hits=%ld)", action, g.identifier, (long)g.hits]];
    [[BGGeoEventBus sharedInstance] emit:BGEventGeofence payload:evt];
}

#pragma mark - CLLocationManagerDelegate

- (void)locationManager:(CLLocationManager *)manager didUpdateLocations:(NSArray<CLLocation *> *)locations {
    CLLocation *loc = locations.lastObject;
    if (!loc || loc.horizontalAccuracy < 0) return;

    // Fulfill pending getCurrentPosition requests
    if (self.pendingPositionRequests.count > 0) {
        NSArray<BGCurrentPositionPending *> *snap = [self.pendingPositionRequests copy];
        for (BGCurrentPositionPending *req in snap) {
            if (!req.bestLocation || loc.horizontalAccuracy < req.bestLocation.horizontalAccuracy) {
                req.bestLocation = loc;
            }
            req.receivedSamples += 1;
            if (req.receivedSamples >= req.targetSamples) {
                [req.timeoutTimer invalidate];
                [self.pendingPositionRequests removeObject:req];
                self.lastLocation = req.bestLocation;
                if (self.config.enabled) {
                    [self evaluateGeofencesForLocation:req.bestLocation];
                }
                NSDictionary *dict = [self recordAndBuildLocation:req.bestLocation event:@"" persist:req.persist extrasOverride:req.extras geofenceTrigger:nil];
                req.completion(dict, nil);
            }
        }
        if (!self.config.enabled && self.watchers.count == 0 && self.pendingPositionRequests.count == 0) {
            [self stopUpdatingLocation];
        }
    }

    // Fulfill watchPosition requests
    if (self.watchers.count > 0) {
        NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
        NSArray<BGWatchRequest *> *wSnap;
        @synchronized (self.watchers) { wSnap = self.watchers.allValues; }
        for (BGWatchRequest *w in wSnap) {
            if ((now - w.lastDeliveredAt) >= w.intervalSec) {
                w.lastDeliveredAt = now;
                NSDictionary *locDict = [self recordAndBuildLocation:loc event:@"" persist:w.persist extrasOverride:w.extras geofenceTrigger:nil];
                [[BGGeoEventBus sharedInstance] emit:BGEventWatchPosition payload:@{@"watchId": @(w.watchId), @"location": locDict}];
            }
        }
    }

    if (!self.config.enabled) return;

    if (self.config.stopAfterElapsedMinutes > 0 && self.startedAt) {
        if ([[NSDate date] timeIntervalSinceDate:self.startedAt] / 60.0 >= self.config.stopAfterElapsedMinutes) {
            [self stop];
            return;
        }
    }

    if (!self.config.isMoving && self.config.trackingMode == 1 && self.stationaryRegion) {
        // StationaryDriftFilter 
        double acc = MAX(0.0, loc.horizontalAccuracy);
        double dist = [BGGeoMath haversineMetersLat1:self.stationaryRegion.center.latitude
                                                lon1:self.stationaryRegion.center.longitude
                                                lat2:loc.coordinate.latitude
                                                lon2:loc.coordinate.longitude];
        double effRadius = self.stationaryRegion.radius;
        BOOL poorAcc = (acc >= 500.0 || acc >= effRadius * 2.0);
        double minPossibleDist = MAX(0.0, dist - acc);
        if (!poorAcc && minPossibleDist >= effRadius) {
            [self changePace:YES];
            return;
        }
    }

    BGGeoLocationMetrics *metrics = [self.metricsPipeline computeFor:loc previous:self.lastLocation distanceFilter:self.currentDistanceFilter];
    BGGeoFilterResult *res = [self.trackingFilter evaluate:metrics];
    if (res.rejected) {
        NSDictionary *rejLoc = [self recordAndBuildLocation:loc event:@"" persist:NO extrasOverride:nil geofenceTrigger:nil];
        [[BGGeoEventBus sharedInstance] emit:BGEventLocationFilter payload:@{
            @"location": rejLoc,
            @"reason": res.reason ?: @"",
            @"accuracy": @(loc.horizontalAccuracy),
            @"accuracyThreshold": @([self.trackingFilter accuracyThreshold])
        }];
        return;
    }

    if (self.lastOdometerLocation) {
        BGGeoFilterResult *odoRes = [self.odometerFilter evaluate:metrics];
        if (!odoRes.rejected && odoRes.distance > 0.0) {
            self.config.odometer += odoRes.distance;
            [self.config commit];
        }
    }
    self.lastOdometerLocation = loc;
    self.lastLocation = loc;

    [self evaluateGeofencesForLocation:loc];

    if (self.config.isMoving && self.config.trackingMode == 1 && self.activePolygonIds.count == 0) {
        double nextDf = [self calculateDistanceFilterForSpeed:metrics.speed];
        if (fabs(nextDf - self.currentDistanceFilter) >= 5.0) {
            self.currentDistanceFilter = nextDf;
            self.locationManager.distanceFilter = nextDf;
        }
    }

    if (self.config.isMoving && metrics.isStationary && !self.config.disableStopDetection) {
        __weak typeof(self) weakSelf = self;
        [self.motionDetector scheduleStopTimeout:^{
            __strong typeof(weakSelf) s = weakSelf;
            if (s && s.config.enabled && s.config.isMoving) [s changePace:NO];
        }];
    } else if (!metrics.isStationary) {
        [self.motionDetector resetStopTimeout];
    }

    if (self.config.trackingMode == 1) {
        BOOL persist = (self.config.persistMode == 2 || self.config.persistMode == 1);
        NSDictionary *locDict = [self recordAndBuildLocation:loc event:@"" persist:persist extrasOverride:nil geofenceTrigger:nil];
        [[BGGeoEventBus sharedInstance] emit:BGEventLocation payload:locDict];
    }
}

- (void)locationManager:(CLLocationManager *)manager didExitRegion:(CLRegion *)region {
    if (!self.config.enabled) return;
    if ([region.identifier isEqualToString:kStationaryRegionId]) {
        if (self.config.trackingMode == 0) {
            CLLocation *loc = self.locationManager.location;
            if (loc) {
                [self evaluateProximityLat:loc.coordinate.latitude lon:loc.coordinate.longitude force:YES];
                [self startMonitoringStationaryRegionAt:loc radius:fmax(150.0, self.config.geofenceProximityRadius * 0.5)];
            }
            return;
        }
        if (!self.config.isMoving && [self.motionDetector isTriggerActivityAllowed:self.motionDetector.currentActivityType]) {
            [self changePace:YES];
        }
        return;
    }
    BGGeofenceRecord *g = self.activeFences[region.identifier];
    if (g) {
        if ([g isPolygon]) {
            [self.activePolygonIds removeObject:g.identifier];
            if (self.activePolygonIds.count == 0 && !self.config.isMoving && self.watchers.count == 0) {
                [self stopUpdatingLocation];
            }
            if (g.entryState == 1) {
                CLLocation *loc = self.locationManager.location ?: [[CLLocation alloc] initWithLatitude:g.latitude longitude:g.longitude];
                [self handleGeofenceTransition:g inside:NO location:loc];
            }
        } else {
            CLLocation *loc = self.locationManager.location ?: [[CLLocation alloc] initWithLatitude:g.latitude longitude:g.longitude];
            [self handleGeofenceTransition:g inside:NO location:loc];
        }
    }
}

- (void)locationManager:(CLLocationManager *)manager didEnterRegion:(CLRegion *)region {
    if (!self.config.enabled) return;
    BGGeofenceRecord *g = self.activeFences[region.identifier];
    if (!g) return;
    if ([g isPolygon]) {
        [self.activePolygonIds addObject:g.identifier];
        [self startUpdatingLocation];
    } else {
        CLLocation *loc = self.locationManager.location ?: [[CLLocation alloc] initWithLatitude:g.latitude longitude:g.longitude];
        [self handleGeofenceTransition:g inside:YES location:loc];
    }
}

- (void)locationManagerDidChangeAuthorization:(CLLocationManager *)manager {
    NSDictionary *ps = [self getProviderState];
    [[BGGeoEventBus sharedInstance] emit:BGEventProviderChange payload:ps];
    if (self.pendingAuthCompletion) {
        NSInteger status = [ps[@"status"] integerValue];
        if (status != 0) {
            void (^cb)(NSInteger, BOOL) = self.pendingAuthCompletion;
            self.pendingAuthCompletion = nil;
            cb(status, status == 3 || status == 4);
        }
    }
}

#pragma mark - Permissions, Provider, System

- (void)requestPermission:(NSString *)selector completion:(void (^)(NSInteger, BOOL))completion {
    if ([selector isEqualToString:@"motion"]) {
        CMAuthorizationStatus cmStatus = [CMMotionActivityManager authorizationStatus];
        if (cmStatus == CMAuthorizationStatusAuthorized) {
            completion(3, YES);
        } else if (cmStatus == CMAuthorizationStatusDenied || cmStatus == CMAuthorizationStatusRestricted) {
            // iOS CoreMotion denial is strictly permanent -> DeniedAlways(5)
            completion(kAuthStatusDeniedAlways, NO);
        } else if ([CMMotionActivityManager isActivityAvailable]) {
            // Trigger iOS Motion & Fitness permission prompt via a lightweight query
            CMMotionActivityManager *mgr = [[CMMotionActivityManager alloc] init];
            NSDate *now = [NSDate date];
            [mgr queryActivityStartingFromDate:[now dateByAddingTimeInterval:-60]
                                        toDate:now
                                       toQueue:[NSOperationQueue mainQueue]
                                   withHandler:^(NSArray<CMMotionActivity *> * _Nullable activities, NSError * _Nullable error) {
                CMAuthorizationStatus updated = [CMMotionActivityManager authorizationStatus];
                if (updated == CMAuthorizationStatusAuthorized) {
                    completion(3, YES);
                } else if (updated == CMAuthorizationStatusDenied || updated == CMAuthorizationStatusRestricted) {
                    completion(kAuthStatusDeniedAlways, NO);
                } else {
                    completion(0, NO);
                }
            }];
        } else {
            completion(0, NO);
        }
        return;
    }
    CLAuthorizationStatus st = self.locationManager.authorizationStatus;
    if (st == kCLAuthorizationStatusAuthorizedAlways) {
        completion(3, YES);
        return;
    }
    if (st == kCLAuthorizationStatusAuthorizedWhenInUse && [self.config.locationAuthorizationRequest isEqualToString:@"WhenInUse"]) {
        completion(4, YES);
        return;
    }
    if (st == kCLAuthorizationStatusDenied || st == kCLAuthorizationStatusRestricted) {
        completion((NSInteger)st, NO);
        return;
    }
    self.pendingAuthCompletion = completion;
    dispatch_async(dispatch_get_main_queue(), ^{
        if ([self.config.locationAuthorizationRequest isEqualToString:@"WhenInUse"]) {
            [self.locationManager requestWhenInUseAuthorization];
        } else {
            [self.locationManager requestAlwaysAuthorization];
        }
    });
}

- (void)requestTemporaryFullAccuracy:(NSString *)purposeKey completion:(void (^)(NSInteger, NSError *))completion {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self.locationManager requestTemporaryFullAccuracyAuthorizationWithPurposeKey:purposeKey completion:^(NSError * _Nullable error) {
            NSInteger accAuth = (self.locationManager.accuracyAuthorization == CLAccuracyAuthorizationFullAccuracy) ? 0 : 1;
            completion(accAuth, error);
        }];
    });
}

- (NSDictionary *)getProviderState {
    CLAuthorizationStatus st = self.locationManager ? self.locationManager.authorizationStatus : kCLAuthorizationStatusNotDetermined;
    BOOL enabled = [CLLocationManager locationServicesEnabled];
    NSInteger accAuth = (self.locationManager && self.locationManager.accuracyAuthorization == CLAccuracyAuthorizationReducedAccuracy) ? 1 : 0;
    return @{
        @"enabled": @(enabled),
        @"status": @((NSInteger)st),
        @"gps": @(enabled),
        @"network": @(enabled),
        @"accuracyAuthorization": @(accAuth)
    };
}

- (BOOL)isPowerSaveMode {
    return [NSProcessInfo processInfo].isLowPowerModeEnabled;
}

- (NSDictionary *)getSensors {
    CMMotionManager *mm = [[CMMotionManager alloc] init];
    return @{
        @"platform": @"iOS",
        @"accelerometer": @(mm.isAccelerometerAvailable),
        @"gyroscope": @(mm.isGyroAvailable),
        @"magnetometer": @(mm.isMagnetometerAvailable),
        @"significant_motion": @([CMMotionActivityManager isActivityAvailable])
    };
}

- (NSDictionary *)getDeviceInfo {
    struct utsname sysInfo;
    uname(&sysInfo);
    NSString *model = [NSString stringWithCString:sysInfo.machine encoding:NSUTF8StringEncoding] ?: [UIDevice currentDevice].model;
    return @{
        @"model": model,
        @"manufacturer": @"Apple",
        @"version": [UIDevice currentDevice].systemVersion ?: @"",
        @"platform": @"iOS",
        @"framework": @"Flutter"
    };
}

- (BOOL)showSettings {
    NSURL *url = [NSURL URLWithString:UIApplicationOpenSettingsURLString];
    if (url && [[UIApplication sharedApplication] canOpenURL:url]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:nil];
        });
        return YES;
    }
    return NO;
}

#pragma mark - Serialization & RPC

- (NSDictionary *)recordAndBuildLocation:(CLLocation *)loc event:(NSString *)event persist:(BOOL)persist extrasOverride:(NSDictionary *)extrasOverride geofenceTrigger:(NSDictionary *)geofenceTrigger {
    NSString *uuid = [[NSUUID UUID] UUIDString];
    NSISO8601DateFormatter *iso = [[NSISO8601DateFormatter alloc] init];
    NSDate *ts = loc.timestamp ?: [NSDate date];
    NSString *tsIso = [iso stringFromDate:ts];

    [UIDevice currentDevice].batteryMonitoringEnabled = YES;
    float batLevel = [UIDevice currentDevice].batteryLevel;
    UIDeviceBatteryState batState = [UIDevice currentDevice].batteryState;
    BOOL charging = (batState == UIDeviceBatteryStateCharging || batState == UIDeviceBatteryStateFull);

    NSMutableDictionary *coords = [@{
        @"latitude": @(loc.coordinate.latitude),
        @"longitude": @(loc.coordinate.longitude),
        @"accuracy": @(loc.horizontalAccuracy),
        @"altitude": @(loc.altitude),
        @"ellipsoidal_altitude": @(loc.ellipsoidalAltitude),
        @"altitude_accuracy": @(loc.verticalAccuracy),
        @"heading": @(loc.course),
        @"heading_accuracy": @(loc.courseAccuracy),
        @"speed": @(loc.speed),
        @"speed_accuracy": @(loc.speedAccuracy)
    } mutableCopy];
    if (loc.floor) coords[@"floor"] = @(loc.floor.level);

    NSMutableDictionary *dict = [@{
        @"uuid": uuid,
        @"timestamp": tsIso,
        @"age": @(MAX(0, (long)([[NSDate date] timeIntervalSinceDate:ts] * 1000.0))),
        @"event": event ?: @"",
        @"is_moving": @(self.config.isMoving),
        @"odometer": @(self.config.odometer),
        @"odometer_error": @([self.odometerFilter accumulatedAccuracy]),
        @"coords": coords,
        @"activity": [self.motionDetector currentActivityDictionary],
        @"battery": @{@"level": @(batLevel), @"is_charging": @(charging)},
        @"mock": @(NO)
    } mutableCopy];

    NSMutableDictionary *mergedExtras = [self.config.extras mutableCopy] ?: [NSMutableDictionary dictionary];
    if (extrasOverride) [mergedExtras addEntriesFromDictionary:extrasOverride];
    if (mergedExtras.count > 0) dict[@"extras"] = mergedExtras;
    if (geofenceTrigger) dict[@"geofence"] = geofenceTrigger;

    if (persist) {
        NSData *d = [NSJSONSerialization dataWithJSONObject:dict options:0 error:nil];
        NSString *jsonStr = d ? ([[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] ?: @"{}") : @"{}";
        [self.db insertLocationUUID:uuid timestamp:tsIso jsonData:jsonStr];
        if (self.config.autoSync && self.config.url.length > 0) {
            [self.httpService flushForce:NO completion:nil];
        }
    }
    return dict;
}

- (void)executeRpcCommands:(NSArray *)commands {
    for (id item in commands) {
        if (![item isKindOfClass:[NSArray class]] || [(NSArray *)item count] == 0) continue;
        NSArray *cmd = (NSArray *)item;
        NSString *name = [NSString stringWithFormat:@"%@", cmd[0]];
        id arg = cmd.count > 1 ? cmd[1] : nil;
        if ([name isEqualToString:@"setConfig"] && [arg isKindOfClass:[NSDictionary class]]) [self setConfig:arg];
        else if ([name isEqualToString:@"stop"]) [self stop];
        else if ([name isEqualToString:@"start"]) [self start];
        else if ([name isEqualToString:@"startGeofences"]) [self startGeofences];
        else if ([name isEqualToString:@"changePace"]) {
            BOOL target = [arg boolValue];
            if (self.config.isMoving != target) [self changePace:target];
        }
        else if ([name isEqualToString:@"sync"]) [self.httpService flushForce:YES completion:nil];
        else if ([name isEqualToString:@"uploadLog"] && [arg isKindOfClass:[NSString class]]) {
            NSString *logTxt = [self.db getLogStartMs:0 endMs:0 limit:0 order:1];
            [self.httpService uploadLogToURL:arg logText:logTxt completion:^(BOOL ok) {}];
        }
    }
}

@end
