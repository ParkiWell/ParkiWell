/// Decides what a restore does with each record of a backup file.
///
/// A restore only adds. It never deletes or replaces anything:
///
/// | Kind | Rule |
/// |---|---|
/// | Symptom entries, medications, dose records, practice sessions, Motion Coach results | Added when this device does not have them. A record that is here stays as it is. |
/// | A medication with the name of one that is here | Left out until the person chooses it. It can be an earlier schedule, or another form of the same drug. |
/// | Custom symptoms | Added to the choices on this device while they have room. A name without room only serves to read older entries. |
/// | Name, age, and email address | Used only where a guest has none. An account keeps its own. |
/// | Weekly goals | Used only while this device has the default goals or none. |
/// | Photo and app settings | Never changed. |
///
/// The backup is usually older than the device, so a record on the device is
/// the better one. The restore page describes these rules, so change both
/// together.
library;

import 'dart:convert';
import 'dart:math' show max;

import 'package:crypto/crypto.dart';
import 'package:uuid/uuid.dart';

import 'backup_format.dart';
import 'custom_symptoms.dart';

/// What happens to the records of one kind.
class RestoreCount {
  const RestoreCount({
    required this.added,
    this.alreadyHere = 0,
    this.unreadable = 0,
    this.tooMany = 0,
    this.deleted = 0,
    this.leftOut = 0,
  });

  final int added;
  final int alreadyHere;

  /// Records without usable values.
  final int unreadable;

  /// The oldest Motion Coach results, for which this device has no room.
  final int tooMany;

  /// Motion Coach results that the person deleted from the account.
  final int deleted;

  /// Medications that the person does not want to add.
  final int leftOut;

  int get inFile =>
      added + alreadyHere + unreadable + tooMany + deleted + leftOut;
}

typedef WeeklyGoals = ({int speech, int physical});

/// What this device has at the moment of the comparison.
class DeviceRecords {
  const DeviceRecords({
    required this.records,
    this.accountId,
    this.idsFrom,
    this.isGuest = true,
    this.hasName = false,
    this.hasAge = false,
    this.hasEmail = false,
    this.weeklyGoals = defaultGoals,
    this.customSymptoms = const [],
    this.motionCapacity = 1000,
    this.isMotionDeleted = _never,
  });

  static bool _never(String id, DateTime completedAt) => false;

  /// The records in the form of [BackupContents.records].
  final Map<RecordKind, List<Map<String, dynamic>>> records;

  /// The id of the account in use, or the local one of a guest.
  final String? accountId;

  /// The account that a guest left. Their records still have its ids.
  final String? idsFrom;
  final bool isGuest;
  final bool hasName;
  final bool hasAge;
  final bool hasEmail;
  final WeeklyGoals weeklyGoals;

  static const WeeklyGoals defaultGoals = (speech: 4, physical: 4);

  /// The goals of someone who skipped setup or signed in without it. Someone
  /// who chose to have no goals has the same ones.
  static const WeeklyGoals noGoals = (speech: 0, physical: 0);
  final List<String> customSymptoms;

  /// The most Motion Coach results that the device keeps.
  final int motionCapacity;

  /// Whether the account removes this result again, because the person deleted
  /// it there.
  final bool Function(String id, DateTime completedAt) isMotionDeleted;
}

class RestorePlan {
  const RestorePlan({
    required this.file,
    required this.isFromOtherAccount,
    required this.added,
    required this.counts,
    required this.name,
    required this.age,
    required this.email,
    required this.usesGoals,
    required this.customSymptoms,
    required this.formerSymptoms,
    required this.newMedications,
    required this.namesHere,
  });

  final BackupContents file;

  /// Every medication of the file that this device does not have. The ones that
  /// the person chose are in [added].
  final List<Map<String, dynamic>> newMedications;

  /// The ids in [newMedications] whose name a medication on this device has.
  final Set<String> namesHere;

  /// The ids in [newMedications] that stay out. Their dose records are still
  /// added, as those of a deleted medication.
  Set<String> get leftOut => {
    for (final record in newMedications)
      if (!added[RecordKind.medications]!.contains(record))
        record['id'] as String,
  };

