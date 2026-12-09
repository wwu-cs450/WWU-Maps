import 'package:latlong2/latlong.dart';
import 'package:wwu_maps_app/features/path-planning/domain/models/graph_node.dart';
import 'package:wwu_maps_app/features/path-planning/domain/models/node_type.dart';
import 'package:wwu_maps_app/features/path-planning/domain/path_planning_repository.dart';

/// The original three-node graph, used only by isolated planner and widget tests.
class MockPathPlanningRepository implements PathPlanningRepository {
  @override
  final Map<String, GraphNode> nodes = {
    'r_301': GraphNode(
      id: 'r_301',
      type: NodeType.room,
      location: const LatLng(46.04610361, -118.39008493),
      buildingName: 'KRH-CSP',
      floorLevel: 3,
      neighbors: {'hall_301': 8.0},
    ),
    'hall_301': GraphNode(
      id: 'hall_301',
      type: NodeType.hallway,
      location: const LatLng(46.04611900, -118.39016000),
      buildingName: 'KRH-CSP',
      floorLevel: 3,
      neighbors: {'r_301': 8.0, 'r_302': 8.0},
    ),
    'r_302': GraphNode(
      id: 'r_302',
      type: NodeType.room,
      location: const LatLng(46.04613468, -118.39008584),
      buildingName: 'KRH-CSP',
      floorLevel: 3,
      neighbors: {'hall_301': 8.0},
    ),
  };
  @override
  String? nodeIdForRoom({
    required String building,
    required int floorLevel,
    required String roomName,
  }) {
    final node = nodes['r_${roomName.trim().toUpperCase()}'];
    return node?.buildingName == building && node?.floorLevel == floorLevel
        ? node!.id
        : null;
  }
}
