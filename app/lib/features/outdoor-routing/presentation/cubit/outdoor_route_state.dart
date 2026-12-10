import 'package:equatable/equatable.dart';
import 'package:latlong2/latlong.dart';
import 'package:wwu_maps_app/features/campus/domain/models/campus_building.dart';
import 'package:wwu_maps_app/features/outdoor-routing/domain/models/walking_route.dart';

/// The shortest walking route to a building, and which entrance it ends at.
class EntranceRoute extends Equatable {
  const EntranceRoute({required this.entrance, required this.route});

  final BuildingEntrance entrance;
  final WalkingRoute route;

  @override
  List<Object?> get props => [entrance, route];
}

/// Every state carries the known [entrances] so they can always be drawn.
sealed class OutdoorRouteState extends Equatable {
  const OutdoorRouteState(this.entrances);

  final List<BuildingEntrance> entrances;

  @override
  List<Object?> get props => [entrances];
}

/// No position to route from yet.
final class OutdoorRouteIdle extends OutdoorRouteState {
  const OutdoorRouteIdle([super.entrances = const []]);
}

/// Asking the routing service for routes from [origin].
final class OutdoorRouteLoading extends OutdoorRouteState {
  const OutdoorRouteLoading(super.entrances, this.origin);

  final LatLng origin;

  @override
  List<Object?> get props => [entrances, origin];
}

/// [best] is the shortest of the routes from [origin] to each entrance.
final class OutdoorRouteFound extends OutdoorRouteState {
  const OutdoorRouteFound(
    super.entrances,
    this.origin,
    this.best, {
    this.routes = const [],
  });

  final LatLng origin;
  final EntranceRoute best;

  /// Every reachable route considered for this origin.
  final List<EntranceRoute> routes;

  @override
  List<Object?> get props => [entrances, origin, best, routes];
}

/// No entrance could be reached from [origin].
final class OutdoorRouteFailure extends OutdoorRouteState {
  const OutdoorRouteFailure(super.entrances, this.origin, this.message);

  final LatLng origin;
  final String message;

  @override
  List<Object?> get props => [entrances, origin, message];
}
