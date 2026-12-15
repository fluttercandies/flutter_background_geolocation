#import "BGGeoHttpService.h"
#import "BGGeoEventBus.h"
#import <Network/Network.h>

@interface BGGeoHttpService ()
@property (nonatomic, strong) BGGeoConfigStore *config;
@property (nonatomic, strong) BGGeoDataStore *db;
@property (nonatomic, strong) BGGeoBackgroundTaskManager *bgManager;
@property (nonatomic, copy) BGRpcHandlerBlock rpcHandler;
@property (nonatomic, strong) dispatch_queue_t syncQueue;
@property (nonatomic, assign) BOOL busy;
@property (nonatomic, assign) BOOL connected;
@property (nonatomic, assign) BOOL cellularOnly;
@property (nonatomic, strong) nw_path_monitor_t pathMonitor;
@end

@implementation BGGeoHttpService

- (instancetype)initWithConfig:(BGGeoConfigStore *)config dataStore:(BGGeoDataStore *)db backgroundManager:(BGGeoBackgroundTaskManager *)bgManager {
    self = [super init];
    if (self) {
        _config = config;
        _db = db;
        _bgManager = bgManager;
        _syncQueue = dispatch_queue_create("com.bggeo.http", DISPATCH_QUEUE_SERIAL);
        _connected = YES;
        _cellularOnly = NO;
    }
    return self;
}

- (void)startConnectivityMonitoring {
    if (self.pathMonitor) return;
    self.pathMonitor = nw_path_monitor_create();
    nw_path_monitor_set_queue(self.pathMonitor, self.syncQueue);
    __weak typeof(self) weakSelf = self;
    nw_path_monitor_set_update_handler(self.pathMonitor, ^(nw_path_t path) {
        __strong typeof(weakSelf) s = weakSelf;
        if (!s) return;
        BOOL isConn = (nw_path_get_status(path) == nw_path_status_satisfied);
        BOOL isCell = nw_path_uses_interface_type(path, nw_interface_type_cellular) &&
                      !nw_path_uses_interface_type(path, nw_interface_type_wifi);
        BOOL wasOffline = !s.connected;
        s.connected = isConn;
        s.cellularOnly = isCell;
        [[BGGeoEventBus sharedInstance] emit:BGEventConnectivityChange payload:@{@"connected": @(isConn)}];
        if (wasOffline && isConn && s.config.enabled && s.config.autoSync && s.config.url.length > 0) {
            [s flushForce:NO completion:nil];
        }
    });
    nw_path_monitor_start(self.pathMonitor);
}

- (void)stopConnectivityMonitoring {
    if (self.pathMonitor) {
        nw_path_monitor_cancel(self.pathMonitor);
        self.pathMonitor = nil;
    }
}

- (void)flushForce:(BOOL)force completion:(void (^)(NSArray<NSDictionary *> *, NSString *))completion {
    dispatch_async(self.syncQueue, ^{
        if (!self.connected) {
            if (completion) completion(nil, force ? @"HTTP_SERVICE_NO_CONNECTION" : nil);
            return;
        }
        if (self.config.url.length == 0) {
            if (completion) completion(@[], nil);
            return;
        }
        if (self.busy) {
            if (completion) completion(nil, force ? @"HTTP_SERVICE_BUSY" : nil);
            return;
        }
        if (!force && self.config.disableAutoSyncOnCellular && self.cellularOnly) {
            if (completion) completion(@[], nil);
            return;
        }
        if (!force && self.config.autoSyncThreshold > 0 && [self.db getLocationCount] < self.config.autoSyncThreshold) {
            if (completion) completion(@[], nil);
            return;
        }
        self.busy = YES;
        UIBackgroundTaskIdentifier bgId = [self.bgManager createBackgroundTask];
        NSMutableArray<NSDictionary *> *synced = [NSMutableArray array];
        [self flushNextInto:synced bgTaskId:bgId completion:completion];
    });
}

- (void)flushNextInto:(NSMutableArray<NSDictionary *> *)synced bgTaskId:(UIBackgroundTaskIdentifier)bgId completion:(void (^)(NSArray<NSDictionary *> *, NSString *))completion {
    NSInteger batchSize = self.config.batchSync ? (self.config.maxBatchSize > 0 ? self.config.maxBatchSize : 100) : 1;
    NSArray<BGStoredLocation *> *records = [self.db lockNextLocations:batchSize];
    if (records.count == 0) {
        self.busy = NO;
        [self.bgManager stopBackgroundTask:bgId];
        if (completion) completion(synced, nil);
        return;
    }
    [self uploadRecords:records allowRefresh:YES completion:^(BOOL ok) {
        dispatch_async(self.syncQueue, ^{
            if (ok) {
                for (BGStoredLocation *r in records) {
                    NSData *d = [r.jsonData dataUsingEncoding:NSUTF8StringEncoding];
                    id obj = d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:nil] : nil;
                    if ([obj isKindOfClass:[NSDictionary class]]) [synced addObject:obj];
                }
                [self flushNextInto:synced bgTaskId:bgId completion:completion];
            } else {
                self.busy = NO;
                [self.bgManager stopBackgroundTask:bgId];
                if (completion) completion(synced, nil);
            }
        });
    }];
}

