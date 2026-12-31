import 'package:flutter/material.dart';

import '../services/custom_symptoms.dart';
import '../utils/haptic_utils.dart';
import '../widgets/choice_tile.dart';
import 'editLog.dart';

/// Five symptoms and "More". A tap opens the symptom form with that symptom
/// chosen. Home and Health share it.
class SymptomShortcuts extends StatelessWidget {
  const SymptomShortcuts({super.key, this.onSaved});

  /// Runs after the form was closed with something new.
  final VoidCallback? onSaved;

  static const String _more = 'More';

  Future<void> _open(BuildContext context, [String? symptom]) async {
    if (await openSymptomForm(context, symptom)) onSaved?.call();
  }

  /// Up to two of the shortcuts are symptoms that the person added, the newest
  /// first.
  static Iterable<String> _names() {
    final own = CustomSymptomStore.shared.names.reversed.take(2).toList();
    return commonSymptoms.take(5 - own.length).followedBy(own);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: CustomSymptomStore.shared,
    builder: (context, _) => ChoiceGrid(
      columns: 3,
      minCellWidth: 100,
      pairedLabels: [..._names(), _more],
      children: [
        for (final symptom in _names())
          ChoiceTile(
            label: symptom,
            semanticLabel: 'Log $symptom',
            exclusive: null,
            onTap: () => _open(context, symptom),
          ),
        ChoiceTile(
          label: _more,
          semanticLabel: 'Log more symptoms',
          exclusive: null,
          onTap: () => _open(context),
        ),
      ],
    ),
  );
}

/// Opens the form for new symptoms, with [symptom] chosen in it. Completes with
/// true when something was saved.
Future<bool> openSymptomForm(BuildContext context, [String? symptom]) async {
  HapticUtils.lightImpact();
  final isSaved = await Navigator.of(context).push(
    MaterialPageRoute<bool>(
      settings: const RouteSettings(name: '/editLogScreen'),
      builder: (_) => EditLogScreen(initialSymptom: symptom),
    ),
  );
  return isSaved ?? false;
}
