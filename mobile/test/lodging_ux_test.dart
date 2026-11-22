import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:eurotrex/core/database/database_provider.dart';
import 'package:eurotrex/features/accommodation/domain/lodging.dart';
import 'package:eurotrex/features/accommodation/domain/lodging_sort.dart';
import 'package:eurotrex/features/accommodation/presentation/accommodation_controller.dart';
import 'package:eurotrex/features/accommodation/presentation/accommodation_screen.dart';
import 'package:eurotrex/features/accommodation/presentation/lodging_map_filter_chip.dart';
import 'package:eurotrex/features/accommodation/presentation/lodging_preferences.dart';
import 'package:eurotrex/features/stages/domain/stage.dart';
import 'package:eurotrex/features/stages/presentation/stages_controller.dart';
import 'lodging_preferences_test.dart' show PreferencesDatabase;

const stageA = TrailStage(id: 'a', name: 'Stage A', sequence: 2, services: {});
const stageB = TrailStage(id: 'b', name: 'Stage B', sequence: 1, services: {});

class _Stages extends StagesController {
  @override
  Future<List<TrailStage>> build() async => [stageA, stageB];
}

List<Lodging> stays(int count) => [
  for (var i = 0; i < count; i++)
    Lodging(
      id: '$i',
      name: 'Stay $i',
      stageId: 'a',
      type: 'Hotel',
      priceMinEur: 20.0 + i,
      distanceFromTrailKm: i / 10,
      location: i == 1
          ? null
          : const LodgingLocation(latitude: 34.9, longitude: 32.9),
    ),
];
ProviderContainer containerFor(List<Lodging> lodgings) => ProviderContainer(
  overrides: [
    appDatabaseProvider.overrideWithValue(PreferencesDatabase()),
    stagesProvider.overrideWith(_Stages.new),
    lodgingsForStageProvider('a').overrideWith((ref) async => lodgings),
    lodgingsForStageProvider('b').overrideWith(
      (ref) async => [const Lodging(id: 'nearby', name: 'Nearby Stay')],
    ),
  ],
);
Widget app(ProviderContainer container, Widget home) =>
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(home: home),
    );

void main() {
  for (final scale in [1.0, 1.6, 2.2]) {
    testWidgets('lodging navigation fits at text scale $scale', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final container = containerFor(stays(3));
      addTearDown(container.dispose);
      await tester.pumpWidget(
        app(
          container,
          MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: const AccommodationScreen(stage: stageA),
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final label in ['Sort', 'Filter', 'Distance', 'Map', 'Elevation']) {
        final finder = find.text(label);
        final paragraph = tester.renderObject<RenderParagraph>(finder);
        expect(paragraph.didExceedMaxLines, false, reason: label);
        final fitted = tester.renderObject<RenderBox>(
          find.ancestor(of: finder, matching: find.byType(FittedBox)).first,
        );
        final paintedBottom = paragraph.localToGlobal(
          Offset(paragraph.size.width, paragraph.size.height),
        );
        final allowedBottom = fitted.localToGlobal(
          Offset(fitted.size.width, fitted.size.height),
        );
        expect(paintedBottom.dx, lessThanOrEqualTo(allowedBottom.dx + .01));
        expect(paintedBottom.dy, lessThanOrEqualTo(allowedBottom.dy + .01));
      }
      final bookmark = find.byKey(const ValueKey('save-lodging-0'));
      expect(tester.getSize(bookmark).width, greaterThanOrEqualTo(44));
      expect(tester.getSize(bookmark).height, greaterThanOrEqualTo(44));
      await tester.tap(bookmark);
      await tester.pumpAndSettle();
      expect(tester.widget<IconButton>(bookmark).isSelected, true);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'saved-only list and map filter chip share choices and clear without deleting bookmarks',
    (tester) async {
      final lodgings = stays(3);
      final container = containerFor(lodgings);
      addTearDown(container.dispose);
      await tester.pumpWidget(
        app(container, const AccommodationScreen(stage: stageA)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('save-lodging-0')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<IconButton>(find.byKey(const ValueKey('save-lodging-0')))
            .isSelected,
        true,
      );
      await tester.tap(find.byKey(const ValueKey('accommodation-filter')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('accommodation-saved-filter')),
      );
      await tester.ensureVisible(
        find.byKey(const ValueKey('accommodation-filter-apply')),
      );
      await tester.tap(
        find.byKey(const ValueKey('accommodation-filter-apply')),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('lodging-card-0')), findsOneWidget);
      expect(find.byKey(const ValueKey('lodging-card-2')), findsNothing);
      await tester.pumpWidget(
        app(
          container,
          Scaffold(body: LodgingMapFilterChip(lodgings: lodgings)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Filtered stays · 1'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('map-lodging-filter-chip')));
      await tester.pumpAndSettle();
      expect(find.text('Saved only'), findsOneWidget);
      expect(find.text('Maximum distance from trail'), findsOneWidget);
      await tester.ensureVisible(
        find.byKey(const ValueKey('accommodation-filter-clear')),
      );
      await tester.tap(
        find.byKey(const ValueKey('accommodation-filter-clear')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('map-lodging-filter-chip')),
        findsNothing,
      );
      expect(
        container
            .read(lodgingPreferencesProvider)
            .forTrail('cyprus-e4')
            .savedIds,
        {'0'},
      );
      // Sorting alone never presents a filtered-map indicator.
      await container
          .read(lodgingPreferencesProvider.notifier)
          .setSort('cyprus-e4', LodgingSort.priceLowToHigh);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('map-lodging-filter-chip')),
        findsNothing,
      );
    },
  );

  testWidgets(
    'reopening a stage restores list position and sorting; reset retains bookmarks',
    (tester) async {
      final container = containerFor(stays(30));
      addTearDown(container.dispose);
      container
          .read(lodgingPreferencesProvider.notifier)
          .setSort('cyprus-e4', LodgingSort.priceHighToLow);
      await tester.pumpWidget(
        app(
          container,
          Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const AccommodationScreen(stage: stageA),
                  ),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView), const Offset(0, -700));
      await tester.pumpAndSettle();
      final before = tester
          .widget<ListView>(find.byType(ListView))
          .controller!
          .offset;
      expect(before, greaterThan(400));
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<ListView>(find.byType(ListView)).controller!.offset,
        closeTo(before, 1),
      );
      expect(
        container.read(lodgingPreferencesProvider).forTrail('cyprus-e4').sort,
        LodgingSort.priceHighToLow,
      );
      await tester.tap(find.byKey(const ValueKey('accommodation-reset')));
      await tester.pumpAndSettle();
      expect(
        tester.widget<ListView>(find.byType(ListView)).controller!.offset,
        0,
      );
      expect(
        container.read(lodgingPreferencesProvider).forTrail('cyprus-e4').sort,
        LodgingSort.nearestTrail,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('empty lodging results link directly to adjacent stages', (
    tester,
  ) async {
    final container = containerFor([]);
    addTearDown(container.dispose);
    await tester.pumpWidget(
      app(container, const AccommodationScreen(stage: stageA)),
    );
    await tester.pumpAndSettle();
    expect(
      tester
          .getSize(find.byKey(const ValueKey('booking-com-stage-search')))
          .height,
      lessThanOrEqualTo(56),
    );
    await tester.tap(find.byKey(const ValueKey('accommodation-nearby-stages')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Stage B'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('accommodation-screen-b')),
      findsOneWidget,
    );
    expect(find.text('Nearby Stay'), findsOneWidget);
  });
}
