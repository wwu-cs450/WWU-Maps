import 'package:latlong2/latlong.dart';

/// Parses user-entered latitude and longitude text.
///
/// Returns `null` unless both values are finite numbers within range
/// (latitude -90..90, longitude -180..180).
LatLng? parseCoordinates(String latitude, String longitude) {
  final lat = double.tryParse(latitude.trim());
  final lng = double.tryParse(longitude.trim());
  if (lat == null || lng == null) {
    return null;
  }
  if (!isValidCoordinate(lat, lng)) {
    return null;
  }
  return LatLng(lat, lng);
}

/// Whether [latitude] and [longitude] describe a point on Earth.
bool isValidCoordinate(double latitude, double longitude) =>
    latitude.isFinite &&
    longitude.isFinite &&
    latitude >= -90 &&
    latitude <= 90 &&
    longitude >= -180 &&
    longitude <= 180;
