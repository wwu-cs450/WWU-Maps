import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wwu_maps_app/features/map/presentation/floor_plan_layer.dart';
import 'package:wwu_maps_app/features/map/presentation/open_street_map_layer.dart';
import 'package:wwu_maps_app/features/map/presentation/proposed_path_layer.dart';
import 'package:wwu_maps_app/main.dart';

import '../../../mocks/mock_campus_repository.dart';
import '../../../mocks/mock_floor_plan_repository.dart';
import '../../../mocks/mock_location_repository.dart';
import '../../../mocks/mock_path_planning_repository.dart';
import '../../../mocks/mock_room_repository.dart';
import '../../../mocks/mock_walking_route_repository.dart';

void main() {
  testWidgets('OSM diagnostic excludes floor plans and routing overlays', (
    tester,
  ) async {
    await tester.pumpWidget(
      MainApp(
        locationRepository: MockLocationRepository(),
        roomRepository: MockRoomRepository(),
        floorPlanRepository: MockFloorPlanRepository(),
        pathPlanningRepository: MockPathPlanningRepository(),
        campusRepository: MockCampusRepository([]),
        walkingRouteRepository: MockWalkingRouteRepository(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(FlutterMap), findsOneWidget);
    expect(find.byType(OpenStreetMapLayer), findsOneWidget);
    if (const bool.fromEnvironment('MAP_OSM_ONLY')) {
      expect(find.byType(FloorPlanLayer), findsNothing);
      expect(find.byType(ProposedPathLayer), findsNothing);
    } else {
      expect(find.byType(FloorPlanLayer), findsOneWidget);
      expect(find.byType(ProposedPathLayer), findsOneWidget);
    }
  });
}