  /// This plan without the medications in [leftOut], and with all others.
  RestorePlan choose(Set<String> leftOut) {
    final chosen = [
      for (final record in newMedications)
        if (!leftOut.contains(record['id'])) record,
    ];
    final count = counts[RecordKind.medications]!;
    return RestorePlan(
      file: file,
      isFromOtherAccount: isFromOtherAccount,
      added: {...added, RecordKind.medications: chosen},
      counts: {
        ...counts,
        RecordKind.medications: RestoreCount(
          added: chosen.length,
          alreadyHere: count.alreadyHere,
          unreadable: count.unreadable,
          leftOut: newMedications.length - chosen.length,
        ),
      },
      name: name,
      age: age,
      email: email,
      usesGoals: usesGoals,
      customSymptoms: customSymptoms,
      formerSymptoms: formerSymptoms,
      newMedications: newMedications,
      namesHere: namesHere,
    );
  }

  /// True when the file comes from an account other than the one in use. For a
  /// guest that is every account of which no record is here.
  final bool isFromOtherAccount;

  /// The records to add, with the ids they get on this device.
  final Map<RecordKind, List<Map<String, dynamic>>> added;
  final Map<RecordKind, RestoreCount> counts;

  /// The values to use, or null to keep what is here.
  final String? name;
  final int? age;
  final String? email;
  final bool usesGoals;

  /// The names that become choices.
  final List<String> customSymptoms;

  /// Names that older entries use, without offering them as a choice. They are
  /// needed to read those entries.
  final List<String> formerSymptoms;

  int get addedRecords =>
      added.values.fold(0, (total, records) => total + records.length);

  bool get changesAnything =>
      addedRecords > 0 ||
      name != null ||
      age != null ||
      email != null ||
      usesGoals ||
      customSymptoms.isNotEmpty;
}

/// A plan with what the restore needs to make it again, because the records on
/// the device can change until the person confirms.
class RestorePreview {
  const RestorePreview({
    required this.plan,
    required this.isComparedWithAccount,
    this.accountId,
    this.isMotionDeleted = DeviceRecords._never,
  });

  /// The same comparison with another choice of medications.
  RestorePreview choose(Set<String> leftOut) => RestorePreview(
    plan: plan.choose(leftOut),
    isComparedWithAccount: isComparedWithAccount,
    accountId: accountId,
    isMotionDeleted: isMotionDeleted,
  );

  final RestorePlan plan;

  /// False when there is an account that could not be read. True for a guest.
  final bool isComparedWithAccount;
  final String? accountId;
  final bool Function(String id, DateTime completedAt) isMotionDeleted;
}

/// The longest id that the server accepts.
const int _maximumIdLength = 64;

/// The original id, the account that gave it, and the account it was moved to.
final RegExp _movedId = RegExp(r'^(.+)~([0-9a-f]{12})~([0-9a-f]{12})$');

String _accountMark(String account) =>
    sha256.convert(utf8.encode(account)).toString().substring(0, 12);

/// The id in the account [to] of a record that has the id [id] in the account
/// [from]. Without [from], nobody knows which account gave the id.
///
/// The server gives each id to one account and refuses it from another, so a
/// record that moves needs a new one:
///
/// | Where the record is | Its id |
/// |---|---|
/// | The account that gave the id | `<id>` |
/// | Any other account | `<id>~<mark of the first account>~<mark of this one>` |
///
/// The id carries its origin. A record that comes back to its first account
/// therefore has its first id again, whichever way it took, and nothing about
/// the way has to be stored.
///
/// An id that is too long for the marks is replaced by a hash and does not come
/// back. ParkiWell itself only makes ids of 36 characters.
String idInAccount(String id, {required String? from, required String to}) {
  final moved = _movedId.firstMatch(id);
  final origin = moved?[2] ?? _accountMark(from ?? '');
  final target = _accountMark(to);
  final first = moved?[1] ?? id;
  if (origin == target) return first;
  final marks = '~$origin~$target';
  return first.length + marks.length > _maximumIdLength
      ? '${const Uuid().v5(Namespace.url.value, 'parkiwell:$first')}$marks'
      : '$first$marks';
}

