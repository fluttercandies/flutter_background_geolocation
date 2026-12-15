package com.fluttercandies.background_geolocation.engine;

/**
 * Adaptive 1D Kalman Filter on step distance deltas matching KalmanFilter & KalmanTuning.
 */
public final class KalmanFilter {
    private double x;
    private double p;
    private double q;
    private double r;
    private boolean coldStart = true;

    public KalmanFilter(int profileId) {
        if (profileId == 2) {
            // Conservative
            this.q = 0.1;
            this.r = 3.5;
        } else if (profileId == 1) {
            // Aggressive
            this.q = 0.5;
            this.r = 6.0;
        } else {
            // Default
            this.q = 0.25;
            this.r = 4.0;
        }
        this.p = 10.0;
        this.x = 0.0;
    }

    public void configureForSpeed(double speed, double accuracy, double distanceFilter) {
        double acc = accuracy <= 0.0 ? 2.0 : Math.max(2.0, Math.min(100.0, accuracy));
        this.r = Math.max(4.0, Math.min(10000.0, acc * acc));

        double speedScale = speed < 3.0 ? 1.0 : (speed < 20.0 ? 2.0 : 3.5);
        double qBase = Math.max(1.0, Math.max(speedScale, Math.max(distanceFilter, 5.0) * 0.3));
        this.q = Math.max(0.1, Math.min(400.0, qBase * qBase));
    }

    private double effectiveR(double accuracy) {
        if (accuracy <= 0.0) return this.r;
        double acc = Math.max(2.0, Math.min(100.0, accuracy));
        return Math.max(4.0, Math.min(10000.0, acc * acc));
    }

    public double process(double measurement, double accuracy) {
        if (coldStart) {
            coldStart = false;
            x = measurement;
            p = effectiveR(accuracy);
            return x;
        }
        double pPred = p + q;
        double rEff = effectiveR(accuracy);
        double s = pPred + rEff;
        double gain = pPred / Math.max(s, 1e-6);
        double residual = measurement - x;
        x = x + gain * residual;
        p = (1.0 - gain) * pPred;

        double nis = (residual * residual) / Math.max(s, 1e-6);
        if (nis > 1.2) {
            r = Math.min(r * 1.02, 10000.0);
        } else if (nis < 0.8) {
            r = Math.max(r * 0.98, 4.0);
        }
        return x;
    }

    public void reset(double value) {
        x = value;
        coldStart = true;
    }
}
