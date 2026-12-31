import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/Manage/custom_symptom_sheet.dart';
import 'package:parkiwell/Recovery/goal_editor_sheet.dart';
import 'package:parkiwell/Recovery/session_picker_sheet.dart';
import 'package:parkiwell/home/dose_sheet.dart';
import 'package:parkiwell/legal/legal_consent.dart';
import 'package:parkiwell/motion_coach/motion_exercise_catalog.dart';
import 'package:parkiwell/motion_coach/motion_report_source_sheet.dart';
import 'package:parkiwell/services/today_plan.dart';
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/widgets/app_feedback.dart';
import 'package:parkiwell/widgets/app_modal.dart';
import 'package:parkiwell/widgets/date_time_controls.dart';
import 'package:parkiwell/widgets/day_chooser.dart';
import 'package:parkiwell/widgets/edit_profile_sheet.dart';
import 'package:parkiwell/widgets/guide_dialog.dart';
import 'package:parkiwell/widgets/modern_button.dart';
import 'package:parkiwell/widgets/settle_touches.dart';
import 'package:parkiwell/widgets/sheet_frame.dart';
import 'package:parkiwell/widgets/status_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'phone.dart';
import 'real_font.dart';
import 'whole_words.dart';

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await loadAppFont();
  });

  late List<String> answers;
  setUp(() => answers = []);

  /// A page that is one large button for [open].
  Widget opener(void Function(BuildContext context) open) => Scaffold(
    body: Builder(
      builder: (context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => open(context),
        child: const SizedBox.expand(child: Text('Open')),
      ),
    ),
  );

  Widget choices(BuildContext context) => SizedBox(
    height: 420,
    child: Column(
      children: [
        for (final answer in ['Taken', 'Skipped', 'Clear'])
          Expanded(
            child: SizedBox(
              width: double.infinity,
              child: ModernButton(
                text: answer,
                onPressed: () => answers.add(answer),
              ),
            ),
          ),
      ],
    ),
  );

  final openers = <String, void Function(BuildContext)>{
    'a sheet': (context) =>
        showAppSheet<void>(context: context, builder: choices),
    'a dialog': (context) => showAppDialog<void>(
      context: context,
      builder: (context) => Dialog(child: choices(context)),
    ),
    'a guide': (context) => showGuideDialog(
      context,
      icon: Icons.info,
      title: 'About',
      body: 'A guide.',
    ),
  };

  group('the way out of a sheet', () {
    final now = DateTime(2026, 12, 30, 12);
    // Each sheet with the name of its own way out, or null for "Close".
    final sheets = <(String?, void Function(BuildContext))>[
      (
        null,
        (context) => showDoseSheet(context, [
          PlannedDose(
            scheduleId: 'a',
            name: 'Carbidopa/levodopa/entacapone',
            slot: now,
          ),
        ], now: now),
      ),
      (null, showCustomSymptomSheet),
      (null, showLogKindSheet),
      (
        null,
        (context) => showSessionPickerSheet(
          context,
          singleton: Singleton(),
          kind: LogKind.values.first,
        ),
      ),
      (
        null,
        (context) => showGoalEditorSheet(
          context,
          speechGoal: 0,
          movementGoal: 3,
          onSave: (_, _) async => true,
        ),
      ),
      (
        null,
        (context) => showDayChooser(
          context: context,
          title: 'Completion date',
          selected: DateTime(2026, 12, 30),
          first: DateTime(2026),
          last: DateTime(2026, 12, 30),
        ),
      ),
      (null, showLegalDocuments),
      (
        null,
        (context) => showVideoSourceSheet(context, seatedArmRaiseExercise),
      ),
      ('Cancel', showEditProfileSheet),
      (
        'Cancel',
        (context) => showParkiWellTimePicker(
          context: context,
          initialTime: const TimeOfDay(hour: 8, minute: 0),
          title: 'Time',
        ),
      ),
    ];

    for (final (index, (own, open)) in sheets.indexed) {
      testWidgets('is one button in view, sheet $index', (tester) async {
        for (final (size, scale) in const [
          (smallPhone, 1.0),
          (Size(375, 667), 1.35),
          (smallPhone, largestText),
        ]) {
          await pumpOnPhone(tester, opener(open), size: size, textScale: scale);
          await tester.tap(find.text('Open'));
          await tester.pumpAndSettle();
          final close = find.byTooltip('Close');
          if (own != null) {
            expect(close, findsNothing);
            expect(find.text(own), findsOneWidget);
          } else {
            expect(find.text('Cancel'), findsNothing);
            expect(find.text('Back'), findsNothing);
            final button = tester.getRect(close.hitTestable());
            expect(button.shortestSide, greaterThanOrEqualTo(48));
            final title = find.descendant(
              of: find.byType(SheetTitle),
              matching: find.byType(RichText),
            );
            expect(tester.getRect(title.first).overlaps(button), isFalse);
            expect(splitWords(tester), isEmpty, reason: 'at $scale');
            await tester.tap(close);
            await tester.pumpAndSettle();
            expect(find.byType(BottomSheet), findsNothing);
          }
          await tester.pumpWidget(const SizedBox());
        }
      });
    }

    testWidgets('is "Back" while the sheet of a dose asks for the time', (
      tester,
    ) async {
      await pumpOnPhone(tester, opener(sheets.first.$2));
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Taken at another time'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Close'), findsNothing);
      await tester.tap(find.text('Back'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Close'), findsOneWidget);
    });

    testWidgets('asks first when a form has changes', (tester) async {
      await pumpOnPhone(tester, opener(showCustomSymptomSheet));
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Hand cramps');
      await tester.pump();
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(find.text('Add this symptom?'), findsOneWidget);
      expect(find.text('Hand cramps'), findsOneWidget);
    });
  });

  bool isOpen() =>
      find.byType(BottomSheet).evaluate().isNotEmpty ||
      find.byType(Dialog).evaluate().isNotEmpty ||
      find.text('Got it').evaluate().isNotEmpty;

  for (final MapEntry(key: name, value: open) in openers.entries) {
    testWidgets('$name ignores the second tap of a tremor everywhere', (
      tester,
    ) async {
      for (final gap in [100, 200, 300, 400, 500]) {
        for (var y = 60.0; y < usualPhone.height; y += 80) {
          await pumpOnPhone(tester, opener(open));
          await tester.tapAt(Offset(200, y));
          await tester.pump();
          await passTime(tester, Duration(milliseconds: gap));
          await tester.tapAt(Offset(200, y));
          await passTime(tester, const Duration(milliseconds: 700));
          expect(isOpen(), isTrue, reason: 'gap $gap, y $y');
          expect(answers, isEmpty, reason: 'gap $gap, y $y');
          await tester.pumpWidget(const SizedBox());
        }
      }
    });

    testWidgets('$name closes on a tap beside it afterwards', (tester) async {
      await pumpOnPhone(tester, opener(open));
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(200, 30));
      await tester.pumpAndSettle();
      expect(isOpen(), isFalse);
    });

    testWidgets('$name appears at once under Reduce Motion', (tester) async {
      await pumpOnPhone(tester, opener(open), reduceMotion: true);
      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1));
      final part = find.text(name == 'a guide' ? 'Got it' : 'Skipped');
      final first = tester.getRect(part);
      await tester.pumpAndSettle();
      expect(tester.getRect(part), first);
    });
  }

  testWidgets('a screen reader can answer while touches are held back', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpOnPhone(tester, opener(openers['a sheet']!));
    await tester.tap(find.text('Open'));
    await tester.pump();
    await passTime(tester, const Duration(milliseconds: 100));
    tester.semantics.tap(find.semantics.byLabel('Skipped'));
    await tester.pump();
    expect(answers, ['Skipped']);
    await tester.pumpAndSettle();
    handle.dispose();
  });

  testWidgets('new controls in one place start a new pause', (tester) async {
    var taps = 0;
    Widget page(int step) => MaterialApp(
      home: SettleTouches(
        trigger: step,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => taps += 1,
          child: const SizedBox.expand(),
        ),
      ),
    );
    await tester.pumpWidget(page(1));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(100, 100));
    expect(taps, 1);
    await tester.pumpWidget(page(2));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tapAt(const Offset(100, 100));
    expect(taps, 1);
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(100, 100));
    expect(taps, 2);
  });

  testWidgets('sheets have one width on an iPad', (tester) async {
    await pumpOnPhone(
      tester,
      opener(openers['a sheet']!),
      size: const Size(1032, 1376),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    final surface = find.descendant(
      of: find.byType(BottomSheet),
      matching: find.byType(Material),
    );
    expect(tester.getSize(surface.first).width, 620);
  });

  testWidgets('a question shows its lists and its warning before the answers', (
    tester,
  ) async {
    for (final (size, scale) in [
      (smallPhone, 1.0),
      (usualPhone, largestText),
    ]) {
      await pumpOnPhone(
        tester,
        opener(
          (context) => showChoiceDialog<bool>(
            context,
            title: 'Export a file?',
            message: 'You can restore it later.',
            details: const [
              DialogList('Included:', ['Medications', 'Practice sessions']),
              StatusCard(title: 'Not encrypted', tone: StatusTone.attention),
            ],
            primary: const DialogChoice('Export file', true),
          ),
        ),
        size: size,
        textScale: scale,
      );
      await tester.tapAt(const Offset(100, 100));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      double top(String text) =>
          tester.getTopLeft(find.text(text, skipOffstage: false)).dy;
      final order = [
        'You can restore it later.',
        'Included:',
        'Medications',
        'Practice sessions',
        'Not encrypted',
        'Export file',
      ].map(top).toList();
      expect(order, [...order]..sort());
      await tester.pumpWidget(const SizedBox());
    }
  });

  group('a question', () {
    const warning =
        "3 changes haven't been backed up. If you sign out now, they will be "
        'permanently deleted from this device.';
    void ask(BuildContext context) => showChoiceDialog<String>(
      context,
      title: 'Sign out of ParkiWell?',
      message: warning,
      primary: const DialogChoice('Back up first', 'back'),
      others: const [
        DialogChoice('Sign out without backing up', 'out', isDestructive: true),
      ],
    ).then((answer) => answers.add('$answer'));

    for (final size in [smallPhone, usualPhone]) {
      testWidgets('puts every answer after the whole warning on $size', (
        tester,
      ) async {
        await pumpOnPhone(
          tester,
          opener(ask),
          size: size,
          textScale: largestText,
        );
        await tester.tapAt(const Offset(100, 100));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(tester.getTopLeft(find.text('Sign out of ParkiWell?')).dy, 40);
        final message = tester.getRect(find.text(warning));
        final first = find.text('Back up first', skipOffstage: false);
        final last = find.text(
          'Sign out without backing up',
          skipOffstage: false,
        );
        expect(tester.getRect(first).top, greaterThan(message.bottom));
        expect(
          tester.getRect(last).top,
          greaterThan(
            tester.getRect(find.text('Cancel', skipOffstage: false)).bottom,
          ),
        );
        await tester.ensureVisible(last);
        await tester.pump();
        await tester.tap(last);
        await tester.pumpAndSettle();
        expect(answers, ['out']);
      });
    }

    testWidgets('stays a dialog at ordinary text', (tester) async {
      await pumpOnPhone(tester, opener(ask));
      await tester.tapAt(const Offset(100, 100));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(answers, ['null']);
    });
  });

  testWidgets('a typed answer to a semantics action is not a touch', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpOnPhone(tester, opener(openers['a dialog']!));
    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(
      tester
          .getSemantics(find.bySemanticsLabel('Taken'))
          .getSemanticsData()
          .hasAction(SemanticsAction.tap),
      isTrue,
    );
    await tester.pumpAndSettle();
    handle.dispose();
  });
}
