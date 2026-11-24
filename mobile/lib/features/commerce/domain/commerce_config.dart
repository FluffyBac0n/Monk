import 'package:flutter/foundation.dart';

/// Store identifiers are shared across both apps in the same RevenueCat project.
const trailProducts = <String, TrailProduct>{
  'cyprus-e4': TrailProduct(
    trailId: 'cyprus-e4',
    name: 'Cyprus E4',
    entitlement: 'trail_cyprus_e4',
    packageId: 'cyprus_e4',
    productId: 'cyprus_e4_offline',
  ),
};

class TrailProduct {
  const TrailProduct({
    required this.trailId,
    required this.name,
    required this.entitlement,
    required this.packageId,
    required this.productId,
  });
  final String trailId, name, entitlement, packageId, productId;
}

class CommerceConfig {
  const CommerceConfig({
    required this.enabled,
    required this.apiKey,
    this.allowSandbox = false,
  });
  final bool enabled;
  final String apiKey;
  final bool allowSandbox;

  static CommerceConfig get environment => CommerceConfig(
    enabled: const bool.fromEnvironment('COMMERCE_ENABLED'),
    apiKey:
        !kReleaseMode &&
            const String.fromEnvironment('REVENUECAT_TEST_KEY').isNotEmpty
        ? const String.fromEnvironment('REVENUECAT_TEST_KEY')
        : defaultTargetPlatform == TargetPlatform.iOS
        ? const String.fromEnvironment('REVENUECAT_IOS_KEY')
        : defaultTargetPlatform == TargetPlatform.android
        ? const String.fromEnvironment('REVENUECAT_ANDROID_KEY')
        : '',
    allowSandbox: const bool.fromEnvironment('REVENUECAT_ALLOW_SANDBOX'),
  );
}

class CommerceFailure implements Exception {
  const CommerceFailure(this.message);

  /// Localizable message; never expose SDK errors or authentication links.
  final String message;
}
