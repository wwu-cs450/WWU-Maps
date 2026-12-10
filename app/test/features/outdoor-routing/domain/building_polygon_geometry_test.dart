import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:wwu_maps_app/features/outdoor-routing/domain/building_polygon_geometry.dart';

void main() {
  const polygon = <LatLng>[
    LatLng(46.0450, -118.3910),
    LatLng(46.0450, -118.3890),
    LatLng(46.0470, -118.3890),
    LatLng(46.0470, -118.3910),
  ];

  test('detects points inside and outside a building polygon', () {
    expect(
      BuildingPolygonGeometry.containsPoint(
        const LatLng(46.0460, -118.3900),
        polygon,
      ),
      isTrue,
    );
    expect(
      BuildingPolygonGeometry.containsPoint(
        const LatLng(46.0400, -118.3900),
        polygon,
      ),
      isFalse,
    );
  });

  test('moves an inside point to a nearest outside point', () {
    const inside = LatLng(46.0460, -118.3900);
    final outside = BuildingPolygonGeometry.nearestOutsidePoint(
      inside,
      polygon,
    );

    expect(outside, isNot(inside));
    expect(BuildingPolygonGeometry.containsPoint(outside, polygon), isFalse);
  });

  test('removes the building portion of a crossing connector', () {
    const west = LatLng(46.0460, -118.3920);
    const east = LatLng(46.0460, -118.3880);

    final segments = BuildingPolygonGeometry.outsideSegments(
      west,
      east,
      polygon,
    );

    expect(segments, hasLength(2));
    for (final (start, end) in segments) {
      expect(
        BuildingPolygonGeometry.containsPoint(
          const LatLng(46.0460, -118.3900),
          polygon,
        ),
        isTrue,
      );
      expect(start.longitude < -118.3910 || end.longitude > -118.3890, isTrue);
    }
  });

  test('uses GPS accuracy to detect overlap with a building polygon', () {
    const justOutside = LatLng(46.0448, -118.3900);

    expect(
      BuildingPolygonGeometry.withinDistance(justOutside, polygon, 30),
      isTrue,
    );
    expect(
      BuildingPolygonGeometry.withinDistance(justOutside, polygon, 10),
      isFalse,
    );
  });
}
