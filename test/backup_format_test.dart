import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/services/backup_format.dart';
import 'package:parkiwell/services/severity.dart';

const _log = {
  'id': 'log-1',
  'time': '08:00, 1 March 2026',
  'symptom': 'Tremor: left hand',
  'severity': 'Very Mild',
};
const _medication = {
  'id': 'med-1',
  'name': 'Levodopa',
  'details': '100 mg',
  'days': 'Everyday',
};
const _dose = {
  'id': 'dose-1',
  'schedule_id': 'med-1',
  'medication_name': 'Levodopa',
  'scheduled_at': '2026-07-20T12:00:00.000Z',
  'taken_at': '2026-07-20T12:05:00.000Z',
  'status': 'taken',
  'client_updated_at': '2026-07-20T12:05:01.000Z',
};
const _session = {
  'id': 'session-1',
  'type': 'physical',
  'video_id': 'AZV3_NfcpVs',
  'title': "Sit 'n' Fit Workout",
  'completed_at': '2026-06-20T09:00:00.000',
};
const _motion = {
  'id': 'motion-1',
  'completed_at': '2026-08-20T09:00:00.000',
  'routine_id': 'arm-raise',
  'routine_name': 'Arm raise',
  'engine_version': '1',
  'overall_score': 80,
  'assessed_steps': 1,
  'total_steps': 1,
  'strengths': <Object?>[],
  'focus_areas': <Object?>[],
  'steps': <Object?>[],
};
const _profile = {
  'name': 'Janet Rivera',
  'email': 'janet@example.com',
  'age': 71,
  'image': 'images/711128.png',
  'post_num': 2,
  'exer_num': 1,
  'first_time': false,
};

/// The file that the app wrote in the given month of 2026.
Map<String, Object?> _fileOf(int month, {bool isDecember = false}) => {
  'backup_version': 1,
  'exported_at': '2026-${month.toString().padLeft(2, '0')}-28T10:00:00.000',
  'sync': {'last_sync_at': null, 'last_sync_status': 'Not synced yet'},
  'snapshot': {
    'version': 1,
    'cached_at': '2026-02-20T10:00:00.000',
    'profile': {..._profile, if (month < 8) 'page': 2},
    if (month >= 3 && month < 6)
      'recovery_progress': {
        'completed_exercise_video_ids': ['AZV3_NfcpVs'],
        'completed_speech_video_ids': ['0ndTdBnVwFY'],
      },
    if (month >= 6)
      'recovery_progress': {
        'weekly_speech_goal': 3,
        'weekly_physical_goal': 5,
        'sessions': [_session],
      },
    'logs': [_log],
    'schedules': [
      {..._medication, if (month >= 8) 'times': '08:00,13:00'},
    ],
    if (month >= 7) 'medication_events': [_dose],
    if (month < 8) ...{
      'community_posts': [
        {'id': 'post-1', 'content': 'Hello'},
      ],
      'community_comments': {'post-1': <Object?>[]},
      'joined_groups': ['Walking'],
    },
  },
  if (month >= 8) 'motion_sessions': [_motion],
  if (isDecember) 'custom_symptoms': ['Hand cramps'],
};

/// A current file. [change] edits it before it becomes text.
String _current([void Function(Map<String, dynamic> file)? change]) {
  final file =
      jsonDecode(
            jsonEncode({
              ..._fileOf(12, isDecember: true),
              'format': backupFormatName,
              'backup_version': 2,
              'account_id': null,
              'history_complete': true,
              'record_counts': {
                'symptoms': 1,
                'medications': 1,
                'doses': 1,
                'practice': 1,
                'motion': 1,
              },
              'custom_symptoms_removed': ['Old name'],
            }),
          )
          as Map<String, dynamic>;
  change?.call(file);
  return jsonEncode(file);
}

Matcher _refuses(BackupProblem problem) => throwsA(
  isA<BackupException>().having((e) => e.problem, 'problem', problem),
);

