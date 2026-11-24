import 'package:flutter/services.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

import '../domain/commerce_config.dart';

class PurchaseAccess {
  const PurchaseAccess(this.customerId, this.entitlements);
  final String customerId;
  final Set<String> entitlements;
}

class PurchaseOffer {
  const PurchaseOffer(this.price, this.handle);
  final String price;
  final Object handle;
}

abstract interface class PurchaseGateway {
  Future<void> configure(String? customerId);
  Future<PurchaseAccess> access();
  Future<PurchaseOffer> offer(TrailProduct product);
  Future<void> purchase(PurchaseOffer offer);
  Future<void> restore();
  Future<void> identify(String? customerId);
  void listen(void Function() listener);
  void dispose();
}

class RevenueCatGateway implements PurchaseGateway {
  RevenueCatGateway(this.config);
  final CommerceConfig config;
  CustomerInfoUpdateListener? _listener;

  @override
  Future<void> configure(String? customerId) async {
    if (config.apiKey.isEmpty) {
      throw const CommerceFailure('Purchases are not available yet.');
    }
    await Purchases.setLogLevel(LogLevel.error);
    if (!await Purchases.isConfigured) {
      await Purchases.configure(
        PurchasesConfiguration(config.apiKey)..appUserID = customerId,
      );
    }
    await identify(customerId);
  }

  @override
  Future<void> identify(String? customerId) async {
    if (customerId == null) {
      if (!await Purchases.isAnonymous) await Purchases.logOut();
    } else if (await Purchases.appUserID != customerId) {
      await Purchases.logIn(customerId);
    }
  }

  @override
  Future<PurchaseAccess> access() async {
    final id = await Purchases.appUserID;
    final info = await Purchases.getCustomerInfo();
    if (await Purchases.appUserID != id) {
      throw const CommerceFailure('Please check your purchases again.');
    }
    return PurchaseAccess(id, {
      for (final entry in info.entitlements.active.entries)
        if ((!entry.value.isSandbox || config.allowSandbox) &&
            entry.value.verification != VerificationResult.failed)
          entry.key,
    });
  }

  @override
  Future<PurchaseOffer> offer(TrailProduct product) async {
    final offering = (await Purchases.getOfferings()).all['default'];
    final packages = offering?.availablePackages ?? <Package>[];
    for (final package in packages) {
      if (package.identifier == product.packageId &&
          package.storeProduct.identifier.split(':').first ==
              product.productId) {
        return PurchaseOffer(package.storeProduct.priceString, package);
      }
    }
    throw const CommerceFailure('This map is not available to buy yet.');
  }

  @override
  Future<void> purchase(PurchaseOffer offer) async {
    try {
      await Purchases.purchase(PurchaseParams.package(offer.handle as Package));
    } on PlatformException catch (error) {
      final code = PurchasesErrorHelper.getErrorCode(error);
      if (code == PurchasesErrorCode.purchaseCancelledError) {
        throw const CommerceFailure('Purchase cancelled.');
      }
      if (code == PurchasesErrorCode.paymentPendingError) {
        throw const CommerceFailure(
          'Payment is pending. Your map will unlock when the store confirms it.',
        );
      }
      throw const CommerceFailure(
        'The purchase could not be confirmed. Check purchases before trying again.',
      );
    }
  }

  @override
  Future<void> restore() async {
    await Purchases.restorePurchases();
  }

  @override
  void listen(void Function() listener) {
    _listener = (_) => listener();
    Purchases.addCustomerInfoUpdateListener(_listener!);
  }

  @override
  void dispose() {
    if (_listener != null) {
      Purchases.removeCustomerInfoUpdateListener(_listener!);
    }
  }
}