/// What makes two medications the same: everything that the person entered, and
/// whether they stopped it. A second copy would double its doses and reminders.
/// The name alone decides nothing, because people take one drug in two forms.
String medicationContent(Map<String, dynamic> record) =>
    '${_content(record, const ['name', 'details', 'days', 'times'])}'
    '\u0000${record['ends_at'] != null}';

/// Compares [file] with [device]. Neither is changed.
///
/// A medication with the name of one that is here is left out, unless
/// [leftOut] says which ones are.
RestorePlan planRestore(
  BackupContents file,
  DeviceRecords device, {
  Set<String>? leftOut,
}) {
  final known = {
    for (final kind in RecordKind.values)
      kind: {for (final record in device.records[kind]!) record['id']},
  };
  final isFromOtherAccount = _isFromOtherAccount(file, device, known);

  // A second restore finds the records of the first, because they get the same
  // ids again.
  String ownId(String id) => isFromOtherAccount
      ? idInAccount(
          id,
          from: file.idsFrom,
          to: device.idsFrom ?? device.accountId!,
        )
      : id;

  final added = <RecordKind, List<Map<String, dynamic>>>{};
  final counts = <RecordKind, RestoreCount>{};
  void add(
    RecordKind kind,
    bool Function(Map<String, dynamic> record) isHere, {
    Map<String, dynamic> Function(Map<String, dynamic> record)? change,
  }) {
    final records = <Map<String, dynamic>>[];
    for (final source in file.of(kind)) {
      final record = {...source, 'id': ownId(source['id'] as String)};
      final own = change == null ? record : change(record);
      if (!known[kind]!.contains(own['id']) && !isHere(own)) records.add(own);
    }
    added[kind] = records;
    counts[kind] = RestoreCount(
      added: records.length,
      alreadyHere: file.of(kind).length - records.length,
      unreadable: file.unreadable[kind]!,
    );
  }

  Set<String> contents(RecordKind kind, List<String> fields) => {
    for (final record in device.records[kind]!) _content(record, fields),
  };

  const symptomFields = ['time', 'symptom', 'severity'];
  final symptoms = contents(RecordKind.symptoms, symptomFields);
  add(
    RecordKind.symptoms,
    (record) => symptoms.contains(_content(record, symptomFields)),
  );

  // The dose records of a medication that is here belong to the copy here.
  final medicationIds = {
    for (final record in device.records[RecordKind.medications]!)
      medicationContent(record): record['id'],
  };
  add(
    RecordKind.medications,
    (record) => medicationIds.containsKey(medicationContent(record)),
  );
  final scheduleIds = {
    for (final record in file.of(RecordKind.medications))
      if (!known[RecordKind.medications]!.contains(
        ownId(record['id'] as String),
      ))
        record['id']: ?medicationIds[medicationContent(record)],
  };

  // Two records of one scheduled dose count once, so the one here is enough.
  String dose(Map<String, dynamic> record) {
    final at = DateTime.tryParse(record['scheduled_at']?.toString() ?? '');
    return '${record['schedule_id']}@${at?.microsecondsSinceEpoch}';
  }

  final doses = {
    for (final record in device.records[RecordKind.doses]!) dose(record),
  };
  final sources = {
    for (final record in file.of(RecordKind.doses))
      ownId(record['id'] as String): record['schedule_id'] as String?,
  };
  add(
    RecordKind.doses,
    (record) => doses.contains(dose(record)),
    change: (record) {
      final source = sources[record['id']];
      return {
        ...record,
        'schedule_id': source == null
            ? null
            : scheduleIds[source] ?? ownId(source),
      };
    },
  );

  const practiceFields = ['type', 'video_id'];
  String practice(Map<String, dynamic> record) {
    final at = DateTime.tryParse(record['completed_at']?.toString() ?? '');
    return '${_content(record, practiceFields)}@${at?.microsecondsSinceEpoch}';
  }

  final practiced = {
    for (final record in device.records[RecordKind.practice]!) practice(record),
  };
  add(RecordKind.practice, (record) => practiced.contains(practice(record)));

  // Someone who restored as a guest and has an account now gets other new ids
  // from the same file.
  String result(Map<String, dynamic> record) {
    final at = DateTime.tryParse(record['completed_at']?.toString() ?? '');
    return '${record['routine_id']}@${at?.microsecondsSinceEpoch}';
  }

  final results = {
    for (final record in device.records[RecordKind.motion]!) result(record),
  };
  add(RecordKind.motion, (record) => results.contains(result(record)));
  _limitMotion(added, counts, device);

  final names = {for (final name in device.customSymptoms) name.toLowerCase()};
  final newNames = [
    for (final value in file.customSymptoms)
      if (CustomSymptomStore.clean(value) case final name?
          when names.add(name.toLowerCase()))
        name,
  ];
  final room = max(
    0,
    CustomSymptomStore.maximumCount - device.customSymptoms.length,
  );
  String medicationName(Map<String, dynamic> record) =>
      '${record['name']}'.trim().toLowerCase();
  final medicationNames = {
    for (final record in device.records[RecordKind.medications]!)
      medicationName(record),
  };
  final newMedications = added[RecordKind.medications]!;
  final namesHere = {
    for (final record in newMedications)
      if (medicationNames.contains(medicationName(record)))
        record['id'] as String,
  };
  return RestorePlan(
    file: file,
    isFromOtherAccount: isFromOtherAccount,
    added: added,
    counts: counts,
    newMedications: newMedications,
    namesHere: namesHere,
    name: device.isGuest && !device.hasName ? file.name : null,
    age: device.isGuest && !device.hasAge && file.age > 0 ? file.age : null,
    // The address of an account means nothing without that account.
    email: device.isGuest && !device.hasEmail && file.accountId == null
        ? file.email
        : null,
    usesGoals:
        (device.weeklyGoals == DeviceRecords.defaultGoals ||
            device.weeklyGoals == DeviceRecords.noGoals) &&
        file.weeklySpeechGoal != null &&
        file.weeklyPhysicalGoal != null &&
        (file.weeklySpeechGoal != device.weeklyGoals.speech ||
            file.weeklyPhysicalGoal != device.weeklyGoals.physical),
    customSymptoms: [...newNames.take(room)],
    formerSymptoms: [...newNames.skip(room), ...file.removedCustomSymptoms],
  ).choose(leftOut ?? namesHere);
}

