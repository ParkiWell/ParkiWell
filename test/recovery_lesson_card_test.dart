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
    minutes: 14,
  );

  Future<void> pumpCard(
    WidgetTester tester, {
    int count = 0,
    VoidCallback? onStart,
  }) => tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.lightTheme(),
      home: Scaffold(
        body: RecoveryLessonCard(
          session: session,
          sessionCount: count,
          badgeLabel: 'Motion check',
          onStart: onStart ?? () {},
        ),
      ),
    ),
  );

  testWidgets('reads the title, length, and capability as one button', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pumpCard(tester, count: 2);

    expect(find.text('Motion check'), findsOneWidget);
    expect(find.text('Done 2 times'), findsOneWidget);
    expect(
      find.bySemanticsLabel(
        "Open Sit 'n' Fit Workout. Movement, 14 minutes. Done 2 times. "
        'Motion check',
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
    expect(find.textContaining('Done'), findsNothing);
  });
}
