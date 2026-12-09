import 'dart:math' as math;

import 'package:latlong2/latlong.dart';
import 'package:wwu_maps_app/features/map/domain/models/floor_plan.dart';
import 'package:wwu_maps_app/features/map/domain/models/floor_unit.dart';
import 'package:wwu_maps_app/features/path-planning/data/floor_plan_geometry.dart';
import 'package:wwu_maps_app/features/path-planning/data/floor_plan_preparer.dart';
import 'package:wwu_maps_app/features/path-planning/data/hallway_graph_builder.dart';
import 'package:wwu_maps_app/features/path-planning/domain/graph_rules.dart';
import 'package:wwu_maps_app/features/path-planning/domain/models/graph_node.dart';
import 'package:wwu_maps_app/features/path-planning/domain/models/node_type.dart';

/// Combines floors and links mutually matching stair/elevator footprints.
///
/// Each floor is built independently first. Only then are vertical edges added,
/// so a hallway or a door can never accidentally connect to another floor here.
class BuildingGraphBuilder {
  BuildingGraphBuilder(
    List<FloorPlan> plans, {
    double toleranceMetres = 0.3,
    double floorHeightMetres = 3.5,
  }) {
    if (!floorHeightMetres.isFinite || floorHeightMetres <= 0) {
      throw ArgumentError.value(floorHeightMetres, 'floorHeightMetres');
    }

    // Phase 1: prepare rooms/doors and build the walking connections on each floor.
    final floorKeys = <(String, int)>{};
    for (final plan in plans) {
      if (!floorKeys.add((plan.building, plan.level))) {
        throw ArgumentError('Duplicate floor ${plan.building}:${plan.level}');
      }

      final prepared = FloorPlanPreparer.prepare(
        plan,
        toleranceMetres: toleranceMetres,
      );
      preparedFloors.add(prepared);
      final graph = _FloorGraphBuilder(
        prepared,
        toleranceMetres: toleranceMetres,
      );
      nodes.addAll(graph.nodes);
      blockedDoorConnections.addAll(graph.blockedDoorConnections);
      unconnectedHallwayDoorIds.addAll(graph.unconnectedHallwayDoorIds);
      invalidHallwaySegments.addAll(graph.invalidHallwaySegments);
    }

    // Phase 2: stairs connect one floor at a time, within the same building.
    // A 1 -> 3 route must pass through the corresponding landing on floor 2.
    for (final lower in preparedFloors) {
      for (final upper in preparedFloors) {
        if (lower.floorPlan.building == upper.floorPlan.building &&
            upper.floorPlan.level == lower.floorPlan.level + 1) {
          _linkFloors(lower, upper, floorHeightMetres);
        }
      }
    }

    // Check IDs, node types, and weights after all connections are present.
    GraphRules.validateGraph(nodes);
  }

  final nodes = <String, GraphNode>{};
  final preparedFloors = <PreparedFloorPlan>[];
  final blockedDoorConnections = <({String spaceId, String doorId})>[];
  final unconnectedHallwayDoorIds = <String>[];
  final invalidHallwaySegments = <FloorSegment>[];
  final unmatchedVerticalNodeIds = <String>{};

  void _linkFloors(
    PreparedFloorPlan lower,
    PreparedFloorPlan upper,
    double height,
  ) {
    // Original unit types still distinguish stairs from elevators, even though
    // both are represented by NodeType.stairway in the planner's graph.
    final below = lower.spaces.entries
        .where((e) => !e.value.unit.type.isRoom)
        .toList();
    final above = upper.spaces.entries
        .where((e) => !e.value.unit.type.isRoom)
        .toList();

    // A link must be the unique best match in BOTH directions. This avoids
    // attaching several nearby stairwells to one landing on the next floor.
    String? best(
      MapEntry<String, PreparedSpace> from,
      List<MapEntry<String, PreparedSpace>> candidates,
    ) {
      String? id;
      var score = 0.0;
      var tied = false;
      for (final candidate in candidates) {
        final overlap = _overlap(from.value, candidate.value);
        if (overlap > score + 1e-6) {
          score = overlap;
          id = candidate.key;
          tied = false;
        } else if (overlap > 0 && (overlap - score).abs() <= 1e-6) {
          tied = true;
        }
      }
      return tied ? null : id;
    }

    final upwards = {for (final entry in below) entry.key: best(entry, above)};
    final downwards = {
      for (final entry in above) entry.key: best(entry, below),
    };

    for (final entry in below) {
      final upperId = upwards[entry.key];
      if (upperId == null || downwards[upperId] != entry.key) {
        unmatchedVerticalNodeIds.add(entry.key);
        continue;
      }

      final from = nodes[entry.key]!;
      final to = nodes[upperId]!;
      final horizontal = FloorPlanGeometry.metres(
        to.location,
        from.location,
      ).magnitude;
      // Estimated 3D distance: the assets contain floor ordinals, not elevations.
      final distance = math.sqrt(horizontal * horizontal + height * height);
      nodes[from.id] = from.copyWith(
        neighbors: {...from.neighbors, to.id: distance},
      );
      nodes[to.id] = to.copyWith(
        neighbors: {...to.neighbors, from.id: distance},
      );
    }

    // Also report upper-floor landings that could not be paired from below.
    for (final entry in above) {
      final lowerId = downwards[entry.key];
      if (lowerId == null || upwards[lowerId] != entry.key) {
        unmatchedVerticalNodeIds.add(entry.key);
      }
    }
  }

