import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:wwu_maps_app/features/map/data/asset_floor_plan_repository.dart';
import 'package:wwu_maps_app/features/map/domain/models/floor_unit.dart';

import '../bundled_floors.dart';

void main() {
  group('parseFloorPlanGeoJson', () {
    const square = '[[[0,0],[1,0],[1,1],[0,1],[0,0]]]';

    String collection(List<String> features) =>
        '{"type":"FeatureCollection","features":[${features.join(',')}]}';

    String feature(String properties, String geometry) =>
        '{"type":"Feature","properties":$properties,"geometry":$geometry}';

    final level = feature(
      '{"feature_type":"level","category":"floor","name":"Floor 3",'
          '"building":"KRH-CSP","ordinal":3}',
      '{"type":"Polygon","coordinates":$square}',
    );

    test('reads the level, units and doors', () {
      final plan = AssetFloorPlanRepository.parseFloorPlanGeoJson(
        collection([
          level,
          feature(
            '{"feature_type":"unit","category":"elevator","name":"Elev."}',
            '{"type":"Polygon","coordinates":$square}',
          ),
          feature(
            '{"feature_type":"opening","category":"door","name":null}',
            '{"type":"LineString","coordinates":[[0,0],[0.5,0]]}',
          ),
        ]),
      );

      const ring = [LatLng(0, 0), LatLng(0, 1), LatLng(1, 1), LatLng(1, 0)];
      expect(plan.building, 'KRH-CSP');
      expect(plan.level, 3);
      // GeoJSON is [lng, lat]; the closing point is dropped.
      expect(plan.outline, ring);
      expect(plan.units, [
        const FloorUnit(type: UnitType.elevator, outline: ring, name: 'Elev.'),
      ]);
      expect(plan.doors, [(const LatLng(0, 0), const LatLng(0, 0.5))]);
    });

    test(
      'keeps restricted door geometry and reads its routing restriction',
      () {
        final plan = AssetFloorPlanRepository.parseFloorPlanGeoJson(
          collection([
            level,
            feature(
              '{"feature_type":"opening","category":"door","routable":false}',
              '{"type":"LineString","coordinates":[[0,0],[0.5,0]]}',
            ),
            feature(
              '{"feature_type":"opening","category":"door"}',
              '{"type":"LineString","coordinates":[[0.5,0],[1,0]]}',
            ),
          ]),
        );
        expect(plan.doors, hasLength(2));
        expect(plan.nonRoutableDoors, {plan.doors.first});
      },
    );

    test('reads IMDF subcategories as their parent type', () {
      final plan = AssetFloorPlanRepository.parseFloorPlanGeoJson(
        collection([
          level,
          feature(
            '{"feature_type":"unit","category":"restroom.female","name":"302",'
                '"alt_name":"Women\'s restroom"}',
            '{"type":"Polygon","coordinates":$square}',
          ),
          feature(
            '{"feature_type":"unit","category":"restroom","name":null}',
            '{"type":"Polygon","coordinates":$square}',
          ),
        ]),
      );

      expect(plan.units.map((unit) => unit.type), [
        UnitType.restroom,
        UnitType.restroom,
      ]);
      expect(plan.units.first.name, '302');
      expect(plan.units.map((unit) => unit.subcategory), ['female', null]);
    });

    test('skips features it does not draw', () {
      final plan = AssetFloorPlanRepository.parseFloorPlanGeoJson(
        collection([
          level,
          feature(
            '{"feature_type":"unit","category":"auditorium","name":"X"}',
            '{"type":"Polygon","coordinates":$square}',
          ),
          // Older exports stored stair treads; the app now draws its own.
          feature(
            '{"feature_type":"detail","category":"stair_tread","name":null}',
            '{"type":"LineString","coordinates":[[0,1],[1,1]]}',
          ),
          feature(
            '{"feature_type":"area","category":"terrace","name":null}',
            '{"type":"Polygon","coordinates":$square}',
          ),
          feature(
            '{"feature_type":"amenity","category":"restroom"}',
            '{"type":"Point","coordinates":[0,0]}',
          ),
        ]),
      );

      expect(plan.units, isEmpty);
    });

    test('reads authored hallway lines in longitude-latitude order', () {
      final plan = AssetFloorPlanRepository.parseFloorPlanGeoJson(
        collection([
          level,
          feature(
            '{"feature_type":"path","category":"hallway"}',
            '{"type":"LineString","coordinates":[[0.1,0.2],[0.3,0.4],[0.5,0.6]]}',
          ),
        ]),
      );
      expect(plan.hallwayPaths, [
        [
          const LatLng(0.2, 0.1),
          const LatLng(0.4, 0.3),
          const LatLng(0.6, 0.5),
        ],
      ]);
    });

    test('rejects a file without a level', () {
      expect(
        () => AssetFloorPlanRepository.parseFloorPlanGeoJson(collection([])),
        throwsFormatException,
      );
    });

    // Floor: (units, doors, stairwells, restrooms).
    const expected = {1: (53, 77, 5, 2), 2: (61, 70, 4, 2), 3: (51, 52, 4, 2)};
    for (final level in bundledFloors) {
      test('reads the bundled KRH-CSP floor $level plan', () {
        final plan = bundledFloor(level);
        final (units, doors, stairwells, restrooms) = expected[level]!;

        expect(plan.building, 'KRH-CSP');
        expect(plan.level, level);
        expect(plan.units, hasLength(units));
        expect(plan.doors, hasLength(doors));
        expect(
          plan.units.where((unit) => unit.type == UnitType.stairs),
          hasLength(stairwells),
        );
        expect(
          plan.units.where((unit) => unit.type == UnitType.elevator),
          hasLength(1),
        );
        expect(
          plan.units.where((unit) => unit.type == UnitType.restroom),
          hasLength(restrooms),
        );
      });
    }
  });

  group('levelsIn', () {
    test('finds the building\'s floors, lowest first', () {
      expect(
        AssetFloorPlanRepository.levelsIn([
          'assets/campus/campus.json',
          'assets/maps/KRH-CSP/KRH-CSP_Floor3.geojson',
          'assets/maps/KRH-CSP/KRH-CSP_Floor10.geojson',
          'assets/maps/KRH-CSP/KRH-CSP_Floor1.geojson',
          'assets/maps/KRH-CSP/notes.txt',
          'assets/maps/OTHER/OTHER_Floor2.geojson',
        ], 'KRH-CSP'),
        [1, 3, 10],
      );
    });

    test('finds no floors for an unknown building', () {
      expect(
        AssetFloorPlanRepository.levelsIn([
          'assets/maps/KRH-CSP/KRH-CSP_Floor1.geojson',
        ], 'KRH'),
        isEmpty,
      );
    });
  });
}
