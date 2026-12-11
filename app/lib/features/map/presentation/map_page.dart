import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wwu_maps_app/features/campus/domain/models/campus_building.dart';
import 'package:wwu_maps_app/features/location/domain/models/user_location.dart';
import 'package:wwu_maps_app/features/location/presentation/cubit/location_cubit.dart';
import 'package:wwu_maps_app/features/location/presentation/cubit/location_state.dart';
import 'package:wwu_maps_app/features/location/presentation/debug_config.dart';
import 'package:wwu_maps_app/features/location/presentation/location_debug_controls.dart';
import 'package:wwu_maps_app/features/location/presentation/location_error_dialog.dart';
import 'package:wwu_maps_app/features/map/domain/floor_plan_repository.dart';
import 'package:wwu_maps_app/features/map/domain/models/floor_plan.dart';
import 'package:wwu_maps_app/features/map/presentation/floor_plan_layer.dart';
import 'package:wwu_maps_app/features/map/presentation/floor_selector.dart';
import 'package:wwu_maps_app/features/map/presentation/helpers/local_centroid_calculator.dart';
import 'package:wwu_maps_app/features/map/presentation/open_street_map_layer.dart';
import 'package:wwu_maps_app/features/map/presentation/outdoor_route_layers.dart';
import 'package:wwu_maps_app/features/map/presentation/proposed_path_layer.dart';
import 'package:wwu_maps_app/features/map/presentation/restrooms_chip.dart';
import 'package:wwu_maps_app/features/map/presentation/starting_location_dialog.dart';
import 'package:wwu_maps_app/features/map/presentation/user_location_layers.dart';
import 'package:wwu_maps_app/features/outdoor-routing/domain/building_polygon_geometry.dart';
import 'package:wwu_maps_app/features/outdoor-routing/presentation/cubit/outdoor_route_cubit.dart';
import 'package:wwu_maps_app/features/outdoor-routing/presentation/cubit/outdoor_route_state.dart';
import 'package:wwu_maps_app/features/outdoor-routing/presentation/outdoor_route_summary.dart';
import 'package:wwu_maps_app/features/path-planning/domain/models/graph_node.dart';
import 'package:wwu_maps_app/features/path-planning/domain/models/node_type.dart';
import 'package:wwu_maps_app/features/path-planning/domain/path_finder.dart';
import 'package:wwu_maps_app/features/path-planning/presentation/cubit/path_planning_cubit.dart';
import 'package:wwu_maps_app/features/path-planning/presentation/cubit/path_planning_state.dart';
import 'package:wwu_maps_app/features/search/domain/models/room_location.dart';
import 'package:wwu_maps_app/features/search/domain/models/room_query.dart';
import 'package:wwu_maps_app/features/search/domain/room_repository.dart';
import 'package:wwu_maps_app/features/search/presentation/cubit/search_cubit.dart';
import 'package:wwu_maps_app/features/search/presentation/cubit/search_state.dart';
import 'package:wwu_maps_app/features/search/presentation/room_search_bar.dart';

/// Isolate base-map loading/rendering without changing normal app behavior.
const _osmOnly = kDebugMode && bool.fromEnvironment('MAP_OSM_ONLY');

class MapPage extends StatefulWidget {
  const MapPage({
    this.showDebugControls = enableLocationOverrideControls,
    super.key,
  });

  /// Whether to show the developer location-override controls. Defaults to
  /// debug builds only.
  final bool showDebugControls;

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

  /// Whether the next map tap sets the debug location.
  bool _pickingLocation = false;

  /// The loaded floor plan, or the previous plan while another floor loads.
  FloorPlan? _floorPlan;

  /// The room the user last searched for, highlighted on its floor.
  RoomLocation? _searchedRoom;

  /// Whether outdoor navigation is still active for [_searchedRoom].
  bool _outdoorNavigationActive = false;

  /// Whether the user has explicitly selected an indoor starting location.
  bool _indoorStartChoiceMade = false;

