#import "BGGeoMath.h"
#import <math.h>

static const double kEarthRadiusM = 6371000.0;
static const double kDegToRad = M_PI / 180.0;
static const double kRadToDeg = 180.0 / M_PI;

typedef struct { double x; double y; } BGPt;
typedef struct { double x; double y; double r; } BGCircle;

static inline BOOL ptInCircle(BGCircle c, BGPt p) {
    return hypot(p.x - c.x, p.y - c.y) <= c.r + 1e-6;
}

static inline BGCircle circleFrom2(BGPt a, BGPt b) {
    BGCircle c;
    c.x = (a.x + b.x) * 0.5;
    c.y = (a.y + b.y) * 0.5;
    c.r = hypot(a.x - b.x, a.y - b.y) * 0.5;
    return c;
}

static inline BGCircle circleFrom3(BGPt a, BGPt b, BGPt c) {
    double d = 2.0 * (a.x * (b.y - c.y) + b.x * (c.y - a.y) + c.x * (a.y - b.y));
    if (fabs(d) < 1e-9) {
        BGCircle c1 = circleFrom2(a, b);
        BGCircle c2 = circleFrom2(b, c);
        BGCircle c3 = circleFrom2(a, c);
        if (c1.r >= c2.r && c1.r >= c3.r) return c1;
        return c2.r >= c3.r ? c2 : c3;
    }
    double a2 = a.x * a.x + a.y * a.y;
    double b2 = b.x * b.x + b.y * b.y;
    double c2 = c.x * c.x + c.y * c.y;
    double ux = (a2 * (b.y - c.y) + b2 * (c.y - a.y) + c2 * (a.y - b.y)) / d;
    double uy = (a2 * (c.x - b.x) + b2 * (a.x - c.x) + c2 * (b.x - a.x)) / d;
    BGCircle res = { ux, uy, hypot(ux - a.x, uy - a.y) };
    return res;
}

@implementation BGGeoMath

+ (double)haversineMetersLat1:(double)lat1 lon1:(double)lon1 lat2:(double)lat2 lon2:(double)lon2 {
    double dLat = (lat2 - lat1) * kDegToRad;
    double dLon = (lon2 - lon1) * kDegToRad;
    double rLat1 = lat1 * kDegToRad;
    double rLat2 = lat2 * kDegToRad;
    double a = sin(dLat * 0.5) * sin(dLat * 0.5) + cos(rLat1) * cos(rLat2) * sin(dLon * 0.5) * sin(dLon * 0.5);
    double c = 2.0 * atan2(sqrt(a), sqrt(fmax(0.0, 1.0 - a)));
    return kEarthRadiusM * c;
}

+ (double)initialBearingLat1:(double)lat1 lon1:(double)lon1 lat2:(double)lat2 lon2:(double)lon2 {
    double p1 = lat1 * kDegToRad;
    double p2 = lat2 * kDegToRad;
    double dLon = (lon2 - lon1) * kDegToRad;
    double y = sin(dLon) * cos(p2);
    double x = cos(p1) * sin(p2) - sin(p1) * cos(p2) * cos(dLon);
    double deg = fmod(atan2(y, x) * kRadToDeg, 360.0);
    return deg < 0.0 ? deg + 360.0 : deg;
}

+ (double)deltaBearingA:(double)a b:(double)b {
    double na = fmod(fmod(a, 360.0) + 360.0, 360.0);
    double nb = fmod(fmod(b, 360.0) + 360.0, 360.0);
    double d = na - nb;
    if (d > 180.0) d -= 360.0;
    if (d < -180.0) d += 360.0;
    return d;
}

