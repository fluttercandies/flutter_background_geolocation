package com.fluttercandies.background_geolocation.engine;

import org.junit.Test;

import java.util.Arrays;
import java.util.Calendar;
import java.util.List;
import java.util.Locale;

import static org.junit.Assert.*;

public class BGGeoCoreMathTest {
    @Test
    public void testMiniballEnclosesSquare() {
        List<double[]> square = Arrays.asList(
                new double[]{39.9000, 116.4000},
                new double[]{39.9000, 116.4020},
                new double[]{39.9020, 116.4020},
                new double[]{39.9020, 116.4000}
        );
        GeoMath.EnclosingCircle mec = GeoMath.minimumEnclosingCircle(square);
        assertEquals(39.9010, mec.latitude, 0.0002);
        assertEquals(116.4010, mec.longitude, 0.0002);
        for (double[] v : square) {
            double d = GeoMath.haversineMeters(mec.latitude, mec.longitude, v[0], v[1]);
            assertTrue("vertex must lie inside MEC: d=" + d + " r=" + mec.radius, d <= mec.radius + 1.0);
        }
    }

    @Test
    public void testPolygon16PointAccuracySampling() {
        List<double[]> square = Arrays.asList(
                new double[]{39.9000, 116.4000},
                new double[]{39.9000, 116.4020},
                new double[]{39.9020, 116.4020},
                new double[]{39.9020, 116.4000}
        );
        GeoMath.PolygonHit center = GeoMath.evaluateLocationInPolygon(39.9010, 116.4010, 10.0, square);
        assertTrue(center.centerInside);
        assertEquals(1.0f, center.overlapRatio, 0.01f);

        GeoMath.PolygonHit farOutside = GeoMath.evaluateLocationInPolygon(39.9100, 116.4100, 10.0, square);
        assertFalse(farOutside.centerInside);
        assertEquals(0.0f, farOutside.overlapRatio, 0.01f);
    }

    @Test
    public void testKalmanFilterConvergence() {
        KalmanFilter kf = new KalmanFilter(0);
        kf.configureForSpeed(5.0, 10.0, 10.0);
        double first = kf.process(10.0, 10.0);
        assertEquals(10.0, first, 1e-6);
        double spike = kf.process(100.0, 50.0);
        assertTrue("Kalman should damp noisy spike", spike < 60.0 && spike > 10.0);
    }

    @Test
    public void testScheduleParser() {
        ScheduleManager.Rule rule = ScheduleManager.Rule.parse("1-7 09:00-17:30 geofence");
        assertNotNull(rule);
        assertEquals(0, rule.trackingMode);
        Calendar inside = Calendar.getInstance(Locale.US);
        inside.set(Calendar.HOUR_OF_DAY, 10);
        inside.set(Calendar.MINUTE, 15);
        assertTrue(rule.isActiveAt(inside));
        Calendar outside = Calendar.getInstance(Locale.US);
        outside.set(Calendar.HOUR_OF_DAY, 20);
        outside.set(Calendar.MINUTE, 0);
        assertFalse(rule.isActiveAt(outside));
    }
}
