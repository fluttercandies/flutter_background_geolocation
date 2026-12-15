#import "BGGeoLocationFilter.h"
#import "BGGeoMath.h"
#import <math.h>

@implementation BGGeoKalmanFilter {
    double _x;
    double _p;
    double _q;
    double _r;
    BOOL _coldStart;
}

- (instancetype)initWithProfile:(NSInteger)profileId {
    self = [super init];
    if (self) {
        if (profileId == 2) { _q = 0.1; _r = 3.5; }
        else if (profileId == 1) { _q = 0.5; _r = 6.0; }
        else { _q = 0.25; _r = 4.0; }
        _p = 10.0;
        _x = 0.0;
        _coldStart = YES;
    }
    return self;
}

- (void)configureForSpeed:(double)speed accuracy:(double)accuracy distanceFilter:(double)distanceFilter {
    double acc = accuracy <= 0.0 ? 2.0 : fmax(2.0, fmin(100.0, accuracy));
    _r = fmax(4.0, fmin(10000.0, acc * acc));
    double speedScale = speed < 3.0 ? 1.0 : (speed < 20.0 ? 2.0 : 3.5);
    double qBase = fmax(1.0, fmax(speedScale, fmax(distanceFilter, 5.0) * 0.3));
    _q = fmax(0.1, fmin(400.0, qBase * qBase));
}

- (double)effectiveR:(double)accuracy {
    if (accuracy <= 0.0) return _r;
    double acc = fmax(2.0, fmin(100.0, accuracy));
    return fmax(4.0, fmin(10000.0, acc * acc));
}

- (double)processMeasurement:(double)measurement accuracy:(double)accuracy {
    if (_coldStart) {
        _coldStart = NO;
        _x = measurement;
        _p = [self effectiveR:accuracy];
        return _x;
    }
    double pPred = _p + _q;
    double rEff = [self effectiveR:accuracy];
    double s = pPred + rEff;
    double gain = pPred / fmax(s, 1e-6);
    double residual = measurement - _x;
    _x = _x + gain * residual;
    _p = (1.0 - gain) * pPred;

    double nis = (residual * residual) / fmax(s, 1e-6);
    if (nis > 1.2) _r = fmin(_r * 1.02, 10000.0);
    else if (nis < 0.8) _r = fmax(_r * 0.98, 4.0);
    return _x;
}

- (void)resetWithValue:(double)value {
    _x = value;
    _coldStart = YES;
}
@end

@implementation BGGeoLocationMetrics
@end

@implementation BGGeoFilterResult
@end

@implementation BGGeoLocationFilterPipeline {
    double _maxImpliedSpeed;
    double _maxBurstDistance;
    double _burstWindow;
    NSInteger _rollingWindow;
    CLLocation *_lastLocation;
    NSInteger _rbHead;
    NSInteger _rbCount;
    double _rbEffSum;
    double _rbSpeedSum;
    double _rbEff[20];
    double _rbSpeed[20];
    double _rbBearing[20];
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _maxImpliedSpeed = 60.0;
        _maxBurstDistance = 300.0;
        _burstWindow = 10.0;
        _rollingWindow = 5;
        [self clearRing];
    }
    return self;
}

- (void)configureRollingWindow:(NSInteger)rollingWindow maxImpliedSpeed:(double)maxImpliedSpeed maxBurstDistance:(double)maxBurstDistance burstWindow:(double)burstWindow {
    @synchronized (self) {
        _rollingWindow = MAX(3, MIN(rollingWindow, 20));
        _maxImpliedSpeed = fmax(1.0, fmin(maxImpliedSpeed, 200.0));
        _maxBurstDistance = fmax(5.0, fmin(maxBurstDistance, 2000.0));
        _burstWindow = fmax(0.2, fmin(burstWindow, 120.0));
    }
}

- (void)reset {
    @synchronized (self) {
        _lastLocation = nil;
        [self clearRing];
    }
}

- (void)onMotionChange:(BOOL)isMoving {
    if (!isMoving) {
        @synchronized (self) { [self clearRing]; }
    }
}

