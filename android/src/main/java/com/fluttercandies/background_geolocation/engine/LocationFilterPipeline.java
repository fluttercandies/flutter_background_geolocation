package com.fluttercandies.background_geolocation.engine;

import android.location.Location;
import androidx.annotation.Nullable;

/**
 * Rolling-window kinematic & drift metrics + multi-policy LocationFilter matching design.
 */
public final class LocationFilterPipeline {
    public static final int TYPE_TRACKING = 0;
    public static final int TYPE_GEOFENCE = 1;
    public static final int TYPE_ODOMETER = 2;

    public static final class Metrics {
        public Location current;
        public Location previous;
        public double raw;
        public double effective;
        public double dt;
        public double speed;
        public double impliedSpeed;
        public double accuracyCurrent;
        public double accuracyPrev;
        public double distanceFilter;
        public double rollingAverage;
        public boolean impliedAnomaly;
        public double accCap;
        public double kinCap;
        public double capCandidate;
        public double bearing = Double.NaN;
        public double jerk;
        public double speedStability;
        public double bearingStability;
        public boolean isStationary;
        public double stationaryConfidence;
        public boolean isOscillating;
    }

    public static final class FilterResult {
        public final boolean rejected;
        public final boolean adjusted;
        public final String reason;
        public final double distance;

        public FilterResult(boolean rejected, boolean adjusted, String reason, double distance) {
            this.rejected = rejected;
            this.adjusted = adjusted;
            this.reason = reason;
            this.distance = distance;
        }
    }

    private double maxImpliedSpeed = 60.0;
    private double maxBurstDistance = 300.0;
    private double burstWindow = 10.0;
    private int rollingWindow = 5;

    private Location lastLocation;
    private int rbHead = 0;
    private int rbCount = 0;
    private double rbEffSum = 0.0;
    private double rbSpeedSum = 0.0;
    private final double[] rbEff = new double[20];
    private final double[] rbSpeed = new double[20];
    private final double[] rbBearing = new double[20];

    public synchronized void configure(int rollingWindow, double maxImpliedSpeed, double maxBurstDistance, double burstWindow) {
        this.rollingWindow = Math.max(3, Math.min(rollingWindow, 20));
        this.maxImpliedSpeed = Math.max(1.0, Math.min(maxImpliedSpeed, 200.0));
        this.maxBurstDistance = Math.max(5.0, Math.min(maxBurstDistance, 2000.0));
        this.burstWindow = Math.max(0.2, Math.min(burstWindow, 120.0));
    }

    public synchronized void reset() {
        lastLocation = null;
        clearRing();
    }

    public synchronized void onMotionChange(boolean isMoving) {
        if (!isMoving) clearRing();
    }

    private void clearRing() {
        rbHead = 0;
        rbCount = 0;
        rbEffSum = 0.0;
        rbSpeedSum = 0.0;
        for (int i = 0; i < 20; i++) {
            rbEff[i] = 0.0;
            rbSpeed[i] = 0.0;
            rbBearing[i] = 0.0;
        }
    }

