import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wwu_maps_app/features/map/domain/models/floor_plan.dart';
import 'package:wwu_maps_app/features/map/domain/models/floor_unit.dart';
import 'package:wwu_maps_app/features/map/presentation/floor_plan_layer.dart';
import 'package:wwu_maps_app/features/map/presentation/helpers/local_centroid_calculator.dart';

import '../bundled_floors.dart';

void main() {
  group('FloorPlanLayer.wallSegments', () {
    const a = LatLng(46, -118);
    const b = LatLng(46, -117.999);
    const c = LatLng(46.001, -117.999);
    const d = LatLng(46.001, -118);

    test('draws every wall when there are no doors', () {
      expect(FloorPlanLayer.wallSegments(const [a, b, c, d], const []), const [
        (a, b),
        (b, c),
        (c, d),
        (d, a),
      ]);
    });

    test('leaves a gap where a door lies along a wall', () {
      const doorStart = LatLng(46, -117.9998);
      const doorEnd = LatLng(46, -117.9994);
      final walls = FloorPlanLayer.wallSegments(
        const [a, b, c, d],
        const [
          (doorEnd, doorStart), // Direction doesn't matter.
        ],
      );

      expect(walls, hasLength(5));
      final (start1, end1) = walls[0];
      final (start2, end2) = walls[1];
      expect(start1, a);
      expect(end1.longitude, closeTo(doorStart.longitude, 1e-12));
      expect(start2.longitude, closeTo(doorEnd.longitude, 1e-12));
      expect(end2, b);
      expect(walls.sublist(2), const [(b, c), (c, d), (d, a)]);
    });

    test('ignores doors on other walls', () {
      const elsewhere = (LatLng(46.0005, -118.01), LatLng(46.0005, -118.009));
      expect(
        FloorPlanLayer.wallSegments(const [a, b, c, d], const [elsewhere]),
        hasLength(4),
      );
    });

    for (final level in bundledFloors) {
      test('cuts every door on bundled floor $level into some wall', () {
        final plan = bundledFloor(level);
        final rings = [
          plan.outline,
          for (final unit in plan.units) unit.outline,
        ];

        for (final door in plan.doors) {
          expect(
            rings.any(
              (ring) =>
                  FloorPlanLayer.wallSegments(ring, [door]).length >
                  FloorPlanLayer.wallSegments(ring, const []).length,
            ),
            isTrue,
            reason: '$door',
          );
        }
      });
    }
  });

  group('LocalCentroidCalculator.centroid', () {
    test('finds the centre of a rectangle', () {
      final c = LocalCentroidCalculator.centroid(const [
        LatLng(46, -118),
        LatLng(46, -117.998),
        LatLng(46.001, -117.998),
        LatLng(46.001, -118),
      ]);

      expect(c.latitude, closeTo(46.0005, 1e-9));
      expect(c.longitude, closeTo(-117.999, 1e-9));
    });

    for (final level in bundledFloors) {
      test('puts every room label on bundled floor $level inside its room', () {
        final plan = bundledFloor(level);
        const distance = Distance();

        for (final unit in plan.units.where((unit) => unit.name != null)) {
          final points = unit.outline;
          final lat = points.map((p) => p.latitude).reduce((a, b) => a + b);
          final lng = points.map((p) => p.longitude).reduce((a, b) => a + b);
          final average = LatLng(lat / points.length, lng / points.length);
          final bounds = (
            minLat: points
                .map((p) => p.latitude)
                .reduce((a, b) => a < b ? a : b),
            maxLat: points
                .map((p) => p.latitude)
                .reduce((a, b) => a > b ? a : b),
            minLng: points
                .map((p) => p.longitude)
                .reduce((a, b) => a < b ? a : b),
            maxLng: points
                .map((p) => p.longitude)
                .reduce((a, b) => a > b ? a : b),
          );

          final label = LocalCentroidCalculator.centroid(points);

          expect(
            label.latitude,
            inInclusiveRange(bounds.minLat, bounds.maxLat),
            reason: unit.name,
          );
          expect(
            label.longitude,
            inInclusiveRange(bounds.minLng, bounds.maxLng),
            reason: unit.name,
          );
          // Centroid and vertex average differ for irregular rooms, but only
          // by a few metres, never by tens of metres.
          expect(distance(label, average), lessThan(5), reason: unit.name);
        }
      });
    }
  });

  group('FloorPlanLayer highlight', () {
    const a = LatLng(46.0461, -118.3905);
    const b = LatLng(46.0461, -118.3900);
    const c = LatLng(46.0464, -118.3900);
    const d = LatLng(46.0464, -118.3905);
    const plan = FloorPlan(
      building: 'KRH-CSP',
      level: 3,
      outline: [a, b, c, d],
      units: [
        FloorUnit(type: UnitType.room, outline: [a, b, c], name: '301'),
        FloorUnit(type: UnitType.room, outline: [a, c, d], name: '302'),
        FloorUnit(type: UnitType.stairs, outline: [a, b, d], name: 'S1'),
        FloorUnit(type: UnitType.restroom, outline: [b, c, d], name: 'WC'),
      ],
    );

    /// The fill of each named unit, after drawing [plan] with
    /// [highlightedRoom] and [highlightRestrooms].
    Future<Map<String, Color>> fills(
      WidgetTester tester, {
      String? highlightedRoom,
      bool highlightRestrooms = false,
      double zoom = 19,
    }) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: FlutterMap(
            // A new map per zoom: the map ignores initialZoom once built.
            key: ValueKey(zoom),
            options: MapOptions(
              initialCenter: const LatLng(46.04625, -118.39025),
              initialZoom: zoom,
            ),
            children: [
              FloorPlanLayer(
                plan: plan,
                highlightedRoom: highlightedRoom,
                highlightRestrooms: highlightRestrooms,
              ),
            ],
          ),
        ),
      );
      final layer = tester.widget<PolygonLayer>(find.byType(PolygonLayer));
      // The first polygon is the floor outline; then one per unit, in order.
      return {
        for (final (i, unit) in plan.units.indexed)
          unit.name!: layer.polygons[i + 1].color!,
      };
    }

    testWidgets('fills only the highlighted room in the highlight colour', (
      tester,
    ) async {
      final colors = await fills(tester, highlightedRoom: '302');

      expect(colors['302'], FloorPlanLayer.highlightFill);
      expect(colors['301'], isNot(FloorPlanLayer.highlightFill));
      expect(colors['S1'], isNot(FloorPlanLayer.highlightFill));
    });

    testWidgets('highlights nothing when no room is given', (tester) async {
      final colors = await fills(tester);

      expect(colors.values, isNot(contains(FloorPlanLayer.highlightFill)));
    });

    testWidgets('highlights every restroom when asked', (tester) async {
      final colors = await fills(tester, highlightRestrooms: true);

      expect(colors['WC'], FloorPlanLayer.highlightFill);
      expect(colors['301'], isNot(FloorPlanLayer.highlightFill));
      expect(colors['S1'], isNot(FloorPlanLayer.highlightFill));
    });

    testWidgets('highlights restrooms alongside the searched room', (
      tester,
    ) async {
      final colors = await fills(
        tester,
        highlightedRoom: '301',
        highlightRestrooms: true,
      );

      expect(colors['301'], FloorPlanLayer.highlightFill);
      expect(colors['WC'], FloorPlanLayer.highlightFill);
      expect(colors['302'], isNot(FloorPlanLayer.highlightFill));
    });

    testWidgets('shows an icon instead of a label on restrooms', (
      tester,
    ) async {
      await fills(tester);

      final layer = tester.widget<PolygonLayer>(find.byType(PolygonLayer));
      expect(layer.polygons.map((polygon) => polygon.label), [
        null, // floor outline
        '301',
        '302',
        'S1',
        null, // restroom
      ]);
      final markers = tester.widget<MarkerLayer>(find.byType(MarkerLayer));
      expect(markers.markers, hasLength(1));
      expect(find.byIcon(Icons.wc), findsOneWidget);
    });

    test('picks the restroom icon from the subcategory', () {
      IconData icon(String? subcategory) => FloorPlanLayer.restroomIcon(
        FloorUnit(
          type: UnitType.restroom,
          outline: const [a, b, c],
          subcategory: subcategory,
        ),
      );

      expect(icon('male'), Icons.man);
      expect(icon('male.wheelchair'), Icons.man);
      expect(icon('female'), Icons.woman);
      expect(icon('unisex'), Icons.wc);
      expect(icon(null), Icons.wc);
    });

    testWidgets('hides restroom icons once the room is too small to hold '
        'one', (tester) async {
      // The restroom is a triangle whose largest inner rectangle is about
      // 17 m on its short side: about 5 px at zoom 15, about 40 px at zoom 18.
      await fills(tester, zoom: 15);
      expect(find.byIcon(Icons.wc), findsNothing);

      await fills(tester, zoom: 18);
      expect(find.byIcon(Icons.wc), findsOneWidget);
    });

    testWidgets('does not highlight stairs with the same name', (tester) async {
      final colors = await fills(tester, highlightedRoom: 'S1');

      expect(colors.values, isNot(contains(FloorPlanLayer.highlightFill)));
    });
  });
}
