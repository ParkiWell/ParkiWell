import 'dart:convert';
import 'dart:math' as math;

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
    armRaises(List<ArmRep>.filled(4, const ArmRep(seconds: 0.6))),
    armRaise
  ),
  'too small': (
    armRaises(List<ArmRep>.filled(4, const ArmRep(left: 9, right: 9))),
    armRaise
  ),
  'dropouts': (
    armRaises(
      _good,
      visibleAt: (int t) => !(t > 11000 && t < 15000),
    ),
    armRaise
  ),
  'nobody there': (armRaises(_good, visibleAt: (_) => false), armRaise),
  'slow camera': (armRaises(_good, framesPerSecond: 6), armRaise),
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
    r'\b(two(?! thirds)|three(?! quarters)|four|five|six|seven|eight|nine|ten|half the|twice|double)\b',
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
      check(report.confidenceReason, report.overview.evidence);
      check(report.provenanceLabel, const <String, num>{});
      check(report.overview.text, report.overview.evidence);
      for (final ReportSection section in report.sections) {
        check(section.title, const <String, num>{});
        check(section.text, section.evidence);
      }
      for (final ReportFocus focus in report.focusPoints) {
        check(focus.title, focus.evidence);
        check(focus.suggestion, focus.evidence);
        expect(focus.observation, isNotEmpty);
        expect(focus.tip, isNotEmpty);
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
      expect(report.plainText, isNot(contains('reference')));
      expect(report.plainText, endsWith(comfortSentence));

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
    expect(session('nobody there').plainText,
        contains('Keep your head, upper body'));
    expect(session('slow camera').plainText,
        contains("couldn't process the video fast enough"));
    // Quick repetitions count, and only their pace is worth a suggestion.
    expect(session('too quick').suggestion!.code, 'pace');
    final SessionReport wrong = session('elbow bends instead of raises');
    expect(wrong.match, ExerciseMatch.different);
    expect(wrong.likelyExerciseId, elbowBend);
    expect(wrong.plainText, contains('more like elbow bends'));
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
      expect(
          wording.largerTip.toLowerCase(), contains('if it feels comfortable'));
      expect(wording.slowerTip,
          matches('^(Try|Hold your support|Rest your hands)'));
    }
  });

  group('repetitions that the camera hardly saw', () {
    // Five arm raises of 5.2 seconds each. The landmarks in [names] are out of
    // view while [when] holds.
    SessionReport report(Set<String> names, bool Function(int ms) when) =>
        _report(
          <PoseFrame>[
            for (final PoseFrame frame
                in armRaises(List<ArmRep>.filled(5, const ArmRep())))
              if (!when(frame.timestampMs))
                frame
              else
                PoseFrame(
                  timestampMs: frame.timestampMs,
                  landmarks: <PoseLandmark>[
                    for (final (int index, PoseLandmark mark)
                        in frame.landmarks!.indexed)
                      names.any((String name) => landmarkIndex[name] == index)
                          ? PoseLandmark(
                              position: mark.position,
                              visibility: 0.1,
                            )
                          : mark,
                  ],
                ),
          ],
          armRaise,
        );
    bool third(int ms) => ms > 14000 && ms < 19200;

    test('count, and say which part was missed', () {
      final SessionReport hidden = report(<String>{'left_wrist'}, third);
      expect(hidden.overview.text, startsWith('You completed 5 arm raises'));
      expect(
        hidden.repetitions.map((ReportRepetition rep) => rep.index),
        <int>[1, 2, 4, 5],
      );
      expect(hidden.uncompared.single.index, 3);
      expect(hidden.uncompared.single.part, 'your left hand');
      expect(
        report(<String>{'right_elbow', 'right_wrist'}, third)
            .uncompared
            .single
            .part,
        'your right hand',
      );
    });

    test('are not called missing when none can be compared', () {
      final SessionReport hidden = report(<String>{'right_wrist'}, (_) => true);
      expect(hidden.repetitions, isEmpty);
      expect(hidden.uncompared, hasLength(5));
      expect(hidden.hasMeasurements, isTrue);
      expect(hidden.focusPoints, isEmpty);
      expect(hidden.plainText, isNot(contains("couldn't count")));
      expect(hidden.plainText, contains('Keep your head, upper body'));
    });
  });

  test('repetitions with one arm count, and the page says it once', () {
    final SessionReport report =
        _report(_sessions['one arm']!.$1, _sessions['one arm']!.$2);
    expect(report.repetitions, hasLength(3));
    // The arm that moved went all the way, so nothing asks for more range.
    expect(report.suggestion?.code, isNot('range'));
    expect(report.suggestion?.code, isNot('start_position'));
    expect(
      sidesSentence(armRaise, leftDeg: 76, rightDeg: 3),
      'In this session, your left arm performed most of the movement, while your '
      'right arm remained near its starting position.',
    );
    for (final ReportRepetition rep in report.repetitions) {
      expect(rep.side, 'left');
      expect(
        rep.note,
        "This repetition was counted based on your left arm's movement. Your "
        'right arm remained near its starting position.',
      );
    }
    expect(
      oneSideNote('right', limb: 'leg', sawOther: false),
      "This repetition was counted based on your right leg's movement. The "
      "camera couldn't see your left leg clearly enough.",
    );
  });

  group('advice about a small range', () {
    // The arms move from [rest] to [top] degrees and back, four times.
    SessionReport raising({required double rest, required double top}) {
      final List<PoseFrame> frames = <PoseFrame>[];
      for (int index = 0; index < 4 * 180 + 60; index += 1) {
        final double phase = ((index - 60) % 180) / 120;
        final double share = index < 60 || phase >= 1
            ? 0
            : (1 - math.cos(2 * math.pi * phase)) / 2;
        final double angle = rest + (top - rest) * share;
        frames.add(
          PoseFrame(
            timestampMs: (index * 1000 / 30).round(),
            landmarks: seatedPose(leftArm: angle, rightArm: angle),
          ),
        );
      }
      return _report(frames, armRaise);
    }

    test('asks for more height when height is missing', () {
      final SessionReport report = raising(rest: 12, top: 62);
      expect(report.suggestion!.code, 'range');
      expect(
        report.suggestion!.tip,
        'If it feels comfortable, raise your arms a little higher before '
        'lowering them.',
      );
    });

    test('names the start when the arms reach the height of the guide', () {
      // The hands rest on the thighs, and the arms go up all the way.
      final SessionReport report = raising(rest: 50, top: 98);
      expect(report.repetitions, hasLength(4));
      expect(report.repetitions.first.rangeRatio, lessThan(0.7));
      expect(report.suggestion!.code, 'start_position');
      final Map<String, num> angles = report.suggestion!.evidence;
      expect(angles['rest_deg'], greaterThan(angles['guide_rest_deg']! + 15));
      expect(angles['top_deg'], closeTo(angles['guide_top_deg']!, 8));
      expect(
        report.suggestion!.suggestion,
        'You reached about the same point as in the demonstration. '
        'Your range was smaller because you started each repetition partway '
        'through the movement. If it feels comfortable, return all the way to '
        'the starting position after each repetition.',
      );
      // The range itself is still described.
      expect(
        report.sections.map((ReportSection section) => section.kind),
        contains(ReportSectionKind.range),
      );
    });

    test('is left out of a report that could not know the difference', () {
      final Map<String, Object?> json = raising(rest: 12, top: 62).toJson();
      expect(SessionReport.fromJson(json).suggestion!.code, 'range');
      final Map<String, Object?> focus =
          (json['focus_points']! as List<Object?>).first!
              as Map<String, Object?>;
      focus['evidence'] = <String, Object?>{'range_percent': 54};
      expect(SessionReport.fromJson(json).suggestion?.code, isNot('range'));
    });
  });

  test('left-out movements are counted with their reason', () {
    final SessionReport report =
        _report(_sessions['dropouts']!.$1, _sessions['dropouts']!.$2);
    expect(report.repetitions, hasLength(4));
    expect(report.sections.last.evidence['tracking_gap_count'], 1);
    expect(report.plainText, contains('Motion Coach lost track of you'));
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
      expect(report.plainText.contains('in this demonstration are estimates'),
          !measured,
          reason: id);
      expect(
        report.provenanceLabel,
        measured
            ? 'Motion Coach compared your movements with a video demonstration '
                'of the exercise'
            : 'Motion Coach compared your movements with the demonstration of '
                'this exercise',
        reason: id,
      );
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
    expect(
        sequence(<double>[76, 68, 70, 74]), contains('stayed about the same'));
  });

  test('a lean in some repetitions is not denied', () {
    String form(int leaning) => _report(
          armRaises(<ArmRep>[
            for (int index = 0; index < 5; index += 1)
              ArmRep(sideLean: index < leaning ? 24 : 0, seconds: 6.6),
          ]),
          armRaise,
        ).plainText;
    expect(form(0), contains("didn't lean noticeably"));
    expect(form(2), isNot(contains("didn't lean")));
    expect(form(3), contains(RegExp(r'you leaned about \d+ degrees to')));
  });

  test('different results are described differently', () {
    final Set<String> texts = <String>{
      for (final (List<PoseFrame>, String) session in _sessions.values)
        _report(session.$1, session.$2).plainText,
    };
    expect(texts.length, greaterThan(_sessions.length - 3));
  });

  test('the range is put into words', () {
    expect(
      <int, String>{
        for (final int percent in <int>[
          39, 40, 59, 60, 69, 70, 79, 80, 89, 90, 109, 110, 149, 150, //
        ])
          percent: shareInWords(percent),
      },
      <int, String>{
        39: 'less than half as far as in the demonstration',
        40: 'about half as far as in the demonstration',
        59: 'about half as far as in the demonstration',
        60: 'about two thirds as far as in the demonstration',
        69: 'about two thirds as far as in the demonstration',
        70: 'about three quarters as far as in the demonstration',
        79: 'about three quarters as far as in the demonstration',
        80: 'almost as far as in the demonstration',
        89: 'almost as far as in the demonstration',
        90: 'about as far as in the demonstration',
        109: 'about as far as in the demonstration',
        110: 'a little farther than in the demonstration',
        149: 'a little farther than in the demonstration',
        150: 'much farther than in the demonstration',
      },
    );
    expect(
      rangeSentence(armRaise, percent: 51),
      'You raised your arms about half as far as in the demonstration.',
    );
  });

  test('range and pace fit into one sentence', () {
    String result(int percent, double seconds, [String id = armRaise]) =>
        resultSentence(id, percent: percent, seconds: seconds, guideSeconds: 5);
    expect(
      result(97, 5),
      'You raised your arms about as far as in the demonstration, '
      'and your pace was about the same.',
    );
    expect(
      result(51, 3, 'standing_hip_flexion'),
      'You lifted your knees about half as far as in the demonstration, and '
      'you moved faster.',
    );
    expect(result(120, 8), endsWith(', and you moved more slowly.'));
  });

  test('both halves of a movement have names that stand alone', () {
    for (final String id in exerciseRegistry.keys) {
      final ExerciseWording wording = wordingFor(id);
      for (final String label in <String>[
        wording.outwardLabel,
        wording.backLabel,
      ]) {
        expect(label, matches(r'^[A-Z][a-z]+ing '), reason: id);
        expect(label, isNot(matches(r'\b(them|it)\b')), reason: id);
      }
    }
  });

  test('the pace is compared in one sentence', () {
    String pace(double seconds) =>
        paceSentence(seconds: seconds, guideSeconds: 5);
    expect(pace(3.9), 'You moved faster than the demonstration.');
    const String similar =
        'You moved at about the same pace as the demonstration.';
    expect(pace(4), similar);
    expect(pace(6.25), similar);
    expect(pace(6.3), 'You moved more slowly than the demonstration.');
  });

  test('one, two, and many repetitions have their own sentences', () {
    SessionReport of(int count) =>
        _report(armRaises(_good.take(count).toList()), armRaise);
    String timing(SessionReport report) => report.sections
        .firstWhere((ReportSection s) => s.kind == ReportSectionKind.timing)
        .text;

    final SessionReport one = of(1);
    expect(one.overview.text, matches(r'^You completed 1 repetition in \d+ '));
    expect(
      one.confidenceReason,
      'Only 1 repetition was available for this comparison, so the results may '
      'not reflect your usual movement.',
    );
    expect(
      timing(one),
      contains('. Your repetition took about 4.6 seconds, compared with '),
    );

    final SessionReport two = of(2);
    expect(two.overview.text, matches(r'^You completed 2 arm raises in \d+ '));
    expect(
      two.confidenceReason,
      'Only 2 repetitions were available for this comparison, so the results '
      'may not reflect your usual movement.',
    );
    expect(
      timing(two),
      contains('. A typical repetition took about 4.6 seconds, compared with '),
    );
    expect(two.plainText, isNot(contains('throughout')));

    final SessionReport many = of(5);
    expect(
      many.confidenceReason,
      'The camera could see you clearly throughout.',
    );
    expect(
      many.plainText,
      contains('Your range of motion stayed about the same throughout.'),
    );

    // Nothing was counted.
    final SessionReport none =
        _report(_sessions['too small']!.$1, _sessions['too small']!.$2);
    expect(
      none.headline,
      "Motion Coach couldn't count any completed repetitions",
    );
    expect(
      none.overview.text,
      'The camera could see you, but the movements were too small to count '
      'reliably.',
    );
  });

  test('a fading session says so before its numbers', () {
    final ReportSection sequence = _report(armRaises(_mediocre), armRaise)
        .sections
        .firstWhere((ReportSection s) => s.kind == ReportSectionKind.sequence);
    expect(sequence.title, 'Consistency');
    final Map<String, num> values = sequence.evidence;
    expect(
      sequence.text,
      'Your range of motion became smaller toward the end. It averaged '
      '${values['first_percent']}% of the demonstrated range in the first 2 '
      'repetitions and ${values['last_percent']}% in the last 2.',
    );
  });

  test('the sides are compared with each other in words', () {
    String of(num left, num right, [String id = armRaise]) =>
        sidesSentence(id, leftDeg: left, rightDeg: right);
    expect(of(80, 80), 'Both arms moved through a similar range.');
    expect(
      of(60, 78),
      'There was no clear difference between your left and right arms.',
    );
    expect(
      of(90, 60),
      'In this session, your right arm moved about two thirds as far as your '
      'left arm.',
    );
    expect(of(40, 80), contains('your left arm moved about half as far as'));
    expect(of(20, 80), contains('moved less than half as far as your right'));

    const String lean = 'seated_lateral_trunk_lean';
    expect(
      of(20, 20, lean),
      'You moved about as far to the left as to the right.',
    );
    expect(
      of(10, 20, lean),
      'In this session, you moved about half as far to the left as to the '
      'right.',
    );
    expect(
      of(20, 16, lean),
      'There was no clear difference between your left and right sides.',
    );
  });

  test('a repetition with one side says which one stayed still', () {
    expect(
      oneSideNote('right', limb: 'arm'),
      "This repetition was counted based on your right arm's movement. Your left "
      'arm remained near its starting position.',
    );
  });

  test('a repetition without a comparison is stored apart', () {
    final SessionReport whole = _report(armRaises(_good), armRaise);
    final Map<String, Object?> stored = whole.toJson();
    expect(stored, isNot(contains('uncompared')));
    final SessionReport report = SessionReport.fromJson(<String, Object?>{
      ...stored,
      'uncompared': <Object?>[
        const UncomparedRepetition(
          index: 6,
          side: 'both',
          part: 'both hands',
        ).toJson(),
      ],
    });
    // Earlier versions read these keys as before and ignore the new one.
    expect(report.repetitions, hasLength(whole.repetitions.length));
    expect(report.score, whole.score);
    expect(
      SessionReport.fromJson(report.toJson()).uncompared.single.note,
      "This repetition was counted, but the camera couldn't see both hands "
      'clearly enough to measure it.',
    );
  });

  group('a report of an earlier version', () {
    test('is read in the words of this one', () {
      for (final (String stored, String shown) in const <(String, String)>[
        (
          'Smaller range than the reference.',
          'Smaller range than in the demonstration.'
        ),
        (
          'Slightly smaller range than the reference.',
          'Slightly smaller range than in the demonstration.'
        ),
        (
          'Range and pace similar to the reference.',
          'Range and pace similar to the demonstration.'
        ),
        ('Faster than the reference.', 'Faster than the demonstration.'),
        ('Faster than the guide.', 'Faster than the demonstration.'),
        (
          'You raised your arms almost as far as the person in the '
              'demonstration.',
          'You raised your arms almost as far as in the demonstration.'
        ),
        (
          'Elbows more bent than in the reference.',
          'Elbows more bent than in the demonstration.'
        ),
        (
          'The knee of the lifted leg was bent.',
          'The knee of the lifted leg was bent.'
        ),
      ]) {
        expect(
          ReportRepetition.fromJson(<String, Object?>{
            'index': 1,
            'start_ms': 0,
            'peak_ms': 1,
            'end_ms': 2,
            'side': 'both',
            'range_ratio': 1,
            'left_deg': null,
            'right_deg': null,
            'duration_s': 2,
            'tempo_ratio': 1,
            'note': stored,
            'is_best': false,
            'needs_attention': false,
          }).note,
          shown,
        );
      }
      final ReportSection section = ReportSection.fromJson(<String, Object?>{
        'kind': 'form',
        'title': 'First to last repetition',
        'text': 'Your elbow position was similar to that in the reference '
            'video, and your upper body did not lean noticeably to either '
            'side. Your left elbow was about 30 degrees more bent than in the '
            'reference movement in every repetition. In this session, your '
            'range of motion decreased from an average of 90% of the reference '
            'in the first 2 repetitions to 60% in the last 2.',
        'evidence': <String, Object?>{},
      }, exerciseId: armRaise);
      expect(section.title, 'Consistency');
      expect(
        section.text,
        'Your elbow position was similar to the demonstration, and your upper '
        'body did not lean noticeably to either side. Your left elbow was about '
        '30 degrees more bent than in the demonstration in every repetition. In '
        'this session, your range of motion decreased from an average of 90% of '
        'the demonstrated range in the first 2 repetitions to 60% in the last '
        '2.',
      );
    });

    test('leaves the words of this one as they are', () {
      for (final MapEntry<String, (List<PoseFrame>, String)> entry
          in _sessions.entries) {
        final SessionReport report = _report(entry.value.$1, entry.value.$2);
        final SessionReport read = SessionReport.fromJson(report.toJson());
        expect(read.plainText, report.plainText, reason: entry.key);
        expect(
          read.repetitions.map((ReportRepetition rep) => rep.note),
          report.repetitions.map((ReportRepetition rep) => rep.note),
          reason: entry.key,
        );
      }
    });

    test('says how to be seen as this one does', () {
      String limits(String exerciseId, String stored) {
        final Map<String, Object?> json = _report(
          _sessions['too small']!.$1,
          _sessions['too small']!.$2,
        ).toJson()
          ..['exercise_id'] = exerciseId
          ..['sections'] = <Object?>[
            <String, Object?>{
              'kind': 'limits',
              'title': "What the camera couldn't measure",
              'text': stored,
              'evidence': <String, Object?>{},
            },
          ];
        return SessionReport.fromJson(json).sections.single.text;
      }

      expect(
        limits(
          armRaise,
          'Motion Coach lost track of you, which can happen when someone else '
          "is in view. Make sure you're the only person the camera can see.",
        ),
        'Motion Coach lost track of you, which can happen when someone else '
        'is in view. If someone is helping you, ask them to stand beside you. '
        'Otherwise, try to be the only person the camera can see.',
      );
      expect(
        limits(
          armRaise,
          'If you were doing arm raises, watch the demonstration again and '
          'check that your whole body is in view before you start.',
        ),
        'If you were doing arm raises, make sure your whole body is in view '
        'before you start. You can also watch the demonstration again.',
      );
      expect(
        limits(armRaise, 'Treat these results as approximate.'),
        'These results are approximate.',
      );
      const String wholeLegs =
          'Keep your hips, knees, and feet in view the whole time. It may help '
          'to move the phone farther away, set it at about chest height, and '
          'have light in front of you.';
      const String after = ' These results are approximate.';
      for (final String id in exerciseRegistry.keys) {
        expect(limits(id, '$wholeLegs$after'), '${cameraTipFor(id)}$after');
        expect(limits(id, cameraTipFor(id)), cameraTipFor(id));
      }
      expect(limits('an exercise of a later version', wholeLegs), wholeLegs);
    });

    test('names the parts that the camera needs, and where the phone goes', () {
      expect(
        cameraTipFor('seated_upper_body_turn'),
        'Keep your head, shoulders, and hips in view the whole time. It may '
        'help to move the phone farther away, set it at about chest height, '
        'and have light in front of you.',
      );
      expect(
        cameraTipFor('seated_heel_raise'),
        'Keep your head, knees, and both feet in view the whole time. It may '
        'help to keep the phone low, near the floor, and to have light in '
        'front of you.',
      );
    });

    test('keeps what was measured apart from what to try', () {
      ReportFocus read(String suggestion) => ReportFocus.fromJson(
            <String, Object?>{
              'code': 'pace',
              'title': 'Pace',
              'suggestion': suggestion,
              'evidence': <String, Object?>{},
            },
          );
      final ReportFocus pace = read(
        'A typical repetition took about 2.7 seconds, faster than the 5.3 '
        'seconds in the reference video. Try raising and lowering your arms '
        'at a slower, steadier pace.',
      );
      expect(
        pace.tip,
        'Try raising and lowering your arms at a slower, steadier pace.',
      );
      expect(pace.observation, startsWith('A typical repetition took'));
      expect(pace.observation, endsWith('seconds in the demonstration.'));
    });

    test('has its summary sentences in the words of this one', () {
      expect(
        <String>[
          'Movement size stayed close to the reference.',
          'Your range of motion was close to the reference movement.',
        ].map(presentSummaryText).toSet(),
        <String>{strengthTexts['range']!},
      );
      expect(
        presentSummaryText(
          'If comfortable, try a slightly larger range of motion.',
        ),
        focusTexts['range'],
      );
      expect(
        presentSummaryText(
          'If it feels comfortable, try moving a little farther.',
        ),
        focusTexts['range'],
      );
      expect(
        presentSummaryText(
          'Some exercises could not be measured. Keep your whole body in view '
          'of the camera.',
        ),
        focusVisibility,
      );
      for (final String sentence in <String>[
        ...strengthTexts.values,
        ...focusTexts.values,
        'A sentence of a later version.',
      ]) {
        expect(presentSummaryText(sentence), sentence);
      }
    });
  });
}
