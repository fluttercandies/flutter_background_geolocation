/**
 * Geodesy, Miniball (Minimum Enclosing Circle), and 16-point accuracy-circle Polygon PIP.
 * Matches native algorithms from native geodesic & filtering specification and BGGeoEngine.
 */
export class Point2D {
  x: number;
  y: number;

  constructor(x: number, y: number) {
    this.x = x;
    this.y = y;
  }
}

export class Circle2D {
  x: number;
  y: number;
  r: number;

  constructor(x: number, y: number, r: number) {
    this.x = x;
    this.y = y;
    this.r = r;
  }
}

export class EnclosingCircleGeo {
  latitude: number;
  longitude: number;
  radius: number;

  constructor(latitude: number, longitude: number, radius: number) {
    this.latitude = latitude;
    this.longitude = longitude;
    this.radius = radius;
  }
}

export class PolygonHitResult {
  overlapRatio: number; // 0.0..1.0 across 16 accuracy-circle perimeter samples
  centerInside: boolean;

  constructor(overlapRatio: number, centerInside: boolean) {
    this.overlapRatio = overlapRatio;
    this.centerInside = centerInside;
  }
}

const EARTH_RADIUS_M = 6371000.0;
const DEG_TO_RAD = Math.PI / 180.0;
const RAD_TO_DEG = 180.0 / Math.PI;

export class GeoMath {
  static haversineMeters(lat1: number, lon1: number, lat2: number, lon2: number): number {
    const dLat = (lat2 - lat1) * DEG_TO_RAD;
    const dLon = (lon2 - lon1) * DEG_TO_RAD;
    const rLat1 = lat1 * DEG_TO_RAD;
    const rLat2 = lat2 * DEG_TO_RAD;
    const a = Math.sin(dLat / 2.0) * Math.sin(dLat / 2.0) +
      Math.cos(rLat1) * Math.cos(rLat2) * Math.sin(dLon / 2.0) * Math.sin(dLon / 2.0);
    const c = 2.0 * Math.atan2(Math.sqrt(a), Math.sqrt(Math.max(0.0, 1.0 - a)));
    return EARTH_RADIUS_M * c;
  }

  static initialBearingDeg(lat1: number, lon1: number, lat2: number, lon2: number): number {
    const p1 = lat1 * DEG_TO_RAD;
    const p2 = lat2 * DEG_TO_RAD;
    const dLon = (lon2 - lon1) * DEG_TO_RAD;
    const y = Math.sin(dLon) * Math.cos(p2);
    const x = Math.cos(p1) * Math.sin(p2) - Math.sin(p1) * Math.cos(p2) * Math.cos(dLon);
    const deg = (Math.atan2(y, x) * RAD_TO_DEG) % 360.0;
    return deg < 0.0 ? deg + 360.0 : deg;
  }

  static deltaBearingDeg(a: number, b: number): number {
    let d = ((a % 360.0 + 360.0) % 360.0) - ((b % 360.0 + 360.0) % 360.0);
    if (d > 180.0) {
      d -= 360.0;
    }
    if (d < -180.0) {
      d += 360.0;
    }
    return d;
  }

  /**
   * Computes Minimum Enclosing Circle (Welzl iterative/recursive) of polygon vertices [[lat, lng], ...].
   */
  static minimumEnclosingCircle(vertices: Array<Array<number>>): EnclosingCircleGeo {
    if (vertices.length === 0) {
      return new EnclosingCircleGeo(0.0, 0.0, 0.0);
    }
    if (vertices.length === 1) {
      return new EnclosingCircleGeo(vertices[0][0], vertices[0][1], 10.0);
    }

    // Project into local tangent plane (meters around mean lat/lon)
    let meanLat = 0.0;
    let meanLon = 0.0;
    for (let i = 0; i < vertices.length; i++) {
      meanLat += vertices[i][0];
      meanLon += vertices[i][1];
    }
    meanLat /= vertices.length;
    meanLon /= vertices.length;
    const cosLat = Math.max(Math.cos(meanLat * DEG_TO_RAD), 1e-6);

    const pts: Array<Point2D> = [];
    for (let i = 0; i < vertices.length; i++) {
      const y = (vertices[i][0] - meanLat) * DEG_TO_RAD * EARTH_RADIUS_M;
      const x = (vertices[i][1] - meanLon) * DEG_TO_RAD * EARTH_RADIUS_M * cosLat;
      pts.push(new Point2D(x, y));
    }

    const circle = GeoMath.computeMiniball(pts);
    const centerLat = meanLat + (circle.y / EARTH_RADIUS_M) * RAD_TO_DEG;
    const centerLon = meanLon + (circle.x / (EARTH_RADIUS_M * cosLat)) * RAD_TO_DEG;

    // Verify exact max haversine radius + small safety margin
    let maxDist = circle.r;
    for (let i = 0; i < vertices.length; i++) {
      const d = GeoMath.haversineMeters(centerLat, centerLon, vertices[i][0], vertices[i][1]);
      if (d > maxDist) {
        maxDist = d;
      }
    }
    return new EnclosingCircleGeo(centerLat, centerLon, Math.max(maxDist, 10.0));
  }

