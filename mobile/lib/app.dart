import 'features/reports/data/report_sync.dart';
import 'features/commerce/presentation/commerce_link_listener.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'core/localization/app_localizations.dart';
import 'core/legal/legal_consent_controller.dart';
import 'core/settings/app_settings_controller.dart';
import 'core/theme/eurotrex_palette.dart';
import 'features/legal/presentation/legal_disclaimer_screen.dart';
import 'features/trails/presentation/trails_screen.dart';

final firebaseReadyProvider = Provider<bool>((ref) => false);

class EuroTrexApp extends ConsumerWidget {
  const EuroTrexApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(firebaseReadyProvider)) ref.watch(reportSyncProvider);
    final settings = ref.watch(appSettingsProvider);
    final legalConsent = ref.watch(legalConsentProvider);
    return MaterialApp(
      navigatorKey: commerceNavigatorKey,
      builder: (context, child) => CommerceLinkListener(child: child!),
      onGenerateTitle: (context) => context.l10n.t('EUROTREX'),
      debugShowCheckedModeBanner: false,
      locale: Locale(settings.language.code),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: EurotrexPalette.blue,
          brightness: Brightness.light,
        ).copyWith(primary: EurotrexPalette.blue, onPrimary: Colors.white),
        scaffoldBackgroundColor: const Color(0xFFF4F2EC),
        useMaterial3: true,
        cardTheme: const CardThemeData(margin: EdgeInsets.zero),
        appBarTheme: const AppBarTheme(
          centerTitle: false,
          backgroundColor: EurotrexPalette.navy,
          foregroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
            textStyle: const TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
      ),
      themeMode: ThemeMode.light,
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: EurotrexPalette.blue,
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: legalConsent.isLoading
          ? const LegalLoadingScreen()
          : legalConsent.requiresInitialPrompt
          ? const LegalDisclaimerScreen(isInitialPrompt: true)
          : const TrailsScreen(),
    );
  }
}
