import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wwu_maps_app/features/map/presentation/floor_selector.dart';

void main() {
  late List<int> picked;

  setUp(() => picked = []);

  Future<void> pumpSelector(WidgetTester tester, {int selected = 2}) =>
      tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topRight,
              child: FloorSelector(
                levels: const [1, 2, 3],
                selected: selected,
                onSelected: picked.add,
              ),
            ),
          ),
        ),
      );

  Finder option(int level) => find.byKey(ValueKey('floor-option-$level'));

  testWidgets('shows a floor icon until tapped', (tester) async {
    await pumpSelector(tester);

    expect(find.byTooltip('Change floor'), findsOneWidget);
    expect(find.byIcon(Icons.layers_outlined), findsOneWidget);
    expect(find.text('1'), findsNothing);
    expect(find.text('2'), findsNothing);
    expect(find.text('3'), findsNothing);
    expect(find.bySemanticsLabel(RegExp('^Floor 2')), findsOneWidget);
  });

  testWidgets('expands into every floor, highest first', (tester) async {
    await pumpSelector(tester);

    await tester.tap(find.byTooltip('Change floor'));
    await tester.pumpAndSettle();

    double top(int level) => tester.getTopLeft(option(level)).dy;
    expect(top(3), lessThan(top(2)));
    expect(top(2), lessThan(top(1)));
    expect(
      tester.getSemantics(option(2)),
      isSemantics(label: 'Floor 2', isSelected: true),
    );
    expect(
      tester.getSemantics(option(3)),
      isSemantics(label: 'Floor 3', isSelected: false),
    );
  });

  testWidgets('expands downwards from the button', (tester) async {
    await pumpSelector(tester);
    final buttonTop = tester.getTopLeft(find.byTooltip('Change floor')).dy;

    await tester.tap(find.byTooltip('Change floor'));
    await tester.pumpAndSettle();

    expect(tester.getTopLeft(option(3)).dy, buttonTop);
  });

  testWidgets('picking a floor reports it and collapses', (tester) async {
    await pumpSelector(tester);

    await tester.tap(find.byTooltip('Change floor'));
    await tester.pumpAndSettle();
    await tester.tap(option(3));
    await tester.pumpAndSettle();

    expect(picked, [3]);
    expect(option(3), findsNothing);
    expect(find.byTooltip('Change floor'), findsOneWidget);
  });

  testWidgets('picking the selected floor just collapses', (tester) async {
    await pumpSelector(tester);

    await tester.tap(find.byTooltip('Change floor'));
    await tester.pumpAndSettle();
    await tester.tap(option(2));
    await tester.pumpAndSettle();

    expect(picked, isEmpty);
    expect(find.byTooltip('Change floor'), findsOneWidget);
  });

  testWidgets('tapping elsewhere collapses it', (tester) async {
    await pumpSelector(tester);

    await tester.tap(find.byTooltip('Change floor'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 500));
    await tester.pumpAndSettle();

    expect(picked, isEmpty);
    expect(option(1), findsNothing);
    expect(find.byTooltip('Change floor'), findsOneWidget);
  });
}
