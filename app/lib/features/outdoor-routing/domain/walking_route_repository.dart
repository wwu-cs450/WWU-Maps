import 'package:latlong2/latlong.dart';
import 'package:wwu_maps_app/features/outdoor-routing/domain/models/walking_route.dart';

/// Finds outdoor walking routes.
abstract interface class WalkingRouteRepository {
  /// The walking route from [from] to [to].
  ///
  /// Throws a [WalkingRouteException] if no route can be found.
  Future<WalkingRoute> route(LatLng from, LatLng to);
}
