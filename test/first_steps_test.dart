import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/Manage/editLog.dart';
import 'package:parkiwell/Manage/editSchedule.dart';
import 'package:parkiwell/Recovery/speech.dart';
import 'package:parkiwell/home/first_steps.dart';
import 'package:parkiwell/home/medication_card.dart';
import 'package:parkiwell/home/week_rows.dart';
import 'package:parkiwell/motion_coach/motion_coach_home_screen.dart';
import 'package:parkiwell/navbar.dart';
import 'package:parkiwell/profile/care_focus_view.dart';
import 'package:parkiwell/services/care_focus.dart';
import 'package:parkiwell/services/tutorial_service.dart';
import 'package:parkiwell/utils/app_tab.dart';
import 'package:parkiwell/widgets/app_page.dart';
import 'package:parkiwell/widgets/modern_button.dart';

import 'home_bench.dart';
import 'phone.dart';
import 'real_font.dart';
import 'whole_words.dart';

/// Home between setup and the first record.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadAppFont);

  late HomeBench home;
  setUp(() {
    home = HomeBench();
    TutorialService().dismiss();
  });

  const actions = {
    CareFocus.medications: 'Add a medication',
    CareFocus.symptoms: 'Log a symptom',
    CareFocus.movement: 'Try an exercise',
    CareFocus.speech: 'Browse speech videos',
  };
  const pages = <String, Type>{
    'Add a medication': EditScheduleScreen,
    'Log a symptom': EditLogScreen,
    'Try an exercise': MotionCoachHomeScreen,
    'Browse speech videos': SpeechScreen,
  };

  Future<void> open(WidgetTester tester, String action) async {
    await tester.tap(find.text(action));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(pages[action]!), findsOneWidget, reason: action);
  }

  testWidgets('one filled button follows the focus', (tester) async {
    for (final MapEntry(key: focus, value: action) in actions.entries) {
      home.choose({focus}, first: focus);
      await home.pump(tester, size: usualPhone);
      final filled = tester
          .widgetList<ModernButton>(find.byType(ModernButton))
          .where((button) => !button.isOutlined);
      expect([for (final button in filled) button.text], [action]);
      // Each of the usual first things is on the page once.
      for (final other in actions.values.take(3)) {
        expect(find.text(other), findsOneWidget, reason: '$focus: $other');
      }
      expect(find.text('Choose what to see first on Home'), findsNothing);
      await open(tester, action);
    }
  });

  testWidgets('without a focus three equal rows lead on', (tester) async {
    for (final action in actions.values.take(3)) {
      await home.pump(tester, size: usualPhone);
      expect(find.byType(ModernButton), findsNothing);
      expect(
        find.descendant(
          of: find.byType(GroupedSection),
          matching: find.byType(GroupedRow),
        ),
        findsNWidgets(3),
      );
      await open(tester, action);
    }
  });

  testWidgets('a focus that is chosen later leads at once', (tester) async {
    await home.pump(tester, size: usualPhone);
    await tester.tap(find.text('Choose what to see first on Home'));
    await tester.pumpAndSettle();
    expect(find.byType(HealthPrioritiesPage), findsOneWidget);
    await tester.tap(find.text('Speech'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(
      find.widgetWithText(ModernButton, 'Browse speech videos'),
      findsOneWidget,
    );
  });

  testWidgets('the first record brings the usual Home', (tester) async {
    for (final record in <void Function()>[
      () => home.addMedication('m1', 'Levodopa', '08:00'),
      // One that is not tracked anymore.
      () => home.store
        ..schedule.add([
          ...['Levodopa', '', 'Everyday', '08:00', '', ''],
          home.now.toIso8601String(),
        ])
        ..scheduleIDs.add('m1'),
      () => home.addSymptom(home.now, 'Tremor'),
      () => home.addCoachSession(home.now),
    ]) {
      home.clear();
      await home.pump(tester);
      expect(find.byType(FirstSteps), findsOneWidget);
      expect(find.byType(MedicationCard), findsNothing);
      expect(find.byType(WeekRows), findsNothing);
      record();
      await home.pump(tester);
      expect(find.byType(FirstSteps), findsNothing);
      expect(find.byType(MedicationCard), findsOneWidget);
      expect(find.text('Take a quick tour'), findsNothing);
    }
  });

  testWidgets('the tour starts from Home when it is asked for', (tester) async {
    home.store.page = AppTab.home;
    await pumpOnPhone(tester, const Navbar());
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Step 1 of 5'), findsNothing);

    await tester.tap(find.text('Take a quick tour'));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.text('Step 1 of 5'), findsOneWidget);
    await tester.tap(find.text('Skip tour'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Take a quick tour'), findsOneWidget);
  });

  for (final size in const [smallPhone, Size(375, 667), usualPhone]) {
    testWidgets('the main action is in the first view at the largest text, '
        '${size.width.round()} points wide', (tester) async {
      for (final MapEntry(key: focus, value: action) in actions.entries) {
        home.choose({focus}, first: focus);
        await home.pump(tester, size: size, textScale: largestText);
        expect(tester.takeException(), isNull);
        expect(splitWords(tester), isEmpty, reason: '$focus');
        expect(
          tester.getBottomLeft(find.widgetWithText(ModernButton, action)).dy,
          // The bar with the tabs takes 124 points at this text size.
          lessThan(size.height - 124),
          reason: '$focus',
        );
      }
    });
  }

  testWidgets('meets tap target and contrast guidelines', (tester) async {
    final handle = tester.ensureSemantics();
    for (final dark in [false, true]) {
      for (final focus in [null, CareFocus.movement]) {
        home.choose({?focus}, first: focus);
        await home.pump(tester, size: usualPhone, dark: dark);
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
      }
    }
    handle.dispose();
  });
}
