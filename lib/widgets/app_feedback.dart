import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'adaptive_layout.dart';
import 'modern_button.dart' show buttonTextScaler;

/// Shows a short confirmation at the bottom of the screen, in place of any
/// message still there. With [onUndo] it stays longer and offers to take the
/// action back.
void showAppMessage(
  BuildContext context,
  String message, {
  VoidCallback? onUndo,
}) => showAppMessageOn(ScaffoldMessenger.of(context), message, onUndo: onUndo);

/// Like [showAppMessage], for a caller whose screen closes first.
void showAppMessageOn(
  ScaffoldMessengerState messenger,
  String message, {
  VoidCallback? onUndo,
}) {
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        // Reading and reaching the button take longer with bradykinesia.
        duration: Duration(seconds: onUndo == null ? 4 : 8),
        persist: false,
        action: onUndo == null
            ? null
            : SnackBarAction(label: 'Undo', onPressed: onUndo),
      ),
    );
}

/// One answer of [showChoiceDialog].
class DialogChoice<T> {
  const DialogChoice(this.label, this.value, {this.isDestructive = false});

  final String label;
  final T value;
  final bool isDestructive;
}

/// Extra room around the text of an [AlertDialog]. Flutter shrinks the
/// dialog's own padding to a third as text grows, which puts large text
/// against the edge.
EdgeInsets dialogTextInset(BuildContext context) => usesLargeText(context)
    ? const EdgeInsets.fromLTRB(10, 10, 10, 0)
    : EdgeInsets.zero;

/// Asks a question and returns the answer, or null when it is dismissed.
///
/// The buttons are stacked at full width, so they are easy to hit and never
/// wrap into a ragged row. [primary] comes first and is filled. Make it the
/// safe answer when another one loses data: a destructive answer in [others]
/// then sits last, apart from the rest. Pass a null [cancelLabel] when an
/// answer already leaves everything as it is.
Future<T?> showChoiceDialog<T>(
  BuildContext context, {
  required String title,
  required String message,
  required DialogChoice<T> primary,
  List<DialogChoice<T>> others = const [],
  String? cancelLabel = 'Cancel',
}) => showDialog<T>(
  context: context,
  builder: (dialogContext) {
    final colors = dialogContext.colors;
    void answer(T value) => Navigator.pop(dialogContext, value);
    final ordinary = others.where((choice) => !choice.isDestructive);
    final destructive = others.where((choice) => choice.isDestructive);
    return AlertDialog(
      scrollable: true,
      title: Padding(
        padding: dialogTextInset(dialogContext),
        child: Text(title),
      ),
      content: Padding(
        padding: dialogTextInset(dialogContext),
        child: Text(message),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
      actions: [
        MediaQuery(
          data: MediaQuery.of(
            dialogContext,
          ).copyWith(textScaler: buttonTextScaler(dialogContext)),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(width: double.maxFinite),
              FilledButton(
                style: primary.isDestructive
                    ? FilledButton.styleFrom(
                        backgroundColor: colors.error,
                        foregroundColor: Theme.of(
                          dialogContext,
                        ).colorScheme.onError,
                      )
                    : null,
                onPressed: () => answer(primary.value),
                child: Text(primary.label, textAlign: TextAlign.center),
              ),
              for (final choice in ordinary) ...[
                const SizedBox(height: AppSpace.s2),
                OutlinedButton(
                  onPressed: () => answer(choice.value),
                  child: Text(choice.label, textAlign: TextAlign.center),
                ),
              ],
              if (cancelLabel != null) ...[
                const SizedBox(height: AppSpace.s2),
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: Text(cancelLabel, textAlign: TextAlign.center),
                ),
              ],
              for (final choice in destructive) ...[
                const SizedBox(height: AppSpace.s4),
                TextButton(
                  style: TextButton.styleFrom(foregroundColor: colors.error),
                  onPressed: () => answer(choice.value),
                  child: Text(choice.label, textAlign: TextAlign.center),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  },
);
