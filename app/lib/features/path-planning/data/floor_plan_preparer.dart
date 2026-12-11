import 'dart:math' as math;

import 'package:latlong2/latlong.dart';
import 'package:wwu_maps_app/features/map/domain/models/floor_plan.dart';
import 'package:wwu_maps_app/features/map/domain/models/floor_unit.dart';
import 'package:wwu_maps_app/features/path-planning/data/floor_plan_geometry.dart';

/// Creates spaces and matches openings to their boundaries.
/// This stage records relationships only. The builders decide which of those
/// relationships can become walkable graph edges after checking the geometry.
class FloorPlanPreparer {
  /// Choose a point inside each room, stairwell, or elevator, with no connections.
  /// Index-based IDs keep unnamed units and duplicate room labels distinct.
  /// Hallway centerlines are handled separately by HallwayGraphBuilder.
  static Map<String, PreparedSpace> createSpaces(FloorPlan plan) => {
    for (var i = 0; i < plan.units.length; i++)
      '${plan.building}:${plan.level}:unit:$i': PreparedSpace(
        unit: plan.units[i],
        center: FloorPlanGeometry.spaceCenter(plan.units[i].outline),
      ),
  };

  /// Run the two preparation steps: create spaces, then associate their doors.
  static PreparedFloorPlan prepare(
    FloorPlan plan, {
    double toleranceMetres = 0.3,
  }) =>
      connectDoors(plan, createSpaces(plan), toleranceMetres: toleranceMetres);

  /// Associate openings with nearby, aligned space boundaries.
  /// One matched space may mean a room-to-hallway door; two may mean a door
  /// between enclosed spaces. Neither case proves visibility from a room center.
  static PreparedFloorPlan connectDoors(
    FloorPlan plan,
    Map<String, PreparedSpace> spaces, {
    double toleranceMetres = 0.3,
  }) {
    if (!toleranceMetres.isFinite || toleranceMetres < 0) {
      throw ArgumentError.value(toleranceMetres, 'toleranceMetres');
    }

    // Collect both directions so a space can list its doors and each door can
    // list its spaces. The input spaces stay unchanged while we build the result.
    final doorIds = {for (final id in spaces.keys) id: <String>[]};
    final doors = <String, PreparedDoor>{};
    final unmatched = <String>[];
    final ambiguous = <String>[];

    for (var i = 0; i < plan.doors.length; i++) {
      final id = '${plan.building}:${plan.level}:door:$i';
      final opening = plan.doors[i];
      // Keep restricted doors in the drawing, but never prepare graph edges or
      // entrance nodes for them. Source indices still identify the other doors.
      if (plan.nonRoutableDoors.contains(opening)) {
        continue;
      }

      // Compare the opening to walls, not room centers. A nearby room could be
      // on the wrong side of a wall and must not become a neighbor by proximity.
      final matches = <String, _BoundaryMatch>{};
      for (final entry in spaces.entries) {
        final match = _matchingBoundary(
          opening,
          entry.value.unit.outline,
          toleranceMetres,
        );
        if (match != null) {
          matches[entry.key] = match;
        }
      }

      // Two different walls can both be within the drawing tolerance in a narrow
      // corridor. Keep only the closer wall; a distance tie needs manual review.
      var distanceTie = false;
      if (matches.length == 2 &&
          matches.values.first.side != matches.values.last.side &&
          matches.values.first.point.distanceTo(matches.values.last.point) >
              1e-5) {
        final candidates = matches.entries.toList();
        final difference =
            candidates[0].value.distance - candidates[1].value.distance;
        if (difference.abs() < 1e-7) {
          distanceTie = true;
        } else {
          matches.remove(candidates[difference < 0 ? 1 : 0].key);
        }
      }

      // Two spaces on the same side are competing matches, not a connection.
      final isAmbiguous =
          distanceTie ||
          matches.length > 2 ||
          (matches.length == 2 &&
              matches.values.first.side == matches.values.last.side);
      if (isAmbiguous) {
        ambiguous.add(id);
      }
      if (matches.isEmpty) {
        unmatched.add(id);
      }

      // Cache the classification for graph construction. A room-facing door
      // points away from its room; an exterior opening points into the building.
      // Ambiguous doors and doors between two spaces get no hallway direction.
      final connected = isAmbiguous ? <String>[] : matches.keys.toList();
      final exteriorSide = matchingSide(opening, plan.outline, toleranceMetres);
      doors[id] = PreparedDoor(
        opening: opening,
        center: FloorPlanGeometry.doorCenter(opening),
        spaceIds: connected,
        isExterior: !isAmbiguous && exteriorSide != null,
        hallwaySide: isAmbiguous || connected.length == 2
            ? null
            : connected.isEmpty
            ? exteriorSide
            : -matches[connected.single]!.side,
      );

      for (final spaceId in connected) {
        doorIds[spaceId]!.add(id);
      }
    }

    // Freeze the prepared associations, including each space's completed list.
    return PreparedFloorPlan(
      floorPlan: plan,
      spaces: {
        for (final entry in spaces.entries)
          entry.key: PreparedSpace(
            unit: entry.value.unit,
            center: entry.value.center,
            doorIds: doorIds[entry.key]!,
          ),
      },
      doors: doors,
      unmatchedDoorIds: unmatched,
      ambiguousDoorIds: ambiguous,
    );
  }

