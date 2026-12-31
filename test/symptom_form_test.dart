import 'dart:convert';

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/widgets/choice_tile.dart';
import 'package:parkiwell/Manage/editLog.dart';
import 'package:parkiwell/Manage/severity_picker.dart';
import 'package:parkiwell/services/custom_symptoms.dart';
import 'package:parkiwell/services/encrypted_cache_store.dart';
import 'package:parkiwell/services/record_rows.dart' show SymptomRow;
import 'package:parkiwell/services/severity.dart';
import 'package:parkiwell/services/symptom_draft.dart';
import 'package:parkiwell/singleton.dart';
import 'package:parkiwell/utils/date_words.dart';
import 'package:parkiwell/utils/log_timestamp.dart';
import 'package:parkiwell/widgets/when_field.dart';
import 'package:parkiwell/widgets/modern_button.dart';
import 'package:parkiwell/widgets/settle_touches.dart';
import 'package:parkiwell/widgets/time_wheel.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'phone.dart';
import 'real_font.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadAppFont);

  late Singleton store;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    store = Singleton();
    store.log.clear();
    store.logIDs.clear();
    await SymptomDraftStore.shared.clear();
    await CustomSymptomStore.shared.clear();
  });

  Future<void> open(
    WidgetTester tester,
    Widget form, {
    Size size = usualPhone,
    double textScale = 1,
  }) async {
    await pumpOnPhone(
      tester,
      Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => Navigator.of(
                context,
              ).push(MaterialPageRoute<void>(builder: (_) => form)),
              child: const Text('Start page'),
            ),
          ),
        ),
      ),
      size: size,
      textScale: textScale,
    );
    await tester.tap(find.text('Start page'));
    await tester.pumpAndSettle();
  }

  final save = find.widgetWithText(ModernButton, 'Save symptom');

  bool isInView(WidgetTester tester, Finder finder) {
    final rect = tester.getRect(finder);
    return rect.top >= 0 && rect.bottom <= tester.getRect(save).top;
  }

  Finder tile(String symptom) =>
      find.byWidgetPredicate((w) => w is ChoiceTile && w.label == symptom);
  List<String> rowOf(int index) => store.log[index].sublist(1);

  testWidgets('the form says that a rating follows the choice', (tester) async {
    final help = find.text('Select one or more symptoms.');
    await open(tester, const EditLogScreen());
    expect(help, findsOneWidget);
    final top = tester.getTopLeft(find.text('Tremor')).dy;

    // The symptoms stay in place under a second tap.
    await tester.tap(find.text('Tremor'));
    await tester.pumpAndSettle();
    expect(help, findsOneWidget);
    expect(tester.getTopLeft(find.text('Tremor').first).dy, top);
  });

  testWidgets('a shortcut needs a severity and one more tap', (tester) async {
    await open(tester, const EditLogScreen(initialSymptom: 'Tremor'));
    expect(
      tile('Stiffness'),
      findsNothing,
      reason: 'The other symptoms make way for the severity.',
    );
    expect(isInView(tester, find.text('Severe')), isTrue);
    await tester.tap(find.text('Severe'));
    await tester.pump();
    await tapAndSettle(tester, save);
    expect(rowOf(0), ['Tremor', 'Severe']);
    expect(find.text('Tremor saved'), findsOneWidget);
  });

  testWidgets('several symptoms are saved together and undone together', (
    tester,
  ) async {
    await open(tester, const EditLogScreen());
    for (final symptom in ['Tremor', 'Stiffness', 'Tiredness']) {
      await tester.tap(tile(symptom));
      await tester.pumpAndSettle();
    }
    expect(find.text('How severe were your symptoms?'), findsOneWidget);
    await tester.ensureVisible(find.text('Mild'));
    await tester.pump(kTouchSettle);
    await tester.tap(find.text('Mild'));
    await tester.pumpAndSettle();
    expect(
      find.bySemanticsLabel('Tremor, mild'),
      findsOneWidget,
      reason: 'The answered symptom closes, and the next one opens.',
    );
    await tester.pump(kTouchSettle);
    await tester.tap(find.text('Severe'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, "Anything else you'd like to note?"),
      'After lunch',
    );
    await tester.pump(kTouchSettle);
    await tapAndSettle(
      tester,
      find.widgetWithText(ModernButton, 'Save 3 symptoms'),
    );

    expect(store.log.map((row) => row.first).toSet(), hasLength(1));
    expect(
      {for (final row in store.log) row[1]: row[2]},
      {
        'Tremor: After lunch': 'Mild',
        'Stiffness: After lunch': 'Severe',
        'Tiredness: After lunch': '',
      },
    );
    await tapLive(tester, find.text('Undo'));
    expect(store.log, isEmpty);
  });

  testWidgets('a second tap takes a symptom out again', (tester) async {
    await open(tester, const EditLogScreen());
    await tester.tap(tile('Tremor'));
    await tester.pumpAndSettle();
    await tester.tap(tile('Pain'));
    await tester.pumpAndSettle();
    await tester.tap(tile('Tremor'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Moderate'));
    await tester.pump(kTouchSettle);
    await tester.tap(find.text('Moderate'));
    await tester.pumpAndSettle();
    await tapAndSettle(tester, save);
    expect(rowOf(0), ['Pain', 'Moderate']);
  });

  testWidgets('another symptom can join the one of a shortcut', (tester) async {
    await open(tester, const EditLogScreen(initialSymptom: 'Tremor'));
    await tester.tap(find.text('Add another'));
    await tester.pumpAndSettle();
    await tester.tap(tile('Stiffness'));
    await tester.pumpAndSettle();
    await tapAndSettle(
      tester,
      find.widgetWithText(ModernButton, 'Save 2 symptoms'),
    );
    expect({for (final row in store.log) row[1]}, {'Tremor', 'Stiffness'});
  });

  testWidgets('nobody saves "Not rated" without having seen it', (
    tester,
  ) async {
    await open(tester, const EditLogScreen(), size: smallPhone);
    final place = tester.getCenter(tile('Stiffness'));
    await tester.tapAt(place);
    await tester.pumpAndSettle();
    expect(
      tester.getCenter(tile('Stiffness')),
      place,
      reason: 'The page stays, because more symptoms can follow.',
    );
    await tapAndSettle(tester, save);
    expect(store.log, isEmpty);
    expect(isInView(tester, find.text('Not rated')), isTrue);
    await tapAndSettle(tester, save);
    expect(rowOf(0), ['Stiffness', '']);
  });

  testWidgets('a level can be taken back', (tester) async {
    await open(tester, const EditLogScreen(initialSymptom: 'Tremor'));
    await tester.tap(find.text('Severe'));
    await tester.pumpAndSettle();
    await tester.pump(kTouchSettle);
    await tester.tap(find.text('Severe'));
    await tester.pumpAndSettle();
    await tester.pump(kTouchSettle);
    await tester.tap(find.text('Remove rating'));
    await tester.pumpAndSettle();
    expect(find.text('Not rated'), findsOneWidget);
    await tapAndSettle(tester, save);
    expect(rowOf(0), ['Tremor', '']);
  });

  group('own words for the severity', () {
    Future<Finder> openWords(WidgetTester tester) async {
      await tester.tap(find.text('Use your own words'));
      await tester.pumpAndSettle();
      return find.descendant(
        of: find.byType(SeverityPanel),
        matching: find.byType(TextField),
      );
    }

    testWidgets('are saved as they were typed', (tester) async {
      await open(tester, const EditLogScreen(initialSymptom: 'Tremor'));
      final field = await openWords(tester);
      await tester.enterText(field, 'worse than usual');
      await tester.pump();
      expect(find.text('“worse than usual”'), findsOneWidget);
      await tapAndSettle(tester, save);
      expect(rowOf(0), ['Tremor', 'worse than usual']);
    });

    testWidgets('are never a number alone', (tester) async {
      await open(tester, const EditLogScreen(initialSymptom: 'Tremor'));
      await tester.enterText(await openWords(tester), '4');
      await tester.pump();
      await tapAndSettle(tester, save);
      expect(store.log, isEmpty);
      expect(
        find.text('Describe it in words, for example "worse than usual".'),
        findsOneWidget,
      );
    });

    testWidgets('stop at the length that every version can restore', (
      tester,
    ) async {
      await open(tester, const EditLogScreen(initialSymptom: 'Tremor'));
      final field = await openWords(tester);
      await tester.enterText(field, '👩‍🔧' * 30);
      await tester.pump();
      final kept = tester.widget<TextField>(field).controller!.text;
      expect(kept.length, lessThanOrEqualTo(Severity.maximumLength));
      expect(kept, '👩‍🔧' * (Severity.maximumLength ~/ '👩‍🔧'.length));
    });

    testWidgets('make way for a level', (tester) async {
      await open(tester, const EditLogScreen(initialSymptom: 'Tremor'));
      await tester.enterText(await openWords(tester), 'quite bad');
      await tester.pump();
      await tester.tap(find.text('Mild'));
      await tester.pumpAndSettle();
      await tapAndSettle(tester, save);
      expect(rowOf(0), ['Tremor', 'Mild']);
    });
  });

  testWidgets('the second tap of a tremor answers for no other symptom', (
    tester,
  ) async {
    await open(tester, const EditLogScreen(initialSymptom: 'Tremor'));
    await tester.tap(find.text('Add another'));
    await tester.pumpAndSettle();
    await tester.tap(tile('Pain'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Very mild'));
    await tester.pump(kTouchSettle);
    final place = tester.getCenter(find.text('Very mild'));
    await tester.tapAt(place);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tapAt(place);
    await tester.pumpAndSettle();
    expect(
      tester.widget<SeverityPicker>(find.byType(SeverityPicker)).value,
      isNull,
    );
  });

  testWidgets('a time of today that is still to come is not saved', (
    tester,
  ) async {
    await open(tester, const EditLogScreen(initialSymptom: 'Tremor'));
    await tester.tap(find.text('Severe'));
    await tester.pumpAndSettle();
    await tester.pump(kTouchSettle);
    await tester.ensureVisible(find.text('Earlier'));
    await tester.pump();
    await tester.tap(find.text('Earlier'));
    await tester.pumpAndSettle();
    final later = DateTime.now().add(const Duration(minutes: 20));
    tester
        .widget<TimeWheel>(find.byType(TimeWheel))
        .onChanged(TimeOfDay.fromDateTime(later));
    await tester.pumpAndSettle();
    if (later.day != DateTime.now().day) return;
    expect(find.text(futureTimeError), findsOneWidget);
    await tapAndSettle(tester, save);
    expect(store.log, isEmpty);
  });

  testWidgets('the message names a day that is over', (tester) async {
    await open(tester, const EditLogScreen(initialSymptom: 'Balance'));
    await tester.tap(find.text('Mild'));
    await tester.pumpAndSettle();
    await tester.pump(kTouchSettle);
    await tester.ensureVisible(find.text('Earlier'));
    await tester.pump();
    await tester.tap(find.text('Earlier'));
    await tester.pumpAndSettle();
    await tester.pump(kTouchSettle);
    await tester.ensureVisible(find.text('Yesterday'));
    await tester.pump();
    await tester.tap(find.text('Yesterday'));
    await tester.pumpAndSettle();
    await tapAndSettle(tester, save);
    final now = DateTime.now();
    final day = DateTime(now.year, now.month, now.day - 1);
    expect(
      find.text(
        'Balance logged for ${weekdayNames[day.weekday - 1]}, '
        '${calendarDay(day, now)}',
      ),
      findsOneWidget,
    );
    final at = parseLogTimestamp(store.log.single.first)!;
    expect(DateUtils.isSameDay(at, day), isTrue);
    expect(at.minute % 5, 0);
  });

  testWidgets('another entry for the same morning starts with its time', (
    tester,
  ) async {
    Future<DateTime> openOtherTime(EditLogScreen form) async {
      await tester.pumpWidget(const SizedBox());
      await open(tester, form);
      if (form.entryId == null) {
        await tester.tap(find.text('Mild'));
        await tester.pumpAndSettle();
        await tester.pump(kTouchSettle);
      }
      final otherTime = find.text(
        form.entryId == null ? 'Earlier' : 'Another time',
      );
      await tester.ensureVisible(otherTime);
      await tester.pump();
      await tester.tap(otherTime);
      await tester.pumpAndSettle();
      await tester.pump(kTouchSettle);
      return tester.widget<MomentPicker>(find.byType(MomentPicker)).value;
    }

    final now = DateTime.now();
    final opened = await openOtherTime(
      const EditLogScreen(initialSymptom: 'Tremor'),
    );
    expect(now.difference(opened).inMinutes, lessThan(6));
    final morning = DateTime(now.year, now.month, now.day - 1, 7, 35);
    tester.widget<MomentPicker>(find.byType(MomentPicker)).onChanged(morning);
    await tester.pumpAndSettle();
    await tapAndSettle(tester, save);
    expect(parseLogTimestamp(store.log.single.first), morning);

    expect(
      await openOtherTime(const EditLogScreen(initialSymptom: 'Stiffness')),
      morning,
    );
    // An entry that is changed starts with its own time.
    final own = DateTime(now.year, now.month, now.day - 3, 18, 20);
    store.log.add([formatLogTimestamp(own), 'Sleep', 'Mild']);
    store.logIDs.add('own');
    expect(await openOtherTime(const EditLogScreen(entryId: 'own')), own);

    // Half an hour later it is a new occasion.
    DateTime later(int minutes) =>
        DateTime.now().add(Duration(minutes: minutes));
    expect(
      await openOtherTime(
        EditLogScreen(initialSymptom: 'Pain', readClock: () => later(29)),
      ),
      morning,
    );
    final fresh = await openOtherTime(
      EditLogScreen(initialSymptom: 'Pain', readClock: () => later(31)),
    );
    expect(later(31).difference(fresh).inMinutes, lessThan(6));

    // Nothing is left of the morning once its entry is gone.
    store.log.clear();
    store.logIDs.clear();
    final alone = await openOtherTime(
      const EditLogScreen(initialSymptom: 'Pain'),
    );
    expect(DateTime.now().difference(alone).inMinutes, lessThan(6));
  });

  testWidgets('an entry for now leaves the start of another time alone', (
    tester,
  ) async {
    await open(tester, const EditLogScreen(initialSymptom: 'Tremor'));
    await tester.tap(find.text('Mild'));
    await tester.pump();
    await tapAndSettle(tester, save);
    expect(store.log, hasLength(1));

    await tester.pumpWidget(const SizedBox());
    DateTime muchLater() => DateTime.now().add(const Duration(hours: 2));
    await open(
      tester,
      EditLogScreen(initialSymptom: 'Stiffness', readClock: muchLater),
    );
    await tester.tap(find.text('Mild'));
    await tester.pumpAndSettle();
    await tester.pump(kTouchSettle);
    await tester.ensureVisible(find.text('Earlier'));
    await tester.pump();
    await tester.tap(find.text('Earlier'));
    await tester.pumpAndSettle();
    expect(
      muchLater()
          .difference(
            tester.widget<MomentPicker>(find.byType(MomentPicker)).value,
          )
          .inMinutes,
      lessThan(6),
    );
  });

  testWidgets('large text starts with the symptoms that are logged most', (
    tester,
  ) async {
    store.log.add(['08:30, 12 February 2026', 'Pain', 'Mild']);
    store.logIDs.add('p');
    await open(
      tester,
      const EditLogScreen(),
      size: smallPhone,
      textScale: largestText,
    );
    expect(tile('Pain'), findsOneWidget);
    expect(tile('Mood'), findsNothing);
    await tester.ensureVisible(tile('More'));
    await tester.pump();
    await tester.tap(tile('More'));
    await tester.pumpAndSettle();
    expect(tile('Mood'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('entries that were logged together', () {
    const time = '09:15, 30 November 2026';

    setUp(() {
      for (final (id, text) in [
        ('t', 'Tremor: after lunch'),
        ('s', 'Stiffness: after lunch'),
        ('f', 'Tiredness'),
      ]) {
        store.log.add([time, text, 'Mild']);
        store.logIDs.add(id);
      }
    });

    Map<String, List<String>> rows() => {
      for (final (index, id) in store.logIDs.indexed) id: store.log[index],
    };

    Future<void> changeTime(WidgetTester tester) async {
      await open(tester, const EditLogScreen(entryId: 't'));
      await tester.tap(find.text('Another time'));
      await tester.pumpAndSettle();
      await tester.pump(kTouchSettle);
      await tester.ensureVisible(find.text('5 minutes earlier'));
      await tester.pump();
      await tester.tap(find.text('5 minutes earlier'));
      await tester.pumpAndSettle();
      await tapAndSettle(tester, find.text('Save changes'));
    }

    testWidgets('can get a new time together', (tester) async {
      await changeTime(tester);
      expect(find.text('Change all 3 symptoms?'), findsOneWidget);
      await tapAndSettle(tester, find.text('Change all 3'));
      expect(
        {for (final row in store.log) row.first},
        {'09:10, 30 November 2026'},
      );
      await tapLive(tester, find.text('Undo'));
      expect({for (final row in store.log) row.first}, {time});
    });

    testWidgets('one of them can leave the others', (tester) async {
      await changeTime(tester);
      await tapAndSettle(tester, find.text('Only Tremor'));
      expect(rows()['t']!.first, '09:10, 30 November 2026');
      expect(rows()['s']!.first, time);
    });

    testWidgets('a new note is for the ones that share the old one', (
      tester,
    ) async {
      await open(tester, const EditLogScreen(entryId: 't'));
      await tester.enterText(find.byType(TextField), 'After dinner');
      await tester.pump();
      await tapAndSettle(tester, find.text('Save changes'));
      expect(find.text('Change both symptoms?'), findsOneWidget);
      await tapAndSettle(tester, find.text('Change both'));
      expect(rows()['t']![1], 'Tremor: After dinner');
      expect(rows()['s']![1], 'Stiffness: After dinner');
      expect(rows()['f']![1], 'Tiredness');
    });

    testWidgets('a new severity asks nothing and can be undone', (
      tester,
    ) async {
      await open(tester, const EditLogScreen(entryId: 't'));
      await tester.tap(find.bySemanticsLabel('Tremor, mild'));
      await tester.pumpAndSettle();
      await tester.pump(kTouchSettle);
      await tester.tap(find.text('Severe'));
      await tester.pumpAndSettle();
      await tapAndSettle(tester, find.text('Save changes'));
      expect(rows()['t']![2], 'Severe');
      expect(find.text('Changes saved'), findsOneWidget);
      await tapLive(tester, find.text('Undo'));
      expect(rows()['t']![2], 'Mild');
    });

    testWidgets('Undo never writes over a later change', (tester) async {
      await open(tester, const EditLogScreen(entryId: 't'));
      await tester.enterText(find.byType(TextField), 'After dinner');
      await tester.pump();
      await tapAndSettle(tester, find.text('Save changes'));
      await tapAndSettle(tester, find.text('Only Tremor'));
      store.log[store.logIDs.indexOf('t')] = [time, 'Tremor', 'Severe'];
      await tapLive(tester, find.text('Undo'));
      expect(rows()['t'], [time, 'Tremor', 'Severe']);
    });

    testWidgets('a later change ends the offer to undo', (tester) async {
      await open(tester, const EditLogScreen(entryId: 't'));
      await tester.enterText(find.byType(TextField), 'After dinner');
      await tester.pump();
      await tapAndSettle(tester, find.text('Save changes'));
      await tapAndSettle(tester, find.text('Only Tremor'));
      expect(find.text('Undo'), findsOneWidget);
      await tester.runAsync(
        () => store.saveLogs({
          't': SymptomRow.of(time: time, symptom: 'Tremor', severity: 'Severe'),
        }),
      );
      await tester.pumpAndSettle();
      expect(find.text('Undo'), findsNothing);
    });

    testWidgets('one of them can be deleted', (tester) async {
      await open(tester, const EditLogScreen(entryId: 't'));
      await tester.ensureVisible(find.text('Delete entry'));
      await tester.pump(kTouchSettle);
      await tapAndSettle(tester, find.text('Delete entry'));
      expect(
        find.text(
          'Only Tremor will be removed. Stiffness and Tiredness will stay in '
          'your history.',
        ),
        findsOneWidget,
      );
      await tester.pump(kTouchSettle);
      await tapAndSettle(tester, find.text('Delete'));
      expect(store.logIDs.toSet(), {'s', 'f'});
    });
  });

  testWidgets('the check of a large tile stays clear of its words', (
    tester,
  ) async {
    for (final scale in [1.4, 2.0, 3.12]) {
      for (final word in ['Morning', 'Evening', 'Bedtime']) {
        await pumpOnPhone(
          tester,
          Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: ChoiceGrid(
                columns: 2,
                minCellWidth: 138,
                children: [
                  for (final selected in [true, false])
                    ChoiceTile(
                      label: word,
                      detail: '8:00 AM',
                      selected: selected,
                      onTap: () {},
                    ),
                ],
              ),
            ),
          ),
          size: smallPhone,
          textScale: scale,
        );
        final label = tester.renderObject<RenderParagraph>(
          find.text(word).first,
        );
        final words = label
            .getBoxesForSelection(
              TextSelection(baseOffset: 0, extentOffset: word.length),
            )
            .map((box) => box.right)
            .reduce(math.max);
        expect(
          label.localToGlobal(Offset(words, 0)).dx,
          lessThanOrEqualTo(tester.getRect(find.byType(Icon).first).left),
          reason: '$word at $scale',
        );
      }
    }
  });

  testWidgets('every level has the same size, a role, and a state', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await open(tester, const EditLogScreen(initialSymptom: 'Tremor'));
    final levels = find.bySemanticsLabel(RegExp(r'severity \d of 5$'));
    expect(levels, findsNWidgets(5));
    final sizes = {for (var i = 0; i < 5; i++) tester.getSize(levels.at(i))};
    expect(sizes, hasLength(1));
    expect(sizes.single.height, greaterThanOrEqualTo(48));
    await tester.tap(find.text('Mild'));
    await tester.pumpAndSettle();
    await tester.pump(kTouchSettle);
    await tester.tap(find.bySemanticsLabel('Tremor, mild'));
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(find.bySemanticsLabel('Mild, severity 2 of 5')),
      isSemantics(
        isButton: true,
        isChecked: true,
        isInMutuallyExclusiveGroup: true,
        hint: 'Noticeable, but has little effect on daily activities',
      ),
    );
    expect(
      tester.getSemantics(find.text('How severe was it?')),
      isSemantics(isHeader: true),
    );
    handle.dispose();
  });

  testWidgets('an entry that was deleted elsewhere can be saved again', (
    tester,
  ) async {
    store.log.add(['08:30, 12 February 2026', 'Tremor', 'Mild']);
    store.logIDs.add('x');
    await open(tester, const EditLogScreen(entryId: 'x'));
    await tester.tap(find.bySemanticsLabel('Tremor, mild'));
    await tester.pumpAndSettle();
    await tester.pump(kTouchSettle);
    await tester.tap(find.text('Severe'));
    await tester.pump();
    store.log.clear();
    store.logIDs.clear();
    await tapAndSettle(tester, find.text('Save changes'));
    expect(
      find.text('This entry was deleted on another device'),
      findsOneWidget,
    );
    expect(store.log, isEmpty);
    await tapAndSettle(tester, find.text('Save as a new entry'));
    expect(store.log.single, ['08:30, 12 February 2026', 'Tremor', 'Severe']);
    expect(find.byType(EditLogScreen), findsNothing);
  });

  group('an unfinished entry', () {
    Future<void> goTo(WidgetTester tester, List<AppLifecycleState> way) async {
      for (final state in way) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 10));
      }
    }

    Future<void> toBackground(WidgetTester tester) => goTo(tester, const [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]);
    Future<void> toForeground(WidgetTester tester) => goTo(tester, const [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]);

    Future<bool> isKept() async => (await SharedPreferences.getInstance())
        .containsKey(SymptomDraftStore.storageKey);

    testWidgets('returns once after the system closed the app', (tester) async {
      await open(tester, const EditLogScreen(initialSymptom: 'Tremor'));
      await tester.tap(find.text('Moderate'));
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'Left hand, all morning');
      await tester.pump();
      await toBackground(tester);
      expect(await isKept(), isTrue);

      // The app starts again with what was stored then. A test cannot remove a
      // page in the background, because no frames are drawn there.
      final prefs = await SharedPreferences.getInstance();
      final kept = prefs.getString(SymptomDraftStore.storageKey)!;
      await tester.pumpWidget(const SizedBox());
      await toForeground(tester);
      await prefs.setString(SymptomDraftStore.storageKey, kept);
      await open(tester, const EditLogScreen());
      expect(find.text('Continue your unfinished entry?'), findsOneWidget);
      expect(
        find.textContaining('Tremor, moderate\nLeft hand, all morning\n'),
        findsOneWidget,
      );
      await tester.tap(find.text('Continue entry'));
      await tester.pumpAndSettle();
      expect(await isKept(), isFalse);
      expect(find.text('Left hand, all morning'), findsOneWidget);
      expect(
        find.textContaining('Today at '),
        findsOneWidget,
        reason: 'It has the time of the entry and not the present one.',
      );
      await tapAndSettle(tester, save);
      expect(store.log.single.sublist(1), [
        'Tremor: Left hand, all morning',
        'Moderate',
      ]);
    });

    testWidgets('is not offered while the form is still open', (tester) async {
      await open(tester, const EditLogScreen(initialSymptom: 'Tremor'));
      await tester.tap(find.text('Moderate'));
      await tester.pump();
      await toBackground(tester);
      await toForeground(tester);
      expect(await isKept(), isFalse);
      expect(find.text('Continue your unfinished entry?'), findsNothing);
      expect(find.bySemanticsLabel('Tremor, moderate'), findsOneWidget);
    });

    testWidgets('can be left behind', (tester) async {
      await tester.runAsync(
        () => SymptomDraftStore.shared.keep(
          SymptomDraft(at: DateTime.now(), symptoms: const {'Pain': ''}),
        ),
      );
      await open(tester, const EditLogScreen());
      await tester.tap(find.text('Start a new entry'));
      await tester.pumpAndSettle();
      expect(await isKept(), isFalse);
      expect(find.byType(EditLogScreen), findsOneWidget);
      // Nothing was entered, so the form closes at once.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(EditLogScreen), findsNothing);
    });

    testWidgets('an untouched form keeps nothing', (tester) async {
      await open(tester, const EditLogScreen(initialSymptom: 'Tremor'));
      await toBackground(tester);
      expect(await isKept(), isFalse);
      await toForeground(tester);
    });

    testWidgets('keeps every symptom with its severity', (tester) async {
      await tester.runAsync(
        () => SymptomDraftStore.shared.keep(
          SymptomDraft(
            at: DateTime.now(),
            symptoms: const {'Tremor': 'Mild', 'Pain': 'worse', 'Sleep': ''},
          ),
        ),
      );
      await open(tester, const EditLogScreen());
      expect(
        find.textContaining('Tremor, mild\nPain, “worse”\nSleep, not rated\n'),
        findsOneWidget,
      );
      await tester.tap(find.text('Continue entry'));
      await tester.pumpAndSettle();
      await tapAndSettle(
        tester,
        find.widgetWithText(ModernButton, 'Save 3 symptoms'),
      );
      expect(
        {for (final row in store.log) row[1]: row[2]},
        {'Tremor': 'Mild', 'Pain': 'worse', 'Sleep': ''},
      );
    });

    test('of an earlier version still opens', () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        SymptomDraftStore.storageKey,
        await EncryptedCacheStore().seal(
          jsonEncode({
            'at': '2026-12-23T08:00:00.000',
            'symptom': 'Tremor',
            'severity': 'Severe',
            'note': 'Left hand',
          }),
        ),
      );
      final draft = (await SymptomDraftStore.shared.read())!;
      expect(draft.symptoms, {'Tremor': 'Severe'});
      expect(draft.note, 'Left hand');
    });

    test('is encrypted, and signing out removes it', () async {
      FlutterSecureStorage.setMockInitialValues({});
      await SymptomDraftStore.shared.keep(
        SymptomDraft(at: DateTime(2026, 12, 23, 8), note: 'Left hand'),
      );
      final prefs = await SharedPreferences.getInstance();
      final text = prefs.getString(SymptomDraftStore.storageKey)!;
      expect(text, startsWith('enc.v1:'));
      expect(() => jsonDecode(text), throwsFormatException);
      expect((await SymptomDraftStore.shared.read())!.note, 'Left hand');

      // A sign-out while the text is being encrypted.
      final late = SymptomDraftStore.shared.keep(
        SymptomDraft(at: DateTime(2026, 12, 23, 9), note: 'Right hand'),
      );
      await store.signOut();
      await late;
      expect(await isKept(), isFalse);
    });
  });
}