    public synchronized Metrics compute(Location current, @Nullable Location previous, double distanceFilter) {
        Metrics m = new Metrics();
        m.current = current;
        m.distanceFilter = Math.max(0.0, distanceFilter);
        Location prev = previous != null ? previous : lastLocation;
        lastLocation = current;
        m.previous = prev;
        m.accuracyCurrent = Math.max(current.getAccuracy(), 0.0f);

        if (prev == null) {
            m.speed = current.hasSpeed() ? current.getSpeed() : 0.0;
            return m;
        }

        double dt = Math.max(0.0, (current.getTime() - prev.getTime()) / 1000.0);
        if (dt < 0.001) dt = 0.0;
        m.dt = dt;
        m.accuracyPrev = Math.max(prev.getAccuracy(), 0.0f);

        double raw = GeoMath.haversineMeters(prev.getLatitude(), prev.getLongitude(), current.getLatitude(), current.getLongitude());
        m.raw = raw;
        if (raw <= 0.0) {
            m.speed = current.hasSpeed() ? current.getSpeed() : 0.0;
            return m;
        }

        double impliedSpeed = dt > 0.0 ? raw / dt : 0.0;
        m.impliedSpeed = impliedSpeed;
        double prevSpeed = prev.hasSpeed() ? prev.getSpeed() : 0.0;
        double speed = current.hasSpeed() ? current.getSpeed() : impliedSpeed;
        m.speed = speed;
        m.jerk = dt > 0.0 ? (speed - prevSpeed) / dt : 0.0;

        double combinedAcc = Math.hypot(m.accuracyCurrent, m.accuracyPrev);
        double effective = Math.max(0.0, raw - combinedAcc);
        m.effective = effective;

        double bearing = GeoMath.initialBearingDeg(prev.getLatitude(), prev.getLongitude(), current.getLatitude(), current.getLongitude());
        m.bearing = bearing;

        boolean anomaly = impliedSpeed > maxImpliedSpeed || (raw > maxBurstDistance && dt <= burstWindow);
        m.impliedAnomaly = anomaly;

        double prevAvg = rbCount > 0 ? rbEffSum / rbCount : (m.distanceFilter > 0.0 ? raw : 5.0);
        double accCap = Math.max(m.accuracyCurrent, m.accuracyPrev) * 3.0;
        double kinCap = Math.max(Math.max(prevSpeed, speed), 0.0) * 2.0 * dt;
        double capCandidate = m.distanceFilter > 0.0
                ? Math.max(Math.max(prevAvg * 3.0, raw * 3.0), kinCap)
                : Math.max(5.0, Math.max(prevAvg * 3.0, Math.max(accCap, kinCap)));

        pushSample(effective, speed, bearing);
        m.rollingAverage = rbCount > 0 ? rbEffSum / rbCount : 0.0;
        m.accCap = accCap;
        m.kinCap = kinCap;
        m.capCandidate = capCandidate;
        m.speedStability = speedStability();
        m.bearingStability = bearingStability();

        if (rbCount >= 3 && effective <= 1.0) {
            double sp = current.hasSpeed() ? current.getSpeed() : -1.0;
            boolean lowSpeed = sp >= 0.0 && sp < 1.0;
            boolean stableSpeed = m.speedStability > 0.7;
            boolean erraticBearing = m.bearingStability < 0.3;
            boolean withinAcc = raw < m.accuracyCurrent * 1.5;
            boolean lowJerk = Math.abs(m.jerk) < 0.5;
            boolean osc = erraticBearing && withinAcc && lowSpeed;
            m.isOscillating = osc;
            double conf = 0.0;
            if (lowSpeed) conf += sp < 0.5 ? 0.4 : 0.3;
            if (stableSpeed) conf += m.speedStability * 0.2;
            if (erraticBearing) conf += (1.0 - m.bearingStability) * 0.15;
            if (withinAcc) conf += 0.15;
            if (lowJerk) conf += 0.1;
            conf = Math.max(0.0, Math.min(1.0, conf));
            m.stationaryConfidence = conf;
            m.isStationary = conf > 0.6 || (osc && conf > 0.5);
        }
        return m;
    }

    private void pushSample(double eff, double speed, double bearing) {
        if (rbCount == rollingWindow) {
            rbEffSum -= rbEff[rbHead];
            rbSpeedSum -= rbSpeed[rbHead];
        } else {
            rbCount++;
        }
        rbEff[rbHead] = eff;
        rbSpeed[rbHead] = speed;
        rbBearing[rbHead] = bearing;
        rbEffSum += eff;
        rbSpeedSum += speed;
        rbHead = (rbHead + 1) % rollingWindow;
    }

    private double speedStability() {
        if (rbCount <= 0) return 0.0;
        double mean = rbSpeedSum / rbCount;
        double sq = 0.0;
        for (int i = 0; i < rbCount; i++) {
            int idx = (rbHead - 1 - i + rollingWindow) % rollingWindow;
            double d = rbSpeed[idx] - mean;
            sq += d * d;
        }
        double var = sq / rbCount;
        return Double.isNaN(var) ? 0.0 : 1.0 / (var + 1.0);
    }

    private double bearingStability() {
        if (rbCount <= 0) return 0.0;
        double cosSum = 0.0, sinSum = 0.0;
        for (int i = 0; i < rbCount; i++) {
            int idx = (rbHead - 1 - i + rollingWindow) % rollingWindow;
            double rad = Math.toRadians(rbBearing[idx]);
            cosSum += Math.cos(rad);
            sinSum += Math.sin(rad);
        }
        double mc = cosSum / rbCount;
        double ms = sinSum / rbCount;
        if (Math.hypot(mc, ms) <= 1e-9) return 0.0;
        double meanRad = Math.atan2(ms, mc);
        double sq = 0.0;
        for (int i = 0; i < rbCount; i++) {
            int idx = (rbHead - 1 - i + rollingWindow) % rollingWindow;
            double diff = Math.toRadians(rbBearing[idx]) - meanRad;
            if (diff > Math.PI) diff -= 2.0 * Math.PI;
            if (diff < -Math.PI) diff += 2.0 * Math.PI;
            sq += diff * diff;
        }
        double var = sq / rbCount;
        return Double.isNaN(var) ? 0.0 : 1.0 / (var + 1.0);
    }

