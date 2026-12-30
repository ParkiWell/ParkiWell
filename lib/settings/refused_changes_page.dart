import 'package:flutter/material.dart';

import '../services/offline_sync_engine.dart';
import '../singleton.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../utils/date_words.dart';
import '../utils/words.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_feedback.dart';
import '../widgets/app_page.dart';
import '../widgets/modern_button.dart';
import 'settings_widgets.dart';

/// Names a change the server refused, in the words of the app.
({String title, String? kind, String action}) describeMutation(
  SyncMutation mutation,
) {
  final kind = switch (mutation.entityType) {
    SyncEntityType.log => 'Symptom entry',
    SyncEntityType.schedule => 'Medication',
    SyncEntityType.recoverySession => 'Practice session',
    SyncEntityType.medicationEvent => 'Dose record',
    SyncEntityType.motionSession => 'Motion Coach result',
  };
  final payload = mutation.payload;
  final detail =
      (payload['symptom'] ??
              payload['name'] ??
              payload['medication_name'] ??
              payload['title'] ??
              payload['routine_name'] ??
              '')
          .toString()
          .trim();
  return (
    title: detail.isEmpty ? kind : detail,
    kind: detail.isEmpty ? null : kind,
    action: mutation.operation == SyncMutationOperation.delete
        ? 'Deleted'
        : 'Saved',
  );
}

/// Lists the changes that could not be backed up, with a retry for all.
class RefusedChangesPage extends StatefulWidget {
  const RefusedChangesPage({super.key});

  @override
  State<RefusedChangesPage> createState() => _RefusedChangesPageState();
}

class _RefusedChangesPageState extends State<RefusedChangesPage> {
  late final List<SyncMutation> _changes = Singleton().deadLetteredMutations;
  bool _retrying = false;

  static const String _failure =
      "Couldn't save your choice. The changes are still stored on this "
      'device. Try again.';

  Future<void> _retry() async {
    setState(() => _retrying = true);
    final messenger = ScaffoldMessenger.of(context);
    final int requeued;
    try {
      requeued = await Singleton().retryDeadLetteredMutations();
    } catch (_) {
      if (mounted) setState(() => _retrying = false);
      showAppMessageOn(messenger, _failure);
      return;
    }
    if (!mounted) return;
    showAppMessageOn(
      messenger,
      'Trying to back up ${counted(requeued, 'change')} again.',
    );
    Navigator.pop(context);
  }

  Future<void> _discard() async {
    final one = _changes.length == 1;
    final discard = await showChoiceDialog<bool>(
      context,
      title: 'Stop backing up ${one ? 'this change' : 'these changes'}?',
      message:
          '${counted(_changes.length, 'change')} will never be saved to your '
          'account, and ${one ? 'it' : 'they'} may be removed from this device '
          'the next time it updates from your account. This cannot be undone.',
      primary: const DialogChoice('Try again', false),
      others: const [
        DialogChoice('Stop backing up', true, isDestructive: true),
      ],
    );
    if (discard == null || !mounted) return;
    if (!discard) return _retry();
    HapticUtils.mediumImpact();
    final messenger = ScaffoldMessenger.of(context);
    try {
      await Singleton().discardDeadLetteredMutations();
    } catch (_) {
      showAppMessageOn(messenger, _failure);
      return;
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final now = DateTime.now();
    return AppPage(
      title: 'Backup details',
      dock: ModernButton(
        text: 'Try again',
        isLoading: _retrying,
        onPressed: _retry,
      ),
      body: Builder(
        builder: (context) => ListView.separated(
          padding: pagePadding(context),
          itemCount: _changes.length + 2,
          separatorBuilder: (_, index) => index == 0 || index >= _changes.length
              ? const SizedBox(height: AppSpace.s6)
              : Divider(color: context.colors.divider),
          itemBuilder: (context, index) {
            if (index == 0) {
              return SettingsText(
                "${counted(_changes.length, 'change')} couldn't be backed up. "
                '${_changes.length == 1 ? 'It is' : 'They are'} still stored '
                'on this device.',
              );
            }
            if (index == _changes.length + 1) {
              return TextActionButton(
                text: _changes.length == 1
                    ? 'Stop backing up this change'
                    : 'Stop backing up these changes',
                isDestructive: true,
                onPressed: _discard,
              );
            }
            final change = _changes[index - 1];
            final words = describeMutation(change);
            return MergeSemantics(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpace.s1,
                  vertical: AppSpace.s3,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(words.title, style: textTheme.titleMedium),
                    const SizedBox(height: AppSpace.s1),
                    MetadataLine([
                      ?words.kind,
                      '${words.action} '
                          '${relativeMoment(change.clientUpdatedAt.toLocal(), now, is24Hour: MediaQuery.alwaysUse24HourFormatOf(context))}',
                    ]),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
