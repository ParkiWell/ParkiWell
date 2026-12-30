import 'package:flutter_test/flutter_test.dart';
import 'package:parkiwell/services/backup_format.dart';
import 'package:parkiwell/services/restore_plan.dart';

typedef _Records = Map<RecordKind, List<Map<String, dynamic>>>;

_Records _records({
  List<Map<String, dynamic>> symptoms = const [],
  List<Map<String, dynamic>> medications = const [],
  List<Map<String, dynamic>> doses = const [],
  List<Map<String, dynamic>> practice = const [],
  List<Map<String, dynamic>> motion = const [],
}) => {
  RecordKind.symptoms: symptoms,
  RecordKind.medications: medications,
  RecordKind.doses: doses,
  RecordKind.practice: practice,
  RecordKind.motion: motion,
};

BackupContents _file(
  _Records records, {
  String? accountId,
  String? email,
  List<String> customSymptoms = const [],
}) => BackupContents(
  version: 2,
  exportedAt: DateTime(2026, 12, 1),
  accountId: accountId,
  name: 'Janet',
  email: email,
  age: 71,
  image: null,
  weeklySpeechGoal: 3,
  weeklyPhysicalGoal: 5,
  isComplete: true,
  records: records,
  unreadable: {for (final kind in RecordKind.values) kind: 0},
  customSymptoms: customSymptoms,
  removedCustomSymptoms: const [],
);

Map<String, dynamic> _log(String id, [String symptom = 'Tremor']) => {
  'id': id,
  'time': '08:00, 1 March 2026',
  'symptom': symptom,
  'severity': 'Mild',
};
Map<String, dynamic> _med(String id, [String name = 'Levodopa']) => {
  'id': id,
  'name': name,
  'details': '',
  'days': 'Everyday',
  'times': '08:00',
};
Map<String, dynamic> _dose(String id, String medication, [int day = 1]) => {
  'id': id,
  'schedule_id': medication,
  'medication_name': 'Levodopa',
  'scheduled_at': DateTime.utc(2026, 7, day, 8).toIso8601String(),
  'taken_at': null,
  'status': 'skipped',
};
Map<String, dynamic> _motion(String id, int day) => {
  'id': id,
  'completed_at': DateTime(2026, 8, day).toIso8601String(),
};

List<Object?> _ids(RestorePlan plan, RecordKind kind) => [
  for (final record in plan.added[kind]!) record['id'],
];

