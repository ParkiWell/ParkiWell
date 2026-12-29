import 'package:flutter/material.dart';

import '../Manage/choice_tile.dart';
import '../services/care_focus.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/app_page.dart' show scaledIconSize;
import '../widgets/modern_button.dart';
import '../widgets/sheet_frame.dart';

/// The words and the glyph of each focus, the same as in setup.
({String label, IconData icon}) careFocusWords(CareFocus focus) =>
    switch (focus) {
      CareFocus.medications => (
        label: 'Taking medications on time',
        icon: AppIcons.medication,
      ),
      CareFocus.symptoms => (
        label: 'Understanding my symptoms',
        icon: AppIcons.symptom,
      ),
      CareFocus.movement => (
        label: 'Moving with more confidence',
        icon: AppIcons.motionCoach,
      ),
      CareFocus.speech => (
        label: 'Keeping my voice strong',
        icon: AppIcons.speech,
      ),
    };

/// What the person said they want help with, straight on the canvas.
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
              Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        'What matters to you',
                        textScaler: MediaQuery.textScalerOf(
                          context,
                        ).clamp(maxScaleFactor: 1.3),
                        style: textTheme.titleLarge,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => showCareFocusSheet(context),
                    child: Text(
                      chosen.isEmpty ? 'Choose' : 'Change',
                      semanticsLabel: chosen.isEmpty
                          ? 'Choose what matters to you'
                          : 'Change what matters to you',
                      textScaler: MediaQuery.textScalerOf(
                        context,
                      ).clamp(maxScaleFactor: 1.5),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              if (chosen.isEmpty)
                Text(
                  'Pick what you want help with, and Home puts it first.',
                  style: textTheme.bodyLarge?.copyWith(
                    color: colors.textSecondary,
                  ),
                )
              else
                for (final focus in chosen)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 9),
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
                            style: textTheme.bodyLarge?.copyWith(
                              fontWeight: FontWeight.w500,
                            ),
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

/// Opens the focus choices. Each tap is saved at once.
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
      title: 'What would help you most?',
      description: 'Home puts these first. Choose as many as you like.',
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
                    detail: _reasonFor(focus),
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

  static String _reasonFor(CareFocus focus) => switch (focus) {
    CareFocus.medications => 'Doses, times, and reminders',
    CareFocus.symptoms => 'What changes, and when',
    CareFocus.movement => 'Guided sessions and the motion coach',
    CareFocus.speech => 'Voice and speech practice',
  };
}
