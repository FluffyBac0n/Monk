import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:eurotrex/features/commerce/data/customer_auth.dart';
import 'package:eurotrex/features/commerce/data/purchase_gateway.dart';
import 'package:eurotrex/features/commerce/domain/commerce_config.dart';
import 'package:eurotrex/features/commerce/presentation/commerce_controller.dart';

class FakePurchases implements PurchaseGateway {
  String id = 'guest';
  final ownership = <String, Set<String>>{};
  bool failRefresh = false, grantOnPurchase = true;
  int purchases = 0, restores = 0, configurations = 0;
  int guests = 0;
  Completer<void>? checkout;
  CommerceFailure? purchaseFailure;
  @override
  Future<void> configure(String? customerId) async {
    configurations++;
    await identify(customerId);
  }

  @override
  Future<void> identify(String? customerId) async {
    if (customerId != null) {
      id = customerId;
    } else if (!id.startsWith('guest')) {
      id = 'guest-${++guests}';
    }
  }

  @override
  Future<PurchaseAccess> access() async {
    if (failRefresh) throw Exception('offline');
    return PurchaseAccess(id, {...?ownership[id]});
  }

  @override
  Future<PurchaseOffer> offer(TrailProduct product) async =>
      const PurchaseOffer('€9.99', 'package');
  @override
  Future<void> purchase(PurchaseOffer offer) async {
    purchases++;
    if (checkout != null) await checkout!.future;
    if (purchaseFailure != null) throw purchaseFailure!;
    if (grantOnPurchase) ownership[id] = {'trail_cyprus_e4'};
  }

  @override
  Future<void> restore() async {
    restores++;
    ownership[id] = {'trail_cyprus_e4'};
  }

  @override
  void listen(void Function() listener) {}
  @override
  void dispose() {}
}

class FakeCustomerAuth implements CustomerAuth {
  CustomerAccount? current;
  int sends = 0, registrations = 0;
  bool refuseDelete = false;
  bool deletionPending = false;
  Exception? linkFailure;
  Completer<CustomerAccount>? linkCompletion;
  @override
  Future<CustomerAccount?> initialize() async => current;
  @override
  bool acceptsLink(Uri uri) => uri.host == 'eurotrex.firebaseapp.com';
  @override
  Future<CustomerAccount> completeLink(String email, Uri uri) async {
    if (linkCompletion != null) return current = await linkCompletion!.future;
    if (linkFailure != null) throw linkFailure!;
    return current = CustomerAccount('customer-$email', email);
  }

  @override
  Future<void> sendLink(String email) async {
    sends++;
  }

  @override
  Future<void> signOut() async {
    current = null;
  }

  @override
  Future<void> register() async {
    registrations++;
  }

  @override
  Future<bool> deleteAccount() async {
    if (refuseDelete) {
      throw const CommerceFailure(
        'Open a fresh email link before deleting your account.',
      );
    }
    current = null;
    return !deletionPending;
  }
}

