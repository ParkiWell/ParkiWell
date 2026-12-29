import 'package:flutter/material.dart';

import '../singleton.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/canvas_rows.dart' show RowChevron;
import '../widgets/sheet_frame.dart';
import 'recovery_data.dart';

/// Asks which guided session was finished. The planned sessions come first,
/// then the rest of each library.
Future<GuidedSession?> showSessionPickerSheet(
  BuildContext context, {
  required Singleton singleton,
  required List<GuidedSession> plan,
}) {
  final planned = {for (final session in plan) session.videoId};
  List<GuidedSession> rest(
    Map<String, List<String>> catalog,
    PracticeKind kind,
  ) => [
    for (final MapEntry(:key, :value) in catalog.entries)
      if (!planned.contains(key)) GuidedSession.fromCatalog(key, kind, value),
  ];
  return showModalBottomSheet<GuidedSession>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _SessionPickerSheet(
      groups: [
        if (plan.isNotEmpty) ('Suggested', plan),
        ('Movement', rest(singleton.exercises, PracticeKind.movement)),
        ('Speech', rest(singleton.speeches, PracticeKind.speech)),
      ],
    ),
  );
}

class _SessionPickerSheet extends StatelessWidget {
  final List<(String, List<GuidedSession>)> groups;

  const _SessionPickerSheet({required this.groups});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final items = <Object>[
      for (final (name, sessions) in groups) ...[name, ...sessions],
    ];
    return SheetFrame(
      title: 'Which session did you complete?',
      child: ListView.builder(
        shrinkWrap: true,
        itemCount: items.length,
        itemBuilder: (context, index) => switch (items[index]) {
          final GuidedSession session => _PickerRow(session: session),
          final name => Padding(
            padding: EdgeInsets.only(
              top: index == 0 ? 0 : AppSpace.s6,
              bottom: AppSpace.s1,
            ),
            child: Semantics(
              header: true,
              child: Text('$name', style: textTheme.titleLarge),
            ),
          ),
        },
      ),
    );
  }
}

class _PickerRow extends StatelessWidget {
  final GuidedSession session;

  const _PickerRow({required this.session});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Semantics(
      button: true,
      label: '${session.title}. ${session.spokenSummary}',
      excludeSemantics: true,
      onTap: () => Navigator.pop(context, session),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: () {
            HapticUtils.selectionClick();
            Navigator.pop(context, session);
          },
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 64),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(session.title, style: textTheme.titleSmall),
                        const SizedBox(height: 2),
                        MetadataLine([
                          session.kind.label,
                          ?session.lengthLabel,
                        ]),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  const RowChevron(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
