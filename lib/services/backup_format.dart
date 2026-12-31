/// Reads a backup file and checks it completely before anything uses it.
///
/// This file has no Flutter code and changes nothing. A backup comes from
/// outside the app, so no value in it is trusted before it was checked here.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'dose_changes.dart';
import 'severity.dart';
import 'package:uuid/uuid.dart';

import '../utils/log_timestamp.dart';

/// The version that this app writes. [parseBackup] also reads version 1, which
/// all earlier versions of the app wrote.
const int backupVersion = 2;

const String backupFormatName = 'parkiwell-backup';

/// Ten years of dense records take about 20 MB as a file.
const int maximumBackupBytes = 60 * 1024 * 1024;

const int _maximumRecords = 200000;

/// The server stores no longer id than this.
const int _maximumIdLength = 64;
const int _maximumTextLength = 10000;
const int _maximumNames = 300;

/// The app keeps fewer earlier schedules of a medication than this.
const int _maximumEarlier = 100;

/// Why a file cannot be used, in a sentence for the person who chose it.
enum BackupProblem {
  empty('The file is empty. Choose another backup file.'),
  tooLarge(
    'The file is too large to be a ParkiWell backup. Choose the file you '
    'exported from ParkiWell.',
  ),
  notABackup(
    "This isn't a ParkiWell backup file. Choose the file you exported from "
    'ParkiWell.',
  ),
  motionExport(
    'This file is an export of Motion Coach results only and cannot be '
    'restored. Choose a backup file you exported from ParkiWell.',
  ),
  incomplete(
    'Part of the backup is missing. If you have another copy of the file, '
    'choose that one.',
  ),
  damaged(
    'The backup file is damaged and cannot be read. If you have another copy '
    'of the file, choose that one.',
  ),
  newerVersion(
    'This backup was exported by a newer version of ParkiWell. Update the '
    'app, then try again.',
  ),
  noRecords('The backup file contains no records.');

  const BackupProblem(this.message);

  final String message;
}

class BackupException implements Exception {
  const BackupException(this.problem);

  final BackupProblem problem;

  @override
  String toString() => 'BackupException: ${problem.name}';
}

enum RecordKind { symptoms, medications, doses, practice, motion }

/// The checked contents of a backup file.
///
/// Every record is a map with the fields of the local cache. It has a unique
/// id, and it has only fields that the app knows.
class BackupContents {
  const BackupContents({
    required this.version,
    required this.exportedAt,
    required this.accountId,
    required this.name,
    required this.email,
    required this.age,
    required this.image,
    required this.weeklySpeechGoal,
    required this.weeklyPhysicalGoal,
    required this.isComplete,
    required this.records,
    required this.unreadable,
    required this.customSymptoms,
    required this.removedCustomSymptoms,
    String? leftAccountId,
  }) : _leftAccountId = leftAccountId;

  final int version;
  final DateTime? exportedAt;

  /// The account that was signed in at the export. Version 1 did not say.
  final String? accountId;

  /// The account that a guest had left before the export.
  final String? _leftAccountId;

  /// The account that the ids of the records belong to, or null when the file
  /// does not say.
  String? get idsFrom => accountId ?? _leftAccountId;
  final String? name;
  final String? email;
  final int age;

  /// A picture that comes with the app. A photo exists only on its device.
  final String? image;
  final int? weeklySpeechGoal;
  final int? weeklyPhysicalGoal;

  /// False when the device did not have the full history at the export.
  final bool isComplete;

  final Map<RecordKind, List<Map<String, dynamic>>> records;

  /// How many records of each kind have no usable values.
  final Map<RecordKind, int> unreadable;

  final List<String> customSymptoms;

  /// Names that older entries still use but that are no longer offered.
  final List<String> removedCustomSymptoms;

  List<Map<String, dynamic>> of(RecordKind kind) => records[kind]!;

