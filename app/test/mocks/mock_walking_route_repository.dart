import 'dart:async';

import 'package:latlong2/latlong.dart';
import 'package:wwu_maps_app/features/outdoor-routing/domain/models/walking_route.dart';
import 'package:wwu_maps_app/features/outdoor-routing/domain/walking_route_repository.dart';

/// A [WalkingRouteRepository] that records requests and answers from
/// [distances], keyed by destination. Missing destinations fail.
class MockWalkingRouteRepository implements WalkingRouteRepository {
  MockWalkingRouteRepository([Map<LatLng, double>? distances])
    : distances = distances ?? {};

  final Map<LatLng, double> distances;
  final requests = <(LatLng, LatLng)>[];

  /// When set, every request waits for this before answering.
  Completer<void>? gate;

  @override
  Future<WalkingRoute> route(LatLng from, LatLng to) async {
    requests.add((from, to));
    await gate?.future;
    final distance = distances[to];
    if (distance == null) {
      throw const WalkingRouteException('NoRoute');
    }
    return WalkingRoute(
      points: [from, to],
      distanceMeters: distance,
      durationSeconds: distance / 1.4,
    );
  }
}
