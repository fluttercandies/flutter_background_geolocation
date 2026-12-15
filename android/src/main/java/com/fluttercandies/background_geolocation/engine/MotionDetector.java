package com.fluttercandies.background_geolocation.engine;

import android.content.Context;
import android.hardware.Sensor;
import android.hardware.SensorEvent;
import android.hardware.SensorEventListener;
import android.hardware.SensorManager;
import android.os.Handler;
import android.os.Looper;

import java.util.ArrayDeque;
import java.util.Deque;
import java.util.HashMap;
import java.util.Locale;
import java.util.Map;

/**
 * Sensor + GPS-speed motion classifier with hysteresis stop-detection timers.
 */
public final class MotionDetector implements SensorEventListener {
    public interface MotionCallback {
        void onMotionStateChanged(boolean isMoving);
    }

    private final Context context;
    private final ConfigStore config;
    private final Handler handler = new Handler(Looper.getMainLooper());
    private final Deque<Double> accelMags = new ArrayDeque<>(40);

    private SensorManager sensorManager;
    private MotionCallback callback;
    private volatile String activityType = "unknown";
    private volatile int activityConfidence = 100;
    private volatile double lastSpeed = 0.0;
    private volatile long lastStepAt = 0L;
    private boolean running = false;

    private Runnable evalTicker;
    private Runnable stopTimeoutRunnable;
    private Runnable motionTriggerRunnable;

    public MotionDetector(Context context, ConfigStore config) {
        this.context = context.getApplicationContext();
        this.config = config;
    }

    public Map<String, Object> getCurrentActivityMap() {
        Map<String, Object> m = new HashMap<>();
        m.put("type", activityType);
        m.put("confidence", activityConfidence);
        return m;
    }

    public String getCurrentActivityType() {
        return activityType;
    }

    public void updateGpsSpeed(double speed) {
        if (speed >= 0.0) lastSpeed = speed;
    }

    public void start(MotionCallback cb) {
        if (running) return;
        this.callback = cb;
        if (config.disableMotionActivityUpdates) return;
        running = true;
        sensorManager = (SensorManager) context.getSystemService(Context.SENSOR_SERVICE);
        if (sensorManager != null) {
            Sensor accel = sensorManager.getDefaultSensor(Sensor.TYPE_ACCELEROMETER);
            if (accel != null) {
                sensorManager.registerListener(this, accel, SensorManager.SENSOR_DELAY_NORMAL);
            }
            Sensor step = sensorManager.getDefaultSensor(Sensor.TYPE_STEP_DETECTOR);
            if (step != null) {
                sensorManager.registerListener(this, step, SensorManager.SENSOR_DELAY_NORMAL);
            }
        }
        final long interval = Math.max(2000L, config.activityRecognitionInterval);
        evalTicker = new Runnable() {
            @Override
            public void run() {
                classify();
                if (running) handler.postDelayed(this, interval);
            }
        };
        handler.postDelayed(evalTicker, interval);
    }

    public void stop() {
        running = false;
        cancelTimers();
        if (evalTicker != null) {
            handler.removeCallbacks(evalTicker);
            evalTicker = null;
        }
        if (sensorManager != null) {
            sensorManager.unregisterListener(this);
        }
        synchronized (accelMags) {
            accelMags.clear();
        }
    }

    public void cancelTimers() {
        if (stopTimeoutRunnable != null) {
            handler.removeCallbacks(stopTimeoutRunnable);
            stopTimeoutRunnable = null;
        }
        if (motionTriggerRunnable != null) {
            handler.removeCallbacks(motionTriggerRunnable);
            motionTriggerRunnable = null;
        }
    }

    public void scheduleStopTimeout(final Runnable onStopConfirmed) {
        if (config.disableStopDetection || stopTimeoutRunnable != null) return;
        long totalMs = Math.max(Math.max(0, config.stopTimeout), Math.max(0, config.stopDetectionDelay)) * 60000L;
        if (totalMs <= 0L) {
            onStopConfirmed.run();
            return;
        }
        stopTimeoutRunnable = () -> {
            stopTimeoutRunnable = null;
            onStopConfirmed.run();
        };
        handler.postDelayed(stopTimeoutRunnable, totalMs);
    }

