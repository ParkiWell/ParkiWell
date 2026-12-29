import 'package:flutter/material.dart';

import '../Recovery/recovery_data.dart' show formatRecoveryDate;
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import 'modern_button.dart';
import 'sheet_frame.dart';

/// Saves a completion at the given time and returns how often the session
/// has now been done.
typedef RecoveryLogSave = Future<int> Function(DateTime completedAt);

/// Asks when the session called [title] was done, then saves it.
///
/// Returns the new count, or null when the person closed the sheet.
Future<int?> showRecoveryLogSheet({
  required BuildContext context,
  required String title,
  required RecoveryLogSave onSave,
}) {
  return showModalBottomSheet<int>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _RecoveryLogSheet(title: title, onSave: onSave),
  );
}

class _RecoveryLogSheet extends StatefulWidget {
  final String title;
  final RecoveryLogSave onSave;

  const _RecoveryLogSheet({required this.title, required this.onSave});

  @override
  State<_RecoveryLogSheet> createState() => _RecoveryLogSheetState();
}

class _RecoveryLogSheetState extends State<_RecoveryLogSheet> {
  final DateTime _today = DateUtils.dateOnly(DateTime.now());
  late final DateTime _yesterday = DateTime(
    _today.year,
    _today.month,
    _today.day - 1,
  );
  late DateTime _date = _today;
  bool _isSaving = false;
  String? _error;

  bool get _isOtherDay => _date != _today && _date != _yesterday;

  void _select(DateTime date) {
    if (_isSaving) return;
    HapticUtils.selectionClick();
    setState(() {
      _date = date;
      _error = null;
    });
  }

  Future<void> _chooseDate() async {
    if (_isSaving) return;
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: _today,
      helpText: 'Completion date',
    );
    if (picked != null && mounted) _select(DateUtils.dateOnly(picked));
  }

  Future<void> _save() async {
    if (_isSaving) return;
    setState(() {
      _isSaving = true;
      _error = null;
    });

    try {
      final now = DateTime.now();
      final completedAt = DateTime(
        _date.year,
        _date.month,
        _date.day,
        now.hour,
        now.minute,
      );
      final count = await widget.onSave(completedAt);
      if (count <= 0) throw StateError('Session could not be saved');
      if (!mounted) return;
      Navigator.pop(context, count);
    } catch (_) {
      if (!mounted) return;
      HapticUtils.error();
      setState(() {
        _isSaving = false;
        _error = "Couldn't save this session. Try again.";
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return SheetFrame(
      title: 'When did you complete it?',
      description: widget.title,
      action: ModernButton(
        text: 'Add to history',
        isLoading: _isSaving,
        onPressed: _save,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _DayOption(
              label: 'Today',
              selected: _date == _today,
              onTap: () => _select(_today),
            ),
            const SizedBox(height: AppSpace.s3),
            _DayOption(
              label: 'Yesterday',
              selected: _date == _yesterday,
              onTap: () => _select(_yesterday),
            ),
            const SizedBox(height: AppSpace.s3),
            _DayOption(
              label: _isOtherDay
                  ? formatRecoveryDate(_date)
                  : 'Choose another date',
              selected: _isOtherDay,
              onTap: _chooseDate,
            ),
            if (_error != null) ...[
              const SizedBox(height: AppSpace.s4),
              Semantics(
                liveRegion: true,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(AppIcons.warning, color: colors.error, size: 22),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _error!,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: colors.error,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// One day to choose. The selected one is filled and carries a check, so it
/// does not depend on color alone.
class _DayOption extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _DayOption({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final foreground = selected ? colors.textOnPrimary : colors.textPrimary;
    return Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      child: Material(
        color: selected ? context.filledButtonColor : colors.surfaceVariant,
        borderRadius: BorderRadius.circular(AppRadius.control),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 60),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      label,
                      style: Theme.of(
                        context,
                      ).textTheme.titleMedium?.copyWith(color: foreground),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Icon(
                    selected ? AppIcons.checkCircle : AppIcons.circle,
                    size: 24,
                    color: selected ? foreground : colors.border,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
