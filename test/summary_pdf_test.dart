import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/services/severity.dart';
import 'package:parkiwell/services/today_plan.dart';
import 'package:parkiwell/summary/foreign_text.dart';
import 'package:parkiwell/summary/health_summary.dart';
import 'package:parkiwell/summary/summary_csv.dart';
import 'package:parkiwell/summary/summary_document.dart';
import 'package:parkiwell/summary/summary_pdf.dart';
import 'package:pdf/pdf.dart';

import 'pdf_reader.dart';
import 'summary_samples.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final now = DateTime(2026, 12, 30, 14, 40);
  final december = SummaryPeriod(DateTime(2026, 12), DateTime(2026, 12, 30));
  ByteData font(String weight) => ByteData.sublistView(
    File('assets/fonts/NunitoSans-$weight.ttf').readAsBytesSync(),
  );
  final fonts = (
    regular: font('Regular'),
    semiBold: font('SemiBold'),
    bold: font('Bold'),
  );

  List<SummaryBlock> blocksOf(HealthSummary summary, PdfPageFormat paper) =>
      describeSummary(summary, doseColumns: doseColumnsOn(paper));

  Future<PdfReader> draw(
    HealthSummary summary, {
    String? country = 'US',
    Map<ForeignKey, ForeignPicture> pictures = const {},
  }) async {
    final paper = paperOf(country);
    final pdf = await buildSummaryPdf(
      SummaryDrawing(
        period: summary.period.label,
        name: summary.name,
        blocks: blocksOf(summary, paper),
        paper: paper,
        fonts: fonts,
        pictures: pictures,
      ),
    );
    final reader = PdfReader(pdf.bytes);
    expect(reader.pages, pdf.pages);
    return reader;
  }

  /// The texts that a person sees in the preview.
  Iterable<String> wordsOf(Iterable<SummaryBlock> blocks) sync* {
    for (final block in blocks) {
      switch (block) {
        case SummaryHeading(:final text) || SummaryText(:final text):
          yield text;
        case SummaryTable(:final columns, :final rows):
          for (final column in columns) {
            yield column.title;
            if (column.group case final group?) yield group;
          }
          for (final row in rows) {
            yield* row.cells.map((cell) => cell.text);
          }
      }
    }
  }

  String plain(String text) =>
      text.replaceAll(RegExp(r'\s+'), ' ').replaceAll('\u00A0', ' ').trim();

  final month = Samples(now, days: 90).summary(december);

  for (final (country, width, height) in [
    ('US', 612.0, 792.0),
    ('MX', 612.0, 792.0),
    (null, 612.0, 792.0),
    ('DE', 595.3, 841.9),
    ('AU', 595.3, 841.9),
  ]) {
    test('a device in ${country ?? 'no region'} gets its paper', () async {
      final (paperWidth, paperHeight) = (await draw(
        month.only(usualParts),
        country: country,
      )).paper;
      expect(paperWidth, closeTo(width, 0.1));
      expect(paperHeight, closeTo(height, 0.1));
    });
  }

  test('the file says every word of the preview, in the same order', () async {
    final reader = await draw(month);
    final elements = reader.elements.map((element) => plain(element.text));
    // An empty cell has no text in either of them. The titles of a table with
    // groups stand in two rows, so they are compared as a set.
    expect(
      elements.where((text) => text.isNotEmpty).toSet(),
      wordsOf(
        blocksOf(month, paperOf('US')),
      ).map(plain).where((text) => text.isNotEmpty).toSet(),
    );
    List<String> order(Iterable<String> texts) => [
      for (final text in texts)
        if (RegExp(r'^[A-Z][a-z]{2}, Dec \d').hasMatch(text)) text,
    ];
    expect(
      order(elements),
      order(wordsOf(blocksOf(month, paperOf('US'))).map(plain)),
    );
  });

  test('a screen reader gets headings, tables, and the language', () async {
    final reader = await draw(month);
    Iterable<String> texts(String type) => reader.elements
        .where((element) => element.type == type)
        .map((element) => plain(element.text));
    expect(texts('H1'), ['ParkiWell health summary']);
    expect(texts('H2'), [
      'Symptoms',
      'Medication doses',
      'Medication schedules',
      'Practice',
      'Motion Coach results',
      'Symptom entries',
      'Dose records',
      'Practice sessions',
    ]);
    expect(texts('TH'), containsAll(['Severity', 'Tremor', 'Taken']));
    expect(reader.catalog, contains('/StructTreeRoot'));
    expect(reader.catalog, contains('/Marked true'));
    expect(reader.catalog, contains('/Lang(en-US)'));
    // A repeated title row and the foot of a page are not read again.
    expect(texts('TH').where((text) => text == 'Note'), hasLength(1));
    expect(reader.text, isNot(contains('Page 1 of')));
    for (final (index, page) in reader.decoration.indexed) {
      expect(page, contains('Jordan Lee'));
      expect(page, contains('Page ${index + 1} of ${reader.pages}'));
    }
  });

  test('no heading ends a page, and no table leaves one row behind', () async {
    for (final days in [14, 30, 75, 200]) {
      for (final country in ['US', 'DE']) {
        final reader = await draw(
          Samples(
            now,
            days: 240,
            entriesPerDay: 1.4,
          ).summary(SummaryPeriod.lastDays(days, now)),
          country: country,
        );
        final elements = reader.elements;
        for (final (index, element) in elements.indexed) {
          if (!element.type.startsWith('H') || element.type == 'H1') continue;
          // The titles of the table are up to seven cells, and rows follow.
          final following = elements.skip(index + 1).take(24);
          expect(
            following.where((other) => other.page == element.page).length,
            greaterThan(10),
            reason: '${element.text} on page ${element.page}, $days $country',
          );
        }
        // Pages without a heading hold two rows or more.
        for (var page = 1; page <= reader.pages; page++) {
          expect(
            elements.where((element) => element.page == page).length,
            greaterThan(5),
          );
        }
      }
    }
  });

  test('a long name above one dose time does not break inside a word', () {
    final all = Samples(now, days: 30).summary(SummaryPeriod.lastDays(30, now));
    for (final paper in [PdfPageFormat.letter, PdfPageFormat.a4]) {
      final tables = [
        for (final block in describeSummary(
          all,
          doseColumns: doseColumnsOn(paper),
        ))
          if (block is SummaryTable && block.isDense) block,
      ];
      expect(tables, isNotEmpty);
      for (final table in tables) {
        final shares = table.columns.fold(
          0.0,
          (all, it) => all + (it.share ?? 0),
        );
        expect(shares, lessThanOrEqualTo(doseColumnsOn(paper)));
        final above = [
          for (final column in table.columns)
            if (column.group == 'Acetaminophen') column.share,
        ];
        // It has 13 letters, and the usual column has room for about 10.
        if (above.isNotEmpty) expect(above.single, greaterThan(1.3));
      }
    }
  });

  test('a part without records has no section', () async {
    final all = Samples(now, days: 0).summary(SummaryPeriod.lastDays(14, now));
    final reader = await draw(all.only(SummaryPart.values.toSet()));
    expect(reader.pages, 1);
    expect(reader.text, contains('Medication schedules'));
    for (final title in [
      'Symptoms',
      'Medication doses',
      'Practice',
      'Motion Coach results',
      'Dose records',
    ]) {
      expect(reader.text, isNot(contains(title)));
    }
  });

  group('what was not chosen', () {
    const secrets = {
      SummaryPart.name: ['Rosalind', 'Quimby'],
      SummaryPart.notes: ['bathroom', 'Zebrafish'],
      SummaryPart.schedules: ['bedtime', 'half a tablet'],
      SummaryPart.symptoms: ['Dizziness', 'spinning'],
      SummaryPart.doses: ['Pramipexole'],
      SummaryPart.practice: ['Tango'],
      SummaryPart.results: ['Heel lift'],
    };
    final day = DateTime(2026, 12, 20, 9, 17);
    final all = HealthSummary(
      period: december,
      createdAt: now,
      is24Hour: false,
      name: 'Rosalind Quimby',
      includesNotes: true,
      symptoms: [
        SummarySymptom(
          at: day,
          name: 'Dizziness',
          severity: const OwnWords('like spinning'),
          note: 'Fell in the bathroom',
        ),
        SummarySymptom(
          at: day,
          name: null,
          severity: const NotRated(),
          note: 'Zebrafish dream',
        ),
      ],
      medications: [
        MedicationDoses('Pramipexole', details: 'half a tablet')
          ..doses.add(SummaryDose(dayOf(day), 555, DoseState.taken, day)),
      ],
      schedules: const [
        (
          name: 'Pramipexole',
          details: 'half a tablet',
          schedules: ['Every day at bedtime'],
        ),
      ],
      sessions: [(at: day, title: 'Tango class', kind: 'Other movement')],
      results: [
        (
          at: day,
          isDateKnown: true,
          title: 'Heel lift',
          repetitions: 7,
          score: 81,
        ),
      ],
    );

    Future<void> check(Set<SummaryPart> parts) async {
      final summary = all.only(parts);
      final reader = await draw(summary);
      final csv = buildSummaryCsv(summary);
      for (final MapEntry(key: part, value: words) in secrets.entries) {
        final isChosen =
            parts.contains(part) &&
            (part != SummaryPart.notes || parts.contains(SummaryPart.symptoms));
        for (final word in words) {
          // The schedule of a medication names it as well.
          if (isChosen ||
              word == 'Pramipexole' && parts.contains(SummaryPart.schedules)) {
            continue;
          }
          final reason = '$word with $parts';
          expect(reader.text, isNot(contains(word)), reason: reason);
          expect(reader.decoration.join(), isNot(contains(word)));
          expect(reader.information, isNot(contains(word)), reason: reason);
          expect(csv, isNot(contains(word)), reason: reason);
          for (final data in reader.everything) {
            expect(holdsText(data, word), isFalse, reason: reason);
          }
        }
      }
    }

    test('is nowhere in the files', () async {
      final everything = await draw(all);
      final csv = buildSummaryCsv(all);
      for (final word in secrets.values.expand((words) => words)) {
        expect(everything.text, contains(word));
      }
      for (final word in ['bathroom', 'Zebrafish', 'spinning', 'Tango']) {
        expect(csv, contains(word));
      }
      // The spreadsheet has no place for a name or a schedule.
      expect(csv, isNot(contains('Rosalind')));
      expect(csv, isNot(contains('bedtime')));

      await check(usualParts);
      for (final part in SummaryPart.values) {
        await check({part});
        await check({...SummaryPart.values}..remove(part));
      }
    });

    test('a file without times has no time and no date of a record', () async {
      final reader = await draw(
        all.only({...SummaryPart.values}..remove(SummaryPart.entries)),
      );
      expect(reader.text, contains('Match scores'));
      expect(reader.text, isNot(contains('9:17')));
      expect(reader.text, isNot(contains('Dec 20')));
    });

    test('the name is in the document and not in its properties', () async {
      final reader = await draw(all);
      expect(reader.text, contains('Name: Rosalind Quimby'));
      expect(reader.information, isNot(contains('Rosalind')));
      expect(
        reader.information,
        contains('Health summary, December 1 to December 30, 2026'),
      );
    });
  });

  test('totals count the results of each exercise', () {
    SummaryResult result(
      String title,
      int repetitions,
      int? score, {
      bool isDateKnown = true,
    }) => (
      at: DateTime(2026, 12, 20, 9, 17),
      isDateKnown: isDateKnown,
      title: title,
      repetitions: repetitions,
      score: score,
    );
    List<SummaryBlock> totals(List<SummaryResult> results) => describeSummary(
      HealthSummary(
        period: december,
        createdAt: now,
        is24Hour: false,
        results: results,
        listsEntries: false,
      ),
    );
    final blocks = totals([
      result('Heel raises', 8, null),
      result('Arm raises', 5, 94),
      result('Arm raises', 7, 60),
      result('Arm raises', 6, null, isDateKnown: false),
      result('Finger taps', 10, 71),
    ]);
    expect(
      [
        for (final row in (blocks.last as SummaryTable).rows)
          [for (final cell in row.cells) cell.text],
      ],
      [
        ['Arm raises', '3', '18', '60 to 94, 1 without a score'],
        ['Finger taps', '1', '10', '71'],
        ['Heel raises', '1', '8', 'No score'],
      ],
    );
    const added = 'on the day the video was added to ParkiWell.';
    expect(wordsOf(blocks).where((text) => text.endsWith(added)), hasLength(1));
    expect(
      wordsOf(
        totals([result('Arm raises', 5, 94)]),
      ).where((text) => text.endsWith(added)),
      isEmpty,
    );
  });

  test('a restored record of any length fits the pages', () async {
    HealthSummary withText(String text) => HealthSummary(
      period: december,
      createdAt: now,
      is24Hour: false,
      name: text,
      includesNotes: true,
      symptoms: [
        SummarySymptom(
          at: DateTime(2026, 12, 20, 9),
          name: text,
          severity: OwnWords(text),
          note: text,
        ),
      ],
      medications: [
        MedicationDoses(text, details: text)
          ..isRepeated = true
          ..doses.add(
            SummaryDose(
              DateTime(2026, 12, 20),
              555,
              DoseState.taken,
              DateTime(2026, 12, 20, 9),
            ),
          ),
      ],
      schedules: [
        (name: text, details: text, schedules: [text]),
      ],
    );
    for (final text in [
      List.filled(900, 'trembling').join(' '),
      'W' * 9000,
      'line\n' * 1800,
      'https://example.org/${'part/' * 1500}',
    ]) {
      final reader = await draw(withText(text));
      final wanted = text.replaceAll(RegExp(r'\s'), '');
      expect(
        reader.elements
            .where((element) => element.type == 'TD')
            .map((element) => element.text.replaceAll(RegExp(r'\s'), ''))
            .where((part) => part != '(continued)')
            .join(),
        contains(wanted.substring(0, 300)),
      );
      expect(
        wanted.length,
        lessThan(reader.text.replaceAll(RegExp(r'\s'), '').length),
      );
    }
  });

  test(
    'ten doses a day, a dose after midnight, and a deleted medication',
    () async {
      final many = MedicationDoses(
        'Carbidopa-Levodopa-Entacapone 37.5-150-200 mg',
      );
      for (var i = 0; i < 10; i++) {
        final minute = 360 + i * 110;
        many.doses.add(
          SummaryDose(
            DateTime(2026, 12, 21),
            minute,
            i == 4 ? DoseState.notRecorded : DoseState.taken,
            i == 4 ? null : DateTime(2026, 12, 21, 0, minute + 45),
          ),
        );
      }
      final deleted = MedicationDoses('Amantadine', details: null)
        ..doses.add(
          SummaryDose(DateTime(2026, 12, 21), null, DoseState.skipped, null),
        );
      final reader = await draw(
        HealthSummary(
          period: december,
          createdAt: now,
          is24Hour: false,
          medications: [many, deleted],
        ),
      );
      final text = plain(reader.text);
      expect(text, contains('11:15 PM'));
      expect(text, contains('Not recorded'));
      expect(text, contains('Amantadine 0 1 Unknown'));
      expect(text, contains('"Unknown" means that ParkiWell does not have'));
      expect(
        describeSummary(
          HealthSummary(
            period: december,
            createdAt: now,
            is24Hour: false,
            medications: [
              MedicationDoses('Rotigotine')
                ..doses.add(
                  SummaryDose(
                    DateTime(2026, 12, 21),
                    23 * 60 + 30,
                    DoseState.taken,
                    DateTime(2026, 12, 22, 0, 20),
                  ),
                ),
            ],
          ),
        ).whereType<SummaryTable>().last.rows.single.cells.last.text,
        '12:20\u00A0AM, Dec 22',
      );
    },
  );

  test('a year is drawn in a few seconds', () async {
    final year = Samples(
      now,
      days: 400,
      entriesPerDay: 3,
    ).summary(SummaryPeriod.lastMonths(12, now));
    final watch = Stopwatch()..start();
    final reader = await draw(year);
    expect(watch.elapsed, lessThan(const Duration(seconds: 20)));
    expect(reader.pages, greaterThan(40));
    expect(reader.text, contains('Most recorded symptoms by month'));
  });

  test('work that does not end is stopped', () async {
    await expectLater(
      runWithLimit(_endless, const Duration(milliseconds: 200)),
      throwsA(isA<TimeoutException>()),
    );
    await expectLater(
      runWithLimit(_failing, const Duration(seconds: 10)),
      throwsA(isA<RemoteError>()),
    );
    expect(await runWithLimit(_quick, const Duration(seconds: 10)), 7);
  });

  test('the three weights have the same characters', () {
    final regular = TtfParser(fonts.regular).charToGlyphIndexMap.keys.toSet();
    for (final other in [fonts.semiBold, fonts.bold]) {
      expect(
        regular.difference(TtfParser(other).charToGlyphIndexMap.keys.toSet()),
        isEmpty,
      );
    }
  });

  /// One symptom with a note for each of [notes], an hour apart.
  HealthSummary noted(List<String> notes) => HealthSummary(
    period: december,
    createdAt: now,
    is24Hour: false,
    includesNotes: true,
    symptoms: [
      for (final (index, note) in notes.indexed)
        SummarySymptom(
          at: DateTime(2026, 12, 1, index),
          name: 'Tremor',
          severity: const StandardSeverity(SeverityLevel.mild),
          note: note,
        ),
    ],
  );

  testWidgets('a document can end in letters that its font lacks', (
    tester,
  ) async {
    await tester.runAsync(() async {
      for (final note in ['左手在发抖', 'Better \u2764\uFE0F']) {
        final summary = noted([note]);
        final pdf = await createSummaryPdf(
          summary,
          blocks: describeSummary(summary),
          paper: paperOf('US'),
          fonts: fonts,
        );
        expect(PdfReader(pdf.bytes).text, contains(note));
      }
    });
  });

  testWidgets('a picture of letters has one color and is compressed', (
    tester,
  ) async {
    await tester.runAsync(() async {
      const key = (
        text: '左手在发抖',
        width: 150.0,
        size: 10.0,
        isStrong: false,
        color: 0xFF0F172A,
      );
      final picture = (await drawForeignTexts([key]))[key]!;
      expect(picture.colors, isNull);
      final shape = picture.shape.materialize().asUint8List();
      final opened = zlib.decode(shape);
      // Two pixels stand in one byte, and a row starts with a new one.
      expect(
        opened,
        hasLength((picture.pixelWidth + 1) ~/ 2 * picture.pixelHeight),
      );
      expect(opened.any((byte) => byte != 0), isTrue);
      expect(shape.length, lessThan(opened.length ~/ 4));
    });
  });

  test('a report says how many notes had no room', () {
    final long = '手' * (mostPictureLetters ~/ 3);
    Iterable<String> textsOf(HealthSummary summary) =>
        wordsOf(describeSummary(summary));

    final all = textsOf(noted(['A', long, long, 'Б', 'C']));
    expect(all.where((text) => text.contains('left out')), isEmpty);

    // The latest three have a place, and so has each note in Latin letters.
    final some = textsOf(
      noted(['A plain one', long, 'Дрожь', long, long, long]),
    );
    expect(
      some,
      contains(
        '2 older notes with emoji or in another script are left out, because '
        'the file would be too large.',
      ),
    );
    expect(some.where((text) => text == 'Note left out'), hasLength(2));
    expect(some, contains('A plain one'));
    expect(some, isNot(contains('Дрожь')));
    expect(
      textsOf(noted([long, long, long, long])),
      contains(
        '1 older note with emoji or in another script is left out, because the '
        'file would be too large.',
      ),
    );
  });

  test('the letters of the font need no picture', () {
    final letters = TtfParser(fonts.regular).charToGlyphIndexMap.keys;
    expect(letters.map(String.fromCharCode).where(isForeign), isEmpty);
    for (final text in ['手', 'Дрожь', 'رعشة', 'Good \u{1F642}', '\u2764']) {
      expect(isForeign(text), isTrue, reason: text);
    }
  });

  testWidgets('other scripts are drawn in every place of the document', (
    tester,
  ) async {
    await tester.runAsync(() async {
      const russian = 'Наталья Ковалёва';
      const chinese = '左旋多巴';
      const emoji = 'Better today \u{1F642}';
      const arabic = 'رعشة في اليد';
      final summary = HealthSummary(
        period: december,
        createdAt: now,
        is24Hour: false,
        name: russian,
        includesNotes: true,
        symptoms: [
          for (final note in [emoji, arabic, emoji])
            SummarySymptom(
              at: DateTime(2026, 12, 20, 9),
              name: 'Дрожь',
              severity: const OwnWords('хуже'),
              note: note,
            ),
        ],
        medications: [
          MedicationDoses(chinese)
            ..doses.add(
              SummaryDose(
                DateTime(2026, 12, 20),
                480,
                DoseState.taken,
                DateTime(2026, 12, 20, 8),
              ),
            ),
        ],
      );
      final paper = paperOf('US');
      final wanted = foreignTexts(
        SummaryDrawing(
          period: summary.period.label,
          name: summary.name,
          blocks: blocksOf(summary, paper),
          paper: paper,
          fonts: fonts,
        ),
      );
      // The name stands at the top and at the foot. The medication stands in
      // the totals and above its column.
      expect(wanted.where((key) => key.text.contains(russian)), hasLength(2));
      expect(wanted.where((key) => key.text == chinese), hasLength(2));
      expect(wanted.where((key) => key.text == emoji), hasLength(1));

      final pictures = await drawForeignTexts(wanted);
      expect(pictures.keys, wanted);
      expect(
        pictures.entries
            .where((entry) => entry.key.text == arabic)
            .single
            .value
            .isAtEnd,
        isTrue,
      );
      final reader = await draw(summary, pictures: pictures);
      for (final text in [russian, chinese, arabic, 'Дрожь', '“хуже”']) {
        expect(reader.text, contains(text));
      }
      // No sign stands in for a character.
      expect(reader.text, isNot(contains('\u00A4')));
      expect(reader.decoration.first, contains(russian));
      expect(reader.decoration.first, contains('Page 1 of'));
    });
  });
}

Future<int> _endless() async {
  for (var i = 0; ; i++) {
    if (i < 0) return i;
  }
}

Future<int> _failing() async => throw StateError('no');

Future<int> _quick() async => 7;
