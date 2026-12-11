import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:wwu_maps_app/features/map/data/asset_floor_plan_repository.dart';
import 'package:wwu_maps_app/features/map/domain/models/floor_plan.dart';
import 'package:wwu_maps_app/features/map/domain/models/floor_unit.dart';
import 'package:wwu_maps_app/features/map/presentation/floor_plan_layer.dart';
import 'package:wwu_maps_app/features/path-planning/data/floor_plan_geometry.dart';
import 'package:wwu_maps_app/features/path-planning/data/floor_plan_preparer.dart';
import 'package:wwu_maps_app/features/path-planning/data/predefined_path_planning_repository.dart';
import 'package:wwu_maps_app/features/path-planning/domain/models/node_type.dart';
import 'package:wwu_maps_app/features/path-planning/domain/path_finder.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('floor preparation', () {
    final left = _room(0, 10);
    final right = _room(10, 20);
    final door = (_point(10, 4), _point(10, 6));

    test(
      'the real graph routes between two rooms through their shared door',
      () {
        final repository = PredefinedPathPlanningRepository.fromFloorPlan(
          _floor([left, right], [door]),
        );
        final prepared = repository.preparedFloorPlan!;
        final rooms = prepared.spaces.keys.toList();
        final doorId = prepared.doors.keys.single;
        final path = PathFinder(repository.nodes)
            .findShortestPath(rooms[0], rooms[1]);
        expect(path.found, isTrue);
        expect(path.nodeIds, [rooms[0], doorId, rooms[1]]);
        expect(path.totalDistance, closeTo(10, 0.001));
        expect(repository.nodes[doorId]!.type, NodeType.door);
        expect(
          repository.nodes[doorId]!.neighbors.keys,
          unorderedEquals(rooms),
        );
        for (final room in rooms) {
          expect(repository.nodes[room]!.neighbors.keys, [doorId]);
        }
        expect(repository.blockedDoorConnections, isEmpty);
      },
    );

    test('a restricted door stays drawn but cannot connect rooms', () {
      final floor = _floor([left, right], [door], nonRoutableDoors: {door});
      final repository = PredefinedPathPlanningRepository.fromFloorPlan(floor);
      final ids = repository.preparedFloorPlan!.spaces.keys.toList();
      expect(floor.doors, contains(door));
      expect(
        FloorPlanLayer.wallSegments(left.outline, floor.doors).length,
        greaterThan(FloorPlanLayer.wallSegments(left.outline, const []).length),
      );
      expect(repository.preparedFloorPlan!.doors, isEmpty);
      expect(repository.nodes, isNot(contains('TEST:1:door:0')));
      expect(
        PathFinder(repository.nodes)
            .findShortestPath(ids.first, ids.last)
            .found,
        isFalse,
      );
    });

    test('a restricted exterior door cannot become a starting entrance', () {
      final exterior = (_point(0, 4), _point(0, 6));
      final repository = PredefinedPathPlanningRepository.fromFloorPlan(
        _floor([left], [exterior], nonRoutableDoors: {exterior}),
      );
      expect(
        repository.nodes.values.where(
          (node) => node.type == NodeType.entranceExit,
        ),
        isEmpty,
      );
      expect(repository.unconnectedHallwayDoorIds, isEmpty);
    });

    test('a restroom connects through its door as a room', () {
      final repository = PredefinedPathPlanningRepository.fromFloorPlan(
        _floor(
          [
            FloorUnit(
              type: UnitType.restroom,
              name: 'WC',
              outline: left.outline,
            ),
            right,
          ],
          [door],
        ),
      );
      final ids = repository.preparedFloorPlan!.spaces.keys.toList();
      expect(repository.nodes[ids.first]!.type, NodeType.room);
      expect(
        PathFinder(repository.nodes)
            .findShortestPath(ids.first, ids.last)
            .found,
        isTrue,
      );
    });

    test(
      'represents elevators as stairway nodes while preserving source type',
      () {
        final repository = PredefinedPathPlanningRepository.fromFloorPlan(
          _floor(
            [FloorUnit(type: UnitType.elevator, outline: left.outline), right],
            [door],
          ),
        );
        final ids = repository.preparedFloorPlan!.spaces.keys.toList();
        expect(repository.nodes[ids.first]!.type, NodeType.stairway);
        expect(
          repository.preparedFloorPlan!.spaces[ids.first]!.unit.type,
          UnitType.elevator,
        );
        expect(
          PathFinder(repository.nodes).findShortestPath(ids[0], ids[1]).found,
          isTrue,
        );
      },
    );

    test('an ambiguous door is retained as an isolated graph node', () {
      final repository = PredefinedPathPlanningRepository.fromFloorPlan(
        _floor([left, left], [door]),
      );
      expect(
        repository.nodes.values
            .where((node) => node.type != NodeType.hallway)
            .length,
        3,
      );
      expect(
        repository.nodes.values
            .where((node) => node.type != NodeType.hallway)
            .every((node) => node.neighbors.isEmpty),
        isTrue,
      );
    });

    test(
      'records matched doors that cannot be safely connected to the center',
      () {
        final concave = FloorUnit(
          type: UnitType.room,
          outline: [
            _point(0, 0),
            _point(10, 0),
            _point(10, 10),
            _point(7, 10),
            _point(7, 3),
            _point(4, 3),
            _point(4, 10),
            _point(0, 10),
          ],
        );
        final repository = PredefinedPathPlanningRepository.fromFloorPlan(
          _floor([concave], [door]),
        );
        expect(
          repository.preparedFloorPlan!.doors.values.single.spaceIds.length,
          1,
        );
        expect(repository.blockedDoorConnections.length, 1);
        expect(
          repository.nodes.values
              .where((node) => node.type == NodeType.room)
              .every((node) => node.neighbors.isEmpty),
          isTrue,
        );
      },
    );

    test('allows a straight interior route including a small door offset', () {
      final space = PreparedSpace(unit: left, center: _point(5, 5));
      final opening = (_point(10.2, 4), _point(10.2, 6));
      final target = PreparedDoor(
        opening: opening,
        center: _point(10.2, 5),
        spaceIds: const [],
      );
      expect(
        FloorPlanGeometry.canReachDoor(
          space.unit.outline,
          space.center,
          target.center,
        ),
        isTrue,
      );
      expect(
        FloorPlanGeometry.canReachDoor(
          space.unit.outline,
          space.center,
          target.center,
          toleranceMetres: 0.1,
        ),
        isFalse,
      );
    });

    test('rejects a center-to-door shortcut through a concave room wall', () {
      final unit = FloorUnit(
        type: UnitType.room,
        outline: [
          _point(0, 0),
          _point(10, 0),
          _point(10, 10),
          _point(7, 10),
          _point(7, 3),
          _point(3, 3),
          _point(3, 10),
          _point(0, 10),
        ],
      );
      final space = PreparedSpace(unit: unit, center: _point(1.5, 5));
      final target = PreparedDoor(
        opening: door,
        center: _point(10, 5),
        spaceIds: const [],
      );
      expect(
        FloorPlanGeometry.canReachDoor(
          space.unit.outline,
          space.center,
          target.center,
        ),
        isFalse,
      );
    });

    test('creates distinct disconnected spaces even with duplicate names', () {
      final spaces = FloorPlanPreparer.createSpaces(
        _floor([left, right], [door]),
      );
      expect(spaces.length, 2);
      expect(spaces.values.every((space) => space.doorIds.isEmpty), isTrue);
      expect(
        spaces.values.first.center.latitude,
        closeTo(_point(5, 5).latitude, 1e-10),
      );
      expect(
        spaces.values.first.center.longitude,
        closeTo(_point(5, 5).longitude, 1e-10),
      );
    });

    test('places the center inside a concave U-shaped space', () {
      final center = FloorPlanGeometry.spaceCenter([
        _point(0, 0),
        _point(10, 0),
        _point(10, 10),
        _point(7, 10),
        _point(7, 3),
        _point(3, 3),
        _point(3, 10),
        _point(0, 10),
      ]);
      // The bounding-box center (5, 5) is outside this room.
      expect(center.latitude, closeTo(_point(1.5, 5).latitude, 1e-10));
      expect(
        center.longitude,
        anyOf(
          closeTo(_point(1.5, 5).longitude, 1e-10),
          closeTo(_point(8.5, 5).longitude, 1e-10),
        ),
      );
    });

    test(
      'adds reciprocal door associations without changing disconnected input',
      () {
        final floor = _floor([left, right], [door]);
        final spaces = FloorPlanPreparer.createSpaces(floor);
        final result = FloorPlanPreparer.connectDoors(floor, spaces);
        final doorId = result.doors.keys.single;
        expect(result.doors[doorId]!.spaceIds, unorderedEquals(spaces.keys));
        expect(result.doors[doorId]!.center, _point(10, 5));
        for (final space in result.spaces.values) {
          expect(space.doorIds, [doorId]);
        }
        expect(spaces.values.every((space) => space.doorIds.isEmpty), isTrue);
        expect(result.unmatchedDoorIds, isEmpty);
        expect(result.ambiguousDoorIds, isEmpty);
      },
    );

    test(
      'matches a slightly offset door, respecting the configured tolerance',
      () {
        final floor = _floor([left], [(_point(10.2, 4), _point(10.2, 6))]);
        final tolerant = FloorPlanPreparer.prepare(floor);
        final strict = FloorPlanPreparer.prepare(floor, toleranceMetres: 0.1);
        expect(tolerant.doors.values.single.spaceIds.length, 1);
        expect(strict.doors.values.single.spaceIds, isEmpty);
        expect(strict.unmatchedDoorIds, strict.doors.keys.toList());
      },
    );

    test(
      'does not attach a perpendicular opening just because it is nearby',
      () {
        final result = FloorPlanPreparer.prepare(
          _floor([left], [(_point(9.9, 5), _point(10.1, 5))]),
        );
        expect(result.doors.values.single.spaceIds, isEmpty);
        expect(result.unmatchedDoorIds.length, 1);
      },
    );

    test('leaves competing spaces on the same side unresolved', () {
      final result = FloorPlanPreparer.prepare(_floor([left, left], [door]));
      expect(result.ambiguousDoorIds.length, 1);
      expect(result.doors.values.single.spaceIds, isEmpty);
      expect(
        result.spaces.values.every((space) => space.doorIds.isEmpty),
        isTrue,
      );
    });

    test('matches opposite sides regardless of polygon or door direction', () {
      final reversed = FloorUnit(
        type: right.type,
        name: right.name,
        outline: right.outline.reversed.toList(),
      );
      final result = FloorPlanPreparer.prepare(
        _floor([left, reversed], [(door.$2, door.$1)]),
      );
      expect(result.doors.values.single.spaceIds.length, 2);
      expect(result.ambiguousDoorIds, isEmpty);
    });

    test(
      'preserves stairs and elevators as spaces with their original types',
      () {
        final result = FloorPlanPreparer.createSpaces(
          _floor([
            FloorUnit(type: UnitType.stairs, outline: left.outline),
            FloorUnit(type: UnitType.elevator, outline: right.outline),
          ], []),
        );
        expect(result.values.map((space) => space.unit.type), [
          UnitType.stairs,
          UnitType.elevator,
        ]);
      },
    );

    test(
      'rejects invalid tolerances and marks a zero-length door unmatched',
      () {
        final floor = _floor([left], [(_point(10, 5), _point(10, 5))]);
        expect(
          () => FloorPlanPreparer.prepare(floor, toleranceMetres: double.nan),
          throwsArgumentError,
        );
        expect(
          () => FloorPlanPreparer.prepare(floor, toleranceMetres: -1),
          throwsArgumentError,
        );
        final result = FloorPlanPreparer.prepare(floor);
        expect(result.unmatchedDoorIds.length, 1);
      },
    );
  });

  for (final level in [1, 2, 3]) {
    test('prepares all spaces and routable doors in bundled floor $level', () {
      final source = File('assets/maps/KRH-CSP/KRH-CSP_Floor$level.geojson')
          .readAsStringSync();
      final floor = AssetFloorPlanRepository.parseFloorPlanGeoJson(source);
      final result = FloorPlanPreparer.prepare(floor);
      final repository = PredefinedPathPlanningRepository.fromFloorPlan(
        result.floorPlan,
      );
      expect(
        repository.nodes.values
            .where((node) => node.type != NodeType.hallway)
            .length,
        floor.units.length + floor.doors.length - floor.nonRoutableDoors.length,
      );
      expect(result.spaces.length, floor.units.length);
      expect(
        result.doors.length,
        floor.doors.length - floor.nonRoutableDoors.length,
      );
      for (final entry in result.doors.entries) {
        expect(entry.value.spaceIds.length, lessThanOrEqualTo(2));
        for (final spaceId in entry.value.spaceIds) {
          expect(result.spaces[spaceId]!.doorIds, contains(entry.key));
        }
      }
    });
  }

  test('the new 251 opening connects its room to the hallway', () async {
    final repository = await PredefinedPathPlanningRepository.load(level: 2);
    final plan = repository.preparedFloorPlan!.floorPlan;
    const opening = (
      LatLng(46.0461279, -118.38999298),
      LatLng(46.0461183, -118.38999278),
    );
    final index = plan.doors.indexOf(opening);
    expect(index, greaterThanOrEqualTo(0));
    final door = repository.nodes['KRH-CSP:2:door:$index']!;
    final roomId = repository.nodeIdForRoom(
      building: 'KRH-CSP',
      floorLevel: 2,
      roomName: '251',
    );
    expect(door.neighbors, contains(roomId));
    expect(
      door.neighbors.keys.any(
        (id) => repository.nodes[id]!.type == NodeType.hallway,
      ),
      isTrue,
    );
  });

  test('loads a real graph from bundled assets', () async {
    final repository = await PredefinedPathPlanningRepository.load(level: 2);
    expect(repository.preparedFloorPlan!.floorPlan.level, 2);
    expect(repository.nodes.length, greaterThan(3));
    expect(
      repository.nodes.values.any((node) => node.type == NodeType.door),
      isTrue,
    );
    expect(
      repository.nodes.values.every((node) => node.floorLevel == 2),
      isTrue,
    );
  });
}

// Small synthetic floor plans in metre-sized coordinates near the equator.
LatLng _point(double east, double north) =>
    LatLng(north / 111320, east / 111320);

FloorUnit _room(double west, double east) => FloorUnit(
  type: UnitType.room,
  name: 'duplicate label',
  outline: [
    _point(west, 0),
    _point(east, 0),
    _point(east, 10),
    _point(west, 10),
  ],
);

FloorPlan _floor(
  List<FloorUnit> units,
  List<FloorSegment> doors, {
  Set<FloorSegment> nonRoutableDoors = const {},
}) => FloorPlan(
  building: 'TEST',
  level: 1,
  outline: [_point(0, 0), _point(20, 0), _point(20, 10), _point(0, 10)],
  units: units,
  doors: doors,
  nonRoutableDoors: nonRoutableDoors,
);
