import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import '../../../core/firebase/app_check_config.dart';
import '../domain/commerce_config.dart';

class CustomerAccount {
  const CustomerAccount(this.uid, this.email);
  final String uid, email;
}

/// This credential cannot be retried; the user must request a new email link.
class InvalidSignInLinkFailure extends CommerceFailure {
  const InvalidSignInLinkFailure()
    : super('This sign-in link is invalid or has expired. Request a new link.');
}

abstract interface class CustomerAuth {
  Future<CustomerAccount?> initialize();
  Future<void> sendLink(String email);
  bool acceptsLink(Uri uri);
  Future<CustomerAccount> completeLink(String email, Uri uri);
  Future<void> signOut();

  /// True when deletion has completed; false when accepted for background retry.
  Future<bool> deleteAccount();
  Future<void> register();
}

/// Deliberately separate from the default Firebase session used by report_sync.
/// Signing out of purchases must never change a queued report's owner UID.
class FirebaseCustomerAuth implements CustomerAuth {
  FirebaseCustomerAuth({FirebaseApp? app}) : _appOverride = app;
  final FirebaseApp? _appOverride;
  static const appName = 'eurotrexCustomers';
  FirebaseAuth? _auth;
  FirebaseApp? _app;

  @override
  Future<CustomerAccount?> initialize() async {
    _app =
        _appOverride ??
        Firebase.apps.where((app) => app.name == appName).firstOrNull ??
        await Firebase.initializeApp(
          name: appName,
          options: Firebase.app().options,
        );
    _auth = FirebaseAuth.instanceFor(app: _app!);
    await FirebaseAppCheck.instanceFor(app: _app!).activate(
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
    // Wait for native persisted auth to be restored before configuring purchases.
    final user = await _auth!.authStateChanges().first;
    if (user == null) return null;
    if (!user.emailVerified || user.email == null) {
      await _auth!.signOut();
      return null;
    }
    return CustomerAccount(user.uid, user.email!);
  }

  @override
  Future<void> sendLink(String email) => _auth!.sendSignInLinkToEmail(
    email: email,
    actionCodeSettings: ActionCodeSettings(
      url: 'https://eurotrex.firebaseapp.com/account/sign-in',
      handleCodeInApp: true,
      iOSBundleId: 'com.eurotrex.e4',
      androidPackageName: 'com.eurotrex.e4',
      androidInstallApp: false,
    ),
  );

  @override
  bool acceptsLink(Uri uri) =>
      uri.scheme == 'https' &&
      (uri.host == 'eurotrex.firebaseapp.com' ||
          uri.host == 'eurotrex.web.app') &&
      (_auth?.isSignInWithEmailLink(uri.toString()) ?? false);

  @override
  Future<CustomerAccount> completeLink(String email, Uri uri) async {
    if (!acceptsLink(uri)) {
      throw const InvalidSignInLinkFailure();
    }
    final current = _auth!.currentUser;
    final credential = EmailAuthProvider.credentialWithLink(
      email: email,
      emailLink: uri.toString(),
    );
    if (current != null &&
        current.email?.toLowerCase() != email.toLowerCase()) {
      throw const CommerceFailure(
        'Sign out before using a different email address.',
      );
    }
    final UserCredential result;
    try {
      result = current == null
          ? await _auth!.signInWithCredential(credential)
          : await current.reauthenticateWithCredential(credential);
    } on FirebaseAuthException catch (error) {
      if (const {
        'expired-action-code',
        'invalid-action-code',
        'invalid-credential',
      }.contains(error.code)) {
        throw const InvalidSignInLinkFailure();
      }
      rethrow;
    }
    final user = result.user!;
    if (!user.emailVerified || user.email == null) {
      throw const CommerceFailure(
        'Please verify your email before continuing.',
      );
    }
    return CustomerAccount(user.uid, user.email!);
  }

  @override
  Future<void> signOut() => _auth!.signOut();

  @override
  Future<void> register() async {
    await FirebaseFunctions.instanceFor(
      app: _app!,
      region: 'europe-west1',
    ).httpsCallable('registerCommerceCustomer').call<void>();
  }

  @override
  Future<bool> deleteAccount() async {
    await _auth!.currentUser!.getIdToken(true);
    bool deleted;
    try {
      final result = await FirebaseFunctions.instanceFor(
        app: _app!,
        region: 'europe-west1',
      ).httpsCallable('deleteCommerceAccount').call<Map<String, dynamic>>();
      deleted = result.data['deleted'] == true;
      if (!deleted && result.data['pending'] != true) {
        throw const CommerceFailure(
          'Unable to connect. Check your connection and try again.',
        );
      }
    } on FirebaseFunctionsException catch (error) {
      if (error.code == 'failed-precondition') {
        throw const CommerceFailure(
          'Open a fresh email link before deleting your account.',
        );
      }
      if (error.code == 'permission-denied') {
        throw const CommerceFailure(
          'Contact info@eurotrex.eu to delete an account with organisation or host access.',
        );
      }
      rethrow;
    }
    await _auth!.signOut();
    return deleted;
  }
}
