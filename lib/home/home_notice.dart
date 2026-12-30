import 'dart:async';

import 'package:app_settings/app_settings.dart';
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

  /// Priorities and goals, which do not return from the account.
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
      title: "Medication reminders can't arrive",
      tone: StatusTone.attention,
      isLive: true,
      lines: const [
        'Notifications are turned off for ParkiWell in your device settings.',
      ],
      actions: [
        ModernButton.tinted(
          text: 'Open device settings',
          onPressed: () => unawaited(
            AppSettings.openAppSettings(type: AppSettingsType.notification),
          ),
        ),
        TextActionButton(
          text: 'View reminder settings',
          onPressed: () =>
              unawaited(openSettingsPage<void>(context, const RemindersPage())),
        ),
      ],
    ),
    HomeNotice.chooseAgain => StatusCard(
      title: 'Choose what Home shows first',
      icon: AppIcons.adjust,
      lines: const [
        "Health priorities and weekly goals are stored only on the device, so "
            "they didn't return with your records. You can set your goals in "
            'Practice.',
      ],
      actions: [
        ModernButton.tinted(
          text: 'Choose priorities',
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
