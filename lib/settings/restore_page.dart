import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../Main/profile.dart' show describeGoals;
import '../Manage/medication_day.dart' show describeDaysAndTimes, stoppedLabel;
import '../services/backup_format.dart';
import '../services/medication_reminder_service.dart';
import '../services/record_rows.dart';
import '../services/restore_plan.dart';
import '../singleton.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../utils/log_timestamp.dart';
import '../utils/date_words.dart';
import '../utils/words.dart';
import '../widgets/app_page.dart';
import '../widgets/modern_button.dart';
import '../widgets/status_card.dart';
import 'settings_widgets.dart';

/// Opens the system file picker. Returns null when the person cancels.
Future<XFile?> pickBackupFile() => openFile(
  acceptedTypeGroups: const [
    // Mail and cloud apps do not agree on the type of a .json file.
    XTypeGroup(
      label: 'ParkiWell backup',
      extensions: ['json', 'txt'],
      mimeTypes: ['application/json', 'text/plain', 'application/octet-stream'],
      uniformTypeIdentifiers: ['public.json', 'public.text'],
    ),
  ],
);

/// Restores records from a backup file.
///
/// The page checks the file, shows what it has and what a restore adds, and
/// changes nothing before the person confirms. The rules are in
/// `restore_plan.dart`.
class RestorePage extends StatefulWidget {
  /// Replaced in tests.
  final Future<XFile?> Function() pickFile;

  const RestorePage({super.key, this.pickFile = pickBackupFile});

  @override
  State<RestorePage> createState() => _RestorePageState();
}

class _RestorePageState extends State<RestorePage> {
  final _singleton = Singleton();
  RestorePreview? _preview;

  /// What was added, after the restore.
  RestorePlan? _result;
  String? _error;
  bool _isBusy = false;

  Future<void> _choose() => _check(() async {
    final XFile? file;
    try {
      file = await widget.pickFile();
    } catch (_) {
      throw const _Refusal("Couldn't open the file. Try again.");
    }
    if (file == null) return null;
    try {
      if (await file.length() > maximumBackupBytes) {
        throw const BackupException(BackupProblem.tooLarge);
      }
      final bytes = await file.readAsBytes();
      return await _parse(bytes);
    } on FileSystemException {
      throw const _Refusal("Couldn't read the file. Try again.");
    } finally {
      await deletePickedCopy(file.path);
    }
  });

