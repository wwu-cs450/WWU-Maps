import 'dart:math' as math;

import 'package:latlong2/latlong.dart';
import 'package:wwu_maps_app/features/map/domain/models/floor_plan.dart';

/// Geometry shared by space, doorway, and hallway preparation.
/// Geographic coordinates are converted to local metres before measuring angles
/// or distances. Longitude and latitude do not have the same physical scale.
class FloorPlanGeometry {
  /// Choose an interior routing point halfway up the polygon's bounding box.
  /// Use the widest interior span, so concave rooms don't get an outside center.
  static LatLng spaceCenter(List<LatLng> outline) {
    if (outline.length < 3) {
      throw const FormatException('A space needs at least three corners.');
    }
    final latitudes = outline.map((point) => point.latitude);
    final latitude =
        (latitudes.reduce(math.min) + latitudes.reduce(math.max)) / 2;

    // Intersect a horizontal line with the outline. Sorted crossings come in
    // pairs: each pair bounds one span inside the room at this latitude.
    final crossings = <double>[];
    for (var i = 0; i < outline.length; i++) {
      final a = outline[i];
      final b = outline[(i + 1) % outline.length];
      if ((a.latitude > latitude) != (b.latitude > latitude)) {
        crossings.add(
          a.longitude +
              (latitude - a.latitude) *
                  (b.longitude - a.longitude) /
                  (b.latitude - a.latitude),
        );
      }
    }
    crossings.sort();
    if (crossings.length < 2 || crossings.length.isOdd) {
      throw const FormatException('Space has no usable interior span.');
    }

    // A U-shaped room may have several interior spans. Choose the widest one;
    // averaging all corners could put the routing point in the empty notch.
    var widest = 0;
    for (var i = 2; i < crossings.length; i += 2) {
      if (crossings[i + 1] - crossings[i] >
          crossings[widest + 1] - crossings[widest]) {
        widest = i;
      }
    }

    return LatLng(latitude, (crossings[widest] + crossings[widest + 1]) / 2);
  }

  /// A door is stored as two endpoints; use the midpoint as its graph position.
  static LatLng doorCenter(FloorSegment opening) => LatLng(
    (opening.$1.latitude + opening.$2.latitude) / 2,
    (opening.$1.longitude + opening.$2.longitude) / 2,
  );

  /// Local flat coordinates for building-scale geometry, in metres.
  /// The origin becomes (0, 0), +x is east, and +y is north. The cosine adjusts
  /// longitude's scale for this latitude; this is a local approximation.
  static math.Point<double> metres(LatLng point, LatLng origin) => math.Point(
    (point.longitude - origin.longitude) *
        111320 *
        math.cos(origin.latitudeInRad),
    (point.latitude - origin.latitude) * 111320,
  );

  /// A matched door does not guarantee visibility from a concave room's center.
  /// Split the proposed line at every wall crossing and check each interval.
  /// Only the final drawing offset, within [toleranceMetres], may be outside.
  static bool canReachDoor(
    List<LatLng> outline,
    LatLng center,
    LatLng doorCenter, {
    double toleranceMetres = 0.3,
  }) {
    if (!toleranceMetres.isFinite || toleranceMetres < 0) {
      throw ArgumentError.value(toleranceMetres, 'toleranceMetres');
    }

    final end = metres(doorCenter, center);
    if (end.magnitude == 0) {
      return false;
    }

    // Put the room center at (0, 0). Fractions 0 and 1 now describe the start
    // and end of the proposed center-to-door segment.
    final polygon = outline.map((point) => metres(point, center)).toList();
    final crossings = <double>[0, 1];
    for (var i = 0; i < polygon.length; i++) {
      final a = polygon[i];
      final wall = polygon[(i + 1) % polygon.length] - a;
      final hit = lineIntersection(
        const math.Point<double>(0, 0),
        end,
        a,
        wall,
      );
      if (hit == null) {
        continue;
      }
      final t = hit.first, u = hit.second;
      if (t > 0 && t < 1 && u >= 0 && u <= 1) {
        crossings.add(t);
      }
    }

    // Between consecutive wall crossings, the line is either inside or outside
    // the room. Check every interval so a shortcut through a notch is rejected.
    crossings.sort();
    for (var i = 0; i < crossings.length - 1; i++) {
      final middle = end * ((crossings[i] + crossings[i + 1]) / 2);
      if (!inside(middle, polygon) &&
          end.magnitude * (1 - crossings[i]) > toleranceMetres + 1e-8) {
        return false;
      }
    }
    return true;
  }

  static double cross(math.Point<double> a, math.Point<double> b) =>
      a.x * b.y - a.y * b.x;

  static double dot(math.Point<double> a, math.Point<double> b) =>
      a.x * b.x + a.y * b.y;

  /// Parameters on two directed lines; null when parallel or collinear.
  /// The hit is start + direction * first, and also
  /// otherStart + otherDirection * second. Callers decide whether to accept
  /// negative values (behind a ray) or values above 1 (past a segment's end).
  static ({double first, double second})? lineIntersection(
    math.Point<double> start,
    math.Point<double> direction,
    math.Point<double> otherStart,
    math.Point<double> otherDirection,
  ) {
    final denominator = cross(direction, otherDirection);
    if (denominator.abs() < 1e-10) {
      return null;
    }
    final offset = otherStart - start;
    return (
      first: cross(offset, otherDirection) / denominator,
      second: cross(offset, direction) / denominator,
    );
  }

