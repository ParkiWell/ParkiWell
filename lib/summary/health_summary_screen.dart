import 'dart:async';

import 'package:flutter/material.dart';

import '../Manage/health_records.dart';
import '../Manage/medication_day.dart';
import '../Manage/record_filter.dart';
import '../motion_coach/motion_session_history.dart';
import '../services/record_rows.dart';
import '../settings/settings_widgets.dart' show SwitchRow;
import '../theme/app_theme.dart';
import '../utils/words.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_page.dart';
import '../widgets/day_chooser.dart';
import '../widgets/modern_button.dart';
import '../widgets/updates_while_shown.dart';
import 'health_summary.dart';
import 'read_summary.dart';
import 'summary_preview_screen.dart';

/// The periods to choose from. The last one asks for two days.
enum _PeriodChoice {
  twoWeeks('Last 14 days'),
  month('Last 30 days'),
  threeMonths('Last 3 months'),
  year('Last 12 months'),
  custom('Custom dates');

  const _PeriodChoice(this.label);
  final String label;

  SummaryPeriod? periodAt(DateTime now) => switch (this) {
    twoWeeks => SummaryPeriod.lastDays(14, now),
    month => SummaryPeriod.lastDays(30, now),
    threeMonths => SummaryPeriod.lastMonths(3, now),
    year => SummaryPeriod.lastMonths(12, now),
    custom => null,
  };
}

/// Where a person chooses what a health summary holds. Nothing leaves the
/// device here, so the usual parts are on at first.
class HealthSummaryScreen extends StatefulWidget {
  const HealthSummaryScreen({super.key, this.history});

  /// The Motion Coach results. A test passes its own.
  final MotionSessionHistory? history;

  @override
  State<HealthSummaryScreen> createState() => _HealthSummaryScreenState();
}

