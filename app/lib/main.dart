import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:wwu_maps_app/features/campus/data/asset_campus_repository.dart';
import 'package:wwu_maps_app/features/campus/domain/campus_repository.dart';
import 'package:wwu_maps_app/features/location/data/geolocator_location_repository.dart';
import 'package:wwu_maps_app/features/location/domain/location_repository.dart';
import 'package:wwu_maps_app/features/location/presentation/cubit/location_cubit.dart';
import 'package:wwu_maps_app/features/map/data/asset_floor_plan_repository.dart';
import 'package:wwu_maps_app/features/map/domain/floor_plan_repository.dart';
import 'package:wwu_maps_app/features/map/domain/models/floor_unit.dart';
import 'package:wwu_maps_app/features/map/presentation/map_page.dart';
import 'package:wwu_maps_app/features/outdoor-routing/data/osrm_walking_route_repository.dart';
import 'package:wwu_maps_app/features/outdoor-routing/domain/walking_route_repository.dart';
import 'package:wwu_maps_app/features/outdoor-routing/presentation/cubit/outdoor_route_cubit.dart';
import 'package:wwu_maps_app/features/path-planning/data/predefined_path_planning_repository.dart';
import 'package:wwu_maps_app/features/path-planning/domain/path_planning_repository.dart';
import 'package:wwu_maps_app/features/path-planning/presentation/cubit/path_planning_cubit.dart';
import 'package:wwu_maps_app/features/path-planning/presentation/demo_route.dart';
import 'package:wwu_maps_app/features/search/data/floor_plan_room_repository.dart';
import 'package:wwu_maps_app/features/search/domain/room_repository.dart';
import 'package:wwu_maps_app/features/search/presentation/cubit/search_cubit.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  const floorPlanRepository = AssetFloorPlanRepository();
  final pathPlanningRepository =
      await PredefinedPathPlanningRepository.loadBuilding();
  final initialRoute = chooseDemoRoute(
    pathPlanningRepository.nodes,
    roomIds: {
      for (final floor in pathPlanningRepository.preparedFloorPlans)
        for (final entry in floor.spaces.entries)
          if (entry.value.unit.type == UnitType.room &&
              entry.value.unit.name != null)
            entry.key,
    },
  );
  runApp(
    MainApp(
      locationRepository: const GeolocatorLocationRepository(),
      roomRepository: FloorPlanRoomRepository(floorPlanRepository),
      floorPlanRepository: floorPlanRepository,
      pathPlanningRepository: pathPlanningRepository,
      initialRoute: initialRoute,
      campusRepository: AssetCampusRepository(),
      walkingRouteRepository: OsrmWalkingRouteRepository(client: http.Client()),
    ),
  );
}

class MainApp extends StatelessWidget {
  const MainApp({
    required this.locationRepository,
    required this.roomRepository,
    required this.floorPlanRepository,
    required this.pathPlanningRepository,
    this.initialRoute,
    this.campusRepository,
    this.walkingRouteRepository,
    super.key,
  });

  final LocationRepository locationRepository;
  final RoomRepository roomRepository;
  final FloorPlanRepository floorPlanRepository;
  final PathPlanningRepository pathPlanningRepository;
  final DemoRoute? initialRoute;
  final CampusRepository? campusRepository;
  final WalkingRouteRepository? walkingRouteRepository;

  @override
  Widget build(BuildContext context) {
    final route = initialRoute ?? chooseDemoRoute(pathPlanningRepository.nodes);
    final campusRepository = this.campusRepository ?? AssetCampusRepository();
    final walkingRouteRepository =
        this.walkingRouteRepository ??
        OsrmWalkingRouteRepository(client: http.Client());

    return MultiRepositoryProvider(
      providers: [
        RepositoryProvider.value(value: locationRepository),
        RepositoryProvider.value(value: roomRepository),
        RepositoryProvider.value(value: floorPlanRepository),
        RepositoryProvider<PathPlanningRepository>.value(
          value: pathPlanningRepository,
        ),
        RepositoryProvider.value(value: campusRepository),
        RepositoryProvider.value(value: walkingRouteRepository),
      ],
      child: BlocProvider(
        create: (context) =>
            LocationCubit(context.read<LocationRepository>())..start(),
        child: MaterialApp(
          title: 'WWU Maps',
          theme: ThemeData(
            colorScheme: .fromSeed(
              seedColor: Colors.black,
              dynamicSchemeVariant: .monochrome,
            ),
            searchBarTheme: const SearchBarThemeData(
              backgroundColor: WidgetStatePropertyAll(Colors.white),
            ),
          ),
          // Only the map screen searches, so the cubit lives around it.
          home: MultiBlocProvider(
            providers: [
              BlocProvider(
                create: (context) =>
                    SearchCubit(context.read<RoomRepository>()),
              ),
              BlocProvider(
                create: (context) {
                  final cubit = PathPlanningCubit(
                    context.read<PathPlanningRepository>(),
                    startNodeId: route?.startId,
                  );
                  if (route != null) {
                    cubit.showShortestPath(route.startId, route.endId);
                  }
                  return cubit;
                },
              ),
              BlocProvider(
                create: (context) {
                  final cubit = OutdoorRouteCubit(
                    context.read<CampusRepository>(),
                    context.read<WalkingRouteRepository>(),
                  );
                  unawaited(cubit.loadEntrances());
                  return cubit;
                },
              ),
            ],
            child: const MapPage(),
          ),
        ),
      ),
    );
  }
}
