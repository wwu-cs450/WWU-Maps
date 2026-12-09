import 'dart:math' as math;

import 'package:latlong2/latlong.dart';
import 'package:wwu_maps_app/features/map/domain/models/floor_plan.dart';
import 'package:wwu_maps_app/features/path-planning/data/floor_plan_geometry.dart';
import 'package:wwu_maps_app/features/path-planning/data/floor_plan_preparer.dart';

/// Build a hallway graph from the centerlines drawn in the GeoJSON.
/// Split the lines where they join and where a perpendicular door ray meets them.
/// This keeps the route on the drawn network between door attachment points.
class HallwayGraphBuilder {
  HallwayGraphBuilder(this.prepared, {this.toleranceMetres = 0.3})
    : geometry = CorridorGeometry(prepared.floorPlan);

  final PreparedFloorPlan prepared;
  final double toleranceMetres;
  final CorridorGeometry geometry;

  // These collections are consumed by the floor builder, which turns the points
  // into GraphNodes and gives every connection a distance and reverse neighbor.
  final points = <String, LatLng>{};
  final connections = <(String, String)>[];
  final doorConnections = <({String doorId, String hallwayId})>[];
  final unconnectedDoorIds = <String>[];
  final invalidSegments = <FloorSegment>[];

  // A centerline segment can acquire several split positions before any edges
  // are emitted. Nearby branch endpoints may also need a short joining segment.
  final _pointIds = <String, String>{};
  final _segments = <_CenterlineSegment>[];
  final _junctions = <(math.Point<double>, math.Point<double>)>[];

  void build() {
    // 1. Convert the drawn lines to metres and reject segments crossing walls.
    for (final path in prepared.floorPlan.hallwayPaths) {
      for (var i = 0; i < path.length - 1; i++) {
        final a = geometry.project(path[i]);
        final b = geometry.project(path[i + 1]);
        if (a.distanceTo(b) < 1e-6) {
          continue;
        }
        if (!geometry.segmentIsClear(a, b)) {
          invalidSegments.add((path[i], path[i + 1]));
          continue;
        }
        _segments.add(_CenterlineSegment(a, b));
      }
    }

    // 2. Record line crossings and small endpoint gaps as junctions.
    for (var i = 0; i < _segments.length; i++) {
      for (var j = i + 1; j < _segments.length; j++) {
        _join(_segments[i], _segments[j]);
      }
    }

    // 3. Find door attachment positions before splitting the centerlines.
    final doorHits = <String, math.Point<double>>{};
    for (final entry in prepared.doors.entries) {
      final hit = _doorHit(entry.key, entry.value);
      if (hit != null) {
        doorHits[entry.key] = hit;
      }
    }

    // 4. Emit the hallway nodes and their along-line connections.
    // Splitting is essential: an attachment point must be a real vertex on the
    // line, with explicit reciprocal graph edges on either side.
    for (final segment in _segments) {
      segment.cuts.sort();
      String? previous;
      for (final t in segment.cuts) {
        final id = _addPoint(segment.at(t));
        if (previous != null && previous != id) {
          connections.add((previous, id));
        }
        previous = id;
      }
    }

    for (final (a, b) in _junctions) {
      final from = _addPoint(a), to = _addPoint(b);
      if (from != to) {
        connections.add((from, to));
      }
    }

    // 5. Preserve which physical door belongs to each hallway attachment node.
    for (final entry in doorHits.entries) {
      doorConnections.add((
        doorId: entry.key,
        hallwayId: _addPoint(entry.value),
      ));
    }
  }

  String _addPoint(math.Point<double> point) {
    // Merge the same calculated position despite tiny floating-point differences.
    // This rounding is much smaller than the 15 cm branch-joining tolerance.
    final key = '${(point.x * 1e5).round()}:${(point.y * 1e5).round()}';
    return _pointIds.putIfAbsent(key, () {
      final plan = prepared.floorPlan;
      final id = '${plan.building}:${plan.level}:hallway:${points.length}';
      points[id] = geometry.unproject(point);
      return id;
    });
  }

