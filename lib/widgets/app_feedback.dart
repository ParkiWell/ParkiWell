import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import 'adaptive_layout.dart';
import 'app_modal.dart';
import 'app_page.dart' show scaledIconSize;
import 'modern_button.dart' show buttonTextScaler;

/// The message of each messenger that only the person closes.
final Expando<_LastingMessage> _lasting = Expando();

class _LastingMessage {
  _LastingMessage(this.showNext);

  /// Shows the newest of the messages that came in the meantime.
  VoidCallback? showNext;
}

/// Shows [content] until the person closes it, for words that must not be missed.
/// Every other message waits until then.
void showLastingMessageOn(ScaffoldMessengerState messenger, Widget content) {
  final lasting = _LastingMessage(_lasting[messenger]?.showNext);
  _lasting[messenger] = lasting;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: content, persist: true)).closed.then((_) {
      // Another lasting message has taken its place.
      if (_lasting[messenger] != lasting) return;
      _lasting[messenger] = null;
      if (messenger.mounted) lasting.showNext?.call();
    });
}

/// Hides the message in view, unless only the person may close it.
void hideAppMessage(ScaffoldMessengerState messenger) {
  if (_lasting[messenger] == null) messenger.hideCurrentSnackBar();
}

/// Shows a short confirmation at the bottom of the screen, in place of any
/// message still there. With [onUndo] it stays longer and offers to take the
/// action back.
///
/// After a [showLastingMessageOn] it waits, and only the newest one follows.
///
/// The records can change while the message is there. It then closes as soon as
/// [records] report a change after which [canUndo] is false.
void showAppMessage(
  BuildContext context,
  String message, {
  VoidCallback? onUndo,
  Listenable? records,
  bool Function()? canUndo,
}) => showAppMessageOn(
  ScaffoldMessenger.of(context),
  message,
  onUndo: onUndo,
  records: records,
  canUndo: canUndo,
);

/// Like [showAppMessage], for a caller whose screen closes first.
void showAppMessageOn(
  ScaffoldMessengerState messenger,
  String message, {
  VoidCallback? onUndo,
  Listenable? records,
  bool Function()? canUndo,
}) {
  assert((records == null) == (canUndo == null), 'One needs the other.');
  if (_lasting[messenger] case final lasting?) {
    lasting.showNext = () {
      if (!(canUndo?.call() ?? true)) return;
      showAppMessageOn(
        messenger,
        message,
        onUndo: onUndo,
        records: records,
        canUndo: canUndo,
      );
    };
    return;
  }
  // Slower reading and movement need more time, and so does a person who has
  // to find the button with a screen reader. A long message stays longer.
  final words = message.split(' ').length;
  final seconds = onUndo == null
      ? (2 + words * 0.4).ceil().clamp(4, 12)
      : MediaQuery.accessibleNavigationOf(messenger.context)
      ? 20
      : 10;
  final stacksUndo = onUndo != null && usesLargeText(messenger.context);
  final content = stacksUndo
      ? _StackedMessage(message, onUndo: onUndo)
      : Text(message);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        // At the largest text, the whole message would cover the page that it
        // is about.
        content: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 2,
          child: records == null || canUndo == null
              ? content
              : _WhileUndoable(records, canUndo, child: content),
        ),
        duration: Duration(seconds: seconds),
        persist: false,
        action: onUndo == null || stacksUndo
            ? null
            : SnackBarAction(label: 'Undo', onPressed: onUndo),
      ),
    );
}

/// Closes the message around it once its action cannot be taken back any more.
class _WhileUndoable extends StatefulWidget {
  const _WhileUndoable(this.records, this.canUndo, {required this.child});

  final Listenable records;
  final bool Function() canUndo;
  final Widget child;

  @override
  State<_WhileUndoable> createState() => _WhileUndoableState();
}

class _WhileUndoableState extends State<_WhileUndoable> {
  @override
  void initState() {
    super.initState();
    widget.records.addListener(_check);
  }

  @override
  void dispose() {
    widget.records.removeListener(_check);
    super.dispose();
  }

  void _check() {
    if (!widget.canUndo()) hideAppMessage(ScaffoldMessenger.of(context));
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// A message with its Undo button below it, for large text. A [SnackBar] that
/// moves its own action down still leaves two fifths of the width empty.
class _StackedMessage extends StatefulWidget {
  const _StackedMessage(this.message, {required this.onUndo});

  final String message;
  final VoidCallback onUndo;

  @override
  State<_StackedMessage> createState() => _StackedMessageState();
}

class _StackedMessageState extends State<_StackedMessage> {
  /// A second tap while the message leaves does nothing.
  bool _undone = false;

  void _undo() {
    setState(() => _undone = true);
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    widget.onUndo();
  }

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).snackBarTheme.actionTextColor;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(widget.message),
        TextButton(
          style: TextButton.styleFrom(
            foregroundColor: color,
            disabledForegroundColor: color,
            padding: EdgeInsets.zero,
          ),
          onPressed: _undone ? null : _undo,
          child: Text('Undo', textScaler: buttonTextScaler(context)),
        ),
      ],
    );
  }
}

/// Says why a sheet or a dialog could not save, and announces it.
class SaveErrorLine extends StatelessWidget {
  const SaveErrorLine(this.message, {super.key, this.fontWeight});

  final String message;
  final FontWeight? fontWeight;

