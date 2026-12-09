import 'package:equatable/equatable.dart';
import 'package:latlong2/latlong.dart';

/// A walking route between two points, as returned by the routing service.
class WalkingRoute extends Equatable {
  const WalkingRoute({
    required this.points,
    required this.distanceMeters,
    required this.durationSeconds,
  });

  /// The route's polyline, from start to end.
  final List<LatLng> points;
  final double distanceMeters;
  final double durationSeconds;

  @override
  List<Object?> get props => [points, distanceMeters, durationSeconds];
}

/// Thrown when the routing service cannot produce a route.
class WalkingRouteException implements Exception {
  const WalkingRouteException(this.message);

  final String message;

  @override
  String toString() => 'WalkingRouteException: $message';
}
