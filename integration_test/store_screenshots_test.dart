import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'package:apace_isp/main.dart' as app;

/// Walks the real app (production configuration, App Review demo account) and
/// takes the App Store screenshots. Not part of the normal test suite.
const _phone = String.fromEnvironment('SHOT_PHONE', defaultValue: '01399990001');
const _code = String.fromEnvironment('SHOT_CODE', defaultValue: '586544');

Future<void> _pumpFor(WidgetTester t, int seconds) async {
  final end = DateTime.now().add(Duration(seconds: seconds));
  while (DateTime.now().isBefore(end)) {
    await t.pump(const Duration(milliseconds: 100));
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
}

Future<bool> _waitFor(WidgetTester t, Finder f, {int seconds = 30}) async {
  final end = DateTime.now().add(Duration(seconds: seconds));
  while (DateTime.now().isBefore(end)) {
    await t.pump(const Duration(milliseconds: 200));
    await Future<void>.delayed(const Duration(milliseconds: 200));
    if (f.evaluate().isNotEmpty) return true;
  }
  return false;
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('store screenshots', (tester) async {
    app.main();
    await _pumpFor(tester, 6);

    Future<void> shot(String name) async {
      await _pumpFor(tester, 2);
      await binding.takeScreenshot(name);
    }

    // --- sign in ---------------------------------------------------------
    final sendCode = find.text('Send code');
    if (await _waitFor(tester, sendCode, seconds: 20)) {
      await shot('06_login');
      await tester.enterText(find.byType(TextFormField).first, _phone);
      await tester.pump();
      await tester.tap(sendCode);
      final codeField = find.widgetWithText(TextFormField, '6-digit code');
      if (await _waitFor(tester, codeField, seconds: 30)) {
        await tester.enterText(codeField, _code);
        await tester.pump();
        await tester.tap(find.text('Verify and sign in'));
      }
    }

    // --- signed-in tabs ---------------------------------------------------
    final nav = find.byType(NavigationBar);
    final signedIn = await _waitFor(tester, nav, seconds: 60);
    if (!signedIn) {
      await binding.takeScreenshot('99_not_signed_in');
      return;
    }
    await _pumpFor(tester, 8);
    await shot('01_home');

    Future<void> tab(String label, String name, {int wait = 6}) async {
      final target = find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text(label),
      );
      if (target.evaluate().isEmpty) return;
      await tester.tap(target.first);
      await _pumpFor(tester, wait);
      await shot(name);
    }

    await tab('Bills', '02_bills');
    await tab('Payments', '03_payments');
    await tab('Support', '04_support');
    await tab('Profile', '05_profile');
  }, timeout: const Timeout(Duration(minutes: 8)));
}
