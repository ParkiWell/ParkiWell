import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../Recovery/recovery_data.dart'
    show HistoryEntry, PracticeKind, RecoverySnapshot;
import '../services/symptom_trend.dart';
import '../services/today_plan.dart' show DoseRecord, readDoseRecords;
import '../settings/settings_widgets.dart' show SwitchRow;
import '../singleton.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../utils/log_timestamp.dart';
import '../widgets/app_feedback.dart';
import '../widgets/app_page.dart';
import '../widgets/liquid_glass.dart' show surfaceShadow;
import '../widgets/modern_button.dart';
import 'day_words.dart';
import 'health_records.dart';
import 'saved_symptom.dart';

/// One line of a [RecordSummary].
typedef SummaryLine = ({String text, bool isHeading});

/// The recorded doses of one medication.
typedef MedicationRecords = ({String name, List<DoseRecord> doses});

/// The kinds of records a summary can hold. The person selects each one.
enum SummaryPart {
  symptoms('Symptom entries'),
  notes('Symptom notes'),
  doses('Recorded doses'),
  practice('Completed practice sessions');

  const SummaryPart(this.label);

  final String label;
}

/// A plain text account of what a person recorded in a period.
///
/// It counts and lists records. It does not interpret them, and it does not
/// count doses without a record, because the schedule of an earlier day is
/// not stored.
class RecordSummary {
  final List<SummaryLine> lines;

  /// True when the period has no records of the selected kinds.
  final bool isEmpty;

  const RecordSummary._(this.lines, {required this.isEmpty});

  /// The text of the shared file. The preview shows the same lines.
  String get text => '${lines.map((line) => line.text).join('\n')}\n';

  /// Summarizes the [parts] of the period that ends on the day of [now].
  ///
  /// [mayBeIncomplete] is true when the account holds older records that are
  /// not on this device.
  factory RecordSummary.build({
    required Set<SummaryPart> parts,
    required List<SavedSymptom> symptoms,
    required List<MedicationRecords> medications,
    required List<HistoryEntry> sessions,
    required TrendRange range,
    required DateTime now,
    required String Function(DateTime) formatTime,
    bool mayBeIncomplete = false,
  }) {
    final from = range.startAt(now);
    final end = DateTime(now.year, now.month, now.day + 1);
    bool inPeriod(DateTime? at) =>
        at != null && !at.isBefore(from) && at.isBefore(end);

    final entries = [
      if (parts.contains(SummaryPart.symptoms))
        for (final entry in symptoms)
          if (inPeriod(entry.at)) entry,
    ];
    final doses = [
      if (parts.contains(SummaryPart.doses))
        for (final (:name, doses: all) in medications)
          (
            name: name,
            doses: [
              for (final dose in all)
                if (inPeriod(dose.scheduledAt)) dose,
            ],
          ),
    ].where((medication) => medication.doses.isNotEmpty).toList();
    final practice = [
      if (parts.contains(SummaryPart.practice))
        for (final session in sessions)
          if (inPeriod(session.completedAt)) session,
    ];

    final lines = <SummaryLine>[];
    void line(String text) => lines.add((text: text, isHeading: false));
    void heading(String text) {
      line('');
      lines.add((text: text, isHeading: true));
    }

    lines.add((text: 'ParkiWell record summary', isHeading: true));
    line('${_date(from)} to ${_date(now)}');
    line('');
    line(
      'This summary lists what one person recorded in the ParkiWell app. It '
      'is not a clinical assessment.',
    );
    line(
      'A day without a record is a day without data. It does not mean that '
      'there were no symptoms or that a dose was missed.',
    );
    if (mayBeIncomplete) {
      line(
        'The device holds only the most recent records, so earlier ones may '
        'be missing.',
      );
    }

    if (parts.contains(SummaryPart.symptoms)) {
      heading('Symptoms');
      if (entries.isEmpty) {
        line('No symptom entries in this period');
      } else {
        final days = distinctDays(entries.map((entry) => entry.at!));
        line(
          '${entries.length == 1 ? '1 symptom entry' : '${entries.length} symptom entries'} '
          'on ${dayCount(days)}',
        );
        line(
          "Severity is the person's own rating, from very mild to very severe.",
        );
        _countSymptoms(entries).forEach(line);
      }
      final undated = symptoms.where((entry) => entry.at == null).length;
      if (undated > 0) {
        line(
          undated == 1
              ? '1 entry without a readable date is not included.'
              : '$undated entries without a readable date are not included.',
        );
      }
    }

    if (parts.contains(SummaryPart.doses)) {
      heading('Doses');
      if (doses.isEmpty) {
        line('No doses recorded in this period');
      } else {
        for (final (:name, doses: records) in doses) {
          final taken = records.where((dose) => dose.taken).length;
          final skipped = records.length - taken;
          final counts = [
            if (taken > 0) '$taken taken',
            if (skipped > 0) '$skipped skipped',
          ];
          line('$name: ${counts.join(', ')}');
        }
        line('Doses without a record are not counted.');
      }
    }

    if (parts.contains(SummaryPart.practice)) {
      heading('Practice sessions');
      if (practice.isEmpty) {
        line('No completed sessions in this period');
      }
      for (final kind in PracticeKind.values) {
        final times = [
          for (final session in practice)
            if (session.kind == kind) session.completedAt!,
        ];
        if (times.isEmpty) continue;
        line(
          '${kind.label}: '
          '${times.length == 1 ? '1 session' : '${times.length} sessions'} on '
          '${dayCount(distinctDays(times))}',
        );
      }
    }

    if (entries.isNotEmpty) {
      heading('Symptom entries by day');
      for (final day in groupByDay(entries)) {
        line('');
        line('${weekdayNames[day.day!.weekday - 1]}, ${_date(day.day!)}');
        for (final entry in day.entries) {
          final severity = entry.severityLabel;
          final note = _isNote(entry) ? entry.text : entry.note;
          line(
            '${formatTime(entry.at!)}: ${_name(entry)}'
            '${severity.isEmpty ? '' : ', ${severity.toLowerCase()}'}',
          );
          if (parts.contains(SummaryPart.notes) && note != null) {
            line('Note: $note');
          }
        }
      }
    }
    return RecordSummary._(
      lines,
      isEmpty: entries.isEmpty && doses.isEmpty && practice.isEmpty,
    );
  }

