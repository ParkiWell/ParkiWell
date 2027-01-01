import 'package:flutter/material.dart';

import '../home/dose_recorder.dart' show DoseRecorder;
import '../home/dose_words.dart';
import '../services/today_plan.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/date_words.dart';
import '../utils/haptic_utils.dart';
import '../utils/words.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_page.dart';
import '../widgets/canvas_rows.dart' show RowChevron;
import '../widgets/empty_state.dart';
import '../widgets/modern_button.dart';
import '../widgets/settle_touches.dart';
import '../widgets/updates_while_shown.dart';
import 'dose_days_chart.dart' show DoseCounts;
import 'dose_mark.dart';
import 'health_records.dart';
import 'medication_day.dart';
import 'medication_name.dart';
import 'record_dose_sheet.dart';
import 'record_doses.dart';
import 'record_filter.dart';

/// The doses of one month, newest day first, or of one day, with the scheduled
/// ones that have no record. The list can be limited to one medication, to one
/// status, or to both, and a dose opens its options.
class DoseHistoryScreen extends StatefulWidget {
  /// The medication to start with. Null shows all of them.
  final String? scheduleId;

  /// The day to start with. Null shows the present month.
  final DateTime? day;

  final DateTime Function() readClock;

  const DoseHistoryScreen({
    super.key,
    this.scheduleId,
    this.day,
    @visibleForTesting this.readClock = DateTime.now,
  });

  @override
  State<DoseHistoryScreen> createState() => _DoseHistoryScreenState();
}

