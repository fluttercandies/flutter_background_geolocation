#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef struct {
    double latitude;
    double longitude;
    double radius;
} BGEnclosingCircle;

typedef struct {
    float overlapRatio;
    BOOL centerInside;
} BGPolygonHit;

@interface BGGeoMath : NSObject
+ (double)haversineMetersLat1:(double)lat1 lon1:(double)lon1 lat2:(double)lat2 lon2:(double)lon2;
+ (double)initialBearingLat1:(double)lat1 lon1:(double)lon1 lat2:(double)lat2 lon2:(double)lon2;
+ (double)deltaBearingA:(double)a b:(double)b;
+ (BGEnclosingCircle)minimumEnclosingCircle:(NSArray<NSArray<NSNumber *> *> *)vertices;
+ (BOOL)pointInPolygonLat:(double)lat lon:(double)lon vertices:(NSArray<NSArray<NSNumber *> *> *)vertices;
+ (BGPolygonHit)evaluateLocationInPolygonLat:(double)lat lon:(double)lon accuracy:(double)accuracy vertices:(NSArray<NSArray<NSNumber *> *> *)vertices;
@end

NS_ASSUME_NONNULL_END