  /// Counts the Motion Coach results that [canRead] refuses as unreadable.
  BackupContents withReadableMotion(
    bool Function(Map<String, dynamic> record) canRead,
  ) {
    final all = of(RecordKind.motion);
    final readable = all.where(canRead).toList();
    if (readable.length == all.length) return this;
    return BackupContents(
      version: version,
      exportedAt: exportedAt,
      accountId: accountId,
      name: name,
      email: email,
      age: age,
      image: image,
      weeklySpeechGoal: weeklySpeechGoal,
      weeklyPhysicalGoal: weeklyPhysicalGoal,
      isComplete: isComplete,
      records: {...records, RecordKind.motion: readable},
      unreadable: {
        ...unreadable,
        RecordKind.motion:
            unreadable[RecordKind.motion]! + all.length - readable.length,
      },
      customSymptoms: customSymptoms,
      removedCustomSymptoms: removedCustomSymptoms,
      leftAccountId: _leftAccountId,
    );
  }
}

/// Reads the bytes of a chosen file. Throws a [BackupException].
BackupContents parseBackupBytes(Uint8List bytes) {
  if (bytes.length > maximumBackupBytes) {
    throw const BackupException(BackupProblem.tooLarge);
  }
  final String text;
  try {
    text = utf8.decode(bytes);
  } on FormatException {
    throw const BackupException(BackupProblem.notABackup);
  }
  return parseBackup(text);
}

/// Reads the text of a backup file. Throws a [BackupException].
BackupContents parseBackup(String source) {
  // Some editors and mail apps add a byte order mark.
  final text = source.replaceFirst('\uFEFF', '').trim();
  if (text.isEmpty) throw const BackupException(BackupProblem.empty);
  if (text.length > maximumBackupBytes) {
    throw const BackupException(BackupProblem.tooLarge);
  }
  final Object? decoded;
  try {
    decoded = jsonDecode(text);
  } on FormatException catch (error) {
    if (!text.contains('"backup_version"')) {
      throw const BackupException(BackupProblem.notABackup);
    }
    // The end of the text is the first problem in a file that was cut off.
    final isCutOff = (error.offset ?? 0) >= text.length - 1;
    throw BackupException(
      isCutOff ? BackupProblem.incomplete : BackupProblem.damaged,
    );
  }
  if (decoded is! Map<String, dynamic>) {
    throw const BackupException(BackupProblem.notABackup);
  }
  if (decoded['format'] == 'parkiwell-motion-history') {
    throw const BackupException(BackupProblem.motionExport);
  }
  final version = decoded['backup_version'];
  if (version == null) throw const BackupException(BackupProblem.notABackup);
  if (version is! int || version < 1) {
    throw const BackupException(BackupProblem.damaged);
  }
  if (version > backupVersion) {
    throw const BackupException(BackupProblem.newerVersion);
  }
  return _BackupReader(
    version,
    version == 1 ? _migrate(decoded) : decoded,
  ).read();
}

/// Gives a version 1 file the shape of version 2.
///
/// The app wrote version 1 from February to December 2026 and added parts to
/// it on the way: practice in March, weekly goals and dated practice sessions
/// in June, dose records in July, Motion Coach results in August, and custom
/// symptoms in December. A part that did not exist yet is empty here. The
/// community posts of the early files are not records of the person.
Map<String, dynamic> _migrate(Map<String, dynamic> file) {
  final snapshot = file['snapshot'];
  if (snapshot is! Map<String, dynamic>) {
    throw const BackupException(BackupProblem.damaged);
  }
  final progress = snapshot['recovery_progress'] ?? const <String, dynamic>{};
  if (progress is! Map<String, dynamic>) {
    throw const BackupException(BackupProblem.damaged);
  }
  // From March to June 2026 the app kept only which videos were completed. The
  // time of the export is the latest moment at which that can have happened.
  final at = file['exported_at'] ?? snapshot['cached_at'];
  List<Object?> completed(String field, String type) => [
    for (final id in _list(progress[field] ?? const <Object?>[]))
      {'type': type, 'video_id': id, 'completed_at': at},
  ];
  return {
    ...file,
    'snapshot': {
      ...snapshot,
      'recovery_progress': {
        ...progress,
        'sessions':
            progress['sessions'] ??
            [
              ...completed('completed_exercise_video_ids', 'physical'),
              ...completed('completed_speech_video_ids', 'speech'),
            ],
      },
      'medication_events': snapshot['medication_events'] ?? const <Object?>[],
    },
    'motion_sessions': file['motion_sessions'] ?? const <Object?>[],
    'custom_symptoms': file['custom_symptoms'] ?? const <Object?>[],
    'custom_symptoms_removed': const <Object?>[],
  };
}

