import 'dart:async';
import 'dart:io';

import 'package:eurotrex/core/database/app_database.dart';
import 'package:eurotrex/core/location/device_location.dart';
import 'package:eurotrex/features/map/data/poi_directions_service.dart';
import 'package:eurotrex/features/map/domain/poi_directions.dart';
import 'package:eurotrex/features/reports/data/report_store.dart';
import 'package:eurotrex/features/reports/data/report_sync.dart';
import 'package:eurotrex/features/reports/presentation/report_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart' as geo;
import 'package:integration_test/integration_test.dart';

// Run only on a disposable iOS/Android simulator with location permission granted
// and a periodic GPS fix near 34.8900, 32.8700. No Firebase services are used.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  final platform = Platform.isIOS ? 'iOS' : 'Android';
  const permissionDenied = bool.fromEnvironment('GPS_PERMISSION_DENIED');
  if (const bool.fromEnvironment('GPS_SERVICES_DISABLED') || permissionDenied) {
    testWidgets(
      '$platform GPS unavailable: report remains editable and retryable',
      (tester) async {
        expect(
          await geo.Geolocator.isLocationServiceEnabled(),
          permissionDenied,
        );
        if (permissionDenied) {
          expect(
            await geo.Geolocator.checkPermission(),
            geo.LocationPermission.deniedForever,
          );
        }
        final container = ProviderContainer();
        addTearDown(container.dispose);
        await expectLater(
          container.read(deviceLocationReaderProvider)(),
          throwsA(
            permissionDenied
                ? isA<LocationPermissionDeniedException>()
                : isA<LocationServicesDisabledException>(),
          ),
        );
        await expectLater(
          PoiDirectionsService(accessToken: 'unused-no-network').locate(),
          throwsA(
            isA<DirectionsException>().having(
              (e) => e.failure,
              'failure',
              permissionDenied
                  ? DirectionsFailure.permissionDenied
                  : DirectionsFailure.locationDisabled,
            ),
          ),
        );
        final store = ReportStore(AppDatabase());
        final draft = ReportDraft(
          id: 'gps-disabled-${DateTime.now().microsecondsSinceEpoch}',
          trailId: 'gps-regression',
          createdAt: DateTime.now().toUtc(),
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: [reportStoreProvider.overrideWithValue(store)],
            child: MaterialApp(
              home: ReportScreen(trailId: draft.trailId, draft: draft),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Use GPS'));
        await tester.tap(find.text('Use GPS'));
        await tester.pumpAndSettle();
        expect(
          find.text(
            'Location is unavailable. Choose the problem location on the map or enter coordinates.',
          ),
          findsOneWidget,
        );
        final button = tester.widget<OutlinedButton>(
          find.ancestor(
            of: find.text('Use GPS'),
            matching: find.byWidgetPredicate((w) => w is OutlinedButton),
          ),
        );
        expect(button.onPressed, isNotNull);
        expect(find.text('Choose on map'), findsOneWidget);
        final description = find.byWidgetPredicate(
          (w) =>
              w is TextField &&
              w.decoration?.labelText == 'What is the problem?',
        );
        await tester.ensureVisible(description);
        await tester.enterText(description, 'Editable without GPS');
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
        expect(draft.description, 'Editable without GPS');
        await SystemChrome.setPreferredOrientations(
          [],
        ).timeout(const Duration(seconds: 3));
        expect(tester.takeException(), isNull);
      },
    );
    return;
  }

  testWidgets(
    '$platform GPS: repeated fixes and stream teardown stay responsive',
    (tester) async {
      expect(Platform.isAndroid || Platform.isIOS, isTrue);
      expect(await geo.Geolocator.isLocationServiceEnabled(), isTrue);
      expect(
        await geo.Geolocator.checkPermission(),
        anyOf(geo.LocationPermission.whileInUse, geo.LocationPermission.always),
      );
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final read = container.read(deviceLocationReaderProvider);
      final directions = PoiDirectionsService(accessToken: 'unused-no-network');
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: Text('GPS regression'))),
      );
      final timestamps = <DateTime>{};
      DateTime? previousFix;

      for (var cycle = 0; cycle < 12; cycle++) {
        final streamed = Completer<geo.Position>();
        final subscription =
            geo.Geolocator.getPositionStream(
              locationSettings: const geo.LocationSettings(
                accuracy: geo.LocationAccuracy.high,
                distanceFilter: 0,
              ),
            ).listen(
              (position) {
                if (!streamed.isCompleted &&
                    (previousFix == null ||
                        position.timestamp.isAfter(previousFix))) {
                  streamed.complete(position);
                }
              },
              onError: (Object error, StackTrace stack) {
                if (!streamed.isCompleted) streamed.completeError(error, stack);
              },
            );
        try {
          // Exercise the report reader and directions reader while map-style
          // continuous tracking is active. One-shot completion must not kill it.
          // Apple keeps one completion callback for one-shot requests. Exercise
          // sequential user actions there while the map stream stays active;
          // Android additionally supports concurrent one-shot requests.
          final fixes = Platform.isAndroid
              ? await Future.wait([
                  read(),
                  read(),
                ]).timeout(const Duration(seconds: 20))
              : [await read(), await read()];
          for (final fix in fixes) {
            expect(fix.latitude, closeTo(34.89, .002));
            expect(fix.longitude, closeTo(32.87, .002));
            expect(fix.accuracyM, inInclusiveRange(0, 100));
          }
          final origin = await directions.locate();
          expect(origin.latitude, closeTo(34.89, .002));
          final position = await streamed.future.timeout(
            const Duration(seconds: 15),
          );
          timestamps.add(position.timestamp);
          previousFix = position.timestamp;
          expect(position.latitude, closeTo(34.89, .002));
        } finally {
          await subscription.cancel().timeout(const Duration(seconds: 5));
        }
        // This uses the native platform handler. A Dart timer alone would
        // miss the original ANR, which blocked the Android main thread, not Dart.
        await SystemChrome.setPreferredOrientations(
          [],
        ).timeout(const Duration(seconds: 3));
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.takeException(), isNull);
      }
      expect(
        timestamps.length,
        greaterThan(1),
        reason: 'Receive fresh GPS fixes, not only cached data',
      );
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );

  testWidgets(
    '$platform report: repeated GPS refresh, editing and durable draft',
    (tester) async {
      final store = ReportStore(AppDatabase());
      final sync = ReportSync(store, enabled: false);
      addTearDown(sync.dispose);
      var draft = ReportDraft(
        id: 'native-gps-regression-${DateTime.now().microsecondsSinceEpoch}',
        trailId: 'gps-regression',
        createdAt: DateTime.now().toUtc(),
      );
      for (var cycle = 0; cycle < 3; cycle++) {
        await tester.pumpWidget(
          ProviderScope(
            key: ValueKey(cycle),
            overrides: [
              reportStoreProvider.overrideWithValue(store),
              reportSyncProvider.overrideWithValue(sync),
            ],
            child: MaterialApp(
              home: ReportScreen(trailId: draft.trailId, draft: draft),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Use GPS'));
        await tester.tap(find.text('Use GPS'));
        for (var i = 0; i < 100; i++) {
          await tester.pump(const Duration(milliseconds: 200));
          final button = tester.widget<OutlinedButton>(
            find.ancestor(
              of: find.text('Use GPS'),
              matching: find.byWidgetPredicate(
                (widget) => widget is OutlinedButton,
              ),
            ),
          );
          if (button.onPressed != null) break;
        }
        expect(draft.latitude, closeTo(34.89, .002));
        expect(draft.longitude, closeTo(32.87, .002));
        expect(draft.locationSource, 'gps');
        final description = find.byWidgetPredicate(
          (widget) =>
              widget is TextField &&
              widget.decoration?.labelText == 'What is the problem?',
        );
        await tester.ensureVisible(description);
        await tester.enterText(description, 'GPS regression draft $cycle');
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Save draft'));
        await tester.tap(find.text('Save draft'));
        await tester.pumpAndSettle();
        draft = (await ReportStore(
          AppDatabase(),
        ).all()).singleWhere((item) => item.id == draft.id);
        expect(draft.description, 'GPS regression draft $cycle');
        expect(draft.latitude, closeTo(34.89, .002));
        expect(draft.state, 'draft');
        await SystemChrome.setPreferredOrientations(
          [],
        ).timeout(const Duration(seconds: 3));
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
      }
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
