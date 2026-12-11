import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

/// Geometry helpers for keeping outdoor route connectors outside a building.
final class BuildingPolygonGeometry {
  const BuildingPolygonGeometry._();

  static const _outsideOffsetMeters = 0.25;

  /// Whether [point] is inside [polygon] or on its boundary.
  static bool containsPoint(LatLng point, List<LatLng> polygon) {
    if (polygon.length < 3) {
      return false;
    }

    final frame = _LocalFrame(point);
    final projected = [for (final vertex in polygon) frame.project(vertex)];
    final p = const math.Point<double>(0, 0);

    if (_onBoundary(p, projected)) {
      return true;
    }

    var inside = false;
    for (var i = 0, j = projected.length - 1; i < projected.length; j = i++) {
      final a = projected[i];
      final b = projected[j];
      if ((a.y > p.y) != (b.y > p.y) &&
          p.x < a.x + (p.y - a.y) * (b.x - a.x) / (b.y - a.y)) {
        inside = !inside;
      }
    }
    return inside;
  }

  /// Replaces an inside-building point with the nearest outside position.
  ///
  /// Points on the polygon boundary are also moved outside.
  static LatLng nearestOutsidePoint(LatLng point, List<LatLng> polygon) {
    if (!containsPoint(point, polygon)) {
      return point;
    }
    if (polygon.length < 3) {
      return point;
    }

    final frame = _LocalFrame(polygon.first);
    final localPolygon = [for (final vertex in polygon) frame.project(vertex)];
    final localPoint = frame.project(point);
    final centroid = _centroid(localPolygon);

    var closest = localPoint;
    var closestSquared = double.infinity;
    var closestA = localPolygon.last;
    var closestB = localPolygon.first;

    for (var i = 0; i < localPolygon.length; i++) {
      final a = localPolygon[i];
      final b = localPolygon[(i + 1) % localPolygon.length];
      final candidate = _closestPointOnSegment(localPoint, a, b);
      final dx = candidate.x - localPoint.x;
      final dy = candidate.y - localPoint.y;
      final distanceSquared = dx * dx + dy * dy;
      if (distanceSquared < closestSquared) {
        closestSquared = distanceSquared;
        closest = candidate;
        closestA = a;
        closestB = b;
      }
    }

    var edgeX = closestB.x - closestA.x;
    var edgeY = closestB.y - closestA.y;
    var edgeLength = math.sqrt(edgeX * edgeX + edgeY * edgeY);
    if (edgeLength == 0) {
      edgeLength = 1;
    }
    edgeX /= edgeLength;
    edgeY /= edgeLength;

    // Rotate the edge by 90 degrees and point it away from the polygon centre.
    var normalX = -edgeY;
    var normalY = edgeX;
    final toCentroidX = centroid.x - closest.x;
    final toCentroidY = centroid.y - closest.y;
    if (normalX * toCentroidX + normalY * toCentroidY > 0) {
      normalX = -normalX;
      normalY = -normalY;
    }

    final outside = math.Point<double>(
      closest.x + normalX * _outsideOffsetMeters,
      closest.y + normalY * _outsideOffsetMeters,
    );
    final result = frame.unproject(outside);

    // A 25 cm epsilon should clear the perimeter. Fall back to the projection
    // itself if unexpectedly degenerate, never retaining an inside point.
    if (containsPoint(result, polygon)) {
      return frame.unproject(
        math.Point<double>(
          closest.x + normalX * (_outsideOffsetMeters * 4),
          closest.y + normalY * (_outsideOffsetMeters * 4),
        ),
      );
    }
    return result;
  }

  /// Returns the portions of [segment] that are outside [polygon].
  static List<(LatLng, LatLng)> outsideSegments(
    LatLng start,
    LatLng end,
    List<LatLng> polygon,
  ) {
    if (polygon.length < 3 ||
        (start == end) && !containsPoint(start, polygon)) {
      return [(start, end)];
    }

    final frame = _LocalFrame(polygon.first);
    final localPolygon = [for (final vertex in polygon) frame.project(vertex)];
    final a = frame.project(start);
    final b = frame.project(end);

    final intersections = <double>{0, 1};
    for (var i = 0; i < localPolygon.length; i++) {
      final p = localPolygon[i];
      final q = localPolygon[(i + 1) % localPolygon.length];
      for (final t in _segmentIntersections(a, b, p, q)) {
        intersections.add(t);
      }
    }

    final sorted = intersections.toList()..sort();
    final result = <(LatLng, LatLng)>[];

    for (var i = 0; i < sorted.length - 1; i++) {
      final from = sorted[i];
      final to = sorted[i + 1];
      if (to - from < 1e-9) {
        continue;
      }
      final midpoint = math.Point<double>(
        a.x + (b.x - a.x) * ((from + to) / 2),
        a.y + (b.y - a.y) * ((from + to) / 2),
      );
      if (!_insideOrBoundary(midpoint, localPolygon)) {
        final segmentStart = frame.unproject(_lerp(a, b, from));
        final segmentEnd = frame.unproject(_lerp(a, b, to));
        if (result.isNotEmpty && result.last.$2 == segmentStart) {
          result[result.length - 1] = (result.last.$1, segmentEnd);
        } else {
          result.add((segmentStart, segmentEnd));
        }
      }
    }

    if (result.isEmpty &&
        !_insideOrBoundary(
          math.Point<double>((a.x + b.x) / 2, (a.y + b.y) / 2),
          localPolygon,
        )) {
      return [(start, end)];
    }
    return result;
  }