    public static final class FilterInstance {
        private final int type;
        private int policy = 1;
        private double accuracyThreshold = 100.0;
        private boolean useKalman = true;
        private int kalmanProfile = 0;
        private double maxImpliedSpeed = 60.0;
        private KalmanFilter kalman;
        private double accumulatedAccSq = 0.0;

        public FilterInstance(int type) {
            this.type = type;
        }

        public synchronized void configure(int policy, double accuracyThreshold, boolean useKalman, int kalmanProfile, double maxImpliedSpeed) {
            this.policy = policy;
            this.accuracyThreshold = accuracyThreshold;
            this.useKalman = useKalman;
            this.maxImpliedSpeed = maxImpliedSpeed;
            if (this.kalmanProfile != kalmanProfile) {
                this.kalmanProfile = kalmanProfile;
                this.kalman = null;
            }
        }

        public double getAccuracyThreshold() {
            return accuracyThreshold;
        }

        public double getAccumulatedAccuracy() {
            return Math.sqrt(Math.max(0.0, accumulatedAccSq));
        }

        public synchronized void reset() {
            if (kalman != null) kalman.reset(0.0);
            accumulatedAccSq = 0.0;
        }

        public synchronized void onMotionChange(boolean isMoving) {
            if (!isMoving && kalman != null) kalman.reset(0.0);
        }

        public synchronized FilterResult evaluate(Metrics m) {
            if (accuracyThreshold > 0.0 && m.accuracyCurrent > accuracyThreshold) {
                return new FilterResult(true, false, "low-accuracy", 0.0);
            }
            if (type == TYPE_ODOMETER && m.isStationary) {
                if (m.effective > 0.0) {
                    double dMax = Math.max(m.accuracyCurrent, 3.0);
                    accumulatedAccSq += dMax * dMax;
                }
                return new FilterResult(false, true, "stationary-drift", m.effective);
            }
            double dist = Math.max(0.0, type == TYPE_ODOMETER ? m.raw : m.effective);
            boolean bypassKalman = type == TYPE_ODOMETER && m.distanceFilter <= 0.0 && !m.impliedAnomaly;
            if (useKalman && !bypassKalman) {
                if (kalman == null) kalman = new KalmanFilter(kalmanProfile);
                double df = (m.distanceFilter > 0.0 && m.distanceFilter < 5.0) ? 5.0 : m.distanceFilter;
                kalman.configureForSpeed(m.speed, m.accuracyCurrent, df);
                dist = kalman.process(dist, m.accuracyCurrent);
            }
            boolean adjusted = false;
            String reason = "";
            boolean exceedsCap = dist > m.capCandidate;
            if (policy == 0) {
                if (m.impliedAnomaly) reason = "implied-speed";
            } else if (policy == 1) {
                if (type != TYPE_ODOMETER) {
                    if (m.distanceFilter > 0.0) {
                        if (dist > m.distanceFilter) {
                            dist = m.distanceFilter;
                            adjusted = true;
                            reason = "distance-filter-cap";
                        }
                    } else if (exceedsCap) {
                        dist = m.capCandidate;
                        adjusted = true;
                        reason = "kinematic-cap";
                    }
                } else if (m.impliedAnomaly) {
                    double cap = Math.max(m.accCap, m.kinCap);
                    if (dist > cap) {
                        dist = cap;
                        adjusted = true;
                        reason = "kinematic-cap";
                    }
                }
            } else {
                if (m.impliedAnomaly || m.raw > m.capCandidate * 1.5) {
                    return new FilterResult(true, false, m.impliedAnomaly ? "implied-speed" : "outlier-capped", 0.0);
                }
                if (exceedsCap) {
                    dist = m.capCandidate;
                    adjusted = true;
                    reason = m.distanceFilter > 0.0 ? "distance-filter-cap" : "kinematic-cap";
                }
            }
            if (m.dt > 0.0 && maxImpliedSpeed > 0.0 && (dist / m.dt) > maxImpliedSpeed) {
                dist = maxImpliedSpeed * m.dt;
                adjusted = true;
                reason = "implied-speed";
            }
            if (!adjusted && m.impliedAnomaly) reason = "implied-speed";
            if (dist < 0.0) dist = 0.0;
            if (dist > 0.0) {
                double dMax = Math.max(m.accuracyCurrent, 3.0);
                accumulatedAccSq += dMax * dMax;
            }
            return new FilterResult(false, adjusted, reason, dist);
        }
    }
}
