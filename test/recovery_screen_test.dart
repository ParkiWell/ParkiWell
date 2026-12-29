import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/Main/recovery.dart';
import 'package:parkiwell/Recovery/practice_calendar.dart';
import 'package:parkiwell/Recovery/recovery_data.dart';
import 'package:parkiwell/Recovery/recovery_library_screen.dart';
import 'package:parkiwell/Recovery/recovery_plan_view.dart';
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:parkiwell/widgets/session_completion_bar.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Singleton singleton;

  setUpAll(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    singleton = Singleton();
  });

  setUp(() {
    singleton.recoverySessions.clear();
    singleton.weeklySpeechExerciseGoal = 4;
    singleton.weeklyPhysicalExerciseGoal = 4;
    singleton.currentURL = '';
  });

  void addSession(
    String id,
    DateTime completedAt, {
    String type = Singleton.recoveryTypePhysical,
    String title = 'Seated Workout',
  }) => singleton.recoverySessions.add(<String, dynamic>{
    'id': id,
    'type': type,
    'video_id': type == Singleton.recoveryTypeSpeech
        ? 'dzKy4vKp5_I'
        : '4wB43bbSdm8',
    'title': title,
    'completed_at': completedAt.toIso8601String(),
  });

  Future<List<String?>> pumpRecovery(
    WidgetTester tester, {
    double textScale = 1,
    ThemeMode mode = ThemeMode.light,
  }) async {
    final routes = <String?>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(),
        darkTheme: AppTheme.darkTheme(),
        themeMode: mode,
        onGenerateRoute: (settings) {
          routes.add(settings.name);
          return MaterialPageRoute<void>(builder: (_) => const Scaffold());
        },
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: const Scaffold(body: RecoveryScreen()),
      ),
    );
    await tester.pumpAndSettle();
    routes.clear();
    return routes;
  }

  group('planKinds', () {
    List<String> kinds(int movement, int speech, {bool speechFirst = false}) =>
        planKinds(
          movementLeft: movement,
          speechLeft: speech,
          speechFirst: speechFirst,
          limit: 4,
        ).map((kind) => kind.name).toList();

    test('alternates equal goals and starts with the chosen focus', () {
      expect(kinds(4, 4), ['movement', 'speech', 'movement', 'speech']);
      expect(kinds(4, 4, speechFirst: true), [
        'speech',
        'movement',
        'speech',
        'movement',
      ]);
    });

    test('puts the kind with more left first', () {
      expect(kinds(1, 3), ['speech', 'speech', 'movement', 'speech']);
    });

    test('lists no more sessions than the week has left', () {
      expect(kinds(1, 0), ['movement']);
    });

    test('still offers one of each when nothing is left', () {
      expect(kinds(0, 0), ['movement', 'speech']);
    });
  });

  test('sessionMinutes reads catalog lengths', () {
    expect(sessionMinutes('14:05'), 14);
    expect(sessionMinutes('0:40'), 1);
    expect(sessionMinutes('1:02:00'), 62);
    expect(sessionMinutes(''), isNull);
  });

  test('the library groups every session by length', () {
    final groups = SessionGroup.byLength([
      for (final entry in singleton.speeches.entries)
        GuidedSession.fromCatalog(entry.key, PracticeKind.speech, entry.value),
    ]);

    expect(groups.first.title, 'Under 15 minutes');
    expect(groups.last.title, 'Length not listed');
    expect(
      groups.expand((group) => group.sessions),
      hasLength(singleton.speeches.length),
    );
  });

  group('RecoverySnapshot', () {
    test('groups history by month with the newest session first', () {
      addSession('march', DateTime(2024, 3, 9, 10));
      addSession('april-early', DateTime(2024, 4, 2, 10));
      addSession('april-late', DateTime(2024, 4, 20, 10));

      final months = RecoverySnapshot.read(singleton).months;

      expect(months.map((month) => month.month), [
        DateTime(2024, 4),
        DateTime(2024, 3),
      ]);
      expect(months.first.entries.map((entry) => entry.id), [
        'april-late',
        'april-early',
      ]);
    });

    test('extra sessions of one kind do not complete the week', () {
      singleton.weeklyPhysicalExerciseGoal = 1;
      singleton.weeklySpeechExerciseGoal = 1;
      addSession('a', DateTime.now());
      addSession('b', DateTime.now());
      expect(RecoverySnapshot.read(singleton).week.isComplete, isFalse);

      addSession('c', DateTime.now(), type: Singleton.recoveryTypeSpeech);
      expect(RecoverySnapshot.read(singleton).week.isComplete, isTrue);
    });

    test('week counts match the shared totals', () {
      final now = DateTime.now();
      for (var i = 0; i < 12; i++) {
        addSession(
          's$i',
          now.subtract(Duration(days: i)),
          type: i.isEven
              ? Singleton.recoveryTypeSpeech
              : Singleton.recoveryTypePhysical,
        );
      }
      final week = RecoverySnapshot.read(singleton).week;
      expect(week.movementDone, singleton.weeklyPhysicalExerciseSessions);
      expect(week.speechDone, singleton.weeklySpeechExerciseSessions);
    });
  });

  test('the calendar shows four full weeks across a month end', () {
    final days = PracticeCalendar.daysEndingOn(DateTime(2026, 3, 4));

    expect(days, hasLength(28));
    expect(days.first, DateTime(2026, 2, 9));
    expect(days.last, DateTime(2026, 3, 8));
    expect(days.every((day) => day.hour == 0), isTrue);
  });

  testWidgets('one tap starts the next session', (tester) async {
    final routes = await pumpRecovery(tester);
    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();

    expect(
      singleton.currentURL,
      singleton.recommendedPhysicalExerciseIds(limit: 1).single,
    );
    expect(routes, ['/exerciseVideoScreen']);
  });

  testWidgets('a later row starts its own session', (tester) async {
    final routes = await pumpRecovery(tester);
    final speechId = singleton.recommendedSpeechExerciseIds(limit: 1).single;
    final row = find.text(singleton.speeches[speechId]!.first);
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pumpAndSettle();

    expect(singleton.currentURL, speechId);
    expect(routes, ['/speechAudio']);
  });

  testWidgets('notifications without new sessions do not rebuild the tab', (
    tester,
  ) async {
    await pumpRecovery(tester);
    final before = tester.widget(find.byType(RecoveryPlanView));

    // The singleton notifies after a frame, and the rebuild needs one more.
    singleton.notifyListenersSafe();
    await tester.pumpAndSettle();
    expect(tester.widget(find.byType(RecoveryPlanView)), same(before));

    singleton.setTherapyGoals(weeklySpeech: 1, weeklyPhysical: 1);
    await tester.pumpAndSettle();
    expect(tester.widget(find.byType(RecoveryPlanView)), isNot(same(before)));
  });

  testWidgets('two years of history build only the rows near the screen', (
    tester,
  ) async {
    final now = DateTime.now();
    for (var i = 0; i < 1000; i++) {
      addSession('s$i', now.subtract(Duration(hours: i * 17)));
    }
    await pumpRecovery(tester);
    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();

    expect(find.text('Seated Workout').evaluate().length, lessThan(20));
    expect(tester.allElements.length, lessThan(3000));
  });

  testWidgets('removing a session asks first', (tester) async {
    addSession('only', DateTime.now());
    await pumpRecovery(tester);
    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();

    Future<void> openDialog() async {
      final options = find.byTooltip('Options for Seated Workout');
      await tester.ensureVisible(options);
      await tester.pumpAndSettle();
      await tester.tap(options);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove from history'));
      await tester.pumpAndSettle();
    }

    await openDialog();
    await tester.tap(find.text('Keep'));
    await tester.pumpAndSettle();
    expect(singleton.recoverySessions, hasLength(1));

    await openDialog();
    expect(find.text('Remove from history?'), findsOneWidget);
    expect(singleton.recoverySessions, hasLength(1));
  });

  testWidgets('an empty history leads back to the plan', (tester) async {
    await pumpRecovery(tester);
    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose a session'));
    await tester.pumpAndSettle();

    expect(find.byType(RecoveryPlanView), findsOneWidget);
  });

  testWidgets('large text on a small dark phone lays out without overflow', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    addSession('one', DateTime.now());

    await pumpRecovery(tester, textScale: 2, mode: ThemeMode.dark);
    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('a finished session is saved once per visit', (tester) async {
    var saves = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(),
        home: Scaffold(
          bottomNavigationBar: SessionCompletionBar(
            title: 'Seated Workout',
            onLog: (_) async => saves += 1,
          ),
        ),
      ),
    );
    await tester.tap(find.text('I finished this session'));
    await tester.pumpAndSettle();
    // A quick second tap lands on the closing sheet.
    await tester.tap(find.text('Add to History'));
    await tester.tap(find.text('Add to History'), warnIfMissed: false);
    await tester.pumpAndSettle();

    expect(saves, 1);
    expect(find.text('Added to History'), findsOneWidget);
    expect(find.text('I finished this session'), findsNothing);
  });

  testWidgets('a failed save keeps the sheet open with the reason', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(),
        home: Scaffold(
          bottomNavigationBar: SessionCompletionBar(
            title: 'Seated Workout',
            onLog: (_) async => throw StateError('offline'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('I finished this session'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Yesterday'));
    await tester.tap(find.text('Add to History'));
    await tester.pumpAndSettle();

    expect(
      find.text('This session could not be saved. Try again.'),
      findsOneWidget,
    );
  });
}
