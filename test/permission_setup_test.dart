import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:telebirrbybr7/services/permission_consent.dart';
import 'package:telebirrbybr7/widgets/permission_setup_dialog.dart';

void main() {
  // BEGIN: first-run permission setup tests
  test('permission consents default to false and persist independently',
      () async {
    SharedPreferences.setMockInitialValues({});

    expect(await PermissionConsentStore.hasSmsConsent(), isFalse);
    expect(await PermissionConsentStore.hasCameraConsent(), isFalse);

    await PermissionConsentStore.saveConsents(sms: true, camera: false);

    expect(await PermissionConsentStore.hasSmsConsent(), isTrue);
    expect(await PermissionConsentStore.hasCameraConsent(), isFalse);
  });

  testWidgets('permission dialog returns independent selections',
      (WidgetTester tester) async {
    PermissionSetupChoices? result;

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await showDialog<PermissionSetupChoices>(
                  context: context,
                  builder: (context) => const PermissionSetupDialog(
                    initialSmsConsent: false,
                    initialCameraConsent: false,
                  ),
                );
              },
              child: const Text('Open permissions'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open permissions'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('sms-consent-option')));
    await tester.tap(find.text('Agree and continue'));
    await tester.pumpAndSettle();

    expect(result?.sms, isTrue);
    expect(result?.camera, isFalse);
  });
  // END: first-run permission setup tests
}
