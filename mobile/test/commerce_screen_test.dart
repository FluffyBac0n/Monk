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

class _Offline extends OfflineMapController {
  @override
  Future<OfflineMapState> build() async =>
      const OfflineMapState.notDownloaded();
}

class _Elevation extends ElevationController {
  @override
  Future<List<RoutePoint>> build() async => [];
}

void main() {
  late CommerceController controller;
  late FakePurchases purchases;
  late FakeCustomerAuth auth;
  setUp(() async {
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
      offlineMapProvider.overrideWith(_Offline.new),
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
        app(const Scaffold(body: TrailPurchaseSheet(trailId: 'cyprus-e4'))),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Buy as guest · €9.99'),
        findsOneWidget,
        reason: tester
            .widgetList<Text>(find.byType(Text))
            .map((text) => text.data)
            .join(' | '),
      );
      await tester.tap(find.text('Restore purchases'));
      await tester.pumpAndSettle();
      expect(purchases.restores, 0);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(purchases.restores, 0);
      await tester.tap(find.text('Restore purchases'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Restore purchases'));
      await tester.pumpAndSettle();
      expect(purchases.restores, 1);
      expect(find.text('Download map'), findsOneWidget);
      expect(find.text('Buy as guest · €9.99'), findsNothing);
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
          child: Scaffold(body: TrailPurchaseSheet(trailId: 'cyprus-e4')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
