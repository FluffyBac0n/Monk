import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:eurotrex/main.dart' as app;
import 'package:eurotrex/app.dart';
import 'package:eurotrex/core/database/app_database.dart';
import 'package:eurotrex/core/database/database_provider.dart';
import 'package:eurotrex/core/legal/legal_consent.dart';
import 'package:eurotrex/core/legal/legal_consent_controller.dart';
import 'package:eurotrex/features/trails/presentation/selected_trail.dart';
import 'package:eurotrex/features/stages/data/stage_repository.dart';
import 'package:eurotrex/features/stages/presentation/stages_controller.dart';
import 'package:eurotrex/features/elevation/data/elevation_repository.dart';
import 'package:eurotrex/features/map/presentation/map_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mapbox_maps_flutter/mapbox_maps_flutter.dart';

class _Accepted extends LegalConsentController {
  @override
  LegalConsentState build() => const LegalConsentState.resolved(
    promptSeen: true,
    accepted: true,
    acceptedVersion: currentLegalTermsVersion,
  );
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'live imported Germany and Cyprus stay separate and render their trails',
    (tester) async {
      await app.main();
      final database = AppDatabase();
      final firestore = FirebaseFirestore.instance;
      final stages = StageRepository(database: database, firestore: firestore);
      final routes = ElevationRepository(
        database: database,
        firestore: firestore,
      );
      for (final id in ['cyprus-e4', 'germany-e4']) {
        final loadedStages = await stages
            .sync(id)
            .timeout(const Duration(seconds: 60));
        final loadedRoute = await routes
            .sync(id)
            .timeout(const Duration(seconds: 60));
        expect(loadedStages.length, id == 'germany-e4' ? 50 : 123);
        expect(loadedRoute.length, id == 'germany-e4' ? 21219 : 23107);
        for (var i = 1; i < loadedStages.length; i++) {
          expect(
            loadedStages[i].accumulatedDistanceKm!,
            greaterThanOrEqualTo(loadedStages[i - 1].accumulatedDistanceKm!),
          );
        }
        if (id == 'germany-e4') {
          expect(loadedStages.first.name, 'Austrian border near Hittisau');
          expect(loadedRoute.first.lat, closeTo(47.4782, .001));
        } else {
          expect(loadedRoute.first.lat, lessThan(36));
        }
      }
      final container = ProviderContainer(
        overrides: [
          firebaseReadyProvider.overrideWithValue(true),
          appDatabaseProvider.overrideWithValue(database),
          legalConsentProvider.overrideWith(_Accepted.new),
        ],
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const EuroTrexApp(),
        ),
      );
      await tester.pumpAndSettle(
        const Duration(milliseconds: 100),
        EnginePhase.sendSemanticsUpdate,
        const Duration(seconds: 30),
      );
      final catalogue = await container.read(publishedTrailsProvider.future);
      expect(catalogue.take(2).map((t) => t.id), ['cyprus-e4', 'germany-e4']);
      final germany = find.byKey(
        const ValueKey('explore-trail-button-germany-e4'),
      );
      await tester.scrollUntilVisible(
        germany,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(germany);
      await tester.pumpAndSettle(
        const Duration(milliseconds: 100),
        EnginePhase.sendSemanticsUpdate,
        const Duration(seconds: 30),
      );
      expect(container.read(selectedTrailIdProvider), 'germany-e4');
      expect(find.text('Germany-E4'), findsOneWidget);
      expect(await container.read(stagesProvider.future), hasLength(50));
      expect(container.read(selectedTrailProvider).startName, 'Hittisau');
      expect(tester.takeException(), isNull);
      final navigator = tester.state<NavigatorState>(
        find.byType(Navigator).first,
      );
      unawaited(
        navigator.push(
          MaterialPageRoute<void>(builder: (_) => const MapScreen()),
        ),
      );
      for (var i = 0; i < 15; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(find.byType(MapWidget), findsOneWidget);
      expect(find.textContaining('GERMANY-E4'), findsWidgets);
      expect(tester.takeException(), isNull);
      navigator.pop();
      await tester.pumpAndSettle();
      navigator.pop();
      await tester.pumpAndSettle();
      final cyprus = find.byKey(
        const ValueKey('explore-trail-button-cyprus-e4'),
      );
      await tester.scrollUntilVisible(
        cyprus,
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      final cyprusCard = find.byKey(
        const ValueKey('trail-card-surface-cyprus-e4'),
      );
      expect(
        find.descendant(of: cyprusCard, matching: find.text('OFFLINE TRAIL')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: cyprusCard, matching: find.text('20367 m')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: cyprusCard, matching: find.text('20349 m')),
        findsOneWidget,
      );
      await tester.tap(cyprus);
      await tester.pumpAndSettle();
      expect(container.read(selectedTrailIdProvider), 'cyprus-e4');
      expect(await container.read(stagesProvider.future), hasLength(123));
      expect(find.text('Cyprus-E4'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
    },
    skip: !const bool.fromEnvironment('MULTI_TRAIL_LIVE_SMOKE'),
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