  /// "Tremor: 6 entries on 5 days (4 mild, 2 moderate)", most often first.
  static Iterable<String> _countSymptoms(List<SavedSymptom> entries) {
    final byName = <String, List<SavedSymptom>>{};
    for (final entry in entries) {
      byName.putIfAbsent(_name(entry), () => []).add(entry);
    }
    final ranked = byName.entries.toList()
      ..sort((a, b) {
        final byCount = b.value.length.compareTo(a.value.length);
        return byCount != 0 ? byCount : a.key.compareTo(b.key);
      });
    return ranked.map((group) {
      final days = distinctDays(group.value.map((entry) => entry.at!));
      final levels = [
        for (final severity in Severity.values)
          if (group.value.where((entry) => entry.severity == severity).length
              case final count when count > 0)
            '$count ${severity.label.toLowerCase()}',
      ];
      return '${group.key}: ${entryCount(group.value.length)} on '
          '${dayCount(days)}'
          '${levels.isEmpty ? '' : ' (${levels.join(', ')})'}';
    });
  }

  /// True for an entry without a symptom, whose whole text is a note.
  static bool _isNote(SavedSymptom entry) =>
      splitSymptom(entry.text).symptom == null;

  static String _name(SavedSymptom entry) =>
      _isNote(entry) ? 'Described in a note' : entry.title;

  static String _date(DateTime day) =>
      '${logMonthNames[day.month - 1]} ${day.day}, ${day.year}';
}

/// Reads the recorded doses of every medication, including deleted ones, under
/// the names they were recorded with. The current details of a medication are
/// left out, because they can differ from those of an earlier dose.
List<MedicationRecords> readMedicationRecords(Singleton singleton) {
  final byName = <String, List<DoseRecord>>{};
  for (final item in readDoseRecords(singleton.medicationEvents)) {
    byName.putIfAbsent(item.name, () => []).add(item.record);
  }
  return [
    for (final MapEntry(key: name, value: doses) in byName.entries)
      (name: name, doses: doses),
  ]..sort((a, b) => a.name.compareTo(b.name));
}

/// Shows a summary of the records that the person selects, and shares it as a
/// text file when they ask for it.
class RecordSummaryScreen extends StatefulWidget {
  /// The period selected at first.
  final TrendRange range;

  const RecordSummaryScreen({super.key, this.range = TrendRange.threeMonths});

  @override
  State<RecordSummaryScreen> createState() => _RecordSummaryScreenState();
}

