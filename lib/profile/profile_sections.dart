import 'package:flutter/material.dart';

import '../Recovery/recovery_data.dart' show PracticeWeekKinds;
import '../services/care_focus.dart';
import '../services/practice_week.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../utils/words.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_page.dart';
import '../widgets/modern_button.dart';
import '../widgets/profile_avatar.dart';
import '../widgets/weekly_goal.dart' show goalStatus, sessionCount;
import 'care_focus_view.dart';
import 'profile_facts.dart';

/// The person: their photo, their name, the state of their account, and the
/// button that edits the profile.
class ProfileHeader extends StatelessWidget {
  final String image;

  /// Null until the person gives a name.
  final String? name;

  /// Short facts under the name, one on each line.
  final List<String> details;
  final VoidCallback onEdit;

  const ProfileHeader({
    super.key,
    required this.image,
    required this.name,
    required this.details,
    required this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final large = usesLargeText(context);
    final identity = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          header: true,
          child: Text(
            name ?? 'Set up your profile',
            style: textTheme.headlineSmall,
          ),
        ),
        for (final detail in details) ...[
          const SizedBox(height: 2),
          Text(detail, style: textTheme.bodyMedium),
        ],
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Flex(
          // A long name needs the full width at large text sizes.
          direction: large ? Axis.vertical : Axis.horizontal,
          mainAxisSize: large ? MainAxisSize.min : MainAxisSize.max,
          crossAxisAlignment: large
              ? CrossAxisAlignment.start
              : CrossAxisAlignment.center,
          children: [
            ProfileAvatar(image: image, name: name, size: 76),
            const SizedBox(width: AppSpace.s4, height: AppSpace.s3),
            if (large) identity else Expanded(child: identity),
          ],
        ),
        const SizedBox(height: AppSpace.s4),
        ModernButton(
          text: name == null ? 'Add name and photo' : 'Edit profile',
          isOutlined: name != null,
          onPressed: onEdit,
        ),
      ],
    );
  }
}

/// What Home shows first and the weekly goals, each with its current value.
class PrioritiesSection extends StatelessWidget {
  final PracticeWeek week;
  final VoidCallback onEditGoals;

  const PrioritiesSection({
    super.key,
    required this.week,
    required this.onEditGoals,
  });

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: CareFocusStore.shared,
    builder: (context, _) {
      final chosen = [
        for (final focus in CareFocus.values)
          if (CareFocusStore.shared.includes(focus))
            careFocusWords(focus).label,
      ];
      return GroupedSection(
        header: 'Priorities and goals',
        children: [
          RecordRow(
            title: 'Health priorities',
            subtitle: chosen.isEmpty
                ? "Choose what you'd like to see first on Home"
                : chosen.join('\n'),
            onTap: () => showCareFocusSheet(context),
          ),
          RecordRow(
            title: 'Weekly goals',
            subtitle: week.goal == 0 && week.done == 0
                ? 'No weekly goals set'
                : [
                    for (final (kind, done, goal) in week.byKind)
                      '${kind.label}: ${goalStatus(done, goal)}',
                  ].join('\n'),
            onTap: onEditGoals,
          ),
        ],
      );
    },
  );
}

/// The records a person keeps. Each row opens the screen that holds them, or
/// the form for the first one.
class RecordsSection extends StatelessWidget {
  final ProfileFacts facts;
  final VoidCallback onSymptoms;
  final VoidCallback onMedications;
  final VoidCallback onPractice;

  const RecordsSection({
    super.key,
    required this.facts,
    required this.onSymptoms,
    required this.onMedications,
    required this.onPractice,
  });

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    return GroupedSection(
      header: 'Health records',
      children: [
        RecordRow(
          title: 'Medications',
          subtitle: facts.medications.isEmpty
              ? 'Add your first medication'
              : facts.medicationLine,
          onTap: onMedications,
        ),
        RecordRow(
          title: 'Symptoms',
          subtitle: facts.symptoms == 0
              ? 'Log your first symptom'
              : facts.lastSymptomLine(now),
          value: _unlessZero(
            facts.symptoms,
            counted(facts.symptoms, 'entry', 'entries'),
          ),
          onTap: onSymptoms,
        ),
        RecordRow(
          title: 'Practice',
          subtitle: facts.sessions == 0
              ? 'Complete your first session'
              : facts.lastSessionLine(now),
          value: _unlessZero(facts.sessions, sessionCount(facts.sessions)),
          onTap: onPractice,
        ),
      ],
    );
  }

  /// The line under the title replaces a count of zero.
  static String? _unlessZero(int count, String text) =>
      count == 0 ? null : text;
}

/// A row of the profile that opens another screen.
class RecordRow extends StatelessWidget {
  final String title;
  final String? subtitle;
  final String? value;
  final VoidCallback onTap;

  const RecordRow({
    super.key,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.value,
  });

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      button: true,
      child: GroupedRow(
        title: title,
        subtitle: subtitle,
        value: value,
        onTap: () {
          HapticUtils.lightImpact();
          onTap();
        },
      ),
    ),
  );
}