class _DoseHistoryScreenState extends State<DoseHistoryScreen>
    with UpdatesWhileShown, HealthRecordsListener {
  static const Map<DoseState, String> _statuses = {
    DoseState.taken: 'Taken',
    DoseState.skipped: 'Skipped',
    DoseState.notRecorded: 'Not recorded',
  };

  final DoseRecorder _recorder = DoseRecorder();
  final ScrollController _scroll = ScrollController();
  late String? _medication = widget.scheduleId;
  DoseState? _status;

  /// The first day of the month in view.
  late DateTime _month = _monthOf(widget.day ?? widget.readClock());

  /// The day in view. Null shows the whole [_month].
  late DateTime? _day = switch (widget.day) {
    null => null,
    final day => DateUtils.dateOnly(day),
  };

  /// The day of the first record, of all medications and of the chosen one. Null
  /// without any record.
  DateTime? _firstDay;
  DateTime? _firstDayShown;

  /// Names by medication, with those of deleted medications that still have
  /// records.
  Map<String, String> _names = const {};
  Set<String> _stopped = const {};

  /// Day headings and doses in one flat list, so the page builds only the
  /// rows on screen.
  List<Object> _items = const [];

  /// How many doses in view have each state.
  Map<DoseState, int> _counts = const {};

  /// Whether the period has a dose that needs no record yet. The list leaves it
  /// out, and nothing may say that the period has no doses.
  bool _hasScheduled = false;

  /// A deleted medication gets no new records, and the sheet would offer another
  /// one in its place.
  bool get _canRecord => _medication == null
      ? singleton.scheduleIDs.isNotEmpty
      : singleton.scheduleIDs.contains(_medication);

  bool get _isFiltered => _medication != null || _status != null;
  bool get _hasEarlier => _firstDay?.isBefore(_day ?? _month) ?? false;
  bool get _hasLater => _day != null
      ? _day!.isBefore(DateUtils.dateOnly(widget.readClock()))
      : _month.isBefore(_monthOf(widget.readClock()));

  static DateTime _monthOf(DateTime day) => DateTime(day.year, day.month);

  static String _monthName(DateTime month) =>
      '${logMonthNames[month.month - 1]} ${month.year}';

  /// The same in one line of large text.
  static String _shortMonthName(DateTime month) =>
      '${logMonthNames[month.month - 1].substring(0, 3)} ${month.year}';

  @override
  void dispose() {
    _recorder.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  void readRecords() {
    final records = singleton.doses.all;
    final entries = MedicationEntry.readAll(singleton);
    _names = {
      for (final item in records) item.scheduleId: item.name,
      for (final entry in entries) entry.id: entry.name,
    };
    _stopped = {
      for (final entry in entries)
        if (entry.isStopped) entry.id,
    };
    if (!_names.containsKey(_medication)) _medication = null;
    _firstDay = _firstDayOf(null);
    _applyFilters();
  }

  DateTime? _firstDayOf(String? medication) {
    DateTime? first;
    for (final item in singleton.doses.all) {
      if (medication != null && item.scheduleId != medication) continue;
      final at = item.record.scheduledAt;
      if (first == null || at.isBefore(first)) first = at;
    }
    // Making a local date is slow on iOS, so only the result becomes a day.
    return first == null ? null : DateUtils.dateOnly(first);
  }

  void _applyFilters() {
    final now = widget.readClock();
    final onlyDay = _day;
    _firstDayShown = _medication == null ? _firstDay : _firstDayOf(_medication);
    final days = doseDays(
      schedule: singleton.schedule,
      scheduleIds: singleton.scheduleIDs,
      doses: singleton.doses,
      scheduleId: _medication,
      first: onlyDay ?? _month,
      count: onlyDay != null
          ? 1
          : _hasLater
          ? DateUtils.getDaysInMonth(_month.year, _month.month)
          : now.day,
      now: now,
    );
    _counts = {};
    _items = [];
    _hasScheduled = false;
    for (final day in days.reversed) {
      final doses = <PlannedDose>[];
      for (final dose in day.doses) {
        final state = day.stateOf(dose, now);
        if (state == DoseState.scheduled) {
          _hasScheduled = true;
          continue;
        }
        if (_status != null && state != _status) continue;
        doses.add(dose);
        _counts[state] = (_counts[state] ?? 0) + 1;
      }
      if (doses.isEmpty) continue;
      // The bar above the list names a single day.
      if (onlyDay == null) _items.add(day.day);
      _items.addAll(doses);
    }
  }

  /// "27 taken, 1 skipped, 2 not recorded", or "1 skipped dose" for one status.
  /// The app does not know whether there was a dose where none is recorded, so it
  /// never calls that one a dose.
  String get _countText {
    final status = _status;
    if (status != null && status != DoseState.notRecorded) {
      return counted(
        _counts[status]!,
        '${_statuses[status]!.toLowerCase()} dose',
      );
    }
    return [
      for (final MapEntry(key: state, value: name) in _statuses.entries)
        if (_counts[state] case final count?) '$count ${name.toLowerCase()}',
    ].join(', ');
  }

  /// Shows [day], or [month] from its newest day on.
  void _show(DateTime month, {DateTime? day}) {
    HapticUtils.selectionClick();
    setState(() {
      _month = _monthOf(month);
      _day = day;
      _applyFilters();
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  /// Goes to the next day or month, or to the one before.
  void _step(int steps) {
    if (_day case final day?) {
      final next = DateTime(day.year, day.month, day.day + steps);
      _show(next, day: next);
    } else {
      _show(DateTime(_month.year, _month.month + steps));
    }
  }

  Future<void> _chooseMonth() async {
    final first = _monthOf(_firstDay!);
    final latest = _monthOf(widget.readClock());
    final chosen = await showFilterSheet<DateTime>(
      context,
      title: 'Choose a month',
      selected: _month,
      options: [
        for (
          var month = latest;
          !month.isBefore(first);
          month = DateTime(month.year, month.month - 1)
        )
          FilterOption(month, _monthName(month)),
      ],
    );
    if (chosen != null && mounted) _show(chosen.value);
  }

  Future<void> _chooseMedication() async {
    final chosen = await showFilterSheet<String?>(
      context,
      title: 'Medication',
      selected: _medication,
      options: [
        const FilterOption(null, 'All medications'),
        for (final MapEntry(:key, :value) in _names.entries)
          FilterOption(
            key,
            value,
            detail: !singleton.scheduleIDs.contains(key)
                ? 'Deleted'
                : _stopped.contains(key)
                ? 'Inactive'
                : null,
          ),
      ],
    );
    if (chosen == null || !mounted) return;
    setState(() {
      _medication = chosen.value;
      _applyFilters();
    });
  }

  Future<void> _chooseStatus() async {
    final chosen = await showFilterSheet<DoseState?>(
      context,
      title: 'Dose status',
      selected: _status,
      options: [
        const FilterOption(null, 'All doses'),
        for (final MapEntry(:key, :value) in _statuses.entries)
          FilterOption(key, value),
      ],
    );
    if (chosen == null || !mounted) return;
    setState(() {
      _status = chosen.value;
      _applyFilters();
    });
  }

  void _clearFilters() => setState(() {
    _medication = null;
    _status = null;
    _applyFilters();
  });

  @override
  Widget build(BuildContext context) => AppPage(
    title: 'Dose history',
    dock: !_canRecord
        ? null
        : ModernButton(
            text: 'Record a dose',
            icon: AppIcons.add,
            onPressed: () => recordAnyDose(
              context,
              _recorder,
              scheduleId: _medication,
              day: _day,
              readClock: widget.readClock,
            ),
          ),
    // AppPage reports the extent of its bars through MediaQuery, so the
    // padding needs a context below the page.
    body: Builder(
      builder: (context) => _firstDay == null
          ? PageScroll(
              child: const EmptyState(
                title: 'No doses recorded yet',
                body: 'Doses you mark as taken or skipped will appear here.',
              ),
            )
          : _buildList(context),
    ),
  );

  // Another month or day has other doses in the same place.
  Widget _buildList(BuildContext context) => SettleTouches(
    trigger: (_month, _day),
    child: PageScroll.builder(
      controller: _scroll,
      itemCount: _items.length + 2,
      itemBuilder: (context, index) {
        if (index == 0) return _buildHeader(context);
        if (index > _items.length) return _buildEnd();
        final item = _items[index - 1];
        if (item is DateTime) {
          return Padding(
            padding: EdgeInsets.only(
              top: index == 1 ? AppSpace.s4 : AppSpace.s6,
              bottom: AppSpace.s1,
            ),
            child: Semantics(
              header: true,
              child: WholeWordText(
                dayLabel(item, widget.readClock()),
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
          );
        }
        final dose = item as PlannedDose;
        return DoseHistoryRow(
          dose,
          showsName: true,
          onOpen: () => askAboutDoses(context, _recorder, [dose]),
        );
      },
    ),
  );

  Widget _buildHeader(BuildContext context) {
    final now = widget.readClock();
    final day = _day;
    final period = day == null
        ? 'in ${_monthName(_month)}'
        : 'on ${calendarDay(day, now)}';
    final unit = day == null ? 'month' : 'day';
    final medication = FilterField(
      label: 'Medication',
      value: _names[_medication] ?? 'All medications',
      isActive: _medication != null,
      onTap: _chooseMedication,
    );
    final status = FilterField(
      label: 'Dose status',
      value: _statuses[_status] ?? 'All doses',
      isActive: _status != null,
      onTap: _chooseStatus,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _PeriodBar(
          name: day == null ? _monthName(_month) : dayLabel(day, now),
          shortName: day == null ? _shortMonthName(_month) : null,
          unit: unit,
          onEarlier: _hasEarlier ? () => _step(-1) : null,
          onLater: _hasLater ? () => _step(1) : null,
          onChoose: day == null && (_hasEarlier || _hasLater)
              ? _chooseMonth
              : null,
        ),
        const SizedBox(height: AppSpace.s3),
        FilterBar(
          first: medication,
          second: status,
          ratio: 1.5,
          dropsLabels: true,
        ),
        const SizedBox(height: AppSpace.s2),
        if (_items.isNotEmpty) ...[
          FilteredCount(
            _countText,
            figures: DoseCounts([
              for (final state in _statuses.keys)
                if (_counts[state] case final count?) (state, count),
            ]),
            onClear: _isFiltered ? _clearFilters : null,
          ),
          // It explains a low count in the first month.
          if (_firstDayShown case final first? when day == null && !_hasEarlier)
            Text(
              'Your dose records begin on ${calendarDay(first, now)}.',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
        ] else if (_hasScheduled && _status == null)
          FilteredCount(
            'No doses recorded yet',
            onClear: _isFiltered ? _clearFilters : null,
          )
        else if (_isFiltered) ...[
          const SizedBox(height: AppSpace.s2),
          EmptyState(
            title: 'No matching doses',
            body: 'No doses $period match the selected filters.',
            actionLabel: 'Clear filters',
            onAction: _clearFilters,
            isPrimary: false,
          ),
        ] else
          FilteredCount('No doses $period'),
      ],
    );
  }

  /// The way on for someone who has read the list to its end.
  Widget _buildEnd() {
    final Widget? end = _day != null
        ? ModernButton(
            text: 'View all of ${logMonthNames[_month.month - 1]}',
            isOutlined: true,
            onPressed: () => _show(_month),
          )
        : _items.isNotEmpty && _hasEarlier
        ? ModernButton(
            text: 'Earlier month',
            isOutlined: true,
            onPressed: () => _step(-1),
          )
        : null;
    return end == null
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(top: AppSpace.s6),
            child: end,
          );
  }
}

/// The month or the day in view between the ways to its neighbors.
class _PeriodBar extends StatelessWidget {
  final String name;

  /// Takes the place of [name] with large text. A screen reader hears [name].
  final String? shortName;

  /// "month" or "day".
  final String unit;

  /// Null at the first and at the present one.
  final VoidCallback? onEarlier;
  final VoidCallback? onLater;

  /// Opens the list of months. Null when there is only one.
  final VoidCallback? onChoose;

  const _PeriodBar({
    required this.name,
    required this.shortName,
    required this.unit,
    required this.onEarlier,
    required this.onLater,
    required this.onChoose,
  });

  @override
  Widget build(BuildContext context) {
    Widget step(IconData icon, String label, VoidCallback? onPressed) =>
        IconButton(
          style: IconButton.styleFrom(
            fixedSize: const Size.square(AppSpace.control),
          ),
          tooltip: label,
          onPressed: onPressed,
          icon: Icon(icon, size: 22),
        );
    return Row(
      children: [
        step(AppIcons.back, 'Earlier $unit', onEarlier),
        const SizedBox(width: AppSpace.s2),
        Expanded(
          child: Semantics(
            container: true,
            header: true,
            button: onChoose != null,
            liveRegion: true,
            hint: onChoose == null ? null : 'Opens the list of months',
            child: InkWell(
              onTap: onChoose,
              borderRadius: BorderRadius.circular(AppRadius.control),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: AppSpace.control),
                child: Center(
                  child: DefaultTextStyle.merge(
                    textAlign: TextAlign.center,
                    child: WholeWordText(
                      usesLargeText(context) ? shortName ?? name : name,
                      semanticsLabel: name,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: AppSpace.s2),
        step(AppIcons.forward, 'Later $unit', onLater),
      ],
    );
  }
}

/// One dose of an earlier day: when it was scheduled, and what was recorded.
class DoseHistoryRow extends StatelessWidget {
  final PlannedDose dose;

  /// False on a page about one medication.
  final bool showsName;

  /// Opens the options for the dose.
  final VoidCallback onOpen;

  const DoseHistoryRow(
    this.dose, {
    super.key,
    required this.showsName,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final now = DateTime.now();
    final slot = dose.slot;
    final day = dose.day;
    final scheduled = slot != null
        ? 'Scheduled for ${clockTime(context, slot)}'
        : dose.isUnscheduled
        ? unscheduledDose
        : null;
    final status = doseStatus(context, dose, now);

    return Semantics(
      button: true,
      label: [
        if (showsName) dose.name,
        if (day != null) shortDayLabel(day, now),
        ?scheduled,
        status,
      ].join(', '),
      hint: 'Opens the options for this dose',
      onTap: onOpen,
      child: ExcludeSemantics(
        child: InkWell(
          onTap: onOpen,
          borderRadius: BorderRadius.circular(AppRadius.control),
          child: Container(
            constraints: const BoxConstraints(minHeight: AppSpace.row),
            padding: const EdgeInsets.symmetric(vertical: AppSpace.s2),
            child: usesLargeText(context)
                ? _large(context, now, status)
                : Row(
                    children: [
                      DosePhaseMark(dose.phaseAt(now)),
                      const SizedBox(width: AppSpace.s3),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (showsName)
                              MedicationName(
                                dose.name,
                                style: textTheme.titleSmall,
                              ),
                            if (scheduled != null)
                              Text(
                                scheduled,
                                style: textTheme.bodyMedium?.copyWith(
                                  color: showsName ? null : colors.textPrimary,
                                ),
                              ),
                            _status(context, status),
                          ],
                        ),
                      ),
                      const SizedBox(width: AppSpace.s3),
                      const RowChevron(),
                    ],
                  ),
          ),
        ),
      ),
    );
  }

  Widget _status(BuildContext context, String status) => WholeWordText(
    status,
    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
      color: dose.isTaken ? context.colors.medication : null,
    ),
  );

  /// The time leads, as in the plan of today. The words below it have the whole
  /// width.
  Widget _large(BuildContext context, DateTime now, String status) {
    final textTheme = Theme.of(context).textTheme;
    final slot = dose.slot;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            DosePhaseMark(dose.phaseAt(now)),
            const SizedBox(width: AppSpace.s2),
            Expanded(
              child: slot == null
                  ? _status(context, status)
                  : Text(clockTime(context, slot), style: textTheme.bodyLarge),
            ),
            const RowChevron(),
          ],
        ),
        if (showsName) MedicationName(dose.name, style: textTheme.titleSmall),
        if (slot != null)
          _status(context, status)
        else if (dose.isUnscheduled)
          Text(unscheduledDose, style: textTheme.bodyMedium),
      ],
    );
  }
}
