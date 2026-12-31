import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/Recovery/recovery_data.dart';
import 'package:parkiwell/theme/app_theme.dart';
import 'package:parkiwell/widgets/recovery_lesson_card.dart';

void main() {
  const session = GuidedSession(
    videoId: 'AZV3_NfcpVs',
    kind: PracticeKind.movement,
    title: "Sit 'n' Fit Workout",
    source: "Parkinson's Foundation (YouTube)",
    minutes: 14,
  );

  Future<void> pumpCard(
    WidgetTester tester, {
    int count = 0,
    double? width,
    VoidCallback? onStart,
  }) => tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.lightTheme(),
      home: Scaffold(
        body: SizedBox(
          width: width,
          child: RecoveryLessonCard(
            session: session,
            sessionCount: count,
            worksWithCoach: true,
            onStart: onStart ?? () {},
          ),
        ),
      ),
    ),
  );

  testWidgets('reads the title, length, and capability as one button', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pumpCard(tester, count: 2);

    expect(find.text('Works with Motion Coach'), findsOneWidget);
    expect(find.text('Completed twice'), findsOneWidget);
    expect(find.text("14 min \u00B7 Parkinson's Foundation"), findsOneWidget);
    expect(
      find.bySemanticsLabel(
        "Open Sit 'n' Fit Workout. Movement, 14 minutes. From Parkinson's "
        'Foundation. Completed twice. Works with Motion Coach',
      ),
      findsOneWidget,
    );
    semantics.dispose();
  });

  testWidgets('the whole row opens the session', (tester) async {
    var opened = 0;
    await pumpCard(tester, onStart: () => opened += 1);
    await tester.tap(find.byType(RecoveryLessonCard));

    expect(opened, 1);
    expect(find.textContaining('Completed'), findsNothing);
  });

  testWidgets('a line that is too short for both facts ends between them', (
    tester,
  ) async {
    await pumpCard(tester, width: 320);
    expect(find.text("14 min\nParkinson's Foundation"), findsOneWidget);
  });
}
