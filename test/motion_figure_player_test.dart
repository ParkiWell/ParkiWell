import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/motion_coach/figure/figure_timing.dart';
import 'package:parkiwell/motion_coach/figure/motion_figure.dart';
import 'package:parkiwell/motion_coach/figure/motion_figure_player.dart';
import 'package:parkiwell/motion_coach/motion_exercise_catalog.dart';
import 'package:parkiwell/theme/app_theme.dart';

void main() {
  Widget app(Widget child, {bool reduceMotion = false}) => MaterialApp(
    theme: AppTheme.lightTheme(),
    home: MediaQuery(
      data: MediaQueryData(disableAnimations: reduceMotion),
      child: Scaffold(body: child),
    ),
  );

  Widget player({
    MotionExerciseDefinition exercise = seatedAlternatingMarchExercise,
    bool playing = true,
  }) =>
      MotionFigurePlayer(exercise: exercise, maxHeight: 200, playing: playing);

  /// The moment that the figure of the player shows.
  FigureMoment moment(WidgetTester tester) =>
      tester.widget<MotionFigure>(find.byType(MotionFigure)).moment!.value;

  Future<void> pass(WidgetTester tester, double seconds) async {
    for (int frame = 0; frame < seconds * 30; frame += 1) {
      await tester.pump(const Duration(milliseconds: 34));
    }
  }

  Finder words(String text) => find.byWidgetPredicate(
    (Widget widget) =>
        widget is Visibility &&
        widget.visible &&
        find
            .descendant(of: find.byWidget(widget), matching: find.text(text))
            .evaluate()
            .isNotEmpty,
  );

  testWidgets('shows both sides with the words for each part', (tester) async {
    await tester.pumpWidget(app(player()));
    expect(words('Lift one knee'), findsOneWidget);
    expect(words('Lower your foot'), findsNothing);
    await pass(tester, 5);
    expect(moment(tester).isReturning, isTrue);
    expect(words('Lower your foot'), findsOneWidget);
    await pass(tester, 2.5);
    expect(moment(tester).otherSide, isTrue);
    expect(words('Lift the other knee'), findsOneWidget);
    // It goes on until the person leaves.
    await pass(tester, 5.5);
    expect(words('Lift one knee'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('pauses, and moves at half speed', (tester) async {
    final SemanticsHandle semantics = tester.ensureSemantics();
    await tester.pumpWidget(app(player()));
    await pass(tester, 2);
    await tester.tap(find.bySemanticsLabel('Pause'));
    await tester.pump();
    final FigureMoment held = moment(tester);
    expect(held.amount, inExclusiveRange(0, 1));
    await pass(tester, 2);
    expect(moment(tester), held);

    expect(
      tester.getSemantics(find.bySemanticsLabel('Slower')),
      isSemantics(isButton: true, hasToggledState: true, isToggled: false),
    );
    await tester.tap(find.bySemanticsLabel('Slower'));
    await tester.tap(find.bySemanticsLabel('Play'));
    await tester.pump();
    expect(
      tester.getSemantics(find.bySemanticsLabel('Slower')),
      isSemantics(isButton: true, hasToggledState: true, isToggled: true),
    );
    // Two seconds at full speed would have reached the way back.
    await pass(tester, 2);
    expect(moment(tester).isReturning, isFalse);
    await tester.pumpWidget(const SizedBox());
    semantics.dispose();
  });

  testWidgets('has large controls and says what it shows', (tester) async {
    final SemanticsHandle semantics = tester.ensureSemantics();
    await tester.pumpWidget(app(player()));
    for (final String label in <String>['Pause', 'Slower']) {
      final Size size = tester.getSize(find.bySemanticsLabel(label));
      expect(size.shortestSide, greaterThanOrEqualTo(52));
    }
    expect(
      find.bySemanticsLabel(
        'Demonstration of Marching. Lift one knee, then lower your foot.',
      ),
      findsOneWidget,
    );
    // The words that change every few seconds are not read by themselves.
    expect(find.bySemanticsLabel('Lift one knee'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    semantics.dispose();
  });

  testWidgets('stops while it is off screen, covered, or told to', (
    tester,
  ) async {
    final ScrollController scroll = ScrollController();
    final ValueNotifier<bool> shown = ValueNotifier<bool>(true);
    final ValueNotifier<bool> playing = ValueNotifier<bool>(true);
    addTearDown(scroll.dispose);
    addTearDown(shown.dispose);
    addTearDown(playing.dispose);
    await tester.pumpWidget(
      app(
        SingleChildScrollView(
          controller: scroll,
          child: Column(
            children: <Widget>[
              ListenableBuilder(
                listenable: Listenable.merge(<Listenable>[shown, playing]),
                builder: (_, _) => TickerMode(
                  enabled: shown.value,
                  child: player(playing: playing.value),
                ),
              ),
              const SizedBox(height: 3000),
            ],
          ),
        ),
      ),
    );
    Future<bool> moves() async {
      final MotionFigure figure = tester.widget<MotionFigure>(
        find.byType(MotionFigure, skipOffstage: false),
      );
      int changes = 0;
      void count() => changes += 1;
      figure.moment!.addListener(count);
      await pass(tester, 7);
      figure.moment!.removeListener(count);
      return changes > 0;
    }

    expect(await moves(), isTrue);
    scroll.jumpTo(1200);
    await tester.pump();
    expect(await moves(), isFalse);
    expect(tester.binding.hasScheduledFrame, isFalse);
    scroll.jumpTo(0);
    await tester.pump();
    expect(await moves(), isTrue);

    shown.value = false;
    await tester.pump();
    expect(await moves(), isFalse);
    shown.value = true;
    await tester.pump();
    expect(await moves(), isTrue);

    playing.value = false;
    await tester.pump();
    expect(await moves(), isFalse);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('asks for no frame of its own and rests while it holds', (
    tester,
  ) async {
    await tester.pumpWidget(app(player()));
    expect(tester.binding.transientCallbackCount, 0);
    // The first second holds the starting position.
    for (int tick = 0; tick < 25; tick += 1) {
      await tester.pump(const Duration(milliseconds: 34));
      expect(tester.binding.hasScheduledFrame, isFalse);
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Reduce Motion shows two still pictures and plays once', (
    tester,
  ) async {
    await tester.pumpWidget(app(player(), reduceMotion: true));
    expect(find.byType(MotionFigure), findsNWidgets(2));
    expect(find.text('Start'), findsOneWidget);
    expect(find.text('Lift one knee'), findsOneWidget);
    await pass(tester, 3);
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(find.byType(MotionFigure), findsNWidgets(2));

    final Finder moving = find.byType(MotionFigure).hitTestable();
    final Offset button = tester.getCenter(find.byTooltip('Play'));
    await tester.tap(find.byTooltip('Play'));
    await tester.pump();
    expect(moving, findsOneWidget);
    expect(tester.getCenter(find.byTooltip('Pause')), button);
    await pass(tester, 8);
    expect(tester.widget<MotionFigure>(moving).moment!.value.otherSide, isTrue);
    // Both sides were shown, and the still pictures are back.
    await pass(tester, 5);
    expect(moving, findsNWidgets(2));
    expect(find.byTooltip('Play'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  group('the figure of a session', () {
    Widget figure(FigurePhase? phase, {bool otherSide = false}) =>
        MotionPhaseFigure(
          exercise: seatedAlternatingMarchExercise,
          phase: phase,
          otherSide: otherSide,
        );

    testWidgets('moves to the end of the phase and waits there', (
      tester,
    ) async {
      await tester.pumpWidget(app(figure(FigurePhase.goingOut)));
      expect(moment(tester).amount, 0);
      await pass(tester, 1);
      expect(moment(tester).amount, inExclusiveRange(0.3, 0.7));
      await pass(tester, 1.5);
      expect(moment(tester).amount, 1);
      expect(moment(tester).arrow, 1);
      await tester.pump(const Duration(seconds: 1));
      expect(tester.binding.hasScheduledFrame, isFalse);

      await tester.pumpWidget(app(figure(FigurePhase.comingBack)));
      await pass(tester, 2.5);
      expect(moment(tester).amount, 0);
      expect(moment(tester).arrow, 0);

      await tester.pumpWidget(
        app(figure(FigurePhase.goingOut, otherSide: true)),
      );
      await pass(tester, 0.5);
      expect(moment(tester).otherSide, isTrue);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('keeps its position and is dimmed without a phase', (
      tester,
    ) async {
      await tester.pumpWidget(app(figure(FigurePhase.goingOut)));
      await pass(tester, 1);
      final double amount = moment(tester).amount;
      await tester.pumpWidget(app(figure(null)));
      await pass(tester, 1);
      expect(moment(tester).amount, amount);
      expect(tester.widget<Opacity>(find.byType(Opacity)).opacity, lessThan(1));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('changes between still pictures with Reduce Motion', (
      tester,
    ) async {
      await tester.pumpWidget(
        app(figure(FigurePhase.goingOut), reduceMotion: true),
      );
      expect(moment(tester).amount, 1);
      await tester.pumpWidget(
        app(figure(FigurePhase.comingBack), reduceMotion: true),
      );
      expect(moment(tester).amount, 0);
    });
  });
}
