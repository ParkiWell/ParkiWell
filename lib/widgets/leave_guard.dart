import 'package:flutter/material.dart';

import 'app_feedback.dart';

/// Asks before a page or a sheet closes with changes that are not saved.
///
/// It covers the back button, the edge swipe, the back gesture of Android, and a
/// tap beside a sheet. A sheet also stops following a drag, because a drag
/// closes it without asking. Without changes everything closes at once.
///
/// The form closes itself after a save with `Navigator.pop`, which does not ask.
/// While [isSaving] nothing else closes it, because that pop would then close
/// the page below it or the question in front of it.
class LeaveGuard extends StatelessWidget {
  const LeaveGuard({
    super.key,
    required this.isChanged,
    required this.title,
    required this.message,
    required this.discardLabel,
    required this.child,
    this.isSaving = false,
    this.changes,
    this.saveLabel,
    this.onSave,
    this.canSave,
  });

  /// Whether closing now would lose something. A choice that the app made for the
  /// person does not count.
  final bool Function() isChanged;
  final bool isSaving;

  /// Tells that [isChanged] may have a new answer, for text that changes without
  /// a rebuild of the form. Merge several controllers with [Listenable.merge].
  final Listenable? changes;

  final String title;
  final String message;

  /// The answer that saves, which comes first. Without it, and while [canSave]
  /// returns false because something is missing, "Keep editing" is the main
  /// answer.
  final String? saveLabel;
  final VoidCallback? onSave;
  final bool Function()? canSave;
  final String discardLabel;
  final Widget child;

  Future<void> _ask(BuildContext context) async {
    final saves =
        saveLabel != null && onSave != null && (canSave?.call() ?? true);
    const keep = DialogChoice('Keep editing', _Answer.keepEditing);
    final answer = await showChoiceDialog<_Answer>(
      context,
      title: title,
      message: message,
      primary: saves ? DialogChoice(saveLabel!, _Answer.save) : keep,
      others: [
        if (saves) keep,
        DialogChoice(discardLabel, _Answer.discard, isDestructive: true),
      ],
      cancelLabel: null,
    );
    if (!context.mounted) return;
    switch (answer) {
      case _Answer.save:
        onSave?.call();
      case _Answer.discard:
        Navigator.of(context).pop();
      case _Answer.keepEditing || null:
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: changes ?? const AlwaysStoppedAnimation(0),
    builder: (context, _) {
      final stays = isSaving || isChanged();
      return PopScope<Object?>(
        canPop: !stays,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && !isSaving) _ask(context);
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onVerticalDragStart: stays ? (_) {} : null,
          child: child,
        ),
      );
    },
  );
}

enum _Answer { save, keepEditing, discard }
