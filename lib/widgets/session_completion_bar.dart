import 'package:flutter/material.dart';

import '../Recovery/recovery_data.dart' show completionLabel;
import '../singleton.dart';
import '../theme/app_icons.dart';
import '../utils/haptic_utils.dart';
import 'modern_button.dart';
import 'recovery_log_sheet.dart';
import 'status_card.dart';

/// The completion action of a session player. Playing the video saves nothing,
/// because playback is no proof that the person did the exercises.
///
/// One visit logs a session once. After a save the button gives way to a
/// confirmation, so a second tap cannot add a duplicate entry.
class SessionCompletionBar extends StatefulWidget {
  final String title;
  final RecoveryLogSave onLog;
  final int Function(DateTime day)? timesRecorded;

  /// A button for what to do next, shown with the confirmation.
  final Widget? next;

  /// False while the page has a more important action.
  final bool isMain;

  const SessionCompletionBar({
    super.key,
    required this.title,
    required this.onLog,
    this.timesRecorded,
    this.next,
    this.isMain = true,
  });

  @override
  State<SessionCompletionBar> createState() => _SessionCompletionBarState();
}

class _SessionCompletionBarState extends State<SessionCompletionBar> {
  bool _isOpen = false;

  /// Times this session has been completed, known after a save.
  int? _count;

  Future<void> _handleLog() async {
    if (_isOpen || _count != null) return;
    setState(() => _isOpen = true);
    // The sheet reports its own save errors and stays open for another try.
    final count = await showRecoveryLogSheet(
      context: context,
      title: widget.title,
      onSave: widget.onLog,
      timesRecorded: widget.timesRecorded,
    );
    if (!mounted) return;
    if (count != null) HapticUtils.success();
    setState(() {
      _isOpen = false;
      _count = count;
    });
  }

  @override
  Widget build(BuildContext context) {
    final count = _count;
    return AnimatedSwitcher(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 220),
      child: count == null
          ? ModernButton(
              key: const ValueKey('log'),
              text: 'Mark as complete',
              icon: AppIcons.check,
              width: double.infinity,
              isOutlined: !widget.isMain,
              onPressed: _handleLog,
            )
          : StatusCard(
              key: const ValueKey('logged'),
              title: 'Added to your history',
              lines: [
                completionLabel(count),
                'You can manage this session in your practice history.',
              ],
              tone: StatusTone.done,
              isLive: true,
              actions: [
                ?widget.next,
                ModernButton(
                  text: 'Done',
                  isOutlined: true,
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
                TextActionButton(
                  text: 'View history',
                  onPressed: () {
                    Singleton().openView(TabView.practiceHistory);
                    Navigator.of(context).popUntil((route) => route.isFirst);
                  },
                ),
              ],
            ),
    );
  }
}