  /// Whether [point] is inside [polygon], on its boundary, or within
  /// [accuracyMeters] of the polygon boundary.
  static bool withinDistance(
    LatLng point,
    List<LatLng> polygon,
    double accuracyMeters,
  ) {
    if (accuracyMeters < 0) {
      return false;
    }
    if (polygon.length < 3) {
      return false;
    }
    if (containsPoint(point, polygon)) {
      return true;
    }

    final frame = _LocalFrame(point);
    final projectedPoint = frame.project(point);
    final projectedPolygon = [
      for (final vertex in polygon) frame.project(vertex),
    ];

    var nearestSquared = double.infinity;
    for (var i = 0; i < projectedPolygon.length; i++) {
      final a = projectedPolygon[i];
      final b = projectedPolygon[(i + 1) % projectedPolygon.length];
      final closest = _closestPointOnSegment(projectedPoint, a, b);
      final dx = closest.x - projectedPoint.x;
      final dy = closest.y - projectedPoint.y;
      nearestSquared = math.min(nearestSquared, dx * dx + dy * dy);
    }

    return math.sqrt(nearestSquared) <= accuracyMeters;
  }

  static math.Point<double> _lerp(
    math.Point<double> a,
    math.Point<double> b,
    double t,
  ) => math.Point<double>(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t);

  static math.Point<double> _centroid(List<math.Point<double>> polygon) {
    var areaX6 = 0.0;
    var cx = 0.0;
    var cy = 0.0;
    for (var i = 0, j = polygon.length - 1; i < polygon.length; j = i++) {
      final a = polygon[j];
      final b = polygon[i];
      final cross = a.x * b.y - b.x * a.y;
      areaX6 += cross;
      cx += (a.x + b.x) * cross;
      cy += (a.y + b.y) * cross;
    }
    if (areaX6.abs() < 1e-12) {
      var sx = 0.0;
      var sy = 0.0;
      for (final point in polygon) {
        sx += point.x;
        sy += point.y;
      }
      return math.Point<double>(sx / polygon.length, sy / polygon.length);
    }
    return math.Point<double>(cx / (3 * areaX6), cy / (3 * areaX6));
  }

  static math.Point<double> _closestPointOnSegment(
    math.Point<double> point,
    math.Point<double> a,
    math.Point<double> b,
  ) {
    final dx = b.x - a.x;
    final dy = b.y - a.y;
    final lengthSquared = dx * dx + dy * dy;
    if (lengthSquared == 0) {
      return a;
    }
    var t = ((point.x - a.x) * dx + (point.y - a.y) * dy) / lengthSquared;
    t = t.clamp(0.0, 1.0).toDouble();
    return math.Point<double>(a.x + dx * t, a.y + dy * t);
  }

  static bool _onBoundary(
    math.Point<double> point,
    List<math.Point<double>> polygon,
  ) {
    for (var i = 0; i < polygon.length; i++) {
      final a = polygon[i];
      final b = polygon[(i + 1) % polygon.length];
      final closest = _closestPointOnSegment(point, a, b);
      if ((closest.x - point.x).abs() < 1e-7 &&
          (closest.y - point.y).abs() < 1e-7) {
        return true;
      }
    }
    return false;
  }

  static bool _insideOrBoundary(
    math.Point<double> point,
    List<math.Point<double>> polygon,
  ) {
    if (_onBoundary(point, polygon)) {
      return false;
    }
    var inside = false;
    for (var i = 0, j = polygon.length - 1; i < polygon.length; j = i++) {
      final a = polygon[i];
      final b = polygon[j];
      if ((a.y > point.y) != (b.y > point.y) &&
          point.x < a.x + (point.y - a.y) * (b.x - a.x) / (b.y - a.y)) {
        inside = !inside;
      }
    }
    return inside;
  }

  static Iterable<double> _segmentIntersections(
    math.Point<double> a,
    math.Point<double> b,
    math.Point<double> c,
    math.Point<double> d,
  ) sync* {
    final rx = b.x - a.x;
    final ry = b.y - a.y;
    final sx = d.x - c.x;
    final sy = d.y - c.y;
    final denominator = rx * sy - ry * sx;
    if (denominator.abs() < 1e-12) {
      return;
    }
    final qpx = c.x - a.x;
    final qpy = c.y - a.y;
    final t = (qpx * sy - qpy * sx) / denominator;
    final u = (qpx * ry - qpy * rx) / denominator;
    if (t >= 0 && t <= 1 && u >= 0 && u <= 1) {
      yield t;
    }
  }
}

final class _LocalFrame {
  _LocalFrame(this.origin)
    : _metresPerLng = 111320 * math.cos(origin.latitude * math.pi / 180);

  final LatLng origin;
  final double _metresPerLng;

  math.Point<double> project(LatLng point) => math.Point<double>(
    (point.longitude - origin.longitude) * _metresPerLng,
    (point.latitude - origin.latitude) * 111320,
  );

  LatLng unproject(math.Point<double> point) => LatLng(
    origin.latitude + point.y / 111320,
    origin.longitude + point.x / _metresPerLng,
  );
}
