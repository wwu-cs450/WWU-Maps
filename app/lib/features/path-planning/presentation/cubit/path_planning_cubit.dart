import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:latlong2/latlong.dart';
import 'package:wwu_maps_app/features/path-planning/domain/models/graph_node.dart';
import 'package:wwu_maps_app/features/path-planning/domain/models/node_type.dart';
import 'package:wwu_maps_app/features/path-planning/domain/path_finder.dart';
import 'package:wwu_maps_app/features/path-planning/domain/path_planning_repository.dart';
import 'package:wwu_maps_app/features/path-planning/presentation/cubit/path_planning_state.dart';

class PathPlanningCubit extends Cubit<PathPlanningState> {
  PathPlanningCubit(this._repository) : super(const PathPlanningIdle());

  final PathPlanningRepository _repository;
  String? startNodeId;

  Map<String, GraphNode> get nodes => _repository.nodes;

  GraphNode? get startNode => nodes[startNodeId];

  String? nodeIdForRoom({
    required String building,
    required int floorLevel,
    required String roomName,
  }) => _repository.nodeIdForRoom(
    building: building,
    floorLevel: floorLevel,
    roomName: roomName,
  );

  /// The connected exterior-door node closest to [point], such as the campus
  /// entrance an outdoor route ends at.
  ///
  /// Doors on [floorLevel] are preferred; other floors are only considered
  /// when that floor has none. Supplying [building] limits candidates to that
  /// building's doors. Null when there are no exterior doors.
  String? nearestEntranceNodeId(
    LatLng point, {
    required int floorLevel,
    String? building,
  }) {
    final entrances = [
      for (final node in nodes.values)
        if (node.type == NodeType.entranceExit &&
            node.neighbors.isNotEmpty &&
            (building == null || node.buildingName == building))
          node,
    ];
    final onFloor = [
      for (final node in entrances)
        if (node.floorLevel == floorLevel) node,
    ];
    const distance = Distance();
    String? nearest;
    var nearestMeters = double.infinity;
    for (final node in onFloor.isEmpty ? entrances : onFloor) {
      final meters = distance(point, node.location);
      if (meters < nearestMeters) {
        nearestMeters = meters;
        nearest = node.id;
      }
    }
    return nearest;
  }

  /// The length in metres of the shortest path between two nodes, or null if
  /// they aren't connected.
  double? pathMeters(String startId, String endId) {
    final result = PathFinder(nodes).findShortestPath(startId, endId);
    return result.found ? result.totalDistance : null;
  }

  void showShortestPath(String startId, String endId) {
    final pathFinder = PathFinder(_repository.nodes);
    final result = pathFinder.findShortestPath(startId, endId);
    if (result.found) {
      emit(PathPlanningResult(result));
    } else {
      emit(PathPlanningNotFound(startId, endId));
    }
  }

  void clear() => emit(const PathPlanningIdle());

  String? hallwayNodeIdForRoom(String roomNodeId) {
    final room = nodes[roomNodeId];
    if (room == null) {
      return null;
    }

    final candidates = nodes.values
        .where(
          (node) =>
              node.type == NodeType.hallway &&
              node.buildingName == room.buildingName &&
              node.floorLevel == room.floorLevel,
        )
        .toList(growable: false);
    final pathFinder = PathFinder(nodes);
    String? nearest;
    var nearestDistance = double.infinity;
    for (final hallway in candidates) {
      final result = pathFinder.findShortestPath(roomNodeId, hallway.id);
      if (result.found && result.totalDistance < nearestDistance) {
        nearestDistance = result.totalDistance;
        nearest = hallway.id;
      }
    }
    return nearest;
  }

  void setStartNodeId(String? nodeId) {
    startNodeId = nodeId;
  }
}