  /// Returns which side of the directed door contains the polygon interior.
  /// Checks both endpoints and alignment, rather than just the nearest room.
  static int? matchingSide(
    FloorSegment opening,
    List<LatLng> outline,
    double tolerance,
  ) => _matchingBoundary(opening, outline, tolerance)?.side;

  static _BoundaryMatch? _matchingBoundary(
    FloorSegment opening,
    List<LatLng> outline,
    double tolerance,
  ) {
    final origin = opening.$1;
    final end = FloorPlanGeometry.metres(opening.$2, origin);
    if (end.magnitude == 0) {
      return null;
    }

    final points = outline
        .map((point) => FloorPlanGeometry.metres(point, origin))
        .toList();

    // Polygon winding tells us which side of each wall is the interior. This
    // works whether the outline's corners are listed clockwise or anticlockwise.
    var signedArea = 0.0;
    for (var i = 0; i < points.length; i++) {
      final a = points[i];
      final b = points[(i + 1) % points.length];
      signedArea += a.x * b.y - b.x * a.y;
    }

    _BoundaryMatch? match;
    var closest = double.infinity;
    for (var i = 0; i < points.length; i++) {
      final a = points[i];
      final b = points[(i + 1) % points.length];
      final wall = b - a;
      if (wall.magnitude == 0 || signedArea == 0) {
        continue;
      }

      final dot = wall.x * end.x + wall.y * end.y;
      // At most 30 degrees between the opening and the wall.
      if (dot.abs() / (wall.magnitude * end.magnitude) < math.sqrt(3) / 2) {
        continue;
      }

      // Both ends must sit near the same wall segment. Testing only the midpoint
      // could accept a door crossing a wall at an angle or spanning a corner.
      final distance = math.max(
        FloorPlanGeometry.distanceToSegment(
          const math.Point<double>(0, 0),
          a,
          b,
        ),
        FloorPlanGeometry.distanceToSegment(end, a, b),
      );
      if (distance <= tolerance && distance < closest) {
        closest = distance;
        final midpoint = end * 0.5;
        final t = FloorPlanGeometry.segmentFraction(midpoint, a, b);
        match = (
          side: signedArea * dot > 0 ? 1 : -1,
          distance: distance,
          point: a + wall * t,
        );
      }
    }
    return match;
  }
}

// The nearest wall supplies an interior side, distance, and projected midpoint.
// The midpoint distinguishes two nearby parallel walls in a narrow corridor.
typedef _BoundaryMatch = ({
  int side,
  double distance,
  math.Point<double> point,
});

/// Source shapes and door associations used by the routing graph builders.
/// Hallway nodes are generated separately from the drawn centerlines.
class PreparedFloorPlan {
  PreparedFloorPlan({
    required this.floorPlan,
    required Map<String, PreparedSpace> spaces,
    required Map<String, PreparedDoor> doors,
    required List<String> unmatchedDoorIds,
    required List<String> ambiguousDoorIds,
  }) : spaces = Map.unmodifiable(spaces),
       doors = Map.unmodifiable(doors),
       unmatchedDoorIds = List.unmodifiable(unmatchedDoorIds),
       ambiguousDoorIds = List.unmodifiable(ambiguousDoorIds);

  final FloorPlan floorPlan;
  final Map<String, PreparedSpace> spaces;
  final Map<String, PreparedDoor> doors;
  final List<String> unmatchedDoorIds;
  final List<String> ambiguousDoorIds;
}

/// Original unit geometry, its routing position, and associated door IDs.
class PreparedSpace {
  PreparedSpace({
    required this.unit,
    required this.center,
    List<String> doorIds = const [],
  }) : doorIds = List.unmodifiable(doorIds);

  final FloorUnit unit;
  final LatLng center;
  final List<String> doorIds;
}

/// An opening and its boundary matches, before the graph adds neighbor weights.
class PreparedDoor {
  PreparedDoor({
    required this.opening,
    required this.center,
    required List<String> spaceIds,
    this.isExterior = false,
    this.hallwaySide,
  }) : spaceIds = List.unmodifiable(spaceIds);

  final FloorSegment opening;
  final LatLng center;
  final List<String> spaceIds;
  final bool isExterior;

  /// Normal direction away from the room (or inward from an exterior opening).
  /// +1 is left of the ordered door segment, -1 is right, and null means the
  /// opening should not be attached to a hallway using this classification.
  final int? hallwaySide;
}
