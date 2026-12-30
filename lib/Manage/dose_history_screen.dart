import 'package:flutter/material.dart';

import '../home/dose_recorder.dart' show DoseRecorder;
import '../home/dose_words.dart';
import '../services/today_plan.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/date_words.dart';
import '../utils/haptic_utils.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_page.dart';
import '../widgets/canvas_rows.dart' show RowChevron;
import '../widgets/empty_state.dart';
import '../widgets/modern_button.dart';
import '../widgets/settle_touches.dart';
import '../widgets/updates_while_shown.dart';
import 'dose_mark.dart';
import 'health_records.dart';
import 'medication_day.dart';
import 'record_filter.dart';
import 'record_doses.dart';

/// The doses of one month, newest day first, with the scheduled ones that have no
/// record. The list can be limited to one medication, to one status, or to both,
/// and a dose opens its options.
class DoseHistoryScreen extends StatefulWidget {
  /// The medication to start with. Null shows all of them.
  final String? scheduleId;

  const DoseHistoryScreen({super.key, this.scheduleId});

  @override
  State<DoseHistoryScreen> createState() => _DoseHistoryScreenState();
}

/// A dose in the list, and whether it was taken in addition to the others.
typedef _ListedDose = ({PlannedDose dose, bool isAdditional});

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
  DateTime _month = _monthOf(DateTime.now());

  /// Null without any record.
  DateTime? _firstMonth;

  /// Names by medication, with those of deleted medications that still have
  /// records.
  Map<String, String> _names = const {};
  Set<String> _stopped = const {};

  /// Day headings and doses in one flat list, so the page builds only the
  /// rows on screen.
  List<Object> _items = const [];
  int _count = 0;

  bool get _isFiltered => _medication != null || _status != null;
  bool get _hasEarlier => _firstMonth?.isBefore(_month) ?? false;
  bool get _hasLater => _month.isBefore(_monthOf(DateTime.now()));

  static DateTime _monthOf(DateTime day) => DateTime(day.year, day.month);

  static String _monthName(DateTime month) =>
      '${logMonthNames[month.month - 1]} ${month.year}';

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
    _firstMonth = records.isEmpty
        ? null
        : _monthOf(
            records
                .map((item) => item.record.scheduledAt)
                .reduce((a, b) => a.isBefore(b) ? a : b),
          );
    if (!_names.containsKey(_medication)) _medication = null;
    _applyFilters();
  }

  void _applyFilters() {
    final now = DateTime.now();
    final days = doseDays(
      schedule: singleton.schedule,
      scheduleIds: singleton.scheduleIDs,
      doses: singleton.doses,
      scheduleId: _medication,
      first: _month,
      count: _hasLater
          ? DateUtils.getDaysInMonth(_month.year, _month.month)
          : now.day,
      now: now,
    );
    _count = 0;
    _items = [];
    for (final day in days.reversed) {
      final doses = <_ListedDose>[
        for (final dose in day.doses)
          if (day.stateOf(dose, now) case final state
              when state != DoseState.scheduled &&
                  (_status == null || state == _status))
            (dose: dose, isAdditional: isAdditionalDose(dose, day.doses)),
      ];
      if (doses.isEmpty) continue;
      _count += doses.length;
      _items
        ..add(day.day)
        ..addAll(doses);
    }
  }

  /// Shows [month] from its newest day on.
  void _showMonth(DateTime month) {
    HapticUtils.selectionClick();
    setState(() {
      _month = month;
      _applyFilters();
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _step(int months) =>
      _showMonth(DateTime(_month.year, _month.month + months));

  Future<void> _chooseMonth() async {
    final first = _firstMonth!;
    final latest = _monthOf(DateTime.now());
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
    if (chosen != null && mounted) _showMonth(chosen.value);
  }

  Future<void> _chooseMedication() async {
    final chosen = await showFilterSheet<String?>(
      context,
      title: 'Filter by medication',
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
                ? 'Stopped'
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
      title: 'Filter by status',
      selected: _status,
      options: [
        const FilterOption(null, 'All'),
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
    // AppPage reports the extent of its bars through MediaQuery, so the
    // padding needs a context below the page.
    body: Builder(
      builder: (context) => _firstMonth == null
          ? PageScroll(
              child: const EmptyState(
                title: 'No doses recorded yet',
                body: 'Doses you mark as taken or skipped will appear here.',
              ),
            )
          : _buildList(context),
    ),
  );

  // Another month has other doses in the same place.
  Widget _buildList(BuildContext context) => SettleTouches(
    trigger: _month,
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
                dayLabel(item, DateTime.now()),
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
          );
        }
        final (:dose, :isAdditional) = item as _ListedDose;
        return DoseHistoryRow(
          dose,
          showsName: true,
          isAdditional: isAdditional,
          onOpen: () => askAboutDoses(context, _recorder, [dose]),
        );
      },
    ),
  );

  Widget _buildHeader(BuildContext context) {
    final month = _monthName(_month);
    final medication = FilterField(
      label: 'Medication',
      value: _names[_medication] ?? 'All medications',
      isActive: _medication != null,
      onTap: _chooseMedication,
    );
    final status = FilterField(
      label: 'Status',
      value: _statuses[_status] ?? 'All',
      isActive: _status != null,
      onTap: _chooseStatus,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _MonthBar(
          name: month,
          onEarlier: _hasEarlier ? () => _step(-1) : null,
          onLater: _hasLater ? () => _step(1) : null,
          onChoose: _hasEarlier || _hasLater ? _chooseMonth : null,
        ),
        const SizedBox(height: AppSpace.s3),
        if (usesLargeText(context)) ...[
          medication,
          const SizedBox(height: AppSpace.s3),
          status,
        ] else
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(flex: 3, child: medication),
                const SizedBox(width: AppSpace.s3),
                Expanded(flex: 2, child: status),
              ],
            ),
          ),
        const SizedBox(height: AppSpace.s2),
        if (_count > 0)
          FilteredCount(
            _isFiltered
                ? '${_count == 1 ? '1 matching dose' : '$_count matching doses'} '
                      'in $month'
                : '${_count == 1 ? '1 dose' : '$_count doses'} in $month',
            onClear: _isFiltered ? _clearFilters : null,
          )
        else if (_isFiltered) ...[
          const SizedBox(height: AppSpace.s2),
          EmptyState(
            title: 'No matching doses',
            body: 'No doses in $month match the selected filters.',
            actionLabel: 'Clear filters',
            onAction: _clearFilters,
            isPrimary: false,
          ),
        ] else
          FilteredCount('No doses in $month'),
      ],
    );
  }

  /// The way on for someone who has read the month to its first day.
  Widget _buildEnd() => !_hasEarlier || _items.isEmpty
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(top: AppSpace.s6),
          child: ModernButton(
            text: 'Earlier month',
            isOutlined: true,
            onPressed: () => _step(-1),
          ),
        );
}

