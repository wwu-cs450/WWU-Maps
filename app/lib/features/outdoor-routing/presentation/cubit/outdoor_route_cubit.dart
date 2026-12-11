import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:latlong2/latlong.dart';
import 'package:wwu_maps_app/features/campus/domain/campus_repository.dart';
import 'package:wwu_maps_app/features/campus/domain/models/campus_building.dart';
import 'package:wwu_maps_app/features/outdoor-routing/domain/building_polygon_geometry.dart';
import 'package:wwu_maps_app/features/outdoor-routing/domain/models/walking_route.dart';
import 'package:wwu_maps_app/features/outdoor-routing/domain/walking_route_repository.dart';
import 'package:wwu_maps_app/features/outdoor-routing/presentation/cubit/outdoor_route_state.dart';

/// Chooses the building entrance to walk to, and finds the route to it.
class OutdoorRouteCubit extends Cubit<OutdoorRouteState> {
  OutdoorRouteCubit(this._campus, this._routes)
    : super(const OutdoorRouteIdle());

  final CampusRepository _campus;
  final WalkingRouteRepository _routes;

  Future<List<BuildingEntrance>>? _entrances;

  /// Incremented for every [routeFrom] call so late responses for an older
  /// position are dropped.
  int _generation = 0;

  Future<List<BuildingEntrance>> _loadEntrances() =>
      _entrances ??= _campus.entrances();

  /// Loads the entrances so they can be drawn before any route exists.
  Future<void> loadEntrances() async {
    final entrances = await _loadEntrances();
    if (!isClosed && state is OutdoorRouteIdle) {
      emit(OutdoorRouteIdle(entrances));
    }
  }

  /// Stops active outdoor navigation and invalidates pending routing results.
  void clear() {
    ++_generation;
    if (!isClosed) {
      emit(OutdoorRouteIdle(state.entrances));
    }
  }

  /// Routes from [origin] to every entrance and keeps the best route.
  ///
  /// If [buildingOutline] is supplied and [origin] is inside or on it, the
  /// effective origin is moved to the nearest position outside the building.
  /// Supplying [buildingCode] limits candidates to entrances of that building.
  ///
  /// The best route has the shortest outdoor walk plus [indoorMeters], the
  /// distance from an entrance to the destination, or null if it can't be
  /// reached from there. Without any indoor distance, only the outdoor walk
  /// counts.
  Future<void> routeFrom(
    LatLng origin, {
    List<LatLng>? buildingOutline,
    String? buildingCode,
    double? Function(BuildingEntrance entrance)? indoorMeters,
  }) async {
    final generation = ++_generation;
    final loadedEntrances = await _loadEntrances();
    if (_isStale(generation)) {
      return;
    }

    final entrances = buildingCode == null
        ? loadedEntrances
        : loadedEntrances
              .where((entrance) => entrance.buildingCode == buildingCode)
              .toList(growable: false);

    final effectiveOrigin = buildingOutline == null
        ? origin
        : BuildingPolygonGeometry.nearestOutsidePoint(origin, buildingOutline);

    emit(OutdoorRouteLoading(entrances, effectiveOrigin));

    if (entrances.isEmpty) {
      emit(
        OutdoorRouteFailure(
          entrances,
          effectiveOrigin,
          'No entrances are available for this building.',
        ),
      );
      return;
    }

    final results = await Future.wait([
      for (final entrance in entrances) _tryRoute(effectiveOrigin, entrance),
    ]);
    if (_isStale(generation)) {
      return;
    }

    final routes = results.whereType<EntranceRoute>();
    final best =
        _shortest(routes, (candidate) {
          final indoor = indoorMeters?.call(candidate.entrance);
          return indoor == null
              ? null
              : candidate.route.distanceMeters + indoor;
        }) ??
        _shortest(routes, (candidate) => candidate.route.distanceMeters);

    if (best == null) {
      emit(
        OutdoorRouteFailure(
          entrances,
          effectiveOrigin,
          'No walking route to any entrance was found.',
        ),
      );
    } else {
      emit(OutdoorRouteFound(entrances, effectiveOrigin, best));
    }
  }

  /// The route with the lowest [meters], ignoring routes where it is null.
  static EntranceRoute? _shortest(
    Iterable<EntranceRoute> routes,
    double? Function(EntranceRoute route) meters,
  ) {
    EntranceRoute? shortest;
    var shortestMeters = double.infinity;
    for (final route in routes) {
      final total = meters(route);
      if (total != null && total < shortestMeters) {
        shortestMeters = total;
        shortest = route;
      }
    }
    return shortest;
  }

  bool _isStale(int generation) => isClosed || generation != _generation;

  Future<EntranceRoute?> _tryRoute(
    LatLng origin,
    BuildingEntrance entrance,
  ) async {
    try {
      final route = await _routes.route(origin, entrance.point);
      return EntranceRoute(entrance: entrance, route: route);
    } on WalkingRouteException {
      // One unreachable entrance shouldn't stop the others from winning.
      return null;
    }
  }
}
