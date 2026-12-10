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

  Map<String, GraphNode> get nodes => _repository.nodes;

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
  /// when that floor has none. Null when the graph has no exterior doors.
  String? nearestEntranceNodeId(LatLng point, {required int floorLevel}) {
    final entrances = [
      for (final node in nodes.values)
        if (node.type == NodeType.entranceExit && node.neighbors.isNotEmpty)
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
}
