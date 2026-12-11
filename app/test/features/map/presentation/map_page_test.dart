import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wwu_maps_app/features/location/domain/models/location_exception.dart';
import 'package:wwu_maps_app/features/map/presentation/floor_plan_layer.dart';
import 'package:wwu_maps_app/features/map/presentation/map_page.dart';
import 'package:wwu_maps_app/features/search/domain/models/room_query.dart';
import 'package:wwu_maps_app/features/search/presentation/cubit/search_cubit.dart';
import 'package:wwu_maps_app/features/search/presentation/cubit/search_state.dart';
import 'package:wwu_maps_app/main.dart';

import '../../../mocks/mock_campus_repository.dart';
import '../../../mocks/mock_floor_plan_repository.dart';
import '../../../mocks/mock_location_repository.dart';
import '../../../mocks/mock_path_planning_repository.dart';
import '../../../mocks/mock_room_repository.dart';
import '../../../mocks/mock_walking_route_repository.dart';

void main() {
  late MockLocationRepository repository;
  late MockFloorPlanRepository floorPlans;

  setUp(() {
    repository = MockLocationRepository();
    floorPlans = MockFloorPlanRepository();
  });

  Future<void> pumpApp(WidgetTester tester) async {
    await tester.pumpWidget(
      MainApp(
        locationRepository: repository,
        roomRepository: MockRoomRepository({'101'}),
        floorPlanRepository: floorPlans,
        pathPlanningRepository: MockPathPlanningRepository(),
        campusRepository: MockCampusRepository([]),
        walkingRouteRepository: MockWalkingRouteRepository(),
      ),
    );
    await tester.pump();
  }

  /// The first pump delivers the stream event to the cubit, the second one
  /// rebuilds the widgets with the cubit's new state.
  Future<void> pumpLocationUpdate(WidgetTester tester) async {
    await tester.pump();
    await tester.pump();
  }

  testWidgets('shows a dot at the current location', (tester) async {
    await pumpApp(tester);
    repository.emitLocation(userLocation(46.0466, -118.3888));
    await pumpLocationUpdate(tester);

    expect(find.byKey(const ValueKey('user-location-dot')), findsOneWidget);
  });

  testWidgets('shows entrances only on the floor they are on', (tester) async {
    await tester.pumpWidget(
      MainApp(
        locationRepository: repository,
        roomRepository: MockRoomRepository({'101'}),
        floorPlanRepository: floorPlans,
        pathPlanningRepository: MockPathPlanningRepository(),
        campusRepository: MockCampusRepository([
          entrance('KRH-E1', 46.0466, -118.3888),
          entrance('KRH-E2', 46.0467, -118.3889, floor: 2),
        ]),
        walkingRouteRepository: MockWalkingRouteRepository(),
      ),
    );
    await tester.pumpAndSettle();
    final first = find.byKey(const ValueKey('entrance-KRH-E1'));
    final second = find.byKey(const ValueKey('entrance-KRH-E2'));

    Future<void> pickFloor(int level) async {
      await tester.tap(find.byTooltip('Change floor'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('floor-option-$level')));
      await tester.pumpAndSettle();
    }

    // The map opens on floor 3, which has no entrances.
    expect(first, findsNothing);
    expect(second, findsNothing);

    await pickFloor(2);
    expect(first, findsNothing);
    expect(second, findsOneWidget);

    await pickFloor(1);
    expect(first, findsOneWidget);
    expect(second, findsNothing);
  });

  testWidgets('shows an error when permission is denied', (tester) async {
    await pumpApp(tester);
    repository.fail(LocationFailure.permissionDenied);
    await pumpLocationUpdate(tester);

    expect(find.text('Location permission was denied.'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
    expect(find.byTooltip('Center on my location'), findsNothing);
  });

  testWidgets('try again listens for the location again', (tester) async {
    await pumpApp(tester);
    repository.fail(LocationFailure.permissionDenied);
    await pumpLocationUpdate(tester);

    await tester.tap(find.text('Try again'));
    await tester.pump();

    expect(repository.watchCount, 2);
    expect(find.text('Location permission was denied.'), findsNothing);
  });

  testWidgets('offers app settings when permission is permanently denied', (
    tester,
  ) async {
    await pumpApp(tester);
    repository.fail(LocationFailure.permissionDeniedForever);
    await pumpLocationUpdate(tester);

    await tester.tap(find.text('Open app settings'));

    expect(repository.openAppSettingsCalls, 1);
  });

  testWidgets('hides settings buttons where they are unsupported', (
    tester,
  ) async {
    repository = MockLocationRepository(canOpenSettings: false);
    await pumpApp(tester);
    repository.fail(LocationFailure.serviceDisabled);
    await pumpLocationUpdate(tester);

    expect(find.text('Open location settings'), findsNothing);
    expect(find.text('Try again'), findsOneWidget);
  });

  group('room search', () {
    SearchState searchState(WidgetTester tester) =>
        tester.element(find.byType(MapPage)).read<SearchCubit>().state;

    String? highlightedRoom(WidgetTester tester) => tester
        .widget<FloorPlanLayer>(find.byType(FloorPlanLayer))
        .highlightedRoom;

    testWidgets('submits the room when Enter is pressed', (tester) async {
      await pumpApp(tester);

      await tester.enterText(find.byType(SearchBar), ' 101 ');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();

      expect(
        searchState(tester),
        SearchSubmitted(
          const RoomQuery(roomNumber: '101'),
          MockRoomRepository.locationOf('101'),
        ),
      );
    });

    testWidgets('shows a search button while the search bar is empty', (
      tester,
    ) async {
      await pumpApp(tester);

      expect(find.byTooltip('Search'), findsOneWidget);
      expect(find.byTooltip('Clear search'), findsNothing);
    });

    testWidgets('turns the search button into a clear button once typing', (
      tester,
    ) async {
      await pumpApp(tester);

      await tester.enterText(find.byType(SearchBar), '1');
      await tester.pump();

      expect(find.byTooltip('Search'), findsNothing);
      expect(find.byTooltip('Clear search'), findsOneWidget);
    });

    testWidgets('clearing empties the search bar and the highlight', (
      tester,
    ) async {
      await pumpApp(tester);
      await tester.pump();

      await tester.enterText(find.byType(SearchBar), '101');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Clear search'));
      await tester.pumpAndSettle();

      expect(find.text('101'), findsNothing);
      expect(searchState(tester), const SearchIdle());
      expect(highlightedRoom(tester), isNull);
      expect(find.byTooltip('Search'), findsOneWidget);
    });

    testWidgets('does not submit blank text', (tester) async {
      await pumpApp(tester);

      await tester.enterText(find.byType(SearchBar), '   ');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();

      expect(searchState(tester), const SearchIdle());
    });

    testWidgets('switches to the floor of the searched room', (tester) async {
      await pumpApp(tester);
      await tester.pump();

      await tester.enterText(find.byType(SearchBar), '101');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();

      expect(floorPlans.requests.last, ('KRH-CSP', 3));
      expect(
        find.byKey(const ValueKey('floor-plan-KRH-CSP-3')),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel(RegExp('^Floor 3')), findsOneWidget);
      expect(find.byKey(const ValueKey('floor-plan-KRH-CSP-1')), findsNothing);
    });

    testWidgets('does not change the floor of the searched room', (
      tester,
    ) async {
      await pumpApp(tester);
      await tester.pump();

      await tester.enterText(find.byType(SearchBar), '101');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();

      expect(floorPlans.requests.last, ('KRH-CSP', 3));
      expect(
        find.byKey(const ValueKey('floor-plan-KRH-CSP-3')),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel(RegExp('^Floor 3')), findsOneWidget);
      expect(find.byKey(const ValueKey('floor-plan-KRH-CSP-1')), findsNothing);
    });

    testWidgets('keeps the searched room highlight for its floor', (
      tester,
    ) async {
      await pumpApp(tester);
      await tester.pump();

      await tester.enterText(find.byType(SearchBar), '101');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();

      expect(highlightedRoom(tester), isNull);

      await tester.tap(find.byTooltip('Change floor'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('floor-option-1')));
      await tester.pumpAndSettle();

      expect(highlightedRoom(tester), '101');
    });

    testWidgets('moves the map to the searched room', (tester) async {
      await pumpApp(tester);
      await tester.pump();

      await tester.enterText(find.byType(SearchBar), '101');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();

      final camera = MapCamera.of(tester.element(find.byType(FloorPlanLayer)));
      expect(camera.center, MockRoomRepository.center);
      expect(camera.zoom, 20);
    });

    testWidgets('stops highlighting on other floors', (tester) async {
      await pumpApp(tester);
      await tester.pump();

      await tester.enterText(find.byType(SearchBar), '101');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Change floor'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('floor-option-2')));
      await tester.pumpAndSettle();

      expect(highlightedRoom(tester), isNull);
    });

    testWidgets('stops highlighting when a room is not found', (tester) async {
      await pumpApp(tester);
      await tester.pump();

      await tester.enterText(find.byType(SearchBar), '101');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(SearchBar), '999');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();

      expect(highlightedRoom(tester), isNull);
    });

    testWidgets('says when the room does not exist', (tester) async {
      await pumpApp(tester);

      await tester.enterText(find.byType(SearchBar), '999');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();

      expect(find.text("Room KRH 999 doesn't exist"), findsOneWidget);
    });

    testWidgets('hides the not found message when the text changes', (
      tester,
    ) async {
      await pumpApp(tester);

      await tester.enterText(find.byType(SearchBar), '999');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();
      await tester.enterText(find.byType(SearchBar), '99');
      await tester.pump();

      expect(find.text("Room KRH 999 doesn't exist"), findsNothing);
    });

    testWidgets('asks for starting location when navigation begins inside', (
      tester,
    ) async {
      await pumpApp(tester);
      repository.emitLocation(userLocation(46.0462, -118.3902));
      await pumpLocationUpdate(tester);

      await tester.enterText(find.byType(SearchBar), '101');
      await tester.tap(find.byTooltip('Search'));
      await tester.pump();

      expect(find.text('Where are you starting from?'), findsOneWidget);
      expect(find.text('Outside, but GPS is just buggy'), findsOneWidget);
      expect(find.text('Inside, near room 301'), findsOneWidget);

      await tester.tap(find.text('Continue'));
      await tester.pump();

      expect(find.text('Where are you starting from?'), findsNothing);
    });

    testWidgets('asks for starting location within GPS error of building', (
      tester,
    ) async {
      await pumpApp(tester);
      repository.emitLocation(
        userLocation(46.0459, -118.3902, accuracyMeters: 30),
      );
      await pumpLocationUpdate(tester);

      await tester.enterText(find.byType(SearchBar), '101');
      await tester.tap(find.byTooltip('Search'));
      await tester.pump();

      expect(find.text('Where are you starting from?'), findsOneWidget);
    });

    testWidgets(
      'does not ask for starting location beyond GPS error of building',
      (tester) async {
        await pumpApp(tester);
        repository.emitLocation(
          userLocation(46.0458, -118.3902, accuracyMeters: 8),
        );
        await pumpLocationUpdate(tester);

        await tester.enterText(find.byType(SearchBar), '101');
        await tester.tap(find.byTooltip('Search'));
        await tester.pump();

        expect(find.text('Where are you starting from?'), findsNothing);
      },
    );
  });

  testWidgets('draws the KRH-CSP floor 3 plan', (tester) async {
    await pumpApp(tester);
    await tester.pump();

    expect(floorPlans.requests, [('KRH-CSP', 3)]);
    expect(find.byKey(const ValueKey('floor-plan-KRH-CSP-3')), findsOneWidget);
  });

  group('restrooms chip', () {
    bool highlightRestrooms(WidgetTester tester) => tester
        .widget<FloorPlanLayer>(find.byType(FloorPlanLayer))
        .highlightRestrooms;

    testWidgets('sits below the search bar on the left', (tester) async {
      await pumpApp(tester);
      await tester.pump();

      final searchBar = tester.getRect(find.byType(SearchBar));
      final chip = tester.getRect(find.text('Restrooms'));
      expect(chip.top, greaterThan(searchBar.bottom));
      expect(chip.left, lessThan(searchBar.center.dx));
    });

    testWidgets('toggles the restroom highlight', (tester) async {
      await pumpApp(tester);
      await tester.pump();
      expect(highlightRestrooms(tester), isFalse);

      await tester.tap(find.text('Restrooms'));
      await tester.pump();
      expect(highlightRestrooms(tester), isTrue);

      await tester.tap(find.text('Restrooms'));
      await tester.pump();
      expect(highlightRestrooms(tester), isFalse);
    });

    testWidgets('turns off when a room is searched for', (tester) async {
      await pumpApp(tester);
      await tester.pump();

      await tester.tap(find.text('Restrooms'));
      await tester.pump();
      expect(highlightRestrooms(tester), isTrue);

      await tester.enterText(find.byType(SearchBar), '101');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();

      expect(highlightRestrooms(tester), isFalse);
    });

    testWidgets('keeps the highlight on when the floor changes', (
      tester,
    ) async {
      await pumpApp(tester);
      await tester.pump();

      await tester.tap(find.text('Restrooms'));
      await tester.tap(find.byTooltip('Change floor'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('floor-option-2')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('floor-plan-KRH-CSP-2')),
        findsOneWidget,
      );
      expect(highlightRestrooms(tester), isTrue);
    });
  });

  group('floor selector', () {
    Finder floorOption(int level) =>
        find.byKey(ValueKey('floor-option-$level'));

    testWidgets('starts on floor 3', (tester) async {
      await pumpApp(tester);
      await tester.pump();

      expect(find.byTooltip('Change floor'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('^Floor 3')), findsOneWidget);
    });

    testWidgets('sits below the search bar on the right', (tester) async {
      await pumpApp(tester);
      await tester.pump();

      final searchBar = tester.getRect(find.byType(SearchBar));
      final selector = tester.getRect(find.byTooltip('Change floor'));
      expect(selector.top, greaterThan(searchBar.bottom));
      expect(selector.right, moreOrLessEquals(searchBar.right));
    });

    testWidgets('lists the floors the building has', (tester) async {
      floorPlans = MockFloorPlanRepository(floors: [1, 2, 3, 4]);
      await pumpApp(tester);
      await tester.pump();

      await tester.tap(find.byTooltip('Change floor'));
      await tester.pumpAndSettle();

      for (final level in [1, 2, 3, 4]) {
        expect(floorOption(level), findsOneWidget);
      }
    });

    testWidgets('draws the floor that is picked', (tester) async {
      await pumpApp(tester);
      await tester.pump();

      await tester.tap(find.byTooltip('Change floor'));
      await tester.pumpAndSettle();
      await tester.tap(floorOption(2));
      await tester.pumpAndSettle();

      expect(floorPlans.requests.last, ('KRH-CSP', 2));
      expect(
        find.byKey(const ValueKey('floor-plan-KRH-CSP-2')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('floor-plan-KRH-CSP-3')), findsNothing);
      expect(
        find.byKey(const ValueKey('proposed-path-KRH-CSP-3')),
        findsNothing,
      );
    });
  });

  testWidgets('draws no path until a destination is searched', (tester) async {
    await pumpApp(tester);
    await tester.pump();

    expect(find.byKey(const ValueKey('proposed-path-KRH-CSP-3')), findsNothing);
  });

  // The three tests below describe a "Get directions" prompt that is not built
  // yet, so they are skipped until it is.
  testWidgets('shows in-building navigation prompt when near a target', (
    tester,
  ) async {
    await pumpApp(tester);
    repository.emitLocation(userLocation(46.0466, -118.3888));
    await pumpLocationUpdate(tester);

    expect(find.text('You are near your destination.'), findsOneWidget);
    expect(find.text('Get directions'), findsOneWidget);
  }, skip: true);

  testWidgets('tapping directions button starts navigation', (tester) async {
    await pumpApp(tester);
    repository.emitLocation(userLocation(46.0466, -118.3888));
    await pumpLocationUpdate(tester);

    await tester.tap(find.text('Get directions'));
    await tester.pump();

    expect(find.text('Navigating to your destination...'), findsOneWidget);
  }, skip: true);

  testWidgets(
    'shows in-building starting-location prompt when first entering',
    (tester) async {
      await pumpApp(tester);
      repository.emitLocation(userLocation(46.0466, -118.3888));
      await pumpLocationUpdate(tester);

      expect(
        find.text('You are starting near a target location.'),
        findsOneWidget,
      );
      expect(find.text('Get directions'), findsOneWidget);
    },
    skip: true,
  );
}