  /// Score how closely two same-kind landings occupy the same map position.
  /// The score uses bounding boxes, after checking that the actual shapes touch
  /// or overlap. A bounding-box match alone is insufficient for irregular shapes.
  double _overlap(PreparedSpace a, PreparedSpace b) {
    if (a.unit.type != b.unit.type) {
      return 0;
    }

    final origin = a.center;
    final first = a.unit.outline
        .map((p) => FloorPlanGeometry.metres(p, origin))
        .toList();

    final second = b.unit.outline
        .map((p) => FloorPlanGeometry.metres(p, origin))
        .toList();
    // Require actual polygon overlap as well as bounding-box overlap.
    var intersects =
        first.any((p) => FloorPlanGeometry.inside(p, second)) ||
        second.any((p) => FloorPlanGeometry.inside(p, first));
    for (var i = 0; !intersects && i < first.length; i++) {
      for (var j = 0; j < second.length; j++) {
        final da = first[(i + 1) % first.length] - first[i];
        final db = second[(j + 1) % second.length] - second[j];
        final hit = FloorPlanGeometry.lineIntersection(
          first[i],
          da,
          second[j],
          db,
        );
        if (hit == null) {
          continue;
        }
        final t = hit.first, u = hit.second;
        if (t >= 0 && t <= 1 && u >= 0 && u <= 1) {
          intersects = true;
        }
      }
    }
    if (!intersects) {
      return 0;
    }

    // Normalize by the smaller footprint so a narrower drawing can still match
    // the same stairwell upstairs. Require at least 20% bounding-box overlap.
    final ax = first.map((p) => p.x), ay = first.map((p) => p.y);
    final bx = second.map((p) => p.x), by = second.map((p) => p.y);
    final width =
        math.min(ax.reduce(math.max), bx.reduce(math.max)) -
        math.max(ax.reduce(math.min), bx.reduce(math.min));
    final depth =
        math.min(ay.reduce(math.max), by.reduce(math.max)) -
        math.max(ay.reduce(math.min), by.reduce(math.min));
    if (width <= 0 || depth <= 0) {
      return 0;
    }
    final areaA =
        (ax.reduce(math.max) - ax.reduce(math.min)) *
        (ay.reduce(math.max) - ay.reduce(math.min));
    final areaB =
        (bx.reduce(math.max) - bx.reduce(math.min)) *
        (by.reduce(math.max) - by.reduce(math.min));
    final ratio = width * depth / math.min(areaA, areaB);
    return ratio >= 0.2 ? ratio : 0;
  }
}

/// Converts prepared spaces and corridor geometry into the planner's graph.
/// Kept private because the repository builds complete buildings through the
/// public BuildingGraphBuilder, including when it contains only a single floor.
class _FloorGraphBuilder {
  _FloorGraphBuilder(
    PreparedFloorPlan prepared, {
    double toleranceMetres = 0.3,
  }) {
    if (!toleranceMetres.isFinite || toleranceMetres < 0) {
      throw ArgumentError.value(toleranceMetres, 'toleranceMetres');
    }

    final plan = prepared.floorPlan;

    void addNode(String id, LatLng location, NodeType type) {
      nodes[id] = GraphNode(
        id: id,
        type: type,
        location: location,
        buildingName: plan.building,
        floorLevel: plan.level,
      );
    }

    // 1. Enclosed spaces start without neighbors. Doors are added separately.
    for (final entry in prepared.spaces.entries) {
      addNode(entry.key, entry.value.center, switch (entry.value.unit.type) {
        UnitType.room || UnitType.restroom => NodeType.room,
        UnitType.stairs || UnitType.elevator => NodeType.stairway,
      });
    }

    // 2. Build the hallway nodes along the drawn lines and connect their junctions.
    final hallway = HallwayGraphBuilder(
      prepared,
      toleranceMetres: toleranceMetres,
    )..build();
    for (final entry in hallway.points.entries) {
      addNode(entry.key, entry.value, NodeType.hallway);
    }
    for (final (from, to) in hallway.connections) {
      _connect(from, to);
    }

    // 3. Add physical door nodes and connect them to their matched spaces.
    // A boundary match does not guarantee a clear line from a concave room center.
    for (final entry in prepared.doors.entries) {
      addNode(
        entry.key,
        entry.value.center,
        entry.value.isExterior ? NodeType.entranceExit : NodeType.door,
      );
      for (final spaceId in entry.value.spaceIds) {
        final space = prepared.spaces[spaceId]!;
        if (FloorPlanGeometry.canReachDoor(
          space.unit.outline,
          space.center,
          entry.value.center,
          toleranceMetres: toleranceMetres,
        )) {
          _connect(spaceId, entry.key);
        } else {
          blockedDoorConnections.add((spaceId: spaceId, doorId: entry.key));
        }
      }
    }

    // 4. Join hallway-facing doors to their perpendicular attachment nodes.
    for (final connection in hallway.doorConnections) {
      _connect(connection.doorId, connection.hallwayId);
    }

    unconnectedHallwayDoorIds.addAll(hallway.unconnectedDoorIds);
    invalidHallwaySegments.addAll(hallway.invalidSegments);
    GraphRules.validateGraph(nodes);
  }

  final nodes = <String, GraphNode>{};
  final blockedDoorConnections = <({String spaceId, String doorId})>[];
  final unconnectedHallwayDoorIds = <String>[];
  final invalidHallwaySegments = <FloorSegment>[];

  /// Store a walkable segment in both directions, weighted by distance in metres.
  void _connect(String fromId, String toId) {
    if (fromId == toId) {
      return;
    }
    final from = nodes[fromId]!;
    final to = nodes[toId]!;
    final distance = FloorPlanGeometry.metres(
      to.location,
      from.location,
    ).magnitude;
    if (distance < 1e-8) {
      return;
    }

    nodes[fromId] = from.copyWith(
      neighbors: {...from.neighbors, toId: distance},
    );
    nodes[toId] = to.copyWith(neighbors: {...to.neighbors, fromId: distance});
  }
}
