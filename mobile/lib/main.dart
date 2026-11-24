import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:app_links/app_links.dart';
import 'features/commerce/domain/commerce_config.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mapbox_maps_flutter/mapbox_maps_flutter.dart';

import 'app.dart';
import 'core/firebase/app_check_config.dart';
import 'features/map/presentation/map_screen.dart';
import 'firebase_options.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (CommerceConfig.environment.enabled) AppLinks();

  if (mapboxAccessToken.isNotEmpty) {
    MapboxOptions.setAccessToken(mapboxAccessToken);
  }

  var firebaseReady = false;
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
    firebaseReady = true;
    await FirebaseAppCheck.instance.activate(
      providerAndroid: androidAppCheckProviderForBuild(
        isDebugBuild: kDebugMode,
        debugToken: kDebugMode
            ? const String.fromEnvironment(
                'FIREBASE_APP_CHECK_ANDROID_DEBUG_TOKEN',
              )
            : '',
      ),
      providerApple: appleAppCheckProviderForBuild(
        isDebugBuild: kDebugMode,
        debugToken: kDebugMode
            ? const String.fromEnvironment('FIREBASE_APP_CHECK_IOS_DEBUG_TOKEN')
            : '',
      ),
    );
  } on FirebaseException {
    // Native Firebase configuration is intentionally added per environment.
  }

  runApp(
    ProviderScope(
      overrides: [firebaseReadyProvider.overrideWithValue(firebaseReady)],
      child: const EuroTrexApp(),
    ),
  );
}
