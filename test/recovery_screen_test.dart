import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/Main/recovery.dart';
import 'package:parkiwell/Recovery/exercise.dart';
import 'package:parkiwell/Recovery/practice_calendar.dart';
import 'package:parkiwell/Recovery/recovery_data.dart';
import 'package:parkiwell/Recovery/recovery_library_screen.dart';
import 'package:parkiwell/Recovery/recovery_plan_view.dart';
import 'package:parkiwell/Recovery/session_player.dart';
import 'package:parkiwell/Recovery/speech.dart';
import 'package:parkiwell/community/community_widgets.dart' show ChoicePill;
import 'package:parkiwell/profile/profile_facts.dart';
import 'package:parkiwell/services/today_plan.dart';
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:parkiwell/utils/date_words.dart';
import 'package:parkiwell/widgets/recovery_lesson_card.dart';
import 'package:parkiwell/widgets/session_completion_bar.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:webview_flutter/webview_flutter.dart';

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
    expect(groups.last.title, 'Duration unavailable');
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

    test('Practice, Home, and Profile count the same week', () {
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
      final home = TodayPlan.build(
        schedule: const [],
        scheduleIds: const [],
        doses: DoseLog.empty,
        log: const [],
        recoverySessions: singleton.recoverySessions,
        movementGoal: 4,
        speechGoal: 4,
        now: now,
      ).week;
      final profile = ProfileFacts.of(singleton).week;
      for (final other in [home, profile]) {
        expect(week.movement, other.movement);
        expect(week.speech, other.speech);
      }
      expect(week.done, greaterThan(0));
    });
  });

  test('completions and lengths read naturally for every count', () {
    expect(completionLabel(1), 'Completed once');
    expect(completionLabel(2), 'Completed twice');
    expect(completionLabel(11), 'Completed 11 times');
    expect(minutesLabel(1), '1 minute');
    expect(minutesLabel(35), '35 minutes');
  });

  test('history times name the day, and the year only for another year', () {
    final now = DateTime(2026, 12, 28, 19);
    expect(
      formatHistoryTime(DateTime(2026, 12, 28, 7, 5), now, is24Hour: false),
      'Today, 7:05 AM',
    );
    expect(
      formatHistoryTime(DateTime(2026, 12, 27, 0, 30, 9), now, is24Hour: false),
      'Yesterday, 12:30 AM',
    );
    expect(
      formatHistoryTime(
        DateTime(2026, 12, 26, 18, 45, 9),
        now,
        is24Hour: false,
      ),
      'Sat, Dec 26, 6:45 PM',
    );
    expect(
      formatHistoryTime(DateTime(2025, 12, 26, 12, 1), now, is24Hour: false),
      'Dec 26, 2025, 12:01 PM',
    );
    // A session logged for a day has no time, and none is made up.
    expect(
      formatHistoryTime(
        completionOn(DateTime(2025, 12, 26)),
        now,
        is24Hour: false,
      ),
      'Dec 26, 2025',
    );
    expect(
      formatHistoryTime(
        DateTime(2026, 12, 26, 18, 45, 0, 0, 7),
        now,
        is24Hour: false,
      ),
      'Sat, Dec 26, 6:45 PM',
    );
    expect(
      formatHistoryTime(DateTime(2026, 12, 28, 19, 29), now, is24Hour: true),
      'Today, 19:29',
    );
    expect(formatHistoryTime(null, now, is24Hour: false), 'Date unavailable');
    expect(nearOrCalendarDay(DateTime(2026, 3, 4), now), 'March 4');
    expect(nearOrCalendarDay(DateTime(2025, 3, 4), now), 'March 4, 2025');
  });

  test('a saved Motion Coach title loses its prefix in either spelling', () {
    for (final prefix in ['Motion coach', 'Motion Coach']) {
      singleton.recoverySessions.add(<String, dynamic>{
        'id': prefix,
        'type': Singleton.recoveryTypePhysical,
        'video_id': '${Singleton.motionSessionIdPrefix}seated',
        'title': '$prefix: Seated foundation',
        'completed_at': DateTime(2026, 3, 4).toIso8601String(),
      });
    }
    final entries = RecoverySnapshot.read(singleton).months.single.entries;
    expect(entries.map((entry) => entry.title).toSet(), {'Seated foundation'});
  });

  test('a session credit carries the source without its prefix', () {
    final session = GuidedSession.fromCatalog('x', PracticeKind.speech, const [
      'Title',
      'Text.',
      '9:55',
      'Source: LSVT Global (YouTube)',
    ]);
    expect(session.source, 'LSVT Global (YouTube)');
    expect(session.spokenSummary, 'Speech, 9 minutes');
  });

  test('the calendar shows four full weeks across a month end', () {
    final days = PracticeCalendar.daysEndingOn(DateTime(2026, 3, 4));

    expect(days, hasLength(28));
    expect(days.first, DateTime(2026, 2, 9));
    expect(days.last, DateTime(2026, 3, 8));
    expect(days.every((day) => day.hour == 0), isTrue);
  });

  testWidgets('one tap starts the suggested session', (tester) async {
    final routes = await pumpRecovery(tester);
    await tester.tap(find.text('Start session'));
    await tester.pumpAndSettle();

    expect(
      singleton.currentURL,
      singleton.recommendedPhysicalExerciseIds(limit: 1).single,
    );
    expect(routes, ['/exerciseVideoScreen']);
  });

  test('a suggestion says why it is shown', () {
    String reason({int completed = 0, int left = 2}) => suggestionReason(
      kind: PracticeKind.speech,
      timesCompleted: completed,
      sessionsLeft: left,
    );
    expect(
      reason(),
      "It isn't in your history yet, and it counts toward your weekly speech "
      'goal.',
    );
    expect(
      reason(completed: 1, left: 0),
      "It's one of the speech sessions you've completed least often.",
    );
  });

  testWidgets('every kind of practice comes before the goals', (tester) async {
    await pumpRecovery(tester);
    final goals = tester.getTopLeft(find.text("This week's practice")).dy;
    for (final text in [
      'Start session',
      'Motion Coach',
      'Movement sessions',
      'Speech sessions',
    ]) {
      expect(tester.getTopLeft(find.text(text)).dy, lessThan(goals));
    }
  });

  testWidgets('the movement library filters by length and chair', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(402, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.lightTheme(), home: const ExerciseScreen()),
    );
    await tester.pumpAndSettle();
    int rows() => find.byType(RecoveryLessonCard).evaluate().length;
    expect(rows(), singleton.exercises.length);

    await tester.tap(find.text('Seated or chair'));
    await tester.pumpAndSettle();
    expect(rows(), 5);
    expect(find.text('Seated Workout'), findsOneWidget);
    // It progresses to standing, so the catalog does not call it seated.
    expect(find.text('Move to Improve'), findsNothing);

    await tester.tap(find.widgetWithText(ChoicePill, 'Under 15 min'));
    await tester.pumpAndSettle();
    expect(rows(), 2);

    // A second tap removes each filter.
    await tester.tap(find.widgetWithText(ChoicePill, 'Under 15 min'));
    await tester.tap(find.text('Seated or chair'));
    await tester.pumpAndSettle();
    expect(rows(), singleton.exercises.length);
  });

  testWidgets('a filter with no match offers every session again', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(),
        home: RecoveryLibraryScreen(
          kind: PracticeKind.movement,
          title: 'Movement sessions',
          description: 'Videos.',
          guideTitle: 'About',
          guideBody: 'About.',
          catalog: const {
            'a': ['Chair class', '', '40:00'],
            'b': ['Walk', '', '5:00'],
          },
          sessionCountForVideo: (_) => 0,
        ),
      ),
    );
    await tester.tap(find.text('Seated or chair'));
    await tester.tap(find.widgetWithText(ChoicePill, 'Under 15 min'));
    await tester.pumpAndSettle();
    expect(find.text('No matching sessions'), findsOneWidget);

    await tester.tap(find.text('Show all sessions'));
    await tester.pumpAndSettle();
    expect(find.text('Chair class'), findsOneWidget);
    expect(find.text('Walk'), findsOneWidget);
  });

  testWidgets('the speech library offers no chair filter', (tester) async {
    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.lightTheme(), home: const SpeechScreen()),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ChoicePill), findsNWidgets(3));
    expect(find.text('Seated or chair'), findsNothing);
  });

  testWidgets('another suggestion starts its own session', (tester) async {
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

    await tester.runAsync(
      () => singleton.setTherapyGoals(weeklySpeech: 1, weeklyPhysical: 1),
    );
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
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(singleton.recoverySessions, hasLength(1));

    await openDialog();
    expect(find.text('Remove this session?'), findsOneWidget);
    expect(singleton.recoverySessions, hasLength(1));
  });

  testWidgets('an empty history leads back to the plan', (tester) async {
    await pumpRecovery(tester);
    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Browse sessions'));
    await tester.pumpAndSettle();

    expect(find.byType(RecoveryPlanView), findsOneWidget);
  });

  testWidgets('the calendar gives its totals in words', (tester) async {
    Future<void> show(Map<DateTime, int> days) => tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(),
        home: Scaffold(
          body: PracticeCalendar(
            sessionsByDay: days,
            today: DateTime(2026, 12, 28),
          ),
        ),
      ),
    );

    await show({DateTime(2026, 11, 2): 3});
    expect(find.text('No practice days'), findsOneWidget);
    expect(find.text('No sessions in the last 4 weeks'), findsOneWidget);

    await show({DateTime(2026, 12, 28): 1});
    expect(find.text('1 practice day'), findsOneWidget);
    expect(find.text('1 session in the last 4 weeks'), findsOneWidget);

    await show({DateTime(2026, 12, 28): 2, DateTime(2026, 12, 9): 1});
    expect(find.text('2 practice days'), findsOneWidget);
    expect(find.text('3 sessions in the last 4 weeks'), findsOneWidget);
  });

  testWidgets('without goals the week offers to set them', (tester) async {
    singleton.weeklySpeechExerciseGoal = 0;
    singleton.weeklyPhysicalExerciseGoal = 0;
    await pumpRecovery(tester);
    expect(find.text('Set goals'), findsOneWidget);

    addSession('one', DateTime.now());
    await pumpRecovery(tester);
    singleton.notifyListenersSafe();
    await tester.pumpAndSettle();
    expect(find.text('1 session completed'), findsOneWidget);
    expect(find.text('No goal set'), findsOneWidget);
  });

  testWidgets('extra movement leaves the speech goal open', (tester) async {
    singleton.weeklySpeechExerciseGoal = 1;
    singleton.weeklyPhysicalExerciseGoal = 1;
    addSession('a', DateTime.now());
    addSession('b', DateTime.now());
    await pumpRecovery(tester);

    expect(find.text('2 sessions completed · Goal reached'), findsOneWidget);
    expect(find.text('0 of 1 session completed'), findsOneWidget);
  });

  testWidgets('a missing video offers a retry and leaves completion open', (
    tester,
  ) async {
    var retries = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(),
        home: SessionPlayerPage(
          session: const GuidedSession(
            videoId: 'x',
            kind: PracticeKind.movement,
            title: 'Seated Workout',
          ),
          controller: null,
          isLoading: false,
          youtubeUrl: 'https://www.youtube.com/watch?v=x',
          onRetry: () => retries += 1,
          onLog: (_) async => 1,
        ),
      ),
    );
    await tester.tap(find.text('Try again'));
    expect(retries, 1);
    expect(find.text('Mark as complete'), findsOneWidget);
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
    await tester.tap(find.text('Mark as complete'));
    await tester.pumpAndSettle();
    // A quick second tap lands on the closing sheet.
    await tester.tap(find.text('Add to history'));
    await tester.tap(find.text('Add to history'), warnIfMissed: false);
    await tester.pumpAndSettle();

    expect(saves, 1);
    expect(find.text('Added to history'), findsOneWidget);
    expect(find.text('Completed once'), findsOneWidget);
    expect(find.text('Mark as complete'), findsNothing);
  });

  testWidgets('a session already in the history is not added unnoticed', (
    tester,
  ) async {
    addSession('done', DateTime.now());
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(),
        home: SessionPlayerPage(
          session: const GuidedSession(
            videoId: '4wB43bbSdm8',
            kind: PracticeKind.movement,
            title: 'Seated Workout',
          ),
          controller: null,
          isLoading: false,
          youtubeUrl: 'https://www.youtube.com/watch?v=x',
          onLog: (_) async => 2,
        ),
      ),
    );
    // Opening the session saved nothing.
    expect(singleton.recoverySessions, hasLength(1));

    await tester.tap(find.text('Mark as complete'));
    await tester.pumpAndSettle();
    expect(find.textContaining('already in your history'), findsOneWidget);
    expect(find.text('Add another session'), findsOneWidget);

    await tester.tap(find.text('Yesterday'));
    await tester.pumpAndSettle();
    expect(find.textContaining('already in your history'), findsNothing);
    expect(find.text('Add to history'), findsOneWidget);
  });

  testWidgets('the sheet stays open while it saves, and a past day is saved '
      'without a time', (tester) async {
    final saved = Completer<int>();
    final times = <DateTime>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(),
        home: Scaffold(
          bottomNavigationBar: SessionCompletionBar(
            title: 'Seated Workout',
            onLog: (time) {
              times.add(time);
              return saved.future;
            },
          ),
        ),
      ),
    );
    await tester.tap(find.text('Mark as complete'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Yesterday'));
    await tester.tap(find.text('Add to history'));
    await tester.pump();

    final title = find.text('When did you complete it?');
    await tester.tapAt(const Offset(200, 20));
    await tester.pump(const Duration(seconds: 1));
    expect(title, findsOneWidget);
    await tester.fling(title, const Offset(0, 500), 3000);
    await tester.pump(const Duration(seconds: 1));
    expect(title, findsOneWidget);

    saved.complete(1);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Added to history'), findsOneWidget);
    final now = DateTime.now();
    expect(times, [DateTime(now.year, now.month, now.day - 1, 12)]);
  });

  test('a replaced load does not remove the player', () {
    WebResourceError error(int code, {bool isMain = true}) => WebResourceError(
      errorCode: code,
      description: 'x',
      isForMainFrame: isMain,
    );
    expect(isPlayerFailure(error(-1009)), isTrue);
    expect(isPlayerFailure(error(-999)), isFalse);
    expect(isPlayerFailure(error(-1009, isMain: false)), isFalse);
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
    await tester.tap(find.text('Mark as complete'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Yesterday'));
    await tester.tap(find.text('Add to history'));
    await tester.pumpAndSettle();

    expect(find.text("Couldn't save this session. Try again."), findsOneWidget);
  });
}
