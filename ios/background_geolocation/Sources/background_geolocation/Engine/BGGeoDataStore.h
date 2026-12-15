#import <Foundation/Foundation.h>
#import "BGGeoConfigStore.h"

NS_ASSUME_NONNULL_BEGIN

@interface BGStoredLocation : NSObject
@property (nonatomic, assign) long long rowId;
@property (nonatomic, copy) NSString *uuid;
@property (nonatomic, copy) NSString *timestamp;
@property (nonatomic, copy) NSString *jsonData;
@end

@interface BGGeofenceRecord : NSObject
@property (nonatomic, copy) NSString *identifier;
@property (nonatomic, assign) double latitude;
@property (nonatomic, assign) double longitude;
@property (nonatomic, assign) double radius;
@property (nonatomic, assign) BOOL notifyOnEntry;
@property (nonatomic, assign) BOOL notifyOnExit;
@property (nonatomic, assign) BOOL notifyOnDwell;
@property (nonatomic, assign) NSInteger loiteringDelay;
@property (nonatomic, strong, nullable) NSDictionary *extras;
@property (nonatomic, strong, nullable) NSArray<NSArray<NSNumber *> *> *vertices;
@property (nonatomic, assign) NSInteger hits;
@property (nonatomic, assign) NSInteger entryState;
@property (nonatomic, assign) double stateUpdatedAt;
- (BOOL)isPolygon;
- (NSDictionary *)toDictionary;
@end

@interface BGGeoDataStore : NSObject
- (instancetype)initWithConfig:(BGGeoConfigStore *)config;

- (BOOL)insertLocationUUID:(NSString *)uuid timestamp:(NSString *)timestamp jsonData:(NSString *)jsonData;
- (NSArray<NSDictionary *> *)getLocationsWithLimit:(NSInteger)limit offset:(NSInteger)offset order:(nullable NSString *)order;
- (NSInteger)getLocationCount;
- (NSArray<BGStoredLocation *> *)lockNextLocations:(NSInteger)maxCount;
- (void)unlockLocations:(NSArray<NSNumber *> *)rowIds;
- (void)unlockAllLocations;
- (void)deleteLocations:(NSArray<NSNumber *> *)rowIds;
- (BOOL)destroyLocation:(NSString *)uuid;
- (BOOL)destroyLocations;

- (void)upsertGeofence:(BGGeofenceRecord *)geofence;
- (void)updateGeofenceRuntimeState:(NSString *)identifier hits:(NSInteger)hits entryState:(NSInteger)entryState updatedAt:(double)updatedAt;
- (NSArray<BGGeofenceRecord *> *)getAllGeofences;
- (nullable BGGeofenceRecord *)getGeofence:(NSString *)identifier;
- (BOOL)geofenceExists:(NSString *)identifier;
- (BOOL)removeGeofence:(NSString *)identifier;
- (void)removeAllGeofences;

- (void)logLevel:(NSInteger)level tag:(NSString *)tag message:(NSString *)message;
- (NSString *)getLogStartMs:(long long)startMs endMs:(long long)endMs limit:(NSInteger)limit order:(NSInteger)order;
- (BOOL)destroyLog;

+ (NSString *)renderTemplate:(NSString *)templateStr withLocation:(NSDictionary *)location;
@end

NS_ASSUME_NONNULL_END
