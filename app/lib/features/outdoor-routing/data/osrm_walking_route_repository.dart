import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:wwu_maps_app/features/outdoor-routing/domain/models/walking_route.dart';
import 'package:wwu_maps_app/features/outdoor-routing/domain/walking_route_repository.dart';

/// Where to reach the OSRM server and which profile to route with.
///
/// Override at build time with
/// `--dart-define=OSRM_BASE_URL=...` and `--dart-define=OSRM_PROFILE=...`.
class OsrmConfig {
  const OsrmConfig({
    this.baseUrl = defaultBaseUrl,
    this.profile = defaultProfile,
    this.timeout = const Duration(seconds: 10),
  });

  const OsrmConfig.fromEnvironment()
    : baseUrl = const String.fromEnvironment(
        'OSRM_BASE_URL',
        defaultValue: defaultBaseUrl,
      ),
      profile = const String.fromEnvironment(
        'OSRM_PROFILE',
        defaultValue: defaultProfile,
      ),
      timeout = const Duration(seconds: 10);

  /// FOSSGIS's public OSRM instance with a pedestrian profile.
  static const defaultBaseUrl = 'https://routing.openstreetmap.de/routed-foot';
  static const defaultProfile = 'foot';

  final String baseUrl;
  final String profile;
  final Duration timeout;
}

/// [WalkingRouteRepository] backed by an OSRM `/route` endpoint.
class OsrmWalkingRouteRepository implements WalkingRouteRepository {
  OsrmWalkingRouteRepository({
    required this.client,
    this.config = const OsrmConfig.fromEnvironment(),
  });

  final http.Client client;
  final OsrmConfig config;

  /// The OSRM request URL for a route from [from] to [to].
  Uri routeUri(LatLng from, LatLng to) {
    final base = config.baseUrl.endsWith('/')
        ? config.baseUrl.substring(0, config.baseUrl.length - 1)
        : config.baseUrl;
    // OSRM expects longitude first.
    final coordinates =
        '${from.longitude},${from.latitude};${to.longitude},${to.latitude}';
    return Uri.parse('$base/route/v1/${config.profile}/$coordinates').replace(
      queryParameters: const {
        'overview': 'full',
        'geometries': 'geojson',
        'alternatives': 'false',
        'steps': 'false',
      },
    );
  }

  @override
  Future<WalkingRoute> route(LatLng from, LatLng to) async {
    final http.Response response;
    try {
      response = await client.get(routeUri(from, to)).timeout(config.timeout);
    } on TimeoutException {
      throw const WalkingRouteException('OSRM request timed out.');
    } on http.ClientException catch (error) {
      throw WalkingRouteException('OSRM request failed: ${error.message}');
    }

    if (response.statusCode != 200) {
      throw WalkingRouteException(
        'OSRM responded with HTTP ${response.statusCode}.',
      );
    }
    return parseRouteResponse(response.body);
  }

  /// Reads the first route from an OSRM `/route` response body.
  static WalkingRoute parseRouteResponse(String body) {
    final Map<String, dynamic> json;
    try {
      json = jsonDecode(body) as Map<String, dynamic>;
    } on FormatException {
      throw const WalkingRouteException('OSRM returned invalid JSON.');
    }

    if (json['code'] != 'Ok') {
      throw WalkingRouteException(
        'OSRM returned ${json['code']}: ${json['message'] ?? 'no message'}',
      );
    }
    final routes = json['routes'] as List? ?? const [];
    if (routes.isEmpty) {
      throw const WalkingRouteException('OSRM returned no routes.');
    }

    final route = routes.first as Map<String, dynamic>;
    final geometry = route['geometry'] as Map<String, dynamic>;
    final coordinates = geometry['coordinates'] as List;
    return WalkingRoute(
      points: [
        for (final position in coordinates)
          LatLng(
            ((position as List)[1] as num).toDouble(),
            (position[0] as num).toDouble(),
          ),
      ],
      distanceMeters: (route['distance'] as num).toDouble(),
      durationSeconds: (route['duration'] as num).toDouble(),
    );
  }
}
