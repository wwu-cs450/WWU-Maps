import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wwu_maps_app/features/location/domain/models/user_location.dart';
import 'package:wwu_maps_app/features/location/presentation/cubit/location_cubit.dart';
import 'package:wwu_maps_app/features/location/presentation/cubit/location_state.dart';
import 'package:wwu_maps_app/features/location/presentation/location_error_dialog.dart';
import 'package:wwu_maps_app/features/map/domain/floor_plan_repository.dart';
import 'package:wwu_maps_app/features/map/domain/models/floor_plan.dart';
import 'package:wwu_maps_app/features/map/presentation/floor_plan_layer.dart';
import 'package:wwu_maps_app/features/map/presentation/floor_selector.dart';
import 'package:wwu_maps_app/features/map/presentation/open_street_map_layer.dart';
import 'package:wwu_maps_app/features/map/presentation/proposed_path_layer.dart';
import 'package:wwu_maps_app/features/map/presentation/user_location_layers.dart';
import 'package:wwu_maps_app/features/path-planning/presentation/cubit/path_planning_cubit.dart';
import 'package:wwu_maps_app/features/path-planning/presentation/cubit/path_planning_state.dart';
import 'package:wwu_maps_app/features/search/domain/models/room_location.dart';
import 'package:wwu_maps_app/features/search/presentation/cubit/search_cubit.dart';
import 'package:wwu_maps_app/features/search/presentation/cubit/search_state.dart';
import 'package:wwu_maps_app/features/search/presentation/room_search_bar.dart';

/// Isolate base-map loading/rendering without changing normal app behavior.
const _osmOnly = kDebugMode && bool.fromEnvironment('MAP_OSM_ONLY');

class MapPage extends StatefulWidget {
  const MapPage({super.key});

  @override
  State<MapPage> createState() => _MapPageState();
}

class _MapPageState extends State<MapPage> {
  /// Where the map starts before the first user location arrives.
  static const _campusCenter = LatLng(46.0466, -118.3888);
  static const _userZoom = 18.0;

  /// How far the map auto-zooms in on a searched room.
  static const _roomZoom = 20.0;

  final _mapController = MapController();
  bool _mapReady = false;
  bool _hasCenteredOnUser = false;

  /// The building being viewed. Fixed until the map knows more buildings.
  static const _building = 'KRH-CSP';

  /// The floors of [_building], lowest first, once loaded.
  List<int> _levels = const [];

  /// The floor being viewed.
  int _level = 3;

  /// The loaded floor plan, or the previous plan while another floor loads.
  FloorPlan? _floorPlan;

  /// The room the user last searched for, highlighted on its floor.
  RoomLocation? _searchedRoom;

  @override
  void initState() {
    super.initState();
    _level = context.read<PathPlanningCubit>().startNode?.floorLevel ?? _level;
    unawaited(_loadLevels());
    unawaited(_loadFloorPlan(_level));
  }

  Future<void> _loadLevels() async {
    final levels = await context.read<FloorPlanRepository>().levels(_building);
    if (mounted) {
      setState(() => _levels = levels);
    }
  }

  Future<void> _loadFloorPlan(int level) async {
    final plan = await context.read<FloorPlanRepository>().floorPlan(
      _building,
      level,
    );
    // Drop the plan if another floor was picked while it loaded.
    if (mounted && level == _level) {
      setState(() => _floorPlan = plan);
    }
  }

  void _selectFloor(int level) {
    setState(() => _level = level);
    unawaited(_loadFloorPlan(level));
  }

  @override
  void dispose() {
    _mapController.dispose();
    super.dispose();
  }

  void _moveTo(UserLocation location) {
    if (!_mapReady) {
      return;
    }
    _mapController.move(location.point, _userZoom);
  }

  /// Highlights [room], switching to its floor and moving the map to it.
  void _showRoom(RoomLocation room) {
    setState(() => _searchedRoom = room);
    if (room.building == _building && room.level != _level) {
      _selectFloor(room.level);
    }
    if (_mapReady) {
      _mapController.move(room.center, _roomZoom);
    }
  }

  /// The room to highlight on [plan], if the searched room is on it.
  String? _highlightedRoomOn(FloorPlan plan) => switch (_searchedRoom) {
    final room?
        when room.building == plan.building && room.level == plan.level =>
      room.name,
    _ => null,
  };

  /// Moves the map to the user's location the first time both the map and a
  /// location fix are available.
  void _centerOnUserOnce(LocationState state) {
    if (_hasCenteredOnUser || !_mapReady || state is! LocationTracking) {
      return;
    }
    _moveTo(state.location);
    _hasCenteredOnUser = true;
  }

  @override
  Widget build(BuildContext context) {
    return BlocListener<SearchCubit, SearchState>(
      listener: (context, searchState) {
        final pathPlanning = context.read<PathPlanningCubit>();
        switch (searchState) {
          case SearchSubmitted(:final room):
            _showRoom(room);
            pathPlanning.showRouteToRoom(
              building: room.building,
              floorLevel: room.level,
              roomName: room.name,
            );
            ScaffoldMessenger.of(context).hideCurrentSnackBar();
            if (pathPlanning.state is PathPlanningNotFound) {
              const message =
                  'No route is available from the demo starting point to this room.';
              ScaffoldMessenger.of(context)
                  .showSnackBar(SnackBar(content: Text(message)));
            }
          case SearchRoomNotFound() || SearchIdle():
            setState(() => _searchedRoom = null);
            ScaffoldMessenger.of(context).hideCurrentSnackBar();
            pathPlanning.clear();
        }
      },
      child: BlocConsumer<LocationCubit, LocationState>(
        listener: (context, state) => _centerOnUserOnce(state),
        builder: (context, state) {
          final plan = _floorPlan;
          final pathState = context.watch<PathPlanningCubit>().state;
          final path = switch (pathState) {
            PathPlanningResult(:final result) => result,
            _ => null,
          };

          return Stack(
            children: [
              Scaffold(
                resizeToAvoidBottomInset: false,
                body: Stack(
                  children: [
                    FlutterMap(
                      mapController: _mapController,
                      options: MapOptions(
                        initialCenter:
                            context
                                .read<PathPlanningCubit>()
                                .startNode
                                ?.location ??
                            _campusCenter,
                        initialZoom: 18,
                        onMapReady: () {
                          _mapReady = true;
                          _centerOnUserOnce(
                            context.read<LocationCubit>().state,
                          );
                        },
                      ),
                      children: [
                        OpenStreetMapLayer(),
                        if (!_osmOnly && plan != null) ...[
                          FloorPlanLayer(
                            plan: plan,
                            highlightedRoom: _highlightedRoomOn(plan),
                          ),
                          ProposedPathLayer(
                            building: plan.building,
                            floorLevel: plan.level,
                            nodes: context.read<PathPlanningCubit>().nodes,
                            path: path,
                          ),
                        ],
                        if (!_osmOnly && state is LocationTracking)
                          ...userLocationLayers(state.location),
                      ],
                    ),
                    if (!_osmOnly) _topControls(),
                  ],
                ),
              ),
              // Above the Scaffold so the scrim also covers the app bar.
              if (!_osmOnly && state is LocationUnavailable)
                LocationErrorDialog(failure: state.failure),
            ],
          );
        },
      ),
    );
  }

  Widget _topControls() {
    return Align(
      alignment: Alignment.topCenter,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              const RoomSearchBar(),
              if (_levels.isNotEmpty)
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: FloorSelector(
                    levels: _levels,
                    selected: _level,
                    onSelected: _selectFloor,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
