import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/medication_reminder_service.dart';
import '../singleton.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/app_page.dart';
import '../widgets/modern_button.dart';
import '../widgets/status_card.dart';
import 'backup_file.dart';
import 'friendly_dates.dart';
import 'settings_widgets.dart';

/// Restores records from a backup file.
///
/// The person copies the contents of the file, and this page reads the
/// clipboard. It shows what the backup contains before it replaces anything.
class RestorePage extends StatefulWidget {
  const RestorePage({super.key});

  @override
  State<RestorePage> createState() => _RestorePageState();
}

class _RestorePageState extends State<RestorePage> {
  String? _text;
  BackupSummary? _summary;
  String? _error;
  bool _restoring = false;

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    final text = data?.text?.trim() ?? '';
    final summary = BackupSummary.tryParse(text);
    if (summary == null) {
      HapticUtils.error();
      setState(() {
        _error = text.isEmpty
            ? 'There is no text to paste. Copy the text of your backup file, '
                  'and allow pasting if your device asks.'
            : 'The pasted text is not a complete ParkiWell backup. Select '
                  'and copy all of the text in the file, then try again.';
      });
      return;
    }
    HapticUtils.mediumImpact();
    setState(() {
      _text = text;
      _summary = summary;
      _error = null;
    });
  }

  Future<void> _restore() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _restoring = true;
      _error = null;
    });
    final singleton = Singleton();
    final restored = await singleton.importBackupJson(_text!);
    if (restored) {
      await MedicationReminderService().syncFromSchedule(singleton.schedule);
    }
    if (!mounted) return;
    if (!restored) {
      HapticUtils.error();
      setState(() {
        _restoring = false;
        _error =
            "Couldn't restore these records. Copy the text of the backup "
            'file again and retry.';
      });
      return;
    }
    HapticUtils.success();
    showSettingsMessage(messenger, 'Records restored');
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final summary = _summary;
    return AppPage(
      title: 'Restore from backup',
      dock: summary == null
          ? ModernButton(text: 'Paste backup', onPressed: _paste)
          : ModernButton(
              text: 'Restore records',
              isLoading: _restoring,
              onPressed: _restore,
            ),
      body: SettingsScroll(
        children: [
          if (summary == null) ...[
            const _Step(1, 'Open the backup file you exported from ParkiWell.'),
            const _Step(2, 'Select and copy all of its text.'),
            const _Step(3, 'Return to this page and paste the text.'),
          ] else
            _Found(
              summary: summary,
              onStartOver: _restoring
                  ? null
                  : () => setState(() {
                      _summary = null;
                      _text = null;
                      _error = null;
                    }),
            ),
          if (_error != null) ...[
            const SizedBox(height: AppSpace.s6),
            SettingsNotice(title: 'Records not restored', body: _error!),
          ],
        ],
      ),
    );
  }
}

class _Step extends StatelessWidget {
  final int number;
  final String text;

  const _Step(this.number, this.text);

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 32),
              child: Text(
                '$number',
                style: textTheme.headlineSmall?.copyWith(color: colors.primary),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(child: Text(text, style: textTheme.bodyLarge)),
          ],
        ),
      ),
    );
  }
}

/// The contents of the pasted backup, and what restoring it replaces.
class _Found extends StatelessWidget {
  final BackupSummary summary;
  final VoidCallback? onStartOver;

  const _Found({required this.summary, required this.onStartOver});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final singleton = Singleton();
    final now = DateTime.now();
    final savedAt = summary.savedAt;
    final held = [
      if (singleton.log.isNotEmpty)
        counted(singleton.log.length, 'symptom entry', 'symptom entries'),
      if (singleton.schedule.isNotEmpty)
        counted(singleton.schedule.length, 'medication'),
      if (singleton.recoverySessions.isNotEmpty)
        counted(singleton.recoverySessions.length, 'practice session'),
    ];

    Widget line(int count, String singular, [String? plural]) => GroupedRow(
      icon: count == 0 ? AppIcons.remove : AppIcons.check,
      iconColor: count == 0 ? null : colors.success,
      title: count == 0
          ? 'No ${plural ?? '${singular}s'}'
          : counted(count, singular, plural),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          liveRegion: true,
          child: GroupedSection(
            header: savedAt == null
                ? 'Backup contents'
                : 'Backup exported ${relativeMoment(savedAt, now)}',
            children: [
              line(summary.symptoms, 'symptom entry', 'symptom entries'),
              line(summary.medications, 'medication'),
              line(summary.sessions, 'practice session'),
            ],
          ),
        ),
        if (held.isNotEmpty) ...[
          const SizedBox(height: AppSpace.s6),
          StatusCard(
            title: 'This replaces your current records',
            tone: StatusTone.attention,
            lines: [
              'This device has ${listed(held)}. To keep a copy, go back and '
                  'export a backup file first.',
            ],
          ),
        ],
        const SizedBox(height: AppSpace.s3),
        TextActionButton(
          text: 'Paste a different backup',
          onPressed: onStartOver,
        ),
      ],
    );
  }
}
