import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/services/tutorial_service.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:parkiwell/widgets/tutorial_overlay.dart';
import 'package:parkiwell/widgets/tutorial_tooltip.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final service = TutorialService();
  final firstTarget = GlobalKey();
  final secondTarget = GlobalKey();
  final missingTarget = GlobalKey();

  setUp(service.dismiss);

  /// Lets the target lookup, its retries, and the advance guard finish.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 1000));
    }
  }

  Future<void> pumpTour(
    WidgetTester tester,
    List<TutorialStep> steps, {
    Size size = const Size(390, 844),
    double textScale = 1,
    bool isRequested = true,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: TutorialOverlay(
          steps: steps,
          child: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  const SizedBox(height: 120),
                  SizedBox(
                    key: firstTarget,
                    height: 80,
                    child: const Text('A'),
                  ),
                  const SizedBox(height: 900),
                  SizedBox(
                    key: secondTarget,
                    height: 80,
                    child: const Text('B'),
                  ),
                  const SizedBox(height: 400),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (isRequested) service.request();
    await settle(tester);
  }

  List<TutorialStep> threeSteps() => <TutorialStep>[
    const TutorialStep(
      title: 'Welcome',
      description: 'Intro',
      actionLabel: 'Start tour',
    ),
    TutorialStep(targetKey: firstTarget, title: 'First', description: 'One'),
    TutorialStep(targetKey: secondTarget, title: 'Second', description: 'Two'),
  ];

  testWidgets('the tour starts when asked for, advances, and ends', (
    tester,
  ) async {
    await pumpTour(tester, threeSteps());

    expect(find.text('Welcome'), findsOneWidget);
    expect(find.text('Step 1 of 3'), findsOneWidget);

    await tester.tap(find.text('Start tour'));
    await settle(tester);
    expect(find.text('First'), findsOneWidget);
    expect(find.text('Step 2 of 3'), findsOneWidget);

    await tester.tap(find.text('Next'));
    await settle(tester);
    expect(find.text('Second'), findsOneWidget);
    // The last card offers Done and no way to skip.
    expect(find.text('Skip tour'), findsNothing);

    await tester.tap(find.text('Done'));
    await settle(tester);
    expect(service.isActive, isFalse);
    expect(find.text('Second'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a target below the fold scrolls into view', (tester) async {
    await pumpTour(tester, threeSteps());
    await tester.tap(find.text('Start tour'));
    await settle(tester);
    await tester.tap(find.text('Next'));
    await settle(tester);

    final target = tester.getRect(find.byKey(secondTarget));
    expect(target.top, greaterThanOrEqualTo(0));
    expect(target.bottom, lessThanOrEqualTo(844));
  });

  testWidgets('Back returns to the previous card', (tester) async {
    await pumpTour(tester, threeSteps());
    expect(find.text('Back'), findsNothing);

    await tester.tap(find.text('Start tour'));
    await settle(tester);
    await tester.tap(find.text('Back'));
    await settle(tester);

    expect(find.text('Welcome'), findsOneWidget);
    expect(service.currentStepIndex, 0);
  });

  testWidgets('a second tap right after a card appears does not skip it', (
    tester,
  ) async {
    await pumpTour(tester, threeSteps());
    await tester.tap(find.text('Start tour'));
    // Long enough for the next card to appear, shorter than the guard.
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('First'), findsOneWidget);

    await tester.tap(find.text('Next'));
    await tester.pump(const Duration(milliseconds: 50));
    expect(service.currentStepIndex, 1);

    await settle(tester);
    await tester.tap(find.text('Next'));
    await settle(tester);
    expect(service.currentStepIndex, 2);
  });

  testWidgets('Skip tour ends the tour', (tester) async {
    await pumpTour(tester, threeSteps());
    await tester.tap(find.text('Skip tour'));
    await settle(tester);

    expect(service.isActive, isFalse);
  });

  testWidgets('an optional step with no target is skipped', (tester) async {
    await pumpTour(tester, <TutorialStep>[
      const TutorialStep(
        title: 'Welcome',
        description: 'Intro',
        actionLabel: 'Start tour',
      ),
      TutorialStep(
        targetKey: missingTarget,
        title: 'Optional',
        description: 'Hidden feature',
        optional: true,
      ),
      TutorialStep(targetKey: firstTarget, title: 'First', description: 'One'),
    ]);

    await tester.tap(find.text('Start tour'));
    await settle(tester);

    expect(find.text('Optional'), findsNothing);
    expect(find.text('First'), findsOneWidget);
  });

  testWidgets('an optional step whose target is an empty box is skipped', (
    tester,
  ) async {
    final emptyTarget = GlobalKey();
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(),
        home: TutorialOverlay(
          steps: <TutorialStep>[
            const TutorialStep(
              title: 'Welcome',
              description: 'Intro',
              actionLabel: 'Start tour',
            ),
            TutorialStep(
              targetKey: emptyTarget,
              title: 'Optional',
              description: 'A feature that is off',
              optional: true,
            ),
            TutorialStep(
              targetKey: firstTarget,
              title: 'First',
              description: 'One',
            ),
          ],
          child: Scaffold(
            body: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // A disabled feature builds an empty box under its key.
                SizedBox.shrink(key: emptyTarget),
                SizedBox(key: firstTarget, height: 80, child: const Text('A')),
              ],
            ),
          ),
        ),
      ),
    );
    service.request();
    await settle(tester);
    await tester.tap(find.text('Start tour'));
    await settle(tester);

    expect(find.text('Optional'), findsNothing);
    expect(find.text('First'), findsOneWidget);
  });

  testWidgets('the card never covers the target it describes', (tester) async {
    final tallTarget = GlobalKey();
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(),
        home: TutorialOverlay(
          steps: <TutorialStep>[
            TutorialStep(
              targetKey: tallTarget,
              title: "Today's activities",
              description:
                  'Home shows the medications scheduled today, the symptoms '
                  'you logged, and your practice this week.',
            ),
          ],
          child: Scaffold(
            body: Column(
              children: [
                // Too little room above the target for the card, and just
                // enough below it once the card's text may scroll.
                const SizedBox(height: 230),
                SizedBox(key: tallTarget, height: 300, width: 350),
              ],
            ),
          ),
        ),
      ),
    );
    service.request();
    await settle(tester);

    final target = tester.getRect(find.byKey(tallTarget));
    final card = tester.getRect(find.byType(TutorialTooltip));
    expect(card.overlaps(target), isFalse);
    // A one-step tour ends on Done.
    expect(find.text('Done').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the tour scrolls a target up when the card has no room', (
    tester,
  ) async {
    final target = GlobalKey();
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(),
        home: TutorialOverlay(
          steps: <TutorialStep>[
            TutorialStep(
              targetKey: target,
              title: 'Movement and speech exercises',
              description:
                  'Find guided exercises, try Motion Coach, set weekly goals, '
                  'and review your practice history.',
            ),
          ],
          child: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  // In clear view, but with too little room on either side
                  // for the card at its natural height.
                  const SizedBox(height: 300),
                  SizedBox(key: target, height: 250, width: 350),
                  const SizedBox(height: 1200),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    service.request();
    await settle(tester);

    final targetRect = tester.getRect(find.byKey(target));
    final card = tester.getRect(find.byType(TutorialTooltip));
    expect(targetRect.top, lessThan(100));
    expect(card.overlaps(targetRect), isFalse);
    // The card's text fits without scrolling inside the card.
    final body = tester.state<ScrollableState>(
      find.descendant(
        of: find.byType(TutorialTooltip),
        matching: find.byType(Scrollable),
      ),
    );
    expect(body.position.maxScrollExtent, 0);
  });

  testWidgets('at the largest text the card body keeps readable room', (
    tester,
  ) async {
    final target = GlobalKey();
    await tester.binding.setSurfaceSize(const Size(402, 874));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(3.1)),
          child: child!,
        ),
        home: TutorialOverlay(
          steps: <TutorialStep>[
            TutorialStep(
              targetKey: target,
              title: 'Movement and speech exercises',
              description:
                  'Find guided exercises, try Motion Coach, set weekly goals, '
                  'and review your practice history.',
            ),
          ],
          child: Scaffold(
            body: Column(
              children: [
                // Neither side has room for the whole card at this size.
                const SizedBox(height: 430),
                SizedBox(key: target, height: 110, width: 350),
              ],
            ),
          ),
        ),
      ),
    );
    service.request();
    await settle(tester);

    final body = tester.getRect(
      find.descendant(
        of: find.byType(TutorialTooltip),
        matching: find.byType(Scrollable),
      ),
    );
    // With no side holding the whole card, the card takes the full height
    // so most of the screen holds body text, not a one-line window.
    final card = tester.getRect(find.byType(TutorialTooltip));
    expect(card.height, greaterThan(874 * 0.75));
    expect(body.height, greaterThan(400));
    expect(find.text('Done').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a required step with no target still shows its card', (
    tester,
  ) async {
    await pumpTour(tester, <TutorialStep>[
      TutorialStep(
        targetKey: missingTarget,
        title: 'Required',
        description: 'Target is missing',
      ),
      TutorialStep(targetKey: firstTarget, title: 'First', description: 'One'),
    ]);

    expect(find.text('Required'), findsOneWidget);
    expect(find.text('Next').hitTestable(), findsOneWidget);
  });

  testWidgets('an overlay with no steps never starts the tour', (tester) async {
    await pumpTour(tester, const <TutorialStep>[]);

    expect(service.isActive, isFalse);
    expect(find.text('Skip tour'), findsNothing);
  });

  testWidgets('the tour never starts by itself, and starts again on request', (
    tester,
  ) async {
    await pumpTour(tester, threeSteps(), isRequested: false);
    expect(service.isActive, isFalse);
    expect(find.text('Welcome'), findsNothing);

    for (var time = 0; time < 2; time++) {
      service.request();
      await settle(tester);
      expect(find.text('Welcome'), findsOneWidget);
      await tester.tap(find.text('Skip tour'));
      await settle(tester);
      expect(service.isActive, isFalse);
    }
  });

  testWidgets('the card fits and stays usable with large text', (tester) async {
    await pumpTour(
      tester,
      threeSteps(),
      size: const Size(320, 568),
      textScale: 3,
    );

    expect(tester.takeException(), isNull);
    final card = tester.getRect(find.text('Start tour'));
    expect(card.left, greaterThanOrEqualTo(0));
    expect(card.right, lessThanOrEqualTo(320));
    // The buttons stay on screen without scrolling the card.
    expect(find.text('Start tour').hitTestable(), findsOneWidget);
    expect(find.text('Skip tour').hitTestable(), findsOneWidget);
    await tester.tap(find.text('Start tour'));
    await settle(tester);
    expect(service.currentStepIndex, 1);
    expect(tester.takeException(), isNull);
  });
}
