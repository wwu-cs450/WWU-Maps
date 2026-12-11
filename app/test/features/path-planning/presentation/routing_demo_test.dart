import 'dart:async';
import 'dart:io';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wwu_maps_app/features/campus/domain/models/campus_building.dart';
import 'package:wwu_maps_app/features/map/data/asset_floor_plan_repository.dart';
import 'package:wwu_maps_app/features/map/domain/floor_plan_repository.dart';
import 'package:wwu_maps_app/features/map/domain/models/floor_plan.dart';
import 'package:wwu_maps_app/features/map/domain/models/floor_unit.dart';
import 'package:wwu_maps_app/features/map/presentation/map_page.dart';
import 'package:wwu_maps_app/features/outdoor-routing/presentation/cubit/outdoor_route_cubit.dart';
import 'package:wwu_maps_app/features/outdoor-routing/presentation/cubit/outdoor_route_state.dart';
import 'package:wwu_maps_app/features/path-planning/data/predefined_path_planning_repository.dart';
import 'package:wwu_maps_app/features/path-planning/domain/models/node_type.dart';
import 'package:wwu_maps_app/features/path-planning/domain/path_finder.dart';
import 'package:wwu_maps_app/features/path-planning/presentation/cubit/path_planning_cubit.dart';
import 'package:wwu_maps_app/features/path-planning/presentation/cubit/path_planning_state.dart';
import 'package:wwu_maps_app/features/search/data/floor_plan_room_repository.dart';
import 'package:wwu_maps_app/main.dart';

