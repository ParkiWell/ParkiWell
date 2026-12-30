import 'dart:convert';

import 'package:motion_engine/motion_engine.dart';
import 'package:test/test.dart';

import 'support/motion_fixtures.dart';

SessionReport _report(List<PoseFrame> frames, String exerciseId) =>
    buildSessionReport(
      compareToReference(frames: frames, template: templateFor(exerciseId)),
    );

final List<ArmRep> _good = List<ArmRep>.filled(5, const ArmRep(seconds: 6.6));

/// Clearly smaller on the right and clearly fading.
const List<ArmRep> _mediocre = <ArmRep>[
  ArmRep(left: 64, right: 42, seconds: 3.6),
  ArmRep(left: 60, right: 39, seconds: 3.6),
  ArmRep(left: 50, right: 33, seconds: 3.5),
  ArmRep(left: 42, right: 27, seconds: 3.4),
  ArmRep(left: 38, right: 25, seconds: 3.4),
];

/// Sessions that together reach every branch of the report.
final Map<String, (List<PoseFrame>, String)> _sessions =
    <String, (List<PoseFrame>, String)>{
  for (final String id in exerciseRegistry.keys) id: (analytic(id), id),
  for (final String id in <String>[
    armRaise,
    forwardReach,
    elbowBend,
    'sit_to_stand',
    'standing_heel_raise',
    'standing_hip_flexion',
    'standing_knee_flexion',
    'standing_side_leg_raise',
  ])
    'footage of $id': (footage(id), id),
  'good': (armRaises(_good), armRaise),
  'mediocre': (armRaises(_mediocre), armRaise),
  'leaning with bent elbows': (
    armRaises(
      List<ArmRep>.filled(4, const ArmRep(elbowBend: 60, sideLean: 18)),
    ),
    armRaise
  ),
  'jerky': (
    armRaises(
      List<ArmRep>.filled(4, const ArmRep()),
      wobble: 7,
      wobbleHz: 1.6,
    ),
    armRaise
  ),
  'one arm': (
    armRaises(List<ArmRep>.filled(3, const ArmRep(right: 3))),
    armRaise
  ),
  'one repetition': (armRaises(const <ArmRep>[ArmRep()]), armRaise),
  'growing': (
    armRaises(const <ArmRep>[
      ArmRep(left: 50, right: 50, seconds: 12),
      ArmRep(left: 60, right: 60, seconds: 12),
      ArmRep(left: 76, right: 76, seconds: 12),
    ]),
    armRaise
  ),
  'far past the guide': (
    armRaises(List<ArmRep>.filled(3, const ArmRep(left: 150, right: 150))),
    armRaise
  ),
  'too quick': (
    armRaises(List<ArmRep>.filled(4, const ArmRep(seconds: 1.4))),
    armRaise
  ),
  'too small': (
    armRaises(List<ArmRep>.filled(4, const ArmRep(left: 14, right: 14))),
    armRaise
  ),
  'dropouts': (
    armRaises(
      _good,
      visibleAt: (int t) => !(t > 11000 && t < 12000),
    ),
    armRaise
  ),
  'nobody there': (armRaises(_good, visibleAt: (_) => false), armRaise),
  'slow camera': (armRaises(_good, framesPerSecond: 8), armRaise),
  'elbow bends instead of raises': (footage(elbowBend), armRaise),
  'one side only': (
    analytic('seated_lateral_trunk_lean').take(170).toList(),
    'seated_lateral_trunk_lean'
  ),
};

