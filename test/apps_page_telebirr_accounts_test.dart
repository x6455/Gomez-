import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:telebirrbybr7/screens/apps_page.dart';
import 'package:telebirrbybr7/services/telebirr_account_storage.dart';
import 'package:telebirrbybr7/widgets/individual_transfer_page.dart';

void main() {
  testWidgets('Telebirr accounts can be saved, listed, and deleted',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const MaterialApp(home: AppsPage()));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();

    Finder telebirrField(String hint) => find.byWidgetPredicate(
          (widget) =>
              widget is TextField && widget.decoration?.hintText == hint,
        );
    await tester.enterText(telebirrField('Enter first name'), 'Amina');
    await tester.enterText(
      telebirrField('Enter full name for receipt'),
      'Amina Tesfaye',
    );
    await tester.enterText(telebirrField('Enter phone number'), '0912345678');

    final saveButton = find.text('SAVE ACCOUNT');
    await tester.ensureVisible(saveButton);
    await tester.tap(saveButton);
    await tester.pumpAndSettle();

    expect(await TelebirrAccountStorage.load(), hasLength(1));
    expect(find.text('Amina'), findsNWidgets(2));
    expect(find.text('Amina Tesfaye\n0912345678'), findsOneWidget);

    final deleteButton = find.byIcon(Icons.delete_outline);
    await tester.ensureVisible(deleteButton);
    await tester.tap(deleteButton);
    await tester.pumpAndSettle();

    expect(await TelebirrAccountStorage.load(), isEmpty);
    expect(find.text('Amina'), findsNothing);
  });

  testWidgets('Empty individual transfer history has no empty-state message',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      const MaterialApp(home: IndividualTransferPage()),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.textContaining('No saved'), findsNothing);
  });
}
