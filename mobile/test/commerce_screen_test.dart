import 'package:eurotrex/features/commerce/data/customer_auth.dart';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:eurotrex/features/commerce/presentation/commerce_legal_screen.dart';
import 'package:eurotrex/features/commerce/presentation/commerce_legal_content.g.dart';
import 'package:eurotrex/features/settings/presentation/settings_screen.dart';
import 'package:eurotrex/features/stages/presentation/stages_controller.dart';
import 'package:eurotrex/features/stages/domain/stage.dart';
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

class _ScreenPurchases extends FakePurchases {
  bool grantOnRestore = true;
  @override
  Future<void> restore() async {
    if (grantOnRestore) return super.restore();
    restores++;
  }
}

class _Stages extends StagesController {
  @override
  Future<List<TrailStage>> build() async => [];
}

class _Elevation extends ElevationController {
  @override
  Future<List<RoutePoint>> build() async => [];
}

void main() {
  setUpAll(() async {
    if (Platform.isAndroid || Platform.isIOS) return;
    final loader = FontLoader('Roboto');
    for (final weight in ['Regular', 'Bold']) {
      loader.addFont(
        File(
          'test/fixtures/fonts/Roboto-$weight.ttf',
        ).readAsBytes().then((bytes) => ByteData.sublistView(bytes)),
      );
    }
    await loader.load();
  });
  late CommerceController controller;
  late _ScreenPurchases purchases;
  late FakeCustomerAuth auth;
  late _Offline offline;
  setUp(() async {
    offline = _Offline();
    purchases = _ScreenPurchases();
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
  Widget app(Widget screen, {TargetPlatform? platform}) => ProviderScope(
    overrides: [
      commerceProvider.overrideWithValue(controller),
      commerceConfigProvider.overrideWithValue(controller.config),
      stagesProvider.overrideWith(_Stages.new),
      offlineMapProvider.overrideWith(() => offline),
      elevationProvider.overrideWith(_Elevation.new),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(platform: platform),
      localizationsDelegates: const [AppLocalizations.delegate],
      home: screen,
    ),
  );

  testWidgets('empty restore is shown only after an explicit restore', (
    tester,
  ) async {
    controller.message = 'No purchases found for this store account.';
    purchases.grantOnRestore = false;
    await tester.pumpWidget(
      app(const OfflineMapScreen(trailId: 'cyprus-e4', points: _points)),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('No purchases found for this store account.'),
      findsNothing,
    );
    final restore = find.byKey(const ValueKey('restore-purchases-link'));
    await tester.ensureVisible(restore);
    await tester.tap(restore);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Restore purchases'));
    await tester.pumpAndSettle();
    expect(purchases.restores, 1);
    expect(
      find.descendant(
        of: find.byType(SnackBar),
        matching: find.text('No purchases found for this store account.'),
      ),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(
      find.text('No purchases found for this store account.'),
      findsNothing,
    );
  });

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets('purchase details and compact button on $platform', (
      tester,
    ) async {
      await tester.pumpWidget(
        app(
          const OfflineMapScreen(trailId: 'cyprus-e4', points: _points),
          platform: platform,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Full route · Paphos ⇄ Larnaca'), findsOneWidget);
      expect(find.byKey(const ValueKey('offline-map-size')), findsNothing);
      expect(
        find.text(
          platform == TargetPlatform.iOS
              ? 'Billed via App Store'
              : 'Billed via Google Play',
        ),
        findsNothing,
      );
      final buy = find.byKey(const ValueKey('download-offline-map'));
      expect(
        find.descendant(of: buy, matching: find.byType(Icon)),
        findsNothing,
      );
      expect(tester.getSize(buy).width, lessThan(250));
      expect(tester.getSize(buy).height, greaterThanOrEqualTo(48));
      final price = find.byKey(const ValueKey('offline-map-store-price'));
      final label = find.text('One-time purchase');
      expect(tester.getRect(label).bottom, lessThan(tester.getRect(price).top));
      expect(tester.getRect(price).bottom, lessThan(tester.getRect(buy).top));
      expect(tester.getCenter(price).dx, closeTo(tester.getCenter(buy).dx, .1));
      expect(tester.widget<Text>(price).textAlign, TextAlign.center);
      expect(tester.widget<Text>(label).textAlign, TextAlign.center);
    });
  }

  testWidgets(
    'settings group order and removing a download preserves purchase',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      purchases.ownership[purchases.id] = {'trail_cyprus_e4'};
      await controller.refresh();
      await tester.pumpWidget(app(const SettingsScreen()));
      await tester.pumpAndSettle();
      expect(find.text('Walking preferences'), findsOneWidget);
      final speed = find.byKey(const ValueKey('daily-speed-settings'));
      final direction = find.byKey(const ValueKey('trail-direction-settings'));
      final language = find.byKey(const ValueKey('language-settings-card'));
      final units = find.byKey(const ValueKey('measurement-settings-card'));
      final downloads = find.byKey(
        const ValueKey('downloads-storage-settings'),
      );
      final account = find.byKey(const ValueKey('account-purchases-settings'));
      for (final pair in [
        [account, speed],
        [speed, direction],
        [direction, language],
        [language, units],
        [units, downloads],
      ]) {
        expect(
          tester.getTopLeft(pair[0]).dy,
          lessThan(tester.getTopLeft(pair[1]).dy),
        );
      }
      await offline.download(_points);
      await tester.pumpAndSettle();
      final remove = find.byKey(const Key('settings-delete-offline-maps'));
      await tester.ensureVisible(remove);
      await tester.pumpAndSettle();
      await tester.tap(remove);
      await tester.pumpAndSettle();
      expect(find.text('Remove download?'), findsOneWidget);
      expect(find.text(purchasedMapRemovalMessage), findsOneWidget);
      await tester.tap(find.byKey(const Key('confirm-delete-offline-maps')));
      await tester.pumpAndSettle();
      expect(offline.deletes, 1);
      expect(controller.owns('cyprus-e4'), isTrue);
      expect(find.text('Purchased · Not downloaded'), findsOneWidget);
      expect(find.text('Download again'), findsOneWidget);
    },
  );

  for (final document in ['terms', 'privacy']) {
    testWidgets(
      '$document remains readable on a small screen with large text',
      (tester) async {
        tester.view.physicalSize = const Size(320, 568);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          app(
            MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(2)),
              child: CommerceLegalScreen(
                document: document,
                onManageAccount: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        for (final paragraph in commerceLegalParagraphs[document]!) {
          await tester.ensureVisible(find.text(paragraph));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
        final contact = find.widgetWithText(TextButton, 'info@eurotrex.eu');
        await tester.ensureVisible(contact);
        await tester.pumpAndSettle();
        expect(contact.hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'purchase terms and privacy open natively and return to checkout',
    (tester) async {
      await tester.pumpWidget(
        app(const OfflineMapScreen(trailId: 'cyprus-e4', points: _points)),
      );
      await tester.pumpAndSettle();
      for (final entry in {'Terms': 'terms', 'Privacy': 'privacy'}.entries) {
        final link = find.widgetWithText(TextButton, entry.key);
        await tester.scrollUntilVisible(link, 250);
        await tester.pumpAndSettle();
        await tester.tap(link);
        await tester.pumpAndSettle();
        expect(find.byType(CommerceLegalScreen), findsOneWidget);
        for (final paragraph in commerceLegalParagraphs[entry.value]!) {
          expect(find.text(paragraph), findsOneWidget);
        }
        if (entry.value == 'privacy') {
          final accountLink = find.widgetWithText(
            TextButton,
            'Account & purchases',
          );
          await tester.ensureVisible(accountLink);
          await tester.pumpAndSettle();
          await tester.tap(accountLink);
          await tester.pumpAndSettle();
          expect(find.byType(AccountPurchasesScreen), findsOneWidget);
          await tester.pageBack();
          await tester.pumpAndSettle();
        }
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.byType(OfflineMapScreen), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
      expect(offline.downloads, 0);
    },
  );

  testWidgets(
    'paywall shows store price and requires confirmation before restore',
    (tester) async {
      await tester.pumpWidget(
        app(const OfflineMapScreen(trailId: 'cyprus-e4', points: _points)),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Buy now'),
        findsOneWidget,
        reason: tester
            .widgetList<Text>(find.byType(Text))
            .map((text) => text.data)
            .join(' | '),
      );
      expect(find.text('€9.99'), findsOneWidget);
      expect(find.text('One-time purchase'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('restore-purchases-link')),
        200,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('restore-purchases-link')));
      await tester.pumpAndSettle();
      expect(purchases.restores, 0);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(purchases.restores, 0);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('restore-purchases-link')),
        200,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('restore-purchases-link')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Restore purchases'));
      await tester.pumpAndSettle();
      expect(purchases.restores, 1);
      expect(find.text('Download again'), findsOneWidget);
      expect(offline.downloads, 0);
      expect(find.text('Buy now'), findsNothing);
    },
  );
  for (final inPurchaseSheet in [false, true]) {
    testWidgets(
      'expired email link allows replacement in ${inPurchaseSheet ? "purchase sheet" : "account page"}',
      (tester) async {
        controller.pendingEmail = 'hiker@example.test';
        controller.receiveLink(
          Uri.parse(
            'https://eurotrex.firebaseapp.com/__/auth/links?test=expired',
          ),
        );
        auth.linkFailure = const InvalidSignInLinkFailure();
        await tester.pumpWidget(
          app(
            inPurchaseSheet
                ? const OfflineMapScreen(trailId: 'cyprus-e4', points: _points)
                : const AccountPurchasesScreen(),
          ),
        );
        await tester.pumpAndSettle();
        if (inPurchaseSheet) {
          final options = find.byKey(
            const ValueKey('purchase-account-options'),
          );
          await tester.ensureVisible(options);
          await tester.tap(options);
          await tester.pumpAndSettle();
        }
        await tester.ensureVisible(find.text('Complete sign-in'));
        await tester.tap(find.text('Complete sign-in'));
        await tester.pumpAndSettle();
        expect(find.text('Complete sign-in'), findsNothing);
        if (!inPurchaseSheet) {
          await tester.drag(find.byType(ListView), const Offset(0, 500));
          await tester.pumpAndSettle();
        }
        expect(
          find.text(
            'This sign-in link is invalid or has expired. Request a new link.',
          ),
          findsOneWidget,
        );
        expect(
          tester.widget<TextField>(find.byType(TextField)).controller!.text,
          'hiker@example.test',
        );
        final resend = find.text('Send sign-in link');
        await tester.ensureVisible(resend);
        await tester.tap(resend);
        await tester.pumpAndSettle();
        expect(auth.sends, 1);
        if (!inPurchaseSheet) {
          await tester.drag(find.byType(ListView), const Offset(0, 500));
          await tester.pumpAndSettle();
        }
        expect(
          find.text(
            'Check your email and open the sign-in link on this device.',
          ),
          findsOneWidget,
        );
        expect(purchases.purchases, 0);
        expect(offline.downloads, 0);
      },
    );
  }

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
  for (final pending in [false, true]) {
    testWidgets(
      'account deletion shows ${pending ? "pending" : "completed"} state',
      (tester) async {
        controller.receiveLink(
          Uri.parse(
            'https://eurotrex.firebaseapp.com/__/auth/links?test=delete',
          ),
        );
        await controller.completeLink('hiker@example.test');
        auth.deletionPending = pending;
        await tester.pumpWidget(app(const AccountPurchasesScreen()));
        await tester.pumpAndSettle();
        final delete = find.text('Delete account');
        await tester.scrollUntilVisible(delete, 200);
        await tester.tap(delete);
        await tester.pumpAndSettle();
        // No deletion before the operator confirms the dialog.
        expect(controller.account, isNotNull);
        await tester.tap(find.widgetWithText(FilledButton, 'Delete account'));
        await tester.pumpAndSettle();
        await tester.drag(find.byType(ListView).first, const Offset(0, 1400));
        await tester.pumpAndSettle();
        expect(
          find.text(
            pending
                ? 'Account deletion requested. It will finish automatically. Store purchases are not refunded.'
                : 'Account deleted. Store purchases are not refunded.',
          ),
          findsOneWidget,
        );
        expect(controller.account, isNull);
        expect(find.text('Delete account'), findsNothing);
        expect(purchases.purchases, 0);
        expect(offline.deletes, 0);
      },
    );
  }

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
  for (final scenario in [
    (size: const Size(320, 568), scale: 1.0),
    (size: const Size(360, 640), scale: 1.0),
    (size: const Size(320, 640), scale: 1.0),
    (size: const Size(360, 740), scale: 1.0),
    (size: const Size(320, 640), scale: 1.5),
  ]) {
    testWidgets(
      'price and checkout fit without scrolling at ${scenario.size} / ${scenario.scale}',
      (tester) async {
        tester.view.physicalSize = scenario.size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          app(
            MediaQuery(
              data: MediaQueryData(
                size: scenario.size,
                padding: const EdgeInsets.only(top: 32, bottom: 24),
                textScaler: TextScaler.linear(scenario.scale),
              ),
              child: const OfflineMapScreen(
                trailId: 'cyprus-e4',
                points: _points,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final button = find.byKey(const ValueKey('download-offline-map'));
        final price = find.byKey(const ValueKey('offline-map-store-price'));
        expect(find.text('View maps offline*'), findsOneWidget);
        final directionsNote = find.byKey(
          const ValueKey('offline-directions-note'),
        );
        expect(directionsNote, findsOneWidget);
        if (scenario.scale == 1.0) {
          expect(
            tester.getRect(directionsNote).bottom,
            lessThan(tester.getRect(price).top),
          );
        }
        expect(price, findsOneWidget);
        expect(
          tester.getRect(price).bottom,
          lessThan(tester.getRect(button).top),
        );
        expect(
          tester.getRect(button).bottom,
          lessThanOrEqualTo(scenario.size.height - 24),
        );
        expect(button.hitTestable(), findsOneWidget);
        expect(
          tester.getRect(find.text('Terms')).top,
          greaterThanOrEqualTo(tester.getRect(button).bottom),
        );
        expect(find.text('Billed via App Store'), findsNothing);
        expect(find.text('Billed via Google Play'), findsNothing);
        if (scenario.scale == 1.0) {
          final scroll = tester.state<ScrollableState>(
            find.byType(Scrollable).first,
          );
          expect(
            scroll.position.maxScrollExtent,
            0,
            reason: 'The complete purchase page must fit without scrolling',
          );
          for (final label in [
            'Restore',
            'Sign in with email',
            'Terms',
            'Privacy',
          ]) {
            final link = find.text(label);
            expect(
              link.hitTestable(),
              findsOneWidget,
              reason: '$label must fit without scrolling',
            );
            expect(
              tester.getRect(link).bottom,
              lessThanOrEqualTo(scenario.size.height - 24),
            );
          }
          expect(
            tester.getRect(find.text('Terms')).bottom,
            lessThanOrEqualTo(scenario.size.height - 24),
          );
        }
        expect(tester.takeException(), isNull);
        // The initial viewport must expose a working action, without ensureVisible.
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(purchases.purchases, 1);
        expect(offline.downloads, 1);
      },
    );
  }
  testWidgets('buy starts download and shows progress on the same screen', (
    tester,
  ) async {
    offline.finishDownload = Completer<void>();
    await tester.pumpWidget(
      app(const OfflineMapScreen(trailId: 'cyprus-e4', points: _points)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Buy now'));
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
    expect(find.text('Remove download'), findsOneWidget);
  });

  testWidgets('cancelled purchase never starts downloading', (tester) async {
    purchases.purchaseFailure = const CommerceFailure('Purchase cancelled.');
    await tester.pumpWidget(
      app(const OfflineMapScreen(trailId: 'cyprus-e4', points: _points)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Buy now'));
    await tester.pumpAndSettle();
    expect(offline.downloads, 0);
    expect(find.text('Purchase cancelled.'), findsOneWidget);
    expect(find.text('Buy now'), findsOneWidget);
  });

  testWidgets('unconfirmed purchase never starts downloading', (tester) async {
    purchases.grantOnPurchase = false;
    await tester.pumpWidget(
      app(const OfflineMapScreen(trailId: 'cyprus-e4', points: _points)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Check purchases'), findsNothing);
    await tester.tap(find.text('Buy now'));
    await tester.pumpAndSettle();
    expect(offline.downloads, 0);
    expect(
      find.text(
        'The purchase could not be confirmed. Check purchases before trying again.',
      ),
      findsOneWidget,
    );
    final options = find.byKey(const ValueKey('purchase-account-options'));
    await tester.scrollUntilVisible(options, 200);
    await tester.pumpAndSettle();
    await tester.tap(options);
    await tester.pumpAndSettle();
    final check = find.widgetWithText(TextButton, 'Check purchases');
    await tester.ensureVisible(check);
    await tester.pumpAndSettle();
    await tester.tap(check);
    await tester.pumpAndSettle();
    expect(check, findsOneWidget);
    expect(offline.downloads, 0);
    purchases.ownership[purchases.id] = {'trail_cyprus_e4'};
    await tester.ensureVisible(check);
    await tester.pumpAndSettle();
    await tester.tap(check);
    await tester.pumpAndSettle();
    expect(find.text('Check purchases'), findsNothing);
    await tester.tap(
      find.byKey(const ValueKey('close-purchase-account-options')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Download again'), findsOneWidget);
    expect(purchases.purchases, 1);
  });

  testWidgets(
    'download retry does not buy again and removal needs confirmation',
    (tester) async {
      offline.failDownload = true;
      await tester.pumpWidget(
        app(const OfflineMapScreen(trailId: 'cyprus-e4', points: _points)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Buy now'));
      await tester.pumpAndSettle();
      expect(purchases.purchases, 1);
      expect(offline.downloads, 1);
      offline.failDownload = false;
      await tester.tap(find.text('Download again'));
      await tester.pumpAndSettle();
      expect(purchases.purchases, 1);
      expect(offline.downloads, 2);
      await tester.tap(find.text('Remove download'));
      await tester.pumpAndSettle();
      expect(find.text(purchasedMapRemovalMessage), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(offline.deletes, 0);
      await tester.tap(find.text('Remove download'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Remove download'));
      await tester.pumpAndSettle();
      expect(offline.deletes, 1);
      expect(controller.owns('cyprus-e4'), isTrue);
      expect(find.text('Purchased · Not downloaded'), findsOneWidget);
      expect(find.text('Download again'), findsOneWidget);
      expect(find.text('Buy now'), findsNothing);
      await tester.tap(find.text('Download again'));
      await tester.pumpAndSettle();
      expect(offline.downloads, 3);
      expect(purchases.purchases, 1);
    },
  );

  testWidgets('account sheet signs in and returns to checkout', (tester) async {
    await tester.pumpWidget(
      app(const OfflineMapScreen(trailId: 'cyprus-e4', points: _points)),
    );
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(
      find.text(
        'Optional. Sign in to use your purchases on iPhone and Android.',
      ),
      findsNothing,
    );
    final email = find.byKey(const ValueKey('purchase-account-options'));
    await tester.scrollUntilVisible(email, 200);
    await tester.pumpAndSettle();
    await tester.tap(email);
    await tester.pumpAndSettle();
    expect(find.byType(AccountPurchasesScreen), findsNothing);
    expect(find.byType(BottomSheet), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'hiker@example.test');
    await tester.ensureVisible(find.text('Send sign-in link'));
    await tester.tap(find.text('Send sign-in link'));
    await tester.pumpAndSettle();
    expect(auth.sends, 1);
    expect(
      find.text('Check your email and open the sign-in link on this device.'),
      findsOneWidget,
    );
    controller.receiveLink(
      Uri.parse('https://eurotrex.firebaseapp.com/__/auth/links?test=1'),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Complete sign-in'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Complete sign-in'));
    await tester.pumpAndSettle();
    expect(find.text('hiker@example.test'), findsOneWidget);
    expect(find.text('Manage account'), findsWidgets);
    final switchAccount = find.byKey(const ValueKey('switch-purchase-account'));
    await tester.ensureVisible(switchAccount);
    await tester.tap(switchAccount);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(controller.account?.email, 'hiker@example.test');
    await tester.tap(switchAccount);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Sign out'));
    await tester.pumpAndSettle();
    expect(controller.account, isNull);
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('hiker@example.test'), findsNothing);
    expect(offline.deletes, 0);
    expect(purchases.restores, 0);
    await tester.enterText(find.byType(TextField), 'another@example.test');
    await tester.ensureVisible(find.text('Send sign-in link'));
    await tester.tap(find.text('Send sign-in link'));
    await tester.pumpAndSettle();
    // Switching accounts preserves the existing resend cooldown.
    expect(
      find.text('Please wait a minute before requesting another link.'),
      findsOneWidget,
    );
    expect(auth.sends, 1);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'another@example.test',
    );
    await tester.tap(
      find.byKey(const ValueKey('close-purchase-account-options')),
    );
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.byType(OfflineMapScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('account sheet remains usable with keyboard on a narrow phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpWidget(
      app(const OfflineMapScreen(trailId: 'cyprus-e4', points: _points)),
    );
    await tester.pumpAndSettle();
    final options = find.byKey(const ValueKey('purchase-account-options'));
    await tester.scrollUntilVisible(options, 200);
    await tester.pumpAndSettle();
    await tester.tap(options);
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byType(TextField));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'hiker@example.test');
    final send = find.text('Send sign-in link');
    await tester.ensureVisible(send);
    await tester.pumpAndSettle();
    expect(tester.getBottomRight(send).dy, lessThanOrEqualTo(360));
    expect(tester.takeException(), isNull);
    expect(auth.sends, 0);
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
    expect(find.text('Buy now'), findsOneWidget);
    expect(offline.downloads, 0);
  });
}