void main() {
  test('a normal session gets a specific report', () {
    final SessionReport report = _report(armRaises(_mediocre), armRaise);
    final int words = report.plainText.split(RegExp(r'\s+')).length;
    expect(words, inInclusiveRange(120, 260));
    expect(
      report.sections.map((ReportSection section) => section.kind),
      <ReportSectionKind>[
        // Range and pace are the two focus points, so the pace section holds
        // only the phases.
        ReportSectionKind.timing,
        ReportSectionKind.steadiness,
        ReportSectionKind.sides,
        ReportSectionKind.sequence,
        ReportSectionKind.form,
        ReportSectionKind.limits,
      ],
    );
    expect(report.focusPoints, hasLength(2));
    expect(report.focusPoints.first.code, 'range');
    expect(report.repetitions, hasLength(5));
    expect(report.repetitions.first.isBest, isTrue);
    expect(report.repetitions.last.needsAttention, isTrue);
    expect(report.provenance, ReferenceProvenance.measuredFootage);
  });

  test('the evidence repeats the measurements behind it', () {
    final MovementComparison comparison = compareToReference(
      frames: armRaises(_mediocre),
      template: templateFor(armRaise),
    );
    final SessionReport report = buildSessionReport(comparison);
    ReportSection section(ReportSectionKind kind) => report.sections
        .singleWhere((ReportSection section) => section.kind == kind);

    expect(
      report.focusPoints.first.evidence['range_percent'],
      (100 * comparison.rangeRatio!).round(),
    );
    final (double left, double right) = comparison.sideRangesDeg!;
    expect(section(ReportSectionKind.sides).evidence['left_deg'], left.round());
    expect(
      section(ReportSectionKind.sides).evidence['right_deg'],
      right.round(),
    );
    expect(
      section(ReportSectionKind.timing).evidence['back_s'],
      closeTo(comparison.backS!, 0.051),
    );
    // The parametric arms travel 64 and 42 degrees in the first repetition.
    expect(comparison.repetitions.first.leftDeg, greaterThan(48));
    expect(comparison.repetitions.first.leftDeg, lessThan(64));
  });

  final RegExp number = RegExp(r'\d+(?:\.\d+)?');
  final RegExp numberWord = RegExp(
    r'\b(two|three|four|five|six|seven|eight|nine|ten|half the|twice|double)\b',
    caseSensitive: false,
  );
  // Phrases that would diagnose, promise, or describe a symptom.
  final RegExp medical = RegExp(
    'tremor|symptom|diagnos|parkinson|medicat|disease|therap|fatigue|shak'
    '|rigid|patient|treat your|cure|stiff|weak',
    caseSensitive: false,
  );
  final RegExp staged = RegExp(
    r"\bnot\b[^.]*\bbut\b|n't\b[^.]*\bbut\b|rather than|instead of",
    caseSensitive: false,
  );

  for (final MapEntry<String, (List<PoseFrame>, String)> entry
      in _sessions.entries) {
    test('"${entry.key}" reports only supported, plain statements', () {
      final SessionReport report = _report(entry.value.$1, entry.value.$2);

      void check(String text, Map<String, num> evidence) {
        final Set<String> supported = <String>{
          for (final num value in evidence.values) value.toString(),
        };
        for (final Match match in number.allMatches(text)) {
          expect(supported, contains(match.group(0)), reason: text);
        }
        expect(text, isNot(matches(numberWord)));
        expect(text, isNot(contains(RegExp('[—–;]'))));
        expect(medical.hasMatch(text), isFalse, reason: text);
        expect(staged.hasMatch(text), isFalse, reason: text);
        expect(text, isNot(contains('  ')));
        expect(text, isNot(contains('null')));
      }

      check(report.headline, const <String, num>{});
      check(report.confidenceReason, const <String, num>{});
      check(report.provenanceLabel, const <String, num>{});
      check(report.overview.text, report.overview.evidence);
      for (final ReportSection section in report.sections) {
        check(section.title, const <String, num>{});
        check(section.text, section.evidence);
      }
      for (final ReportFocus focus in report.focusPoints) {
        check(focus.title, focus.evidence);
        check(focus.suggestion, focus.evidence);
        expect(focus.evidence, isNotEmpty);
      }
      for (final ReportRepetition rep in report.repetitions) {
        check(rep.note, const <String, num>{});
        expect(rep.startMs, lessThan(rep.peakMs));
        expect(rep.peakMs, lessThan(rep.endMs));
      }
      expect(report.focusPoints.length, lessThanOrEqualTo(2));
      if (report.confidence != ConfidenceLevel.high) {
        expect(report.focusPoints.length, lessThanOrEqualTo(1));
      }
      expect(
        report.repetitions.where((ReportRepetition rep) => rep.isBest).length,
        lessThanOrEqualTo(1),
      );
      expect(report.plainText, contains('stop if you feel pain'));

      if (!report.hasMeasurements) {
        expect(report.plainText, isNot(contains(number)));
        expect(report.score, isNull);
        expect(report.focusPoints, isEmpty);
      }
      // The same measurements always produce the same text, and the stored
      // form restores it.
      expect(
        _report(entry.value.$1, entry.value.$2).plainText,
        report.plainText,
      );
      final Object? decoded = jsonDecode(jsonEncode(report.toJson()));
      expect(
        SessionReport.fromJson(decoded! as Map<String, Object?>).toJson(),
        report.toJson(),
      );
    });
  }

  test('refused sessions explain the reason', () {
    SessionReport session(String name) =>
        _report(_sessions[name]!.$1, _sessions[name]!.$2);

    expect(session('nobody there').confidence, ConfidenceLevel.insufficient);
    expect(session('nobody there').plainText, contains('Keep your shoulders'));
    expect(session('slow camera').plainText,
        contains('could not process the video quickly enough'));
    expect(session('one arm').plainText, contains('was on one side'));
    expect(session('too quick').plainText, contains('too fast to measure'));
    final SessionReport wrong = session('elbow bends instead of raises');
    expect(wrong.match, ExerciseMatch.different);
    expect(wrong.likelyExerciseId, elbowBend);
    expect(wrong.plainText, contains('closer to elbow bends'));
  });

  test('each observation is stated once', () {
    for (final (List<PoseFrame>, String) session in _sessions.values) {
      final SessionReport report = _report(session.$1, session.$2);
      final List<String> subjects = <String>[
        for (final ReportFocus focus in report.focusPoints) focus.title,
        for (final ReportSection section in report.sections) section.title,
      ];
      expect(subjects.toSet(), hasLength(subjects.length));
      final List<String> sentences = report.plainText
          .split(RegExp(r'(?<=\.)\s+'))
          .where((String sentence) => sentence.isNotEmpty)
          .toList();
      expect(sentences.toSet(), hasLength(sentences.length));
    }
  });

  test('counts and units agree', () {
    final SessionReport one =
        _report(armRaises(const <ArmRep>[ArmRep()]), armRaise);
    expect(one.overview.text, startsWith('You completed 1 repetition in '));
    expect(one.headline, startsWith('Your repetition '));
    expect(one.plainText, isNot(contains('typical')));
    expect(one.repetitions.single.isBest, isFalse);
    for (final (List<PoseFrame>, String) session in _sessions.values) {
      final String text = _report(session.$1, session.$2).plainText;
      expect(
          text,
          isNot(contains(
              RegExp(r'(?<![\d.])1 (movements|repetitions|seconds)\b'))));
    }
  });

  test('suggestions stay optional', () {
    for (final String id in exerciseRegistry.keys) {
      final ExerciseWording wording = wordingFor(id);
      expect(wording.largerTip.toLowerCase(), contains('if comfortable'));
      expect(wording.slowerTip,
          matches('^(Try|Hold your support|Rest your hands)'));
    }
  });

  test('left-out movements are counted with their reason', () {
    final SessionReport report =
        _report(_sessions['dropouts']!.$1, _sessions['dropouts']!.$2);
    expect(report.repetitions, hasLength(4));
    expect(report.sections.last.evidence['tracking_gap_count'], 1);
    expect(report.plainText, contains('tracking was interrupted'));
    expect(report.confidence, ConfidenceLevel.partial);
  });

  test('drafts are labeled, and only drafts', () {
    for (final String id in exerciseRegistry.keys) {
      final SessionReport report = _report(analytic(id), id);
      final bool measured = <String>{
        armRaise,
        forwardReach,
        elbowBend,
        'sit_to_stand',
        'standing_hip_flexion',
        'standing_side_leg_raise',
      }.contains(id);
      expect(
        report.provenance == ReferenceProvenance.measuredFootage,
        measured,
        reason: id,
      );
      expect(report.plainText.contains('not measured from a'), !measured,
          reason: id);
      expect(report.plainText.contains('reference video'), measured,
          reason: id);
    }
  });

  test('uneven repetitions are not called consistent', () {
    String sequence(List<double> sizes) => _report(
          armRaises(<ArmRep>[
            for (final double size in sizes)
              ArmRep(left: size, right: size, seconds: 6.6),
          ]),
          armRaise,
        )
            .sections
            .where((ReportSection section) =>
                section.kind == ReportSectionKind.sequence)
            .map((ReportSection section) => section.text)
            .join();
    expect(sequence(<double>[76, 34, 76]), isEmpty);
    // Both halves have the same average.
    expect(sequence(<double>[76, 38, 38, 76]), isEmpty);
    expect(sequence(<double>[76, 68, 70, 74]), contains('stayed consistent'));
  });

  test('a lean in some repetitions is not denied', () {
    String form(int leaning) => _report(
          armRaises(<ArmRep>[
            for (int index = 0; index < 5; index += 1)
              ArmRep(sideLean: index < leaning ? 24 : 0, seconds: 6.6),
          ]),
          armRaise,
        ).plainText;
    expect(form(0), contains('did not lean noticeably'));
    expect(form(2), isNot(contains('did not lean')));
    expect(form(3), contains('leaned to'));
  });

  test('different results are described differently', () {
    final Set<String> texts = <String>{
      for (final (List<PoseFrame>, String) session in _sessions.values)
        _report(session.$1, session.$2).plainText,
    };
    expect(texts.length, greaterThan(_sessions.length - 3));
  });
}
