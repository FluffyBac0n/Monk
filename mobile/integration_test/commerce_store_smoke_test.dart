import 'package:eurotrex/features/commerce/data/purchase_gateway.dart';
import 'package:eurotrex/features/commerce/domain/commerce_config.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

// Opt-in test against the configured store, not fake billing. Does not purchase
// or restore anything, change Firebase, or enable sales. Use a disposable device.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const enabled = bool.fromEnvironment('COMMERCE_STORE_SMOKE');
  final gateway = RevenueCatGateway(CommerceConfig.environment);

  testWidgets('live RevenueCat connection and Cyprus E4 store product', (
    tester,
  ) async {
    expect(CommerceConfig.environment.apiKey, isNotEmpty);
    try {
      await gateway.configure(null).timeout(const Duration(seconds: 45));
      final access = await gateway.access().timeout(
        const Duration(seconds: 45),
      );
      expect(access.customerId, isNotEmpty);
      debugPrint(
        'STORE_SMOKE: RevenueCat connection and customer lookup passed',
      );
      final product = trailProducts['cyprus-e4']!;
      final offerings = await Purchases.getOfferings().timeout(
        const Duration(seconds: 60),
      );
      final packages =
          offerings.all['default']?.availablePackages ?? <Package>[];
      for (final package in packages) {
        debugPrint(
          'STORE_SMOKE: available package=${package.identifier} '
          'product=${package.storeProduct.identifier} '
          'price=${package.storeProduct.priceString}',
        );
      }
      expect(
        packages.any(
          (package) =>
              package.identifier == product.packageId &&
              package.storeProduct.identifier == product.productId,
        ),
        isTrue,
        reason:
            'default must contain package ${product.packageId} linked to '
            '${product.productId}',
      );
      final offer = await gateway
          .offer(product)
          .timeout(const Duration(seconds: 60));
      final package = offer.handle as Package;
      expect(package.identifier, product.packageId);
      expect(package.storeProduct.identifier, product.productId);
      expect(offer.price, isNotEmpty);
      expect(package.storeProduct.price, greaterThan(0));
      debugPrint(
        'STORE_SMOKE: offering=default package=${package.identifier} '
        'product=${package.storeProduct.identifier} price=${offer.price}',
      );
    } finally {
      gateway.dispose();
    }
  }, skip: !enabled);
}
