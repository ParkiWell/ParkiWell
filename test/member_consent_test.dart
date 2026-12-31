import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/legal/legal_acceptance.dart';
import 'package:parkiwell/legal/legal_document.dart'
    show withdrawHealthConsentLabel;
import 'package:parkiwell/legal/legal_update_screen.dart';
import 'package:parkiwell/motion_coach/motion_coach_preferences.dart';
import 'package:parkiwell/settings/coaching_page.dart';
import 'package:parkiwell/settings/erase_page.dart';
import 'package:parkiwell/settings/settings_widgets.dart';
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// What someone with an account can agree to, refuse, and withdraw.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues(const {
    'parkiwell_account_mode_v1': 'account',
  });
  final acceptance = LegalAcceptance.shared;
  setUpAll(() => Singleton().initialize());

  Future<void> pump(WidgetTester tester, Widget page) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(402, 2400);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.lightTheme(), home: page),
    );
    await tester.pumpAndSettle();
  }

  Finder aiSwitch() => find.descendant(
    of: find.ancestor(
      of: find.text('AI session summaries'),
      matching: find.byType(SwitchRow),
    ),
    matching: find.byType(Switch),
  );

  testWidgets('AI summaries need permission of their own', (tester) async {
    final coaching = MotionCoachPreferences.shared;
    await coaching.load();
    await pump(tester, const CoachingPage());

    await tester.tap(aiSwitch());
    await tester.pumpAndSettle();
    expect(find.textContaining('open an earlier result'), findsOneWidget);
    expect(find.textContaining("Parkinson's disease"), findsOneWidget);
    for (final item in [
      'Your match scores, with the previous one for the same routine',
      'Your scores for range of motion, pace, smoothness, and left and right '
          'sides in each exercise',
      'The number of exercises, how many were measured, and your planned and '
          'completed repetitions',
      'Your name, email address, images, and video',
    ]) {
      expect(find.text(item), findsOneWidget);
    }
    await tester.tap(find.text("Don't allow"));
    await tester.pumpAndSettle();
    expect(coaching.aiSummaryEnabled, isFalse);

    await tester.tap(aiSwitch());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Allow'));
    await tester.pumpAndSettle();
    expect(coaching.aiSummaryEnabled, isTrue);
    expect(acceptance.has(LegalConsent.aiSummary), isTrue);

    await tester.tap(aiSwitch());
    await tester.pumpAndSettle();
    expect(coaching.aiSummaryEnabled, isFalse);
    expect(acceptance.has(LegalConsent.aiSummary), isFalse);
  });

  testWidgets('someone who does not agree to new documents can leave', (
    tester,
  ) async {
    await acceptance.clear();
    await pump(tester, LegalUpdateScreen(onComplete: () {}));
    expect(find.text('Export my records'), findsOneWidget);
    expect(find.text('Sign out'), findsOneWidget);
    await tester.tap(find.text(withdrawHealthConsentLabel));
    await tester.pumpAndSettle();
    expect(
      find.text('Delete your account and keep your records?'),
      findsOneWidget,
    );
    await tester.tap(find.text('Keep account'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete account'));
    await tester.pumpAndSettle();
    expect(find.byType(ErasePage), findsOneWidget);
  });
}
