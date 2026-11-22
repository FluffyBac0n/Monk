import 'dart:async';
import 'package:eurotrex/core/database/app_database.dart';
import 'package:eurotrex/core/localization/app_localizations.dart';
import 'package:eurotrex/core/localization/translations_reports.dart';
import 'package:eurotrex/features/reports/data/report_store.dart';
import 'package:eurotrex/features/reports/data/report_sync.dart';
import 'package:eurotrex/features/reports/presentation/report_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';

class MemoryReportStore extends ReportStore {
  MemoryReportStore() : super(AppDatabase());
  final drafts = <String, ReportDraft>{};
  @override
  Future<void> save(ReportDraft draft) async {
    drafts[draft.id] = ReportDraft.fromJson(draft.toJson());
  }

  @override
  Future<List<ReportDraft>> all() async => drafts.values.toList();
}

class OfflineReportSync extends ChangeNotifier implements ReportSync {
  @override
  void changed() => notifyListeners();
  @override
  Future<void> sync() async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class DelayedReportStore extends MemoryReportStore {
  Completer<void>? gate;
  bool fail = false;
  @override
  Future<void> save(ReportDraft draft) async {
    await gate?.future;
    if (fail) throw StateError('disk full');
    await super.save(draft);
  }
}

void main() {
  testWidgets(
    'validation identifies each field and scrolls to the first invalid one',
    (tester) async {
      final store = MemoryReportStore();
      final draft = ReportDraft(
        id: 'validation',
        trailId: 'cyprus-e4',
        createdAt: DateTime.utc(2026),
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
      Future<void> send() async {
        await tester.ensureVisible(find.text('Send report'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Send report'));
        await tester.pumpAndSettle();
      }

      final description = find.byWidgetPredicate(
        (w) =>
            w is TextField && w.decoration?.labelText == 'What is the problem?',
      );
      final email = find.byWidgetPredicate(
        (w) =>
            w is TextField &&
            w.decoration?.labelText == 'Email for follow-up (optional)',
      );
      await send();
      expect(find.text('Add a description of the problem.'), findsOneWidget);
      expect(tester.getTopLeft(description).dy, inInclusiveRange(50, 300));
      await tester.enterText(description, 'Broken sign');
      tester.testTextInput.hide();
      await tester.pumpAndSettle();
      await send();
      expect(find.text('Add a description of the problem.'), findsNothing);
      expect(
        find.byKey(const ValueKey('report-location-error')),
        findsOneWidget,
      );
      expect(
        tester
            .getTopLeft(find.byKey(const ValueKey('report-location-error')))
            .dy,
        inInclusiveRange(50, 350),
      );
      draft.latitude = 34.9;
      draft.longitude = 32.9;
      await tester.ensureVisible(email);
      await tester.enterText(email, 'invalid');
      tester.testTextInput.hide();
      await tester.pumpAndSettle();
      await send();
      expect(
        find.text('Enter a valid email or leave it empty.'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('report-location-error')), findsNothing);
      expect(tester.getTopLeft(email).dy, inInclusiveRange(50, 350));
    },
  );

  testWidgets(
    'draft saved appears only after a successful save and clears on failure',
    (tester) async {
      final store = DelayedReportStore()..gate = Completer<void>();
      final draft = ReportDraft(
        id: 'saving',
        trailId: 'cyprus-e4',
        createdAt: DateTime.utc(2026),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [reportStoreProvider.overrideWithValue(store)],
          child: MaterialApp(
            home: ReportScreen(trailId: draft.trailId, draft: draft),
          ),
        ),
      );
      final description = find.byWidgetPredicate(
        (w) =>
            w is TextField && w.decoration?.labelText == 'What is the problem?',
      );
      await tester.enterText(description, 'Broken sign');
      await tester.pump();
      expect(find.text('Saving draft…'), findsOneWidget);
      expect(find.text('Draft saved'), findsNothing);
      store.gate!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Draft saved'), findsOneWidget);
      expect(store.drafts[draft.id]!.description, 'Broken sign');
      store.fail = true;
      await tester.enterText(description, 'Updated description');
      await tester.pumpAndSettle();
      expect(find.text('Draft saved'), findsNothing);
      expect(
        find.text(
          'Your draft could not be saved. Please free some device storage.',
        ),
        findsOneWidget,
      );
      tester.testTextInput.hide();
      await tester.ensureVisible(find.text('Save draft'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save draft'));
      await tester.pumpAndSettle();
      expect(find.byType(ReportScreen), findsOneWidget);
      expect(find.text('Draft saved'), findsNothing);
      store.fail = false;
      await tester.ensureVisible(description);
      await tester.enterText(description, 'Saved after retry');
      await tester.pumpAndSettle();
      expect(find.text('Draft saved'), findsOneWidget);
      expect(
        find.text(
          'Your draft could not be saved. Please free some device storage.',
        ),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('empty drafts show their status only in the badge', (
    tester,
  ) async {
    final store = MemoryReportStore();
    final sync = OfflineReportSync();
    final draft = ReportDraft(
      id: 'empty-draft',
      trailId: 'cyprus-e4',
      createdAt: DateTime.utc(2026, 10, 14),
    );
    await store.save(draft);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          reportStoreProvider.overrideWithValue(store),
          reportSyncProvider.overrideWithValue(sync),
        ],
        child: const MaterialApp(home: MyReportsScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Draft'), findsOneWidget);
    expect(find.text('Continue draft'), findsOneWidget);
    draft.description = 'A broken sign near the junction';
    await store.save(draft);
    sync.changed();
    await tester.pumpAndSettle();
    expect(find.text('Draft'), findsOneWidget);
    expect(find.text(draft.description), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    sync.dispose();
  });

  test('report categories, states, and upload errors have translations', () {
    for (final locale in const ['de', 'es', 'it', 'fr']) {
      final keys = AppLocalizations.translationKeys(Locale(locale));
      expect(keys, containsAll(deReportTranslations.keys));
      expect(keys, containsAll(reportCategoryLabels.values));
      expect(keys, containsAll(reportAccessLabels.values));
      expect(keys, containsAll(reportStatusLabels.values));
      expect(keys, containsAll(reportErrorMessages));
      final l10n = AppLocalizations(Locale(locale));
      expect(l10n.t('Report trail problems'), isNot('Report trail problems'));
      expect(l10n.t('My reports'), isNot('My reports'));
    }
  });

  testWidgets('sending uses displayed GPS without a confirmation checkbox', (
    tester,
  ) async {
    PackageInfo.setMockInitialValues(
      appName: 'EuroTrex',
      packageName: 'com.eurotrex.e4',
      version: '1.0.0',
      buildNumber: '1',
      buildSignature: '',
    );
    final store = MemoryReportStore();
    final sync = OfflineReportSync();
    final draft = ReportDraft(
      id: 'gps-draft',
      trailId: 'cyprus-e4',
      createdAt: DateTime.utc(2026, 10, 7),
      description: 'Broken signpost',
      latitude: 34.89,
      longitude: 32.87,
    );
    const l10n = AppLocalizations(Locale('de'));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          reportStoreProvider.overrideWithValue(store),
          reportSyncProvider.overrideWithValue(sync),
        ],
        child: MaterialApp(
          locale: const Locale('de'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: ReportScreen(trailId: draft.trailId, draft: draft),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(l10n.t('Report trail problems')), findsOneWidget);
    expect(find.byType(CheckboxListTile), findsNothing);
    expect(find.textContaining('Reports are reviewed'), findsNothing);
    await tester.scrollUntilVisible(
      find.text(l10n.t('Send report')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text(l10n.t('Send report')));
    await tester.pumpAndSettle();
    expect(find.text(l10n.t('My reports')), findsOneWidget);
    expect(find.text(l10n.t('Waiting for connection')), findsOneWidget);
    final saved = store.drafts[draft.id]!;
    expect(saved.state, 'queued');
    expect(saved.locationConfirmed, isTrue);
    expect(saved.latitude, 34.89);
    expect(saved.longitude, 32.87);
    expect(saved.valid, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    sync.dispose();
  });
}
