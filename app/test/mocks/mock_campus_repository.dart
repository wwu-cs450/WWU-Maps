import 'package:latlong2/latlong.dart';
import 'package:wwu_maps_app/features/campus/domain/campus_repository.dart';
import 'package:wwu_maps_app/features/campus/domain/models/campus_building.dart';

BuildingEntrance entrance(
  String id,
  double latitude,
  double longitude, {
  int floor = 1,
}) => BuildingEntrance(
  id: id,
  name: 'Entrance $id',
  buildingCode: 'KRH',
  floor: floor,
  point: LatLng(latitude, longitude),
);

/// A [CampusRepository] with a fixed list of KRH entrances.
class MockCampusRepository implements CampusRepository {
  MockCampusRepository(this._entrances);

  final List<BuildingEntrance> _entrances;

  @override
  Future<CampusBuilding> building(String code) async => CampusBuilding(
    code: code,
    name: 'Kretschmar Hall',
    floors: const [1, 2, 3],
    entrances: _entrances,
  );

  @override
  Future<List<BuildingEntrance>> entrances() async => _entrances;
}
