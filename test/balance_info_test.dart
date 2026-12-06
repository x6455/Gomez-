import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:telebirrbybr7/widgets/balance_info.dart';

void main() {
  testWidgets('Balance fields use the extracted star asset when hidden',
      (tester) async {
    SharedPreferences.setMockInitialValues({'remaining_balance': 1234.5});
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              BalanceInfo(
                label: 'Balance (ETB) ',
                labelFontSize: 17,
                balanceFontSize: 25,
              ),
              BalanceInfo(
                label: 'Endekise (ETB) ',
                labelFontSize: 17,
                balanceFontSize: 11,
              ),
              BalanceInfo(
                label: 'Reward (ETB) ',
                labelFontSize: 17,
                balanceFontSize: 11,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(Image), findsNWidgets(18));

    await tester.tap(find.byIcon(Icons.visibility_off).first);
    await tester.pumpAndSettle();

    expect(find.byType(Image), findsNWidgets(12));
    expect(find.text('1,234.50'), findsOneWidget);
  });
}
