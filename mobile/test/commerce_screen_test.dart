import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eurotrex/core/localization/app_localizations.dart';
import 'package:eurotrex/features/commerce/domain/commerce_config.dart';
import 'package:eurotrex/features/commerce/presentation/commerce_controller.dart';
import 'package:eurotrex/features/commerce/presentation/commerce_screens.dart';
import 'package:eurotrex/features/elevation/domain/route_point.dart';
import 'package:eurotrex/features/elevation/presentation/elevation_controller.dart';
import 'package:eurotrex/features/map/domain/offline_map_state.dart';
import 'package:eurotrex/features/map/presentation/offline_map_controller.dart';
import 'commerce_controller_test.dart' show FakePurchases, FakeCustomerAuth;

const _points = [
  RoutePoint(
    pointIndex: 0,
    lat: 34.8,
    lng: 32.8,
    altitudeM: 10,
    distanceKm: 0,
    reverseDistanceKm: 1,
  ),
];

class _Offline extends OfflineMapController {
  int downloads = 0, deletes = 0;
  bool failDownload = false;
  Completer<void>? finishDownload;
  @override
  Future<void> download(List<RoutePoint> points) async {
    downloads++;
    state = const AsyncData(
      OfflineMapState.downloading(progress: .5, completedBytes: 1024),
    );
    if (finishDownload != null) await finishDownload!.future;
    state = AsyncData(
      failDownload
          ? const OfflineMapState.failed(
              'The offline map could not be downloaded. Check your connection and try again.',
              failure: OfflineMapFailure.download,
            )
          : const OfflineMapState.ready(completedBytes: 2048),
    );
  }

  @override
  Future<void> delete() async {
    deletes++;
    state = const AsyncData(OfflineMapState.notDownloaded());
  }

  @override
  Future<OfflineMapState> build() async =>
      const OfflineMapState.notDownloaded();
}

class _UnavailablePurchases extends FakePurchases {
  bool unavailable = true;
  @override
  Future<void> configure(String? customerId) async {
    if (unavailable) throw Exception('offline');
    await super.configure(customerId);
  }
}

class _Elevation extends ElevationController {
  @override
  Future<List<RoutePoint>> build() async => [];
}

