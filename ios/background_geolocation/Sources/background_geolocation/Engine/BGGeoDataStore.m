#import "BGGeoDataStore.h"
#import <sqlite3.h>

@implementation BGStoredLocation
@end

@implementation BGGeofenceRecord
- (BOOL)isPolygon {
    return self.vertices != nil && self.vertices.count >= 3;
}
- (NSDictionary *)toDictionary {
    NSMutableDictionary *d = [@{
        @"identifier": self.identifier ?: @"",
        @"latitude": @(self.latitude),
        @"longitude": @(self.longitude),
        @"radius": @(self.radius),
        @"notifyOnEntry": @(self.notifyOnEntry),
        @"notifyOnExit": @(self.notifyOnExit),
        @"notifyOnDwell": @(self.notifyOnDwell),
        @"loiteringDelay": @(self.loiteringDelay),
        @"hits": @(self.hits),
        @"entryState": @(self.entryState),
        @"stateUpdatedAt": @(self.stateUpdatedAt)
    } mutableCopy];
    if (self.extras) d[@"extras"] = self.extras;
    if (self.vertices) d[@"vertices"] = self.vertices;
    return d;
}
@end

@implementation BGGeoDataStore {
    sqlite3 *_db;
    BGGeoConfigStore *_config;
    dispatch_queue_t _queue;
}

- (instancetype)initWithConfig:(BGGeoConfigStore *)config {
    self = [super init];
    if (self) {
        _config = config;
        _queue = dispatch_queue_create("com.bggeo.datastore", DISPATCH_QUEUE_SERIAL);
        [self openDatabase];
    }
    return self;
}

- (void)dealloc {
    if (_db) { sqlite3_close(_db); _db = NULL; }
}

- (void)openDatabase {
    NSString *docs = NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES).firstObject;
    [[NSFileManager defaultManager] createDirectoryAtPath:docs withIntermediateDirectories:YES attributes:nil error:nil];
    NSString *path = [docs stringByAppendingPathComponent:@"bg_geolocation.sqlite"];
    if (sqlite3_open_v2(path.UTF8String, &_db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, NULL) == SQLITE_OK) {
        sqlite3_exec(_db, "PRAGMA journal_mode=WAL;", NULL, NULL, NULL);
        sqlite3_exec(_db, "CREATE TABLE IF NOT EXISTS locations (id INTEGER PRIMARY KEY AUTOINCREMENT, uuid TEXT UNIQUE NOT NULL, timestamp TEXT NOT NULL, created_at INTEGER NOT NULL, data TEXT NOT NULL, locked INTEGER DEFAULT 0);", NULL, NULL, NULL);
        sqlite3_exec(_db, "CREATE TABLE IF NOT EXISTS geofences (id INTEGER PRIMARY KEY AUTOINCREMENT, identifier TEXT UNIQUE NOT NULL, latitude REAL NOT NULL, longitude REAL NOT NULL, radius REAL NOT NULL, notifyOnEntry INTEGER DEFAULT 0, notifyOnExit INTEGER DEFAULT 0, notifyOnDwell INTEGER DEFAULT 0, loiteringDelay INTEGER DEFAULT 0, extras TEXT, vertices TEXT, hits INTEGER DEFAULT 0, entryState INTEGER DEFAULT 0, stateUpdatedAt REAL DEFAULT 0);", NULL, NULL, NULL);
        sqlite3_exec(_db, "CREATE TABLE IF NOT EXISTS logs (id INTEGER PRIMARY KEY AUTOINCREMENT, timestamp INTEGER NOT NULL, level INTEGER NOT NULL, tag TEXT NOT NULL, message TEXT NOT NULL);", NULL, NULL, NULL);
        [self unlockAllLocations];
        [self pruneExpired];
    }
}

- (void)pruneExpired {
    dispatch_sync(_queue, ^{
        if (!self->_db) return;
        long long nowMs = (long long)([[NSDate date] timeIntervalSince1970] * 1000.0);
        if (self->_config.maxDaysToPersist > 0) {
            long long cutoff = nowMs - (long long)self->_config.maxDaysToPersist * 86400000LL;
            NSString *sql = [NSString stringWithFormat:@"DELETE FROM locations WHERE created_at < %lld;", cutoff];
            sqlite3_exec(self->_db, sql.UTF8String, NULL, NULL, NULL);
        }
        if (self->_config.logMaxDays > 0) {
            long long cutoff = nowMs - (long long)self->_config.logMaxDays * 86400000LL;
            NSString *sql = [NSString stringWithFormat:@"DELETE FROM logs WHERE timestamp < %lld;", cutoff];
            sqlite3_exec(self->_db, sql.UTF8String, NULL, NULL, NULL);
        }
    });
}

