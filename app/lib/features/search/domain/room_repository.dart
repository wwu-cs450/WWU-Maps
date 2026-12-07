import 'package:wwu_maps_app/features/search/domain/models/room_location.dart';
import 'package:wwu_maps_app/features/search/domain/models/room_query.dart';

abstract interface class RoomRepository {
  /// Where the room the user searched for is, or null if it doesn't exist.
  Future<RoomLocation?> findRoom(RoomQuery query);
}