List<Object?> _list(Object? value) {
  if (value is! List<Object?> || value.length > _maximumRecords) {
    throw const BackupException(BackupProblem.damaged);
  }
  return value;
}

Map<String, dynamic> _map(Object? value) => value is Map<String, dynamic>
    ? value
    : throw const BackupException(BackupProblem.damaged);

class _BackupReader {
  _BackupReader(this.version, this.file);

  final int version;
  final Map<String, dynamic> file;

  BackupContents read() {
    final snapshot = _map(file['snapshot']);
    final cacheVersion = snapshot['version'];
    if (cacheVersion is! int || cacheVersion < 1) {
      throw const BackupException(BackupProblem.damaged);
    }
    if (cacheVersion > 1) {
      throw const BackupException(BackupProblem.newerVersion);
    }
    final profile = _map(snapshot['profile']);
    final progress = _map(snapshot['recovery_progress']);
    final sources = {
      RecordKind.symptoms: _list(snapshot['logs']),
      RecordKind.medications: _list(snapshot['schedules']),
      RecordKind.doses: _list(snapshot['medication_events']),
      RecordKind.practice: _list(progress['sessions']),
      RecordKind.motion: _list(file['motion_sessions']),
    };
    if (version >= 2) {
      final counts = _map(file['record_counts']);
      for (final kind in RecordKind.values) {
        if (counts[kind.name] != sources[kind]!.length) {
          throw const BackupException(BackupProblem.damaged);
        }
      }
    }

    final names = <String, String>{};
    final records = {
      for (final kind in RecordKind.values)
        kind: _unique(kind, [
          for (final value in sources[kind]!) ?_record(kind, value, names),
        ]),
    };
    final customSymptoms = _names(file['custom_symptoms']);
    if (records.values.every((list) => list.isEmpty)) {
      if (sources.values.any((list) => list.isNotEmpty)) {
        throw const BackupException(BackupProblem.damaged);
      }
      if (customSymptoms.isEmpty) {
        throw const BackupException(BackupProblem.noRecords);
      }
    }

    final email = _text(profile['email']);
    final name = _text(profile['name']);
    final image = _text(profile['image']);
    final age = profile['age'];
    return BackupContents(
      version: version,
      exportedAt: _moment(file['exported_at'])?.toLocal(),
      accountId: _id(file['account_id']),
      name: name == '[Name]' || name == 'ParkiWell Member' ? null : name,
      email: email == '[Email]' ? null : email,
      age: age is int && age > 0 && age <= 130 ? age : 0,
      image: image != null && image.startsWith('images/') ? image : null,
      weeklySpeechGoal: _goal(progress['weekly_speech_goal']),
      weeklyPhysicalGoal: _goal(progress['weekly_physical_goal']),
      isComplete: file['history_complete'] != false,
      records: records,
      unreadable: {
        for (final kind in RecordKind.values)
          kind: sources[kind]!.length - records[kind]!.length,
      },
      customSymptoms: customSymptoms,
      removedCustomSymptoms: _names(file['custom_symptoms_removed']),
      leftAccountId: _id(file['left_account_id']),
    );
  }

  /// Keeps one record for each id, and the newest one of a dose.
  static List<Map<String, dynamic>> _unique(
    RecordKind kind,
    List<Map<String, dynamic>> records,
  ) {
    final byId = <String, Map<String, dynamic>>{};
    for (final record in records) {
      final known = byId[record['id']];
      if (known != null) {
        final version = _moment(record['client_updated_at']);
        final other = _moment(known['client_updated_at']);
        if (version == null || other == null || !version.isAfter(other)) {
          continue;
        }
      }
      byId[record['id'] as String] = record;
    }
    return byId.values.toList();
  }

