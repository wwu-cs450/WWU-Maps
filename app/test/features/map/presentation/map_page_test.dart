import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wwu_maps_app/features/location/domain/models/location_exception.dart';
import 'package:wwu_maps_app/features/map/presentation/map_page.dart';
import 'package:wwu_maps_app/features/search/domain/models/room_query.dart';
import 'package:wwu_maps_app/features/search/presentation/cubit/search_cubit.dart';
import 'package:wwu_maps_app/features/search/presentation/cubit/search_state.dart';
import 'package:wwu_maps_app/main.dart';

import '../../../mocks/mock_floor_plan_repository.dart';
import '../../../mocks/mock_location_repository.dart';
import '../../../mocks/mock_room_repository.dart';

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

    testWidgets('submits the room when Enter is pressed', (tester) async {
      await pumpApp(tester);

      await tester.enterText(find.byType(SearchBar), ' 101 ');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();

      expect(
        searchState(tester),
        const SearchSubmitted(RoomQuery(roomNumber: '101')),
      );
    });

    testWidgets('submits the room when the search button is tapped', (
      tester,
    ) async {
      await pumpApp(tester);

      await tester.enterText(find.byType(SearchBar), '101');
      await tester.tap(find.byTooltip('Search'));
      await tester.pump();

      expect(
        searchState(tester),
        const SearchSubmitted(RoomQuery(roomNumber: '101')),
      );
    });

    testWidgets('does not submit blank text', (tester) async {
      await pumpApp(tester);

      await tester.enterText(find.byType(SearchBar), '   ');
      await tester.tap(find.byTooltip('Search'));
      await tester.pump();

      expect(searchState(tester), const SearchIdle());
    });

    testWidgets('says when the room does not exist', (tester) async {
      await pumpApp(tester);

      await tester.enterText(find.byType(SearchBar), '999');
      await tester.tap(find.byTooltip('Search'));
      await tester.pump();

      expect(find.text("Room KRH 999 doesn't exist"), findsOneWidget);
    });

    testWidgets('hides the not found message when the text changes', (
      tester,
    ) async {
      await pumpApp(tester);

      await tester.enterText(find.byType(SearchBar), '999');
      await tester.tap(find.byTooltip('Search'));
      await tester.pump();
      await tester.enterText(find.byType(SearchBar), '99');
      await tester.pump();

      expect(find.text("Room KRH 999 doesn't exist"), findsNothing);
    });
  });

  testWidgets('draws the KRH-CSP floor 3 plan', (tester) async {
    await pumpApp(tester);
    await tester.pump();

    expect(floorPlans.requests, [('KRH-CSP', 3)]);
    expect(find.byKey(const ValueKey('floor-plan-KRH-CSP-3')), findsOneWidget);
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
      // The initial path only runs on floor 3.
      expect(
        find.byKey(const ValueKey('proposed-path-KRH-CSP-3')),
        findsNothing,
      );
    });
  });

  testWidgets('draws the initial optimal path on the active floor', (
    tester,
  ) async {
    await pumpApp(tester);
    await tester.pump();

    expect(
      find.byKey(const ValueKey('proposed-path-KRH-CSP-3')),
      findsOneWidget,
    );
  });
}
