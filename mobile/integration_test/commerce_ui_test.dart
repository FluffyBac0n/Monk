import 'package:integration_test/integration_test.dart';
import 'dart:convert';
import 'dart:io';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eurotrex/firebase_options.dart';
import 'package:eurotrex/features/commerce/data/customer_auth.dart';
import '../test/commerce_screen_test.dart' as flows;

// Native rendering checks use fake billing. They never charge a store account.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  flows.main();
  testWidgets('native email-link auth keeps the report identity unchanged', (
    tester,
  ) async {
    final host = Platform.isAndroid ? '10.0.2.2' : '127.0.0.1';
    final native = DefaultFirebaseOptions.currentPlatform;
    final options = FirebaseOptions(
      apiKey: native.apiKey,
      appId: native.appId,
      messagingSenderId: native.messagingSenderId,
      projectId: 'demo-eurotrex',
      iosBundleId: native.iosBundleId,
    );
    final reportApp = await Firebase.initializeApp(
      name: 'commerce-report-fixture',
      options: options,
    );
    final customerApp = await Firebase.initializeApp(
      name: 'commerce-customer-fixture',
      options: options,
    );
    final reportAuth = FirebaseAuth.instanceFor(app: reportApp);
    final customerAuth = FirebaseAuth.instanceFor(app: customerApp);
    await reportAuth.useAuthEmulator(host, 9099);
    await customerAuth.useAuthEmulator(host, 9099);
    final client = HttpClient();
    try {
      await reportAuth.signOut();
      await customerAuth.signOut();
      final reportUid = (await reportAuth.signInAnonymously()).user!.uid;
      final customer = FirebaseCustomerAuth(app: customerApp);
      expect(await customer.initialize(), isNull);
      final email =
          'commerce-${DateTime.now().microsecondsSinceEpoch}@example.test';
      await customer.sendLink(email);
      final request = await client.getUrl(
        Uri.parse(
          'http://$host:9099/emulator/v1/projects/demo-eurotrex/oobCodes',
        ),
      );
      final response = await request.close();
      final result =
          jsonDecode(await utf8.decoder.bind(response).join())
              as Map<String, dynamic>;
      final code = (result['oobCodes'] as List)
          .cast<Map<String, dynamic>>()
          .lastWhere((item) => item['email'] == email);
      final link = Uri.https('eurotrex.firebaseapp.com', '/__/auth/action', {
        'mode': 'signIn',
        'oobCode': code['oobCode'] as String,
        'apiKey': native.apiKey,
      });
      expect(customer.acceptsLink(link), isTrue);
      final account = await customer.completeLink(email, link);
      expect(account.uid, isNot(reportUid));
      expect(customerAuth.currentUser!.emailVerified, isTrue);
      expect(reportAuth.currentUser!.uid, reportUid);
      await customer.signOut();
      expect(customerAuth.currentUser, isNull);
      expect(reportAuth.currentUser!.uid, reportUid);
    } finally {
      client.close(force: true);
      await reportApp.delete();
      await customerApp.delete();
    }
  });
}