  /// Returns the checked record, or null when it has no usable values.
  /// [medicationNames] collects the name of each medication by its id.
  static Map<String, dynamic>? _record(
    RecordKind kind,
    Object? value,
    Map<String, String> medicationNames,
  ) {
    if (value is! Map<String, dynamic>) return null;
    final fields = switch (kind) {
      RecordKind.symptoms => _symptom(value),
      RecordKind.medications => _medication(value),
      RecordKind.doses => _dose(value, medicationNames),
      RecordKind.practice => _practice(value),
      RecordKind.motion => _motion(value),
    };
    if (fields == null) return null;
    // An id made from the content is the same when the file is restored again.
    final id =
        _id(value['id']) ??
        const Uuid().v5(
          Namespace.url.value,
          'parkiwell:${kind.name}:${jsonEncode(fields)}',
        );
    if (kind == RecordKind.medications) {
      medicationNames[id] = fields['name'] as String;
    }
    return {'id': id, ...fields};
  }

  static Map<String, dynamic>? _symptom(Map<String, dynamic> value) {
    final symptom = _text(value['symptom']);
    final time = _text(value['time']);
    final severity = value['severity'];
    if (symptom == null || time == null) return null;
    if (severity is! String || severity.length > Severity.maximumLength) {
      return null;
    }
    final rating = num.tryParse(severity);
    if (rating != null && (rating < 0 || rating > 10)) return null;
    // The app keeps an entry whose time it cannot read and lists it last.
    final at = parseLogTimestamp(time);
    if (at != null && !_isPlausible(at)) return null;
    return {'time': time, 'symptom': symptom, 'severity': severity};
  }

  static Map<String, dynamic>? _medication(Map<String, dynamic> value) {
    final name = _text(value['name']);
    final details = value['details'] ?? '';
    final days = value['days'];
    // The dose times came in August 2026.
    final times = value['times'] ?? '';
    if (name == null || details is! String || days is! String) return null;
    if (details.length > _maximumTextLength || days.length > 200) return null;
    if (!_areClockTimes(times)) return null;
    if (jsonEncode(value).length > _maximumMedicationLength) return null;
    return {
      // Fields of a later version stay.
      for (final MapEntry(key: field, value: content) in value.entries)
        if (!const {'id', 'starts_at', 'earlier', 'ends_at'}.contains(field))
          field: content,
      'name': name,
      'details': details,
      'days': days,
      'times': times,
      ..._scheduleDates(value),
    };
  }

  /// The most text that one medication may have. The account refuses more.
  static const int _maximumMedicationLength = 9000;

  /// Since when the schedule applies, what it replaced, and when it ended. The
  /// medication is still usable without them, so damaged ones are left out.
  static Map<String, dynamic> _scheduleDates(Map<String, dynamic> value) {
    final earlier = value['earlier'] ?? const <Object?>[];
    final isReadable =
        (value['starts_at'] == null || _moment(value['starts_at']) != null) &&
        earlier is List &&
        earlier.length <= _maximumEarlier &&
        earlier.every(
          (item) =>
              item is Map<String, dynamic> &&
              _moment(item['until']) != null &&
              item['days'] is String &&
              (item['days'] as String).length <= 200 &&
              _areClockTimes(item['times']),
        );
    return {
      // Without one of the two, the app would show doses as not recorded that
      // were never scheduled.
      if (isReadable) ...{
        'starts_at': ?value['starts_at'],
        if (earlier.isNotEmpty) 'earlier': earlier,
      },
      if (_moment(value['ends_at']) != null) 'ends_at': value['ends_at'],
    };
  }

  /// Whether [value] is the text of dose times, such as "08:00,13:30". It is
  /// empty for a medication without set times.
  static bool _areClockTimes(Object? value) =>
      value is String &&
      value.length <= 1000 &&
      (value.trim().isEmpty ||
          value.split(',').every((time) => _isClockTime(time.trim())));

  static bool _isClockTime(String text) {
    final match = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(text);
    return match != null &&
        int.parse(match[1]!) < 24 &&
        int.parse(match[2]!) < 60;
  }

