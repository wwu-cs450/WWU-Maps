import 'package:wwu_maps_app/features/campus/domain/models/campus_building.dart';

/// Provides campus buildings and their entrances.
abstract interface class CampusRepository {
  /// The building with [code], e.g. `KRH`.
  ///
  /// Throws a [StateError] if there is no such building.
  Future<CampusBuilding> building(String code);

  /// Every entrance of every building.
  Future<List<BuildingEntrance>> entrances();
}
