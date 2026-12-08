import 'package:equatable/equatable.dart';
import 'package:latlong2/latlong.dart';

/// What kind of [FloorUnit] it is.
enum UnitType {
  room,
  restroom,
  stairs,
  elevator;

  /// Whether a unit of this type is a room people go to (so it is drawn and
  /// searched as a room). A restroom is a room too.
  bool get isRoom => this == room || this == restroom;
}

/// One enclosed space on a floor: a room, restroom, stairwell or elevator.
class FloorUnit extends Equatable {
  const FloorUnit({
    required this.type,
    required this.outline,
    this.name,
    this.subcategory,
  });

  final UnitType type;

  /// The unit's walls, as a closed ring (first point not repeated).
  final List<LatLng> outline;

  /// Label shown on the map, e.g. a room number.
  final String? name;

  /// The IMDF subcategory after the [type], e.g. `male` for a unit whose
  /// category is `restroom.male`, or `null` if there is none.
  final String? subcategory;

  @override
  List<Object?> get props => [type, outline, name, subcategory];
}