  static Map<String, dynamic>? _dose(
    Map<String, dynamic> value,
    Map<String, String> medicationNames,
  ) {
    // A dose can belong to a medication that was deleted since, so a schedule
    // that is not in the file is no error.
    final scheduleId = _id(value['schedule_id']);
    final name = _text(value['medication_name']) ?? medicationNames[scheduleId];
    final scheduledAt = _moment(value['scheduled_at']);
    final takenAt = _moment(value['taken_at']);
    final status = value['status'];
    if (name == null || scheduledAt == null) return null;
    if (value['taken_at'] != null && takenAt == null) return null;
    if (!const {'scheduled', 'taken', 'skipped'}.contains(status)) return null;
    final version = _moment(value['client_updated_at']);
    return {
      'schedule_id': scheduleId,
      'medication_name': name,
      'scheduled_at': scheduledAt.toUtc().toIso8601String(),
      if (_moment(value[scheduledLocalField]) case final local?)
        scheduledLocalField: local.toIso8601String(),
      'taken_at': takenAt?.toUtc().toIso8601String(),
      'status': status,
      if (version != null)
        'client_updated_at': version.toUtc().toIso8601String(),
    };
  }

  static Map<String, dynamic>? _practice(Map<String, dynamic> value) {
    final type = switch (value['type']) {
      'speech' => 'speech',
      'physical' || 'exercise' || 'physical_exercise' => 'physical',
      _ => null,
    };
    final videoId = value['video_id'];
    final completedAt = _moment(value['completed_at']);
    final title = value['title'] ?? '';
    if (type == null || videoId is! String || completedAt == null) return null;
    if (!RegExp(r'^([A-Za-z0-9_-]{11}|motion:.{1,57})$').hasMatch(videoId)) {
      return null;
    }
    if (title is! String || title.length > _maximumTextLength) return null;
    return {
      'type': type,
      'video_id': videoId,
      'title': title,
      'completed_at': completedAt.toIso8601String(),
    };
  }

  /// Checks the fields that a stored Motion Coach result needs. The record
  /// itself passes unchanged, because its own class reads the details.
  static Map<String, dynamic>? _motion(Map<String, dynamic> value) {
    bool score(Object? number) =>
        number == null || number is num && number >= 0 && number <= 100;
    bool count(Object? number) =>
        number is num && number >= 0 && number <= 100000;
    bool texts(Object? list) =>
        list is List && list.every((item) => item is String);
    final steps = value['steps'];
    final isReadable =
        _moment(value['completed_at']) != null &&
        _text(value['routine_id']) != null &&
        value['routine_name'] is String &&
        value['engine_version'] is String &&
        score(value['overall_score']) &&
        count(value['assessed_steps']) &&
        count(value['total_steps']) &&
        texts(value['strengths']) &&
        texts(value['focus_areas']) &&
        steps is List &&
        steps.every(
          (step) =>
              step is Map<String, dynamic> &&
              step['exercise_id'] is String &&
              step['assessed'] is bool &&
              count(step['completed_repetitions']) &&
              count(step['target_repetitions']) &&
              score(step['overall_score']),
        );
    return isReadable ? ({...value}..remove('id')) : null;
  }

  static String? _id(Object? value) {
    if (value is! String) return null;
    final id = value.trim();
    return id.isEmpty || id.length > _maximumIdLength ? null : id;
  }

  static String? _text(Object? value) =>
      value is! String ||
          value.trim().isEmpty ||
          value.length > _maximumTextLength
      ? null
      : value;

  static DateTime? _moment(Object? value) {
    final moment = value is String ? DateTime.tryParse(value) : null;
    return moment != null && _isPlausible(moment) ? moment : null;
  }

  static bool _isPlausible(DateTime moment) =>
      moment.year >= 1990 && moment.year < 2100;

  static int? _goal(Object? value) =>
      value is int && value >= 0 && value <= 99 ? value : null;

  /// The names of custom symptoms, each once. The app offers 30 of them and
  /// keeps former ones to read older entries, so a longer list than this was
  /// not written by the app.
  static List<String> _names(Object? value) {
    final names = <String, String>{};
    for (final entry in _list(value)) {
      if (names.length == _maximumNames) break;
      final name = _text(entry)?.trim();
      if (name != null && name.isNotEmpty && name.length <= 100) {
        names.putIfAbsent(name.toLowerCase(), () => name);
      }
    }
    return [...names.values];
  }
}