  /// Project a point onto a segment, clamped to its endpoints. Returns 0 for
  /// the start, 1 for the end, or an intermediate fraction for the closest point.
  static double segmentFraction(
    math.Point<double> point,
    math.Point<double> a,
    math.Point<double> b,
  ) {
    final segment = b - a;
    final lengthSquared = dot(segment, segment);
    return lengthSquared == 0
        ? 0
        : (dot(point - a, segment) / lengthSquared).clamp(0.0, 1.0);
  }

  /// Ray-crossing point-in-polygon test. Boundary points count as inside.
  static bool inside(
    math.Point<double> point,
    List<math.Point<double>> polygon,
  ) {
    var inside = false;
    for (var i = 0; i < polygon.length; i++) {
      final a = polygon[i];
      final b = polygon[(i + 1) % polygon.length];
      if (distanceToSegment(point, a, b) < 1e-8) {
        return true;
      }

      // Each crossing to the right flips inside/outside. The half-open height
      // comparison prevents counting a shared polygon vertex twice.
      if ((a.y > point.y) != (b.y > point.y) &&
          point.x < a.x + (point.y - a.y) * (b.x - a.x) / (b.y - a.y)) {
        inside = !inside;
      }
    }
    return inside;
  }

  /// Distance to the closest point on a segment, including its endpoints.
  static double distanceToSegment(
    math.Point<double> point,
    math.Point<double> a,
    math.Point<double> b,
  ) => point.distanceTo(a + (b - a) * segmentFraction(point, a, b));
}

/// Walkable corridor = inside the floor, outside every enclosed space.
/// All calculations use local metres, not raw latitude/longitude distances.
class CorridorGeometry {
  CorridorGeometry(FloorPlan plan) : origin = plan.outline.first {
    // Index 0 is the outer floor boundary. The remaining polygons are enclosed
    // spaces, whose interiors and walls are excluded from hallway movement.
    polygons = [
      plan.outline.map(project).toList(),
      for (final unit in plan.units) unit.outline.map(project).toList(),
    ];
    edges = [
      for (var p = 0; p < polygons.length; p++)
        for (var i = 0; i < polygons[p].length; i++)
          (
            a: polygons[p][i],
            b: polygons[p][(i + 1) % polygons[p].length],
            polygon: p,
          ),
    ];
  }

  final LatLng origin;
  late final List<List<math.Point<double>>> polygons;
  late final List<({math.Point<double> a, math.Point<double> b, int polygon})>
  edges;

  math.Point<double> project(LatLng point) =>
      FloorPlanGeometry.metres(point, origin);

  /// Convert a calculated hallway point back to map coordinates for GraphNode.
  LatLng unproject(math.Point<double> point) => LatLng(
    origin.latitude + point.y / 111320,
    origin.longitude + point.x / (111320 * math.cos(origin.latitudeInRad)),
  );

  bool contains(math.Point<double> point) =>
      FloorPlanGeometry.inside(point, polygons.first) &&
      !polygons
          .skip(1)
          .any((polygon) => FloorPlanGeometry.inside(point, polygon));

  /// Partition at exact wall intersections; sampling alone can miss thin walls.
  /// [startTolerance] allows a slightly misplaced door to start just outside the
  /// corridor. It applies only near the start, not to arbitrary walls on the route.
  bool segmentIsClear(
    math.Point<double> start,
    math.Point<double> end, {
    double startTolerance = 0,
  }) {
    final direction = end - start;
    final length = direction.magnitude;
    if (length < 1e-8) {
      return contains(end);
    }

    // Record all fractions where this segment meets a wall. Include collinear
    // wall endpoints too, so running along a wall is checked rather than ignored.
    final cuts = <double>[0, 1];
    for (final edge in edges) {
      final wall = edge.b - edge.a;
      final offset = edge.a - start;
      final hit = FloorPlanGeometry.lineIntersection(
        start,
        direction,
        edge.a,
        wall,
      );
      if (hit == null) {
        if (FloorPlanGeometry.cross(offset, direction).abs() < 1e-8) {
          for (final point in [edge.a, edge.b]) {
            final delta = point - start;
            final t =
                (delta.x * direction.x + delta.y * direction.y) /
                (length * length);
            if (t > 0 && t < 1) {
              cuts.add(t);
            }
          }
        }
        continue;
      }
      final t = hit.first, u = hit.second;
      if (t > 0 && t < 1 && u >= 0 && u <= 1) {
        cuts.add(t);
      }
    }

    // Each interval has no further wall crossings. Its midpoint is enough to
    // classify that entire interval as hallway or blocked space.
    cuts.sort();
    for (var i = 0; i < cuts.length - 1; i++) {
      if (cuts[i + 1] - cuts[i] < 1e-10) {
        continue;
      }
      final middle = start + direction * ((cuts[i] + cuts[i + 1]) / 2);
      if (!contains(middle) && length * cuts[i + 1] > startTolerance + 1e-8) {
        return false;
      }
    }
    return true;
  }
}
