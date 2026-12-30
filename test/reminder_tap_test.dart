import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/Manage/editSchedule.dart';
import 'package:parkiwell/legal/legal_acceptance.dart';
import 'package:parkiwell/main.dart';
import 'package:parkiwell/navbar.dart';
import 'package:parkiwell/services/medication_reminder_service.dart';
import 'package:parkiwell/singleton.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// What a tap on a medication reminder does while the app is running.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Singleton singleton;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'parkiwell_main_tutorial_completed_v1': true,
    });
    singleton = Singleton()
      ..firstTime = false
      ..page = AppTab.home
      ..schedule = [
        ['Levodopa', '', 'Everyday', '08:00'],
      ]
      ..scheduleIDs = ['levodopa'];
    await LegalAcceptance.shared.acceptTerms();
  });

  tearDown(() {
    singleton
      ..firstTime = true
      ..page = AppTab.home
      ..schedule = []
      ..scheduleIDs = [];
  });

  Future<NavigatorState> openApp(WidgetTester tester) async {
    await tester.pumpWidget(MyApp(bootstrap: Future<void>.value()));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    singleton.setPage(AppTab.health);
    await tester.pump(const Duration(seconds: 1));
    return tester.state<NavigatorState>(find.byType(Navigator).first);
  }

  Future<void> tapReminder(WidgetTester tester) async {
    MedicationReminderService().opened.value += 1;
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('it opens Home and records nothing', (tester) async {
    final navigator = await openApp(tester);
    _openPage(const Text('Some page'))(navigator);
    await tester.pump(const Duration(seconds: 1));

    await tapReminder(tester);
    expect(find.text('Some page'), findsNothing);
    expect(find.byType(Navbar), findsOneWidget);
    expect(singleton.page, AppTab.home);
    expect(singleton.medicationEvents, isEmpty);
    await tester.pump(const Duration(seconds: 1));
  });

  for (final (what, open) in [
    ('a form', _openPage(const EditScheduleScreen())),
    ('an answer in a sheet', _openSheet),
    (
      'a page that asks before it closes',
      _openPage(const PopScope(canPop: false, child: Text('Unfinished'))),
    ),
  ]) {
    testWidgets('it leaves $what open', (tester) async {
      final navigator = await openApp(tester);
      open(navigator);
      await tester.pump(const Duration(seconds: 1));

      await tapReminder(tester);
      expect(navigator.canPop(), isTrue);
      expect(singleton.page, AppTab.health);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });
  }
}

void Function(NavigatorState) _openPage(Widget page) =>
    (navigator) => unawaited(
      navigator.push(MaterialPageRoute<void>(builder: (_) => page)),
    );

void _openSheet(NavigatorState navigator) => unawaited(
  showModalBottomSheet<void>(
    context: navigator.context,
    builder: (_) => const Text('When did you take it?'),
  ),
);
