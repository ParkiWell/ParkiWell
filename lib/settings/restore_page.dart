import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/medication_reminder_service.dart';
import '../singleton.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/app_page.dart';
import '../widgets/liquid_glass.dart' show surfaceShadow;
import '../widgets/modern_button.dart';
import 'backup_file.dart';
import 'friendly_dates.dart';
import 'settings_widgets.dart';

/// Brings records back from a saved copy.
///
/// The person copies the contents of the file, and this page reads the
/// clipboard. It shows what the copy holds before it replaces anything.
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
            ? 'There is nothing to paste yet. Copy the text of your file, '
                  'and allow pasting if your phone asks.'
            : 'That text is not a complete ParkiWell copy. Select all of '
                  'the text in the file, copy it, then try again.';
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
        _error = 'These records could not be restored. Copy the file again.';
      });
      return;
    }
    HapticUtils.success();
    showSettingsMessage(messenger, 'Your records are back on this phone.');
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final summary = _summary;
    return AppPage(
      title: 'Restore records',
      dock: summary == null
          ? ModernButton(text: 'Paste the copy', onPressed: _paste)
          : ModernButton(
              text: 'Restore these records',
              isLoading: _restoring,
              onPressed: _restore,
            ),
      body: SettingsScroll(
        children: [
          if (summary == null) ...[
            const SettingsLead(title: 'Bring back a copy you saved'),
            const SizedBox(height: 28),
            const _Step(1, 'Open the file you saved from ParkiWell.'),
            const _Step(2, 'Select all of its text and copy it.'),
            const _Step(3, 'Come back here and paste.'),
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
            const SizedBox(height: 20),
            SettingsNotice(title: 'Not restored', body: _error!),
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

/// The contents of the pasted copy, and what restoring it replaces.
class _Found extends StatelessWidget {
  final BackupSummary summary;
  final VoidCallback? onStartOver;

  const _Found({required this.summary, required this.onStartOver});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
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

    Widget line(int count, String singular, String plural) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Icon(
            AppIcons.check,
            size: scaledIconSize(context, 20),
            color: colors.success,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              counted(count, singular, plural),
              style: textTheme.bodyLarge,
            ),
          ),
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsLead(
          title: savedAt == null
              ? 'Here is what we found'
              : 'Saved ${relativeMoment(savedAt, now)}',
          live: true,
        ),
        const SizedBox(height: 24),
        DecoratedBox(
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(AppRadius.card),
            border: Border.all(color: colors.hairline),
            boxShadow: surfaceShadow(context),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
            child: Column(
              children: [
                line(summary.symptoms, 'symptom entry', 'symptom entries'),
                line(summary.medications, 'medication', 'medications'),
                line(summary.sessions, 'practice session', 'practice sessions'),
              ],
            ),
          ),
        ),
        if (held.isNotEmpty) ...[
          const SizedBox(height: AppSpace.tight),
          SettingsNotice(
            title: 'This replaces what is here now',
            body:
                '${held.join('\n')}\n\nTo keep these, go back and save a '
                'copy of them first.',
          ),
        ],
        const SizedBox(height: 12),
        TextButton(
          onPressed: onStartOver,
          child: const Text('Use a different copy'),
        ),
      ],
    );
  }
}
