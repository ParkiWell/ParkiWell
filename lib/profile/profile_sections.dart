import 'package:flutter/material.dart';

import '../Recovery/recovery_data.dart';
import '../Recovery/week_ribbons.dart';
import '../settings/settings_widgets.dart';
import '../theme/app_theme.dart';
import '../widgets/app_page.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/modern_button.dart';
import '../widgets/profile_avatar.dart';
import '../widgets/silk.dart';
import 'profile_facts.dart';

/// The person, on silk: their photo, their name, and the button that edits
/// both.
class ProfileHero extends StatelessWidget {
  final String image;
  final String? name;
  final String? detail;
  final VoidCallback onEdit;

  const ProfileHero({
    super.key,
    required this.image,
    required this.name,
    required this.detail,
    required this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final detail = name == null ? 'Add your name and a photo.' : this.detail;
    return HeroSurface(
      seed: 2.4,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Container(
              padding: const EdgeInsets.all(3),
              decoration: const BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
              ),
              child: ProfileAvatar(image: image, name: name, size: 92),
            ),
          ),
          const SizedBox(height: 20),
          Semantics(
            header: true,
            child: Text(
              name ?? 'Make this page yours',
              // The card is narrower than the page, so its largest line
              // stops growing sooner.
              textScaler: MediaQuery.textScalerOf(
                context,
              ).clamp(maxScaleFactor: 1.3),
              style: textTheme.headlineLarge?.copyWith(color: Colors.white),
            ),
          ),
          if (detail != null) ...[
            const SizedBox(height: 6),
            Text(
              detail,
              style: textTheme.bodyLarge?.copyWith(color: Colors.white),
            ),
          ],
          const SizedBox(height: 24),
          ModernButton(
            text: name == null ? 'Add your name' : 'Edit profile',
            backgroundColor: Colors.white,
            textColor: SilkPalette.card.deep,
            onPressed: onEdit,
          ),
        ],
      ),
    );
  }
}

/// Progress toward the weekly goals, with the way to change them.
class WeeklyGoalsCard extends StatelessWidget {
  final WeekProgress week;
  final VoidCallback onChange;

  const WeeklyGoalsCard({
    super.key,
    required this.week,
    required this.onChange,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final hasGoal = week.goal > 0;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: colors.hairline),
        boxShadow: surfaceShadow(context),
      ),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(
                !hasGoal
                    ? 'No weekly goal yet'
                    : week.isComplete
                    ? 'You met your goals this week'
                    : 'Your goals this week',
                style: textTheme.titleLarge,
              ),
            ),
            if (!hasGoal) ...[
              const SizedBox(height: 6),
              Text(
                'Choose how often you want to practice.',
                style: textTheme.bodyMedium,
              ),
            ],
            if (week.movementGoal > 0) ...[
              const SizedBox(height: 20),
              _GoalLine(
                kind: PracticeKind.movement,
                done: week.movementDone,
                goal: week.movementGoal,
              ),
            ],
            if (week.speechGoal > 0) ...[
              const SizedBox(height: 18),
              _GoalLine(
                kind: PracticeKind.speech,
                done: week.speechDone,
                goal: week.speechGoal,
              ),
            ],
            const SizedBox(height: 20),
            ModernButton(
              text: hasGoal ? 'Change goals' : 'Set a goal',
              isOutlined: true,
              onPressed: onChange,
            ),
          ],
        ),
      ),
    );
  }
}

class _GoalLine extends StatelessWidget {
  final PracticeKind kind;
  final int done;
  final int goal;

  const _GoalLine({required this.kind, required this.done, required this.goal});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The count moves below the label when one line cannot hold both.
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 12,
            children: [
              Text(
                kind.label,
                style: textTheme.bodyLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                // A week with nothing done yet states the plan and shows no
                // zero, which can read as failure.
                done == 0 ? '$goal to go' : '$done of $goal',
                style: textTheme.bodyLarge,
              ),
            ],
          ),
          const SizedBox(height: 8),
          GoalRibbon(
            done: done,
            goal: goal,
            color: kind.colorOf(context.colors),
            light: kind.sheenOf(context.colors),
            phase: kind == PracticeKind.speech ? 1.6 : 0,
          ),
        ],
      ),
    );
  }
}

/// The records a person keeps. Each row opens the screen that holds them.
class RecordsSection extends StatelessWidget {
  final ProfileFacts facts;

  /// Null for a guest, who has no posts.
  final int? posts;
  final VoidCallback onSymptoms;
  final VoidCallback onMedications;
  final VoidCallback onPractice;
  final VoidCallback onCommunity;

  const RecordsSection({
    super.key,
    required this.facts,
    required this.posts,
    required this.onSymptoms,
    required this.onMedications,
    required this.onPractice,
    required this.onCommunity,
  });

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final posts = this.posts;
    return GroupedSection(
      header: 'Your records',
      children: [
        ValueRow(
          title: 'Symptoms',
          subtitle: facts.lastSymptomLine(now) ?? 'Log one when you notice it',
          value: _count(facts.symptoms),
          onTap: onSymptoms,
        ),
        ValueRow(
          title: 'Medications',
          subtitle: facts.medications.isEmpty
              ? 'Add one to get reminders'
              : facts.medicationLine,
          value: _count(facts.medications.length),
          onTap: onMedications,
        ),
        ValueRow(
          title: 'Practice',
          subtitle: facts.lastSessionLine(now) ?? 'Try a short session',
          value: _count(facts.sessions),
          onTap: onPractice,
        ),
        if (posts != null)
          ValueRow(
            title: 'Community posts',
            subtitle: posts == 0 ? 'Say hello when you are ready' : null,
            value: _count(posts),
            onTap: onCommunity,
          ),
      ],
    );
  }

  /// Zero is left out. The line under the title invites the first record.
  static String? _count(int count) => count == 0 ? null : '$count';
}

/// The start of a profile with no records: two things to do first.
class FirstRecordsPrompt extends StatelessWidget {
  final VoidCallback onLogSymptom;
  final VoidCallback onAddMedication;

  const FirstRecordsPrompt({
    super.key,
    required this.onLogSymptom,
    required this.onAddMedication,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text('Your records start here', style: textTheme.titleLarge),
          ),
          const SizedBox(height: 6),
          Text(
            'Add your first one and it shows up on this page.',
            style: textTheme.bodyLarge?.copyWith(
              color: context.colors.textSecondary,
            ),
          ),
          const SizedBox(height: 20),
          ModernButton(text: 'Add a medication', onPressed: onAddMedication),
          const SizedBox(height: 12),
          ModernButton(
            text: 'Log a symptom',
            isOutlined: true,
            onPressed: onLogSymptom,
          ),
        ],
      ),
    );
  }
}
