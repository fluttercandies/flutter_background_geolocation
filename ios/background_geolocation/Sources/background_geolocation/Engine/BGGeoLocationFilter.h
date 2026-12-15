#import <Foundation/Foundation.h>
#import <CoreLocation/CoreLocation.h>

NS_ASSUME_NONNULL_BEGIN

@interface BGGeoKalmanFilter : NSObject
- (instancetype)initWithProfile:(NSInteger)profileId;
- (void)configureForSpeed:(double)speed accuracy:(double)accuracy distanceFilter:(double)distanceFilter;
- (double)processMeasurement:(double)measurement accuracy:(double)accuracy;
- (void)resetWithValue:(double)value;
@end

@interface BGGeoLocationMetrics : NSObject
@property (nonatomic, strong, nullable) CLLocation *current;
@property (nonatomic, strong, nullable) CLLocation *previous;
@property (nonatomic, assign) double raw;
@property (nonatomic, assign) double effective;
@property (nonatomic, assign) double dt;
@property (nonatomic, assign) double speed;
@property (nonatomic, assign) double impliedSpeed;
@property (nonatomic, assign) double accuracyCurrent;
@property (nonatomic, assign) double accuracyPrev;
@property (nonatomic, assign) double distanceFilter;
@property (nonatomic, assign) double rollingAverage;
@property (nonatomic, assign) BOOL impliedAnomaly;
@property (nonatomic, assign) double accCap;
@property (nonatomic, assign) double kinCap;
@property (nonatomic, assign) double capCandidate;
@property (nonatomic, assign) double bearing;
@property (nonatomic, assign) double jerk;
@property (nonatomic, assign) double speedStability;
@property (nonatomic, assign) double bearingStability;
@property (nonatomic, assign) BOOL isStationary;
@property (nonatomic, assign) double stationaryConfidence;
@property (nonatomic, assign) BOOL isOscillating;
@end

@interface BGGeoFilterResult : NSObject
@property (nonatomic, assign) BOOL rejected;
@property (nonatomic, assign) BOOL adjusted;
@property (nonatomic, copy) NSString *reason;
@property (nonatomic, assign) double distance;
@end

@interface BGGeoLocationFilterPipeline : NSObject
- (void)configureRollingWindow:(NSInteger)rollingWindow
               maxImpliedSpeed:(double)maxImpliedSpeed
              maxBurstDistance:(double)maxBurstDistance
                   burstWindow:(double)burstWindow;
- (void)reset;
- (void)onMotionChange:(BOOL)isMoving;
- (BGGeoLocationMetrics *)computeFor:(CLLocation *)current previous:(nullable CLLocation *)previous distanceFilter:(double)distanceFilter;
@end

@interface BGGeoLocationFilter : NSObject
- (instancetype)initWithType:(NSInteger)type; // 0=Tracking, 1=Geofence, 2=Odometer
- (void)configurePolicy:(NSInteger)policy
      accuracyThreshold:(double)accuracyThreshold
              useKalman:(BOOL)useKalman
          kalmanProfile:(NSInteger)kalmanProfile
        maxImpliedSpeed:(double)maxImpliedSpeed;
- (double)accuracyThreshold;
- (double)accumulatedAccuracy;
- (void)reset;
- (void)onMotionChange:(BOOL)isMoving;
- (BGGeoFilterResult *)evaluate:(BGGeoLocationMetrics *)metrics;
@end

NS_ASSUME_NONNULL_END
