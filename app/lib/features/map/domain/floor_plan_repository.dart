import 'package:wwu_maps_app/features/map/domain/models/floor_plan.dart';

abstract interface class FloorPlanRepository {
  /// The floor numbers of [building], lowest first.
  Future<List<int>> levels(String building);

  /// The plan of floor [level] of [building] (a code such as `KRH-CSP`).
  Future<FloorPlan> floorPlan(String building, int level);
}