- (BOOL)insertLocationUUID:(NSString *)uuid timestamp:(NSString *)timestamp jsonData:(NSString *)jsonData {
    __block BOOL ok = NO;
    dispatch_sync(_queue, ^{
        if (!self->_db) return;
        sqlite3_stmt *stmt = NULL;
        const char *sql = "INSERT OR REPLACE INTO locations (uuid, timestamp, created_at, data, locked) VALUES (?, ?, ?, ?, 0);";
        if (sqlite3_prepare_v2(self->_db, sql, -1, &stmt, NULL) == SQLITE_OK) {
            long long nowMs = (long long)([[NSDate date] timeIntervalSince1970] * 1000.0);
            sqlite3_bind_text(stmt, 1, uuid.UTF8String, -1, SQLITE_TRANSIENT);
            sqlite3_bind_text(stmt, 2, timestamp.UTF8String, -1, SQLITE_TRANSIENT);
            sqlite3_bind_int64(stmt, 3, nowMs);
            sqlite3_bind_text(stmt, 4, jsonData.UTF8String, -1, SQLITE_TRANSIENT);
            ok = (sqlite3_step(stmt) == SQLITE_DONE);
            sqlite3_finalize(stmt);
        }
        NSInteger maxRec = self->_config.maxRecordsToPersist;
        if (maxRec == 0) {
            sqlite3_exec(self->_db, "DELETE FROM locations;", NULL, NULL, NULL);
        } else if (maxRec > 0) {
            NSString *prune = [NSString stringWithFormat:@"DELETE FROM locations WHERE id NOT IN (SELECT id FROM locations ORDER BY id DESC LIMIT %ld);", (long)maxRec];
            sqlite3_exec(self->_db, prune.UTF8String, NULL, NULL, NULL);
        }
    });
    return ok;
}

- (NSArray<NSDictionary *> *)getLocationsWithLimit:(NSInteger)limit offset:(NSInteger)offset order:(NSString *)order {
    __block NSMutableArray<NSDictionary *> *out = [NSMutableArray array];
    dispatch_sync(_queue, ^{
        if (!self->_db) return;
        NSString *dir = [(order.length > 0 ? order : self->_config.locationsOrderDirection) uppercaseString];
        dir = [dir isEqualToString:@"DESC"] ? @"DESC" : @"ASC";
        NSMutableString *sql = [NSMutableString stringWithFormat:@"SELECT data FROM locations ORDER BY id %@", dir];
        if (limit > 0) [sql appendFormat:@" LIMIT %ld OFFSET %ld", (long)limit, (long)MAX(0, offset)];
        sqlite3_stmt *stmt = NULL;
        if (sqlite3_prepare_v2(self->_db, sql.UTF8String, -1, &stmt, NULL) == SQLITE_OK) {
            while (sqlite3_step(stmt) == SQLITE_ROW) {
                const unsigned char *txt = sqlite3_column_text(stmt, 0);
                if (txt) {
                    NSData *d = [NSData dataWithBytes:txt length:strlen((const char *)txt)];
                    id obj = [NSJSONSerialization JSONObjectWithData:d options:0 error:nil];
                    if ([obj isKindOfClass:[NSDictionary class]]) [out addObject:obj];
                }
            }
            sqlite3_finalize(stmt);
        }
    });
    return out;
}

- (NSInteger)getLocationCount {
    __block NSInteger count = 0;
    dispatch_sync(_queue, ^{
        if (!self->_db) return;
        sqlite3_stmt *stmt = NULL;
        if (sqlite3_prepare_v2(self->_db, "SELECT COUNT(*) FROM locations;", -1, &stmt, NULL) == SQLITE_OK) {
            if (sqlite3_step(stmt) == SQLITE_ROW) count = sqlite3_column_int(stmt, 0);
            sqlite3_finalize(stmt);
        }
    });
    return count;
}