    public void resetStopTimeout() {
        if (stopTimeoutRunnable != null) {
            handler.removeCallbacks(stopTimeoutRunnable);
            stopTimeoutRunnable = null;
        }
    }

    public boolean isTriggerActivityAllowed(String type) {
        String raw = config.triggerActivities != null ? config.triggerActivities.trim() : "";
        if (raw.isEmpty()) return true;
        for (String item : raw.toLowerCase(Locale.US).split(",")) {
            if (item.trim().equals(type.toLowerCase(Locale.US))) return true;
        }
        return false;
    }

    private void classify() {
        double var = computeVariance();
        boolean recentStep = (System.currentTimeMillis() - lastStepAt) < 8000L;
        double sp = lastSpeed;
        String type;
        int conf;
        if (sp >= 8.0) {
            type = "in_vehicle";
            conf = 90;
        } else if (sp >= 4.0) {
            type = var > 4.0 ? "running" : "on_bicycle";
            conf = 82;
        } else if (recentStep || var > 1.8) {
            type = var > 5.0 ? "running" : "walking";
            conf = recentStep ? 92 : 80;
        } else if (var > 0.45 || sp >= 0.8) {
            type = "on_foot";
            conf = 75;
        } else {
            type = "still";
            conf = 95;
        }
        String prev = this.activityType;
        this.activityType = type;
        this.activityConfidence = conf;
        if (!prev.equals(type)) {
            Map<String, Object> evt = new HashMap<>();
            evt.put("activity", type);
            evt.put("type", type);
            evt.put("confidence", conf);
            BGEventBus.getInstance().emit(BGEventBus.ACTIVITYCHANGE, evt);
        }
        if (conf < config.minimumActivityRecognitionConfidence) return;
        if ("still".equals(type)) {
            if (config.isMoving && !config.disableStopDetection) {
                scheduleStopTimeout(() -> {
                    if (callback != null) callback.onMotionStateChanged(false);
                });
            }
        } else {
            resetStopTimeout();
            if (!config.isMoving && isTriggerActivityAllowed(type)) {
                long delay = Math.max(0L, config.motionTriggerDelay);
                if (delay > 0L) {
                    if (motionTriggerRunnable == null) {
                        motionTriggerRunnable = () -> {
                            motionTriggerRunnable = null;
                            if (callback != null && !"still".equals(activityType)) {
                                callback.onMotionStateChanged(true);
                            }
                        };
                        handler.postDelayed(motionTriggerRunnable, delay);
                    }
                } else if (callback != null) {
                    callback.onMotionStateChanged(true);
                }
            }
        }
    }

    private double computeVariance() {
        synchronized (accelMags) {
            int n = accelMags.size();
            if (n < 3) return 0.0;
            double sum = 0.0;
            for (double v : accelMags) sum += v;
            double mean = sum / n;
            double sq = 0.0;
            for (double v : accelMags) {
                double d = v - mean;
                sq += d * d;
            }
            return sq / n;
        }
    }

    @Override
    public void onSensorChanged(SensorEvent event) {
        if (event.sensor.getType() == Sensor.TYPE_ACCELEROMETER) {
            double mag = Math.sqrt(event.values[0] * event.values[0] + event.values[1] * event.values[1] + event.values[2] * event.values[2]);
            synchronized (accelMags) {
                if (accelMags.size() >= 40) accelMags.removeFirst();
                accelMags.addLast(mag);
            }
        } else if (event.sensor.getType() == Sensor.TYPE_STEP_DETECTOR) {
            lastStepAt = System.currentTimeMillis();
        }
    }

    @Override
    public void onAccuracyChanged(Sensor sensor, int accuracy) {
    }
}
