import 'package:wwu_maps_app/features/path-planning/domain/models/graph_node.dart';
import 'package:wwu_maps_app/features/path-planning/domain/models/node_type.dart';

/// A reachable entrance-to-room pair, used by tests that need a real route.
typedef DemoRoute = ({String startId, String endId});

/// Prefer an exterior entrance with a reachable room. Fall back to room-to-room.
/// Reachability is checked once per candidate, not by repeatedly running Dijkstra.
DemoRoute? chooseDemoRoute(
  Map<String, GraphNode> nodes, {
  Set<String>? roomIds,
}) {
  final destinations =
      roomIds ??
      {
        for (final node in nodes.values)
          if (node.type == NodeType.room) node.id,
      };
  final starts = [
    ...nodes.values.where((node) => node.type == NodeType.entranceExit),
    ...nodes.values.where((node) => destinations.contains(node.id)),
  ];
  for (final start in starts) {
    if (start.neighbors.isEmpty) {
      continue;
    }
    final visited = {start.id};
    final queue = [start.id];
    for (var i = 0; i < queue.length; i++) {
      final id = queue[i];
      if (id != start.id && destinations.contains(id)) {
        return (startId: start.id, endId: id);
      }
      for (final neighbor in nodes[id]!.neighbors.keys) {
        if (visited.add(neighbor)) {
          queue.add(neighbor);
        }
      }
    }
  }
  return null;
}