  @override
  Widget build(BuildContext context) {
    final color = context.colors.error;
    return Semantics(
      liveRegion: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            AppIcons.warning,
            size: scaledIconSize(context, 22),
            color: color,
          ),
          const SizedBox(width: AppSpace.s2),
          Expanded(
            child: Text(
              message,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: color,
                fontWeight: fontWeight,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// An error under the control it is about, announced when it appears.
class FieldError extends StatelessWidget {
  const FieldError(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: AppSpace.s2),
    child: SaveErrorLine(message),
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

/// Facts of one kind in the text of [showChoiceDialog], under a label that says
/// what they have in common.
///
/// From three facts on, a list is easier to take in than a paragraph.
class DialogList extends StatelessWidget {
  const DialogList(this.label, this.facts, {super.key});

  final String label;
  final List<String> facts;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Semantics(
        header: true,
        child: WholeWordText(
          label,
          style: TextStyle(
            color: context.colors.textPrimary,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      for (final fact in facts)
        Padding(
          padding: const EdgeInsets.only(top: AppSpace.s1),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const ExcludeSemantics(child: Text('•')),
              const SizedBox(width: AppSpace.s2),
              Expanded(child: WholeWordText(fact)),
            ],
          ),
        ),
    ],
  );
}

/// Asks a question and returns the answer, or null when it is dismissed.
///
/// [details] follow the message, for example a [DialogList]. Text in them has the
/// style of the message.
///
/// The buttons are stacked at full width, so they are easy to hit and never
/// wrap into a ragged row. [primary] comes first and is filled, so it never
/// loses data. A destructive answer in [others] sits last, apart from the rest.
/// Pass a null [cancelLabel] when an answer already leaves everything as it is.
///
/// With large text the question fills the screen and scrolls as one page. The
/// answers follow the message, so nobody meets them before the warning.
Future<T?> showChoiceDialog<T>(
  BuildContext context, {
  required String title,
  required String message,
  required DialogChoice<T> primary,
  List<Widget> details = const [],
  List<DialogChoice<T>> others = const [],
  String? cancelLabel = 'Cancel',
}) {
  assert(!primary.isDestructive, 'The filled answer has to be the safe one.');
  final fillsScreen = usesLargeText(context);
  final answers = _ChoiceButtons<T>(
    primary: primary,
    others: others,
    cancelLabel: cancelLabel,
  );
  return showAppDialog<T>(
    context: context,
    useSafeArea: !fillsScreen,
    builder: (context) => fillsScreen
        ? _QuestionPage(
            title: title,
            text: _QuestionText(message, details),
            answers: answers,
          )
        : AlertDialog(
            scrollable: true,
            title: Text(title),
            content: _QuestionText(message, details),
            actionsPadding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
            actions: [answers],
          ),
  );
}

class _QuestionText extends StatelessWidget {
  const _QuestionText(this.message, this.details);

  final String message;
  final List<Widget> details;

  @override
  Widget build(BuildContext context) {
    final message = WholeWordText(this.message);
    if (details.isEmpty) return message;
    return SizedBox(
      // An AlertDialog asks for the natural width of its content. The details can
      // hold widgets that have none.
      width: double.maxFinite,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          message,
          for (final detail in details) ...[
            const SizedBox(height: AppSpace.s4),
            detail,
          ],
        ],
      ),
    );
  }
}

/// A question that takes the whole screen.
class _QuestionPage extends StatelessWidget {
  const _QuestionPage({
    required this.title,
    required this.text,
    required this.answers,
  });

  final String title;
  final Widget text;
  final Widget answers;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    return Semantics(
      scopesRoute: true,
      namesRoute: true,
      explicitChildNodes: true,
      label: modalName(context),
      child: Material(
        color: colors.surfaceSheet,
        child: SafeArea(
          child: LayoutBuilder(
            // The answers can start below the screen. The thumb stays visible to
            // show that the page goes on.
            builder: (context, box) => RawScrollbar(
              thumbVisibility: true,
              thumbColor: colors.border,
              radius: const Radius.circular(3),
              child: SingleChildScrollView(
                primary: true,
                padding: const EdgeInsets.all(AppSpace.gutter),
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: AppSpace.sheetMaxWidth,
                      minHeight: math.max(
                        0,
                        box.maxHeight - AppSpace.gutter * 2,
                      ),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Semantics(
                          header: true,
                          child: WholeWordText(
                            title,
                            style: textTheme.headlineMedium,
                          ),
                        ),
                        const SizedBox(height: AppSpace.s4),
                        DefaultTextStyle.merge(
                          style: textTheme.bodyLarge?.copyWith(
                            color: colors.textSecondary,
                          ),
                          child: text,
                        ),
                        const SizedBox(height: AppSpace.s8),
                        answers,
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ChoiceButtons<T> extends StatelessWidget {
  const _ChoiceButtons({
    required this.primary,
    required this.others,
    required this.cancelLabel,
  });

  final DialogChoice<T> primary;
  final List<DialogChoice<T>> others;
  final String? cancelLabel;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    void answer(T value) => Navigator.pop(context, value);
    final ordinary = others.where((choice) => !choice.isDestructive);
    final destructive = others.where((choice) => choice.isDestructive);
    return MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: buttonTextScaler(context)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(width: double.maxFinite),
          FilledButton(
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
          if (cancelLabel case final label?) ...[
            const SizedBox(height: AppSpace.s2),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(label, textAlign: TextAlign.center),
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
    );
  }
}
