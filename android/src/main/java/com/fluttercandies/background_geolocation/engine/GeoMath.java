package com.fluttercandies.background_geolocation.engine;

import java.util.List;

/**
 * Pure Java geodesy, Welzl Miniball Minimum Enclosing Circle, and 16-point GPS accuracy-circle Polygon PIP.
 * Matches native algorithms from libbackground_geolocation.so.
 */
public final class GeoMath {
    public static final double EARTH_RADIUS_M = 6371000.0;
    private static final double DEG_TO_RAD = Math.PI / 180.0;
    private static final double RAD_TO_DEG = 180.0 / Math.PI;

    private static final class Pt {
        final double x;
        final double y;

        Pt(double x, double y) {
            this.x = x;
            this.y = y;
        }
    }

    private static final class Circle {
        final double x;
        final double y;
        final double r;

        Circle(double x, double y, double r) {
            this.x = x;
            this.y = y;
            this.r = r;
        }
    }

    public static final class EnclosingCircle {
        public final double latitude;
        public final double longitude;
        public final double radius;

        public EnclosingCircle(double latitude, double longitude, double radius) {
            this.latitude = latitude;
            this.longitude = longitude;
            this.radius = radius;
        }
    }

    public static final class PolygonHit {
        public final float overlapRatio;
        public final boolean centerInside;

        public PolygonHit(float overlapRatio, boolean centerInside) {
            this.overlapRatio = overlapRatio;
            this.centerInside = centerInside;
        }
    }

    public static double haversineMeters(double lat1, double lon1, double lat2, double lon2) {
        double dLat = (lat2 - lat1) * DEG_TO_RAD;
        double dLon = (lon2 - lon1) * DEG_TO_RAD;
        double rLat1 = lat1 * DEG_TO_RAD;
        double rLat2 = lat2 * DEG_TO_RAD;
        double a = Math.sin(dLat / 2.0) * Math.sin(dLat / 2.0)
                + Math.cos(rLat1) * Math.cos(rLat2) * Math.sin(dLon / 2.0) * Math.sin(dLon / 2.0);
        double c = 2.0 * Math.atan2(Math.sqrt(a), Math.sqrt(Math.max(0.0, 1.0 - a)));
        return EARTH_RADIUS_M * c;
    }

    public static double initialBearingDeg(double lat1, double lon1, double lat2, double lon2) {
        double p1 = lat1 * DEG_TO_RAD;
        double p2 = lat2 * DEG_TO_RAD;
        double dLon = (lon2 - lon1) * DEG_TO_RAD;
        double y = Math.sin(dLon) * Math.cos(p2);
        double x = Math.cos(p1) * Math.sin(p2) - Math.sin(p1) * Math.cos(p2) * Math.cos(dLon);
        double deg = (Math.atan2(y, x) * RAD_TO_DEG) % 360.0;
        return deg < 0.0 ? deg + 360.0 : deg;
    }

    public static double deltaBearingDeg(double a, double b) {
        double d = (((a % 360.0) + 360.0) % 360.0) - (((b % 360.0) + 360.0) % 360.0);
        if (d > 180.0) d -= 360.0;
        if (d < -180.0) d += 360.0;
        return d;
    }

    public static EnclosingCircle minimumEnclosingCircle(List<double[]> vertices) {
        if (vertices == null || vertices.isEmpty()) {
            return new EnclosingCircle(0.0, 0.0, 0.0);
        }
        if (vertices.size() == 1) {
            return new EnclosingCircle(vertices.get(0)[0], vertices.get(0)[1], 10.0);
        }
        double meanLat = 0.0;
        double meanLon = 0.0;
        for (double[] v : vertices) {
            meanLat += v[0];
            meanLon += v[1];
        }
        meanLat /= vertices.size();
        meanLon /= vertices.size();
        double cosLat = Math.max(Math.cos(meanLat * DEG_TO_RAD), 1e-6);

        Pt[] pts = new Pt[vertices.size()];
        for (int i = 0; i < vertices.size(); i++) {
            double[] v = vertices.get(i);
            double y = (v[0] - meanLat) * DEG_TO_RAD * EARTH_RADIUS_M;
            double x = (v[1] - meanLon) * DEG_TO_RAD * EARTH_RADIUS_M * cosLat;
            pts[i] = new Pt(x, y);
        }

        Circle c = miniball(pts);
        double centerLat = meanLat + (c.y / EARTH_RADIUS_M) * RAD_TO_DEG;
        double centerLon = meanLon + (c.x / (EARTH_RADIUS_M * cosLat)) * RAD_TO_DEG;
        double maxDist = c.r;
        for (double[] v : vertices) {
            double d = haversineMeters(centerLat, centerLon, v[0], v[1]);
            if (d > maxDist) maxDist = d;
        }
        return new EnclosingCircle(centerLat, centerLon, Math.max(maxDist, 10.0));
    }

