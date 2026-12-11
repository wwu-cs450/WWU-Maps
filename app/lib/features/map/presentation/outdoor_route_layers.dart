import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wwu_maps_app/features/campus/domain/models/campus_building.dart';
import 'package:wwu_maps_app/features/outdoor-routing/domain/building_polygon_geometry.dart';
import 'package:wwu_maps_app/features/outdoor-routing/presentation/cubit/outdoor_route_state.dart';

/// The OSRM walking route to the chosen entrance, and a marker on every
/// building entrance on [floorLevel] (the chosen one highlighted).
List<Widget> outdoorRouteLayers(
  OutdoorRouteState state, {
  required int floorLevel,
  List<LatLng>? buildingOutline,
}) {
  const routeColor = Color(0xFF00A86B);
  const entranceColor = Color(0xFF6D4C44);
  const connectorColor = Color(0xFF3F51B5);

  final best = switch (state) {
    OutdoorRouteFound(:final best) => best,
    _ => null,
  };

  final origin = switch (state) {
    OutdoorRouteFound(:final origin) => origin,
    OutdoorRouteLoading(:final origin) => origin,
    OutdoorRouteFailure(:final origin) => origin,
    _ => null,
  };

  final originSegments = <(LatLng, LatLng)>[];
  final entranceSegments = <(LatLng, LatLng)>[];

  if (best != null && origin != null && best.route.points.length > 1) {
    final routeStart = best.route.points.first;
    final routeEnd = best.route.points.last;

    originSegments.addAll(
      buildingOutline == null
          ? [(origin, routeStart)]
          : BuildingPolygonGeometry.outsideSegments(
              origin,
              routeStart,
              buildingOutline,
            ),
    );
    entranceSegments.addAll(
      buildingOutline == null
          ? [(routeEnd, best.entrance.point)]
          : BuildingPolygonGeometry.outsideSegments(
              routeEnd,
              best.entrance.point,
              buildingOutline,
            ),
    );
  }

  final entrances = [
    for (final entrance in state.entrances)
      if (entrance.floor == floorLevel) entrance,
  ];

  return [
    if (best != null && best.route.points.length > 1)
      PolylineLayer(
        key: const ValueKey('outdoor-route'),
        polylines: [
          Polyline(
            points: best.route.points,
            color: routeColor,
            strokeWidth: 5,
            borderColor: Colors.white,
            borderStrokeWidth: 2,
          ),
        ],
      ),
    if (originSegments.isNotEmpty)
      PolylineLayer(
        key: const ValueKey('outdoor-origin-connector'),
        polylines: [
          for (final segment in originSegments)
            Polyline(
              points: [segment.$1, segment.$2],
              color: connectorColor,
              strokeWidth: 4,
              pattern: const StrokePattern.dotted(spacingFactor: 1.5),
              borderColor: Colors.white,
              borderStrokeWidth: 1,
            ),
        ],
      ),
    if (entranceSegments.isNotEmpty)
      PolylineLayer(
        key: const ValueKey('outdoor-entrance-connector'),
        polylines: [
          for (final segment in entranceSegments)
            Polyline(
              points: [segment.$1, segment.$2],
              color: connectorColor,
              strokeWidth: 4,
              pattern: const StrokePattern.dotted(spacingFactor: 1.5),
              borderColor: Colors.white,
              borderStrokeWidth: 1,
            ),
        ],
      ),
    if (entrances.isNotEmpty)
      MarkerLayer(
        markers: [
          for (final entrance in entrances)
            _entranceMarker(
              entrance,
              selected: entrance.id == best?.entrance.id,
              color: entrance.id == best?.entrance.id
                  ? routeColor
                  : entranceColor,
            ),
        ],
      ),
  ];
}

Marker _entranceMarker(
  BuildingEntrance entrance, {
  required bool selected,
  required Color color,
}) {
  final size = selected ? 26.0 : 20.0;
  return Marker(
    point: entrance.point,
    width: size,
    height: size,
    child: Tooltip(
      message: entrance.name,
      child: Semantics(
        label: 'Entrance ${entrance.name}',
        child: DecoratedBox(
          key: ValueKey('entrance-${entrance.id}'),
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 2),
            boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 3)],
          ),
          child: Icon(
            Icons.door_front_door,
            size: size * 0.55,
            color: Colors.white,
          ),
        ),
      ),
    ),
  );
}