  private static computeMiniball(points: Array<Point2D>): Circle2D {
    // Iterative Welzl / incremental MEC
    let c = new Circle2D(points[0].x, points[0].y, 0.0);
    for (let i = 1; i < points.length; i++) {
      if (!GeoMath.isInCircle(c, points[i])) {
        c = new Circle2D(points[i].x, points[i].y, 0.0);
        for (let j = 0; j < i; j++) {
          if (!GeoMath.isInCircle(c, points[j])) {
            c = GeoMath.circleFrom2(points[i], points[j]);
            for (let k = 0; k < j; k++) {
              if (!GeoMath.isInCircle(c, points[k])) {
                c = GeoMath.circleFrom3(points[i], points[j], points[k]);
              }
            }
          }
        }
      }
    }
    return c;
  }

  private static isInCircle(c: Circle2D, p: Point2D): boolean {
    const dx = p.x - c.x;
    const dy = p.y - c.y;
    return Math.hypot(dx, dy) <= c.r + 1e-6;
  }

  private static circleFrom2(a: Point2D, b: Point2D): Circle2D {
    const cx = (a.x + b.x) * 0.5;
    const cy = (a.y + b.y) * 0.5;
    const r = Math.hypot(a.x - b.x, a.y - b.y) * 0.5;
    return new Circle2D(cx, cy, r);
  }

  private static circleFrom3(a: Point2D, b: Point2D, c: Point2D): Circle2D {
    const ax = a.x;
    const ay = a.y;
    const bx = b.x;
    const by = b.y;
    const cx = c.x;
    const cy = c.y;
    const d = 2.0 * (ax * (by - cy) + bx * (cy - ay) + cx * (ay - by));
    if (Math.abs(d) < 1e-9) {
      // Collinear: pick largest 2-point circle
      const c1 = GeoMath.circleFrom2(a, b);
      const c2 = GeoMath.circleFrom2(b, c);
      const c3 = GeoMath.circleFrom2(a, c);
      if (c1.r >= c2.r && c1.r >= c3.r) {
        return c1;
      }
      return c2.r >= c3.r ? c2 : c3;
    }
    const a2 = ax * ax + ay * ay;
    const b2 = bx * bx + by * by;
    const c2 = cx * cx + cy * cy;
    const ux = (a2 * (by - cy) + b2 * (cy - ay) + c2 * (ay - by)) / d;
    const uy = (a2 * (cx - bx) + b2 * (ax - cx) + c2 * (bx - ax)) / d;
    const r = Math.hypot(ux - ax, uy - ay);
    return new Circle2D(ux, uy, r);
  }

  /**
   * Standard ray-casting point-in-polygon check.
   */
  static pointInPolygon(lat: number, lon: number, vertices: Array<Array<number>>): boolean {
    const n = vertices.length;
    if (n < 3) {
      return false;
    }
    let inside = false;
    for (let i = 0, j = n - 1; i < n; j = i++) {
      const xi = vertices[i][0];
      const yi = vertices[i][1];
      const xj = vertices[j][0];
      const yj = vertices[j][1];
      const intersect = ((yi > lon) !== (yj > lon)) &&
        (lat < (xj - xi) * (lon - yi) / ((yj - yi) === 0 ? 1e-12 : (yj - yi)) + xi);
      if (intersect) {
        inside = !inside;
      }
    }
    return inside;
  }

  /**
   * 16-point GPS accuracy-circle sampling + center point PIP check.
   * Evaluates accuracy-circle overlap against a polygon via 16-point ray-casting.
   */
  static evaluateLocationInPolygon(
    lat: number,
    lon: number,
    accuracyMeters: number,
    vertices: Array<Array<number>>
  ): PolygonHitResult {
    const centerInside = GeoMath.pointInPolygon(lat, lon, vertices);
    if (vertices.length < 3) {
      return new PolygonHitResult(0.0, false);
    }
    const latRad = lat * DEG_TO_RAD;
    const lonRad = lon * DEG_TO_RAD;
    const angularRadius = Math.max(accuracyMeters, 0.0) / EARTH_RADIUS_M;
    const stepAngle = (2.0 * Math.PI) / 16.0;

    let insideCount = 0;
    for (let i = 0; i < 16; i++) {
      const theta = i * stepAngle;
      const dLat = Math.sin(theta) * angularRadius;
      const dLon = Math.cos(theta) * angularRadius;
      const sampleLat = (latRad + dLat) * RAD_TO_DEG;
      const sampleLon = (lonRad + dLon) * RAD_TO_DEG;
      if (GeoMath.pointInPolygon(sampleLat, sampleLon, vertices)) {
        insideCount += 1;
      }
    }
    return new PolygonHitResult(insideCount / 16.0, centerInside);
  }
}