  /// For a backup that arrived as the text of a message.
  Future<void> _paste() => _check(() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text ?? '';
    if (text.trim().isEmpty) {
      throw const _Refusal(
        'There is no text to paste. Copy the full text of the backup first.',
      );
    }
    return _parse(utf8.encode(text));
  });

  /// Reads a long file on another isolate, so the page keeps responding.
  static Future<BackupContents> _parse(Uint8List bytes) async =>
      bytes.length < 256 * 1024
      ? parseBackupBytes(bytes)
      : await Isolate.run(() => parseBackupBytes(bytes));

  Future<void> _check(Future<BackupContents?> Function() read) async {
    if (_isBusy) return;
    setState(() {
      _isBusy = true;
      _error = null;
    });
    RestorePreview? preview;
    String? error;
    try {
      final contents = await read();
      if (contents != null) preview = await _singleton.previewRestore(contents);
    } on BackupException catch (refusal) {
      error = refusal.problem.message;
    } on _Refusal catch (refusal) {
      error = refusal.message;
    } catch (_) {
      error = "Couldn't check the file. Try again.";
    }
    if (!mounted) return;
    if (error != null) HapticUtils.error();
    if (preview != null) HapticUtils.mediumImpact();
    setState(() {
      _isBusy = false;
      _error = error;
      // After a cancellation, the file that was open stays.
      _preview = error != null ? null : preview ?? _preview;
    });
  }

  Future<void> _restore() async {
    if (_isBusy) return;
    setState(() {
      _isBusy = true;
      _error = null;
    });
    final result = await _singleton.restoreBackup(_preview!);
    if (!mounted) return;
    result == null ? HapticUtils.error() : HapticUtils.success();
    setState(() {
      _isBusy = false;
      _result = result;
      if (result == null) {
        _error =
            "The records couldn't be saved on this device. Nothing was "
            'added, and your records are unchanged. Try again.';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final preview = _preview;
    final result = _result;
    return PopScope(
      // The result must stay in view of the person who started it.
      canPop: !_isBusy || preview == null,
      child: AppPage(
        title: 'Restore from a backup file',
        dock: result != null
            ? ModernButton(
                text: 'Done',
                onPressed: () => Navigator.pop(context),
              )
            : preview != null && preview.plan.changesAnything
            ? ModernButton(
                text: 'Restore records',
                isLoading: _isBusy,
                onPressed: _restore,
              )
            : ModernButton(
                text: preview == null
                    ? 'Choose a backup file'
                    : 'Choose a different file',
                isLoading: _isBusy,
                onPressed: _choose,
              ),
        body: SettingsScroll(
          children: [
            if (_error != null) ...[
              SettingsNotice(
                title: preview == null
                    ? "This file can't be used"
                    : 'Records not restored',
                body: _error!,
              ),
              const SizedBox(height: AppSpace.s6),
            ],
            if (result != null)
              _Result(result)
            else if (preview != null) ...[
              _Contents(
                preview,
                onChoose: _isBusy
                    ? null
                    : (leftOut) =>
                          setState(() => _preview = preview.choose(leftOut)),
              ),
              if (preview.plan.changesAnything) ...[
                const SizedBox(height: AppSpace.s3),
                TextActionButton(
                  text: 'Choose a different file',
                  onPressed: _isBusy ? null : _choose,
                ),
              ],
            ] else ...[
              const SettingsText(
                "Choose a backup file that you exported from ParkiWell. You'll "
                'see what it contains before anything is added to this device.',
              ),
              const SizedBox(height: AppSpace.s3),
              TextActionButton(
                text: 'Paste backup text instead',
                onPressed: _isBusy ? null : _paste,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// A reason of this page, next to those of [BackupProblem].
class _Refusal implements Exception {
  const _Refusal(this.message);

  final String message;
}

/// Deletes the unencrypted copy that the picker made for the app. A file
/// outside the temporary folders is the person's own and stays.
Future<void> deletePickedCopy(String path) async {
  if (kIsWeb || path.isEmpty) return;
  try {
    final file = File(path);
    if (!await file.exists()) return;
    final own = await file.resolveSymbolicLinks();
    for (final folder in [
      Directory.systemTemp,
      await getTemporaryDirectory(),
    ]) {
      final root = await folder.resolveSymbolicLinks();
      if (own.startsWith('$root${Platform.pathSeparator}')) {
        await file.delete();
        return;
      }
    }
  } catch (_) {
    // The sweep at the next launch removes it.
  }
}

/// The name of [kind] for a row with a count beside it.
String recordKindName(RecordKind kind) => switch (kind) {
  RecordKind.symptoms => 'Symptom entries',
  RecordKind.medications => 'Medications',
  RecordKind.doses => 'Dose records',
  RecordKind.practice => 'Practice sessions',
  RecordKind.motion => 'Motion Coach results',
};

/// "3 symptom entries", in the words of the app.
String countedRecords(RecordKind kind, int count) => switch (kind) {
  RecordKind.symptoms => counted(count, 'symptom entry', 'symptom entries'),
  RecordKind.medications => counted(count, 'medication'),
  RecordKind.doses => counted(count, 'dose record'),
  RecordKind.practice => counted(count, 'practice session'),
  RecordKind.motion => counted(count, 'Motion Coach result'),
};

/// What a restore does with the records of one kind: how many are new, and lines
/// about the others in the file.
({String added, List<String> others}) describeRestore(RestoreCount count) {
  final leftOut = [
    if (count.unreadable > 0) "${count.unreadable} can't be read",
    if (count.deleted > 0) '${count.deleted} deleted from your account',
    if (count.tooMany > 0)
      "${counted(count.tooMany, 'older result')} won't fit on this device",
    if (count.leftOut > 0) '${count.leftOut} turned off below',
  ];
  return (
    added: '${count.added} new',
    others: [
      if (count.alreadyHere > 0) '${count.alreadyHere} already on this device',
      if (leftOut.isNotEmpty) 'Left out: ${leftOut.join(', ')}',
    ],
  );
}

/// "March 4, 2024 to December 3", or null without a date.
String? _period(RecordKind kind, List<Map<String, dynamic>> records) {
  DateTime? first, last;
  for (final record in records) {
    final at = switch (kind) {
      RecordKind.symptoms => parseLogTimestamp(record['time'] as String),
      RecordKind.medications => null,
      RecordKind.doses => DateTime.parse(record['scheduled_at'] as String),
      _ => DateTime.parse(record['completed_at'] as String),
    }?.toLocal();
    if (at == null) continue;
    if (first == null || at.isBefore(first)) first = at;
    if (last == null || at.isAfter(last)) last = at;
  }
  if (first == null || last == null) return null;
  // Two different years are both written out.
  final isOneYear = first.year == last.year;
  final from = calendarDay(first, isOneYear ? DateTime.now() : last);
  final to = calendarDay(last, isOneYear ? DateTime.now() : first);
  return from == to ? from : '$from to $to';
}

/// What the chosen file has, and what restoring it does.
class _Contents extends StatelessWidget {
  static const String _goals = 'Weekly goals';

  const _Contents(this.preview, {required this.onChoose});

  final RestorePreview preview;

  /// Receives the ids of the medications to leave out. Null while the restore
  /// runs.
  final ValueChanged<Set<String>>? onChoose;

  Widget _records(RecordKind kind) {
    final restore = describeRestore(preview.plan.counts[kind]!);
    final about = [
      ?_period(kind, preview.plan.file.of(kind)),
      ...restore.others,
    ];
    return GroupedRow(
      title: recordKindName(kind),
      subtitle: about.isEmpty ? null : about.join('\n'),
      value: restore.added,
    );
  }

  Widget _medication(BuildContext context, Map<String, dynamic> record) {
    final plan = preview.plan;
    final id = record['id'] as String;
    final leftOut = plan.leftOut;
    final row = MedicationRow.fromRecord(record);
    final onChoose = this.onChoose;
    return SwitchRow(
      title: row.name,
      subtitle: [
        if (row.details.trim().isNotEmpty) row.details,
        if (row.endsAt case final endsAt?)
          stoppedLabel(endsAt, DateTime.now())
        else
          describeDaysAndTimes(
            context,
            weekdays: MedicationReminderService.weekdaysFromScheduleText(
              row.days,
            ),
            times: MedicationReminderService.doseTimesFromText(row.times),
            daysText: row.days,
          ),
        if (plan.namesHere.contains(id))
          'You already have a medication with this name.',
      ].join('\n'),
      value: !leftOut.contains(id),
      onChanged: onChoose == null
          ? null
          : (isAdded) => onChoose(
              isAdded ? ({...leftOut}..remove(id)) : {...leftOut, id},
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final plan = preview.plan;
    final file = plan.file;
    final now = DateTime.now();
    final isGuest = Singleton().isGuest;
    final addsMedications = plan.added[RecordKind.medications]!.any(
      (record) => !MedicationRow.fromRecord(record).isStopped,
    );
    final exportedAt = file.exportedAt;
    final profile = {
      'Name': ?plan.name,
      'Age': ?plan.age?.toString(),
      'Email address': ?plan.email,
    };
    final preferences = {
      if (file case BackupContents(
        weeklyPhysicalGoal: final movement?,
        weeklySpeechGoal: final speech?,
      ) when plan.usesGoals)
        _goals: describeGoals(movement: movement, speech: speech),
      if (plan.customSymptoms.isNotEmpty)
        'Custom symptoms': plan.customSymptoms.join(', '),
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!plan.changesAnything && plan.newMedications.isEmpty) ...[
          StatusCard(
            title: 'Nothing to restore',
            tone: StatusTone.done,
            isLive: true,
            lines: [
              plan.counts.values.every(
                    (count) => count.alreadyHere == count.inFile,
                  )
                  ? 'All records in this backup are already on your device.'
                  : 'This backup has nothing new to add.',
            ],
          ),
          const SizedBox(height: AppSpace.s6),
        ],
        if (plan.isFromOtherAccount && file.accountId != null && !isGuest) ...[
          StatusCard(
            title: 'This file is from another account',
            tone: StatusTone.attention,
            lines: [
              file.email == null
                  ? 'Its records will be added to your account.'
                  : 'It was exported from ${file.email}. Its records will be '
                        'added to your account.',
            ],
          ),
          const SizedBox(height: AppSpace.s6),
        ],
        Semantics(
          liveRegion: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: AppSpace.s2,
            children: [
              if (exportedAt != null)
                SettingsText(
                  'Exported ${relativeMoment(exportedAt, now, is24Hour: MediaQuery.alwaysUse24HourFormatOf(context))}'
                  '${file.name == null ? '' : ' by ${file.name}'}.',
                ),
              if (!file.isComplete)
                const SettingsText(
                  "Some records weren't available at that time and are missing "
                  'from the file.',
                ),
              if (plan.changesAnything)
                SettingsText(
                  'Restoring this backup adds its records without replacing '
                  'the ones already on your device.'
                  '${preferences.containsKey(_goals) ? ' Your weekly goals will be replaced with the goals in the backup.' : ''}',
                ),
            ],
          ),
        ),
        const SizedBox(height: AppSpace.section),
        GroupedSection(
          header: 'Backup contents',
          children: [
            for (final kind in RecordKind.values)
              if (plan.counts[kind]!.inFile > 0) _records(kind),
            for (final MapEntry(key: title, :value) in profile.entries)
              GroupedRow(title: title, value: value),
            for (final MapEntry(key: title, value: text) in preferences.entries)
              GroupedRow(title: title, subtitle: text),
          ],
        ),
        if (plan.newMedications.isNotEmpty) ...[
          const SizedBox(height: AppSpace.section),
          GroupedSection(
            header: 'Medications to add',
            footer: plan.leftOut.isEmpty
                ? null
                : 'If you leave out a medication, its dose records will still '
                      'be added to your history.',
            children: [
              for (final record in plan.newMedications)
                _medication(context, record),
            ],
          ),
        ],
        if (plan.changesAnything) ...[
          const SizedBox(height: AppSpace.section),
          StatusCard(
            title: 'Before you restore',
            lines: [
              if (addsMedications)
                'Added medications will appear on Home with their scheduled '
                    'doses, and in your reminders if those are on. Turn off '
                    'any that are out of date.',
              if (plan.addedRecords > 0)
                "If you've deleted records since this file was exported, "
                    "they'll be added again"
                    '${plan.counts[RecordKind.motion]!.deleted > 0 ? ', except Motion Coach results you deleted from your account' : ''}. '
                    "You'd need to delete them again one at a time.",
              "Your app settings won't change.",
              if (!isGuest)
                preview.isComparedWithAccount
                    ? 'The added records will also be backed up to your '
                          'account.'
                    : "ParkiWell couldn't check your account. If a record was "
                          'changed or deleted there, the next backup will make '
                          'the same change on this device.',
            ],
          ),
        ],
      ],
    );
  }
}

/// What the restore added.
class _Result extends StatelessWidget {
  const _Result(this.plan);

  final RestorePlan plan;

  @override
  Widget build(BuildContext context) {
    final added = [
      for (final kind in RecordKind.values)
        if (plan.counts[kind]!.added > 0)
          countedRecords(kind, plan.counts[kind]!.added),
    ];
    final tooMany = plan.counts[RecordKind.motion]!.tooMany;
    final leftOut = plan.counts[RecordKind.medications]!.leftOut;
    final unreadable = plan.counts.values.fold(
      0,
      (total, count) => total + count.unreadable,
    );
    return StatusCard(
      title: added.isEmpty ? 'Restore complete' : 'Records restored',
      tone: StatusTone.done,
      isLive: true,
      lines: [
        if (added.isEmpty)
          'The other details from the file were restored.'
        else if (added.length > 2) ...[
          'Added to this device:',
          ...added,
        ] else
          '${sentence(joinWords(added))} '
              '${plan.addedRecords == 1 ? 'was' : 'were'} added to this device.',
        if (leftOut > 0)
          '${counted(leftOut, 'medication')} '
              '${leftOut == 1 ? 'was' : 'were'} left out.',
        if (tooMany > 0)
          '${counted(tooMany, 'older Motion Coach result')} '
              '${tooMany == 1 ? 'was' : 'were'} left out because '
              "${tooMany == 1 ? 'it' : 'they'} won't fit on this device.",
        if (unreadable > 0)
          "${counted(unreadable, 'record')} couldn't be read and "
              '${unreadable == 1 ? 'was' : 'were'} left out.',
        if (plan.added[RecordKind.medications]!.isNotEmpty)
          'Check the medications that were added, and stop tracking any that '
              'are out of date.',
      ],
    );
  }
}
