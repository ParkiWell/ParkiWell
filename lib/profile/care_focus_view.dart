import 'package:flutter/material.dart';

import '../Manage/choice_tile.dart';
import '../services/care_focus.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_page.dart' show scaledIconSize;
import '../widgets/modern_button.dart';
import '../widgets/sheet_frame.dart';

/// The words and the glyph of each health priority. Setup uses them too.
({String label, IconData icon}) careFocusWords(CareFocus focus) =>
    switch (focus) {
      CareFocus.medications => (
        label: 'Medication tracking',
        icon: AppIcons.medication,
      ),
      CareFocus.symptoms => (label: 'Symptom tracking', icon: AppIcons.symptom),
      CareFocus.movement => (
        label: 'Movement exercises',
        icon: AppIcons.motionCoach,
      ),
      CareFocus.speech => (label: 'Speech exercises', icon: AppIcons.speech),
    };

/// The areas that Home shows first, straight on the page canvas.
class CareFocusView extends StatelessWidget {
  const CareFocusView({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    return ListenableBuilder(
      listenable: CareFocusStore.shared,
      builder: (context, _) {
        final chosen = [
          for (final focus in CareFocus.values)
            if (CareFocusStore.shared.includes(focus)) focus,
        ];
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AdaptiveRow(
                stackedGap: 0,
                trailing: TextButton(
                  onPressed: () => showCareFocusSheet(context),
                  child: Text(
                    chosen.isEmpty ? 'Choose' : 'Change',
                    semanticsLabel: chosen.isEmpty
                        ? 'Choose health priorities'
                        : 'Change health priorities',
                    textScaler: buttonTextScaler(context),
                  ),
                ),
                child: Semantics(
                  header: true,
                  child: Text('Health priorities', style: textTheme.titleLarge),
                ),
              ),
              const SizedBox(height: AppSpace.s1),
              if (chosen.isEmpty)
                Text(
                  'Choose the areas you would like to see first on Home.',
                  style: textTheme.bodyLarge?.copyWith(
                    color: colors.textSecondary,
                  ),
                )
              else
                for (final focus in chosen)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: AppSpace.s2),
                    child: Row(
                      children: [
                        Icon(
                          careFocusWords(focus).icon,
                          size: scaledIconSize(context, 24),
                          color: colors.primary,
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Text(
                            careFocusWords(focus).label,
                            style: textTheme.bodyLarge,
                          ),
                        ),
                      ],
                    ),
                  ),
            ],
          ),
        );
      },
    );
  }
}

/// Opens the choice of health priorities. Each tap is saved at once.
Future<void> showCareFocusSheet(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => const _CareFocusSheet(),
    );

class _CareFocusSheet extends StatelessWidget {
  const _CareFocusSheet();

  void _toggle(CareFocus focus) {
    HapticUtils.selectionClick();
    final next = {...CareFocusStore.shared.selected};
    if (!next.remove(focus)) next.add(focus);
    CareFocusStore.shared.save(next);
  }

  @override
  Widget build(BuildContext context) {
    return SheetFrame(
      title: 'Health priorities',
      description: 'Choose one or more areas to show first on Home.',
      action: ModernButton(
        text: 'Done',
        onPressed: () => Navigator.pop(context),
      ),
      child: SingleChildScrollView(
        // Room for the shadows of the tiles.
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: ListenableBuilder(
          listenable: CareFocusStore.shared,
          builder: (context, _) => Column(
            children: [
              for (final focus in CareFocus.values) ...[
                if (focus.index > 0) const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: ChoiceTile(
                    label: careFocusWords(focus).label,
                    detail: _contentsOf(focus),
                    selected: CareFocusStore.shared.includes(focus),
                    exclusive: false,
                    onTap: () => _toggle(focus),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  static String _contentsOf(CareFocus focus) => switch (focus) {
    CareFocus.medications => 'Schedules, doses, and reminders',
    CareFocus.symptoms => 'Symptom entries and trends',
    CareFocus.movement => 'Guided sessions and Motion Coach',
    CareFocus.speech => 'Guided speech and voice sessions',
  };
}
