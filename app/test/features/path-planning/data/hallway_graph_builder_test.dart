import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:wwu_maps_app/features/map/data/asset_floor_plan_repository.dart';
import 'package:wwu_maps_app/features/map/domain/models/floor_plan.dart';
import 'package:wwu_maps_app/features/map/domain/models/floor_unit.dart';
import 'package:wwu_maps_app/features/path-planning/data/floor_plan_geometry.dart';
import 'package:wwu_maps_app/features/path-planning/data/predefined_path_planning_repository.dart';
import 'package:wwu_maps_app/features/path-planning/domain/models/node_type.dart';
import 'package:wwu_maps_app/features/path-planning/domain/path_finder.dart';

void main() {
  for (final rotation in [0.0, math.pi / 6]) {
    test(
      'doors join and split the authored line perpendicularly at rotation $rotation',
      () {
        LatLng p(double x, double y) => _p(
          x * math.cos(rotation) - y * math.sin(rotation),
          x * math.sin(rotation) + y * math.cos(rotation),
        );
        final plan = FloorPlan(
          building: 'TEST',
          level: 1,
          outline: [p(0, 0), p(30, 0), p(30, 10), p(0, 10)],
          units: [
            for (final range in [(0.0, 15.0), (15.0, 30.0)])
              FloorUnit(
                type: UnitType.room,
                outline: [
                  p(range.$1, 0),
                  p(range.$2, 0),
                  p(range.$2, 4),
                  p(range.$1, 4),
                ],
              ),
          ],
          doors: [(p(4, 4), p(6, 4)), (p(24, 4), p(26, 4))],
          hallwayPaths: [
            [p(1, 5), p(29, 5)],
          ],
        );
        final repo = PredefinedPathPlanningRepository.fromFloorPlan(plan);
        final rooms = repo.preparedFloorPlan!.spaces.keys.toList();
        final doors = repo.preparedFloorPlan!.doors.keys.toList();
        final path = PathFinder(repo.nodes)
            .findShortestPath(rooms[0], rooms[1]);
        expect(path.nodeIds, [
          rooms[0],
          doors[0],
          _hallNeighbor(repo, doors[0]),
          _hallNeighbor(repo, doors[1]),
          doors[1],
          rooms[1],
        ]);
        expect(repo.unconnectedHallwayDoorIds, isEmpty);
        _expectPerpendicularAndSafe(repo, plan);
      },
    );
  }

  test('no centerlines means no invented hallway nodes', () {
    final repo = PredefinedPathPlanningRepository.fromFloorPlan(
      _floor(
        rooms: [_room(0, 0, 10, 4)],
        doors: [(_p(4, 4), _p(6, 4))],
        paths: [],
      ),
    );
    expect(
      repo.nodes.values.where((node) => node.type == NodeType.hallway),
      isEmpty,
    );
    expect(repo.unconnectedHallwayDoorIds.length, 1);
  });

  test('does not replace a missing perpendicular hit with a diagonal link', () {
    final repo = PredefinedPathPlanningRepository.fromFloorPlan(
      _floor(
        rooms: [_room(0, 0, 10, 4)],
        doors: [(_p(4, 4), _p(6, 4))],
        paths: [
          [_p(6, 5), _p(9, 5)],
        ],
      ),
    );
    final door = repo.nodes.values.singleWhere(
      (node) => node.type == NodeType.door,
    );
    expect(door.neighbors.values.length, 1); // Its room only.
    expect(repo.unconnectedHallwayDoorIds, [door.id]);
  });

  test('a door between two rooms never gains a hallway connection', () {
    final repo = PredefinedPathPlanningRepository.fromFloorPlan(
      _floor(
        rooms: [_room(0, 0, 10, 4), _room(10, 0, 20, 4)],
        doors: [(_p(10, 1), _p(10, 3))],
        paths: [
          [_p(1, 5), _p(19, 5)],
        ],
      ),
    );
    final door = repo.nodes.values.singleWhere(
      (node) => node.type == NodeType.door,
    );
    expect(door.neighbors.length, 2);
    expect(
      door.neighbors.keys.every((id) => repo.nodes[id]!.type == NodeType.room),
      isTrue,
    );
  });

  test(
    'crossings and slightly offset branch endpoints become explicit junctions',
    () {
      final plan = _floor(
        paths: [
          [_p(1, 5), _p(19, 5)],
          [_p(5, 1), _p(5, 9)],
          [_p(12, 5.1), _p(12, 9)],
        ],
      );
      final repo = PredefinedPathPlanningRepository.fromFloorPlan(plan);
      String at(double x, double y) => repo.nodes.values
          .firstWhere(
            (node) =>
                node.location.longitude == _p(x, y).longitude &&
                (node.location.latitude - _p(x, y).latitude).abs() < 1e-10,
          )
          .id;
      expect(
        PathFinder(repo.nodes).findShortestPath(at(5, 1), at(12, 9)).found,
        isTrue,
      );
      expect(repo.nodes[at(5, 5)]!.neighbors.length, 4);
      _expectPerpendicularAndSafe(repo, plan);
    },
  );

  test(
    'invalid lines through rooms are reported and cannot route across the wall',
    () {
      final repo = PredefinedPathPlanningRepository.fromFloorPlan(
        _floor(
          rooms: [_room(9, 0, 11, 10)],
          paths: [
            [_p(1, 5), _p(19, 5)],
          ],
        ),
      );
      expect(repo.invalidHallwaySegments.length, 1);
      expect(
        repo.nodes.values.where((node) => node.type == NodeType.hallway),
        isEmpty,
      );
    },
  );

  test('a wall blocks a perpendicular door link to a farther corridor', () {
    final repo = PredefinedPathPlanningRepository.fromFloorPlan(
      _floor(
        rooms: [_room(0, 0, 10, 4), _room(0, 5, 10, 6)],
        doors: [(_p(4, 4), _p(6, 4))],
        paths: [
          [_p(1, 7), _p(19, 7)],
        ],
      ),
    );
    expect(repo.unconnectedHallwayDoorIds.length, 1);
    final door = repo.nodes.values.singleWhere(
      (node) => node.type == NodeType.door,
    );
    expect(
      door.neighbors.keys.every(
        (id) => repo.nodes[id]!.type != NodeType.hallway,
      ),
      isTrue,
    );
  });

  test('end-of-hall exterior doors can connect along a collinear normal', () {
    final plan = _floor(
      doors: [(_p(0, 4), _p(0, 6))],
      paths: [
        [_p(2, 5), _p(18, 5)],
      ],
    );
    final repo = PredefinedPathPlanningRepository.fromFloorPlan(plan);
    final entrance = repo.nodes.values.singleWhere(
      (node) => node.type == NodeType.entranceExit,
    );
    expect(entrance.neighbors.length, 1);
    _expectPerpendicularAndSafe(repo, plan);
  });

  for (final level in [1, 2, 3]) {
    test(
      'all bundled floor $level hallway-door edges are perpendicular and wall checked',
      () {
        final plan = AssetFloorPlanRepository.parseFloorPlanGeoJson(
          File('assets/maps/KRH-CSP/KRH-CSP_Floor$level.geojson')
              .readAsStringSync(),
        );
        final repo = PredefinedPathPlanningRepository.fromFloorPlan(plan);
        expect(plan.hallwayPaths, isNotEmpty);
        stdout.writeln(
          'Floor $level: ${plan.hallwayPaths.length} centerlines, '
          '${repo.nodes.values.where((node) => node.type == NodeType.hallway).length} hallway nodes, '
          '${repo.invalidHallwaySegments.length} invalid segments, '
          '${repo.unconnectedHallwayDoorIds.length} unconnected doors.',
        );
        _expectPerpendicularAndSafe(repo, plan);
      },
    );
  }
}