class _HealthSummaryScreenState extends State<HealthSummaryScreen>
    with UpdatesWhileShown, HealthRecordsListener {
  late final MotionSessionHistory _history =
      widget.history ?? MotionSessionHistory.shared;
  late SummaryRecords _records;
  bool _hasFailed = false;

  /// When [_records] were read. The periods end on this day.
  late DateTime _now;

  /// Everything in the period, for the counts beside the choices. Null until it
  /// is needed again.
  HealthSummary? _everything;

  _PeriodChoice _choice = _PeriodChoice.month;

  /// The days that the person chose, for [_PeriodChoice.custom].
  SummaryPeriod? _customDays;
  final Set<SummaryPart> _parts = {
    for (final part in SummaryPart.values)
      if (part.isOnAtFirst) part,
  };

  SummaryPeriod get _period => _choice.periodAt(_now) ?? _customDays!;

  @override
  void initState() {
    super.initState();
    _history.addListener(updateWhenShown);
    if (!_history.isLoaded) unawaited(_loadHistory());
  }

  @override
  void dispose() {
    _history.removeListener(updateWhenShown);
    super.dispose();
  }

  Future<void> _loadHistory() async {
    try {
      await _history.load();
    } on Object {
      // The device can refuse the key of the results.
      _hasFailed = true;
    }
    updateWhenShown();
  }

  @override
  void readRecords() {
    _records = SummaryRecords.read(singleton, _history.entries);
    _now = DateTime.now();
    _everything = null;
  }

  // The words of the times follow the 24-hour setting of the device.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _everything = null;
  }

  HealthSummary _summarize(BuildContext context) =>
      _everything ??= _records.summarize(
        _period,
        now: _now,
        is24Hour: MediaQuery.alwaysUse24HourFormatOf(context),
        describe: (days, times) => describeSchedule(
          context,
          MedicationEntry(
            '',
            MedicationRow.of(name: '', details: '', days: days, times: times),
          ),
        ),
      );

  void _use(_PeriodChoice choice, SummaryPeriod period) => setState(() {
    _customDays = period;
    _choice = choice;
    _everything = null;
  });

  Future<void> _choosePeriod() async {
    final chosen = await showFilterSheet<_PeriodChoice>(
      context,
      title: 'Time period',
      selected: _choice,
      options: [
        for (final choice in _PeriodChoice.values)
          FilterOption(
            choice,
            choice.label,
            detail:
                choice.periodAt(_now)?.label ??
                'Choose the first and last day.',
          ),
      ],
    );
    if (chosen == null || !mounted) return;
    // Custom dates start with the days of the choice before them.
    _use(chosen.value, chosen.value.periodAt(_now) ?? _period);
  }

  /// Asks for one end of the period. The other one limits it, so the first day
  /// is never after the last.
  Future<void> _chooseDay({required bool isFirst}) async {
    final (:from, :to) = (from: _period.from, to: _period.to);
    final oldest = _records.firstDay;
    final chosen = await showDayChooser(
      context: context,
      title: isFirst ? 'First day' : 'Last day',
      selected: isFirst ? from : to,
      first: !isFirst
          ? from
          : oldest != null && oldest.isBefore(from)
          ? oldest
          : from,
      last: isFirst ? to : dayOf(_now),
    );
    if (chosen == null || !mounted) return;
    _use(
      _PeriodChoice.custom,
      isFirst ? SummaryPeriod(chosen, to) : SummaryPeriod(from, chosen),
    );
  }

  void _preview() {
    // The page can stay open past midnight, and "the last 30 days" move.
    if (dayOf(DateTime.now()) != dayOf(_now)) setState(readRecords);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            SummaryPreviewScreen(summary: _summarize(context).only(_parts)),
      ),
    );
  }

  /// Whether there is anything to include for [part].
  static bool _hasRecords(SummaryPart part, HealthSummary all) =>
      switch (part) {
        SummaryPart.symptoms => all.symptoms!.isNotEmpty,
        SummaryPart.notes => all.symptoms!.any((entry) => entry.note != null),
        SummaryPart.doses => all.medications!.isNotEmpty,
        SummaryPart.schedules => all.schedules!.isNotEmpty,
        SummaryPart.practice => all.sessions!.isNotEmpty,
        SummaryPart.results => all.results!.isNotEmpty,
        SummaryPart.name => all.name != null,
        SummaryPart.entries => true,
      };

  String _describe(SummaryPart part, HealthSummary all) {
    String count(int value, String one, [String? many]) =>
        value == 0 ? 'None in this period' : counted(value, one, many);
    switch (part) {
      case SummaryPart.symptoms:
        return count(all.symptoms!.length, 'entry', 'entries');
      case SummaryPart.notes:
        final notes = all.symptoms!.where((entry) => entry.note != null).length;
        return notes == 0
            ? count(0, 'note')
            : '${count(notes, 'note')}. Notes can contain personal details.';
      case SummaryPart.doses:
        return count(
          all.medications!.fold(0, (sum, item) => sum + item.recordedCount),
          'recorded dose',
        );
      case SummaryPart.schedules:
        final lines = all.schedules!;
        if (lines.isEmpty) return count(0, 'medication');
        return '${count(lines.length, 'medication')}, with '
            '${lines.any(hasStrength) ? 'strength and schedule' : 'schedule'}';
      case SummaryPart.practice:
        return count(all.sessions!.length, 'session');
      case SummaryPart.results:
        return _history.isLoaded
            ? count(all.results!.length, 'result')
            : _hasFailed
            ? "Couldn't load your results. Go back and try again."
            : 'Loading';
      case SummaryPart.name:
        return all.name ?? 'No name saved';
      case SummaryPart.entries:
        return 'Turn this off for totals only.';
    }
  }

  /// Every row keeps its place and its height. A row that came or went with a
  /// switch would put another one under the finger.
  Widget _partRow(SummaryPart part, HealthSummary all) {
    final needsSymptoms =
        part == SummaryPart.notes && !_parts.contains(SummaryPart.symptoms);
    final hasRecords = _hasRecords(part, all);
    final isAvailable = hasRecords && !needsSymptoms;
    return MergeSemantics(
      child: Semantics(
        hint: hasRecords && needsSymptoms
            ? 'Turn on Symptoms to include the notes.'
            : null,
        child: SwitchRow(
          title: part.label,
          subtitle: _describe(part, all),
          value: isAvailable && _parts.contains(part),
          onChanged: isAvailable
              ? (value) => setState(
                  () => value ? _parts.add(part) : _parts.remove(part),
                )
              : null,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final all = _summarize(context);
    final intro = Text(
      'Prepare a report of your health records to keep or share with your '
      'doctor.',
      style: textTheme.bodyLarge,
    );
    // With large text the first control has to be in the first view.
    final introLast = usesLargeText(context);
    return AppPage(
      title: 'Health summary',
      // Only another period changes the first case, and only a switch the second.
      // The text of the second is here, so that no switch moves the others.
      dock: all.isEmpty
          ? null
          : all.only(_parts).isEmpty
          ? Semantics(
              liveRegion: true,
              child: Text(
                'Turn on at least one kind of record.',
                textAlign: TextAlign.center,
                style: textTheme.bodyLarge,
              ),
            )
          : ModernButton(text: 'Preview summary', onPressed: _preview),
      body: PageScroll(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!introLast) ...[intro, const SizedBox(height: AppSpace.s6)],
            FilterField(
              label: 'Time period',
              value: _choice.label,
              onTap: _choosePeriod,
            ),
            const SizedBox(height: AppSpace.s3),
            if (_choice == _PeriodChoice.custom)
              FilterBar(
                first: FilterField(
                  label: 'First day',
                  value: shortDateWithYear(_period.from),
                  onTap: () => _chooseDay(isFirst: true),
                ),
                second: FilterField(
                  label: 'Last day',
                  value: shortDateWithYear(_period.to),
                  onTap: () => _chooseDay(isFirst: false),
                ),
              )
            else
              Text(_period.label, style: textTheme.bodyMedium),
            if (all.isEmpty) ...[
              const SizedBox(height: AppSpace.s6),
              Semantics(
                liveRegion: true,
                child: Text(
                  'There are no records in this period. Choose another time '
                  'period.',
                  style: textTheme.bodyLarge,
                ),
              ),
            ],
            if (introLast) ...[const SizedBox(height: AppSpace.s6), intro],
            const SizedBox(height: AppSpace.section),
            GroupedSection(
              header: 'Include',
              children: [
                for (final part in SummaryPart.values) _partRow(part, all),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