- (void)clearRing {
    _rbHead = 0; _rbCount = 0; _rbEffSum = 0; _rbSpeedSum = 0;
    memset(_rbEff, 0, sizeof(_rbEff));
    memset(_rbSpeed, 0, sizeof(_rbSpeed));
    memset(_rbBearing, 0, sizeof(_rbBearing));
}

- (BGGeoLocationMetrics *)computeFor:(CLLocation *)current previous:(CLLocation *)previous distanceFilter:(double)distanceFilter {
    @synchronized (self) {
        BGGeoLocationMetrics *m = [[BGGeoLocationMetrics alloc] init];
        m.current = current;
        m.distanceFilter = fmax(0.0, distanceFilter);
        CLLocation *prev = previous ?: _lastLocation;
        _lastLocation = current;
        m.previous = prev;
        m.accuracyCurrent = fmax(current.horizontalAccuracy, 0.0);

        if (!prev) {
            m.speed = current.speed >= 0 ? current.speed : 0.0;
            return m;
        }
        double dt = fmax(0.0, [current.timestamp timeIntervalSinceDate:prev.timestamp]);
        if (dt < 0.001) dt = 0.0;
        m.dt = dt;
        m.accuracyPrev = fmax(prev.horizontalAccuracy, 0.0);

        double raw = [BGGeoMath haversineMetersLat1:prev.coordinate.latitude lon1:prev.coordinate.longitude
                                               lat2:current.coordinate.latitude lon2:current.coordinate.longitude];
        m.raw = raw;
        if (raw <= 0.0) {
            m.speed = current.speed >= 0 ? current.speed : 0.0;
            return m;
        }
        double impliedSpeed = dt > 0.0 ? raw / dt : 0.0;
        m.impliedSpeed = impliedSpeed;
        double prevSpeed = prev.speed >= 0 ? prev.speed : 0.0;
        double speed = current.speed >= 0 ? current.speed : impliedSpeed;
        m.speed = speed;
        m.jerk = dt > 0.0 ? (speed - prevSpeed) / dt : 0.0;

        double combinedAcc = hypot(m.accuracyCurrent, m.accuracyPrev);
        double effective = fmax(0.0, raw - combinedAcc);
        m.effective = effective;
        double bearing = [BGGeoMath initialBearingLat1:prev.coordinate.latitude lon1:prev.coordinate.longitude
                                                  lat2:current.coordinate.latitude lon2:current.coordinate.longitude];
        m.bearing = bearing;
        m.impliedAnomaly = (impliedSpeed > _maxImpliedSpeed) || (raw > _maxBurstDistance && dt <= _burstWindow);

        double prevAvg = _rbCount > 0 ? (_rbEffSum / _rbCount) : (m.distanceFilter > 0.0 ? raw : 5.0);
        double accCap = fmax(m.accuracyCurrent, m.accuracyPrev) * 3.0;
        double kinCap = fmax(fmax(prevSpeed, speed), 0.0) * 2.0 * dt;
        m.accCap = accCap;
        m.kinCap = kinCap;
        m.capCandidate = m.distanceFilter > 0.0
            ? fmax(fmax(prevAvg * 3.0, raw * 3.0), kinCap)
            : fmax(5.0, fmax(prevAvg * 3.0, fmax(accCap, kinCap)));

        if (_rbCount == _rollingWindow) {
            _rbEffSum -= _rbEff[_rbHead];
            _rbSpeedSum -= _rbSpeed[_rbHead];
        } else {
            _rbCount += 1;
        }
        _rbEff[_rbHead] = effective;
        _rbSpeed[_rbHead] = speed;
        _rbBearing[_rbHead] = bearing;
        _rbEffSum += effective;
        _rbSpeedSum += speed;
        _rbHead = (_rbHead + 1) % _rollingWindow;

        m.rollingAverage = _rbCount > 0 ? (_rbEffSum / _rbCount) : 0.0;
        m.speedStability = [self speedStability];
        m.bearingStability = [self bearingStability];

        if (_rbCount >= 3 && effective <= 1.0) {
            double sp = current.speed >= 0 ? current.speed : -1.0;
            BOOL lowSpeed = sp >= 0.0 && sp < 1.0;
            BOOL stableSpeed = m.speedStability > 0.7;
            BOOL erraticBearing = m.bearingStability < 0.3;
            BOOL withinAcc = raw < m.accuracyCurrent * 1.5;
            BOOL lowJerk = fabs(m.jerk) < 0.5;
            BOOL osc = erraticBearing && withinAcc && lowSpeed;
            m.isOscillating = osc;
            double conf = 0.0;
            if (lowSpeed) conf += sp < 0.5 ? 0.4 : 0.3;
            if (stableSpeed) conf += m.speedStability * 0.2;
            if (erraticBearing) conf += (1.0 - m.bearingStability) * 0.15;
            if (withinAcc) conf += 0.15;
            if (lowJerk) conf += 0.1;
            conf = fmax(0.0, fmin(1.0, conf));
            m.stationaryConfidence = conf;
            m.isStationary = conf > 0.6 || (osc && conf > 0.5);
        }
        return m;
    }
}