String _content(Map<String, dynamic> record, List<String> fields) => [
  for (final field in fields) '${record[field] ?? ''}'.trim(),
].join('\u0000');

/// Leaves out the results that the account would delete again, and the oldest
/// ones that do not fit. A result on this device never makes room for another.
void _limitMotion(
  Map<RecordKind, List<Map<String, dynamic>>> added,
  Map<RecordKind, RestoreCount> counts,
  DeviceRecords device,
) {
  final count = counts[RecordKind.motion]!;
  DateTime at(Map<String, dynamic> record) =>
      DateTime.parse(record['completed_at'] as String);
  final wanted = [
    for (final record in added[RecordKind.motion]!)
      if (!device.isMotionDeleted(record['id'] as String, at(record))) record,
  ]..sort((a, b) => at(b).compareTo(at(a)));
  final room =
      device.motionCapacity - device.records[RecordKind.motion]!.length;
  final kept = wanted.take(room < 0 ? 0 : room).toList();
  added[RecordKind.motion] = kept;
  counts[RecordKind.motion] = RestoreCount(
    added: kept.length,
    alreadyHere: count.alreadyHere,
    unreadable: count.unreadable,
    tooMany: wanted.length - kept.length,
    deleted: count.added - wanted.length,
  );
}

/// Whether the ids of [file] belong to another account.
///
/// A record with the same id on this device proves that they do not, also when
/// the account or its email address has changed since the export.
bool _isFromOtherAccount(
  BackupContents file,
  DeviceRecords device,
  Map<RecordKind, Set<Object?>> known,
) {
  if (device.accountId == null) return false;
  for (final kind in RecordKind.values) {
    if (file.of(kind).any((record) => known[kind]!.contains(record['id']))) {
      return false;
    }
  }
  // A guest's file may keep its ids. A file of version 1 does not say which
  // account its ids belong to, so a member gets new ones.
  final from = file.idsFrom;
  return device.isGuest
      ? from != null && from != device.idsFrom
      : from != device.accountId;
}
