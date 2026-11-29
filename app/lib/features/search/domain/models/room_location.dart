import 'package:equatable/equatable.dart';
import 'package:latlong2/latlong.dart';

/// Where a searched room is: its building, floor and position on the map.
class RoomLocation extends Equatable {
  const RoomLocation({
    required this.name,
    required this.building,
    required this.level,
    required this.center,
  });

  /// The room's label as drawn on the floor plan, e.g. `327B`.
  final String name;

  /// Building code, e.g. `KRH-CSP`.
  final String building;

  /// The floor the room is on.
  final int level;

  /// The middle of the room, for moving the map to it.
  final LatLng center;

  @override
  List<Object?> get props => [name, building, level, center];
}
