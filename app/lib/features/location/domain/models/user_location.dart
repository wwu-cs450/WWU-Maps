import 'package:equatable/equatable.dart';
import 'package:latlong2/latlong.dart';

/// Where the user is, as far as the device can tell.
class UserLocation extends Equatable {
  const UserLocation({
    required this.point,
    required this.accuracyMeters,
    this.isOverride = false,
  });

  /// A developer-specified location that stands in for the GPS fix.
  const UserLocation.override(this.point)
    : accuracyMeters = 0,
      isOverride = true;

  final LatLng point;

  /// Radius of the uncertainty circle around [point], in meters.
  final double accuracyMeters;

  /// Whether [point] was set by hand (debug builds only) instead of coming
  /// from the device.
  final bool isOverride;

  @override
  List<Object?> get props => [point, accuracyMeters, isOverride];
}
