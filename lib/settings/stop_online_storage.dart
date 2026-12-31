import 'package:flutter/material.dart';

import '../Manage/confirm_delete.dart';
import '../legal/legal_document.dart'
    show legalContactEmail, withdrawHealthConsentLabel;
import '../motion_coach/motion_session_history.dart';
import '../singleton.dart';
import '../utils/haptic_utils.dart';
import '../widgets/app_feedback.dart';

/// The way to end the consent to store health data in an account: it deletes the
/// account and keeps the records on this device.
///
/// [builder] gets what to do on a tap, and whether the account is being deleted
/// right now.
class StopOnlineStorage extends StatefulWidget {
  const StopOnlineStorage({super.key, required this.builder, this.onDone});

  final Widget Function(
    BuildContext context,
    VoidCallback onTap, {
    required bool isWorking,
  })
  builder;

  /// Called after the account was deleted. The person is a guest then.
  final VoidCallback? onDone;

  static const String working = 'Deleting your account…';

  @override
  State<StopOnlineStorage> createState() => _StopOnlineStorageState();
}

class _StopOnlineStorageState extends State<StopOnlineStorage> {
  final _singleton = Singleton();
  bool _isWorking = false;

  Future<void> _ask() async {
    if (_isWorking) return;
    // The page can close when the person becomes a guest, and the message about
    // the result still has to show.
    final messenger = ScaffoldMessenger.of(context);
    final confirmed = await confirmDelete(
      context,
      title: 'Delete your account and keep your records?',
      message: 'This withdraws your consent to storing health data online.',
      details: const [
        DialogList('Permanently deleted:', [
          'Your account',
          'Your online records',
          'Your AI summaries of Motion Coach results',
          'Your community posts and comments',
        ]),
        DialogList('Kept on this device:', [
          'Your records, including your Motion Coach results',
        ]),
        Text('You can keep using ParkiWell without an account.'),
        Text(
          'ParkiWell will copy your online records to this device before '
          "deleting your account. If any of them can't be copied, your account "
          "won't be deleted.",
        ),
      ],
      keepLabel: 'Keep account',
      deleteLabel: withdrawHealthConsentLabel,
    );
    if (!confirmed || !mounted) return;
    setState(() => _isWorking = true);
    var done = await _singleton.stopOnlineStorage();
    final leftOut = _singleton.resultsLeftOut;
    if (!done && leftOut > 0 && mounted) {
      if (!await _askAboutOldResults(leftOut)) {
        if (mounted) setState(() => _isWorking = false);
        return;
      }
      done = await _singleton.stopOnlineStorage(losesOldResults: true);
    }
    done ? HapticUtils.success() : HapticUtils.error();
    if (mounted) setState(() => _isWorking = false);
    if (messenger.mounted) showAppMessageOn(messenger, _describe(done: done));
    if (done) widget.onDone?.call();
  }

  /// Asks before the account is deleted with [count] results that this device
  /// has no room for.
  Future<bool> _askAboutOldResults(int count) => confirmDelete(
    context,
    title: 'Delete older Motion Coach results?',
    message:
        'This device keeps your latest '
        '${MotionSessionHistory.maximumEntriesText} Motion Coach results. '
        '${count == 1 ? 'The older result' : 'The $count older results'} '
        'will be permanently deleted.',
    details: const [
      Text(
        'If you want a copy of all your results, keep your account for now and '
        'email us at $legalContactEmail.',
      ),
    ],
    keepLabel: 'Keep account',
    deleteLabel: withdrawHealthConsentLabel,
  );

  String _describe({required bool done}) =>
      !done && _singleton.accountCopyFailed
      ? "Some of your records couldn't be copied to this device, so nothing "
            'was deleted. Check your connection and try again. If it keeps '
            'happening, email us at $legalContactEmail.'
      : !done && _singleton.isAccountDeletionUnconfirmed
      ? "ParkiWell couldn't confirm that your account was deleted. Your "
            'records are still stored on this device. ParkiWell will check '
            "again when you're online."
      : !done
      ? "Your account wasn't deleted. Check your connection and try again."
      : _singleton.accountDeletionWasPartial
      ? 'Your online records were deleted, but your sign-in details '
            "weren't. Email us at $legalContactEmail to have them removed."
      : 'Your account was deleted. Your records are stored on this device.';

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, _ask, isWorking: _isWorking);
}