- (NSArray<BGStoredLocation *> *)lockNextLocations:(NSInteger)maxCount {
    __block NSMutableArray<BGStoredLocation *> *out = [NSMutableArray array];
    dispatch_sync(_queue, ^{
        if (!self->_db) return;
        NSString *dir = [self->_config.locationsOrderDirection.uppercaseString isEqualToString:@"DESC"] ? @"DESC" : @"ASC";
        NSMutableString *sql = [NSMutableString stringWithFormat:@"SELECT id, uuid, timestamp, data FROM locations WHERE locked = 0 ORDER BY id %@", dir];
        if (maxCount > 0) [sql appendFormat:@" LIMIT %ld", (long)maxCount];
        sqlite3_stmt *stmt = NULL;
        NSMutableArray<NSString *> *ids = [NSMutableArray array];
        if (sqlite3_prepare_v2(self->_db, sql.UTF8String, -1, &stmt, NULL) == SQLITE_OK) {
            while (sqlite3_step(stmt) == SQLITE_ROW) {
                BGStoredLocation *rec = [[BGStoredLocation alloc] init];
                rec.rowId = sqlite3_column_int64(stmt, 0);
                rec.uuid = [NSString stringWithUTF8String:(const char *)sqlite3_column_text(stmt, 1) ?: ""];
                rec.timestamp = [NSString stringWithUTF8String:(const char *)sqlite3_column_text(stmt, 2) ?: ""];
                rec.jsonData = [NSString stringWithUTF8String:(const char *)sqlite3_column_text(stmt, 3) ?: ""];
                [out addObject:rec];
                [ids addObject:[NSString stringWithFormat:@"%lld", rec.rowId]];
            }
            sqlite3_finalize(stmt);
        }
        if (ids.count > 0) {
            NSString *upd = [NSString stringWithFormat:@"UPDATE locations SET locked = 1 WHERE id IN (%@);", [ids componentsJoinedByString:@","]];
            sqlite3_exec(self->_db, upd.UTF8String, NULL, NULL, NULL);
        }
    });
    return out;
}

- (void)unlockLocations:(NSArray<NSNumber *> *)rowIds {
    if (rowIds.count == 0) return;
    dispatch_sync(_queue, ^{
        if (!self->_db) return;
        NSString *upd = [NSString stringWithFormat:@"UPDATE locations SET locked = 0 WHERE id IN (%@);", [rowIds componentsJoinedByString:@","]];
        sqlite3_exec(self->_db, upd.UTF8String, NULL, NULL, NULL);
    });
}

- (void)unlockAllLocations {
    dispatch_sync(_queue, ^{
        if (self->_db) sqlite3_exec(self->_db, "UPDATE locations SET locked = 0 WHERE locked != 0;", NULL, NULL, NULL);
    });
}

- (void)deleteLocations:(NSArray<NSNumber *> *)rowIds {
    if (rowIds.count == 0) return;
    dispatch_sync(_queue, ^{
        if (!self->_db) return;
        NSString *del = [NSString stringWithFormat:@"DELETE FROM locations WHERE id IN (%@);", [rowIds componentsJoinedByString:@","]];
        sqlite3_exec(self->_db, del.UTF8String, NULL, NULL, NULL);
    });
}

- (BOOL)destroyLocation:(NSString *)uuid {
    __block BOOL ok = NO;
    dispatch_sync(_queue, ^{
        if (!self->_db) return;
        sqlite3_stmt *stmt = NULL;
        if (sqlite3_prepare_v2(self->_db, "DELETE FROM locations WHERE uuid = ?;", -1, &stmt, NULL) == SQLITE_OK) {
            sqlite3_bind_text(stmt, 1, uuid.UTF8String, -1, SQLITE_TRANSIENT);
            if (sqlite3_step(stmt) == SQLITE_DONE) ok = (sqlite3_changes(self->_db) > 0);
            sqlite3_finalize(stmt);
        }
    });
    return ok;
}

- (BOOL)destroyLocations {
    dispatch_sync(_queue, ^{
        if (self->_db) sqlite3_exec(self->_db, "DELETE FROM locations;", NULL, NULL, NULL);
    });
    return YES;
}

// ---- Geofences ----

