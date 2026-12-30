import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/widgets/motion_coach_card.dart';
import 'package:parkiwell/motion_coach/motion_exercise_catalog.dart';
import 'package:parkiwell/motion_coach/motion_reference_library.dart';
import 'package:parkiwell/widgets/app_page.dart';
import 'package:parkiwell/widgets/modern_button.dart';

import 'phone.dart';
import 'real_font.dart';

void main() {
  late List<String> opened;
  late int haptics;

  setUp(() {
    opened = [];
    haptics = 0;
  });

  MotionCoachCard card({
    bool isReturning = true,
    String? doneToday,
    String? reason,
  }) => MotionCoachCard(
    onOpenAll: () => opened.add('all'),
    next: isReturning ? seatedForwardReachExercise : null,
    onOpenNext: isReturning ? () => opened.add('next') : null,
    doneToday: doneToday,
    reason: reason,
  );

  Future<void> pumpCard(
    WidgetTester tester,
    MotionCoachCard card, {
    Size size = usualPhone,
    double textScale = 1,
    bool boldText = false,
  }) async {
    await loadAppFont();
    await tester.runAsync(MotionReferenceLibrary.shared.loadGuidePoses);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') haptics += 1;
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await pumpOnPhone(
      tester,
      AppPage(
        title: '',
        body: PageScroll(child: card),
      ),
      size: size,
      textScale: textScale,
      boldText: boldText,
    );
    await tester.pumpAndSettle();
  }

  testWidgets('invites a new person to choose an exercise', (tester) async {
    await pumpCard(tester, card(isReturning: false));
    expect(
      find.text('Exercise with feedback from your camera.'),
      findsOneWidget,
    );
    expect(find.textContaining('Next:'), findsNothing);
    expect(find.text('All exercises'), findsNothing);

    await tester.tap(find.text('Choose an exercise'));
    expect(opened, ['all']);
  });

  testWidgets('offers a returning person the next exercise and all of them', (
    tester,
  ) async {
    await pumpCard(tester, card());
    expect(
      find.text('Next: ${seatedForwardReachExercise.shortTitle}'),
      findsOneWidget,
    );
    expect(find.textContaining('Seated'), findsOneWidget);

    await tester.tap(find.text('View exercise'));
    await tester.tap(find.text('All exercises'));
    expect(opened, ['next', 'all']);
    expect(haptics, 2, reason: 'one for each tap');
  });

  testWidgets('says what was done today in place of the exercise facts', (
    tester,
  ) async {
    await pumpCard(tester, card(doneToday: 'Arm raise'));
    expect(find.text('Done today: Arm raise'), findsOneWidget);
    expect(find.textContaining('Next:'), findsOneWidget);
    expect(find.textContaining('Seated'), findsNothing);
  });

  testWidgets('a tap that misses the button does the same as the button', (
    tester,
  ) async {
    await pumpCard(tester, card());
    await tester.tap(find.text('Motion Coach'));
    expect(opened, ['next']);
    expect(haptics, 1);

    await pumpCard(tester, card(isReturning: false));
    await tester.tap(find.text('Motion Coach'));
    expect(opened, ['next', 'all']);
  });

  testWidgets('a screen reader finds a heading and two named buttons', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpCard(tester, card());
    expect(
      tester.getSemantics(find.text('Motion Coach')),
      isSemantics(label: 'Motion Coach', isHeader: true, isButton: false),
    );
    final view = find.bySemanticsLabel(
      'View exercise, ${seatedForwardReachExercise.shortTitle}',
    );
    expect(
      tester.getSemantics(view),
      isSemantics(isButton: true, hasTapAction: true),
    );
    expect(
      tester.getSemantics(find.bySemanticsLabel('All exercises')),
      isSemantics(isButton: true, hasTapAction: true),
    );
    tester.semantics.tap(find.semantics.byLabel(RegExp('^View exercise,')));
    expect(opened, ['next']);
    handle.dispose();
  });

  testWidgets('the two buttons share a line only where both labels fit', (
    tester,
  ) async {
    for (final (size, scale, bold, isBeside) in [
      (usualPhone, 1.0, false, true),
      (usualPhone, 1.0, true, true),
      (usualPhone, 1.3, false, false),
      (usualPhone, largestText, false, false),
      (smallPhone, 1.0, false, false),
      (smallPhone, largestText, true, false),
    ]) {
      await pumpCard(
        tester,
        card(),
        size: size,
        textScale: scale,
        boldText: bold,
      );
      expect(tester.takeException(), isNull);
      final view = tester.getRect(find.text('View exercise'));
      final all = tester.getRect(find.text('All exercises'));
      expect(
        view.center.dy == all.center.dy,
        isBeside,
        reason: '$size at $scale, bold $bold',
      );
      expect(
        view.height,
        closeTo(all.height, 0.01),
        reason: 'neither label wraps',
      );
      expect(
        view.height,
        lessThan(2 * 25 * scale.clamp(1, 2)),
        reason: 'one line at $scale',
      );
    }
  });

  testWidgets('large text puts the button right below the name', (
    tester,
  ) async {
    for (final (size, room) in [
      (smallPhone, 242.0),
      (const Size(375, 667), 330.0),
    ]) {
      for (final isReturning in [true, false]) {
        await pumpCard(
          tester,
          card(
            isReturning: isReturning,
            reason: 'Counts toward your weekly movement goal.',
          ),
          size: size,
          textScale: largestText,
        );
        final top = tester.getTopLeft(find.byType(MotionCoachCard)).dy;
        final button = tester.getRect(find.byType(ModernButton).first);
        // The room between the bars of the Practice tab on this phone.
        expect(button.bottom - top, lessThanOrEqualTo(room));
        expect(
          button.bottom,
          lessThan(tester.getTopLeft(find.textContaining('weekly')).dy),
        );
      }
    }
  });
}