+ (BGEnclosingCircle)minimumEnclosingCircle:(NSArray<NSArray<NSNumber *> *> *)vertices {
    NSUInteger n = vertices.count;
    BGEnclosingCircle empty = {0, 0, 0};
    if (n == 0) return empty;
    if (n == 1) {
        BGEnclosingCircle single = { vertices[0][0].doubleValue, vertices[0][1].doubleValue, 10.0 };
        return single;
    }
    double meanLat = 0, meanLon = 0;
    for (NSArray<NSNumber *> *v in vertices) {
        meanLat += v[0].doubleValue;
        meanLon += v[1].doubleValue;
    }
    meanLat /= n;
    meanLon /= n;
    double cosLat = fmax(cos(meanLat * kDegToRad), 1e-6);

    BGPt *pts = (BGPt *)calloc(n, sizeof(BGPt));
    for (NSUInteger i = 0; i < n; i++) {
        pts[i].y = (vertices[i][0].doubleValue - meanLat) * kDegToRad * kEarthRadiusM;
        pts[i].x = (vertices[i][1].doubleValue - meanLon) * kDegToRad * kEarthRadiusM * cosLat;
    }

    BGCircle c = { pts[0].x, pts[0].y, 0.0 };
    for (NSUInteger i = 1; i < n; i++) {
        if (!ptInCircle(c, pts[i])) {
            c.x = pts[i].x; c.y = pts[i].y; c.r = 0.0;
            for (NSUInteger j = 0; j < i; j++) {
                if (!ptInCircle(c, pts[j])) {
                    c = circleFrom2(pts[i], pts[j]);
                    for (NSUInteger k = 0; k < j; k++) {
                        if (!ptInCircle(c, pts[k])) {
                            c = circleFrom3(pts[i], pts[j], pts[k]);
                        }
                    }
                }
            }
        }
    }
    free(pts);

    double centerLat = meanLat + (c.y / kEarthRadiusM) * kRadToDeg;
    double centerLon = meanLon + (c.x / (kEarthRadiusM * cosLat)) * kRadToDeg;
    double maxDist = c.r;
    for (NSArray<NSNumber *> *v in vertices) {
        double d = [self haversineMetersLat1:centerLat lon1:centerLon lat2:v[0].doubleValue lon2:v[1].doubleValue];
        if (d > maxDist) maxDist = d;
    }
    BGEnclosingCircle out = { centerLat, centerLon, fmax(maxDist, 10.0) };
    return out;
}

+ (BOOL)pointInPolygonLat:(double)lat lon:(double)lon vertices:(NSArray<NSArray<NSNumber *> *> *)vertices {
    NSUInteger n = vertices.count;
    if (n < 3) return NO;
    BOOL inside = NO;
    for (NSUInteger i = 0, j = n - 1; i < n; j = i++) {
        double xi = vertices[i][0].doubleValue;
        double yi = vertices[i][1].doubleValue;
        double xj = vertices[j][0].doubleValue;
        double yj = vertices[j][1].doubleValue;
        double denom = (yj - yi) == 0.0 ? 1e-12 : (yj - yi);
        BOOL intersect = ((yi > lon) != (yj > lon)) && (lat < (xj - xi) * (lon - yi) / denom + xi);
        if (intersect) inside = !inside;
    }
    return inside;
}

+ (BGPolygonHit)evaluateLocationInPolygonLat:(double)lat lon:(double)lon accuracy:(double)accuracy vertices:(NSArray<NSArray<NSNumber *> *> *)vertices {
    BOOL centerInside = [self pointInPolygonLat:lat lon:lon vertices:vertices];
    if (vertices.count < 3) {
        BGPolygonHit empty = { 0.0f, NO };
        return empty;
    }
    double latRad = lat * kDegToRad;
    double lonRad = lon * kDegToRad;
    double angularRadius = fmax(accuracy, 0.0) / kEarthRadiusM;
    double stepAngle = (2.0 * M_PI) / 16.0;
    int insideCount = 0;
    for (int i = 0; i < 16; i++) {
        double theta = i * stepAngle;
        double sLat = (latRad + sin(theta) * angularRadius) * kRadToDeg;
        double sLon = (lonRad + cos(theta) * angularRadius) * kRadToDeg;
        if ([self pointInPolygonLat:sLat lon:sLon vertices:vertices]) {
            insideCount += 1;
        }
    }
    BGPolygonHit hit = { (float)insideCount / 16.0f, centerInside };
    return hit;
}

@end