- (void)upsertGeofence:(BGGeofenceRecord *)g {
    dispatch_sync(_queue, ^{
        if (!self->_db) return;
        NSString *extrasJson = @"";
        if (g.extras) {
            NSData *d = [NSJSONSerialization dataWithJSONObject:g.extras options:0 error:nil];
            if (d) extrasJson = [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] ?: @"";
        }
        NSString *vertsJson = @"";
        if (g.vertices) {
            NSData *d = [NSJSONSerialization dataWithJSONObject:g.vertices options:0 error:nil];
            if (d) vertsJson = [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] ?: @"";
        }
        sqlite3_stmt *stmt = NULL;
        const char *sql = "INSERT OR REPLACE INTO geofences (identifier, latitude, longitude, radius, notifyOnEntry, notifyOnExit, notifyOnDwell, loiteringDelay, extras, vertices, hits, entryState, stateUpdatedAt) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);";
        if (sqlite3_prepare_v2(self->_db, sql, -1, &stmt, NULL) == SQLITE_OK) {
            sqlite3_bind_text(stmt, 1, g.identifier.UTF8String, -1, SQLITE_TRANSIENT);
            sqlite3_bind_double(stmt, 2, g.latitude);
            sqlite3_bind_double(stmt, 3, g.longitude);
            sqlite3_bind_double(stmt, 4, g.radius);
            sqlite3_bind_int(stmt, 5, g.notifyOnEntry ? 1 : 0);
            sqlite3_bind_int(stmt, 6, g.notifyOnExit ? 1 : 0);
            sqlite3_bind_int(stmt, 7, g.notifyOnDwell ? 1 : 0);
            sqlite3_bind_int(stmt, 8, (int)g.loiteringDelay);
            sqlite3_bind_text(stmt, 9, extrasJson.UTF8String, -1, SQLITE_TRANSIENT);
            sqlite3_bind_text(stmt, 10, vertsJson.UTF8String, -1, SQLITE_TRANSIENT);
            sqlite3_bind_int(stmt, 11, (int)g.hits);
            sqlite3_bind_int(stmt, 12, (int)g.entryState);
            sqlite3_bind_double(stmt, 13, g.stateUpdatedAt);
            sqlite3_step(stmt);
            sqlite3_finalize(stmt);
        }
    });
}

- (void)updateGeofenceRuntimeState:(NSString *)identifier hits:(NSInteger)hits entryState:(NSInteger)entryState updatedAt:(double)updatedAt {
    dispatch_sync(_queue, ^{
        if (!self->_db) return;
        sqlite3_stmt *stmt = NULL;
        if (sqlite3_prepare_v2(self->_db, "UPDATE geofences SET hits=?, entryState=?, stateUpdatedAt=? WHERE identifier=?;", -1, &stmt, NULL) == SQLITE_OK) {
            sqlite3_bind_int(stmt, 1, (int)hits);
            sqlite3_bind_int(stmt, 2, (int)entryState);
            sqlite3_bind_double(stmt, 3, updatedAt);
            sqlite3_bind_text(stmt, 4, identifier.UTF8String, -1, SQLITE_TRANSIENT);
            sqlite3_step(stmt);
            sqlite3_finalize(stmt);
        }
    });
}

- (BGGeofenceRecord *)readGeofenceStmt:(sqlite3_stmt *)stmt {
    BGGeofenceRecord *g = [[BGGeofenceRecord alloc] init];
    g.identifier = [NSString stringWithUTF8String:(const char *)sqlite3_column_text(stmt, 0) ?: ""];
    g.latitude = sqlite3_column_double(stmt, 1);
    g.longitude = sqlite3_column_double(stmt, 2);
    g.radius = sqlite3_column_double(stmt, 3);
    g.notifyOnEntry = sqlite3_column_int(stmt, 4) != 0;
    g.notifyOnExit = sqlite3_column_int(stmt, 5) != 0;
    g.notifyOnDwell = sqlite3_column_int(stmt, 6) != 0;
    g.loiteringDelay = sqlite3_column_int(stmt, 7);
    const unsigned char *ex = sqlite3_column_text(stmt, 8);
    if (ex && strlen((const char *)ex) > 0) {
        NSData *d = [NSData dataWithBytes:ex length:strlen((const char *)ex)];
        id obj = [NSJSONSerialization JSONObjectWithData:d options:0 error:nil];
        if ([obj isKindOfClass:[NSDictionary class]]) g.extras = obj;
    }
    const unsigned char *vs = sqlite3_column_text(stmt, 9);
    if (vs && strlen((const char *)vs) > 0) {
        NSData *d = [NSData dataWithBytes:vs length:strlen((const char *)vs)];
        id obj = [NSJSONSerialization JSONObjectWithData:d options:0 error:nil];
        if ([obj isKindOfClass:[NSArray class]]) g.vertices = obj;
    }
    g.hits = sqlite3_column_int(stmt, 10);
    g.entryState = sqlite3_column_int(stmt, 11);
    g.stateUpdatedAt = sqlite3_column_double(stmt, 12);
    return g;
}

