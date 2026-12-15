#import "BGGeoScheduler.h"

@interface BGScheduleRule : NSObject
@property (nonatomic, strong) NSMutableArray<NSNumber *> *days;
@property (nonatomic, assign) BOOL isLiteralDate;
@property (nonatomic, assign) NSInteger onYear, onMonth, onDay, offYear, offMonth, offDay;
@property (nonatomic, assign) NSInteger onHour, onMinute, offHour, offMinute;
@property (nonatomic, assign) NSInteger trackingMode;
+ (nullable instancetype)parse:(NSString *)raw;
- (BOOL)isActiveAt:(NSDate *)now;
@end

@implementation BGScheduleRule
+ (instancetype)parse:(NSString *)raw {
    NSString *trimmed = [raw stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSArray<NSString *> *parts = [trimmed componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    NSMutableArray<NSString *> *clean = [NSMutableArray array];
    for (NSString *p in parts) if (p.length > 0) [clean addObject:p];
    if (clean.count < 2) return nil;

    BGScheduleRule *r = [[BGScheduleRule alloc] init];
    r.days = [NSMutableArray array];
    r.trackingMode = 1;
    NSRegularExpression *dateRx = [NSRegularExpression regularExpressionWithPattern:@"^\\d{4}-\\d{2}-\\d{2}" options:0 error:nil];
    NSString *timeRange = clean[1];

    if ([dateRx numberOfMatchesInString:clean[0] options:0 range:NSMakeRange(0, clean[0].length)] > 0) {
        r.isLiteralDate = YES;
        NSArray<NSString *> *onT = [clean[0] componentsSeparatedByString:@"-"];
        r.onYear = onT[0].integerValue; r.onMonth = onT[1].integerValue; r.onDay = onT[2].integerValue;
        if ([dateRx numberOfMatchesInString:clean[1] options:0 range:NSMakeRange(0, clean[1].length)] > 0) {
            NSArray<NSString *> *offT = [clean[1] componentsSeparatedByString:@"-"];
            r.offYear = offT[0].integerValue; r.offMonth = offT[1].integerValue; r.offDay = offT[2].integerValue;
            timeRange = [NSString stringWithFormat:@"%@-%@", onT.count > 3 ? onT[3] : @"00:00", offT.count > 3 ? offT[3] : @"23:59"];
        } else {
            r.offYear = r.onYear; r.offMonth = r.onMonth; r.offDay = r.onDay;
        }
    } else if ([clean[0] containsString:@"-"]) {
        NSArray<NSString *> *rng = [clean[0] componentsSeparatedByString:@"-"];
        for (NSInteger d = rng[0].integerValue; d <= rng[1].integerValue; d++) [r.days addObject:@(d)];
    } else {
        for (NSString *s in [clean[0] componentsSeparatedByString:@","]) [r.days addObject:@(s.integerValue)];
    }

    NSArray<NSString *> *hm = [timeRange componentsSeparatedByString:@"-"];
    if (hm.count < 2) return nil;
    NSArray<NSString *> *onHm = [hm[0] componentsSeparatedByString:@":"];
    NSArray<NSString *> *offHm = [hm[1] componentsSeparatedByString:@":"];
    r.onHour = onHm[0].integerValue; r.onMinute = onHm.count > 1 ? onHm[1].integerValue : 0;
    r.offHour = offHm[0].integerValue; r.offMinute = offHm.count > 1 ? offHm[1].integerValue : 0;
    if (clean.count > 2 && [clean[2].lowercaseString containsString:@"geofence"]) r.trackingMode = 0;
    return r;
}

- (BOOL)isActiveAt:(NSDate *)now {
    NSCalendar *cal = [NSCalendar calendarWithIdentifier:NSCalendarIdentifierGregorian];
    if (self.isLiteralDate) {
        NSDateComponents *c1 = [[NSDateComponents alloc] init];
        c1.year = self.onYear; c1.month = self.onMonth; c1.day = self.onDay; c1.hour = self.onHour; c1.minute = self.onMinute;
        NSDateComponents *c2 = [[NSDateComponents alloc] init];
        c2.year = self.offYear; c2.month = self.offMonth; c2.day = self.offDay; c2.hour = self.offHour; c2.minute = self.offMinute;
        NSDate *onDate = [cal dateFromComponents:c1];
        NSDate *offDate = [cal dateFromComponents:c2];
        if ([offDate compare:onDate] == NSOrderedAscending) offDate = [offDate dateByAddingTimeInterval:86400];
        return ([now compare:onDate] != NSOrderedAscending && [now compare:offDate] == NSOrderedAscending);
    }
    NSDateComponents *dc = [cal components:NSCalendarUnitWeekday | NSCalendarUnitHour | NSCalendarUnitMinute fromDate:now];
    if (![self.days containsObject:@(dc.weekday)]) return NO;
    NSInteger nowMin = dc.hour * 60 + dc.minute;
    NSInteger onMin = self.onHour * 60 + self.onMinute;
    NSInteger offMin = self.offHour * 60 + self.offMinute;
    return offMin >= onMin ? (nowMin >= onMin && nowMin < offMin) : (nowMin >= onMin || nowMin < offMin);
}
@end

@interface BGGeoScheduler ()
@property (nonatomic, strong) BGGeoConfigStore *config;
@property (nonatomic, strong) NSMutableArray<BGScheduleRule *> *rules;
@property (nonatomic, copy) BGScheduleTransitionBlock scheduleCallback;
@property (nonatomic, strong) NSTimer *scheduleTimer;
@property (nonatomic, strong) NSTimer *heartbeatTimer;
@property (nonatomic, strong, nullable) NSNumber *lastActive;
@end

@implementation BGGeoScheduler

- (instancetype)initWithConfig:(BGGeoConfigStore *)config {
    self = [super init];
    if (self) {
        _config = config;
        _rules = [NSMutableArray array];
    }
    return self;
}

- (BOOL)startScheduleWithCallback:(BGScheduleTransitionBlock)callback {
    if (self.config.schedule.count == 0) return NO;
    [self.rules removeAllObjects];
    for (NSString *raw in self.config.schedule) {
        BGScheduleRule *r = [BGScheduleRule parse:raw];
        if (r) [self.rules addObject:r];
    }
    if (self.rules.count == 0) return NO;
    self.scheduleCallback = callback;
    self.lastActive = nil;
    self.config.schedulerEnabled = YES;
    [self.config commit];

    dispatch_async(dispatch_get_main_queue(), ^{
        [self evaluateScheduleNow];
        [self.scheduleTimer invalidate];
        self.scheduleTimer = [NSTimer scheduledTimerWithTimeInterval:30.0 target:self selector:@selector(evaluateScheduleNow) userInfo:nil repeats:YES];
    });
    return YES;
}

- (void)stopSchedule {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self.scheduleTimer invalidate];
        self.scheduleTimer = nil;
    });
    [self.rules removeAllObjects];
    self.scheduleCallback = nil;
    self.lastActive = nil;
    self.config.schedulerEnabled = NO;
    [self.config commit];
}

- (void)evaluateScheduleNow {
    NSDate *now = [NSDate date];
    BGScheduleRule *matched = nil;
    for (BGScheduleRule *r in self.rules) {
        if ([r isActiveAt:now]) { matched = r; break; }
    }
    BOOL active = (matched != nil);
    NSInteger mode = matched ? matched.trackingMode : 1;
    if (!self.lastActive || self.lastActive.boolValue != active) {
        self.lastActive = @(active);
        if (self.scheduleCallback) self.scheduleCallback(active, mode);
    }
}

- (void)startHeartbeatWithCallback:(dispatch_block_t)callback {
    [self stopHeartbeat];
    if (self.config.heartbeatInterval <= 0) return;
    NSTimeInterval interval = MAX(1.0, self.config.heartbeatInterval);
    dispatch_async(dispatch_get_main_queue(), ^{
        self.heartbeatTimer = [NSTimer scheduledTimerWithTimeInterval:interval repeats:YES block:^(NSTimer * _Nonnull timer) {
            callback();
        }];
    });
}

- (void)stopHeartbeat {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self.heartbeatTimer invalidate];
        self.heartbeatTimer = nil;
    });
}

@end
