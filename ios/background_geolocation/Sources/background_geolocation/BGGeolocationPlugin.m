#import "./include/background_geolocation/BGGeolocationPlugin.h"
#import "./Engine/BGGeoEngine.h"
#import "./Engine/BGGeoEventBus.h"
#import <AudioToolbox/AudioToolbox.h>

static NSString *const PLUGIN_PATH = @"com.fluttercandies/background_geolocation";
static NSString *const METHOD_CHANNEL_NAME = @"methods";

@interface BGBusStreamHandler : NSObject<FlutterStreamHandler>
@property (nonatomic, copy) NSString *eventName;
@property (nonatomic, copy, nullable) NSString *token;
@property (nonatomic, copy, nullable) FlutterEventSink sink;
@end

@implementation BGBusStreamHandler
- (instancetype)initWithEventName:(NSString *)name {
    self = [super init];
    if (self) { _eventName = name; }
    return self;
}
- (FlutterError *)onListenWithArguments:(id)arguments eventSink:(FlutterEventSink)events {
    self.sink = events;
    __weak typeof(self) weakSelf = self;
    self.token = [[BGGeoEventBus sharedInstance] on:self.eventName handler:^(id payload) {
        if (weakSelf.sink) weakSelf.sink(payload);
    }];
    return nil;
}
- (FlutterError *)onCancelWithArguments:(id)arguments {
    if (self.token) {
        [[BGGeoEventBus sharedInstance] off:self.eventName token:self.token];
        self.token = nil;
    }
    self.sink = nil;
    return nil;
}
@end

@implementation BGGeolocationPlugin

+ (void)registerWithRegistrar:(NSObject<FlutterPluginRegistrar> *)registrar {
    NSString *path = [NSString stringWithFormat:@"%@/%@", PLUGIN_PATH, METHOD_CHANNEL_NAME];
    FlutterMethodChannel *channel = [FlutterMethodChannel methodChannelWithName:path binaryMessenger:[registrar messenger]];
    BGGeolocationPlugin *instance = [[BGGeolocationPlugin alloc] init];
    [registrar addMethodCallDelegate:instance channel:channel];

    NSArray<NSString *> *events = @[
        BGEventLocation, BGEventMotionChange, BGEventLocationFilter, BGEventActivityChange,
        BGEventProviderChange, BGEventGeofencesChange, BGEventGeofence, BGEventHeartbeat,
        BGEventHttp, BGEventSchedule, BGEventPowerSaveChange, BGEventConnectivityChange,
        BGEventEnabledChange, BGEventNotificationAction, BGEventAuthorization, BGEventWatchPosition
    ];
    for (NSString *evt in events) {
        NSString *evtPath = [NSString stringWithFormat:@"%@/events/%@", PLUGIN_PATH, evt];
        FlutterEventChannel *evChannel = [FlutterEventChannel eventChannelWithName:evtPath binaryMessenger:[registrar messenger]];
        [evChannel setStreamHandler:[[BGBusStreamHandler alloc] initWithEventName:evt]];
    }
}

