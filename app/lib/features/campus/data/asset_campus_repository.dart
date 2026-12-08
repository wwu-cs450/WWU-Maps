import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';
import 'package:wwu_maps_app/features/campus/domain/campus_repository.dart';
import 'package:wwu_maps_app/features/campus/domain/models/campus_building.dart';
import 'package:wwu_maps_app/features/location/domain/coordinate_parser.dart';

/// Loads the campus buildings bundled with the app in
/// `assets/campus/campus.json`.
class AssetCampusRepository implements CampusRepository {
  AssetCampusRepository({AssetBundle? bundle}) : _bundle = bundle ?? rootBundle;

  static const assetPath = 'assets/campus/campus.json';

  final AssetBundle _bundle;
  Future<List<CampusBuilding>>? _buildings;

  /// All buildings, read from the asset once and then cached.
  Future<List<CampusBuilding>> buildings() =>
      _buildings ??= _bundle.loadString(assetPath).then(parseCampusJson);

  @override
  Future<CampusBuilding> building(String code) async {
    final all = await buildings();
    for (final building in all) {
      if (building.code == code) {
        return building;
      }
    }
    throw StateError('No building with code "$code".');
  }

  @override
  Future<List<BuildingEntrance>> entrances() async => [
    for (final building in await buildings()) ...building.entrances,
  ];

  /// Reads the buildings from campus JSON:
  ///
  /// ```json
  /// {"buildings": [{"code": "KRH", "name": "...", "floors": [1, 2],
  ///   "entrances": [{"id": "KRH-E1", "name": "...", "floor": 1,
  ///                  "lat": 46.0, "lng": -118.0}]}]}
  /// ```
  static List<CampusBuilding> parseCampusJson(String source) {
    final root = jsonDecode(source) as Map<String, dynamic>;
    final buildings = (root['buildings'] as List).cast<Map<String, dynamic>>();
    return [for (final building in buildings) _building(building)];
  }

  static CampusBuilding _building(Map<String, dynamic> json) {
    final code = json['code'] as String;
    final entrances = (json['entrances'] as List? ?? const [])
        .cast<Map<String, dynamic>>();
    return CampusBuilding(
      code: code,
      name: json['name'] as String,
      floors: [
        for (final floor in json['floors'] as List? ?? const [])
          (floor as num).toInt(),
      ],
      entrances: [for (final entrance in entrances) _entrance(code, entrance)],
    );
  }

  static BuildingEntrance _entrance(
    String buildingCode,
    Map<String, dynamic> json,
  ) {
    final id = json['id'] as String;
    final lat = (json['lat'] as num).toDouble();
    final lng = (json['lng'] as num).toDouble();
    if (!isValidCoordinate(lat, lng)) {
      throw FormatException('Entrance $id has invalid coordinates.');
    }
    return BuildingEntrance(
      id: id,
      name: json['name'] as String,
      buildingCode: buildingCode,
      floor: (json['floor'] as num).toInt(),
      point: LatLng(lat, lng),
    );
  }
}
