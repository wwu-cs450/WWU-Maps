import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:wwu_maps_app/features/map/data/asset_floor_plan_repository.dart';
import 'package:wwu_maps_app/features/map/domain/models/floor_plan.dart';
import 'package:wwu_maps_app/features/map/domain/models/floor_unit.dart';
import 'package:wwu_maps_app/features/map/presentation/proposed_path_layer.dart';
import 'package:wwu_maps_app/features/path-planning/data/predefined_path_planning_repository.dart';
import 'package:wwu_maps_app/features/path-planning/domain/models/node_type.dart';
import 'package:wwu_maps_app/features/path-planning/domain/path_finder.dart';
import 'package:wwu_maps_app/features/path-planning/presentation/demo_route.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('stacked stairs connect only adjacent floors with positive reciprocal weights', () {
    final repository = PredefinedPathPlanningRepository.fromFloorPlans([
      for (final level in [3, 1, 2]) _floor(level, [_unit(UnitType.stairs, 2)]),
    ]);
    final start = 'TEST:1:unit:0';
    final middle = 'TEST:2:unit:0';
    final end = 'TEST:3:unit:0';
    final result = PathFinder(repository.nodes).findShortestPath(start, end);
    expect(result.nodeIds, [start, middle, end]);
    expect(result.totalDistance, closeTo(7, 0.001));
    expect(repository.nodes[start]!.neighbors, isNot(contains(end)));
    expect(repository.nodes[middle]!.neighbors[start], greaterThan(0));
    expect(repository.unmatchedVerticalNodeIds, isEmpty);
    // A vertical edge must never be painted as a horizontal line on a floor.
    for (final level in [1, 2, 3]) {
      expect(
        ProposedPathLayer.segmentsForCurrentFloor(result, 'TEST', level),
        isEmpty,
      );
    }
  });

  test('does not join distant stairs, different buildings, missing floors, or stairs to elevators', () {
    for (final upper in [
      _floor(2, [_unit(UnitType.stairs, 12)]),
      _floor(3, [_unit(UnitType.stairs, 2)]),
      _floor(2, [_unit(UnitType.elevator, 2)]),
      _floor(2, [_unit(UnitType.stairs, 2)], building: 'OTHER'),
    ]) {
      final repository = PredefinedPathPlanningRepository.fromFloorPlans([
        _floor(1, [_unit(UnitType.stairs, 2)]),
        upper,
      ]);
      expect(repository.nodes['TEST:1:unit:0']!.neighbors, isEmpty);
    }
  });

  test('ambiguous overlapping stairwells are left unlinked', () {
    final repository = PredefinedPathPlanningRepository.fromFloorPlans([
      _floor(1, [_unit(UnitType.stairs, 2)]),
      _floor(2, [_unit(UnitType.stairs, 2), _unit(UnitType.stairs, 2)]),
    ]);
    expect(repository.nodes['TEST:1:unit:0']!.neighbors, isEmpty);
    expect(repository.unmatchedVerticalNodeIds, contains('TEST:1:unit:0'));
  });

  test(
    'stacked restrooms are searchable rooms and never vertical landings',
    () {
      final repository = PredefinedPathPlanningRepository.fromFloorPlans([
        for (final level in [1, 2])
          _floor(level, [
            FloorUnit(
              type: UnitType.restroom,
              name: 'WC',
              outline: _unit(UnitType.restroom, 2).outline,
            ),
          ]),
      ]);
      for (final level in [1, 2]) {
        final id = repository.nodeIdForRoom(
          building: 'TEST',
          floorLevel: level,
          roomName: 'WC',
        );
        expect(id, 'TEST:$level:unit:0');
        expect(repository.nodes[id]!.type, NodeType.room);
        expect(repository.nodes[id]!.neighbors, isEmpty);
      }
      expect(repository.unmatchedVerticalNodeIds, isEmpty);
    },
  );

  test('bundled building connects matching landings and reaches rooms on all floors', () {
    final repository = PredefinedPathPlanningRepository.fromFloorPlans([
      for (final level in [1, 2, 3])
        AssetFloorPlanRepository.parseFloorPlanGeoJson(
          File('assets/maps/KRH-CSP/KRH-CSP_Floor$level.geojson')
              .readAsStringSync(),
        ),
    ]);
    for (final pair in [
      ('KRH-CSP:1:unit:2', 'KRH-CSP:2:unit:1'),
      ('KRH-CSP:2:unit:1', 'KRH-CSP:3:unit:4'),
      ('KRH-CSP:1:unit:37', 'KRH-CSP:2:unit:34'),
      ('KRH-CSP:2:unit:34', 'KRH-CSP:3:unit:40'),
    ]) {
      expect(repository.nodes[pair.$1]!.neighbors, contains(pair.$2));
      expect(repository.nodes[pair.$2]!.neighbors, contains(pair.$1));
    }
    // The extra first-floor staircase has no landing directly above it.
    expect(repository.unmatchedVerticalNodeIds, contains('KRH-CSP:1:unit:48'));
    final route = chooseDemoRoute(repository.nodes)!;
    final reached = {route.startId};
    final queue = [route.startId];
    for (var i = 0; i < queue.length; i++) {
      for (final next in repository.nodes[queue[i]]!.neighbors.keys) {
        if (reached.add(next)) {
          queue.add(next);
        }
      }
    }
    for (final floor in repository.preparedFloorPlans) {
      final destination = floor.spaces.entries.firstWhere(
        (entry) =>
            entry.value.unit.type == UnitType.room &&
            entry.value.unit.name != null &&
            reached.contains(entry.key),
      );
      expect(
        repository.nodeIdForRoom(
          building: 'KRH-CSP',
          floorLevel: floor.floorPlan.level,
          roomName: destination.value.unit.name!,
        ),
        isNotNull,
      );
      final result = PathFinder(repository.nodes)
          .findShortestPath(route.startId, destination.key);
      expect(result.found, isTrue);
      if (floor.floorPlan.level > 1) {
        expect(
          result.routePoints.any((point) => point.floorLevel == 1),
          isTrue,
        );
        expect(
          result.routePoints.any(
            (point) => point.floorLevel == floor.floorPlan.level,
          ),
          isTrue,
        );
      }
    }
    for (final node in repository.nodes.values) {
      for (final next in node.neighbors.keys) {
        final neighbor = repository.nodes[next]!;
        if (neighbor.floorLevel != node.floorLevel) {
          expect(node.type, NodeType.stairway);
          expect(neighbor.type, NodeType.stairway);
          expect((neighbor.floorLevel - node.floorLevel).abs(), 1);
        }
      }
    }
  });

  test('loads all bundled floors through the building asset loader', () async {
    final repository = await PredefinedPathPlanningRepository.loadBuilding();
    expect(repository.preparedFloorPlans.map((p) => p.floorPlan.level), [
      1,
      2,
      3,
    ]);
  });
}

LatLng _p(double x, double y) => LatLng(y / 111320, x / 111320);
FloorUnit _unit(UnitType type, double x) => FloorUnit(
  type: type,
  outline: [_p(x, 2), _p(x + 2, 2), _p(x + 2, 4), _p(x, 4)],
);
FloorPlan _floor(
  int level,
  List<FloorUnit> units, {
  String building = 'TEST',
}) => FloorPlan(
  building: building,
  level: level,
  outline: [_p(0, 0), _p(20, 0), _p(20, 10), _p(0, 10)],
  units: units,
);
