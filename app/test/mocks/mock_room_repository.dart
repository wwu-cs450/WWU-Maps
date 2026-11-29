import 'package:latlong2/latlong.dart';
import 'package:wwu_maps_app/features/search/domain/models/room_location.dart';
import 'package:wwu_maps_app/features/search/domain/models/room_query.dart';
import 'package:wwu_maps_app/features/search/domain/room_repository.dart';

/// A [RoomRepository] that knows only the rooms the test gives it.
///
/// Each room is in KRH-CSP, on the floor given by its first digit.
class MockRoomRepository implements RoomRepository {
  MockRoomRepository([this.rooms = const {'101', '214'}]);

  final Set<String> rooms;

  /// The center every room is given.
  static const center = LatLng(46.0462, -118.3902);

  /// The location [MockRoomRepository] gives [room].
  static RoomLocation locationOf(String room) => RoomLocation(
    name: room,
    building: 'KRH-CSP',
    level: int.parse(room[0]),
    center: center,
  );

  @override
  Future<RoomLocation?> findRoom(RoomQuery query) async =>
      rooms.contains(query.roomNumber) ? locationOf(query.roomNumber) : null;
}