- (void)uploadRecords:(NSArray<BGStoredLocation *> *)records allowRefresh:(BOOL)allowRefresh completion:(void (^)(BOOL ok))completion {
    NSMutableArray<NSNumber *> *ids = [NSMutableArray arrayWithCapacity:records.count];
    NSMutableArray *items = [NSMutableArray arrayWithCapacity:records.count];
    for (BGStoredLocation *r in records) {
        [ids addObject:@(r.rowId)];
        NSData *d = [r.jsonData dataUsingEncoding:NSUTF8StringEncoding];
        NSDictionary *obj = d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:nil] : nil;
        if ([obj isKindOfClass:[NSDictionary class]]) {
            NSString *tmpl = (obj[@"geofence"] && self.config.geofenceTemplate.length > 0) ? self.config.geofenceTemplate : self.config.locationTemplate;
            if (tmpl.length > 0) {
                NSString *rendered = [BGGeoDataStore renderTemplate:tmpl withLocation:obj];
                id parsed = [NSJSONSerialization JSONObjectWithData:[rendered dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
                [items addObject:parsed ?: rendered];
            } else {
                [items addObject:obj];
            }
        }
    }

    // httpRootProperty root-wrapping and merge semantics:
    // When rootProperty == ".", batchSync sends a raw JSON array; single mode merges params into the root object.
    NSString *root = self.config.httpRootProperty.length > 0 ? self.config.httpRootProperty : @"location";
    id rootPayload = nil;
    if ([root isEqualToString:@"."]) {
        if (self.config.batchSync) {
            rootPayload = items;
        } else {
            id firstItem = items.firstObject ?: @{};
            if ([firstItem isKindOfClass:[NSDictionary class]]) {
                NSMutableDictionary *merged = [self.config.params mutableCopy] ?: [NSMutableDictionary dictionary];
                [merged addEntriesFromDictionary:(NSDictionary *)firstItem];
                rootPayload = merged;
            } else {
                rootPayload = firstItem;
            }
        }
    } else {
        NSMutableDictionary *body = [self.config.params mutableCopy] ?: [NSMutableDictionary dictionary];
        body[root] = self.config.batchSync ? items : (items.firstObject ?: @{});
        rootPayload = body;
    }

    NSURL *url = [NSURL URLWithString:self.config.url];
    if (!url) {
        [self.db unlockLocations:ids];
        completion(NO);
        return;
    }
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
    req.HTTPMethod = [self.config.method.uppercaseString isEqualToString:@"PUT"] ? @"PUT" : @"POST";
    req.timeoutInterval = MAX(5.0, self.config.httpTimeout / 1000.0);
    [req setValue:@"application/json; charset=utf-8" forHTTPHeaderField:@"Content-Type"];
    [self.config.headers enumerateKeysAndObjectsUsingBlock:^(id key, id val, BOOL *stop) {
        [req setValue:[NSString stringWithFormat:@"%@", val] forHTTPHeaderField:[NSString stringWithFormat:@"%@", key]];
    }];
    if (self.config.authAccessToken.length > 0) {
        NSString *prefix = [self.config.authStrategy.uppercaseString isEqualToString:@"SAS"] ? @"SharedAccessSignature" : @"Bearer";
        [req setValue:[NSString stringWithFormat:@"%@ %@", prefix, self.config.authAccessToken] forHTTPHeaderField:@"Authorization"];
    }
    req.HTTPBody = [NSJSONSerialization dataWithJSONObject:rootPayload options:0 error:nil];

    NSURLSessionDataTask *task = [[NSURLSession sharedSession] dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSHTTPURLResponse *httpResp = (NSHTTPURLResponse *)response;
        NSInteger status = httpResp ? httpResp.statusCode : 0;
        NSString *text = data ? ([[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] ?: @"") : (error.localizedDescription ?: @"");
        BOOL ok = (error == nil && status >= 200 && status < 300);

        [[BGGeoEventBus sharedInstance] emit:BGEventHttp payload:@{
            @"status": @(status),
            @"success": @(ok),
            @"responseText": text
        }];

        if (ok) {
            [self.db deleteLocations:ids];
            [self processRpc:text];
            completion(YES);
            return;
        }
        if ((status == 401 || status == 403) && allowRefresh && self.config.authRefreshUrl.length > 0) {
            [self refreshAuthTokenWithCompletion:^(BOOL refreshed) {
                if (refreshed) {
                    [self uploadRecords:records allowRefresh:NO completion:completion];
                } else {
                    [self.db unlockLocations:ids];
                    completion(NO);
                }
            }];
            return;
        }
        [self.db unlockLocations:ids];
        completion(NO);
    }];
    [task resume];
}

- (void)refreshAuthTokenWithCompletion:(void (^)(BOOL refreshed))completion {
    NSURL *url = [NSURL URLWithString:self.config.authRefreshUrl];
    if (!url) { completion(NO); return; }
    NSMutableDictionary *payload = [NSMutableDictionary dictionary];
    if (self.config.authRefreshPayload.count == 0) {
        payload[@"refresh_token"] = self.config.authRefreshToken ?: @"";
    } else {
        [self.config.authRefreshPayload enumerateKeysAndObjectsUsingBlock:^(id k, id v, BOOL *stop) {
            NSString *s = [[NSString stringWithFormat:@"%@", v] stringByReplacingOccurrencesOfString:@"{refreshToken}" withString:self.config.authRefreshToken ?: @""];
            s = [s stringByReplacingOccurrencesOfString:@"{accessToken}" withString:self.config.authAccessToken ?: @""];
            payload[k] = s;
        }];
    }
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
    req.HTTPMethod = @"POST";
    [req setValue:@"application/json; charset=utf-8" forHTTPHeaderField:@"Content-Type"];
    [self.config.authRefreshHeaders enumerateKeysAndObjectsUsingBlock:^(id k, id v, BOOL *stop) {
        NSString *s = [[NSString stringWithFormat:@"%@", v] stringByReplacingOccurrencesOfString:@"{accessToken}" withString:self.config.authAccessToken ?: @""];
        [req setValue:s forHTTPHeaderField:[NSString stringWithFormat:@"%@", k]];
    }];
    req.HTTPBody = [NSJSONSerialization dataWithJSONObject:payload options:0 error:nil];

    [[[NSURLSession sharedSession] dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSHTTPURLResponse *httpResp = (NSHTTPURLResponse *)response;
        NSInteger status = httpResp ? httpResp.statusCode : 0;
        if (!error && status >= 200 && status < 300 && data) {
            NSDictionary *parsed = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            NSString *newAccess = parsed[@"access_token"] ?: parsed[@"accessToken"];
            if ([newAccess isKindOfClass:[NSString class]] && newAccess.length > 0) {
                self.config.authAccessToken = newAccess;
                NSString *newRefresh = parsed[@"refresh_token"] ?: parsed[@"refreshToken"];
                if ([newRefresh isKindOfClass:[NSString class]]) self.config.authRefreshToken = newRefresh;
                [self.config commit];
                [[BGGeoEventBus sharedInstance] emit:BGEventAuthorization payload:@{@"status": @(status), @"response": parsed}];
                completion(YES);
                return;
            }
        }
        [[BGGeoEventBus sharedInstance] emit:BGEventAuthorization payload:@{@"status": @(status), @"error": error.localizedDescription ?: @"Token refresh failed"}];
        completion(NO);
    }] resume];
}

- (void)processRpc:(NSString *)text {
    if (text.length == 0 || !self.rpcHandler) return;
    NSData *d = [text dataUsingEncoding:NSUTF8StringEncoding];
    id obj = d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:nil] : nil;
    if ([obj isKindOfClass:[NSDictionary class]] && [obj[@"background_geolocation"] isKindOfClass:[NSArray class]]) {
        self.rpcHandler(obj[@"background_geolocation"]);
    }
}

- (void)uploadLogToURL:(NSString *)urlStr logText:(NSString *)logText completion:(void (^)(BOOL))completion {
    NSURL *url = [NSURL URLWithString:urlStr];
    if (!url) { completion(NO); return; }
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
    req.HTTPMethod = @"POST";
    [req setValue:@"text/plain; charset=utf-8" forHTTPHeaderField:@"Content-Type"];
    req.HTTPBody = [logText dataUsingEncoding:NSUTF8StringEncoding];
    [[[NSURLSession sharedSession] dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSHTTPURLResponse *r = (NSHTTPURLResponse *)response;
        completion(!error && r && r.statusCode >= 200 && r.statusCode < 300);
    }] resume];
}


@end
