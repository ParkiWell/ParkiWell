import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:parkiwell/main.dart' as app;

/// Goes through the first day of someone who has no account: setup, the tour,
/// a symptom, a medication and its dose, and the motion coach practice.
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
    await see(find.text('A coach that sees\nyou move'));
    await tap('Continue');
    await tester.enterText(await see(find.byType(TextField)), 'Janet');
    await tap('Continue');
    await see(find.text('What would help you most, Janet?'));
    await tap('Moving with more confidence');
    await tap('Continue');
    await see(find.text('Set a weekly rhythm'));
    await tap('Continue');
    await tap('Finish setup');
    await tap('Show me around first');

    await tap('Start tour');
    while (find.text('Done').hitTestable().evaluate().isEmpty) {
      await tap('Next');
      await tester.pump(const Duration(seconds: 1));
    }
    await tap('Done');

    await tap('Log a symptom');
    await tap('Tremor');
    await tap('Save symptom');
    await see(find.text('Tremor saved'));

    await tap('Health');
    await tap('Add a medication');
    await tester.enterText(
      (await see(find.byType(TextField))).first,
      'Carbidopa-Levodopa',
    );
    FocusManager.instance.primaryFocus?.unfocus();
    await tap('Morning');
    await tap('Save medication');
    await see(find.text('Carbidopa-Levodopa is saved'));
    await tap('Done');
    await see(find.text('Carbidopa-Levodopa'));

    await tap('Home');

    await tap('Motion coach');
    await see(find.text('Arm raise'));
    await back();

    await tap('Profile');
    await see(find.text('Your goals this week'));
    expect(tester.takeException(), isNull);
  });
}
