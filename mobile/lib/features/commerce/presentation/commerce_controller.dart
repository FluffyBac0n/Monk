import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/database_provider.dart';
import '../data/customer_auth.dart';
import '../data/purchase_gateway.dart';
import '../domain/commerce_config.dart';

final commerceConfigProvider = Provider((ref) => CommerceConfig.environment);
final commerceProvider = Provider<CommerceController>((ref) {
  final config = ref.watch(commerceConfigProvider);
  final database = ref.read(appDatabaseProvider);
  final controller = CommerceController(
    config: config,
    purchases: RevenueCatGateway(config),
    auth: FirebaseCustomerAuth(),
    readEmail: () async =>
        (await database.readSettings())['commercePendingEmail'],
    saveEmail: (email) =>
        database.writeSetting('commercePendingEmail', email ?? ''),
    salesAllowed: () async =>
        (await FirebaseFirestore.instance
                .doc('commerceConfig/public')
                .get(const GetOptions(source: Source.server)))
            .data()?['salesEnabled'] ==
        true,
  );
  if (config.enabled) unawaited(controller.start(AppLinks()));
  ref.onDispose(controller.dispose);
  return controller;
});

class CommerceController extends ChangeNotifier {
  CommerceController({
    required this.config,
    required this.purchases,
    required this.auth,
    required this.readEmail,
    required this.saveEmail,
    required this.salesAllowed,
  });
  final CommerceConfig config;
  final PurchaseGateway purchases;
  final CustomerAuth auth;
  final Future<String?> Function() readEmail;
  final Future<void> Function(String?) saveEmail;
  final Future<bool> Function() salesAllowed;

  CustomerAccount? account;
  PurchaseAccess? access;
  String? message, pendingEmail;
  Uri? pendingLink;
  bool busy = false, initialized = false, _disposed = false;
  bool _authReady = false, _purchasesReady = false;
  DateTime? _lastSent;
  StreamSubscription<Uri>? _links;
  Future<void>? _starting;

  bool owns(String trailId) =>
      access?.entitlements.contains(trailProducts[trailId]?.entitlement) ==
      true;
  bool requiresPurchase(String trailId) =>
      config.enabled && trailProducts.containsKey(trailId);
  void _changed() {
    if (!_disposed) notifyListeners();
  }

  Future<void> start([AppLinks? links]) => _starting ??= _start(links);
  Future<void> _start(AppLinks? links) async {
    if (!config.enabled) {
      initialized = true;
      return;
    }
    await _run(() async {
      account = await auth.initialize();
      _authReady = true;
      pendingEmail = await readEmail();
      if (links != null) {
        _links = links.uriLinkStream.listen(receiveLink, onError: (_) {});
        final initial = await links.getInitialLink();
        if (initial != null) receiveLink(initial);
      }
      await _connectPurchases();
      initialized = true;
    });
  }

  Future<void> _connectPurchases() async {
    if (!_purchasesReady) {
      await purchases.configure(account?.uid);
      _purchasesReady = true;
      purchases.listen(() {
        if (!busy) unawaited(refresh());
      });
    } else {
      await purchases.identify(account?.uid);
    }
    await _readAccess();
  }

  Future<void> _readAccess() async {
    final result = await purchases.access();
    if (account != null && result.customerId != account!.uid) {
      access = null;
      throw const CommerceFailure('Please check your purchases again.');
    }
    access = result;
  }

  Future<bool> _run(Future<void> Function() operation) async {
    if (busy || _disposed) return false;
    busy = true;
    message = null;
    _changed();
    try {
      await operation();
      return true;
    } on CommerceFailure catch (error) {
      message = error.message;
      return false;
    } catch (_) {
      message = 'Unable to connect. Check your connection and try again.';
      return false;
    } finally {
      busy = false;
      _changed();
    }
  }

  Future<bool> refresh() => _run(() async {
    if (!_authReady) {
      account = await auth.initialize();
      _authReady = true;
    }
    await _connectPurchases();
    initialized = true;
  });

