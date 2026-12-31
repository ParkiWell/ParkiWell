import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/Manage/editLog.dart';
import 'package:parkiwell/Manage/editSchedule.dart';
import 'package:parkiwell/Manage/log.dart';
import 'package:parkiwell/Manage/schedule.dart';
import 'package:parkiwell/navbar.dart';
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/widgets/liquid_tab_bar.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'phone.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Singleton singleton;

  setUp(() {
    SharedPreferences.setMockInitialValues({
      'parkiwell_main_tutorial_completed_v1': true,
    });
    singleton = Singleton()
      ..firstTime = false
      ..name = 'Janet Rivera'
      ..page = AppTab.home;
    singleton.log.clear();
    singleton.logIDs.clear();
    singleton.schedule.clear();
    singleton.scheduleIDs.clear();
    singleton.medicationEvents.clear();
  });

  /// Taps at [at] and waits until the record is in the store. A save needs real
  /// time, and the clock of the pages stands still meanwhile.
  Future<void> tapAndSave(WidgetTester tester, Offset at) async {
    await tester.runAsync(() async {
      await tester.tapAt(at);
      for (var i = 0; i < 100; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        if (singleton.log.length + singleton.schedule.length > 0) break;
      }
      // The form closes after the store has answered.
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
    await tester.pump();
  }

  group('a double tap on Save', () {
    // The controls below work again 600 ms after the form starts to leave.
    for (final gap in [120, 200, 300, 450, 550]) {
      for (final (list, open, save, form, isSymptom) in [
        (
          const LogScreen() as Widget,
          'Log symptoms',
          'Save symptom',
          EditLogScreen,
          true,
        ),
        (
          const ScheduleScreen(),
          'Add a medication',
          'Save medication',
          EditScheduleScreen,
          false,
        ),
        (const Navbar(), 'Log a symptom', 'Save symptom', EditLogScreen, true),
      ]) {
        testWidgets('from ${list.runtimeType} saves once after $gap ms', (
          tester,
        ) async {
          await pumpOnPhone(tester, list, size: const Size(402, 1400));
          await tester.pump(const Duration(seconds: 1));
          await tester.tap(find.text(open));
          await tester.pumpAndSettle();
          if (isSymptom) {
            await tester.tap(find.text('Tremor').last);
            await tester.pumpAndSettle();
            await tester.tap(find.text('Mild'));
          } else {
            await tester.enterText(find.byType(TextField).first, 'Levodopa');
            await tester.tap(find.text('Morning'));
          }
          await tester.pump();
          final at = tester.getCenter(find.text(save));
          await tapAndSave(tester, at);
          await passTime(tester, Duration(milliseconds: gap));
          await tester.tapAt(at);
          await passTime(tester, const Duration(seconds: 1));
          expect(tester.takeException(), isNull);
          expect(find.byType(form), findsNothing);
          expect(isSymptom ? singleton.log : singleton.schedule, hasLength(1));
          if (list is Navbar) {
            expect(
              tester
                  .widget<LiquidTabBar>(find.byType(LiquidTabBar))
                  .currentIndex,
              0,
            );
          }
          await tester.pumpWidget(const SizedBox());
          await tester.pump(const Duration(seconds: 12));
        });
      }
    }
  });
}
