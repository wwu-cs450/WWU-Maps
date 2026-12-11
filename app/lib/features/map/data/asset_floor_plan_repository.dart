import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';
import 'package:wwu_maps_app/features/map/domain/floor_plan_repository.dart';
import 'package:wwu_maps_app/features/map/domain/models/floor_plan.dart';
import 'package:wwu_maps_app/features/map/domain/models/floor_unit.dart';

/// Loads floor plans bundled with the app, from
/// `assets/maps/<building>/<building>_Floor<level>.geojson`.
class AssetFloorPlanRepository implements FloorPlanRepository {
  const AssetFloorPlanRepository();

  @override
  Future<List<int>> levels(String building) async {
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    return levelsIn(manifest.listAssets(), building);
  }

  /// The floor levels for [building] in [assets], lowest first.
  @visibleForTesting
  static List<int> levelsIn(Iterable<String> assets, String building) {
    final code = RegExp.escape(building);
    final pattern = RegExp(
      '^assets/maps/$code/${code}_Floor(\\d+)\\.geojson\$',
    );
    return [
      for (final asset in assets)
        if (pattern.firstMatch(asset) case final match?)
          int.parse(match.group(1)!),
    ]..sort();
  }

  @override
  Future<FloorPlan> floorPlan(String building, int level) async {
    final source = await rootBundle.loadString(
      'assets/maps/$building/${building}_Floor$level.geojson',
    );
    return parseFloorPlanGeoJson(source);
  }

  /// Reads a floor plan from GeoJSON.
  ///
  /// Each feature's `feature_type` says what it is:
  /// - one `level` polygon (the floor outline, with `building` and `ordinal`),
  /// - `unit` polygons,
  /// - `opening` lines (doors).
  static FloorPlan parseFloorPlanGeoJson(String source) {
    final collection = jsonDecode(source) as Map<String, dynamic>;
    final features = (collection['features'] as List)
        .cast<Map<String, dynamic>>();

    Map<String, dynamic>? level;
    final units = <FloorUnit>[];
    final doors = <FloorSegment>[];
    final nonRoutableDoors = <FloorSegment>{};
    final hallwayPaths = <List<LatLng>>[];

    for (final feature in features) {
      final properties = feature['properties'] as Map<String, dynamic>;
      final geometry = feature['geometry'] as Map<String, dynamic>;
      final category = properties['category'] as String?;

      switch (properties['feature_type']) {
        case 'level':
          level = feature;
        case 'unit':
          // IMDF subcategories such as `restroom.male` share their parent's
          // type; the rest is kept as the unit's subcategory.
          final [type, ...subcategory] = (category ?? '').split('.');
          final unitCategory = UnitType.values.asNameMap()[type];
          if (unitCategory == null) {
            continue;
          }
          units.add(
            FloorUnit(
              type: unitCategory,
              outline: _ring(geometry),
              name: properties['name'] as String?,
              subcategory: subcategory.isEmpty ? null : subcategory.join('.'),
            ),
          );
        case 'opening' when category == 'door':
          final door = _segment(geometry);
          doors.add(door);
          if (!(properties['routable'] as bool? ?? true)) {
            nonRoutableDoors.add(door);
          }
        case 'path' when category == 'hallway':
          if (geometry['type'] != 'LineString') {
            throw const FormatException('A hallway path must be a LineString.');
          }
          final points = (geometry['coordinates'] as List).map(_point).toList();
          if (points.length < 2) {
            throw const FormatException(
              'A hallway path needs at least two points.',
            );
          }
          hallwayPaths.add(points);
      }
    }

    if (level == null) {
      throw const FormatException('Floor plan has no "level" feature.');
    }
    final levelProperties = level['properties'] as Map<String, dynamic>;
    return FloorPlan(
      building: levelProperties['building'] as String,
      level: (levelProperties['ordinal'] as num).toInt(),
      outline: _ring(level['geometry'] as Map<String, dynamic>),
      units: units,
      doors: doors,
      nonRoutableDoors: nonRoutableDoors,
      hallwayPaths: hallwayPaths,
    );
  }

  static LatLng _point(Object? position) {
    final [lng, lat, ...] = (position as List).cast<num>();
    return LatLng(lat.toDouble(), lng.toDouble());
  }

  /// The exterior ring of a Polygon, without GeoJSON's repeated closing point.
  static List<LatLng> _ring(Map<String, dynamic> geometry) {
    if (geometry['type'] != 'Polygon') {
      throw FormatException('Expected a Polygon, got ${geometry['type']}.');
    }
    final rings = geometry['coordinates'] as List;
    final points = (rings.first as List).map(_point).toList();
    if (points.length > 1 && points.first == points.last) {
      points.removeLast();
    }
    return points;
  }

  static FloorSegment _segment(Map<String, dynamic> geometry) {
    if (geometry['type'] != 'LineString') {
      throw FormatException('Expected a LineString, got ${geometry['type']}.');
    }
    final points = geometry['coordinates'] as List;
    return (_point(points.first), _point(points.last));
  }
}
