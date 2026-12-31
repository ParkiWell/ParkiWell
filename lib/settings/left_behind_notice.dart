import 'package:flutter/material.dart';

import '../singleton.dart';
import '../state/record_sync.dart' show LeftBehind;
import '../theme/app_theme.dart';
import '../widgets/modern_button.dart';
import '../widgets/status_card.dart';
import 'restore_page.dart';
import 'settings_widgets.dart' show openSettingsPage;

/// Tells someone who moved to this phone what stayed on the earlier one, and
/// how to bring it here. It is empty when there is nothing to tell.
class LeftBehindNotice extends StatelessWidget {
  const LeftBehindNotice({super.key, this.gap = AppSpace.section});

  /// Space below the notice.
  final double gap;

  @override
  Widget build(BuildContext context) {
    final singleton = Singleton();
    return ValueListenableBuilder(
      valueListenable: singleton.leftBehind,
      builder: (context, leftBehind, _) {
        if (leftBehind == null) return const SizedBox.shrink();
        return Padding(
          padding: EdgeInsets.only(bottom: gap),
          child: StatusCard(
            title: switch (leftBehind) {
              LeftBehind.records => "Your earlier records can't be opened here",
              LeftBehind.changes => "Some earlier changes can't be opened here",
            },
            tone: StatusTone.attention,
            isLive: true,
            leadsWithActions: true,
            lines: [
              switch (leftBehind) {
                LeftBehind.records =>
                  'They are encrypted with a key that this device does not '
                      'have. When you move to a new device, the key stays on '
                      'the earlier one.',
                LeftBehind.changes =>
                  'Your records return when you sign in to your account. '
                      'Changes that were not backed up are encrypted with a '
                      'key that stays on your earlier device.',
              },
              'If you still have your earlier device, export a backup file '
                  'there and restore it here.',
            ],
            actions: [
              ModernButton(
                isOutlined: true,
                text: 'Restore from a backup file',
                onPressed: () =>
                    openSettingsPage<void>(context, const RestorePage()),
              ),
              TextActionButton(
                text: 'Dismiss',
                onPressed: singleton.dismissLeftBehind,
              ),
            ],
          ),
        );
      },
    );
  }
}
