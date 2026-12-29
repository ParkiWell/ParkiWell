import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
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
      final still = MediaQuery.disableAnimationsOf(context);
      return AnimatedSize(
        duration: still ? Duration.zero : const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: receipt == null
            ? const SizedBox(width: double.infinity)
            : Padding(
                padding: const EdgeInsets.fromLTRB(4, 14, 0, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${receipt.names} marked as '
                        '${receipt.mark == DoseMark.taken ? 'taken' : 'skipped'}',
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: context.colors.textSecondary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(88, 52),
                      ),
                      onPressed: onUndo,
                      child: const Text('Undo'),
                    ),
                  ],
                ),
              ),
      );
    },
  );
}
