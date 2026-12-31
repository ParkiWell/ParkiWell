import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../utils/words.dart';
import '../widgets/app_modal.dart';
import '../widgets/choice_row.dart';
import '../widgets/liquid_glass.dart' show SectionHeading;
import '../widgets/modern_button.dart';
import '../widgets/sheet_frame.dart';
import 'recovery_data.dart';

/// A range of session lengths. The sections of a library and its filter use the
/// same ranges.
enum SessionLength {
  short('Under 15 minutes', 'Under 15 min', 0, 15),
  medium('15 to 30 minutes', '15 to 30 min', 15, 31),
  long('Over 30 minutes', 'Over 30 min', 31, 1 << 30);

  const SessionLength(this.label, this.shortLabel, this._from, this._to);

  final String label;

  /// For the line that names the active filters.
  final String shortLabel;
  final int _from;
  final int _to;

  bool contains(GuidedSession session) => switch (session.minutes) {
    final minutes? => minutes >= _from && minutes < _to,
    null => false,
  };
}

/// "1 video" or "13 videos".
String videoCount(int count) => counted(count, 'video');

/// What a person looks for in a library. Every part narrows the list.
class LibraryFilter {
  const LibraryFilter({this.words = '', this.length, this.chairOnly = false});

  /// The search.
  final String words;

  /// Null shows every length.
  final SessionLength? length;
  final bool chairOnly;

  LibraryFilter withWords(String words) =>
      LibraryFilter(words: words, length: length, chairOnly: chairOnly);

  LibraryFilter withLength(SessionLength? length) =>
      LibraryFilter(words: words, length: length, chairOnly: chairOnly);

  LibraryFilter withChair({required bool only}) =>
      LibraryFilter(words: words, length: length, chairOnly: only);

  bool get hasWords => words.trim().isNotEmpty;

  /// The choices of the filter sheet in words, without the search.
  List<String> get choices => [?length?.shortLabel, if (chairOnly) seatedLabel];

  bool get isActive => hasWords || choices.isNotEmpty;

  static const String seatedLabel = 'Seated or with a chair';

  /// Finds each word of the search in the title, the description, or the source.
  bool matches(GuidedSession session) {
    if (chairOnly && !session.usesChair) return false;
    if (length?.contains(session) == false) return false;
    final text = '${session.title} ${session.description} ${session.source}'
        .toLowerCase();
    return words
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .every((word) => text.contains(word));
  }
}

/// Opens the filters for a library of [sessions].
///
/// A choice applies at once and [onChanged] hears of it, so every way to close
/// the sheet keeps the choices.
Future<void> showLibraryFilters(
  BuildContext context, {
  required List<GuidedSession> sessions,
  required LibraryFilter filter,
  required ValueChanged<LibraryFilter> onChanged,
}) => showAppSheet<void>(
  context: context,
  builder: (_) => _LibraryFilterSheet(
    sessions: sessions,
    filter: filter,
    onChanged: onChanged,
  ),
);

class _LibraryFilterSheet extends StatefulWidget {
  const _LibraryFilterSheet({
    required this.sessions,
    required this.filter,
    required this.onChanged,
  });

  final List<GuidedSession> sessions;
  final LibraryFilter filter;
  final ValueChanged<LibraryFilter> onChanged;

  @override
  State<_LibraryFilterSheet> createState() => _LibraryFilterSheetState();
}

class _LibraryFilterSheetState extends State<_LibraryFilterSheet> {
  late LibraryFilter _filter = widget.filter;

  void _choose(LibraryFilter filter) {
    HapticUtils.selectionClick();
    setState(() => _filter = filter);
    widget.onChanged(filter);
  }

  int _countOf(LibraryFilter filter) =>
      widget.sessions.where(filter.matches).length;

  @override
  Widget build(BuildContext context) {
    final count = _countOf(_filter);
    // A filter that no video of the library matches is left out.
    final lengths = SessionLength.values.where(
      (length) => widget.sessions.any(length.contains),
    );
    return SheetFrame(
      title: 'Filters',
      action: ModernButton(
        text: count == 0 ? 'No matching videos' : 'Show ${videoCount(count)}',
        onPressed: () => Navigator.pop(context),
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SectionHeading(title: 'Duration'),
            for (final length in [null, ...lengths])
              _row(
                label: length?.label ?? 'Any duration',
                filter: _filter.withLength(length),
                isSelected: _filter.length == length,
              ),
            if (widget.sessions.any((session) => session.usesChair)) ...[
              const SizedBox(height: AppSpace.s6),
              const SectionHeading(title: 'Position'),
              _row(
                label: LibraryFilter.seatedLabel,
                filter: _filter.withChair(only: true),
                isSelected: _filter.chairOnly,
                isExclusive: false,
                onTap: () =>
                    _choose(_filter.withChair(only: !_filter.chairOnly)),
              ),
            ],
            const SizedBox(height: AppSpace.s2),
            // It keeps its place without a filter. The rows would otherwise move
            // under the finger with the first choice.
            TextActionButton(
              text: 'Reset filters',
              onPressed: _filter.choices.isEmpty
                  ? null
                  : () => _choose(LibraryFilter(words: _filter.words)),
            ),
          ],
        ),
      ),
    );
  }

  /// One choice, with the number of videos that [filter] shows.
  Widget _row({
    required String label,
    required LibraryFilter filter,
    required bool isSelected,
    bool isExclusive = true,
    VoidCallback? onTap,
  }) {
    final count = _countOf(filter);
    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.s2),
      child: ChoiceRow(
        label: label,
        selected: isSelected,
        exclusive: isExclusive,
        semanticLabel: '$label, ${videoCount(count)}',
        trailing: Text('$count', style: Theme.of(context).textTheme.bodyMedium),
        onTap: onTap ?? () => _choose(filter),
      ),
    );
  }
}
