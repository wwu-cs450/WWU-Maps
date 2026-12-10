import 'dart:io';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wwu_maps_app/features/map/data/asset_floor_plan_repository.dart';
import 'package:wwu_maps_app/features/map/domain/floor_plan_repository.dart';
import 'package:wwu_maps_app/features/map/domain/models/floor_plan.dart';
import 'package:wwu_maps_app/features/map/domain/models/floor_unit.dart';
import 'package:wwu_maps_app/features/map/presentation/map_page.dart';
import 'package:wwu_maps_app/features/path-planning/data/predefined_path_planning_repository.dart';
import 'package:wwu_maps_app/features/path-planning/domain/models/node_type.dart';
import 'package:wwu_maps_app/features/path-planning/domain/path_finder.dart';
import 'package:wwu_maps_app/features/path-planning/presentation/cubit/path_planning_cubit.dart';
import 'package:wwu_maps_app/features/path-planning/presentation/cubit/path_planning_state.dart';
import 'package:wwu_maps_app/features/path-planning/presentation/demo_route.dart';
import 'package:wwu_maps_app/features/search/data/floor_plan_room_repository.dart';
import 'package:wwu_maps_app/main.dart';

import '../../../mocks/mock_campus_repository.dart';
import '../../../mocks/mock_location_repository.dart';
import '../../../mocks/mock_walking_route_repository.dart';

