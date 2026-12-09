import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:wwu_maps_app/features/path-planning/domain/models/graph_node.dart';
import 'package:wwu_maps_app/features/path-planning/domain/path_finder.dart';
import 'package:wwu_maps_app/features/path-planning/domain/path_planning_repository.dart';
import 'package:wwu_maps_app/features/path-planning/presentation/cubit/path_planning_state.dart';

class PathPlanningCubit extends Cubit<PathPlanningState> {
  PathPlanningCubit(this._repository, {this.startNodeId})
    : super(const PathPlanningIdle());

  final PathPlanningRepository _repository;
  final String? startNodeId;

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

  void showRouteToRoom({
    required String building,
    required int floorLevel,
    required String roomName,
  }) {
    final endId = _repository.nodeIdForRoom(
      building: building,
      floorLevel: floorLevel,
      roomName: roomName,
    );
    final startId = startNodeId;
    if (startId == null || endId == null) {
      emit(
        PathPlanningNotFound(startId ?? '', '$building:$floorLevel:$roomName'),
      );
      return;
    }
    showShortestPath(startId, endId);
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