- (double)speedStability {
    if (_rbCount <= 0) return 0.0;
    double mean = _rbSpeedSum / _rbCount;
    double sq = 0.0;
    for (NSInteger i = 0; i < _rbCount; i++) {
        NSInteger idx = (_rbHead - 1 - i + _rollingWindow) % _rollingWindow;
        double d = _rbSpeed[idx] - mean;
        sq += d * d;
    }
    double var = sq / _rbCount;
    return isnan(var) ? 0.0 : 1.0 / (var + 1.0);
}

- (double)bearingStability {
    if (_rbCount <= 0) return 0.0;
    double cSum = 0.0, sSum = 0.0;
    for (NSInteger i = 0; i < _rbCount; i++) {
        NSInteger idx = (_rbHead - 1 - i + _rollingWindow) % _rollingWindow;
        double rad = _rbBearing[idx] * M_PI / 180.0;
        cSum += cos(rad);
        sSum += sin(rad);
    }
    double mc = cSum / _rbCount, ms = sSum / _rbCount;
    if (hypot(mc, ms) <= 1e-9) return 0.0;
    double meanRad = atan2(ms, mc);
    double sq = 0.0;
    for (NSInteger i = 0; i < _rbCount; i++) {
        NSInteger idx = (_rbHead - 1 - i + _rollingWindow) % _rollingWindow;
        double diff = (_rbBearing[idx] * M_PI / 180.0) - meanRad;
        if (diff > M_PI) diff -= 2.0 * M_PI;
        if (diff < -M_PI) diff += 2.0 * M_PI;
        sq += diff * diff;
    }
    double var = sq / _rbCount;
    return isnan(var) ? 0.0 : 1.0 / (var + 1.0);
}
@end

@implementation BGGeoLocationFilter {
    NSInteger _type;
    NSInteger _policy;
    double _accuracyThreshold;
    BOOL _useKalman;
    NSInteger _kalmanProfile;
    double _maxImpliedSpeed;
    BGGeoKalmanFilter *_kalman;
    double _accumulatedAccSq;
}

- (instancetype)initWithType:(NSInteger)type {
    self = [super init];
    if (self) {
        _type = type;
        _policy = 1;
        _accuracyThreshold = (type == 2) ? 20.0 : 100.0;
        _useKalman = YES;
        _kalmanProfile = 0;
        _maxImpliedSpeed = 60.0;
        _accumulatedAccSq = 0.0;
    }
    return self;
}

- (void)configurePolicy:(NSInteger)policy accuracyThreshold:(double)accuracyThreshold useKalman:(BOOL)useKalman kalmanProfile:(NSInteger)kalmanProfile maxImpliedSpeed:(double)maxImpliedSpeed {
    @synchronized (self) {
        _policy = policy;
        _accuracyThreshold = accuracyThreshold;
        _useKalman = useKalman;
        _maxImpliedSpeed = maxImpliedSpeed;
        if (_kalmanProfile != kalmanProfile) {
            _kalmanProfile = kalmanProfile;
            _kalman = nil;
        }
    }
}