void main() {
  test('adds what is missing and keeps what is here', () {
    final plan = planRestore(
      _file(_records(symptoms: [_log('a', 'Old text'), _log('b', 'Sleep')])),
      DeviceRecords(records: _records(symptoms: [_log('a', 'New text')])),
    );
    expect(_ids(plan, RecordKind.symptoms), ['b']);
    expect(plan.counts[RecordKind.symptoms]!.alreadyHere, 1);
  });

  test('does not add a second copy of the same content', () {
    final plan = planRestore(
      _file(
        _records(
          symptoms: [_log('file')],
          medications: [_med('file-med'), _med('new-med', 'Amantadine')],
          doses: [_dose('d1', 'file-med', 1), _dose('d2', 'file-med', 2)],
        ),
      ),
      DeviceRecords(
        records: _records(
          symptoms: [_log('here')],
          medications: [_med('here-med')],
          doses: [_dose('d9', 'here-med', 1)],
        ),
      ),
    );
    expect(_ids(plan, RecordKind.symptoms), isEmpty);
    expect(_ids(plan, RecordKind.medications), ['new-med']);
    // The dose belongs to the medication that is here, and the dose of the
    // first day has a record already.
    expect(plan.added[RecordKind.doses]!.single, {
      ..._dose('d2', 'here-med', 2),
    });
  });

  group('a medication with the name of one that is here', () {
    final here = _records(
      medications: [
        {..._med('new'), 'times': '08:00,12:00', 'details': '1 tablet'},
      ],
    );
    final file = _file(
      _records(
        medications: [_med('old'), _med('other', 'Amantadine')],
        doses: [_dose('d1', 'old')],
      ),
    );

    test('stays out, and its dose records are added', () {
      final plan = planRestore(file, DeviceRecords(records: here));
      expect(_ids(plan, RecordKind.medications), ['other']);
      expect(_ids(plan, RecordKind.doses), ['d1']);
      expect(plan.namesHere, {'old'});
      expect(plan.leftOut, {'old'});
      expect(plan.counts[RecordKind.medications]!.leftOut, 1);
      expect(plan.counts[RecordKind.medications]!.inFile, 2);
    });

    test('is added when the person chooses it', () {
      final plan = planRestore(
        file,
        DeviceRecords(records: here),
      ).choose({'other'});
      expect(_ids(plan, RecordKind.medications), ['old']);
      expect(
        _ids(
          planRestore(
            file,
            DeviceRecords(records: here),
            leftOut: plan.leftOut,
          ),
          RecordKind.medications,
        ),
        ['old'],
      );
    });

    test('is not merged with a medication that was stopped', () {
      final stopped = {..._med('here'), 'ends_at': '2026-11-01T00:00:00.000'};
      final plan = planRestore(
        _file(_records(medications: [_med('old')])),
        DeviceRecords(records: _records(medications: [stopped])),
      );
      expect(plan.leftOut, {'old'});
      expect(plan.counts[RecordKind.medications]!.alreadyHere, 0);
    });
  });

  test('a profile and goals fill gaps only', () {
    final file = _file(_records(symptoms: [_log('a')]), email: 'j@example.com');
    final empty = planRestore(file, DeviceRecords(records: _records()));
    expect(empty.name, 'Janet');
    expect(empty.age, 71);
    expect(empty.email, 'j@example.com');
    expect(empty.usesGoals, isTrue);

    final filled = planRestore(
      file,
      DeviceRecords(
        records: _records(symptoms: [_log('a')]),
        hasName: true,
        hasAge: true,
        hasEmail: true,
        weeklyGoals: (speech: 2, physical: 2),
      ),
    );
    expect(filled.changesAnything, isFalse);

    // An account keeps its own profile, even an incomplete one.
    final member = planRestore(
      file,
      DeviceRecords(records: _records(), isGuest: false, accountId: 'me'),
    );
    expect(member.name, isNull);
    expect(member.email, isNull);

    // The address of an account is no contact detail of a guest.
    final fromAccount = planRestore(
      _file(
        _records(symptoms: [_log('a')]),
        accountId: 'x',
        email: 'j@e.com',
      ),
      DeviceRecords(records: _records()),
    );
    expect(fromAccount.email, isNull);
  });

  group('a file from another account', () {
    final records = _records(
      symptoms: [_log('a')],
      medications: [_med('m')],
      doses: [_dose('d', 'm')],
    );
    RestorePlan plan(
      BackupContents file, {
      _Records? device,
      String? accountId = 'me',
    }) => planRestore(
      file,
      DeviceRecords(
        records: device ?? _records(),
        accountId: accountId,
        isGuest: accountId == null,
      ),
    );

    test('gets ids of its own, the same ones each time', () {
      final first = plan(_file(records, accountId: 'other'));
      expect(first.isFromOtherAccount, isTrue);
      expect(_ids(first, RecordKind.symptoms), isNot(['a']));
      expect(
        first.added[RecordKind.doses]!.single['schedule_id'],
        first.added[RecordKind.medications]!.single['id'],
      );
      final second = plan(
        _file(records, accountId: 'other'),
        device: first.added,
      );
      expect(second.addedRecords, 0);
    });

    test('is assumed when the file names no account', () {
      // The address in the file is the contact address of a profile, and says
      // nothing about whose ids these are.
      final file = _file(records, email: 'me@example.com');
      expect(plan(file).isFromOtherAccount, isTrue);
      expect(
        plan(
          file,
          device: _records(symptoms: [_log('a')]),
        ).added[RecordKind.medications]!.single['id'],
        'm',
      );
      expect(plan(file, accountId: null).isFromOtherAccount, isFalse);
    });

    test('is the own one when a record is here already', () {
      // The person changed the address or the account after the export.
      final own = plan(
        _file(records, accountId: 'former'),
        device: _records(symptoms: [_log('a')]),
      );
      expect(own.isFromOtherAccount, isFalse);
      expect(_ids(own, RecordKind.medications), ['m']);
    });

    test('keeps its ids for a guest, who may sign in to it', () {
      final guest = plan(_file(records, accountId: 'other'), accountId: null);
      expect(guest.isFromOtherAccount, isFalse);
      expect(_ids(guest, RecordKind.symptoms), ['a']);
    });
  });

  group('the id of a record that moves', () {
    const id = '7f0b1c9e-0000-4000-8000-000000000001';
    String move(String id, String? from, String to) =>
        idInAccount(id, from: from, to: to);

    test('is the first one again in its first account', () {
      final inB = move(id, 'a', 'b');
      final inC = move(inB, 'b', 'c');
      expect({id, inB, inC}, hasLength(3));
      expect(move(inB, 'b', 'a'), id);
      expect(move(inC, 'c', 'a'), id);
      // The way does not matter.
      expect(inC, move(id, 'a', 'c'));
      expect(move(inB, 'b', 'b'), inB);
      expect(move(id, 'a', 'a'), id);
    });

    test('fits the server and is stable without an origin', () {
      expect(move(id, 'a', 'b').length, lessThanOrEqualTo(64));
      final long = move('x' * 64, 'a', 'b');
      expect(long.length, lessThanOrEqualTo(64));
      expect(long, move('x' * 64, 'a', 'b'));
      expect(move(id, null, 'b'), move(id, null, 'b'));
      expect(move(id, null, 'b'), isNot(id));
    });

    test('lets the file of any of the accounts find it', () {
      // The entry was changed since, so only its id can tell.
      RestorePlan plan(String from, String fileId, String here) => planRestore(
        _file(_records(symptoms: [_log(fileId, 'Old text')]), accountId: from),
        DeviceRecords(
          records: _records(symptoms: [_log(here, 'New text')]),
          accountId: 'b',
          isGuest: false,
        ),
      );
      final inB = move(id, 'a', 'b');
      expect(plan('a', id, inB).addedRecords, 0);
      expect(plan('b', inB, inB).addedRecords, 0);
      expect(plan('c', move(id, 'a', 'c'), inB).addedRecords, 0);
    });

    test('is the one of the account that a guest left', () {
      final plan = planRestore(
        _file(_records(symptoms: [_log(move(id, 'a', 'b'))]), accountId: 'b'),
        DeviceRecords(records: _records(), accountId: 'local', idsFrom: 'a'),
      );
      expect(_ids(plan, RecordKind.symptoms), [id]);
    });
  });

  test('a full Motion Coach history keeps its results', () {
    final plan = planRestore(
      _file(
        _records(
          motion: [_motion('f1', 1), _motion('f3', 3), _motion('f2', 2)],
        ),
      ),
      DeviceRecords(
        records: _records(motion: [_motion('h1', 10), _motion('h2', 11)]),
        motionCapacity: 4,
      ),
    );
    expect(_ids(plan, RecordKind.motion), ['f3', 'f2']);
    expect(plan.counts[RecordKind.motion]!.tooMany, 1);

    final full = planRestore(
      _file(_records(motion: [_motion('f1', 1)])),
      DeviceRecords(
        records: _records(motion: [_motion('h1', 10), _motion('h2', 11)]),
        motionCapacity: 1,
      ),
    );
    expect(full.addedRecords, 0);
    expect(full.counts[RecordKind.motion]!.tooMany, 1);
  });

  test('a result deleted from the account is left out', () {
    final plan = planRestore(
      _file(_records(motion: [_motion('gone', 1), _motion('kept', 2)])),
      DeviceRecords(
        records: _records(),
        isMotionDeleted: (id, _) => id == 'gone',
      ),
    );
    expect(_ids(plan, RecordKind.motion), ['kept']);
    expect(plan.counts[RecordKind.motion]!.deleted, 1);
    expect(plan.counts[RecordKind.motion]!.inFile, 2);
  });

  test('custom symptoms are added once, in any spelling', () {
    final plan = planRestore(
      _file(_records(), customSymptoms: ['hand cramps', 'Dizziness']),
      DeviceRecords(records: _records(), customSymptoms: ['Hand cramps']),
    );
    expect(plan.customSymptoms, ['Dizziness']);
  });

  test('names only the custom symptoms that become choices', () {
    final names = [for (var i = 0; i < 20; i++) 'File $i'];
    final file = _file(_records(), customSymptoms: names);
    RestorePlan restoreWith(List<String> own) => planRestore(
      file,
      DeviceRecords(
        records: _records(),
        hasName: true,
        hasAge: true,
        weeklyGoals: (speech: 2, physical: 2),
        customSymptoms: own,
      ),
    );
    final own = [for (var i = 0; i < 20; i++) 'Own $i'];
    final plan = restoreWith(own);
    expect(plan.customSymptoms, names.take(10));
    expect(plan.formerSymptoms, names.skip(10));
    expect(
      restoreWith([...own, ...plan.customSymptoms]).changesAnything,
      isFalse,
    );
  });

  test('brings the goals back unless the person set their own', () {
    // The file has 3 speech and 5 movement sessions.
    bool usesGoals(int speech, int physical) => planRestore(
      _file(_records()),
      DeviceRecords(
        records: _records(),
        weeklyGoals: (speech: speech, physical: physical),
      ),
    ).usesGoals;
    expect(usesGoals(4, 4), isTrue);
    expect(usesGoals(0, 0), isTrue);
    expect(usesGoals(0, 2), isFalse);
    expect(usesGoals(3, 5), isFalse);
  });

  test('a guest gets new ids for the file of an account', () {
    final file = _file(
      _records(
        symptoms: [_log('a')],
        medications: [_med('m')],
        doses: [_dose('d', 'm')],
        motion: [_motion('r', 1)],
      ),
      accountId: 'someone',
    );
    RestorePlan restoreInto(_Records records) => planRestore(
      file,
      DeviceRecords(records: records, accountId: 'local-id'),
    );
    final plan = restoreInto(_records());
    for (final kind in [
      RecordKind.symptoms,
      RecordKind.medications,
      RecordKind.doses,
      RecordKind.motion,
    ]) {
      expect(_ids(plan, kind).single, isNot(hasLength(1)));
    }
    expect(
      plan.added[RecordKind.doses]!.single['schedule_id'],
      _ids(plan, RecordKind.medications).single,
    );
    expect(restoreInto(plan.added).addedRecords, 0);
    // A guest who kept the records of that account has the same ids.
    final kept = restoreInto(_records(symptoms: [_log('a')]));
    expect(_ids(kept, RecordKind.medications), ['m']);
  });
}