  Future<PurchaseOffer> offer(String trailId) async {
    if (!initialized) await start();
    if (!_purchasesReady) {
      throw const CommerceFailure('Purchases are not available yet.');
    }
    return purchases.offer(trailProducts[trailId]!);
  }

  Future<bool> buy(String trailId, PurchaseOffer offer) => _run(() async {
    await _connectPurchases();
    if (owns(trailId)) return;
    if (!await salesAllowed().timeout(const Duration(seconds: 15))) {
      throw const CommerceFailure(
        'Purchases are temporarily unavailable. You can still restore purchased maps.',
      );
    }
    if (account != null) await auth.register();
    // Never infer ownership from a successful payment callback alone.
    await purchases.purchase(offer);
    await _readAccess();
    if (!owns(trailId)) {
      throw const CommerceFailure(
        'The purchase could not be confirmed. Check purchases before trying again.',
      );
    }
  });

  Future<bool> restore() => _run(() async {
    await _connectPurchases();
    if (account != null) await auth.register();
    await purchases.restore();
    await _readAccess();
    message = access!.entitlements.isEmpty
        ? 'No purchases found for this store account.'
        : 'Purchases restored.';
  });

  Future<bool> canDownload(String trailId) async {
    if (!requiresPurchase(trailId)) return true;
    await start();
    if (busy) return false;
    // RevenueCat supplies cached ownership when offline; do not expire it locally.
    await refresh();
    return owns(trailId);
  }

  void receiveLink(Uri uri) {
    if (!auth.acceptsLink(uri)) return;
    pendingLink = uri;
    _changed();
  }

  Future<bool> sendLink(String input) => _run(() async {
    final email = input.trim();
    if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email)) {
      throw const CommerceFailure('Enter a valid email address.');
    }
    if (_lastSent != null &&
        DateTime.now().difference(_lastSent!) < const Duration(seconds: 60)) {
      throw const CommerceFailure(
        'Please wait a minute before requesting another link.',
      );
    }
    if (!_authReady) {
      account = await auth.initialize();
      _authReady = true;
    }
    await auth.sendLink(email);
    pendingEmail = email;
    await saveEmail(email);
    _lastSent = DateTime.now();
    message = 'Check your email and open the sign-in link on this device.';
  });

  Future<bool> completeLink(String input) => _run(() async {
    final link = pendingLink;
    if (link == null) return;
    access = null;
    _changed();
    try {
      account = await auth.completeLink(input.trim(), link);
    } on InvalidSignInLinkFailure {
      // Return the shared form to Send sign-in link, keeping the email filled.
      // Do not discard a newer link that arrived while this attempt was pending.
      if (pendingLink == link) {
        pendingLink = null;
        pendingEmail = input.trim();
      }
      rethrow;
    }
    // Consume only after successful auth. A failed store link can be retried
    // through Check purchases without reusing a one-time email credential.
    pendingLink = null;
    pendingEmail = null;
    await saveEmail(null);
    await _connectPurchases();
    await auth.register();
    message = 'Signed in. If a purchase is missing, use Restore purchases.';
  });

  Future<bool> signOut() => _run(() async {
    access = null;
    _changed();
    await auth.signOut();
    account = null;
    pendingLink = null;
    pendingEmail = null;
    await saveEmail(null);
    // Do not restore automatically: the new anonymous identity owns nothing.
    await _connectPurchases();
  });

  Future<bool> deleteAccount() => _run(() async {
    final deleted = await auth.deleteAccount();
    account = null;
    access = null;
    pendingLink = null;
    pendingEmail = null;
    await saveEmail(null);
    await _connectPurchases();
    message = deleted
        ? 'Account deleted. Store purchases are not refunded.'
        : 'Account deletion requested. It will finish automatically. Store purchases are not refunded.';
  });

  @override
  void dispose() {
    _disposed = true;
    unawaited(_links?.cancel());
    purchases.dispose();
    super.dispose();
  }
}
