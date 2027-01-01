import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/Manage/confirm_delete.dart';
import 'package:parkiwell/settings/settings_widgets.dart';
import 'package:parkiwell/theme/app_text_scaler.dart';
import 'package:parkiwell/theme/app_icons.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:parkiwell/widgets/adaptive_layout.dart';
import 'package:parkiwell/widgets/app_feedback.dart';
import 'package:parkiwell/widgets/app_page.dart';
import 'package:parkiwell/widgets/empty_state.dart';
import 'package:parkiwell/widgets/labeled_field.dart';
import 'package:parkiwell/widgets/modern_button.dart';
import 'package:parkiwell/widgets/status_card.dart';
import 'package:parkiwell/widgets/weekly_goal.dart';

void main() {
  Future<void> pump(
    WidgetTester tester,
    Widget child, {
    double textScale = 1,
  }) async {
    await tester.binding.setSurfaceSize(const Size(320, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(),
        builder: (context, page) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: AppTextScaler(TextScaler.linear(textScale))),
          child: page!,
        ),
        home: Scaffold(body: SingleChildScrollView(child: child)),
      ),
    );
    await tester.pumpAndSettle();
  }

  Widget goal(int done, int goal) => WeeklyGoalProgress(
    label: 'Movement',
    done: done,
    goal: goal,
    color: Colors.teal,
  );

  testWidgets('a weekly goal states the count in words', (tester) async {
    for (final (int done, int target, String text) in [
      (0, 0, 'No sessions yet'),
      (1, 0, '1 session'),
      (0, 1, '0 of 1 session'),
      (2, 4, '2 of 4 sessions'),
      (4, 4, '4 sessions. Goal reached.'),
      (6, 4, '6 sessions. Goal reached.'),
    ]) {
      await pump(tester, goal(done, target));
      expect(find.text(text), findsOneWidget, reason: '$done of $target');
    }
  });

  testWidgets('a screen reader hears the goal once and only when it is set', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    for (final (int done, int target, String label) in [
      (0, 0, 'Movement, No sessions yet'),
      (2, 4, 'Movement, 2 of 4 sessions this week'),
      (6, 4, 'Movement, 6 sessions this week, goal reached'),
    ]) {
      await pump(tester, goal(done, target));
      expect(find.bySemanticsLabel(label), findsOneWidget);
    }
    handle.dispose();
  });

  testWidgets('a label names one field and heads a group of choices', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pump(
      tester,
      const Column(
        children: [
          LabeledField(label: 'Medication', child: TextField()),
          LabeledField(
            label: 'Severity',
            isGroup: true,
            child: Column(children: [Text('Mild'), Text('Severe')]),
          ),
        ],
      ),
    );
    expect(
      tester.getSemantics(find.byType(TextField)),
      isSemantics(label: 'Medication', isTextField: true, isHeader: false),
    );
    expect(find.bySemanticsLabel('Medication'), findsOneWidget);
    expect(
      tester.getSemantics(find.text('Severity')),
      isSemantics(label: 'Severity', isHeader: true),
    );
    handle.dispose();
  });

  testWidgets('components fit a small phone at the largest text', (
    tester,
  ) async {
    await pump(
      tester,
      Column(
        children: [
          StatusCard(
            title: 'Backup incomplete',
            tone: StatusTone.attention,
            lines: const ['149 changes have not been backed up.'],
            actions: [ModernButton(text: 'Back up now', onPressed: () {})],
          ),
          goal(6, 4),
          WeeklyGoalStepper(
            label: 'Movement sessions',
            value: 4,
            onChanged: (_) {},
          ),
          EmptyState(
            title: 'No completed sessions yet',
            body: 'Completed movement and speech sessions will appear here.',
            actionLabel: 'Browse sessions',
            onAction: () {},
          ),
          const FactsLine([
            (AppIcons.repetitions, '3 to 5 repetitions'),
            (AppIcons.seated, 'Seated'),
          ]),
        ],
      ),
      textScale: 3.1,
    );
    expect(tester.takeException(), isNull);
    expect(find.text('3 to 5 repetitions'), findsOneWidget);
    expect(find.text('Seated'), findsOneWidget);
  });

  testWidgets('keyboard focus draws a ring around the button', (tester) async {
    for (final (theme, colors, isOutlined) in [
      (AppTheme.lightTheme(), AppTheme.lightColors, false),
      (AppTheme.darkTheme(), AppTheme.darkColors, false),
      (AppTheme.darkTheme(), AppTheme.darkColors, true),
    ]) {
      final key = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(
            body: Center(
              child: RepaintBoundary(
                key: key,
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: ModernButton(
                    text: 'Save',
                    isOutlined: isOutlined,
                    onPressed: () {},
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      final box = key.currentContext!.findRenderObject()!;
      final button = tester.getRect(find.byType(ModernButton));
      final origin = tester.getRect(find.byKey(key)).topLeft;
      final pixels = await tester.runAsync(() async {
        final image = await (box as RenderRepaintBoundary).toImage();
        final bytes = await image.toByteData();
        final width = image.width;
        image.dispose();
        return (Offset at) => Color(
          0xFF000000 |
              bytes!.getUint32((at.dy.floor() * width + at.dx.floor()) * 4) >>
                  8,
        );
      });
      final top = button.topCenter - origin;
      expect(pixels!(top - const Offset(0, 5)), colors.textPrimary);
      // The gap shows the page, so the ring never touches the fill.
      expect(pixels(top - const Offset(0, 2)), isNot(colors.textPrimary));
    }
  });

  testWidgets('a question about deleting starts with the safe answer', (
    tester,
  ) async {
    for (final scale in [1.0, 3.12]) {
      bool? answer;
      await pump(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () async => answer = await confirmDelete(
              context,
              title: 'Delete this recording?',
              message: 'This cannot be undone.',
              keepLabel: 'Keep recording',
              deleteLabel: 'Delete recording',
            ),
            child: const Text('Open'),
          ),
        ),
        textScale: scale,
      );
      for (final (label, deletes) in [
        ('Keep recording', false),
        ('Delete recording', true),
      ]) {
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 1));
        final keep = find.widgetWithText(FilledButton, 'Keep recording');
        final delete = find.widgetWithText(TextButton, 'Delete recording');
        expect(find.byType(FilledButton), findsOneWidget);
        expect(
          tester.getRect(delete).top,
          greaterThanOrEqualTo(tester.getRect(keep).bottom + 8),
        );
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
        expect(answer, deletes);
      }
    }
  });

  testWidgets('a screen reader can jump to the title of a status card', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    const card = 'In an emergency, call your local emergency number.';
    await pump(tester, const StatusCard(title: 'Urgent help', lines: [card]));
    expect(
      tester.getSemantics(find.text('Urgent help')),
      isSemantics(label: 'Urgent help', isHeader: true),
    );
    expect(
      tester.getSemantics(find.text(card)),
      isSemantics(label: card, isHeader: false),
    );

    // A card that announces itself is read as a whole.
    await pump(
      tester,
      const StatusCard(title: 'Urgent help', lines: [card], isLive: true),
    );
    expect(
      tester.getSemantics(find.text(card)),
      isSemantics(
        label: 'Urgent help\n$card',
        isHeader: true,
        isLiveRegion: true,
      ),
    );
    handle.dispose();
  });

  testWidgets('every switch of a group starts at the same edge', (
    tester,
  ) async {
    for (final scale in [1.0, 3.1]) {
      await pump(
        tester,
        GroupedSection(
          children: [
            SwitchRow(title: 'Mood', value: true, onChanged: (_) {}),
            SwitchRow(
              title: 'Medication doses and schedules',
              value: true,
              onChanged: (_) {},
            ),
          ],
        ),
        textScale: scale,
      );
      final left = tester.getTopLeft(find.text('Mood')).dx;
      expect(left, closeTo(20, 1), reason: 'at $scale');
      expect(
        tester.getTopLeft(find.textContaining('Medication doses')).dx,
        left,
      );
    }
  });

  testWidgets('a dialog keeps the answer that loses data last', (tester) async {
    late BuildContext context;
    await pump(
      tester,
      Builder(
        builder: (inner) {
          context = inner;
          return const SizedBox();
        },
      ),
      textScale: 2,
    );
    final answer = showChoiceDialog<String>(
      context,
      title: 'Sign out?',
      message: '2 changes have not been backed up.',
      primary: const DialogChoice('Back up first', 'back up'),
      others: const [
        DialogChoice('Sign out without backing up', 'out', isDestructive: true),
      ],
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    double top(String text) => tester.getTopLeft(find.text(text)).dy;
    expect(top('Back up first'), lessThan(top('Cancel')));
    expect(top('Cancel'), lessThan(top('Sign out without backing up')));
    await tester.tap(find.text('Sign out without backing up'));
    await tester.pumpAndSettle();
    expect(await answer, 'out');
  });
}
