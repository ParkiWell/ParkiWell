import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/motion_coach/motion_coach_practice.dart';
import 'package:parkiwell/motion_coach/motion_exercise_catalog.dart';
import 'package:parkiwell/motion_coach/motion_reference_library.dart';
import 'package:parkiwell/motion_coach/motion_session_launcher.dart';
import 'package:parkiwell/motion_coach/motion_session_screen.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Permission to use the camera comes before every session.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const String consentKey = 'motion_coach_mediapipe_consent_v3';
  const Map<String, Object> practiced = <String, Object>{
    motionPracticeDoneKey: true,
  };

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

  testWidgets('says what happens to pictures, scores and usage numbers', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(practiced);
    await tapStart(tester);
    expect(find.text('Pictures stay on this phone'), findsOneWidget);
    expect(find.text('Scores can be backed up'), findsOneWidget);
    expect(find.text('Google may get usage numbers'), findsOneWidget);
    expect(find.byType(MotionSessionScreen), findsNothing);

    await tester.tap(find.byTooltip('Not now'));
    await tester.pumpAndSettle();
    expect(find.byType(MotionSessionScreen), findsNothing);
    final SharedPreferences saved = await SharedPreferences.getInstance();
    expect(saved.getBool(consentKey), isNot(true));
  });

  testWidgets('opens the session once the person continues', (tester) async {
    SharedPreferences.setMockInitialValues(practiced);
    await tapStart(tester);
    await tester.tap(find.text('Continue'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(MotionSessionScreen), findsOneWidget);
    final SharedPreferences saved = await SharedPreferences.getInstance();
    expect(saved.getBool(consentKey), isTrue);
  });

  testWidgets('does not ask twice', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      consentKey: true,
      ...practiced,
    });
    await tapStart(tester);
    expect(find.text('Continue'), findsNothing);
    expect(find.byType(MotionSessionScreen), findsOneWidget);
  });

  testWidgets('keeps the button in reach on a small phone with large text', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(practiced);
    await tester.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tapStart(tester, scale: 2);
    expect(find.text('Continue').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