- (double)accuracyThreshold { return _accuracyThreshold; }
- (double)accumulatedAccuracy { return sqrt(fmax(0.0, _accumulatedAccSq)); }

- (void)reset {
    @synchronized (self) {
        [_kalman resetWithValue:0.0];
        _accumulatedAccSq = 0.0;
    }
}

- (void)onMotionChange:(BOOL)isMoving {
    if (!isMoving) {
        @synchronized (self) { [_kalman resetWithValue:0.0]; }
    }
}

- (BGGeoFilterResult *)evaluate:(BGGeoLocationMetrics *)m {
    @synchronized (self) {
        BGGeoFilterResult *res = [[BGGeoFilterResult alloc] init];
        if (_accuracyThreshold > 0.0 && m.accuracyCurrent > _accuracyThreshold) {
            res.rejected = YES;
            res.reason = @"low-accuracy";
            return res;
        }
        if (_type == 2 && m.isStationary) {
            if (m.effective > 0.0) {
                double dMax = fmax(m.accuracyCurrent, 3.0);
                _accumulatedAccSq += dMax * dMax;
            }
            res.adjusted = YES;
            res.reason = @"stationary-drift";
            res.distance = m.effective;
            return res;
        }
        double dist = fmax(0.0, _type == 2 ? m.raw : m.effective);
        BOOL bypassKalman = (_type == 2 && m.distanceFilter <= 0.0 && !m.impliedAnomaly);
        if (_useKalman && !bypassKalman) {
            if (!_kalman) _kalman = [[BGGeoKalmanFilter alloc] initWithProfile:_kalmanProfile];
            double df = (m.distanceFilter > 0.0 && m.distanceFilter < 5.0) ? 5.0 : m.distanceFilter;
            [_kalman configureForSpeed:m.speed accuracy:m.accuracyCurrent distanceFilter:df];
            dist = [_kalman processMeasurement:dist accuracy:m.accuracyCurrent];
        }
        BOOL adjusted = NO;
        NSString *reason = @"";
        BOOL exceedsCap = dist > m.capCandidate;
        if (_policy == 0) {
            if (m.impliedAnomaly) reason = @"implied-speed";
        } else if (_policy == 1) {
            if (_type != 2) {
                if (m.distanceFilter > 0.0) {
                    if (dist > m.distanceFilter) { dist = m.distanceFilter; adjusted = YES; reason = @"distance-filter-cap"; }
                } else if (exceedsCap) {
                    dist = m.capCandidate; adjusted = YES; reason = @"kinematic-cap";
                }
            } else if (m.impliedAnomaly) {
                double cap = fmax(m.accCap, m.kinCap);
                if (dist > cap) { dist = cap; adjusted = YES; reason = @"kinematic-cap"; }
            }
        } else {
            if (m.impliedAnomaly || m.raw > m.capCandidate * 1.5) {
                res.rejected = YES;
                res.reason = m.impliedAnomaly ? @"implied-speed" : @"outlier-capped";
                return res;
            }
            if (exceedsCap) {
                dist = m.capCandidate; adjusted = YES;
                reason = m.distanceFilter > 0.0 ? @"distance-filter-cap" : @"kinematic-cap";
            }
        }
        if (m.dt > 0.0 && _maxImpliedSpeed > 0.0 && (dist / m.dt) > _maxImpliedSpeed) {
            dist = _maxImpliedSpeed * m.dt;
            adjusted = YES;
            reason = @"implied-speed";
        }
        if (!adjusted && m.impliedAnomaly) reason = @"implied-speed";
        if (dist < 0.0) dist = 0.0;
        if (dist > 0.0) {
            double dMax = fmax(m.accuracyCurrent, 3.0);
            _accumulatedAccSq += dMax * dMax;
        }
        res.adjusted = adjusted;
        res.reason = reason;
        res.distance = dist;
        return res;
    }
}
@end
