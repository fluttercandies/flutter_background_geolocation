#import "BGGeoBackgroundTaskManager.h"
#import <CoreLocation/CoreLocation.h>

@interface BGGeoBackgroundTaskManager () <CLLocationManagerDelegate>
@property (nonatomic, strong) BGGeoConfigStore *config;
@property (nonatomic, strong) CLLocationManager *keepAliveManager;
@property (nonatomic, strong) NSMutableSet<NSNumber *> *backgroundTasks;
@property (nonatomic, strong) NSMutableSet<NSNumber *> *preventSuspendTasks;
@property (nonatomic, strong) NSTimer *preventSuspendTimer;
@property (nonatomic, strong) NSTimer *acquisitionBufferTimer;
@property (nonatomic, assign) BOOL isKeepAliveActive;
@property (nonatomic, assign) BOOL isPulsing;
@end

@implementation BGGeoBackgroundTaskManager

- (instancetype)initWithConfig:(BGGeoConfigStore *)config {
    self = [super init];
    if (self) {
        _config = config;
        _backgroundTasks = [NSMutableSet set];
        _preventSuspendTasks = [NSMutableSet set];
        dispatch_async(dispatch_get_main_queue(), ^{
            self.keepAliveManager = [[CLLocationManager alloc] init];
            self.keepAliveManager.delegate = self;
            self.keepAliveManager.allowsBackgroundLocationUpdates = YES;
            self.keepAliveManager.pausesLocationUpdatesAutomatically = NO;
        });
    }
    return self;
}

- (UIBackgroundTaskIdentifier)createBackgroundTask {
    __block UIBackgroundTaskIdentifier taskId = UIBackgroundTaskInvalid;
    taskId = [[UIApplication sharedApplication] beginBackgroundTaskWithExpirationHandler:^{
        [self stopBackgroundTask:taskId];
    }];
    if (taskId != UIBackgroundTaskInvalid) {
        @synchronized (self.backgroundTasks) {
            [self.backgroundTasks addObject:@(taskId)];
        }
    }
    return taskId;
}

- (void)stopBackgroundTask:(UIBackgroundTaskIdentifier)taskId {
    if (taskId == UIBackgroundTaskInvalid) return;
    BOOL existed = NO;
    @synchronized (self.backgroundTasks) {
        existed = [self.backgroundTasks containsObject:@(taskId)];
        [self.backgroundTasks removeObject:@(taskId)];
    }
    if (existed) {
        [[UIApplication sharedApplication] endBackgroundTask:taskId];
    }
}

- (UIBackgroundTaskIdentifier)startPreventSuspend {
    UIBackgroundTaskIdentifier tid = [self createBackgroundTask];
    @synchronized (self.preventSuspendTasks) {
        [self.preventSuspendTasks addObject:@(tid)];
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        [self startKeepAlive];
        [self pleaseStayAwake];
    });
    return tid;
}

- (void)stopPreventSuspend:(UIBackgroundTaskIdentifier)taskId {
    @synchronized (self.preventSuspendTasks) {
        [self.preventSuspendTasks removeObject:@(taskId)];
    }
    [self stopBackgroundTask:taskId];
    if (self.preventSuspendTasks.count == 0) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self stopKeepAlive];
            [self stopTimers];
        });
    }
}

- (void)stopAllPreventSuspend {
    NSArray<NSNumber *> *all;
    @synchronized (self.preventSuspendTasks) {
        all = self.preventSuspendTasks.allObjects;
        [self.preventSuspendTasks removeAllObjects];
    }
    for (NSNumber *n in all) {
        [self stopBackgroundTask:n.unsignedIntegerValue];
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        [self stopKeepAlive];
        [self stopTimers];
    });
}

// Start periodic background keep-alive timer
- (void)startKeepAlive {
    if (self.isKeepAliveActive || !self.keepAliveManager) return;
    self.isKeepAliveActive = YES;
    self.keepAliveManager.showsBackgroundLocationIndicator = self.config.showsBackgroundLocationIndicator;
    if (self.config.showsBackgroundLocationIndicator) {
        self.keepAliveManager.desiredAccuracy = kCLLocationAccuracyThreeKilometers;
        self.keepAliveManager.distanceFilter = 10000.0;
    } else {
        self.keepAliveManager.desiredAccuracy = kCLLocationAccuracyHundredMeters;
        self.keepAliveManager.distanceFilter = kCLDistanceFilterNone;
    }
    [self.keepAliveManager startUpdatingLocation];
}

- (void)stopKeepAlive {
    if (!self.isKeepAliveActive) return;
    self.isKeepAliveActive = NO;
    [self.keepAliveManager stopUpdatingLocation];
}

// Renew short-lived background execution window
- (void)pleaseStayAwake {
    if (self.preventSuspendTasks.count == 0) return;
    NSTimeInterval remaining = [UIApplication sharedApplication].backgroundTimeRemaining;
    if (remaining <= 180.0) {
        if (!self.preventSuspendTimer.isValid) {
            NSTimeInterval fireIn = fmax(2.0, remaining - 10.0);
            self.preventSuspendTimer = [NSTimer scheduledTimerWithTimeInterval:fireIn target:self selector:@selector(onPreventSuspendTimer) userInfo:nil repeats:NO];
        }
    } else if ([UIApplication sharedApplication].applicationState == UIApplicationStateBackground) {
        if (!self.preventSuspendTimer.isValid) {
            self.preventSuspendTimer = [NSTimer scheduledTimerWithTimeInterval:20.0 target:self selector:@selector(onPreventSuspendTimer) userInfo:nil repeats:NO];
        }
    }
}

// Periodic timer callback for preventSuspend
- (void)onPreventSuspendTimer {
    self.isPulsing = YES;
    if (!self.isKeepAliveActive && self.keepAliveManager) {
        [self.keepAliveManager startUpdatingLocation];
    }
}

// Acquire additional background execution time via UIApplication
- (void)acquireBackgroundTime {
    self.isPulsing = NO;
    if (!self.isKeepAliveActive) {
        [self.keepAliveManager stopUpdatingLocation];
    }
    [self.acquisitionBufferTimer invalidate];
    self.acquisitionBufferTimer = [NSTimer scheduledTimerWithTimeInterval:3.0 target:self selector:@selector(pleaseStayAwake) userInfo:nil repeats:NO];
}

- (void)stopTimers {
    [self.preventSuspendTimer invalidate];
    self.preventSuspendTimer = nil;
    [self.acquisitionBufferTimer invalidate];
    self.acquisitionBufferTimer = nil;
}

- (void)locationManager:(CLLocationManager *)manager didUpdateLocations:(NSArray<CLLocation *> *)locations {
    if (self.isPulsing) {
        [self acquireBackgroundTime];
    }
}

- (void)locationManager:(CLLocationManager *)manager didFailWithError:(NSError *)error {
    if (self.isPulsing) {
        [self acquireBackgroundTime];
    }
}

@end
