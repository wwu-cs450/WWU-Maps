import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:wwu_maps_app/features/campus/data/asset_campus_repository.dart';
import 'package:wwu_maps_app/features/path-planning/data/predefined_path_planning_repository.dart';
import 'package:wwu_maps_app/features/path-planning/presentation/cubit/path_planning_cubit.dart';

import '../../map/bundled_floors.dart';

void main() {
  group('bundled campus.json', () {
    final buildings = AssetCampusRepository.parseCampusJson(
      File(AssetCampusRepository.assetPath).readAsStringSync(),
    );

    test('contains Kretschmar Hall', () {
      final krh = buildings.singleWhere((b) => b.code == 'KRH');
      expect(krh.name, 'Kretschmar Hall');
      expect(krh.floors, [1, 2, 3]);
    });

    test('parses every KRH entrance coordinate', () {
      final krh = buildings.singleWhere((b) => b.code == 'KRH');
      expect(
        {for (final e in krh.entrances) e.id: (e.floor, e.point)},
        {
          'KRH-E1': (1, const LatLng(46.0460233, -118.3900188)),
          'KRH-E2': (2, const LatLng(46.0461485, -118.3902688)),
          'KRH-E3': (1, const LatLng(46.0461971, -118.3899485)),
          'KRH-E4': (2, const LatLng(46.046199, -118.3901044)),
          'KRH-E5': (2, const LatLng(46.0460664, -118.3910246)),
          'KRH-E6': (1, const LatLng(46.0464195, -118.3898301)),
        },
      );
      expect(krh.entrances.every((e) => e.buildingCode == 'KRH'), isTrue);
    });

    test('every KRH entrance is at a floor-plan door that reaches rooms', () {
      final graph = PredefinedPathPlanningRepository.fromFloorPlans([
        for (final level in bundledFloors) bundledFloor(level),
      ]);
      final planner = PathPlanningCubit(graph);
      final roomId = planner.nodeIdForRoom(
        building: 'KRH-CSP',
        floorLevel: 2,
        roomName: '214',
      )!;
      const distance = Distance(roundResult: false);

      final krh = buildings.singleWhere((b) => b.code == 'KRH');
      for (final entrance in krh.entrances) {
        final door =
            graph.nodes[planner.nearestEntranceNodeId(
              entrance.point,
              floorLevel: entrance.floor,
              building: 'KRH-CSP',
            )]!;
        expect(door.floorLevel, entrance.floor, reason: entrance.id);
        expect(
          distance(entrance.point, door.location),
          lessThan(0.5),
          reason: entrance.id,
        );
        expect(
          planner.pathMeters(door.id, roomId),
          isNotNull,
          reason: entrance.id,
        );
      }
    });
  });

  test('rejects entrances with out-of-range coordinates', () {
    const source = '''
{"buildings": [{"code": "X", "name": "X", "floors": [1], "entrances": [
  {"id": "X-E1", "name": "Bad", "floor": 1, "lat": 123.0, "lng": 0.0}
]}]}''';
    expect(
      () => AssetCampusRepository.parseCampusJson(source),
      throwsFormatException,
    );
  });

  group('repository', () {
    TestWidgetsFlutterBinding.ensureInitialized();

    test('exposes KRH and all entrances from the asset bundle', () async {
      final repository = AssetCampusRepository();

      final krh = await repository.building('KRH');
      final entrances = await repository.entrances();

      expect(krh.entrances, hasLength(6));
      expect(entrances.map((e) => e.id), krh.entrances.map((e) => e.id));
    });

    test('throws for an unknown building', () async {
      final repository = AssetCampusRepository();
      await expectLater(repository.building('NOPE'), throwsStateError);
    });
  });
}
