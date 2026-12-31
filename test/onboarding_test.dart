import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/legal/legal_acceptance.dart';
import 'package:parkiwell/legal/legal_consent.dart';
import 'package:parkiwell/screens/account_screen.dart';
import 'package:parkiwell/screens/onboarding_flow.dart';
import 'package:parkiwell/screens/setup_records_vault.dart';
import 'package:parkiwell/services/care_focus.dart';
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/theme/app_text_scaler.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:parkiwell/widgets/app_page.dart';
import 'package:parkiwell/widgets/choice_tile.dart';
import 'package:parkiwell/widgets/logo_3d.dart';
import 'package:parkiwell/widgets/modern_button.dart';
import 'package:parkiwell/widgets/silk.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'real_font.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // The singleton opens preferences when it is created, so the mock store
  // has to exist first.
  late final Singleton singleton;

  setUpAll(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    singleton = Singleton();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await singleton.signOut();
    singleton.weeklySpeechExerciseGoal = 4;
    singleton.weeklyPhysicalExerciseGoal = 4;
  });

  Future<void> pumpSetup(
    WidgetTester tester, {
    VoidCallback? onComplete,
    Size size = const Size(402, 874),
    double textScale = 1,
    bool reduceMotion = false,
    double statusBar = 0,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: AppTextScaler(TextScaler.linear(textScale)),
            disableAnimations: reduceMotion,
            padding: EdgeInsets.only(top: statusBar),
          ),
          child: child!,
        ),
        home: OnboardingFlowScreen(onComplete: onComplete ?? () {}),
      ),
    );
    await tester.pump(const Duration(seconds: 3));
  }

  // The cloth never stops moving, so pumpAndSettle would not return.
  Future<void> tapText(WidgetTester tester, String text) async {
    final target = find.text(text, findRichText: true).first;
    await tester.ensureVisible(target);
    await tester.pump(const Duration(milliseconds: 50));
    if (text == 'Finish setup') {
      // This action writes to storage, which completes on the real clock.
      await tester.runAsync(() async {
        await tester.tap(target);
        await Future<void>.delayed(const Duration(milliseconds: 900));
      });
    } else {
      await tester.tap(target);
    }
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 1200));
  }

  testWidgets('five taps lead to Home with a focus', (tester) async {
    var completed = false;
    await pumpSetup(tester, onComplete: () => completed = true);

    await tapText(tester, 'Get started');
    expect(find.text('What would you like to focus on?'), findsOneWidget);
    await tapText(tester, 'Movement');
    await tapText(tester, 'Continue');
    await tapText(tester, TermsAgreement.text);
    await tapText(tester, 'Finish setup');

    expect(completed, isTrue);
    expect(singleton.isGuest, isTrue);
    expect(singleton.firstTime, isFalse);
    expect(singleton.firstName, isNull);
    expect(CareFocusStore.shared.first, CareFocus.movement);
    expect(CareFocusStore.shared.selected, {CareFocus.movement});
    // Practice offers the goals, and setup leaves none behind.
    expect(singleton.weeklySpeechExerciseGoal, 0);
    expect(singleton.weeklyPhysicalExerciseGoal, 0);
  });

  testWidgets('four taps lead to Home without an answer', (tester) async {
    var completed = false;
    await pumpSetup(tester, onComplete: () => completed = true);
    await tapText(tester, 'Get started');
    await tapText(tester, 'Skip for now');
    expect(find.text('Your records stay on this device'), findsOneWidget);
    await tapText(tester, TermsAgreement.text);
    await tapText(tester, 'Finish setup');

    expect(completed, isTrue);
    expect(singleton.hasProfile, isTrue);
    expect(CareFocusStore.shared.selected, isEmpty);
    expect(singleton.weeklyPhysicalExerciseGoal, 0);
    expect(singleton.weeklySpeechExerciseGoal, 0);
  });

  testWidgets('nothing is saved before the person agrees', (tester) async {
    var completed = false;
    await pumpSetup(tester, onComplete: () => completed = true);
    await tapText(tester, 'Get started');
    await tapText(tester, 'Speech');
    await tapText(tester, 'Continue');

    await tapText(tester, 'Finish setup');
    expect(find.text('Check the box to continue.'), findsOneWidget);
    expect(completed, isFalse);
    expect(LegalAcceptance.shared.hasAcceptedTerms, isFalse);
    expect(singleton.hasProfile, isFalse);
    expect(CareFocusStore.shared.selected, isEmpty);

    await tapText(tester, 'Read the Terms and Privacy Policy');
    expect(find.text('Terms of Service'), findsOneWidget);
    expect(find.text('Privacy Policy'), findsOneWidget);
    await tester.tapAt(const Offset(200, 60));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tapText(tester, TermsAgreement.text);
    await tapText(tester, 'Finish setup');
    expect(completed, isTrue);
    expect(CareFocusStore.shared.first, CareFocus.speech);
  });

  testWidgets('the button to continue waits for a choice in its place', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpSetup(tester);
    await tapText(tester, 'Get started');
    final button = find.widgetWithText(ModernButton, 'Continue');
    final place = tester.getRect(button);
    final skip = tester.getRect(find.text('Skip for now'));
    expect(button.hitTestable(), findsNothing);
    expect(find.semantics.byLabel('Continue'), findsNothing);

    await tapText(tester, 'Symptoms');
    expect(button.hitTestable(), findsOneWidget);
    expect(find.semantics.byLabel('Continue'), findsOneWidget);
    expect(tester.getRect(button), place);
    expect(tester.getRect(find.text('Skip for now')), skip);
    handle.dispose();
  });

  testWidgets('skipping drops a choice made before', (tester) async {
    await pumpSetup(tester);
    await tapText(tester, 'Get started');
    await tapText(tester, 'Symptoms');
    await tapText(tester, 'Skip for now');
    await tapText(tester, TermsAgreement.text);
    await tapText(tester, 'Finish setup');
    expect(CareFocusStore.shared.selected, isEmpty);
  });

  testWidgets('back returns to the question with its answer', (tester) async {
    await pumpSetup(tester);
    await tapText(tester, 'Get started');
    await tapText(tester, 'Medications');
    await tapText(tester, 'Continue');
    await tester.tap(find.byTooltip('Back'));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.text('What would you like to focus on?'), findsOneWidget);
    ChoiceTile tile(String label) =>
        tester.widget(find.widgetWithText(ChoiceTile, label));
    expect(tile('Medications').selected, isTrue);
    expect(tile('Speech').selected, isFalse);
  });

  testWidgets('a screen reader hears the logo on the welcome only', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final logo = find.semantics.byLabel(RegExp(r'^ParkiWell( logo)?$'));
    await pumpSetup(tester);
    expect(logo, findsOneWidget);
    await tapText(tester, 'Get started');
    expect(find.byType(Logo3D), findsOneWidget);
    expect(logo, findsNothing);
    handle.dispose();
  });

  testWidgets('the account page of setup uses the height above the keyboard', (
    tester,
  ) async {
    await pumpSetup(tester);
    await tapText(tester, 'I already have an account');
    tester.view.viewInsets = const FakeViewPadding(bottom: 300 * 3);
    addTearDown(tester.view.reset);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final page = tester.getRect(
      find.descendant(
        of: find.byType(AccountScreen),
        matching: find.byType(PageScroll),
      ),
    );
    expect(page.bottom, 874 - 300);
  });

  testWidgets('an existing member can go straight to sign in', (tester) async {
    await pumpSetup(tester);
    await tapText(tester, 'I already have an account');
    expect(find.widgetWithText(AppTopBar, 'Sign in'), findsOneWidget);

    await tester.tap(find.byTooltip('Back'));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 1500));
    expect(find.text('Get started'), findsOneWidget);
  });

  testWidgets('setup gives haptic feedback at each step', (tester) async {
    final calls = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          calls.add(call.arguments.toString());
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );

    await pumpSetup(tester);
    expect(calls, isNotEmpty, reason: 'the opening has its own feedback');
    calls.clear();
    await tapText(tester, 'Get started');
    expect(calls, isNotEmpty);
  });

  for (final (label, size, scale) in <(String, Size, double)>[
    ('a small phone', const Size(320, 568), 1),
    ('a small phone with large text', const Size(375, 667), 1.6),
    ('the largest text', const Size(402, 874), 3.1),
    ('an iPad', const Size(1032, 1376), 1),
  ]) {
    testWidgets('every stage lays out on $label', (tester) async {
      await pumpSetup(tester, size: size, textScale: scale, reduceMotion: true);
      expect(tester.takeException(), isNull, reason: 'welcome');
      for (final (action, next) in <(String, String)>[
        ('Get started', 'What would you like to focus on?'),
        ('Continue', 'Your records stay on this device'),
      ]) {
        if (action == 'Continue') await tapText(tester, 'Movement');
        await tapText(tester, action);
        expect(tester.takeException(), isNull, reason: next);
        expect(find.text(next), findsOneWidget);
        // The heading is in view when the stage opens, and so is the button.
        final heading = tester.getRect(find.text(next));
        expect(heading.top, inInclusiveRange(0, size.height), reason: next);
        // Without a choice, the first stage offers only the way around it.
        expect(
          action == 'Continue'
              ? find.byType(ModernButton).hitTestable()
              : find.text('Skip for now').hitTestable(),
          findsWidgets,
          reason: next,
        );
      }
    });
  }

  group('with the real font', () {
    setUpAll(loadAppFont);

    for (final size in const [Size(320, 568), Size(375, 667), Size(402, 874)]) {
      for (final scale in [1.0, 1.12, 1.24, 1.35, 3.12]) {
        testWidgets('the mark and the cloth leave the words free, '
            '${size.width.round()} at $scale', (tester) async {
          Future<void> check(String title, String description) async {
            await tester.pump(const Duration(seconds: 2));
            final words = tester.getRect(find.text(title));
            expect(
              tester.getRect(find.byType(Logo3D)).overlaps(words),
              isFalse,
              reason: '"$title" is free of the mark',
            );
            if (find.byType(SetupRecordsVault).evaluate().isEmpty) {
              final cloth = tester.widget<SilkBackdrop>(
                find.byType(SilkBackdrop),
              );
              // A title is large enough to read on the edge of the cloth, and
              // the text under it is not.
              expect(
                cloth.horizon * size.height,
                lessThanOrEqualTo(
                  tester.getTopLeft(find.textContaining(description)).dy,
                ),
                reason: '"$description" is free of the cloth',
              );
            }
          }

          // The box is taller than a small screen at the largest text.
          await tester.runAsync(LegalAcceptance.shared.acceptTerms);
          await pumpSetup(
            tester,
            size: size,
            textScale: scale,
            statusBar: size.width > 400 ? 59 : 20,
          );
          await check('Welcome to ParkiWell', 'A little more support');
          await tapText(tester, 'Get started');
          await check('What would you like to focus on?', "We'll put it near");
          await tapText(tester, 'Skip for now');
          await check(
            'Your records stay on this device',
            'Your records are encrypted',
          );
        });
      }
    }
  });
}
