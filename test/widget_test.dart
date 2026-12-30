import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/Main/manage.dart';
import 'package:parkiwell/Main/recovery.dart';
import 'package:parkiwell/Manage/editLog.dart';
import 'package:parkiwell/Manage/schedule.dart';
import 'package:parkiwell/navbar.dart';
import 'package:parkiwell/routes.dart';
import 'package:parkiwell/services/dose_changes.dart';
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:parkiwell/widgets/modern_button.dart';
import 'package:parkiwell/widgets/password_update_dialog.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Singleton singleton;

  Future<void> pumpTestApp(WidgetTester tester, {required Widget home}) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(),
        darkTheme: AppTheme.darkTheme(),
        themeMode: ThemeMode.light,
        routes: namedRoutes,
        home: home,
      ),
    );
  }

  setUpAll(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    singleton = Singleton();
  });

  setUp(() {
    singleton.log.clear();
    singleton.logIDs.clear();
    singleton.schedule.clear();
    singleton.scheduleIDs.clear();
    singleton.medicationEvents.clear();
    singleton.name = '[Name]';
    singleton.email = '[Email]';
    singleton.firstTime = true;
    singleton.page = AppTab.home;
    singleton.postNum = 0;
    singleton.recoverySessions.clear();
    singleton.weeklySpeechExerciseGoal = 4;
    singleton.weeklyPhysicalExerciseGoal = 4;
  });

  testWidgets('Password update dialog validates the new password', (
    tester,
  ) async {
    await pumpTestApp(
      tester,
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => showPasswordUpdateDialog(context),
          child: const Text('Open password update'),
        ),
      ),
    );

    await tester.tap(find.text('Open password update'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'short');
    await tester.enterText(find.byType(TextField).last, 'short');
    await tester.tap(find.text('Update password'));
    // The error vibration is two taps a moment apart.
    await tester.pump(const Duration(milliseconds: 200));

    String? passwordError() => tester
        .widget<TextField>(find.byType(TextField).first)
        .decoration!
        .errorText;
    expect(passwordError(), 'Use at least 8 characters.');
    // The line of help gives way to the same words as an error.
    expect(find.text('Use at least 8 characters.'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'long enough');
    await tester.tap(find.text('Update password'));
    await tester.pumpAndSettle(const Duration(milliseconds: 200));

    expect(passwordError(), isNull);
    expect(
      find.text('The passwords do not match. Type the new password again.'),
      findsOneWidget,
    );
  });

  testWidgets('Medication action exposes and records an adherence event', (
    tester,
  ) async {
    singleton.schedule.add(<String>['Levodopa', '100mg', 'Everyday']);
    singleton.scheduleIDs.add('schedule-1');

    await pumpTestApp(tester, home: const ScheduleScreen());
    // The list offers the due dose without opening the medication.
    expect(find.widgetWithText(ModernButton, 'Mark as taken'), findsOneWidget);

    await tester.tap(find.text('Levodopa').first);
    await tester.pumpAndSettle();
    expect(find.text('Schedule'), findsOneWidget);
    expect(find.text('Every day'), findsOneWidget);
    expect(find.widgetWithText(ModernButton, 'Mark as taken'), findsOneWidget);
    expect(find.text('Taken earlier or skipped'), findsOneWidget);

    final saved = await tester.runAsync(
      () => singleton.recordDose(
        singleton.scheduleIDs.first,
        mark: DoseMark.taken,
        now: DateTime.now(),
      ),
    );

    expect(saved?.result, DoseResult.saved);
    expect(singleton.medicationEvents, hasLength(1));
    expect(singleton.medicationEvents.single['status'], 'taken');
    expect(singleton.medicationEvents.single['schedule_id'], 'schedule-1');
  });

  test('Backup export and import round-trips core data', () async {
    singleton.name = 'Alex';
    singleton.email = 'alex@example.com';
    singleton.log.add(<String>['09:00, 10 February 2026', 'Fatigue', 'Mild']);
    singleton.logIDs.add('log-1');
    singleton.schedule.add(<String>['Levodopa', '100mg', 'Everyday']);
    singleton.scheduleIDs.add('schedule-1');

    final backup = await singleton.exportBackupJson();

    singleton.name = '[Name]';
    singleton.email = '[Email]';
    singleton.log.clear();
    singleton.logIDs.clear();
    singleton.schedule.clear();
    singleton.scheduleIDs.clear();

    final imported = await singleton.importBackupJson(backup);

    expect(imported, isTrue);
    expect(singleton.name, equals('Alex'));
    expect(singleton.email, equals('alex@example.com'));
    expect(singleton.log.length, equals(1));
    expect(singleton.schedule.length, equals(1));
    // Restored entities must be journaled for upload, or the next cloud
    // load would clear local state and silently destroy the restore.
    expect(singleton.pendingMutationCount, greaterThanOrEqualTo(2));
  });

  testWidgets('Manage and recovery screens expose core task flows', (
    tester,
  ) async {
    await pumpTestApp(tester, home: const ManageScreen());
    // With nothing saved, each view invites its first entry.
    expect(find.text('Add a medication'), findsOneWidget);
    await tester.tap(find.text('Symptoms'));
    await tester.pumpAndSettle();
    expect(find.text('Log a symptom'), findsOneWidget);
    expect(find.text('Recent symptoms'), findsNothing);

    await pumpTestApp(tester, home: const RecoveryScreen());
    expect(find.text('Plan'), findsOneWidget);
    expect(find.text('History'), findsOneWidget);
    expect(find.text('Ways to practice'), findsOneWidget);
    expect(find.text('0 of 4 sessions completed'), findsNWidgets(2));
  });

  testWidgets('Recovery logging confirms a date and History reflects saves', (
    tester,
  ) async {
    await pumpTestApp(tester, home: const RecoveryScreen());

    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Log a completed session'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Log a completed session'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Movement video'));
    await tester.pumpAndSettle();

    expect(find.text('Which video did you complete?'), findsOneWidget);
    final planned = singleton.recommendedPhysicalExerciseIds(limit: 1).single;
    final video = find.text(singleton.exercises[planned]!.first).last;
    await tester.ensureVisible(video);
    await tester.pumpAndSettle();
    await tester.tap(video);
    await tester.pumpAndSettle();

    expect(find.text('When did you complete it?'), findsOneWidget);
    expect(find.text('Add to history'), findsOneWidget);
    expect(find.text('Today'), findsOneWidget);

    Navigator.of(tester.element(find.text('When did you complete it?'))).pop();
    await tester.pump(const Duration(milliseconds: 240));

    final exerciseId = singleton.exercises.keys.first;
    singleton.recoverySessions.add(<String, dynamic>{
      'id': 'history-preview',
      'type': Singleton.recoveryTypePhysical,
      'video_id': exerciseId,
      'title': singleton.exercises[exerciseId]!.first,
      'completed_at': DateTime.now().toIso8601String(),
    });
    await pumpTestApp(tester, home: const RecoveryScreen());

    expect(singleton.totalRecoverySessions, equals(1));

    await tester.tap(find.text('History').first);
    await tester.pump(const Duration(milliseconds: 240));

    expect(find.text('1 practice day'), findsOneWidget);
    expect(find.text('1 session in the last 4 weeks'), findsOneWidget);
  });

  testWidgets('Symptom entry exposes historical date logging', (tester) async {
    await pumpTestApp(tester, home: const EditLogScreen());
    await tester.pumpAndSettle();

    // The time is now unless the person changes it.
    expect(find.text('Now'), findsOneWidget);
    expect(find.text('Date'), findsNothing);
    await tester.ensureVisible(find.text('Date and time'));
    await tester.pump();
    await tester.tap(find.text('Date and time'));
    await tester.pumpAndSettle();
    expect(find.text('Today'), findsOneWidget);

    await tester.ensureVisible(find.text('Date'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Date'));
    await tester.pumpAndSettle();
    expect(find.text('Date of the symptom'), findsOneWidget);
    // The last seven days come first, and any earlier date after them.
    expect(find.text('Yesterday'), findsOneWidget);
    await tester.ensureVisible(find.text('Choose another date'));
    await tester.tap(find.text('Choose another date'));
    await tester.pumpAndSettle();
    final picker = tester.widget<CalendarDatePicker>(
      find.byType(CalendarDatePicker),
    );
    expect(picker.firstDate, DateTime(2000));
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Time'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Time'));
    await tester.pumpAndSettle();

    expect(find.text('Select a time'), findsOneWidget);
    expect(find.byType(CupertinoDatePicker), findsOneWidget);
    expect(find.text('Set time'), findsOneWidget);
  });

  testWidgets('Navbar renders all primary tabs', (tester) async {
    singleton.firstTime = false;
    singleton.name = 'Test User';

    await pumpTestApp(tester, home: const Navbar());

    expect(find.text('Home'), findsWidgets);
    expect(find.text('Health'), findsWidgets);
    expect(find.text('Practice'), findsWidgets);
    expect(find.text('Community'), findsWidgets);
    expect(find.text('Profile'), findsWidgets);
  });
}