String _hallNeighbor(PredefinedPathPlanningRepository repo, String doorId) =>
    repo.nodes[doorId]!.neighbors.keys.singleWhere(
      (id) => repo.nodes[id]!.type == NodeType.hallway,
    );

void _expectPerpendicularAndSafe(
  PredefinedPathPlanningRepository repo,
  FloorPlan plan,
) {
  final geometry = CorridorGeometry(plan);
  for (final entry in repo.preparedFloorPlan!.doors.entries) {
    final door = repo.nodes[entry.key]!;
    final direction =
        geometry.project(entry.value.opening.$2) -
        geometry.project(entry.value.opening.$1);
    for (final next in door.neighbors.keys.where(
      (id) => repo.nodes[id]!.type == NodeType.hallway,
    )) {
      expect(entry.value.spaceIds.length, lessThan(2));
      final start = geometry.project(door.location),
          end = geometry.project(repo.nodes[next]!.location);
      final link = end - start;
      final cosine =
          (direction.x * link.x + direction.y * link.y).abs() /
          (direction.magnitude * link.magnitude);
      expect(cosine, lessThan(1e-5), reason: '${door.id} -> $next');
      expect(geometry.segmentIsClear(start, end, startTolerance: 0.3), isTrue);
      expect(repo.nodes[next]!.neighbors, contains(door.id));
    }
  }
  for (final node in repo.nodes.values.where(
    (node) => node.type == NodeType.hallway,
  )) {
    for (final next in node.neighbors.keys.where(
      (id) => repo.nodes[id]!.type == NodeType.hallway,
    )) {
      expect(
        geometry.segmentIsClear(
          geometry.project(node.location),
          geometry.project(repo.nodes[next]!.location),
        ),
        isTrue,
      );
    }
  }
}

LatLng _p(double x, double y) => LatLng(y / 111320, x / 111320);
FloorUnit _room(double x1, double y1, double x2, double y2) => FloorUnit(
  type: UnitType.room,
  outline: [_p(x1, y1), _p(x2, y1), _p(x2, y2), _p(x1, y2)],
);
FloorPlan _floor({
  required List<List<LatLng>> paths,
  List<FloorUnit> rooms = const [],
  List<FloorSegment> doors = const [],
}) => FloorPlan(
  building: 'TEST',
  level: 1,
  outline: [_p(0, 0), _p(20, 0), _p(20, 10), _p(0, 10)],
  units: rooms,
  doors: doors,
  hallwayPaths: paths,
);
