import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:wwu_maps_app/features/outdoor-routing/data/osrm_walking_route_repository.dart';
import 'package:wwu_maps_app/features/outdoor-routing/domain/models/walking_route.dart';

void main() {
  const from = LatLng(46.0466, -118.3888);
  const to = LatLng(46.04602, -118.39004);

  String okBody({double distance = 123.4}) => jsonEncode({
    'code': 'Ok',
    'routes': [
      {
        'distance': distance,
        'duration': 88.0,
        'geometry': {
          'type': 'LineString',
          'coordinates': [
            [-118.3888, 46.0466],
            [-118.3895, 46.0463],
            [-118.39004, 46.04602],
          ],
        },
      },
    ],
  });

  test('builds a lng,lat OSRM route URL from the config', () {
    final repository = OsrmWalkingRouteRepository(
      client: MockClient((_) async => http.Response('', 500)),
      config: const OsrmConfig(baseUrl: 'https://osrm.test/', profile: 'foot'),
    );

    final uri = repository.routeUri(from, to);

    expect(uri.host, 'osrm.test');
    expect(uri.path, '/route/v1/foot/-118.3888,46.0466;-118.39004,46.04602');
    expect(uri.queryParameters['geometries'], 'geojson');
    expect(uri.queryParameters['overview'], 'full');
  });

  test('defaults to the FOSSGIS foot server', () {
    const config = OsrmConfig.fromEnvironment();
    expect(config.baseUrl, 'https://routing.openstreetmap.de/routed-foot');
    expect(config.profile, 'foot');
  });

  test('parses the route geometry, distance and duration', () async {
    final repository = OsrmWalkingRouteRepository(
      client: MockClient((_) async => http.Response(okBody(), 200)),
    );

    final route = await repository.route(from, to);

    expect(route.distanceMeters, 123.4);
    expect(route.durationSeconds, 88.0);
    expect(route.points, const [
      LatLng(46.0466, -118.3888),
      LatLng(46.0463, -118.3895),
      LatLng(46.04602, -118.39004),
    ]);
  });

  test('throws when OSRM finds no route', () async {
    final repository = OsrmWalkingRouteRepository(
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({'code': 'NoRoute', 'message': 'Impossible route'}),
          400,
        ),
      ),
    );

    await expectLater(
      repository.route(from, to),
      throwsA(isA<WalkingRouteException>()),
    );
  });

  test('throws on network errors', () async {
    final repository = OsrmWalkingRouteRepository(
      client: MockClient((_) async => throw http.ClientException('offline')),
    );

    await expectLater(
      repository.route(from, to),
      throwsA(isA<WalkingRouteException>()),
    );
  });

  test('throws on an Ok response without routes', () {
    expect(
      () => OsrmWalkingRouteRepository.parseRouteResponse(
        jsonEncode({'code': 'Ok', 'routes': <Object>[]}),
      ),
      throwsA(isA<WalkingRouteException>()),
    );
  });
}