class _RecordSummaryScreenState extends State<RecordSummaryScreen>
    with HealthRecordsListener {
  late TrendRange _range = widget.range;

  /// Nothing is included until the person selects it.
  final Set<SummaryPart> _parts = {};
  bool _isSharing = false;
  List<SavedSymptom> _symptoms = const [];
  List<MedicationRecords> _medications = const [];
  List<HistoryEntry> _sessions = const [];

  @override
  void readRecords() {
    _symptoms = SavedSymptom.readAll(singleton);
    _medications = readMedicationRecords(singleton);
    _sessions = [
      for (final month in RecoverySnapshot.read(singleton).months)
        ...month.entries,
    ];
  }

  void _setPart(SummaryPart part, bool included) => setState(() {
    included ? _parts.add(part) : _parts.remove(part);
    // Notes belong to symptom entries.
    if (!_parts.contains(SummaryPart.symptoms)) {
      _parts.remove(SummaryPart.notes);
    }
  });

  Future<void> _share(BuildContext button, String text) async {
    if (_isSharing) return;
    HapticUtils.lightImpact();
    setState(() => _isSharing = true);
    final shared = await _shareFile(button, text);
    if (!mounted) return;
    setState(() => _isSharing = false);
    if (shared) return;
    HapticUtils.error();
    showAppMessage(
      context,
      "Couldn't share the summary. Your records are unchanged. Try again.",
    );
  }

  @override
  Widget build(BuildContext context) {
    final summary = _parts.isEmpty
        ? null
        : RecordSummary.build(
            parts: _parts,
            symptoms: _symptoms,
            medications: _medications,
            sessions: _sessions,
            range: _range,
            now: DateTime.now(),
            formatTime: (time) => clockTime(context, time),
            mayBeIncomplete: singleton.historyMayBeTruncated,
          );
    return AppPage(
      title: 'Share a summary',
      dock: summary == null || summary.isEmpty
          ? null
          : Builder(
              builder: (button) => ModernButton(
                text: 'Share summary',
                icon: AppIcons.share,
                isLoading: _isSharing,
                onPressed: () => _share(button, summary.text),
              ),
            ),
      body: Builder(builder: (context) => _buildBody(context, summary)),
    );
  }

  Widget _buildBody(BuildContext context, RecordSummary? summary) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final padding = pagePadding(context);
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: padding.copyWith(bottom: AppSpace.heading),
          sliver: SliverList.list(
            children: [
              Text(
                'Create a readable summary to review or to share with your '
                'care team. The file is not encrypted, so anyone who has it '
                'can read it.',
                style: textTheme.bodyLarge,
              ),
              const SizedBox(height: AppSpace.s6),
              SegmentedTabs(
                labels: [for (final range in TrendRange.values) range.label],
                index: _range.index,
                onChanged: (index) {
                  HapticUtils.selectionClick();
                  setState(() => _range = TrendRange.values[index]);
                },
              ),
              const SizedBox(height: AppSpace.s6),
              GroupedSection(
                header: 'Include',
                children: [
                  for (final part in SummaryPart.values)
                    if (part != SummaryPart.notes ||
                        _parts.contains(SummaryPart.symptoms))
                      SwitchRow(
                        title: part.label,
                        subtitle: part == SummaryPart.notes
                            ? 'Notes can contain personal details.'
                            : null,
                        value: _parts.contains(part),
                        onChanged: (value) => _setPart(part, value),
                      ),
                ],
              ),
              const SizedBox(height: AppSpace.section),
              Semantics(
                header: true,
                child: Text('Preview', style: textTheme.titleLarge),
              ),
              if (summary == null) ...[
                const SizedBox(height: AppSpace.s2),
                Text(
                  'Select the records to include. You can review the summary '
                  'here before you share it.',
                  style: textTheme.bodyMedium,
                ),
              ],
            ],
          ),
        ),
        if (summary != null)
          SliverPadding(
            padding: padding.copyWith(top: 0),
            sliver: DecoratedSliver(
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(AppRadius.card),
                border: Border.all(color: colors.hairline),
                boxShadow: surfaceShadow(context),
              ),
              sliver: SliverPadding(
                padding: const EdgeInsets.all(AppSpace.card),
                // A year of entries can be long, so only visible lines are
                // built.
                sliver: SliverList.builder(
                  itemCount: summary.lines.length,
                  itemBuilder: (context, index) {
                    final (:text, :isHeading) = summary.lines[index];
                    if (text.isEmpty) {
                      return const SizedBox(height: AppSpace.s4);
                    }
                    return Padding(
                      padding: const EdgeInsets.only(bottom: AppSpace.s1),
                      child: Semantics(
                        header: isHeading,
                        child: Text(
                          text,
                          style: isHeading
                              ? textTheme.titleMedium
                              : textTheme.bodyMedium,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// The name that the recipient of the file sees.
const String _fileName = 'parkiwell-summary.txt';

/// Writes [text] to a temporary file and opens the system share sheet. Returns
/// false when that fails. Closing the sheet is not a failure.
Future<bool> _shareFile(BuildContext button, String text) async {
  // An iPad anchors the share sheet to a rectangle and fails without one.
  final box = button.findRenderObject() as RenderBox?;
  final origin = box == null || !box.hasSize
      ? null
      : box.localToGlobal(Offset.zero) & box.size;
  Directory? folder;
  try {
    // A file, and not plain text: shared text lands in clipboard histories
    // and message previews.
    // Each share gets a folder of its own, so two of them cannot mix.
    final temporary = await getTemporaryDirectory();
    folder = await temporary.createTemp('parkiwell-summary-');
    final file = File('${folder.path}/$_fileName');
    await file.writeAsString(text);
    final result = await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: 'text/plain')],
        subject: 'ParkiWell record summary',
        sharePositionOrigin: origin,
      ),
    );
    // On Android the receiving app can still be reading the file when share()
    // returns, so the file stays for two minutes after a pick.
    if (result.status == ShareResultStatus.dismissed) {
      await _deleteQuietly(folder);
    } else {
      final shared = folder;
      Timer(const Duration(minutes: 2), () => _deleteQuietly(shared));
    }
    return true;
  } catch (_) {
    if (folder != null) await _deleteQuietly(folder);
    return false;
  }
}

Future<void> _deleteQuietly(Directory folder) async {
  try {
    if (await folder.exists()) await folder.delete(recursive: true);
  } catch (_) {
    // The system clears its temporary folder.
  }
}
