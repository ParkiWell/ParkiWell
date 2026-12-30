import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:parkiwell/legal/legal_consent.dart';
import 'package:parkiwell/main.dart' as app;
import 'package:parkiwell/motion_coach/motion_coach_home_screen.dart';
import 'package:parkiwell/singleton.dart';

/// Goes through the first day of someone who has no account: setup, the tour,
/// a symptom, a medication, and Motion Coach.
///
/// Uninstall the app first, because the journey starts at setup:
///
///     flutter test integration_test/guest_journey_test.dart -d "iPhone 17"
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a guest sets up the app and uses each main feature', (
    tester,
  ) async {
    // The silk background never stops moving, so pumpAndSettle would not
    // return. Waiting for the next thing on screen is also faster.
    Future<Finder> see(Finder finder, {int seconds = 10}) async {
      final Finder target = finder.hitTestable();
      for (int i = 0; i < seconds * 10; i += 1) {
        await tester.pump(const Duration(milliseconds: 100));
        if (target.evaluate().isNotEmpty) return target;
      }
      fail('Not on screen after $seconds seconds: $finder');
    }

    Future<void> tap(String label) async {
      final Finder target = await see(find.text(label));
      // Lets a page or a sheet finish moving under the finger.
      await tester.pump(const Duration(milliseconds: 450));
      await tester.tap(target.first);
      await tester.pump(const Duration(milliseconds: 450));
    }

    Future<void> back() async {
      await tester.tap(await see(find.byTooltip('Back')));
      await tester.pump(const Duration(milliseconds: 600));
    }

    app.main();

    await see(find.text('Get started'), seconds: 20);
    await tap('Get started');
    await see(find.text('Meet Motion Coach'));
    await tap('Continue');
    await tester.enterText(await see(find.byType(TextField)), 'Janet');
    await tap('Continue');
    await see(find.text('What should Home show first?'));
    await tap('Movement');
    await tap('Continue');
    await see(find.text('Would you like a weekly goal?'));
    await tap('Continue');
    // A build with an account service offers both ways to finish.
    await see(find.byType(TermsAgreement));
    await tap(TermsAgreement.text);
    await tap(
      Singleton().isCloudConfigured
          ? 'Continue without an account'
          : 'Finish setup',
    );
    await tap('Take a quick tour');

    await see(find.textContaining('Your next dose and your activities'));
    while (find.text('Done').hitTestable().evaluate().isEmpty) {
      await tap('Next');
      await tester.pump(const Duration(seconds: 1));
    }
    await tap('Done');

    await tap('Log a symptom');
    await tap('Tremor');
    await tap('Mild');
    await tap('Save symptom');
    await see(find.text('Tremor logged'));

    await tap('Health');
    await tap('Add a medication');
    await tester.enterText(
      (await see(find.byType(TextField))).first,
      'Carbidopa-Levodopa',
    );
    FocusManager.instance.primaryFocus?.unfocus();
    await tap('Morning');
    await tap('Save medication');
    await see(find.text('Carbidopa-Levodopa added'));
    await see(find.text('Carbidopa-Levodopa'));

    await tap('Home');

    await tap('Motion Coach');
    await see(find.byType(MotionCoachHomeScreen));
    await back();

    await tap('Profile');
    await see(find.textContaining('Janet'));
    expect(tester.takeException(), isNull);
  });
}