void main() {
  late CommerceController controller;
  late FakePurchases purchases;
  late FakeCustomerAuth auth;
  late _Offline offline;
  setUp(() async {
    offline = _Offline();
    purchases = FakePurchases();
    auth = FakeCustomerAuth();
    controller = CommerceController(
      config: const CommerceConfig(enabled: true, apiKey: 'fake'),
      purchases: purchases,
      auth: auth,
      readEmail: () async => null,
      saveEmail: (_) async {},
      salesAllowed: () async => true,
    );
    await controller.start();
  });
  tearDown(() => controller.dispose());
  Widget app(Widget screen) => ProviderScope(
    overrides: [
      commerceProvider.overrideWithValue(controller),
      offlineMapProvider.overrideWith(() => offline),
      elevationProvider.overrideWith(_Elevation.new),
    ],
    child: MaterialApp(
      localizationsDelegates: const [AppLocalizations.delegate],
      home: screen,
    ),
  );

  testWidgets(
    'paywall shows store price and requires confirmation before restore',
    (tester) async {
      await tester.pumpWidget(
        app(const OfflineMapScreen(trailId: 'cyprus-e4', points: _points)),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Buy & download'),
        findsOneWidget,
        reason: tester
            .widgetList<Text>(find.byType(Text))
            .map((text) => text.data)
            .join(' | '),
      );
      expect(find.text('€9.99'), findsOneWidget);
      expect(find.text('One-time purchase'), findsOneWidget);
      await tester.ensureVisible(find.text('Restore purchases'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Restore purchases'));
      await tester.pumpAndSettle();
      expect(purchases.restores, 0);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(purchases.restores, 0);
      await tester.ensureVisible(find.text('Restore purchases'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Restore purchases'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Restore purchases'));
      await tester.pumpAndSettle();
      expect(purchases.restores, 1);
      expect(find.text('Download map'), findsOneWidget);
      expect(offline.downloads, 0);
      expect(find.text('Buy & download'), findsNothing);
    },
  );
  testWidgets('email UI explains sent state and completes the pending link', (
    tester,
  ) async {
    await tester.pumpWidget(app(const AccountPurchasesScreen()));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'hiker@example.test');
    await tester.tap(find.text('Send sign-in link'));
    await tester.pumpAndSettle();
    expect(
      find.text('Check your email and open the sign-in link on this device.'),
      findsOneWidget,
    );
    controller.receiveLink(
      Uri.parse('https://eurotrex.firebaseapp.com/__/auth/links?test=1'),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Complete sign-in'));
    await tester.pumpAndSettle();
    expect(find.text('hiker@example.test'), findsOneWidget);
    expect(controller.account, isNotNull);
    expect(purchases.restores, 0);
  });
  testWidgets('paywall remains readable on a narrow phone with larger text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      app(
        const MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(1.5)),
          child: OfflineMapScreen(trailId: 'cyprus-e4', points: _points),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
  testWidgets('buy starts download and shows progress on the same screen', (
    tester,
  ) async {
    offline.finishDownload = Completer<void>();
    await tester.pumpWidget(
      app(const OfflineMapScreen(trailId: 'cyprus-e4', points: _points)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Buy & download'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(purchases.purchases, 1);
    expect(auth.sends, 0);
    expect(offline.downloads, 1);
    expect(find.byType(OfflineMapScreen), findsOneWidget);
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.text('Downloading offline map'), findsOneWidget);
    expect(find.text('50% · 1.0 KB'), findsOneWidget);
    offline.finishDownload!.complete();
    await tester.pumpAndSettle();
    expect(find.text('Offline map downloaded'), findsOneWidget);
    expect(find.text('Remove offline map'), findsOneWidget);
  });

  testWidgets('cancelled purchase never starts downloading', (tester) async {
    purchases.purchaseFailure = const CommerceFailure('Purchase cancelled.');
    await tester.pumpWidget(
      app(const OfflineMapScreen(trailId: 'cyprus-e4', points: _points)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Buy & download'));
    await tester.pumpAndSettle();
    expect(offline.downloads, 0);
    expect(find.text('Purchase cancelled.'), findsOneWidget);
    expect(find.text('Buy & download'), findsOneWidget);
  });

  testWidgets('unconfirmed purchase never starts downloading', (tester) async {
    purchases.grantOnPurchase = false;
    await tester.pumpWidget(
      app(const OfflineMapScreen(trailId: 'cyprus-e4', points: _points)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Buy & download'));
    await tester.pumpAndSettle();
    expect(offline.downloads, 0);
    expect(
      find.text(
        'The purchase could not be confirmed. Check purchases before trying again.',
      ),
      findsOneWidget,
    );
  });

  testWidgets(
    'download retry does not buy again and removal needs confirmation',
    (tester) async {
      offline.failDownload = true;
      await tester.pumpWidget(
        app(const OfflineMapScreen(trailId: 'cyprus-e4', points: _points)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Buy & download'));
      await tester.pumpAndSettle();
      expect(purchases.purchases, 1);
      expect(offline.downloads, 1);
      offline.failDownload = false;
      await tester.tap(find.text('Download map'));
      await tester.pumpAndSettle();
      expect(purchases.purchases, 1);
      expect(offline.downloads, 2);
      await tester.tap(find.text('Remove offline map'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(offline.deletes, 0);
      await tester.tap(find.text('Remove offline map'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
      await tester.pumpAndSettle();
      expect(offline.deletes, 1);
      expect(find.text('Download map'), findsOneWidget);
    },
  );

  testWidgets('optional email expands inline without a second screen', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(const OfflineMapScreen(trailId: 'cyprus-e4', points: _points)),
    );
    await tester.pumpAndSettle();
    final email = find.widgetWithText(OutlinedButton, 'Continue with email');
    await tester.ensureVisible(email);
    await tester.tap(email);
    await tester.pumpAndSettle();
    expect(find.byType(AccountPurchasesScreen), findsNothing);
    await tester.enterText(find.byType(TextField), 'hiker@example.test');
    await tester.ensureVisible(find.text('Send sign-in link'));
    await tester.tap(find.text('Send sign-in link'));
    await tester.pumpAndSettle();
    expect(auth.sends, 1);
    expect(purchases.purchases, 0);
    expect(
      find.text('Check your email and open the sign-in link on this device.'),
      findsOneWidget,
    );
  });
  testWidgets('retry recovers from an initially unavailable purchase service', (
    tester,
  ) async {
    controller.dispose();
    final gateway = _UnavailablePurchases();
    controller = CommerceController(
      config: const CommerceConfig(enabled: true, apiKey: 'fake'),
      purchases: gateway,
      auth: auth,
      readEmail: () async => null,
      saveEmail: (_) async {},
      salesAllowed: () async => true,
    );
    await controller.start();
    await tester.pumpWidget(
      app(const OfflineMapScreen(trailId: 'cyprus-e4', points: _points)),
    );
    await tester.pumpAndSettle();
    expect(find.text('This map is not available to buy yet.'), findsOneWidget);
    gateway.unavailable = false;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Buy & download'), findsOneWidget);
    expect(offline.downloads, 0);
  });
}
