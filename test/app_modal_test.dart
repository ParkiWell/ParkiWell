import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/widgets/app_feedback.dart';
import 'package:parkiwell/widgets/app_modal.dart';
import 'package:parkiwell/widgets/guide_dialog.dart';
import 'package:parkiwell/widgets/modern_button.dart';
import 'package:parkiwell/widgets/settle_touches.dart';

import 'phone.dart';
import 'real_font.dart';

void main() {
  setUpAll(loadAppFont);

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
