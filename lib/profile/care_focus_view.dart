import 'dart:async';

import 'package:flutter/foundation.dart' show listEquals, setEquals;
import 'package:flutter/material.dart';

import '../motion_coach/motion_analysis.dart' show motionCoachAvailable;
import '../services/care_focus.dart';
import '../services/home_layout.dart';
import '../theme/app_icons.dart';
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

/// The question that setup, Profile, and Home ask in the same words.
const String focusQuestion = 'What would you like to focus on?';

/// What an answer to [focusQuestion] changes.
const String focusEffect = "We'll put it near the top of Home.";

/// The name of each area, what it offers, and its picture.
({String label, String contents, IconData icon}) careFocusWords(
  CareFocus focus,
) => switch (focus) {
  CareFocus.medications => (
    label: 'Medications',
    contents: 'Medication tracking and reminders',
    icon: AppIcons.medication,
  ),
  CareFocus.symptoms => (
    label: 'Symptoms',
    contents: "Symptom logging and today's latest entry",
    icon: AppIcons.symptom,
  ),
  CareFocus.movement => (
    label: 'Movement',
    contents: motionCoachAvailable
        ? 'Motion Coach exercises and your weekly goal'
        : 'Movement videos and your weekly goal',
    icon: AppIcons.movement,
  ),
  CareFocus.speech => (
    label: 'Speech',
    contents: 'Speech practice and your weekly goal',
    icon: AppIcons.speech,
  ),
};

/// The saved focus in one line: "Mainly speech, also medications".
String describePriorities(Priorities priorities) {
  if (priorities.chosen.isEmpty) return 'Not chosen yet';
  final first = priorities.first;
  // Earlier versions stored several areas and did not ask which comes first.
  if (first == null) return 'Choose what to focus on';
  final main = careFocusWords(first).label;
  final others = [
    for (final focus in CareFocus.values)
      if (focus != first && priorities.includes(focus))
        careFocusWords(focus).label.toLowerCase(),
  ];
  return others.isEmpty
      ? main
      : 'Mainly ${main.toLowerCase()}, also ${joinWords(others)}';
}

/// What a change of the focus did, with every tab that is different now. Null
/// without a change.
String? focusChangeMessage(Priorities before, Priorities now) {
  if (before.first == now.first && setEquals(before.chosen, now.chosen)) {
    return null;
  }
  final (was, layout) = (HomeLayout.of(before), HomeLayout.of(now));
  final tabs = [
    'Home',
    if (was.healthView != layout.healthView) 'Health',
    if (was.leadsWithSpeech != layout.leadsWithSpeech ||
        !listEquals(was.practiceKinds, layout.practiceKinds))
      'Practice',
  ];
  final first = now.first;
  return [
    if (first == null)
      'You no longer have a focus.'
    else if (first == before.first)
      'Your focus areas are saved.'
    else
      'Your focus is now ${careFocusWords(first).label.toLowerCase()}.',
    '${joinWords(tabs)} ${tabs.length == 1 ? 'has' : 'have'} changed to match.',
  ].join(' ');
}

/// Opens the page that sets the focus.
///
/// With [confirms] a message says what changed, for a page from which the
/// changes are not visible.
Future<void> openHealthPriorities(
  BuildContext context, {
  bool confirms = false,
}) async {
  final store = CareFocusStore.shared;
  final before = store.priorities;
  await Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => const HealthPrioritiesPage()));
  if (!confirms || !context.mounted) return;
  if (focusChangeMessage(before, store.priorities) case final message?) {
    showAppMessage(context, message);
  }
}

/// What the person wants to focus on. Each tap is saved at once.
class HealthPrioritiesPage extends StatelessWidget {
  const HealthPrioritiesPage({super.key});

  @override
  Widget build(BuildContext context) {
    final store = CareFocusStore.shared;
    return AppPage(
      title: 'Your focus',
      dock: ModernButton(text: 'Done', onPressed: () => Navigator.pop(context)),
      body: PageScroll(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListenableBuilder(
              listenable: store,
              builder: (context, _) => _FocusChoices(
                value: store.priorities,
                onChanged: (next) =>
                    unawaited(store.save(next.chosen, first: next.first)),
              ),
            ),
            const SizedBox(height: AppSpace.section),
            Text(
              'Your choices are stored only on this device.',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ],
        ),
      ),
    );
  }
}

/// The main focus, and the other areas that matter besides it.
class _FocusChoices extends StatelessWidget {
  const _FocusChoices({required this.value, required this.onChanged});

  final Priorities value;
  final ValueChanged<Priorities> onChanged;

  void _chooseFirst(CareFocus first) {
    HapticUtils.selectionClick();
    onChanged(
      Priorities(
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
        const SectionHeading(title: focusQuestion, description: focusEffect),
        const SizedBox(height: AppSpace.heading),
        for (final (index, focus) in CareFocus.values.indexed) ...[
          if (index > 0) const SizedBox(height: AppSpace.s3),
          ChoiceRow(
            label: careFocusWords(focus).label,
            detail: careFocusWords(focus).contents,
            selected: focus == first,
            onTap: () => _chooseFirst(focus),
          ),
        ],
        if (hasChoice) ...[
          const SizedBox(height: AppSpace.section),
          const SectionHeading(
            title: 'Other areas of interest (optional)',
            description: "We'll keep these close to the top of Home, too.",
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
          const SizedBox(height: AppSpace.s4),
          TextActionButton(
            text: 'Clear my choices',
            onPressed: () => onChanged(Priorities.none),
          ),
        ],
      ],
    );
  }
}
