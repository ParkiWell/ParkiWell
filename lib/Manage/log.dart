import 'package:flutter/material.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../widgets/app_page.dart';
import '../widgets/empty_state.dart';
import '../widgets/modern_button.dart';
import 'day_words.dart';
import 'health_records.dart';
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

  /// Day headings and entries in one flat list, so the page builds only the
  /// rows on screen however long the history is.
  List<Object> _items = const [];

  @override
  void readRecords() {
    final entries = SavedSymptom.readAll(singleton);
    _count = entries.length;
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
        builder: (context) => _count == 0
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
          return Text(
            _count == 1 ? '1 symptom entry' : '$_count symptom entries',
            style: Theme.of(context).textTheme.bodyMedium,
          );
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
