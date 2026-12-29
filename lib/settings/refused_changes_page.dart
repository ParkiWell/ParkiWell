import 'package:flutter/material.dart';

import '../services/offline_sync_engine.dart';
import '../singleton.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/app_page.dart';
import '../widgets/modern_button.dart';
import 'friendly_dates.dart';
import 'settings_widgets.dart';

/// Names a change the server refused, in the words of the app.
({String title, String action}) describeMutation(SyncMutation mutation) {
  final kind = switch (mutation.entityType) {
    SyncEntityType.log => 'Symptom entry',
    SyncEntityType.schedule => 'Medication',
    SyncEntityType.recoverySession => 'Practice session',
    SyncEntityType.medicationEvent => 'Dose record',
    SyncEntityType.motionSession => 'Motion coach result',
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
  final action = mutation.operation == SyncMutationOperation.delete
      ? 'removed'
      : 'saved';
  return detail.isEmpty
      ? (title: kind, action: sentence(action))
      : (title: detail, action: '$kind, $action');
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

  Future<void> _retry() async {
    setState(() => _retrying = true);
    final messenger = ScaffoldMessenger.of(context);
    final requeued = await Singleton().retryDeadLetteredMutations();
    if (!mounted) return;
    showSettingsMessage(
      messenger,
      'Trying ${counted(requeued, 'change')} again.',
    );
    Navigator.pop(context);
  }

  Future<void> _discard() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        scrollable: true,
        actionsOverflowButtonSpacing: 8,
        title: const Text('Stop trying to back these up?'),
        content: const Text(
          'They never reach your account, and this phone may lose them the '
          'next time it updates from there.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Keep them'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            style: destructiveButtonStyle(c),
            child: const Text('Stop trying'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    HapticUtils.mediumImpact();
    await Singleton().discardDeadLetteredMutations();
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final now = DateTime.now();
    return AppPage(
      title: 'Not backed up',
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
              ? const SizedBox(height: 20)
              : Divider(color: context.colors.divider),
          itemBuilder: (context, index) {
            if (index == 0) {
              return SettingsLead(
                title:
                    '${counted(_changes.length, 'change')} did not reach '
                    'your account',
                body: 'Everything here is still saved on this phone.',
              );
            }
            if (index == _changes.length + 1) {
              return TextButton(
                onPressed: _discard,
                style: TextButton.styleFrom(
                  foregroundColor: context.colors.error,
                ),
                child: const Text('Stop trying to back these up'),
              );
            }
            final change = _changes[index - 1];
            final words = describeMutation(change);
            return MergeSemantics(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 4,
                  vertical: 14,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(words.title, style: textTheme.titleMedium),
                    const SizedBox(height: 3),
                    Text(
                      '${words.action} '
                      '${relativeMoment(change.clientUpdatedAt.toLocal(), now)}',
                      style: textTheme.bodyMedium,
                    ),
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