- (NSArray<BGGeofenceRecord *> *)getAllGeofences {
    __block NSMutableArray<BGGeofenceRecord *> *out = [NSMutableArray array];
    dispatch_sync(_queue, ^{
        if (!self->_db) return;
        sqlite3_stmt *stmt = NULL;
        if (sqlite3_prepare_v2(self->_db, "SELECT identifier, latitude, longitude, radius, notifyOnEntry, notifyOnExit, notifyOnDwell, loiteringDelay, extras, vertices, hits, entryState, stateUpdatedAt FROM geofences;", -1, &stmt, NULL) == SQLITE_OK) {
            while (sqlite3_step(stmt) == SQLITE_ROW) [out addObject:[self readGeofenceStmt:stmt]];
            sqlite3_finalize(stmt);
        }
    });
    return out;
}

- (BGGeofenceRecord *)getGeofence:(NSString *)identifier {
    __block BGGeofenceRecord *res = nil;
    dispatch_sync(_queue, ^{
        if (!self->_db) return;
        sqlite3_stmt *stmt = NULL;
        if (sqlite3_prepare_v2(self->_db, "SELECT identifier, latitude, longitude, radius, notifyOnEntry, notifyOnExit, notifyOnDwell, loiteringDelay, extras, vertices, hits, entryState, stateUpdatedAt FROM geofences WHERE identifier=?;", -1, &stmt, NULL) == SQLITE_OK) {
            sqlite3_bind_text(stmt, 1, identifier.UTF8String, -1, SQLITE_TRANSIENT);
            if (sqlite3_step(stmt) == SQLITE_ROW) res = [self readGeofenceStmt:stmt];
            sqlite3_finalize(stmt);
        }
    });
    return res;
}

- (BOOL)geofenceExists:(NSString *)identifier {
    return [self getGeofence:identifier] != nil;
}

- (BOOL)removeGeofence:(NSString *)identifier {
    __block BOOL ok = NO;
    dispatch_sync(_queue, ^{
        if (!self->_db) return;
        sqlite3_stmt *stmt = NULL;
        if (sqlite3_prepare_v2(self->_db, "DELETE FROM geofences WHERE identifier=?;", -1, &stmt, NULL) == SQLITE_OK) {
            sqlite3_bind_text(stmt, 1, identifier.UTF8String, -1, SQLITE_TRANSIENT);
            if (sqlite3_step(stmt) == SQLITE_DONE) ok = (sqlite3_changes(self->_db) > 0);
            sqlite3_finalize(stmt);
        }
    });
    return ok;
}

- (void)removeAllGeofences {
    dispatch_sync(_queue, ^{
        if (self->_db) sqlite3_exec(self->_db, "DELETE FROM geofences;", NULL, NULL, NULL);
    });
}

// ---- Logs ----

- (void)logLevel:(NSInteger)level tag:(NSString *)tag message:(NSString *)message {
    if (level > _config.logLevel) return;
    NSLog(@"[BGGeo:%@] %@", tag, message);
    dispatch_async(_queue, ^{
        if (!self->_db) return;
        sqlite3_stmt *stmt = NULL;
        if (sqlite3_prepare_v2(self->_db, "INSERT INTO logs (timestamp, level, tag, message) VALUES (?, ?, ?, ?);", -1, &stmt, NULL) == SQLITE_OK) {
            long long nowMs = (long long)([[NSDate date] timeIntervalSince1970] * 1000.0);
            sqlite3_bind_int64(stmt, 1, nowMs);
            sqlite3_bind_int(stmt, 2, (int)level);
            sqlite3_bind_text(stmt, 3, tag.UTF8String, -1, SQLITE_TRANSIENT);
            sqlite3_bind_text(stmt, 4, message.UTF8String, -1, SQLITE_TRANSIENT);
            sqlite3_step(stmt);
            sqlite3_finalize(stmt);
        }
    });
}

