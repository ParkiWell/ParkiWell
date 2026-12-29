import 'package:flutter/material.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../widgets/app_page.dart';
import '../widgets/modern_button.dart';
import 'day_words.dart';
import 'health_records.dart';
import 'severity_picker.dart';
import 'saved_symptom.dart';
import 'symptom_row.dart';

/// Every saved symptom, newest first, grouped by day.
class LogScreen extends StatefulWidget {
  const LogScreen({super.key});

  @override
  State<LogScreen> createState() => _LogScreenState();
}

class _LogScreenState extends State<LogScreen> with HealthRecordsListener {
  int _count = 0;
  int _streak = 0;

  /// Day headings and entries in one flat list, so the page builds only the
  /// rows on screen however long the history is.
  List<Object> _items = const [];

  @override
  void readRecords() {
    final entries = SavedSymptom.readAll(singleton);
    _count = entries.length;
    _streak = loggingStreak(entries, DateTime.now());
    _items = [
      for (final group in groupByDay(entries)) ...[
        _DayHeading(
          group.day,
          isFirst: identical(group.entries.first, entries.first),
        ),
        ...group.entries,
      ],
    ];
  }

  String get _summary {
    final total = '$_count ${_count == 1 ? 'symptom' : 'symptoms'} logged.';
    // A streak shows once it is worth noting. A zero would read as failure.
    return _streak >= 2 ? '$total $_streak days in a row.' : total;
  }

  @override
  Widget build(BuildContext context) {
    return AppPage(
      title: 'Symptom history',
      dock: ModernButton(
        text: _count == 0 ? 'Log your first symptom' : 'Log a symptom',
        icon: AppIcons.add,
        // The history stays under the form, so saving returns here.
        onPressed: () => Navigator.of(context).pushNamed('/editLogScreen'),
      ),
      // AppPage reports the extent of its bars through MediaQuery, so the
      // padding needs a context below the page.
      body: Builder(
        builder: (context) =>
            _count == 0 ? const _EmptyHistory() : _buildList(context),
      ),
    );
  }

  Widget _buildList(BuildContext context) {
    return ListView.builder(
      padding: pagePadding(context),
      itemCount: _items.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) {
          return Text(_summary, style: Theme.of(context).textTheme.bodyLarge);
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
}

class _DayHeading extends StatelessWidget {
  final DateTime? day;
  final bool isFirst;

  const _DayHeading(this.day, {required this.isFirst});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(top: isFirst ? 24 : 32, bottom: 6),
      child: Semantics(
        header: true,
        child: Text(
          dayLabel(day, DateTime.now()),
          textScaler: MediaQuery.textScalerOf(
            context,
          ).clamp(maxScaleFactor: 1.5),
          style: Theme.of(context).textTheme.titleLarge,
        ),
      ),
    );
  }
}

class _EmptyHistory extends StatelessWidget {
  const _EmptyHistory();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;

    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        padding: pagePadding(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(height: box.maxHeight * 0.12),
            ExcludeSemantics(
              child: SizedBox(
                width: 188,
                height: 120,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (final severity in Severity.values)
                      Expanded(
                        child: Container(
                          margin: const EdgeInsets.only(right: 10),
                          height: 120 * (0.36 + 0.16 * severity.index),
                          decoration: BoxDecoration(
                            color: severityFill(colors, severity.level),
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 32),
            Semantics(
              header: true,
              child: Text(
                'See how your days compare',
                style: textTheme.headlineMedium,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Log a symptom when you notice one. Each entry appears here '
              'under its day, ready to show your care team.',
              style: textTheme.bodyLarge?.copyWith(color: colors.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}
