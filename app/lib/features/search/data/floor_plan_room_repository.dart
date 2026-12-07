import 'package:latlong2/latlong.dart';
import 'package:wwu_maps_app/features/map/domain/floor_plan_repository.dart';
import 'package:wwu_maps_app/features/map/domain/models/floor_unit.dart';
import 'package:wwu_maps_app/features/search/domain/models/room_location.dart';
import 'package:wwu_maps_app/features/search/domain/models/room_query.dart';
import 'package:wwu_maps_app/features/search/domain/room_repository.dart';

/// Knows where rooms are from the room numbers drawn on the floor plans.
///
/// Only units of type [UnitType.room] with a name count, so stairs,
/// elevators and unlabelled rooms can't be searched for.
class FloorPlanRoomRepository implements RoomRepository {
  FloorPlanRoomRepository(
    this._floorPlans, {
    this.building = 'KRH-CSP',
    this.levels = const [1, 2, 3],
  });

  final FloorPlanRepository _floorPlans;

  /// The building whose floors are searched, e.g. `KRH-CSP`.
  final String building;

  /// The floors of [building] that are searched.
  final List<int> levels;

  /// Rooms by their upper-case name (aka room number), loaded on the first search.
  Future<Map<String, RoomLocation>>? _rooms;

  @override
  Future<RoomLocation?> findRoom(RoomQuery query) async {
    final rooms = await (_rooms ??= _loadRooms());
    return rooms[query.roomNumber.toUpperCase()];
  }

  Future<Map<String, RoomLocation>> _loadRooms() async {
    try {
      final plans = await Future.wait([
        for (final level in levels) _floorPlans.floorPlan(building, level),
      ]);
      final rooms = <String, RoomLocation>{};
      for (final plan in plans) {
        for (final unit in plan.units) {
          final name = unit.name;
          if (unit.type != UnitType.room || name == null) {
            continue;
          }
          // A name on two floors keeps its lowest floor.
          rooms.putIfAbsent(
            name.toUpperCase(),
            () => RoomLocation(
              name: name,
              building: plan.building,
              level: plan.level,
              center: _center(unit.outline),
            ),
          );
        }
      }
      return rooms;
    } catch (_) {
      // Forget the failure so the next search tries loading again.
      _rooms = null;
      rethrow;
    }
  }

  /// The average of [outline]'s corners. Close enough to the middle of a
  /// room to move the map to it.
  static LatLng _center(List<LatLng> outline) {
    var latitude = 0.0;
    var longitude = 0.0;
    for (final point in outline) {
      latitude += point.latitude;
      longitude += point.longitude;
    }
    return LatLng(latitude / outline.length, longitude / outline.length);
  }
}