- (NSString *)getLogStartMs:(long long)startMs endMs:(long long)endMs limit:(NSInteger)limit order:(NSInteger)order {
    __block NSMutableArray<NSString *> *lines = [NSMutableArray array];
    dispatch_sync(_queue, ^{
        if (!self->_db) return;
        NSMutableArray<NSString *> *clauses = [NSMutableArray array];
        if (startMs > 0) [clauses addObject:[NSString stringWithFormat:@"timestamp >= %lld", startMs]];
        if (endMs > 0) [clauses addObject:[NSString stringWithFormat:@"timestamp <= %lld", endMs]];
        NSString *where = clauses.count > 0 ? [NSString stringWithFormat:@" WHERE %@", [clauses componentsJoinedByString:@" AND "]] : @"";
        NSString *dir = order == -1 ? @"DESC" : @"ASC";
        NSString *lim = limit > 0 ? [NSString stringWithFormat:@" LIMIT %ld", (long)limit] : @"";
        NSString *sql = [NSString stringWithFormat:@"SELECT timestamp, level, tag, message FROM logs%@ ORDER BY id %@%@;", where, dir, lim];
        NSISO8601DateFormatter *iso = [[NSISO8601DateFormatter alloc] init];
        sqlite3_stmt *stmt = NULL;
        if (sqlite3_prepare_v2(self->_db, sql.UTF8String, -1, &stmt, NULL) == SQLITE_OK) {
            while (sqlite3_step(stmt) == SQLITE_ROW) {
                NSDate *dt = [NSDate dateWithTimeIntervalSince1970:sqlite3_column_int64(stmt, 0) / 1000.0];
                int lvl = sqlite3_column_int(stmt, 1);
                NSString *tg = [NSString stringWithUTF8String:(const char *)sqlite3_column_text(stmt, 2) ?: ""];
                NSString *msg = [NSString stringWithUTF8String:(const char *)sqlite3_column_text(stmt, 3) ?: ""];
                NSString *lvlStr = lvl <= 1 ? @"ERROR" : (lvl == 2 ? @"WARN" : (lvl == 3 ? @"INFO" : @"DEBUG"));
                [lines addObject:[NSString stringWithFormat:@"%@ %@ [%@] %@", [iso stringFromDate:dt], lvlStr, tg, msg]];
            }
            sqlite3_finalize(stmt);
        }
    });
    return [lines componentsJoinedByString:@"\n"];
}

- (BOOL)destroyLog {
    dispatch_sync(_queue, ^{
        if (self->_db) sqlite3_exec(self->_db, "DELETE FROM logs;", NULL, NULL, NULL);
    });
    return YES;
}

+ (NSString *)renderTemplate:(NSString *)templateStr withLocation:(NSDictionary *)loc {
    if (templateStr.length == 0) {
        NSData *d = [NSJSONSerialization dataWithJSONObject:loc options:0 error:nil];
        return d ? ([[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] ?: @"{}") : @"{}";
    }
    NSDictionary *coords = loc[@"coords"] ?: @{};
    NSDictionary *act = loc[@"activity"] ?: @{};
    NSDictionary *bat = loc[@"battery"] ?: @{};
    NSDictionary *tokens = @{
        @"latitude": [NSString stringWithFormat:@"%@", coords[@"latitude"] ?: @0],
        @"longitude": [NSString stringWithFormat:@"%@", coords[@"longitude"] ?: @0],
        @"accuracy": [NSString stringWithFormat:@"%@", coords[@"accuracy"] ?: @0],
        @"speed": [NSString stringWithFormat:@"%@", coords[@"speed"] ?: @(-1)],
        @"heading": [NSString stringWithFormat:@"%@", coords[@"heading"] ?: @(-1)],
        @"altitude": [NSString stringWithFormat:@"%@", coords[@"altitude"] ?: @0],
        @"timestamp": loc[@"timestamp"] ?: @"",
        @"uuid": loc[@"uuid"] ?: @"",
        @"event": loc[@"event"] ?: @"",
        @"is_moving": [loc[@"is_moving"] boolValue] ? @"true" : @"false",
        @"odometer": [NSString stringWithFormat:@"%@", loc[@"odometer"] ?: @0],
        @"activity.type": act[@"type"] ?: @"unknown",
        @"activity.confidence": [NSString stringWithFormat:@"%@", act[@"confidence"] ?: @100],
        @"battery.level": [NSString stringWithFormat:@"%@", bat[@"level"] ?: @(-1)],
        @"battery.is_charging": [bat[@"is_charging"] boolValue] ? @"true" : @"false"
    };
    NSMutableString *out = [templateStr mutableCopy];
    [tokens enumerateKeysAndObjectsUsingBlock:^(NSString *k, NSString *v, BOOL *stop) {
        [out replaceOccurrencesOfString:[NSString stringWithFormat:@"<%%= %@ %%>", k] withString:v options:0 range:NSMakeRange(0, out.length)];
        [out replaceOccurrencesOfString:[NSString stringWithFormat:@"<%%=%@%%>", k] withString:v options:0 range:NSMakeRange(0, out.length)];
    }];
    return out;
}

@end