void main() {
  late FakePurchases purchases;
  late FakeCustomerAuth auth;
  late CommerceController controller;
  String? savedEmail;
  var allowSales = true;
  setUp(() {
    purchases = FakePurchases();
    auth = FakeCustomerAuth();
    savedEmail = null;
    allowSales = true;
    controller = CommerceController(
      config: const CommerceConfig(enabled: true, apiKey: 'test'),
      purchases: purchases,
      auth: auth,
      readEmail: () async => savedEmail,
      saveEmail: (value) async {
        savedEmail = value;
      },
      salesAllowed: () async => allowSales,
    );
  });
  tearDown(() => controller.dispose());
  const offer = PurchaseOffer('€9.99', 'package');
  final link = Uri.parse(
    'https://eurotrex.firebaseapp.com/__/auth/links?test=1',
  );

  test(
    'disabled commerce preserves free downloads and does not configure SDKs',
    () async {
      final disabled = CommerceController(
        config: const CommerceConfig(enabled: false, apiKey: ''),
        purchases: purchases,
        auth: auth,
        readEmail: () async => null,
        saveEmail: (_) async {},
        salesAllowed: () async => false,
      );
      expect(await disabled.canDownload('cyprus-e4'), isTrue);
      expect(purchases.configurations, 0);
      disabled.dispose();
    },
  );
  test(
    'a completed purchase unlocks only its trail and re-download does not charge again',
    () async {
      await controller.start();
      expect(await controller.canDownload('cyprus-e4'), isFalse);
      expect(await controller.buy('cyprus-e4', offer), isTrue);
      expect(controller.owns('other-trail'), isFalse);
      expect(await controller.canDownload('cyprus-e4'), isTrue);
      expect(await controller.buy('cyprus-e4', offer), isTrue);
      expect(purchases.purchases, 1);
    },
  );
  test(
    'payment callbacks without an entitlement never unlock a download',
    () async {
      purchases.grantOnPurchase = false;
      await controller.start();
      expect(await controller.buy('cyprus-e4', offer), isFalse);
      expect(await controller.canDownload('cyprus-e4'), isFalse);
    },
  );
  for (final error in [
    'Purchase cancelled.',
    'Payment is pending. Your map will unlock when the store confirms it.',
  ]) {
    test('$error does not unlock', () async {
      purchases.purchaseFailure = CommerceFailure(error);
      await controller.start();
      expect(await controller.buy('cyprus-e4', offer), isFalse);
      expect(controller.message, error);
      expect(controller.owns('cyprus-e4'), isFalse);
    });
  }
  test(
    'single-flight purchase prevents double taps and identity changes mid-checkout',
    () async {
      await controller.start();
      purchases.checkout = Completer<void>();
      final buying = controller.buy('cyprus-e4', offer);
      await Future<void>.delayed(Duration.zero);
      expect(await controller.buy('cyprus-e4', offer), isFalse);
      expect(await controller.signOut(), isFalse);
      purchases.checkout!.complete();
      await buying;
      expect(purchases.purchases, 1);
    },
  );
  test('pause-sales does not disable restores or existing ownership', () async {
    await controller.start();
    allowSales = false;
    expect(await controller.buy('cyprus-e4', offer), isFalse);
    expect(purchases.purchases, 0);
    expect(await controller.restore(), isTrue);
    expect(await controller.canDownload('cyprus-e4'), isTrue);
  });
  test(
    'cached ownership survives connectivity failure, explicit revocation removes it',
    () async {
      await controller.start();
      await controller.buy('cyprus-e4', offer);
      purchases.failRefresh = true;
      expect(await controller.canDownload('cyprus-e4'), isTrue);
      purchases.failRefresh = false;
      purchases.ownership.clear();
      await controller.refresh();
      expect(controller.owns('cyprus-e4'), isFalse);
    },
  );
  test(
    'guest sign-in does not silently restore or share ownership with another account',
    () async {
      await controller.start();
      await controller.buy('cyprus-e4', offer);
      controller.receiveLink(link);
      expect(await controller.completeLink('first@example.test'), isTrue);
      expect(controller.account?.uid, 'customer-first@example.test');
      expect(controller.owns('cyprus-e4'), isFalse);
      expect(purchases.restores, 0);
      await controller.restore();
      await controller.signOut();
      expect(controller.owns('cyprus-e4'), isFalse);
      controller.receiveLink(link);
      await controller.completeLink('second@example.test');
      expect(controller.owns('cyprus-e4'), isFalse);
      expect(purchases.restores, 1);
    },
  );
  test(
    'email links validate input, throttle sends and discard stored email on success',
    () async {
      await controller.start();
      expect(await controller.sendLink('bad'), isFalse);
      expect(await controller.sendLink(' hiker@example.test '), isTrue);
      expect(savedEmail, 'hiker@example.test');
      expect(await controller.sendLink('hiker@example.test'), isFalse);
      expect(auth.sends, 1);
      controller.receiveLink(Uri.parse('https://untrusted.test/link'));
      expect(controller.pendingLink, isNull);
      controller.receiveLink(link);
      await controller.completeLink('hiker@example.test');
      expect(savedEmail, isNull);
      expect(controller.pendingLink, isNull);
    },
  );
  test(
    'invalid link returns to sending a replacement and preserves email',
    () async {
      savedEmail = 'hiker@example.test';
      await controller.start();
      controller.receiveLink(link);
      auth.linkFailure = const InvalidSignInLinkFailure();
      expect(await controller.completeLink('hiker@example.test'), isFalse);
      expect(controller.pendingLink, isNull);
      expect(controller.pendingEmail, 'hiker@example.test');
      expect(savedEmail, 'hiker@example.test');
      expect(controller.account, isNull);
      expect(await controller.sendLink('hiker@example.test'), isTrue);
      expect(auth.sends, 1);
      auth.linkFailure = null;
      controller.receiveLink(link.replace(query: 'test=replacement'));
      expect(await controller.completeLink('hiker@example.test'), isTrue);
      expect(controller.account?.email, 'hiker@example.test');
      expect(savedEmail, isNull);
    },
  );

  test('transient sign-in failure retains the link for retry', () async {
    await controller.start();
    controller.receiveLink(link);
    auth.linkFailure = Exception('network unavailable');
    expect(await controller.completeLink('hiker@example.test'), isFalse);
    expect(controller.pendingLink, link);
    auth.linkFailure = null;
    expect(await controller.completeLink('hiker@example.test'), isTrue);
  });

  test(
    'a failing old sign-in attempt does not discard a newly received link',
    () async {
      await controller.start();
      controller.receiveLink(link);
      auth.linkCompletion = Completer<CustomerAccount>();
      final attempt = controller.completeLink('hiker@example.test');
      final replacement = link.replace(query: 'test=replacement');
      controller.receiveLink(replacement);
      auth.linkCompletion!.completeError(const InvalidSignInLinkFailure());
      expect(await attempt, isFalse);
      expect(controller.pendingLink, replacement);
    },
  );

  test(
    'fresh-auth rejection preserves account and ownership for retry',
    () async {
      auth.current = const CustomerAccount('customer', 'hiker@example.test');
      purchases.ownership['customer'] = {'trail_cyprus_e4'};
      await controller.start();
      auth.refuseDelete = true;
      expect(await controller.deleteAccount(), isFalse);
      expect(controller.account, isNotNull);
      expect(controller.owns('cyprus-e4'), isTrue);
      auth.refuseDelete = false;
      expect(await controller.deleteAccount(), isTrue);
      expect(controller.account, isNull);
      expect(controller.owns('cyprus-e4'), isFalse);
      expect(
        controller.message,
        'Account deleted. Store purchases are not refunded.',
      );
    },
  );

  test('queued deletion signs out without claiming completion', () async {
    auth.current = const CustomerAccount('customer', 'hiker@example.test');
    purchases.ownership['customer'] = {'trail_cyprus_e4'};
    await controller.start();
    auth.deletionPending = true;
    expect(await controller.deleteAccount(), isTrue);
    expect(controller.account, isNull);
    expect(auth.current, isNull);
    expect(controller.owns('cyprus-e4'), isFalse);
    expect(
      controller.message,
      'Account deletion requested. It will finish automatically. Store purchases are not refunded.',
    );
  });
}
