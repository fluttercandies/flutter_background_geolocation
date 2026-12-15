#import "BGGeoMotionDetector.h"
#import "BGGeoEventBus.h"
#import <CoreMotion/CoreMotion.h>

@interface BGGeoMotionDetector ()
@property (nonatomic, strong) BGGeoConfigStore *config;
@property (nonatomic, strong) CMMotionActivityManager *activityManager;
@property (nonatomic, strong) NSOperationQueue *motionQueue;
@property (nonatomic, copy) BGMotionStateBlock motionCallback;
@property (nonatomic, copy, readwrite) NSString *currentActivityType;
@property (nonatomic, assign, readwrite) NSInteger currentActivityConfidence;
@property (nonatomic, strong) NSTimer *stopTimeoutTimer;
@property (nonatomic, strong) NSTimer *motionTriggerTimer;
@property (nonatomic, assign) BOOL running;
@end

@implementation BGGeoMotionDetector

- (instancetype)initWithConfig:(BGGeoConfigStore *)config {
    self = [super init];
    if (self) {
        _config = config;
        _currentActivityType = @"unknown";
        _currentActivityConfidence = 100;
        _motionQueue = [[NSOperationQueue alloc] init];
        _motionQueue.maxConcurrentOperationCount = 1;
        if ([CMMotionActivityManager isActivityAvailable]) {
            _activityManager = [[CMMotionActivityManager alloc] init];
        }
    }
    return self;
}

- (NSDictionary *)currentActivityDictionary {
    return @{
        @"type": self.currentActivityType ?: @"unknown",
        @"confidence": @(self.currentActivityConfidence)
    };
}

- (void)startWithCallback:(BGMotionStateBlock)callback {
    if (self.running) return;
    self.motionCallback = callback;
    if (self.config.disableMotionActivityUpdates || !self.activityManager) return;
    self.running = YES;
    __weak typeof(self) weakSelf = self;
    // Seed initial activity from recent CoreMotion history (triggers prompt if undetermined & avoids staying "unknown")
    NSDate *now = [NSDate date];
    [self.activityManager queryActivityStartingFromDate:[now dateByAddingTimeInterval:-120]
                                                 toDate:now
                                                toQueue:self.motionQueue
                                            withHandler:^(NSArray<CMMotionActivity *> * _Nullable activities, NSError * _Nullable error) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf || !strongSelf.running || error || activities.count == 0) return;
        CMMotionActivity *latest = activities.lastObject;
        if (latest) {
            [strongSelf handleActivity:latest];
        }
    }];
    [self.activityManager startActivityUpdatesToQueue:self.motionQueue withHandler:^(CMMotionActivity * _Nullable activity) {
        if (!activity) return;
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        [strongSelf handleActivity:activity];
    }];
}

- (void)stop {
    self.running = NO;
    [self cancelTimers];
    if (self.activityManager) {
        [self.activityManager stopActivityUpdates];
    }
}

- (void)cancelTimers {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self.stopTimeoutTimer invalidate];
        self.stopTimeoutTimer = nil;
        [self.motionTriggerTimer invalidate];
        self.motionTriggerTimer = nil;
    });
}

- (void)scheduleStopTimeout:(dispatch_block_t)onStopConfirmed {
    if (self.config.disableStopDetection) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.stopTimeoutTimer.isValid) return;
        NSTimeInterval totalSec = MAX(MAX(0, self.config.stopTimeout), MAX(0, self.config.stopDetectionDelay)) * 60.0;
        if (totalSec <= 0) {
            onStopConfirmed();
            return;
        }
        self.stopTimeoutTimer = [NSTimer scheduledTimerWithTimeInterval:totalSec repeats:NO block:^(NSTimer * _Nonnull timer) {
            self.stopTimeoutTimer = nil;
            onStopConfirmed();
        }];
    });
}

- (void)resetStopTimeout {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self.stopTimeoutTimer invalidate];
        self.stopTimeoutTimer = nil;
    });
}

- (BOOL)isTriggerActivityAllowed:(NSString *)activityType {
    NSString *raw = [self.config.triggerActivities stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (raw.length == 0) return YES;
    for (NSString *part in [raw.lowercaseString componentsSeparatedByString:@","]) {
        if ([[part stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]] isEqualToString:activityType.lowercaseString]) {
            return YES;
        }
    }
    return NO;
}

- (void)handleActivity:(CMMotionActivity *)act {
    NSString *type = @"unknown";
    if (act.automotive) type = @"in_vehicle";
    else if (act.cycling) type = @"on_bicycle";
    else if (act.running) type = @"running";
    else if (act.walking) type = @"walking";
    else if (act.stationary) type = @"still";

    NSInteger conf = 50;
    if (act.confidence == CMMotionActivityConfidenceHigh) conf = 100;
    else if (act.confidence == CMMotionActivityConfidenceMedium) conf = 75;
    else conf = 25;

    NSString *prev = self.currentActivityType;
    self.currentActivityType = type;
    self.currentActivityConfidence = conf;
    if (![prev isEqualToString:type]) {
        [[BGGeoEventBus sharedInstance] emit:BGEventActivityChange payload:@{
            @"activity": type ?: @"unknown",
            @"type": type ?: @"unknown",
            @"confidence": @(conf)
        }];
    }

    if (conf < self.config.minimumActivityRecognitionConfidence) return;
    if ([type isEqualToString:@"still"]) {
        if (self.config.isMoving && !self.config.disableStopDetection) {
            [self scheduleStopTimeout:^{
                if (self.motionCallback) self.motionCallback(NO);
            }];
        }
    } else if (![type isEqualToString:@"unknown"]) {
        [self resetStopTimeout];
        if (!self.config.isMoving && [self isTriggerActivityAllowed:type]) {
            NSTimeInterval delaySec = MAX(0, self.config.motionTriggerDelay) / 1000.0;
            dispatch_async(dispatch_get_main_queue(), ^{
                if (delaySec > 0) {
                    if (!self.motionTriggerTimer.isValid) {
                        self.motionTriggerTimer = [NSTimer scheduledTimerWithTimeInterval:delaySec repeats:NO block:^(NSTimer * _Nonnull timer) {
                            self.motionTriggerTimer = nil;
                            if (self.motionCallback && ![self.currentActivityType isEqualToString:@"still"]) {
                                self.motionCallback(YES);
                            }
                        }];
                    }
                } else if (self.motionCallback) {
                    self.motionCallback(YES);
                }
            });
        }
    }
}

@end
