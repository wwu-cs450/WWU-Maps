import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:latlong2/latlong.dart';
import 'package:wwu_maps_app/features/campus/domain/campus_repository.dart';
import 'package:wwu_maps_app/features/campus/domain/models/campus_building.dart';
import 'package:wwu_maps_app/features/outdoor-routing/domain/building_polygon_geometry.dart';
import 'package:wwu_maps_app/features/outdoor-routing/domain/models/walking_route.dart';
import 'package:wwu_maps_app/features/outdoor-routing/domain/walking_route_repository.dart';
import 'package:wwu_maps_app/features/outdoor-routing/presentation/cubit/outdoor_route_state.dart';

/// Finds the shortest outdoor walking route from the user to any campus
/// building entrance.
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

  /// Routes from [origin] to every entrance and keeps the shortest route.
  ///
  /// If [buildingOutline] is supplied and [origin] is inside or on it, the
  /// effective origin is moved to the nearest position outside the building.
  Future<void> routeFrom(LatLng origin, {List<LatLng>? buildingOutline}) async {
    final generation = ++_generation;
    final entrances = await _loadEntrances();
    if (_isStale(generation)) {
      return;
    }

    final effectiveOrigin = buildingOutline == null
        ? origin
        : BuildingPolygonGeometry.nearestOutsidePoint(origin, buildingOutline);

    emit(OutdoorRouteLoading(entrances, effectiveOrigin));

    final results = await Future.wait([
      for (final entrance in entrances) _tryRoute(effectiveOrigin, entrance),
    ]);
    if (_isStale(generation)) {
      return;
    }

    EntranceRoute? best;
    for (final result in results) {
      if (result != null &&
          (best == null ||
              result.route.distanceMeters < best.route.distanceMeters)) {
        best = result;
      }
    }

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
