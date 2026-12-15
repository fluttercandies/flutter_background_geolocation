#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import "BGGeoConfigStore.h"
#import "BGGeoDataStore.h"
#import "BGGeoBackgroundTaskManager.h"
#import "BGGeoHttpService.h"
#import "BGGeoMotionDetector.h"
#import "BGGeoScheduler.h"

NS_ASSUME_NONNULL_BEGIN

@interface BGGeoEngine : NSObject

@property (nonatomic, strong, readonly) BGGeoConfigStore *config;
@property (nonatomic, strong, readonly) BGGeoDataStore *db;
@property (nonatomic, strong, readonly) BGGeoBackgroundTaskManager *bgManager;
@property (nonatomic, strong, readonly) BGGeoHttpService *httpService;
@property (nonatomic, strong, readonly) BGGeoMotionDetector *motionDetector;
@property (nonatomic, strong, readonly) BGGeoScheduler *scheduler;

+ (instancetype)sharedInstance;

- (NSDictionary *)ready:(nullable NSDictionary *)params;
- (NSDictionary *)reset:(nullable NSDictionary *)params;
- (NSDictionary *)setConfig:(NSDictionary *)params;
- (NSDictionary *)getState;
- (NSDictionary *)start;
- (NSDictionary *)startGeofences;
- (NSDictionary *)stop;
- (nullable NSDictionary *)startScheduleWithError:(NSString * _Nullable * _Nullable)errorOut;
- (NSDictionary *)stopSchedule;
- (BOOL)changePace:(BOOL)isMoving;

- (void)getCurrentPosition:(nullable NSDictionary *)options
                completion:(void (^)(NSDictionary * _Nullable location, NSString * _Nullable errorCode))completion;
- (NSInteger)watchPosition:(nullable NSDictionary *)options;
- (void)stopWatchPosition:(NSInteger)watchId;
- (void)setOdometer:(double)value completion:(void (^)(NSDictionary * _Nullable location))completion;

- (nullable NSString *)insertLocation:(NSDictionary *)params error:(NSString * _Nullable * _Nullable)errorOut;

- (BOOL)addGeofence:(NSDictionary *)raw error:(NSString * _Nullable * _Nullable)errorOut;
- (BOOL)addGeofences:(NSArray<NSDictionary *> *)rawList error:(NSString * _Nullable * _Nullable)errorOut;
- (BOOL)removeGeofence:(NSString *)identifier;
- (void)removeGeofences:(nullable NSArray<NSString *> *)identifiers;
- (NSArray<NSDictionary *> *)getGeofences;
- (nullable NSDictionary *)getGeofence:(NSString *)identifier;

- (void)requestPermission:(nullable NSString *)selector completion:(void (^)(NSInteger status, BOOL granted))completion;
- (void)requestTemporaryFullAccuracy:(NSString *)purposeKey completion:(void (^)(NSInteger accuracyAuth, NSError * _Nullable error))completion;
- (NSDictionary *)getProviderState;
- (BOOL)isPowerSaveMode;
- (NSDictionary *)getSensors;
- (NSDictionary *)getDeviceInfo;
- (BOOL)showSettings;

@end

NS_ASSUME_NONNULL_END
