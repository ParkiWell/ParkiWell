import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/motion_coach/motion_exercise_catalog.dart';
import 'package:parkiwell/motion_coach/motion_exercise_page.dart';
import 'package:parkiwell/motion_coach/motion_reference_library.dart';
import 'package:parkiwell/motion_coach/motion_session_history.dart';
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final library = MotionReferenceLibrary();

  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  Future<void> pump(
    WidgetTester tester,
    Widget page, {
    Size size = const Size(402, 874),
    double textScale = 1,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.runAsync(library.loadGuidePoses);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
            disableAnimations: true,
          ),
          child: child!,
        ),
        home: page,
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }

  testWidgets('an exercise without the camera is added once, with an undo', (
    tester,
  ) async {
    final singleton = Singleton()..recoverySessions.clear();
    final history = MotionSessionHistory();
    await pump(
      tester,
      MotionExercisePage(
        exercise: seatedArmRaiseExercise,
        library: library,
        history: history,
      ),
      size: const Size(402, 1400),
    );
    await tester.tap(find.text('Do it without the camera'));
    await tester.pumpAndSettle();
    // Opening the page records nothing.
    expect(singleton.recoverySessions, isEmpty);
    expect(
      find.textContaining("Repetitions won't be counted."),
      findsOneWidget,
    );

    Future<void> settleSave() async {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pumpAndSettle();
    }

    await tester.tap(find.text('Mark as complete'));
    await tester.tap(find.text('Mark as complete'));
    await settleSave();
    expect(find.text('Mark as complete'), findsNothing);
    expect(
      find.text('Arm raises added to your practice history'),
      findsOneWidget,
    );
    final session = singleton.recoverySessions.single;
    expect(session['title'], 'Motion coach: Arm raises');
    expect(session['type'], Singleton.recoveryTypePhysical);
    // Nothing was measured, so there is no Motion Coach result.
    expect(history.entries, isEmpty);

    await tester.tap(find.text('Undo'));
    await settleSave();
    expect(singleton.recoverySessions, isEmpty);
  });
}
