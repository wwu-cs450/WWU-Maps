import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:wwu_maps_app/features/outdoor-routing/presentation/cubit/outdoor_route_cubit.dart';
import 'package:wwu_maps_app/features/outdoor-routing/presentation/cubit/outdoor_route_state.dart';

import '../../../mocks/mock_campus_repository.dart';
import '../../../mocks/mock_walking_route_repository.dart';

void main() {
  final e1 = entrance('KRH-E1', 46.04602, -118.39004);
  final e2 = entrance('KRH-E2', 46.04616, -118.39032);
  final e3 = entrance('KRH-E3', 46.04619, -118.38996);
  final entrances = [e1, e2, e3];

  /// Seattle, well outside Walla Walla.
  const outOfState = LatLng(47.6062, -122.3321);
  const onCampus = LatLng(46.0466, -118.3888);

  late MockCampusRepository campus;
  late MockWalkingRouteRepository routes;

  setUp(() {
    campus = MockCampusRepository(entrances);
    routes = MockWalkingRouteRepository({
      e1.point: 500,
      e2.point: 320,
      e3.point: 410,
    });
  });

  OutdoorRouteCubit build() => OutdoorRouteCubit(campus, routes);

  blocTest<OutdoorRouteCubit, OutdoorRouteState>(
    'loadEntrances exposes the entrances before any route',
    build: build,
    act: (cubit) => cubit.loadEntrances(),
    expect: () => [OutdoorRouteIdle(entrances)],
  );

  blocTest<OutdoorRouteCubit, OutdoorRouteState>(
    'queries every entrance from an out-of-state origin',
    build: build,
    act: (cubit) => cubit.routeFrom(outOfState),
    verify: (_) {
      expect(routes.requests.map((r) => r.$1), everyElement(outOfState));
      expect(
        routes.requests.map((r) => r.$2),
        unorderedEquals(entrances.map((e) => e.point)),
      );
    },
  );

  blocTest<OutdoorRouteCubit, OutdoorRouteState>(
    'selects the shortest OSRM route',
    build: build,
    act: (cubit) => cubit.routeFrom(outOfState),
    expect: () => [
      OutdoorRouteLoading(entrances, outOfState),
      isA<OutdoorRouteFound>()
          .having((s) => s.best.entrance, 'entrance', e2)
          .having((s) => s.best.route.distanceMeters, 'distance', 320),
    ],
  );

  blocTest<OutdoorRouteCubit, OutdoorRouteState>(
    'counts the indoor distance when choosing an entrance',
    build: build,
    // e2 is the shortest walk outside, but e3 is shorter overall.
    act: (cubit) => cubit.routeFrom(
      outOfState,
      indoorMeters: (entrance) => entrance == e2 ? 200 : 10,
    ),
    expect: () => [
      OutdoorRouteLoading(entrances, outOfState),
      isA<OutdoorRouteFound>().having((s) => s.best.entrance, 'entrance', e3),
    ],
  );

  blocTest<OutdoorRouteCubit, OutdoorRouteState>(
    'skips entrances that cannot reach the destination indoors',
    build: build,
    act: (cubit) => cubit.routeFrom(
      outOfState,
      indoorMeters: (entrance) => entrance == e1 ? 900 : null,
    ),
    expect: () => [
      OutdoorRouteLoading(entrances, outOfState),
      isA<OutdoorRouteFound>().having((s) => s.best.entrance, 'entrance', e1),
    ],
  );

  blocTest<OutdoorRouteCubit, OutdoorRouteState>(
    'uses the shortest walk when no entrance reaches the destination indoors',
    build: build,
    act: (cubit) => cubit.routeFrom(outOfState, indoorMeters: (_) => null),
    expect: () => [
      OutdoorRouteLoading(entrances, outOfState),
      isA<OutdoorRouteFound>().having((s) => s.best.entrance, 'entrance', e2),
    ],
  );

  blocTest<OutdoorRouteCubit, OutdoorRouteState>(
    'ignores entrances OSRM cannot reach',
    build: () {
      routes.distances
        ..remove(e2.point)
        ..remove(e3.point);
      return build();
    },
    act: (cubit) => cubit.routeFrom(outOfState),
    expect: () => [
      OutdoorRouteLoading(entrances, outOfState),
      isA<OutdoorRouteFound>().having((s) => s.best.entrance, 'entrance', e1),
    ],
  );

  blocTest<OutdoorRouteCubit, OutdoorRouteState>(
    'fails when no entrance is reachable',
    build: () {
      routes.distances.clear();
      return build();
    },
    act: (cubit) => cubit.routeFrom(outOfState),
    expect: () => [
      OutdoorRouteLoading(entrances, outOfState),
      isA<OutdoorRouteFailure>(),
    ],
  );

  blocTest<OutdoorRouteCubit, OutdoorRouteState>(
    'drops results for a position that has since changed',
    build: build,
    act: (cubit) async {
      routes.gate = Completer<void>();
      final first = cubit.routeFrom(outOfState);
      await Future<void>.delayed(Duration.zero);
      final latest = cubit.routeFrom(onCampus);
      routes.gate!.complete();
      await Future.wait([first, latest]);
    },
    expect: () => [
      OutdoorRouteLoading(entrances, outOfState),
      OutdoorRouteLoading(entrances, onCampus),
      isA<OutdoorRouteFound>().having((s) => s.origin, 'origin', onCampus),
    ],
  );

  blocTest<OutdoorRouteCubit, OutdoorRouteState>(
    'pushes an in-building origin outside before routing',
    build: build,
    act: (cubit) => cubit.routeFrom(
      const LatLng(46.0460, -118.3900),
      buildingOutline: const [
        LatLng(46.0450, -118.3910),
        LatLng(46.0450, -118.3890),
        LatLng(46.0470, -118.3890),
        LatLng(46.0470, -118.3910),
      ],
    ),
    verify: (_) {
      expect(routes.requests, isNotEmpty);
      for (final (origin, _) in routes.requests) {
        expect(origin, isNot(const LatLng(46.0460, -118.3900)));
      }
    },
    expect: () => [isA<OutdoorRouteLoading>(), isA<OutdoorRouteFound>()],
  );
}
