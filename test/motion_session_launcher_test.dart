import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/legal/legal_acceptance.dart';
import 'package:parkiwell/legal/legal_consent.dart' show AgreementBox;
import 'package:parkiwell/motion_coach/motion_exercise_catalog.dart';
import 'package:parkiwell/motion_coach/motion_reference_library.dart';
import 'package:parkiwell/motion_coach/motion_session_launcher.dart';
import 'package:parkiwell/motion_coach/motion_session_screen.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Permission to use the camera comes before every session.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final LegalAcceptance acceptance = LegalAcceptance.shared;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await acceptance.clear();
  });

  late MotionReferenceLibrary library;
  setUpAll(() async {
    library = MotionReferenceLibrary();
    await library.templateFor(seatedArmRaiseExercise.exerciseId);
  });

  Future<void> tapStart(WidgetTester tester, {double scale = 1}) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(),
        builder: (BuildContext context, Widget? child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Scaffold(
          body: Builder(
            builder: (BuildContext context) => TextButton(
              onPressed: () => startMotionExercise(
                context,
                seatedArmRaiseExercise,
                library: library,
              ),
              child: const Text('Start'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Start'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  /// Leaves the session and waits as long as the camera may take to close.
  Future<void> leave(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 4));
  }

  testWidgets('says what happens to video, results, and data that is sent', (
    tester,
  ) async {
    // Tall enough for every fact to be built.
    await tester.binding.setSurfaceSize(const Size(402, 2000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tapStart(tester);
    expect(find.text('Before using Motion Coach'), findsOneWidget);
    for (final String fact in <String>[
      'not a medical assessment',
      'to follow your movements, then discards them',
      'deletes the video when you close the report',
      'No video is recorded during routines',
      'and written feedback are stored on your device',
      "If you're signed in and result backup is on",
      "the app's identifier, and your system version",
      'may also contact Google for updates',
      'to measure performance and usage',
      'to detect misuse',
      'does not receive images, video, or body positions',
      'off by default',
      'You can withdraw this consent',
      'Read the Privacy Policy',
    ]) {
      expect(
        find.textContaining(fact, skipOffstage: false),
        findsOneWidget,
        reason: fact,
      );
    }
    // The agreement follows directly on the text that it is about.
    expect(
      tester.getTopLeft(find.byType(AgreementBox)).dy -
          tester
              .getBottomLeft(find.textContaining('Google does not receive'))
              .dy,
      lessThan(32),
    );
    expect(find.byType(MotionSessionScreen), findsNothing);

    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.byType(MotionSessionScreen), findsNothing);
    expect(acceptance.has(LegalConsent.motionCoach), isFalse);
  });

  testWidgets('a first session starts right after the agreement', (
    tester,
  ) async {
    await tapStart(tester);
    // What Google receives needs an answer of its own.
    await tester.tap(find.text('Agree and continue'));
    await tester.pumpAndSettle();
    expect(find.text('Check the box to continue.'), findsOneWidget);
    expect(acceptance.has(LegalConsent.motionCoach), isFalse);

    await tester.tap(find.textContaining('I agree that Google'));
    await tester.pump();
    await tester.tap(find.text('Agree and continue'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(MotionSessionScreen), findsOneWidget);
    expect(acceptance.has(LegalConsent.motionCoach), isTrue);
    await leave(tester);
  });

  testWidgets('does not ask twice', (tester) async {
    await acceptance.give(LegalConsent.motionCoach);
    await tapStart(tester);
    expect(find.text('Agree and continue'), findsNothing);
    expect(find.byType(MotionSessionScreen), findsOneWidget);
    await leave(tester);
  });

  testWidgets('keeps the button in reach on a small phone with large text', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tapStart(tester, scale: 2);
    expect(find.text('Agree and continue').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