void main() {
  test('a medication keeps the fields that this version does not '
      'read', () {
    final medication = {
      ..._medication,
      'times': '08:00',
      'starts_at': '2026-12-01T08:00:00.000',
      'earlier': [
        {'until': '2026-12-20T00:00:00.000', 'days': 'Everyday', 'times': ''},
      ],
    };
    final file = parseBackup(
      jsonEncode({
        'backup_version': 1,
        'snapshot': {
          'version': 1,
          'profile': _profile,
          'logs': <Object?>[],
          'schedules': [medication],
        },
      }),
    );
    expect(file.of(RecordKind.medications).single, medication);
  });

  test('an endless list of symptom names is cut short', () {
    final file = parseBackup(
      _current(
        (file) => file['custom_symptoms'] = [
          'Hand cramps',
          'hand cramps ',
          'x' * 5000,
          for (var i = 0; i < 40000; i++) 'Name $i',
        ],
      ),
    );
    expect(file.customSymptoms.take(2), ['Hand cramps', 'Name 0']);
    expect(file.customSymptoms, hasLength(300));
  });

  group('a file of an earlier version is read', () {
    for (final (month, doses, practice, motion) in [
      (2, 0, 0, 0),
      (3, 0, 2, 0),
      (6, 0, 1, 0),
      (7, 1, 1, 0),
      (8, 1, 1, 1),
      (12, 1, 1, 1),
    ]) {
      test('month $month of 2026', () {
        final file = parseBackup(
          jsonEncode(_fileOf(month, isDecember: month == 12)),
        );
        expect(file.version, 1);
        expect(file.name, 'Janet Rivera');
        expect(file.age, 71);
        expect(file.of(RecordKind.symptoms).single, _log);
        expect(file.of(RecordKind.medications).single, {
          ..._medication,
          'times': month >= 8 ? '08:00,13:00' : '',
        });
        expect(file.of(RecordKind.doses), hasLength(doses));
        expect(file.of(RecordKind.practice), hasLength(practice));
        expect(file.of(RecordKind.motion), hasLength(motion));
        expect(file.unreadable.values, everyElement(0));
        expect(file.weeklyPhysicalGoal, month >= 6 ? 5 : null);
        expect(file.customSymptoms, month == 12 ? ['Hand cramps'] : isEmpty);
      });
    }

    test('a session without a date gets the date of the export', () {
      final text = jsonEncode(_fileOf(3));
      final sessions = parseBackup(text).of(RecordKind.practice);
      expect(
        sessions.map((session) => session['completed_at']),
        everyElement('2026-03-28T10:00:00.000'),
      );
      expect(sessions.map((session) => session['type']), [
        'physical',
        'speech',
      ]);
      // Reading it again gives the same ids, so a second restore adds nothing.
      expect(
        parseBackup(text).of(RecordKind.practice).map((s) => s['id']),
        sessions.map((session) => session['id']),
      );
    });
  });

  test('a current file keeps every value', () {
    final file = parseBackup(_current((file) => file['account_id'] = 'user-1'));
    expect(file.accountId, 'user-1');
    expect(file.isComplete, isTrue);
    expect(file.of(RecordKind.doses).single, _dose);
    expect(file.of(RecordKind.motion).single, _motion);
    expect(file.removedCustomSymptoms, ['Old name']);
  });

  group('the dates of a schedule', () {
    const dates = {
      'starts_at': '2026-11-01T07:00:00.000',
      'earlier': [
        {
          'until': '2026-12-01T00:00:00.000',
          'days': 'Everyday',
          'times': '07:00',
        },
      ],
      'ends_at': '2026-12-20T09:00:00.000',
    };
    Map<String, dynamic> read(Map<String, Object?> changes) => parseBackup(
      _current(
        (file) => (file['snapshot']['schedules'] as List).single.addAll({
          ...dates,
          ...changes,
        }),
      ),
    ).of(RecordKind.medications).single;

    test('are kept', () {
      final record = read(const {});
      for (final MapEntry(:key, :value) in dates.entries) {
        expect(record[key], value);
      }
    });

    for (final (reason, changes) in [
      ('a start that is no date', {'starts_at': 'soon'}),
      (
        'an earlier schedule without an end',
        {
          'earlier': [
            {'days': 'Everyday', 'times': '07:00'},
          ],
        },
      ),
      (
        'an earlier schedule with a wrong time',
        {
          'earlier': [
            {
              'until': '2026-12-01T00:00:00.000',
              'days': 'Everyday',
              'times': '25:00',
            },
          ],
        },
      ),
      ('a list that is none', {'earlier': 'none'}),
    ]) {
      test('are left out with $reason, and the medication stays', () {
        final record = read(changes);
        expect(record['name'], _medication['name']);
        expect(record.keys, isNot(contains('starts_at')));
        expect(record.keys, isNot(contains('earlier')));
        expect(record['ends_at'], dates['ends_at']);
      });
    }
  });

  group('a file is refused', () {
    test('when it is something else', () {
      expect(() => parseBackup(' \n'), _refuses(BackupProblem.empty));
      for (final text in [
        'a shopping list',
        '[]',
        '7',
        '{"name": "x"}',
        '{"snap',
      ]) {
        expect(
          () => parseBackup(text),
          _refuses(BackupProblem.notABackup),
          reason: text,
        );
      }
      expect(
        () => parseBackupBytes(Uint8List.fromList([0xff, 0xd8, 0xff, 0xe0])),
        _refuses(BackupProblem.notABackup),
      );
      expect(
        () => parseBackup('{"format": "parkiwell-motion-history"}'),
        _refuses(BackupProblem.motionExport),
      );
    });

    test('at every place where it can be cut off', () {
      final text = _current();
      for (var end = 1; end < text.length; end++) {
        expect(
          () => parseBackup(text.substring(0, end)),
          throwsA(isA<BackupException>()),
          reason: 'cut at $end',
        );
      }
      expect(
        () => parseBackup(text.substring(0, text.length ~/ 2)),
        _refuses(BackupProblem.incomplete),
      );
    });

    test('when it is too large', () {
      expect(
        () => parseBackupBytes(Uint8List(maximumBackupBytes + 1)),
        _refuses(BackupProblem.tooLarge),
      );
    });

    test('when it comes from a newer version', () {
      expect(
        () => parseBackup(_current((file) => file['backup_version'] = 3)),
        _refuses(BackupProblem.newerVersion),
      );
      expect(
        () => parseBackup(_current((f) => f['snapshot']['version'] = 2)),
        _refuses(BackupProblem.newerVersion),
      );
    });

    test('when a required part is missing or has another type', () {
      final changes = <String, void Function(Map<String, dynamic>)>{
        'version as text': (f) => f['backup_version'] = '2',
        'version 0': (f) => f['backup_version'] = 0,
        'no snapshot': (f) => f.remove('snapshot'),
        'snapshot list': (f) => f['snapshot'] = <Object?>[],
        'no cache version': (f) => (f['snapshot'] as Map).remove('version'),
        'no profile': (f) => (f['snapshot'] as Map).remove('profile'),
        'no logs': (f) => (f['snapshot'] as Map).remove('logs'),
        'logs as map': (f) => f['snapshot']['logs'] = <String, Object?>{},
        'no doses': (f) => (f['snapshot'] as Map).remove('medication_events'),
        'sessions as text': (f) =>
            f['snapshot']['recovery_progress']['sessions'] = 'x',
        'no motion': (f) => f.remove('motion_sessions'),
        'names as text': (f) => f['custom_symptoms'] = 'x',
        'no counts': (f) => f.remove('record_counts'),
        'fewer records than counted': (f) =>
            f['snapshot']['logs'] = <Object?>[],
      };
      changes.forEach((name, change) {
        expect(
          () => parseBackup(_current(change)),
          _refuses(BackupProblem.damaged),
          reason: name,
        );
      });
    });

    test('when it has no records, or none that can be read', () {
      void clear(Map<String, dynamic> file, Object? record) {
        final records = [?record];
        file['snapshot']['logs'] = records;
        file['snapshot']['schedules'] = <Object?>[];
        file['snapshot']['medication_events'] = <Object?>[];
        file['snapshot']['recovery_progress']['sessions'] = <Object?>[];
        file['motion_sessions'] = <Object?>[];
        file['custom_symptoms'] = <Object?>[];
        file['record_counts'] = {
          'symptoms': records.length,
          'medications': 0,
          'doses': 0,
          'practice': 0,
          'motion': 0,
        };
      }

      expect(
        () => parseBackup(_current((file) => clear(file, null))),
        _refuses(BackupProblem.noRecords),
      );
      expect(
        () => parseBackup(_current((file) => clear(file, 5))),
        _refuses(BackupProblem.damaged),
      );
    });

    test('with a sentence for each reason', () {
      for (final problem in BackupProblem.values) {
        expect(problem.message, endsWith('.'));
        expect(problem.message, isNot(contains('JSON')));
      }
    });
  });

  group('a single record is counted as unreadable', () {
    int unreadable(RecordKind kind, Object? value) {
      final file = parseBackup(
        _current((file) {
          final snapshot = file['snapshot'] as Map<String, dynamic>;
          final list =
              switch (kind) {
                    RecordKind.symptoms => snapshot['logs'],
                    RecordKind.medications => snapshot['schedules'],
                    RecordKind.doses => snapshot['medication_events'],
                    RecordKind.practice =>
                      snapshot['recovery_progress']['sessions'],
                    RecordKind.motion => file['motion_sessions'],
                  }
                  as List;
          list.add(value);
          file['record_counts'][kind.name] = 2;
        }),
      );
      expect(file.of(kind).length + file.unreadable[kind]!, 2);
      return file.unreadable[kind]!;
    }

    void check(
      RecordKind kind,
      Map<String, Object?> good,
      Map<String, Object?> bad,
    ) {
      expect(unreadable(kind, {...good, 'id': 'other'}), 0);
      expect(unreadable(kind, 'text'), 1);
      bad.forEach((field, value) {
        expect(
          unreadable(kind, {...good, 'id': 'other', field: value}),
          1,
          reason: '$field = $value',
        );
      });
    }

    test('for a symptom entry', () {
      check(RecordKind.symptoms, _log, {
        'symptom': ' ',
        'time': null,
        'severity': 7,
      });
      expect(
        unreadable(RecordKind.symptoms, {..._log, 'id': 'o', 'severity': '99'}),
        1,
      );
      // Early entries have a number. The app also lists an entry whose time
      // it cannot read, so that stays.
      for (final change in [
        {'severity': '3'},
        {'severity': ''},
        {'severity': 'w' * Severity.maximumLength},
        {'time': 'this morning'},
      ]) {
        expect(
          unreadable(RecordKind.symptoms, {..._log, 'id': 'o', ...change}),
          0,
        );
      }
      expect(
        Severity.maximumLength,
        40,
        reason: 'Older versions read no more.',
      );
      expect(
        unreadable(RecordKind.symptoms, {
          ..._log,
          'id': 'o',
          'severity': 'w' * 41,
        }),
        1,
      );
    });

    test('for a medication', () {
      check(RecordKind.medications, _medication, {
        'name': '',
        'days': null,
        'details': 5,
        'times': '25:00',
      });
    });

    test('for a dose record', () {
      check(RecordKind.doses, _dose, {
        'scheduled_at': 'yesterday',
        'taken_at': '0001-01-01T00:00:00Z',
        'status': 'missed',
      });
      // The medication of the file gives a missing name.
      expect(
        unreadable(RecordKind.doses, {
          ..._dose,
          'id': 'o',
          'medication_name': '',
        }),
        0,
      );
      // A deleted medication leaves its dose records.
      expect(
        unreadable(RecordKind.doses, {
          ..._dose,
          'id': 'o',
          'schedule_id': 'gone',
        }),
        0,
      );
    });

    test('for a practice session', () {
      check(RecordKind.practice, _session, {
        'type': 'dance',
        'video_id': '../../etc',
        'completed_at': null,
      });
      expect(
        unreadable(RecordKind.practice, {
          ..._session,
          'id': 'o',
          'video_id': 'motion:full_body',
        }),
        0,
      );
    });

    test('for a Motion Coach result', () {
      check(RecordKind.motion, _motion, {
        'overall_score': 140,
        'assessed_steps': -1,
        'completed_at': 5,
        'steps': [1],
      });
    });
  });

  test('ids are unique, and a missing or unusable one is replaced', () {
    final text = _current((file) {
      file['snapshot']['logs'] = [
        _log,
        {..._log, 'symptom': 'Copy'},
        {..._log, 'id': ''},
        {..._log, 'id': 'x' * 65, 'symptom': 'Long id'},
      ];
      file['record_counts']['symptoms'] = 4;
    });
    final logs = parseBackup(text).of(RecordKind.symptoms);
    expect(logs, hasLength(3));
    expect(logs.map((log) => log['id']).toSet(), hasLength(3));
    expect(logs.first['symptom'], 'Tremor: left hand');
    expect(
      logs.map((log) => (log['id'] as String).length),
      everyElement(lessThan(65)),
    );
  });

  test('the newer one of two versions of a dose is used', () {
    final text = _current((file) {
      file['snapshot']['medication_events'] = [
        _dose,
        {
          ..._dose,
          'status': 'skipped',
          'taken_at': null,
          'client_updated_at': '2026-07-21T00:00:00.000Z',
        },
      ];
      file['record_counts']['doses'] = 2;
    });
    expect(parseBackup(text).of(RecordKind.doses).single['status'], 'skipped');
  });

  test('fields of the server do not pass', () {
    final text = _current((file) {
      file['snapshot']['medication_events'][0]['user_id'] = 'someone';
    });
    expect(
      parseBackup(text).of(RecordKind.doses).single,
      isNot(contains('user_id')),
    );
  });

  test('a photo path of another device does not pass', () {
    final text = _current((file) {
      file['snapshot']['profile']['image'] = '/var/mobile/photo.jpg';
    });
    expect(parseBackup(text).image, isNull);
  });
}
