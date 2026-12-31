import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/Main/profile.dart';
import 'package:parkiwell/legal/legal_acceptance.dart';
import 'package:parkiwell/services/feature_flags.dart';
import 'package:parkiwell/settings/coaching_page.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Motion Coach can be switched off from the server.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Someone who used it can still withdraw the consent there, and stop the
  // backup of the results.
  testWidgets('a person who used Motion Coach keeps its settings', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      FeatureFlags.storageKey: '{"${FeatureFlags.motionCoachKey}": false}',
    });
    await tester.runAsync(FeatureFlags.shared.load);
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(402, 4000);
    addTearDown(tester.view.reset);

    Future<void> show() async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(),
          home: const Scaffold(body: ProfileScreen()),
        ),
      );
      await tester.pumpAndSettle();
    }

    await show();
    expect(find.text('Motion Coach'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(
      () => LegalAcceptance.shared.give(LegalConsent.motionCoach),
    );
    await show();
    await tester.tap(find.text('Motion Coach'));
    await tester.pumpAndSettle();
    expect(find.byType(CoachingPage), findsOneWidget);
    expect(find.text('Withdraw Motion Coach consent'), findsOneWidget);
  });
}