  /// Whether the restrooms on the floor being viewed are highlighted.
  bool _showRestrooms = false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadLevels());
    unawaited(_loadFloorPlan(_level));
    // In case a location arrived before this page subscribed to updates.
    _routeFrom(context.read<LocationCubit>().state);
  }

  /// Recalculates the outdoor route whenever the (real or debug) position
  /// changes, while a room navigation request is active.
  void _routeFrom(LocationState state) {
    if (!_outdoorNavigationActive || _searchedRoom == null) {
      return;
    }
    if (state case LocationTracking(:final location)) {
      final room = _searchedRoom!;
      final buildingCode = room.building.split('-').first;
      unawaited(
        context.read<OutdoorRouteCubit>().routeFrom(
          location.point,
          buildingOutline: _floorPlan?.outline,
          buildingCode: buildingCode,
        ),
      );
    }
  }

  void _checkEntranceArrival(UserLocation location) {
    if (!_outdoorNavigationActive ||
        _indoorStartChoiceMade ||
        _searchedRoom == null) {
      return;
    }

    final outdoor = context.read<OutdoorRouteCubit>().state;
    if (outdoor is! OutdoorRouteFound) {
      return;
    }

    const distance = Distance();
    final meters = distance.as(
      LengthUnit.Meter,
      location.point,
      outdoor.best.entrance.point,
    );
    final threshold = math.max(15.0, location.accuracyMeters * 2.0);
    if (meters <= threshold) {
      _outdoorNavigationActive = false;
      context.read<OutdoorRouteCubit>().clear();
      _selectBestIndoorEntrance(outdoor);
    }
  }

  void _onLocationChanged(LocationState state) {
    _centerOnUserOnce(state);
    if (state case LocationTracking(:final location)) {
      _checkEntranceArrival(location);
    }
    _routeFrom(state);
    // Bring a hand-picked location into view, e.g. one typed in far away.
    if (state case LocationTracking(:final location)
        when location.isOverride && _mapReady) {
      if (!_mapController.camera.visibleBounds.contains(location.point)) {
        _moveTo(location);
      }
    }
  }

  void _onMapTap(TapPosition _, LatLng point) {
    if (!_pickingLocation) {
      return;
    }
    setState(() => _pickingLocation = false);
    context.read<LocationCubit>().overrideLocation(point);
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
      _routeFrom(context.read<LocationCubit>().state);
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
  /// Turns the restroom highlight off, so only the searched room stands out.
  void _showRoom(RoomLocation room) {
    setState(() {
      _searchedRoom = room;
      _showRestrooms = false;
    });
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

  String? _nearestNavigationRoom(UserLocation location, FloorPlan plan) {
    final pathPlanning = context.read<PathPlanningCubit>();
    String? nearest;
    var nearestDistance = double.infinity;
    for (final unit in plan.units) {
      if (!unit.type.isRoom || unit.name == null) {
        continue;
      }
      final roomNumber = unit.name!;
      if (pathPlanning.nodeIdForRoom(
            building: plan.building,
            floorLevel: plan.level,
            roomName: roomNumber,
          ) ==
          null) {
        continue;
      }
      if (unit.outline.isEmpty) {
        continue;
      }
      final roomPoint = LocalCentroidCalculator.centroid(unit.outline);
      final latitudeDistance = roomPoint.latitude - location.point.latitude;
      final longitudeDistance = roomPoint.longitude - location.point.longitude;
      final distance =
          latitudeDistance * latitudeDistance +
          longitudeDistance * longitudeDistance;
      if (distance < nearestDistance) {
        nearestDistance = distance;
        nearest = roomNumber;
      }
    }
    return nearest;
  }

  /// How long a search waits for an outdoor route before giving up.
  static const _outdoorRouteWait = Duration(seconds: 10);

  /// Requests an outdoor route to the searched building and returns the
  /// entrance it ends at. Null without a location or a route.
  Future<BuildingEntrance?> _closestOutdoorEntrance() async {
    final location = context.read<LocationCubit>().state;
    if (location is! LocationTracking) {
      return null;
    }
    final OutdoorRouteState state;
    try {
      // Listen before requesting, so the result can't be missed.
      final settled = context
          .read<OutdoorRouteCubit>()
          .stream
          .firstWhere(
            (next) => next is OutdoorRouteFound || next is OutdoorRouteFailure,
          )
          .timeout(_outdoorRouteWait);
      _routeFrom(location);
      state = await settled;
    } on TimeoutException {
      return null;
    } on StateError {
      // The cubit closed before a route arrived.
      return null;
    }
    return switch (state) {
      OutdoorRouteFound(:final best) => best.entrance,
      // The walking-route service failed but the user's position is known:
      // use the entrance closest in a straight line instead.
      OutdoorRouteFailure(:final origin, :final entrances) =>
        _straightLineClosest(origin, entrances),
      _ => null,
    };
  }

  static BuildingEntrance? _straightLineClosest(
    LatLng origin,
    List<BuildingEntrance> entrances,
  ) {
    const distance = Distance();
    BuildingEntrance? closest;
    var closestMeters = double.infinity;
    for (final entrance in entrances) {
      final meters = distance(origin, entrance.point);
      if (meters < closestMeters) {
        closestMeters = meters;
        closest = entrance;
      }
    }
    return closest;
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _startNavigation(RoomLocation room) async {
    final pathPlanning = context.read<PathPlanningCubit>();
    pathPlanning.clear();
    context.read<OutdoorRouteCubit>().clear();

    _indoorStartChoiceMade = false;
    _outdoorNavigationActive = false;

    String? startId;
    // Everyone starts outside unless they pick a starting room below.
    var startsOutside = true;
    final locationState = context.read<LocationCubit>().state;
    // Keep the starting floor while highlighting switches to the destination.
    final plan = _floorPlan;
    _showRoom(room);
    if (plan != null && locationState is LocationTracking) {
      final location = locationState.location;
      if (BuildingPolygonGeometry.withinDistance(
        location.point,
        plan.outline,
        location.accuracyMeters,
      )) {
        final choice = await showDialog<StartingLocationChoice>(
          context: context,
          barrierDismissible: false,
          builder: (_) => StartingLocationDialog(
            roomRepository: context.read<RoomRepository>(),
            nearestRoom: _nearestNavigationRoom(location, plan),
          ),
        );
        if (!mounted || choice == null) {
          return;
        }
        if (choice is RoomStartingLocation) {
          _indoorStartChoiceMade = true;
          startsOutside = false;
          final startRoom = await context.read<RoomRepository>().findRoom(
            RoomQuery(roomNumber: choice.roomNumber),
          );
          if (!mounted) {
            return;
          }
          final roomNodeId = startRoom == null
              ? null
              : pathPlanning.nodeIdForRoom(
                  building: startRoom.building,
                  floorLevel: startRoom.level,
                  roomName: startRoom.name,
                );
          startId = roomNodeId == null
              ? null
              : pathPlanning.hallwayNodeIdForRoom(roomNodeId);
          pathPlanning.setStartNodeId(startId);
        }
      }
    }

    if (startsOutside) {
      // Start indoors where the outdoor route ends: the entrance closest to
      // the user.
      _outdoorNavigationActive = true;
      final entrance = await _closestOutdoorEntrance();
      // Stop if the search was cleared or replaced during the wait.
      if (!mounted || !identical(_searchedRoom, room)) {
        return;
      }
      if (entrance == null) {
        _showMessage(
          'Your location is needed to find the closest entrance to start from.',
        );
        return;
      }
      startId = pathPlanning.nearestEntranceNodeId(
        entrance.point,
        floorLevel: entrance.floor,
      );
      pathPlanning.setStartNodeId(startId);
    }

    final endId = pathPlanning.nodeIdForRoom(
      building: room.building,
      floorLevel: room.level,
      roomName: room.name,
    );

    if (_indoorStartChoiceMade) {
      if (startId != null && endId != null) {
        pathPlanning.showShortestPath(startId, endId);
      } else {
        pathPlanning.showShortestPath(
          startId ?? '',
          endId ?? '$room.building:${room.level}:${room.name}',
        );
      }
    } else if (endId != null) {
      // Fall back to the closest entrance if no candidate below works out.
      if (startId != null) {
        pathPlanning.showShortestPath(startId, endId);
      }
      // Prefer the entrance with the shortest outdoor and indoor total. The
      // combined route listener keeps this current as the user moves.
      final outdoor = context.read<OutdoorRouteCubit>().state;
      if (outdoor is OutdoorRouteFound) {
        _selectCombinedRoute(outdoor);
      }
    } else {
      pathPlanning.showShortestPath(startId ?? '', '');
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'No route is available from this starting point to this room.',
          ),
        ),
      );
      return;
    }

    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    if (pathPlanning.state is PathPlanningNotFound) {
      _showMessage(
        'No route is available from this starting point to this room.',
      );
    }
  }

  void _selectCombinedRoute(OutdoorRouteFound outdoor) {
    if (!_outdoorNavigationActive ||
        _indoorStartChoiceMade ||
        _searchedRoom == null) {
      return;
    }
    _updateIndoorRouteFromOutdoor(outdoor);
  }

  void _selectBestIndoorEntrance(OutdoorRouteFound outdoor) {
    if (_searchedRoom == null) {
      return;
    }
    _updateIndoorRouteFromOutdoor(outdoor);
  }

  void _updateIndoorRouteFromOutdoor(OutdoorRouteFound outdoor) {
    if (_searchedRoom == null) {
      return;
    }

    final room = _searchedRoom!;
    final pathPlanning = context.read<PathPlanningCubit>();
    final endId = pathPlanning.nodeIdForRoom(
      building: room.building,
      floorLevel: room.level,
      roomName: room.name,
    );
    if (endId == null) {
      return;
    }

    final pathFinder = PathFinder(pathPlanning.nodes);
    String? bestStartId;
    var bestTotal = double.infinity;

    for (final candidate
        in outdoor.routes.isEmpty ? [outdoor.best] : outdoor.routes) {
      final entrance = candidate.entrance;
      GraphNode? indoorEntrance;
      var nearestMeters = double.infinity;
      const geodesic = Distance();

      for (final node in pathPlanning.nodes.values) {
        if (node.type != NodeType.entranceExit ||
            node.buildingName != room.building ||
            node.floorLevel != entrance.floor) {
          continue;
        }
        final meters = geodesic.as(
          LengthUnit.Meter,
          entrance.point,
          node.location,
        );
        if (meters < nearestMeters) {
          nearestMeters = meters;
          indoorEntrance = node;
        }
      }

      if (indoorEntrance == null) {
        continue;
      }

      final indoor = pathFinder.findShortestPath(indoorEntrance.id, endId);
      if (!indoor.found) {
        continue;
      }

      final total = candidate.route.distanceMeters + indoor.totalDistance;
      if (total < bestTotal) {
        bestTotal = total;
        bestStartId = indoorEntrance.id;
      }
    }

    if (bestStartId == null) {
      return;
    }

    // A changed outdoor route can select a different entrance, so replace the
    // indoor start and recompute the path for every new route result.
    pathPlanning.setStartNodeId(bestStartId);
    pathPlanning.showShortestPath(bestStartId, endId);
  }

  @override
  Widget build(BuildContext context) {
    return BlocListener<SearchCubit, SearchState>(
      listener: (context, searchState) {
        switch (searchState) {
          case SearchSubmitted(:final room):
            unawaited(_startNavigation(room));
          case SearchRoomNotFound() || SearchIdle():
            _outdoorNavigationActive = false;
            _indoorStartChoiceMade = false;
            setState(() => _searchedRoom = null);
            ScaffoldMessenger.of(context).hideCurrentSnackBar();
            context.read<OutdoorRouteCubit>().clear();
            context.read<PathPlanningCubit>().clear();
        }
      },
      child: BlocListener<OutdoorRouteCubit, OutdoorRouteState>(
        listener: (context, outdoorState) {
          if (outdoorState is OutdoorRouteFound) {
            _selectCombinedRoute(outdoorState);
          }
        },
        child: BlocConsumer<LocationCubit, LocationState>(
          listener: (context, state) => _onLocationChanged(state),
          builder: (context, state) {
            final plan = _floorPlan;
            final pathState = context.watch<PathPlanningCubit>().state;
            final path = switch (pathState) {
              PathPlanningResult(:final result) => result,
              _ => null,
            };
            final outdoorRoute = context.watch<OutdoorRouteCubit>().state;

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
                          onTap: _onMapTap,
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
                              highlightRestrooms: _showRestrooms,
                            ),
                            ProposedPathLayer(
                              building: plan.building,
                              floorLevel: plan.level,
                              nodes: context.read<PathPlanningCubit>().nodes,
                              path: path,
                            ),
                          ],
                          if (!_osmOnly)
                            ...outdoorRouteLayers(
                              outdoorRoute,
                              buildingOutline: _floorPlan?.outline,
                            ),
                          if (!_osmOnly && state is LocationTracking)
                            ...userLocationLayers(state.location),
                        ],
                      ),
                      if (!_osmOnly) _topControls(),
                      if (!_osmOnly)
                        const Align(
                          alignment: Alignment.bottomCenter,
                          child: SafeArea(
                            child: Padding(
                              padding: EdgeInsets.fromLTRB(16, 16, 88, 16),
                              child: OutdoorRouteSummary(),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                // Above the Scaffold so the scrim also covers the app bar.
                if (!_osmOnly && state is LocationUnavailable)
                  LocationErrorDialog(failure: state.failure),
                // Above the error dialog so a location can still be faked when
                // GPS is unavailable (e.g. on an emulator or desktop).
                if (!_osmOnly && widget.showDebugControls) ...[
                  if (_pickingLocation)
                    Align(
                      alignment: Alignment.topCenter,
                      child: SafeArea(
                        child: Padding(
                          padding: const EdgeInsets.only(top: 88),
                          child: PickLocationBanner(
                            onCancel: () =>
                                setState(() => _pickingLocation = false),
                          ),
                        ),
                      ),
                    ),
                  Align(
                    alignment: Alignment.bottomRight,
                    child: SafeArea(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: LocationDebugControls(
                          onPickOnMap: () =>
                              setState(() => _pickingLocation = true),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            );
          },
        ),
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
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  RestroomsChip(
                    selected: _showRestrooms,
                    onChanged: (value) =>
                        setState(() => _showRestrooms = value),
                  ),
                  const Spacer(),
                  if (_levels.isNotEmpty)
                    FloorSelector(
                      levels: _levels,
                      selected: _level,
                      onSelected: _selectFloor,
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
