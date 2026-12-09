import 'package:wwu_maps_app/features/map/data/asset_floor_plan_repository.dart';
import 'package:wwu_maps_app/features/map/domain/models/floor_plan.dart';
import 'package:wwu_maps_app/features/map/domain/models/floor_unit.dart';
import 'package:wwu_maps_app/features/path-planning/data/building_graph_builder.dart';
import 'package:wwu_maps_app/features/path-planning/data/floor_plan_preparer.dart';
import 'package:wwu_maps_app/features/path-planning/domain/models/graph_node.dart';
import 'package:wwu_maps_app/features/path-planning/domain/path_planning_repository.dart';

/// Loads floor plans and exposes their generated graph to the domain planner.
///
/// The normal app entry point is [loadBuilding]. The conversion happens once:
/// GeoJSON -> FloorPlan -> prepared spaces/doors -> connected GraphNodes.
/// PathFinder then reads [nodes]; it does not need to understand the GeoJSON.
class PredefinedPathPlanningRepository implements PathPlanningRepository {
  /// Build from an already parsed floor, for example in a test or map preview.
  factory PredefinedPathPlanningRepository.fromFloorPlan(
    FloorPlan plan, {
    double toleranceMetres = 0.3,
  }) => PredefinedPathPlanningRepository.fromFloorPlans([
    plan,
  ], toleranceMetres: toleranceMetres);

  /// Build each floor, then connect matching stair/elevator landings between them.
  /// [toleranceMetres] allows small door-to-wall errors in the drawings.
  factory PredefinedPathPlanningRepository.fromFloorPlans(
    List<FloorPlan> plans, {
    double toleranceMetres = 0.3,
  }) => PredefinedPathPlanningRepository._(
    BuildingGraphBuilder(plans, toleranceMetres: toleranceMetres),
  );

  // Builders use mutable collections while assembling the graph. Freeze the
  // result here so callers cannot accidentally change a route's input data.
  PredefinedPathPlanningRepository._(BuildingGraphBuilder graph)
    : preparedFloorPlans = List.unmodifiable(graph.preparedFloors),
      _nodes = Map.unmodifiable(graph.nodes),
      blockedDoorConnections = List.unmodifiable(graph.blockedDoorConnections),
      invalidHallwaySegments = List.unmodifiable(graph.invalidHallwaySegments),
      unconnectedHallwayDoorIds = List.unmodifiable(
        graph.unconnectedHallwayDoorIds,
      ),
      unmatchedVerticalNodeIds = List.unmodifiable(
        graph.unmatchedVerticalNodeIds,
      );

  final Map<String, GraphNode> _nodes;

  /// Keep source geometry and door associations available for inspection.
  final List<PreparedFloorPlan> preparedFloorPlans;

  /// Convenience for callers inspecting a repository containing one floor.
  PreparedFloorPlan? get preparedFloorPlan => preparedFloorPlans.firstOrNull;

  // Diagnostics describe missing connections; they are not additional edges.
  /// A matched door needs interior waypoints to be reachable from its room center.
  final List<({String spaceId, String doorId})> blockedDoorConnections;

  /// Doors for which no clear, perpendicular hallway attachment was found.
  final List<String> unconnectedHallwayDoorIds;

  /// Authored hallway segments that cross a room or leave the floor outline.
  final List<FloorSegment> invalidHallwaySegments;

  /// Stair/elevator footprints with no unique match on an adjacent loaded floor.
  final List<String> unmatchedVerticalNodeIds;

  @override
  Map<String, GraphNode> get nodes => _nodes;

  @override
  String? nodeIdForRoom({
    required String building,
    required int floorLevel,
    required String roomName,
  }) {
    final name = roomName.trim().toUpperCase();

    // Room labels are not graph IDs, and a label can occur on multiple floors.
    // Use the building and floor before matching the name. The first matching
    // unit wins, consistent with the room-search repository's duplicate handling.
    for (final prepared in preparedFloorPlans) {
      if (prepared.floorPlan.building != building ||
          prepared.floorPlan.level != floorLevel) {
        continue;
      }
      for (final entry in prepared.spaces.entries) {
        if (entry.value.unit.type == UnitType.room &&
            entry.value.unit.name?.toUpperCase() == name) {
          return entry.key;
        }
      }
    }

    return null;
  }

  /// Read one bundled floor and immediately build its routing graph.
  static Future<PredefinedPathPlanningRepository> load({
    String building = 'KRH-CSP',
    int level = 1,
    double toleranceMetres = 0.3,
  }) async => PredefinedPathPlanningRepository.fromFloorPlan(
    await const AssetFloorPlanRepository().floorPlan(building, level),
    toleranceMetres: toleranceMetres,
  );

  /// Discover the available floors, load them together, and build one graph.
  static Future<PredefinedPathPlanningRepository> loadBuilding({
    String building = 'KRH-CSP',
  }) async {
    const source = AssetFloorPlanRepository();
    final levels = await source.levels(building);
    if (levels.isEmpty) {
      throw StateError('No floors found for $building.');
    }

    return PredefinedPathPlanningRepository.fromFloorPlans(
      await Future.wait([
        for (final level in levels) source.floorPlan(building, level),
      ]),
    );
  }
}
