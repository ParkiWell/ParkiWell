import 'dart:async';

import 'package:flutter/material.dart';

import '../motion_coach/motion_analysis.dart' show motionCoachAvailable;
import '../services/care_focus.dart';
import '../services/home_layout.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../utils/words.dart';
import '../widgets/app_feedback.dart';
import '../widgets/app_page.dart';
import '../widgets/choice_row.dart';
import '../widgets/choice_tile.dart';
import '../widgets/liquid_glass.dart' show SectionHeading;
import '../widgets/modern_button.dart';
import '../widgets/settle_touches.dart';

/// The name of each area, and what Home shows when it comes first.
({String label, String contents}) careFocusWords(CareFocus focus) =>
    switch (focus) {
      CareFocus.medications => (
        label: 'Medications',
        contents: 'Doses left today, history, and reminders',
      ),
      CareFocus.symptoms => (
        label: 'Symptoms',
        contents: 'Quick choices and your latest entry',
      ),
      CareFocus.movement => (
        label: 'Movement',
        contents: motionCoachAvailable
            ? 'A Motion Coach exercise and your goal'
            : 'A movement session and your goal',
      ),
      CareFocus.speech => (
        label: 'Speech',
        contents: 'A speech session and your goal',
      ),
    };

/// The saved priorities in one line: "Speech first, then medications".
String describePriorities(Priorities priorities) {
  if (priorities.chosen.isEmpty) return 'No preference';
  final first = priorities.first;
  // Earlier versions stored several areas and did not ask which comes first.
  if (first == null) return 'Choose what comes first';
  final others = [
    for (final focus in CareFocus.values)
      if (focus != first && priorities.includes(focus))
        careFocusWords(focus).label.toLowerCase(),
  ];
  return [
    '${careFocusWords(first).label} first',
    if (others.isNotEmpty) 'then ${joinWords(others)}',
  ].join(', ');
}

/// Opens the page that sets what Home shows first.
///
/// With [confirms] a message says what changed, for a page from which Home is
/// not visible.
Future<void> openHealthPriorities(
  BuildContext context, {
  bool confirms = false,
}) async {
  final store = CareFocusStore.shared;
  final before = store.first;
  await Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => const HealthPrioritiesPage()));
  final now = store.first;
  if (!confirms || now == before || !context.mounted) return;
  showAppMessage(
    context,
    now == null
        ? 'Home now uses the standard order.'
        : 'Home now shows ${careFocusWords(now).label.toLowerCase()} first.',
  );
}

/// What Home shows first, and what comes next. Each tap is saved at once.
class HealthPrioritiesPage extends StatelessWidget {
  const HealthPrioritiesPage({super.key});

  @override
  Widget build(BuildContext context) {
    final store = CareFocusStore.shared;
    return AppPage(
      title: 'Health priorities',
      dock: ModernButton(text: 'Done', onPressed: () => Navigator.pop(context)),
      body: PageScroll(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListenableBuilder(
              listenable: store,
              builder: (context, _) => PriorityChoices(
                value: store.priorities,
                onChanged: (next) =>
                    unawaited(store.save(next.chosen, first: next.first)),
              ),
            ),
            const SizedBox(height: AppSpace.section),
            Text(
              'Everything stays available, and a dose that needs a record is '
              'always at the top of Home. Your choice also decides what Health '
              'and Practice open with. It is stored only on this device.',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ],
        ),
      ),
    );
  }
}

/// The two questions about priorities: the area that comes first, and the ones
/// that are also important. Setup shows them in a page of its own.
class PriorityChoices extends StatelessWidget {
  const PriorityChoices({
    super.key,
    required this.value,
    required this.onChanged,
    this.isTitled = true,
  });

  final Priorities value;
  final ValueChanged<Priorities> onChanged;

  /// False on a page whose own title asks the first question.
  final bool isTitled;

  void _chooseFirst(CareFocus? first) {
    HapticUtils.selectionClick();
    onChanged(
      first == null
          ? Priorities.none
          : Priorities(
              // The area that came first before gives up its place.
              chosen: {
                ...value.chosen.difference({value.first}),
                first,
              },
              first: first,
            ),
    );
  }

  void _toggleOther(CareFocus focus) {
    HapticUtils.selectionClick();
    final chosen = {...value.chosen};
    if (!chosen.remove(focus)) chosen.add(focus);
    onChanged(Priorities(chosen: chosen, first: value.first));
  }

  @override
  Widget build(BuildContext context) {
    final first = value.first;
    final hasChoice = value.chosen.isNotEmpty;
    final others = HomeLayout.othersBeside(value);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (isTitled) ...[
          const SectionHeading(title: 'Show first on Home'),
          const SizedBox(height: AppSpace.heading),
        ],
        ChoiceRow(
          label: 'No preference',
          detail: motionCoachAvailable
              ? 'Starts with Motion Coach'
              : 'The standard order',
          selected: !hasChoice,
          onTap: () => _chooseFirst(null),
        ),
        for (final focus in CareFocus.values) ...[
          const SizedBox(height: AppSpace.s3),
          ChoiceRow(
            label: careFocusWords(focus).label,
            detail: careFocusWords(focus).contents,
            selected: focus == first,
            onTap: () => _chooseFirst(focus),
          ),
        ],
        if (hasChoice) ...[
          const SizedBox(height: AppSpace.section),
          SectionHeading(
            title: 'Also important (optional)',
            description: [
              'On Home, their shortcuts and their rows in This week come right '
                  'after your first choice.',
              if (others.contains(CareFocus.medications))
                'Medications also show more about your next dose.',
            ].join(' '),
          ),
          const SizedBox(height: AppSpace.heading),
          // A tile can go when it is turned off, and the next one takes its
          // place under the finger.
          SettleTouches(
            trigger: '$others',
            child: ChoiceGrid(
              columns: others.length.clamp(1, 3),
              minCellWidth: 104,
              children: [
                for (final focus in others)
                  ChoiceTile(
                    label: careFocusWords(focus).label,
                    selected: value.includes(focus),
                    exclusive: false,
                    onTap: () => _toggleOther(focus),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
