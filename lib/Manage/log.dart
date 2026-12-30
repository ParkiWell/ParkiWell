import 'package:flutter/material.dart';

import '../services/symptom_trend.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/date_words.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_page.dart';
import '../widgets/empty_state.dart';
import '../widgets/modern_button.dart';
import 'health_records.dart';
import 'record_filter.dart';
import 'record_summary.dart';
import 'saved_symptom.dart';
import 'symptom_row.dart';

/// Every saved symptom, newest first, grouped by day. The list can be limited
/// to one symptom, to a period, or to both.
class LogScreen extends StatefulWidget {
  const LogScreen({super.key});

  @override
  State<LogScreen> createState() => _LogScreenState();
}

class _LogScreenState extends State<LogScreen> with HealthRecordsListener {
  List<SavedSymptom> _entries = const [];

  /// How many entries pass the filters.
  int _count = 0;

  /// Day headings and entries in one flat list, so the page builds only the
  /// rows on screen however long the history is.
  List<Object> _items = const [];

  /// Null shows every symptom.
  String? _symptom;

  /// Null shows all time.
  TrendRange? _range;

  bool get _isFiltered => _symptom != null || _range != null;

  @override
  void readRecords() {
    _entries = SavedSymptom.readAll(singleton);
    // Deleting the last entry of a symptom also removes it from the filter.
    if (!_entries.any((entry) => entry.title == _symptom)) _symptom = null;
    _applyFilters();
  }

  void _applyFilters() {
    final from = _range?.startAt(DateTime.now());
    final shown = [
      for (final entry in _entries)
        if ((_symptom == null || entry.title == _symptom) &&
            (from == null || !(entry.at?.isBefore(from) ?? true)))
          entry,
    ];
    _count = shown.length;
    _items = [
      for (final group in groupByDay(shown)) ...[
        _DayHeading(
          group.day,
          isFirst: identical(group.entries.first, shown.first),
        ),
        ...group.entries,
      ],
    ];
  }

  Future<void> _chooseSymptom() async {
    final counts = <String, int>{};
    for (final entry in _entries) {
      counts[entry.title] = (counts[entry.title] ?? 0) + 1;
    }
    final names = counts.keys.toList()
      ..sort((a, b) {
        final byCount = counts[b]!.compareTo(counts[a]!);
        return byCount != 0 ? byCount : a.compareTo(b);
      });
    final chosen = await showFilterSheet<String?>(
      context,
      title: 'Filter by symptom',
      selected: _symptom,
      options: [
        FilterOption(null, 'All symptoms', detail: entryCount(_entries.length)),
        for (final name in names)
          FilterOption(name, name, detail: entryCount(counts[name]!)),
      ],
    );
    if (chosen == null || !mounted) return;
    setState(() {
      _symptom = chosen.value;
      _applyFilters();
    });
  }

  Future<void> _chooseRange() async {
    final chosen = await showFilterSheet<TrendRange?>(
      context,
      title: 'Filter by period',
      selected: _range,
      options: [
        const FilterOption(null, 'All time'),
        for (final range in TrendRange.values) FilterOption(range, range.title),
      ],
    );
    if (chosen == null || !mounted) return;
    setState(() {
      _range = chosen.value;
      _applyFilters();
    });
  }

  void _clearFilters() => setState(() {
    _symptom = null;
    _range = null;
    _applyFilters();
  });

  @override
  Widget build(BuildContext context) {
    return AppPage(
      title: 'Symptom history',
      dock: ModernButton(
        text: 'Log a symptom',
        icon: AppIcons.add,
        // The history stays under the form, so saving returns here.
        onPressed: () => Navigator.of(context).pushNamed('/editLogScreen'),
      ),
      // AppPage reports the extent of its bars through MediaQuery, so the
      // padding needs a context below the page.
      body: Builder(
        builder: (context) => _entries.isEmpty
            ? SingleChildScrollView(
                padding: pagePadding(context),
                child: const EmptyState(
                  title: 'No symptom entries yet',
                  body: 'Log a symptom to start building your history.',
                ),
              )
            : _buildList(context),
      ),
    );
  }

  Widget _buildList(BuildContext context) {
    return ListView.builder(
      padding: pagePadding(context),
      itemCount: _items.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) {
          return _buildHeader(context);
        }
        return switch (_items[index - 1]) {
          final SavedSymptom entry => SymptomRow(
            key: ValueKey(entry.id),
            entry: entry,
          ),
          final heading => heading as Widget,
        };
      },
    );
  }

  Widget _buildHeader(BuildContext context) {
    final symptom = FilterField(
      label: 'Symptom',
      value: _symptom ?? 'All symptoms',
      onTap: _chooseSymptom,
    );
    final period = FilterField(
      label: 'Period',
      value: _range?.title ?? 'All time',
      onTap: _chooseRange,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (usesLargeText(context)) ...[
          symptom,
          const SizedBox(height: AppSpace.s3),
          period,
        ] else
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: symptom),
                const SizedBox(width: AppSpace.s3),
                Expanded(child: period),
              ],
            ),
          ),
        const SizedBox(height: AppSpace.s2),
        AdaptiveRow(
          stackedGap: 0,
          trailing: TextActionButton(
            text: 'Share a summary',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => RecordSummaryScreen(
                  range: _range ?? TrendRange.threeMonths,
                ),
              ),
            ),
          ),
          child: Semantics(
            liveRegion: true,
            child: Text(
              _count == 1 ? '1 symptom entry' : '$_count symptom entries',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
        ),
        if (_count == 0 && _isFiltered) ...[
          const SizedBox(height: AppSpace.s4),
          EmptyState(
            title: 'No matching entries',
            body: 'No symptom entries match the selected symptom and period.',
            actionLabel: 'Clear filters',
            onAction: _clearFilters,
            isPrimary: false,
          ),
        ],
      ],
    );
  }
}

class _DayHeading extends StatelessWidget {
  final DateTime? day;
  final bool isFirst;

  const _DayHeading(this.day, {required this.isFirst});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        top: isFirst ? AppSpace.s4 : AppSpace.s6,
        bottom: AppSpace.s1,
      ),
      child: Semantics(
        header: true,
        child: Text(
          dayLabel(day, DateTime.now()),
          style: Theme.of(context).textTheme.titleLarge,
        ),
      ),
    );
  }
}
