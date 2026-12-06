import 'package:flutter_map/flutter_map.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wwu_maps_app/features/campus/domain/models/campus_building.dart';
import 'package:wwu_maps_app/features/outdoor-routing/presentation/cubit/outdoor_route_state.dart';

/// The OSRM walking route to the nearest entrance, and a marker on every
/// building entrance (the chosen one highlighted).
List<Widget> outdoorRouteLayers(OutdoorRouteState state) {
  const routeColor = Color(0xFF00A86B);
  const entranceColor = Color(0xFF6D4C41);

  final best = switch (state) {
    OutdoorRouteFound(:final best) => best,
    _ => null,
  };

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
    if (state.entrances.isNotEmpty)
      MarkerLayer(
        markers: [
          for (final entrance in state.entrances)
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
