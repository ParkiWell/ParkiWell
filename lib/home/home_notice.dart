import 'dart:async';

import 'package:flutter/material.dart';

import '../profile/care_focus_view.dart';
import '../services/care_focus.dart';
import '../services/medication_reminder_service.dart';
import '../settings/left_behind_notice.dart';
import '../settings/reminders_page.dart';
import '../settings/settings_widgets.dart' show openSettingsPage;
import '../singleton.dart';
import '../theme/app_icons.dart';

import '../widgets/modern_button.dart';
import '../widgets/status_card.dart';

/// Something about the records or the settings that a person has to know.
enum HomeNotice {
  /// Records or changes that this phone cannot open.
  leftBehind,

  /// Reminders that are on in the app and turned off in the phone.
  remindersBlocked,

  /// The focus and the goals, which do not return from the account.
  chooseAgain;

  /// Changes when [current] can change.
  static final Listenable changes = Listenable.merge([
    Singleton().leftBehind,
    MedicationReminderService().status,
    CareFocusStore.shared,
  ]);

  /// The most important notice, or null. Home shows one at a time.
  static HomeNotice? current({required bool hasRecords}) {
    if (Singleton().leftBehind.value != null) return leftBehind;
    if (MedicationReminderService().status.value?.isBlocked ?? false) {
      return remindersBlocked;
    }
    // Without records, nothing tells the person apart from a new one.
    if (CareFocusStore.shared.asksAgain && hasRecords) return chooseAgain;
    return null;
  }
}

/// The card of a [HomeNotice].
class HomeNoticeCard extends StatelessWidget {
  const HomeNoticeCard(this.notice, {super.key});

  final HomeNotice notice;

  @override
  Widget build(BuildContext context) => switch (notice) {
    HomeNotice.leftBehind => const LeftBehindNotice(gap: 0),
    HomeNotice.remindersBlocked => StatusCard(
      title: BlockedRemindersNotice.title,
      tone: StatusTone.attention,
      isLive: true,
      lines: const [BlockedRemindersNotice.text],
      actions: [
        const ModernButton(
          isOutlined: true,
          text: 'Open device settings',
          onPressed: BlockedRemindersNotice.openDeviceSettings,
        ),
        TextActionButton(
          text: 'View reminder settings',
          onPressed: () =>
              unawaited(openSettingsPage<void>(context, const RemindersPage())),
        ),
      ],
    ),
    HomeNotice.chooseAgain => StatusCard(
      title: focusQuestion,
      icon: AppIcons.adjust,
      lines: const [
        'Your Home screen order and weekly goals are stored only on the device '
            "where you set them, so they weren't restored with your records. You "
            'can set your goals again in Practice.',
      ],
      actions: [
        ModernButton(
          isOutlined: true,
          text: 'Set up Home',
          onPressed: () => unawaited(openHealthPriorities(context)),
        ),
        TextActionButton(
          text: 'Dismiss',
          onPressed: () => unawaited(CareFocusStore.shared.setAsksAgain(false)),
        ),
      ],
    ),
  };
}