/// The month in view between the ways to its neighbors.
class _MonthBar extends StatelessWidget {
  final String name;

  /// Null at the first and at the present month.
  final VoidCallback? onEarlier;
  final VoidCallback? onLater;

  /// Opens the list of months. Null when there is only one.
  final VoidCallback? onChoose;

  const _MonthBar({
    required this.name,
    required this.onEarlier,
    required this.onLater,
    required this.onChoose,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    Widget step(IconData icon, String label, VoidCallback? onPressed) =>
        IconButton.outlined(
          style: IconButton.styleFrom(
            fixedSize: const Size.square(AppSpace.control),
            backgroundColor: onPressed == null ? null : colors.surface,
            side: BorderSide(
              color: onPressed == null ? colors.divider : colors.border,
              width: AppEdge.control,
            ),
          ),
          tooltip: label,
          onPressed: onPressed,
          icon: Icon(icon, size: 22),
        );
    return Row(
      children: [
        step(AppIcons.back, 'Earlier month', onEarlier),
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
                      name,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: AppSpace.s2),
        step(AppIcons.forward, 'Later month', onLater),
      ],
    );
  }
}

/// One dose of an earlier day: when it was scheduled, and what was recorded.
class DoseHistoryRow extends StatelessWidget {
  final PlannedDose dose;

  /// False on a page about one medication.
  final bool showsName;

  /// See [isAdditionalDose].
  final bool isAdditional;

  /// Opens the options for the dose.
  final VoidCallback onOpen;

  const DoseHistoryRow(
    this.dose, {
    super.key,
    required this.showsName,
    required this.onOpen,
    this.isAdditional = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final now = DateTime.now();
    final slot = dose.slot;
    final scheduled = slot != null
        ? 'Scheduled for ${clockTime(context, slot)}'
        : isAdditional
        ? 'Additional dose'
        : null;
    final status = dose.record == null
        ? 'Not recorded'
        : recordLabel(context, dose.record!, now);
    final day = dose.at;

    return Semantics(
      button: true,
      label: [
        if (showsName) dose.name,
        if (day != null) shortDayLabel(slot ?? dose.record!.scheduledAt, now),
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
            constraints: const BoxConstraints(minHeight: 56),
            padding: const EdgeInsets.symmetric(vertical: AppSpace.s2),
            child: Row(
              children: [
                // Large text needs the width, and the words give the state.
                if (!usesLargeText(context)) ...[
                  DosePhaseMark(dose.phaseAt(now)),
                  const SizedBox(width: AppSpace.s3),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (showsName)
                        WholeWordText(dose.name, style: textTheme.titleSmall),
                      if (scheduled != null)
                        Text(
                          scheduled,
                          style: textTheme.bodyMedium?.copyWith(
                            color: showsName ? null : colors.textPrimary,
                          ),
                        ),
                      Text(
                        status,
                        style: textTheme.bodyMedium?.copyWith(
                          color: dose.isTaken ? colors.medication : null,
                        ),
                      ),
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
}