    private static Circle miniball(Pt[] pts) {
        Circle c = new Circle(pts[0].x, pts[0].y, 0.0);
        for (int i = 1; i < pts.length; i++) {
            if (!inCircle(c, pts[i])) {
                c = new Circle(pts[i].x, pts[i].y, 0.0);
                for (int j = 0; j < i; j++) {
                    if (!inCircle(c, pts[j])) {
                        c = from2(pts[i], pts[j]);
                        for (int k = 0; k < j; k++) {
                            if (!inCircle(c, pts[k])) {
                                c = from3(pts[i], pts[j], pts[k]);
                            }
                        }
                    }
                }
            }
        }
        return c;
    }

    private static boolean inCircle(Circle c, Pt p) {
        return Math.hypot(p.x - c.x, p.y - c.y) <= c.r + 1e-6;
    }

    private static Circle from2(Pt a, Pt b) {
        return new Circle((a.x + b.x) * 0.5, (a.y + b.y) * 0.5, Math.hypot(a.x - b.x, a.y - b.y) * 0.5);
    }

    private static Circle from3(Pt a, Pt b, Pt c) {
        double d = 2.0 * (a.x * (b.y - c.y) + b.x * (c.y - a.y) + c.x * (a.y - b.y));
        if (Math.abs(d) < 1e-9) {
            Circle c1 = from2(a, b);
            Circle c2 = from2(b, c);
            Circle c3 = from2(a, c);
            if (c1.r >= c2.r && c1.r >= c3.r) return c1;
            return c2.r >= c3.r ? c2 : c3;
        }
        double a2 = a.x * a.x + a.y * a.y;
        double b2 = b.x * b.x + b.y * b.y;
        double c2 = c.x * c.x + c.y * c.y;
        double ux = (a2 * (b.y - c.y) + b2 * (c.y - a.y) + c2 * (a.y - b.y)) / d;
        double uy = (a2 * (c.x - b.x) + b2 * (a.x - c.x) + c2 * (b.x - a.x)) / d;
        return new Circle(ux, uy, Math.hypot(ux - a.x, uy - a.y));
    }

    public static boolean pointInPolygon(double lat, double lon, List<double[]> vertices) {
        int n = vertices != null ? vertices.size() : 0;
        if (n < 3) return false;
        boolean inside = false;
        for (int i = 0, j = n - 1; i < n; j = i++) {
            double xi = vertices.get(i)[0];
            double yi = vertices.get(i)[1];
            double xj = vertices.get(j)[0];
            double yj = vertices.get(j)[1];
            double denom = (yj - yi) == 0.0 ? 1e-12 : (yj - yi);
            boolean intersect = ((yi > lon) != (yj > lon)) && (lat < (xj - xi) * (lon - yi) / denom + xi);
            if (intersect) inside = !inside;
        }
        return inside;
    }

    public static PolygonHit evaluateLocationInPolygon(double lat, double lon, double accuracyMeters, List<double[]> vertices) {
        boolean centerInside = pointInPolygon(lat, lon, vertices);
        if (vertices == null || vertices.size() < 3) {
            return new PolygonHit(0.0f, false);
        }
        double latRad = lat * DEG_TO_RAD;
        double lonRad = lon * DEG_TO_RAD;
        double angularRadius = Math.max(accuracyMeters, 0.0) / EARTH_RADIUS_M;
        double stepAngle = (2.0 * Math.PI) / 16.0;
        int insideCount = 0;
        for (int i = 0; i < 16; i++) {
            double theta = i * stepAngle;
            double sLat = (latRad + Math.sin(theta) * angularRadius) * RAD_TO_DEG;
            double sLon = (lonRad + Math.cos(theta) * angularRadius) * RAD_TO_DEG;
            if (pointInPolygon(sLat, sLon, vertices)) {
                insideCount++;
            }
        }
        return new PolygonHit(insideCount / 16.0f, centerInside);
    }
}
