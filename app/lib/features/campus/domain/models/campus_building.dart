import 'package:equatable/equatable.dart';
import 'package:latlong2/latlong.dart';

/// A door into a campus building, on a specific floor.
class BuildingEntrance extends Equatable {
  const BuildingEntrance({
    required this.id,
    required this.name,
    required this.buildingCode,
    required this.floor,
    required this.point,
  });

  final String id;
  final String name;
  final String buildingCode;
  final int floor;
  final LatLng point;

  @override
  List<Object?> get props => [id, name, buildingCode, floor, point];
}

/// A campus building and its entrances.
class CampusBuilding extends Equatable {
  const CampusBuilding({
    required this.code,
    required this.name,
    required this.floors,
    required this.entrances,
  });

  /// Short code, e.g. `KRH`.
  final String code;
  final String name;
  final List<int> floors;
  final List<BuildingEntrance> entrances;

  @override
  List<Object?> get props => [code, name, floors, entrances];
}
