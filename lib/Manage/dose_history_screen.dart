import 'package:flutter/material.dart';

import '../home/dose_recorder.dart' show DoseRecorder;
import '../home/dose_words.dart';
import '../services/today_plan.dart';
import '../theme/app_theme.dart';
import '../utils/date_words.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_page.dart';
import '../widgets/canvas_rows.dart' show RowChevron;
import '../widgets/empty_state.dart';
import '../widgets/modern_button.dart';
import 'health_records.dart';
import 'medication_day.dart';
import 'record_filter.dart';
import 'record_doses.dart';

/// The doses of the past, newest day first, with the scheduled ones that have
/// no record. The list can be limited to one medication, to one status, or to
/// both, and a dose opens its recording options.
class DoseHistoryScreen extends StatefulWidget {
  /// The medication to start with. Null shows all of them.
  final String? scheduleId;

  const DoseHistoryScreen({super.key, this.scheduleId});

  @override
  State<DoseHistoryScreen> createState() => _DoseHistoryScreenState();
}

class _DoseHistoryScreenState extends State<DoseHistoryScreen>
    with HealthRecordsListener {
  /// Days added each time. A long history does not have to be read at once.
  static const int _step = 30;

  static const Map<DoseState, String> _statuses = {
    DoseState.taken: 'Taken',
    DoseState.skipped: 'Skipped',
    DoseState.notRecorded: 'Not recorded',
  };

  final DoseRecorder _recorder = DoseRecorder();
  late String? _medication = widget.scheduleId;
  DoseState? _status;
  int _dayCount = _step;

  /// Names by medication, with those of deleted medications that still have
  /// records.
  Map<String, String> _names = const {};
  DateTime? _firstDay;

  /// Day headings and doses in one flat list, so the page builds only the
  /// rows on screen.
  List<Object> _items = const [];
  int _count = 0;

  bool get _isFiltered => _medication != null || _status != null;

  @override
  void dispose() {
    _recorder.dispose();
    super.dispose();
  }

  @override
  void readRecords() {
    final records = readDoseRecords(singleton.medicationEvents);
    _names = {
      for (final item in records) item.scheduleId: item.name,
      for (final entry in MedicationEntry.readAll(singleton))
        entry.id: entry.name,
    };
    _firstDay = records.isEmpty
        ? null
        : records
              .map((item) => item.record.scheduledAt)
              .reduce((a, b) => a.isBefore(b) ? a : b);
    if (!_names.containsKey(_medication)) _medication = null;
    _applyFilters();
  }

  DateTime _startAt(DateTime now) =>
      DateTime(now.year, now.month, now.day - _dayCount + 1);

  void _applyFilters() {
    final now = DateTime.now();
    final days = doseDays(
      schedule: singleton.schedule,
      scheduleIds: singleton.scheduleIDs,
      medicationEvents: singleton.medicationEvents,
      scheduleId: _medication,
      first: _startAt(now),
      count: _dayCount,
      now: now,
    );
    _count = 0;
    _items = [];
    for (final day in days.reversed) {
      final doses = [
        for (final dose in day.doses)
          if (day.stateOf(dose, now) case final state
              when state != DoseState.scheduled &&
                  (_status == null || state == _status))
            dose,
      ];
      if (doses.isEmpty) continue;
      _count += doses.length;
      _items
        ..add(day.day)
        ..addAll(doses);
    }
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
            detail: singleton.scheduleIDs.contains(key) ? null : 'Deleted',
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
      builder: (context) => _firstDay == null
          ? SingleChildScrollView(
              padding: pagePadding(context),
              child: const EmptyState(
                title: 'No doses recorded yet',
                body: 'Doses you mark as taken or skipped will appear here.',
              ),
            )
          : _buildList(context),
    ),
  );

  Widget _buildList(BuildContext context) => ListView.builder(
    padding: pagePadding(context),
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
            child: Text(
              dayLabel(item, DateTime.now()),
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
        );
      }
      final dose = item as PlannedDose;
      return DoseHistoryRow(
        dose,
        showsName: true,
        onOpen: dose.canChange
            ? () => askAboutDoses(context, _recorder, [dose])
            : null,
      );
    },
  );

  Widget _buildHeader(BuildContext context) {
    final medication = FilterField(
      label: 'Medication',
      value: _names[_medication] ?? 'All medications',
      onTap: _chooseMedication,
    );
    final status = FilterField(
      label: 'Status',
      value: _statuses[_status] ?? 'All',
      onTap: _chooseStatus,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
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
        const SizedBox(height: AppSpace.s3),
        Semantics(
          liveRegion: true,
          child: Text(
            '${_count == 1 ? '1 dose' : '$_count doses'} in the last '
            '$_dayCount days',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ),
        if (_count == 0 && _isFiltered) ...[
          const SizedBox(height: AppSpace.s4),
          EmptyState(
            title: 'No matching doses',
            body: 'No doses in this period match the selected filters.',
            actionLabel: 'Clear filters',
            onAction: _clearFilters,
            isPrimary: false,
          ),
        ],
      ],
    );
  }

  Widget _buildEnd() {
    if (!_firstDay!.isBefore(_startAt(DateTime.now()))) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.s4),
      child: TextActionButton(
        text: 'View earlier days',
        onPressed: () => setState(() {
          _dayCount += _step;
          _applyFilters();
        }),
      ),
    );
  }
}

/// One dose of an earlier day: when it was scheduled, and what was recorded.
class DoseHistoryRow extends StatelessWidget {
  final PlannedDose dose;

  /// False on a page about one medication.
  final bool showsName;

  /// Opens the recording options. Null for a dose of a deleted medication.
  final VoidCallback? onOpen;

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
    final scheduled = slot == null
        ? null
        : 'Scheduled for ${clockTime(context, slot)}';
    final status = dose.record == null
        ? 'Not recorded'
        : recordLabel(context, dose.record!, now);
    final day = dose.at;

    return Semantics(
      button: onOpen != null,
      label: [
        if (showsName) dose.name,
        if (day != null) shortDayLabel(slot ?? dose.record!.scheduledAt, now),
        ?scheduled,
        status,
      ].join(', '),
      hint: onOpen == null ? null : 'Opens the recording options',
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
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (showsName)
                        Text(dose.name, style: textTheme.titleSmall),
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
                if (onOpen != null) ...[
                  const SizedBox(width: AppSpace.s3),
                  const RowChevron(),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
