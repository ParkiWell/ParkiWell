import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/motion_coach/motion_exercise_catalog.dart';
import 'package:parkiwell/motion_coach/motion_exercise_page.dart';
import 'package:parkiwell/motion_coach/motion_manual_page.dart';
import 'package:parkiwell/motion_coach/motion_reference_library.dart';
import 'package:parkiwell/motion_coach/motion_session_history.dart';
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';
// The only way to change how the plugin writes.
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

import 'phone.dart';
import 'stores.dart';

void main() {
  final library = MotionReferenceLibrary();

  late Singleton singleton;

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    singleton = Singleton()..recoverySessions.clear();
  });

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

    await tester.runAsync(() async {
      await tester.tap(find.text('Mark as complete'));
      await tester.tap(find.text('Mark as complete'));
    });
    await waitForSaves(tester);
    await tester.pumpAndSettle();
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

    await tapAndSettle(tester, find.text('Undo'));
    expect(singleton.recoverySessions, isEmpty);
  });

  testWidgets('a failed undo says that the exercise is still there', (
    tester,
  ) async {
    await pump(
      tester,
      MotionExercisePage(
        exercise: seatedArmRaiseExercise,
        library: library,
        history: MotionSessionHistory(),
      ),
      size: const Size(402, 1400),
    );
    await tester.tap(find.text('Do it without the camera'));
    await tester.pumpAndSettle();
    await tapAndSettle(tester, find.text('Mark as complete'));

    SharedPreferencesStorePlatform.instance = FullStore('mutations');
    await tapAndSettle(tester, find.text('Undo'));
    expect(
      find.text("Couldn't undo. Arm raises is still in your practice history."),
      findsOneWidget,
    );
    expect(singleton.recoverySessions, hasLength(1));
  });

  testWidgets('going back during a slow save leaves the exercise open', (
    tester,
  ) async {
    await pump(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => MotionExercisePage(
                exercise: seatedArmRaiseExercise,
                library: library,
                history: MotionSessionHistory(),
              ),
            ),
          ),
          child: const Text('Open'),
        ),
      ),
      size: const Size(402, 1400),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Do it without the camera'));
    await tester.pumpAndSettle();

    final store = await SlowStore.install();
    await tester.runAsync(() => tester.tap(find.text('Mark as complete')));
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    store.release();
    await waitUntil(
      tester,
      () => find.byType(MotionManualPage).evaluate().isEmpty,
    );
    await tester.pumpAndSettle();
    expect(singleton.recoverySessions, hasLength(1));
    expect(find.byType(MotionExercisePage), findsOneWidget);
  });
}
