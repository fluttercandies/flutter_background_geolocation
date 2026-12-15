#import "BGGeoEventBus.h"

NSString *const BGEventLocation = @"location";
NSString *const BGEventMotionChange = @"motionchange";
NSString *const BGEventLocationFilter = @"locationfilter";
NSString *const BGEventActivityChange = @"activitychange";
NSString *const BGEventProviderChange = @"providerchange";
NSString *const BGEventGeofencesChange = @"geofenceschange";
NSString *const BGEventGeofence = @"geofence";
NSString *const BGEventHeartbeat = @"heartbeat";
NSString *const BGEventHttp = @"http";
NSString *const BGEventSchedule = @"schedule";
NSString *const BGEventPowerSaveChange = @"powersavechange";
NSString *const BGEventConnectivityChange = @"connectivitychange";
NSString *const BGEventEnabledChange = @"enabledchange";
NSString *const BGEventNotificationAction = @"notificationaction";
NSString *const BGEventAuthorization = @"authorization";
NSString *const BGEventWatchPosition = @"watchPosition";

@interface BGGeoEventBus ()
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSMutableDictionary<NSString *, BGEventHandler> *> *handlers;
@property (nonatomic, assign) NSUInteger seq;
@end

@implementation BGGeoEventBus

+ (instancetype)sharedInstance {
    static BGGeoEventBus *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[BGGeoEventBus alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _handlers = [NSMutableDictionary dictionary];
        _seq = 0;
    }
    return self;
}

- (NSString *)on:(NSString *)event handler:(BGEventHandler)handler {
    @synchronized (self) {
        self.seq += 1;
        NSString *token = [NSString stringWithFormat:@"%@_%lu", event, (unsigned long)self.seq];
        NSMutableDictionary<NSString *, BGEventHandler> *bucket = self.handlers[event];
        if (!bucket) {
            bucket = [NSMutableDictionary dictionary];
            self.handlers[event] = bucket;
        }
        bucket[token] = [handler copy];
        return token;
    }
}

- (void)off:(NSString *)event token:(NSString *)token {
    @synchronized (self) {
        NSMutableDictionary<NSString *, BGEventHandler> *bucket = self.handlers[event];
        [bucket removeObjectForKey:token];
    }
}

- (void)emit:(NSString *)event payload:(id)payload {
    NSArray<BGEventHandler> *snapshot = nil;
    @synchronized (self) {
        NSDictionary<NSString *, BGEventHandler> *bucket = self.handlers[event];
        snapshot = bucket.allValues;
    }
    for (BGEventHandler h in snapshot) {
        dispatch_async(dispatch_get_main_queue(), ^{
            h(payload);
        });
    }
}

@end
