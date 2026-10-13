import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:apace_isp/main.dart';

void main() {
  testWidgets('Login validation and main navigation work', (tester) async {
    await tester.pumpWidget(const ApaceApp(demoMode: true));
    await tester.ensureVisible(find.text('Sign In  →'));
    await tester.tap(find.text('Sign In  →'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a valid phone number'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).at(0), '01712345678');
    await tester.enterText(find.byType(TextFormField).at(1), 'sample123');
    await tester.tap(find.text('Sign In  →'));
    await tester.pumpAndSettle();
    expect(find.text('Samira Rahman'), findsOneWidget);
    await tester.tap(find.text('Bills').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Pay Bill  →'));
    await tester.tap(find.text('Pay Bill  →'));
    await tester.pumpAndSettle();
    expect(find.text('Bill Payment'), findsOneWidget);
    await tester.ensureVisible(find.text('Mobile Banking'));
    await tester.tap(find.text('Mobile Banking'));
    await tester.pumpAndSettle();
    expect(find.text('bKash'), findsOneWidget);
    await tester.ensureVisible(find.text('Pay Now  →'));
    await tester.tap(find.text('Pay Now  →'));
    await tester.pumpAndSettle();
    expect(find.text('Payment preview'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('Main layouts fit small and large phones', (tester) async {
    for (final size in [
      const Size(320, 700),
      const Size(390, 844),
      const Size(430, 932),
    ]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(const ApaceApp(demoMode: true));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.enterText(find.byType(TextFormField).at(0), '01712345678');
      await tester.enterText(find.byType(TextFormField).at(1), 'sample123');
      await tester.ensureVisible(find.text('Sign In  →'));
      await tester.tap(find.text('Sign In  →'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      for (final label in ['Bills', 'Support', 'Profile', 'Home']) {
        await tester.tap(find.text(label).last);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
      await tester.pumpWidget(const SizedBox());
    }
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}
