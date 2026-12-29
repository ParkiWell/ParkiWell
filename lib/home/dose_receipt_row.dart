import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/modern_button.dart' show buttonTextScaler;
import '../widgets/smooth_size.dart';
import 'dose_recorder.dart';

/// The way back after an answer. It stays under the hero for a few minutes
/// so nobody has to hurry.
class DoseReceiptRow extends StatelessWidget {
  final DoseRecorder recorder;
  final VoidCallback onUndo;

  const DoseReceiptRow({
    super.key,
    required this.recorder,
    required this.onUndo,
  });

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: recorder,
    builder: (context, _) {
      final receipt = recorder.receipt;
      return SmoothSize(
        child: receipt == null
            ? const SizedBox(width: double.infinity)
            : Padding(
                padding: const EdgeInsets.only(top: AppSpace.s4),
                child: AdaptiveRow(
                  trailing: OutlinedButton(
                    onPressed: onUndo,
                    child: Text('Undo', textScaler: buttonTextScaler(context)),
                  ),
                  child: Semantics(
                    // The card above announces a dose marked as taken.
                    liveRegion: receipt.mark != DoseMark.taken,
                    child: Text(
                      receipt.message(context),
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ),
                ),
              ),
      );
    },
  );
}