  void _join(_CenterlineSegment a, _CenterlineSegment b) {
    final hit = FloorPlanGeometry.lineIntersection(a.a, a.delta, b.a, b.delta);
    if (hit != null) {
      final t = hit.first, u = hit.second;

      // The math intersects infinite lines; these bounds restrict the result to
      // the actual segments that were drawn, including their endpoints.
      if (t >= 0 && t <= 1 && u >= 0 && u <= 1) {
        a.cuts.add(t);
        b.cuts.add(u);
      }
    }

    // Join slightly misaligned branch endpoints, only across walkable space.
    // This tolerance affects line junctions, never the door's perpendicular ray.
    _joinEndpoint(a, 0, b);
    _joinEndpoint(a, 1, b);
    _joinEndpoint(b, 0, a);
    _joinEndpoint(b, 1, a);
  }

  void _joinEndpoint(
    _CenterlineSegment from,
    double end,
    _CenterlineSegment to,
  ) {
    final point = from.at(end);
    final t = FloorPlanGeometry.segmentFraction(point, to.a, to.b);
    final closest = to.at(t);
    if (point.distanceTo(closest) <= 0.15 &&
        geometry.segmentIsClear(point, closest)) {
      to.cuts.add(t);
      _junctions.add((point, closest));
    }
  }

  math.Point<double>? _doorHit(String id, PreparedDoor door) {
    // Doors joining two enclosed spaces do not gain a hallway shortcut.
    if (prepared.ambiguousDoorIds.contains(id) || door.spaceIds.length == 2) {
      return null;
    }

    final side = door.hallwaySide;
    if (side == null) {
      unconnectedDoorIds.add(id);
      return null;
    }

    final edge =
        geometry.project(door.opening.$2) - geometry.project(door.opening.$1);
    if (edge.magnitude < 1e-8) {
      unconnectedDoorIds.add(id);
      return null;
    }

    // Turning (x, y) into (-y, x) gives a perpendicular vector. The stored side
    // chooses which direction points into the hallway, rather than into a room.
    final normal = math.Point(-edge.y, edge.x) * (side / edge.magnitude);
    final start = geometry.project(door.center);
    _CenterlineSegment? nearest;
    var nearestT = 0.0;
    var distance = double.infinity;
    math.Point<double>? hit;

    for (final segment in _segments) {
      final intersection = FloorPlanGeometry.lineIntersection(
        start,
        normal,
        segment.a,
        segment.delta,
      );
      final offset = segment.a - start;
      final double t;
      final double u;
      if (intersection == null) {
        if (FloorPlanGeometry.cross(offset, normal).abs() > 1e-8) {
          continue;
        }
        // An end-of-hall doorway can point along the centerline itself.
        final other = segment.b - start;
        final first = FloorPlanGeometry.dot(offset, normal);
        final last = FloorPlanGeometry.dot(other, normal);
        final near = math.min(first, last), far = math.max(first, last);
        if (far <= 1e-6) {
          continue;
        }

        // If the line already includes the door midpoint, step a short distance
        // inward so the door and hallway have distinct nodes and a positive edge.
        t = near > 1e-6 ? near : math.min(0.3, far);
        final along = start + normal * t - segment.a;
        u =
            FloorPlanGeometry.dot(along, segment.delta) /
            FloorPlanGeometry.dot(segment.delta, segment.delta);
      } else {
        t = intersection.first;
        u = intersection.second;
      }

      // t is metres outward from the door; u is a fraction along the centerline.
      // Accept only a forward hit on the segment, closer than any previous hit.
      if (t <= 1e-6 || t >= distance || u < 0 || u > 1) {
        continue;
      }

      final candidate = start + normal * t;
      if (geometry.segmentIsClear(
        start,
        candidate,
        startTolerance: toleranceMetres,
      )) {
        distance = t;
        nearest = segment;
        nearestT = u;
        hit = candidate;
      }
    }

    // There is no diagonal fallback: an unreachable perpendicular hit is reported.
    if (nearest == null) {
      unconnectedDoorIds.add(id);
    } else {
      nearest.cuts.add(nearestT);
    }
    return hit;
  }
}

class _CenterlineSegment {
  _CenterlineSegment(this.a, this.b);
  final math.Point<double> a;
  final math.Point<double> b;

  // Fractions along a -> b: 0 and 1 are the original endpoints. Junctions and
  // door hits add intermediate fractions which are sorted before connecting.
  final cuts = <double>[0, 1];
  math.Point<double> get delta => b - a;
  math.Point<double> at(double t) => a + delta * t;
}