void main() {
  late PredefinedPathPlanningRepository repository;
  late DemoRoute route;
  late String roomName;

  setUp(() {
    final plan = AssetFloorPlanRepository.parseFloorPlanGeoJson(
      File('assets/maps/KRH-CSP/KRH-CSP_Floor1.geojson').readAsStringSync(),
    );
    repository = PredefinedPathPlanningRepository.fromFloorPlan(plan);
    final namedRooms = {
      for (final entry in repository.preparedFloorPlan!.spaces.entries)
        if (entry.value.unit.type == UnitType.room &&
            entry.value.unit.name != null)
          entry.key,
    };
    route = chooseDemoRoute(repository.nodes, roomIds: namedRooms)!;
    roomName = repository.preparedFloorPlan!.spaces[route.endId]!.unit.name!;
  });

  test('picks a real exterior entrance with a reachable named room', () {
    expect(repository.nodes[route.startId]!.type, NodeType.entranceExit);
    final result = PathFinder(repository.nodes)
        .findShortestPath(route.startId, route.endId);
    expect(result.found, isTrue);
    expect(result.routePoints.every((point) => point.floorLevel == 1), isTrue);
    expect(repository.nodes.length, greaterThan(3));
  });

  test('room lookup respects name, building, and floor', () {
    expect(
      repository.nodeIdForRoom(
        building: 'KRH-CSP',
        floorLevel: 1,
        roomName: ' ${roomName.toLowerCase()} ',
      ),
      route.endId,
    );
    expect(
      repository.nodeIdForRoom(
        building: 'KRH-CSP',
        floorLevel: 2,
        roomName: roomName,
      ),
      isNull,
    );
    expect(
      repository.nodeIdForRoom(
        building: 'OTHER',
        floorLevel: 1,
        roomName: roomName,
      ),
      isNull,
    );
    expect(
      repository.nodeIdForRoom(
        building: 'KRH-CSP',
        floorLevel: 1,
        roomName: 'not a room',
      ),
      isNull,
    );
  });

  testWidgets(
    'a third-floor room search draws a route through adjacent stair landings',
    (tester) async {
      final plans = [
        for (final level in [1, 2, 3])
          AssetFloorPlanRepository.parseFloorPlanGeoJson(
            File('assets/maps/KRH-CSP/KRH-CSP_Floor$level.geojson')
                .readAsStringSync(),
          ),
      ];
      final building = PredefinedPathPlanningRepository.fromFloorPlans(plans);
      final visited = {route.startId};
      final queue = [route.startId];
      for (var i = 0; i < queue.length; i++) {
        for (final next in building.nodes[queue[i]]!.neighbors.keys) {
          if (visited.add(next)) {
            queue.add(next);
          }
        }
      }
      final destination = building.preparedFloorPlans.last.spaces.entries
          .firstWhere(
            (entry) =>
                entry.value.unit.type == UnitType.room &&
                (entry.value.unit.name?.startsWith('3') ?? false) &&
                visited.contains(entry.key),
          );
      final floors = _BuildingFloorPlans(plans);
      await tester.pumpWidget(
        MainApp(
          locationRepository: MockLocationRepository(),
          roomRepository: FloorPlanRoomRepository(floors),
          floorPlanRepository: floors,
          pathPlanningRepository: building,
          initialRoute: route,
          campusRepository: MockCampusRepository([]),
          walkingRouteRepository: MockWalkingRouteRepository(),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(SearchBar),
        destination.value.unit.name!,
      );
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      final state = tester
          .element(find.byType(MapPage))
          .read<PathPlanningCubit>()
          .state;
      expect(state, isA<PathPlanningResult>());
      final result = (state as PathPlanningResult).result;
      expect(result.nodeIds.first, route.startId);
      expect(result.nodeIds.last, destination.key);
      expect(result.routePoints.map((point) => point.floorLevel).toSet(), {
        1,
        2,
        3,
      });
      expect(
        find.byKey(const ValueKey('proposed-path-KRH-CSP-3')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'draws a real entrance route and routes searches using room metadata',
    (tester) async {
      final floorPlans = _DemoFloorPlans(
        repository.preparedFloorPlan!.floorPlan,
      );
      await tester.pumpWidget(
        MainApp(
          locationRepository: MockLocationRepository(),
          roomRepository: FloorPlanRoomRepository(
            floorPlans,
            levels: const [1, 2],
          ),
          floorPlanRepository: floorPlans,
          pathPlanningRepository: repository,
          initialRoute: route,
          campusRepository: MockCampusRepository([]),
          walkingRouteRepository: MockWalkingRouteRepository(),
        ),
      );
      await tester.pumpAndSettle();
      final cubit = tester
          .element(find.byType(MapPage))
          .read<PathPlanningCubit>();
      expect(cubit.startNode!.type, NodeType.entranceExit);
      expect(
        find.byKey(const ValueKey('floor-plan-KRH-CSP-1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('proposed-path-KRH-CSP-1')),
        findsOneWidget,
      );

      await tester.enterText(find.byType(SearchBar), roomName);
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(cubit.state, isA<PathPlanningResult>());
      final result = (cubit.state as PathPlanningResult).result;
      expect(result.nodeIds.first, route.startId);
      expect(result.nodeIds.last, route.endId);
      expect(
        find.byKey(const ValueKey('proposed-path-KRH-CSP-1')),
        findsOneWidget,
      );

      await tester.enterText(find.byType(SearchBar), '214');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(cubit.state, isA<PathPlanningNotFound>());
      expect(
        find.byKey(const ValueKey('floor-plan-KRH-CSP-2')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('proposed-path-KRH-CSP-2')),
        findsNothing,
      );
      expect(
        find.text(
          'No route is available from this starting point to this room.',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets('the indoor starting-room prompt uses generated graph IDs', (
    tester,
  ) async {
    final floorPlans = _DemoFloorPlans(repository.preparedFloorPlan!.floorPlan);
    final locations = MockLocationRepository();
    await tester.pumpWidget(
      MainApp(
        locationRepository: locations,
        roomRepository: FloorPlanRoomRepository(floorPlans),
        floorPlanRepository: floorPlans,
        pathPlanningRepository: repository,
        initialRoute: route,
        campusRepository: MockCampusRepository([]),
        walkingRouteRepository: MockWalkingRouteRepository(),
      ),
    );
    await tester.pumpAndSettle();
    final roomCenter = repository.nodes[route.endId]!.location;
    locations.emitLocation(
      userLocation(roomCenter.latitude, roomCenter.longitude),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(SearchBar), roomName);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.text('Where are you starting from?'), findsOneWidget);
    await tester.tap(find.text('Near some other room'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.labelText == 'Room number',
      ),
      roomName,
    );
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    final state = tester
        .element(find.byType(MapPage))
        .read<PathPlanningCubit>()
        .state;
    expect(state, isA<PathPlanningResult>());
    final result = (state as PathPlanningResult).result;
    expect(result.nodeIds.first, isNot(route.endId));
    expect(
      tester
          .element(find.byType(MapPage))
          .read<PathPlanningCubit>()
          .nodes[result.nodeIds.first]!
          .type,
      NodeType.hallway,
    );
    expect(result.nodeIds.last, route.endId);
  });
}

class _DemoFloorPlans implements FloorPlanRepository {
  _DemoFloorPlans(this.firstFloor);
  final FloorPlan firstFloor;

  @override
  Future<List<int>> levels(String building) async => [1, 2];

  @override
  Future<FloorPlan> floorPlan(String building, int level) async => level == 1
      ? firstFloor
      : FloorPlan(
          building: building,
          level: level,
          outline: firstFloor.outline,
          units: [
            FloorUnit(
              type: UnitType.room,
              name: '214',
              outline: firstFloor.units.first.outline,
            ),
          ],
        );
}

class _BuildingFloorPlans implements FloorPlanRepository {
  _BuildingFloorPlans(this.plans);
  final List<FloorPlan> plans;
  @override
  Future<List<int>> levels(String building) async =>
      plans.map((p) => p.level).toList();
  @override
  Future<FloorPlan> floorPlan(String building, int level) async =>
      plans.singleWhere((p) => p.building == building && p.level == level);
}