- (void)handleMethodCall:(FlutterMethodCall *)call result:(FlutterResult)result {
    NSString *action = call.method;
    id args = call.arguments;
    BGGeoEngine *engine = [BGGeoEngine sharedInstance];

    if ([action isEqualToString:@"ready"]) {
        NSDictionary *params = [args isKindOfClass:[NSDictionary class]] ? args : nil;
        result([engine ready:params]);
    } else if ([action isEqualToString:@"reset"]) {
        NSDictionary *params = [args isKindOfClass:[NSDictionary class]] ? args : nil;
        result([engine reset:params]);
    } else if ([action isEqualToString:@"setConfig"]) {
        if (![args isKindOfClass:[NSDictionary class]]) {
            result([FlutterError errorWithCode:@"Invalid config map" message:@"Invalid config map" details:nil]);
            return;
        }
        result([engine setConfig:args]);
    } else if ([action isEqualToString:@"getState"]) {
        result([engine getState]);
    } else if ([action isEqualToString:@"start"]) {
        result([engine start]);
    } else if ([action isEqualToString:@"startGeofences"]) {
        result([engine startGeofences]);
    } else if ([action isEqualToString:@"stop"]) {
        result([engine stop]);
    } else if ([action isEqualToString:@"startSchedule"]) {
        NSString *err = nil;
        NSDictionary *st = [engine startScheduleWithError:&err];
        if (!st) result([FlutterError errorWithCode:err message:err details:nil]);
        else result(st);
    } else if ([action isEqualToString:@"stopSchedule"]) {
        result([engine stopSchedule]);
    } else if ([action isEqualToString:@"changePace"]) {
        BOOL moving = [args boolValue];
        [engine changePace:moving];
        result([engine getState]);
    } else if ([action isEqualToString:@"getCurrentPosition"]) {
        NSDictionary *opts = [args isKindOfClass:[NSDictionary class]] ? args : nil;
        [engine getCurrentPosition:opts completion:^(NSDictionary *loc, NSString *errCode) {
            if (errCode) result([FlutterError errorWithCode:errCode message:nil details:nil]);
            else result(loc);
        }];
    } else if ([action isEqualToString:@"watchPosition"]) {
        NSDictionary *opts = [args isKindOfClass:[NSDictionary class]] ? args : nil;
        result(@([engine watchPosition:opts]));
    } else if ([action isEqualToString:@"stopWatchPosition"]) {
        [engine stopWatchPosition:[args integerValue]];
        result(@(YES));
    } else if ([action isEqualToString:@"getOdometer"]) {
        result(@(engine.config.odometer));
    } else if ([action isEqualToString:@"setOdometer"]) {
        [engine setOdometer:[args doubleValue] completion:^(NSDictionary *loc) {
            result(loc);
        }];
    } else if ([action isEqualToString:@"getLocations"]) {
        NSInteger limit = -1, offset = 0;
        NSString *order = nil;
        if ([args isKindOfClass:[NSDictionary class]]) {
            NSDictionary *q = args;
            if (q[@"limit"]) limit = [q[@"limit"] integerValue];
            if (q[@"offset"]) offset = [q[@"offset"] integerValue];
            if (q[@"page"] && limit > 0) offset = (MAX(1, [q[@"page"] integerValue]) - 1) * limit;
            if ([q[@"order"] isKindOfClass:[NSString class]]) order = q[@"order"];
        }
        result([engine.db getLocationsWithLimit:limit offset:offset order:order]);
    } else if ([action isEqualToString:@"insertLocation"]) {
        if (![args isKindOfClass:[NSDictionary class]]) {
            NSString *m = @"insertLocation params must contain location.timestamp";
            result([FlutterError errorWithCode:m message:m details:nil]);
            return;
        }
        NSString *err = nil;
        NSString *uuid = [engine insertLocation:args error:&err];
        if (!uuid) result([FlutterError errorWithCode:err message:err details:nil]);
        else result(uuid);
    } else if ([action isEqualToString:@"getCount"]) {
        result(@([engine.db getLocationCount]));
    } else if ([action isEqualToString:@"destroyLocations"]) {
        result(@([engine.db destroyLocations]));
    } else if ([action isEqualToString:@"destroyLocation"]) {
        BOOL ok = [engine.db destroyLocation:[args isKindOfClass:[NSString class]] ? args : @""];
        if (!ok) result([FlutterError errorWithCode:@"Failed to destroy location" message:@"Failed to destroy location" details:nil]);
        else result(@(YES));
    } else if ([action isEqualToString:@"sync"]) {
        [engine.httpService flushForce:YES completion:^(NSArray<NSDictionary *> *locs, NSString *err) {
            if (err) result([FlutterError errorWithCode:err message:err details:nil]);
            else result(locs ?: @[]);
        }];
    } else if ([action isEqualToString:@"addGeofence"]) {
        NSString *err = nil;
        if ([args isKindOfClass:[NSDictionary class]] && [engine addGeofence:args error:&err]) result(@(YES));
        else result([FlutterError errorWithCode:err ?: @"Invalid geofence" message:err ?: @"Invalid geofence" details:nil]);
    } else if ([action isEqualToString:@"addGeofences"]) {
        NSString *err = nil;
        if ([args isKindOfClass:[NSArray class]] && [engine addGeofences:args error:&err]) result(@(YES));
        else result([FlutterError errorWithCode:err ?: @"No Geofences provided" message:err ?: @"No Geofences provided" details:nil]);
    } else if ([action isEqualToString:@"removeGeofence"]) {
        [engine removeGeofence:[args isKindOfClass:[NSString class]] ? args : @""];
        result(@(YES));
    } else if ([action isEqualToString:@"removeGeofences"]) {
        [engine removeGeofences:[args isKindOfClass:[NSArray class]] ? args : nil];
        result(@(YES));
    } else if ([action isEqualToString:@"getGeofences"]) {
        result([engine getGeofences]);
    } else if ([action isEqualToString:@"getGeofence"]) {
        NSDictionary *g = [engine getGeofence:[args isKindOfClass:[NSString class]] ? args : @""];
        if (!g) result([FlutterError errorWithCode:@"404" message:@"404" details:nil]);
        else result(g);
    } else if ([action isEqualToString:@"geofenceExists"]) {
        result(@([engine.db geofenceExists:[args isKindOfClass:[NSString class]] ? args : @""]));
    } else if ([action isEqualToString:@"startBackgroundTask"]) {
        result(@([engine.bgManager createBackgroundTask]));
    } else if ([action isEqualToString:@"finish"]) {
        NSUInteger tid = [args unsignedIntegerValue];
        [engine.bgManager stopBackgroundTask:tid];
        result(@(tid));
    } else if ([action isEqualToString:@"registerHeadlessTask"] || [action isEqualToString:@"initialized"] || [action isEqualToString:@"registerPlugin"]) {
        result(@(YES));
    } else if ([action isEqualToString:@"requestPermission"]) {
        NSString *sel = [args isKindOfClass:[NSString class]] ? args : nil;
        [engine requestPermission:sel completion:^(NSInteger status, BOOL granted) {
            if (granted) result(@(status));
            else result([FlutterError errorWithCode:@"DENIED" message:nil details:@(status)]);
        }];
    } else if ([action isEqualToString:@"requestTemporaryFullAccuracy"]) {
        NSString *purpose = [args isKindOfClass:[NSString class]] ? args : @"";
        [engine requestTemporaryFullAccuracy:purpose completion:^(NSInteger accAuth, NSError *error) {
            if (error) result([FlutterError errorWithCode:error.localizedDescription message:error.localizedDescription details:nil]);
            else result(@(accAuth));
        }];
    } else if ([action isEqualToString:@"getProviderState"]) {
        result([engine getProviderState]);
    } else if ([action isEqualToString:@"isPowerSaveMode"]) {
        result(@([engine isPowerSaveMode]));
    } else if ([action isEqualToString:@"isIgnoringBatteryOptimizations"]) {
        result(@(YES));
    } else if ([action isEqualToString:@"requestSettings"]) {
        NSMutableDictionary *d = [[engine getDeviceInfo] mutableCopy];
        d[@"seen"] = @(NO);
        d[@"lastSeenAt"] = @(0);
        result(d);
    } else if ([action isEqualToString:@"showSettings"]) {
        result(@([engine showSettings]));
    } else if ([action isEqualToString:@"getSensors"]) {
        result([engine getSensors]);
    } else if ([action isEqualToString:@"getDeviceInfo"]) {
        result([engine getDeviceInfo]);
    } else if ([action isEqualToString:@"getLog"]) {
        long long startMs = 0, endMs = 0; NSInteger limit = 0, order = 1;
        if ([args isKindOfClass:[NSDictionary class]]) {
            if (args[@"start"]) startMs = [args[@"start"] longLongValue];
            if (args[@"end"]) endMs = [args[@"end"] longLongValue];
            if (args[@"limit"]) limit = [args[@"limit"] integerValue];
            if (args[@"order"]) order = [args[@"order"] integerValue];
        }
        result([engine.db getLogStartMs:startMs endMs:endMs limit:limit order:order]);
    } else if ([action isEqualToString:@"destroyLog"]) {
        result(@([engine.db destroyLog]));
    } else if ([action isEqualToString:@"uploadLog"]) {
        if (![args isKindOfClass:[NSArray class]] || [(NSArray *)args count] == 0) {
            result([FlutterError errorWithCode:@"uploadLog requires url" message:@"uploadLog requires url" details:nil]);
            return;
        }
        NSString *url = [NSString stringWithFormat:@"%@", args[0]];
        NSString *logTxt = [engine.db getLogStartMs:0 endMs:0 limit:0 order:1];
        [engine.httpService uploadLogToURL:url logText:logTxt completion:^(BOOL ok) {
            if (ok) result(@(YES));
            else result([FlutterError errorWithCode:@"Failed to upload log" message:@"Failed to upload log" details:nil]);
        }];
    } else if ([action isEqualToString:@"emailLog"]) {
        NSString *m = @"emailLog requires a mail composer; use uploadLog or getLog";
        result([FlutterError errorWithCode:m message:m details:nil]);
    } else if ([action isEqualToString:@"log"]) {
        if ([args isKindOfClass:[NSArray class]] && [(NSArray *)args count] >= 2) {
            NSString *lvl = [[NSString stringWithFormat:@"%@", args[0]] lowercaseString];
            NSInteger l = [lvl isEqualToString:@"error"] ? 1 : ([lvl isEqualToString:@"warn"] ? 2 : ([lvl isEqualToString:@"debug"] ? 4 : 3));
            [engine.db logLevel:l tag:@"Dart" message:[NSString stringWithFormat:@"%@", args[1]]];
        }
        result(@(YES));
    } else if ([action isEqualToString:@"playSound"]) {
        AudioServicesPlaySystemSound((SystemSoundID)[args unsignedIntValue]);
        result(@(YES));
    } else {
        result(FlutterMethodNotImplemented);
    }
}

@end