import '../../../helpers/demo_route.dart';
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

  /// A campus entrance placed exactly on the indoor graph node [nodeId].
  BuildingEntrance entranceAt(String nodeId, {String id = 'KRH-E1'}) {
    final node = repository.nodes[nodeId]!;
    return BuildingEntrance(
      id: id,
      name: 'Entrance $id',
      buildingCode: 'KRH',
      floor: node.floorLevel,
      point: node.location,
    );
  }

  /// East of Kretschmar Hall, outside its outline.
  final outside = userLocation(46.0466, -118.3888);

  Future<void> search(WidgetTester tester, String room) async {
    await tester.enterText(find.byType(SearchBar), room);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
  }

  Future<void> pickFloor(WidgetTester tester, int level) async {
    await tester.tap(find.byTooltip('Change floor'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('floor-option-$level')));
    await tester.pumpAndSettle();
  }

  test('the nearest entrance node is found from a campus entrance point', () {
    final cubit = PathPlanningCubit(repository);
    final point = repository.nodes[route.startId]!.location;
    expect(cubit.nearestEntranceNodeId(point, floorLevel: 1), route.startId);
    // The first-floor plan has no second-floor doors, so any floor is used.
    expect(cubit.nearestEntranceNodeId(point, floorLevel: 2), route.startId);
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
      final locations = MockLocationRepository();
      final entrance = entranceAt(route.startId);
      await tester.pumpWidget(
        MainApp(
          locationRepository: locations,
          roomRepository: FloorPlanRoomRepository(floors),
          floorPlanRepository: floors,
          pathPlanningRepository: building,
          campusRepository: MockCampusRepository([entrance]),
          walkingRouteRepository: MockWalkingRouteRepository({
            entrance.point: 40,
          }),
        ),
      );
      await tester.pumpAndSettle();
      locations.emitLocation(outside);
      await tester.pumpAndSettle();
      await search(tester, destination.value.unit.name!);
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
    'starts with no route, then starts searched routes at the entrance '
    'the outdoor route picks',
    (tester) async {
      final floorPlans = _DemoFloorPlans(
        repository.preparedFloorPlan!.floorPlan,
      );
      final locations = MockLocationRepository();
      final closest = entranceAt(route.startId);
      final fartherNodeId = repository.nodes.values
          .firstWhere(
            (node) =>
                node.type == NodeType.entranceExit &&
                node.neighbors.isNotEmpty &&
                node.id != route.startId,
          )
          .id;
      final farther = entranceAt(fartherNodeId, id: 'KRH-E2');
      await tester.pumpWidget(
        MainApp(
          locationRepository: locations,
          roomRepository: FloorPlanRoomRepository(
            floorPlans,
            levels: const [1, 2],
          ),
          floorPlanRepository: floorPlans,
          pathPlanningRepository: repository,
          campusRepository: MockCampusRepository([farther, closest]),
          walkingRouteRepository: MockWalkingRouteRepository({
            closest.point: 40,
            farther.point: 200,
          }),
        ),
      );
      await tester.pumpAndSettle();
      final cubit = tester
          .element(find.byType(MapPage))
          .read<PathPlanningCubit>();
      expect(cubit.state, isA<PathPlanningIdle>());
      expect(
        find.byKey(const ValueKey('proposed-path-KRH-CSP-1')),
        findsNothing,
      );

      locations.emitLocation(outside);
      await tester.pumpAndSettle();
      // A location alone draws no indoor path.
      expect(cubit.state, isA<PathPlanningIdle>());

      await search(tester, roomName);
      expect(cubit.state, isA<PathPlanningResult>());
      final result = (cubit.state as PathPlanningResult).result;
      expect(result.nodeIds.first, route.startId);
      expect(result.nodeIds.last, route.endId);
      // Searching doesn't change the floor being viewed.
      await pickFloor(tester, 1);
      expect(
        find.byKey(const ValueKey('proposed-path-KRH-CSP-1')),
        findsOneWidget,
      );

      await search(tester, '214');
      expect(cubit.state, isA<PathPlanningNotFound>());
      expect(
        find.text(
          'No route is available from this starting point to this room.',
        ),
        findsOneWidget,
      );
      await pickFloor(tester, 2);
      expect(
        find.byKey(const ValueKey('floor-plan-KRH-CSP-2')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('proposed-path-KRH-CSP-2')),
        findsNothing,
      );
    },
  );

  testWidgets(
    'the outdoor route ends at the entrance the indoor route starts at',
    (tester) async {
      final floorPlans = _DemoFloorPlans(
        repository.preparedFloorPlan!.floorPlan,
      );
      final locations = MockLocationRepository();
      double indoorMeters(String nodeId) =>
          PathFinder(repository.nodes)
              .findShortestPath(nodeId, route.endId)
              .totalDistance;
      final doors = [
        for (final node in repository.nodes.values)
          if (node.type == NodeType.entranceExit &&
              PathFinder(repository.nodes)
                  .findShortestPath(node.id, route.endId)
                  .found)
            node.id,
      ]..sort((a, b) => indoorMeters(a).compareTo(indoorMeters(b)));
      final bestOverall = entranceAt(doors.first);
      final closestOutside = entranceAt(doors.last, id: 'KRH-E2');
      final indoorSaving = indoorMeters(doors.last) - indoorMeters(doors.first);
      expect(indoorSaving, greaterThan(1));

      await tester.pumpWidget(
        MainApp(
          locationRepository: locations,
          roomRepository: FloorPlanRoomRepository(floorPlans),
          floorPlanRepository: floorPlans,
          pathPlanningRepository: repository,
          campusRepository: MockCampusRepository([closestOutside, bestOverall]),
          // The shorter walk outside loses to the longer walk inside.
          walkingRouteRepository: MockWalkingRouteRepository({
            closestOutside.point: 40,
            bestOverall.point: 40 + indoorSaving / 2,
          }),
        ),
      );
      await tester.pumpAndSettle();
      locations.emitLocation(outside);
      await tester.pumpAndSettle();
      await search(tester, roomName);

      final page = tester.element(find.byType(MapPage));
      final outdoor = page.read<OutdoorRouteCubit>().state;
      final indoor = page.read<PathPlanningCubit>().state;
      expect((outdoor as OutdoorRouteFound).best.entrance, bestOverall);
      expect((indoor as PathPlanningResult).result.nodeIds.first, doors.first);

      // Arriving keeps the same starting door.
      locations.emitLocation(
        userLocation(bestOverall.point.latitude, bestOverall.point.longitude),
      );
      await tester.pumpAndSettle();
      expect(page.read<OutdoorRouteCubit>().state, isA<OutdoorRouteIdle>());
      final arrived = page.read<PathPlanningCubit>().state;
      expect((arrived as PathPlanningResult).result.nodeIds.first, doors.first);
    },
  );

  testWidgets(
    'when the walking-route service fails, starts at the straight-line '
    'closest entrance',
    (tester) async {
      final floorPlans = _DemoFloorPlans(
        repository.preparedFloorPlan!.floorPlan,
      );
      final locations = MockLocationRepository();
      final entrance = entranceAt(route.startId);
      // A far-off entrance the user is clearly not closest to.
      final faraway = BuildingEntrance(
        id: 'KRH-E9',
        name: 'Far entrance',
        buildingCode: 'KRH',
        floor: 1,
        point: LatLng(outside.point.latitude + 0.01, outside.point.longitude),
      );
      await tester.pumpWidget(
        MainApp(
          locationRepository: locations,
          roomRepository: FloorPlanRoomRepository(floorPlans),
          floorPlanRepository: floorPlans,
          pathPlanningRepository: repository,
          campusRepository: MockCampusRepository([faraway, entrance]),
          // No distances: every walking-route request fails.
          walkingRouteRepository: MockWalkingRouteRepository(),
        ),
      );
      await tester.pumpAndSettle();
      locations.emitLocation(outside);
      await tester.pumpAndSettle();

      await search(tester, roomName);
      final state = tester
          .element(find.byType(MapPage))
          .read<PathPlanningCubit>()
          .state;
      expect(state, isA<PathPlanningResult>());
      final result = (state as PathPlanningResult).result;
      expect(result.nodeIds.first, route.startId);
      expect(result.nodeIds.last, route.endId);
    },
  );

  testWidgets('a search replaced while its route loads draws no path', (
    tester,
  ) async {
    final floorPlans = _DemoFloorPlans(repository.preparedFloorPlan!.floorPlan);
    final locations = MockLocationRepository();
    final entrance = entranceAt(route.startId);
    final walkingRoutes = MockWalkingRouteRepository()
      ..gate = Completer<void>();
    await tester.pumpWidget(
      MainApp(
        locationRepository: locations,
        roomRepository: FloorPlanRoomRepository(floorPlans),
        floorPlanRepository: floorPlans,
        pathPlanningRepository: repository,
        campusRepository: MockCampusRepository([entrance]),
        walkingRouteRepository: walkingRoutes,
      ),
    );
    await tester.pumpAndSettle();
    locations.emitLocation(outside);
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(SearchBar), roomName);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    await tester.pump();
    expect(walkingRoutes.requests, hasLength(1));

    await tester.enterText(find.byType(SearchBar), 'not a room');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    walkingRoutes.gate!.complete();
    // Past how long a search waits for its outdoor route.
    await tester.pump(const Duration(seconds: 11));

    final cubit = tester
        .element(find.byType(MapPage))
        .read<PathPlanningCubit>();
    expect(cubit.state, isA<PathPlanningIdle>());
    expect(
      find.text(
        'Your location is needed to find the closest entrance to start from.',
      ),
      findsNothing,
    );
  });

  testWidgets('without a location, a search draws no path and says why', (
    tester,
  ) async {
    final floorPlans = _DemoFloorPlans(repository.preparedFloorPlan!.floorPlan);
    await tester.pumpWidget(
      MainApp(
        locationRepository: MockLocationRepository(),
        roomRepository: FloorPlanRoomRepository(floorPlans),
        floorPlanRepository: floorPlans,
        pathPlanningRepository: repository,
        campusRepository: MockCampusRepository([entranceAt(route.startId)]),
        walkingRouteRepository: MockWalkingRouteRepository(),
      ),
    );
    await tester.pumpAndSettle();

    await search(tester, roomName);
    final cubit = tester
        .element(find.byType(MapPage))
        .read<PathPlanningCubit>();
    expect(cubit.state, isA<PathPlanningIdle>());
    expect(
      find.text(
        'Your location is needed to find the closest entrance to start from.',
      ),
      findsOneWidget,
    );
  });

  testWidgets(
    'choosing "Outside" in the starting prompt starts at the closest entrance',
    (tester) async {
      final floorPlans = _DemoFloorPlans(
        repository.preparedFloorPlan!.floorPlan,
      );
      final locations = MockLocationRepository();
      final entrance = entranceAt(route.startId);
      await tester.pumpWidget(
        MainApp(
          locationRepository: locations,
          roomRepository: FloorPlanRoomRepository(floorPlans),
          floorPlanRepository: floorPlans,
          pathPlanningRepository: repository,
          campusRepository: MockCampusRepository([entrance]),
          walkingRouteRepository: MockWalkingRouteRepository({
            entrance.point: 40,
          }),
        ),
      );
      await tester.pumpAndSettle();
      // GPS places the user inside the building.
      final roomCenter = repository.nodes[route.endId]!.location;
      locations.emitLocation(
        userLocation(roomCenter.latitude, roomCenter.longitude),
      );
      await tester.pumpAndSettle();

      await search(tester, roomName);
      expect(find.text('Where are you starting from?'), findsOneWidget);
      await tester.tap(find.text('Outside, but GPS is just buggy'));
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();

      final state = tester
          .element(find.byType(MapPage))
          .read<PathPlanningCubit>()
          .state;
      expect(state, isA<PathPlanningResult>());
      final result = (state as PathPlanningResult).result;
      expect(result.nodeIds.first, route.startId);
      expect(result.nodeIds.last, route.endId);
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
