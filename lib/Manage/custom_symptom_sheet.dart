import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/custom_symptoms.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_feedback.dart' show FieldError;
import '../widgets/app_modal.dart';
import '../widgets/labeled_field.dart';
import '../widgets/leave_guard.dart';
import '../widgets/modern_button.dart';
import '../widgets/settle_touches.dart';
import '../widgets/sheet_frame.dart';

/// Asks for the name of a new symptom and lists the ones added before, which
/// can be removed here and brought back while the sheet is open. Returns the
/// name to select, or null.
Future<String?> showCustomSymptomSheet(BuildContext context) =>
    showAppSheet<String>(
      context: context,
      builder: (_) => const _CustomSymptomSheet(),
    );

class _CustomSymptomSheet extends StatefulWidget {
  const _CustomSymptomSheet();

  @override
  State<_CustomSymptomSheet> createState() => _CustomSymptomSheetState();
}

class _CustomSymptomSheetState extends State<_CustomSymptomSheet> {
  final _store = CustomSymptomStore.shared;
  final _name = TextEditingController();
  String? _error;
  bool _isSaving = false;

  /// The names when the sheet opened. One that is removed keeps its row, so that
  /// no other row moves under the finger.
  late final List<String> _listed = [..._store.names];

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    if (_isSaving) return;
    final name = CustomSymptomStore.clean(_name.text);
    if (name == null) {
      _fail('Enter a name for the symptom.');
      return;
    }
    // A name that exists already is selected instead of added twice.
    final existing = [
      ...commonSymptoms,
      ..._store.names,
    ].where((other) => other.toLowerCase() == name.toLowerCase()).firstOrNull;
    if (existing == null) {
      if (_store.isFull) {
        _fail(
          'You can have up to ${CustomSymptomStore.maximumCount} custom '
          'symptoms. Remove one to add another.',
        );
        return;
      }
      setState(() => _isSaving = true);
      try {
        await _store.add(name);
      } catch (_) {
        _isSaving = false;
        if (mounted) _fail("Couldn't add the symptom. Try again.");
        return;
      }
    }
    if (!mounted) return;
    HapticUtils.mediumImpact();
    Navigator.of(context).pop(existing ?? name);
  }

  void _fail(String message) {
    HapticUtils.error();
    setState(() => _error = message);
  }

  Future<void> _remove(String name) async {
    HapticUtils.selectionClick();
    try {
      await _store.remove(name);
    } catch (_) {
      if (mounted) _fail("Couldn't remove the symptom. Try again.");
    }
  }

  Future<void> _putBack(String name) async {
    HapticUtils.selectionClick();
    final before = _listed.takeWhile((other) => other != name);
    try {
      await _store.add(name, index: before.where(_store.names.contains).length);
    } catch (_) {
      if (mounted) _fail("Couldn't add the symptom back. Try again.");
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final colors = context.colors;
    final error = _error;
    return LeaveGuard(
      changes: _name,
      isChanged: () => _name.text.trim().isNotEmpty,
      isSaving: _isSaving,
      title: 'Add this symptom?',
      message: "If you leave now, this symptom won't be added.",
      saveLabel: 'Add symptom',
      onSave: _add,
      discardLabel: 'Discard symptom',
      child: SheetFrame(
        title: 'Add your own symptom',
        action: ModernButton(text: 'Add symptom', onPressed: _add),
        child: ListenableBuilder(
          listenable: _store,
          builder: (context, _) => ListView(
            shrinkWrap: true,
            padding: EdgeInsets.zero,
            children: [
              LabeledField(
                label: 'Symptom name',
                child: TextField(
                  controller: _name,
                  autofocus: true,
                  style: text.bodyLarge,
                  textCapitalization: TextCapitalization.sentences,
                  textInputAction: TextInputAction.done,
                  inputFormatters: [
                    LengthLimitingTextInputFormatter(
                      CustomSymptomStore.maximumLength,
                    ),
                  ],
                  onChanged: (_) {
                    if (_error != null) setState(() => _error = null);
                  },
                  onSubmitted: (_) => _add(),
                  decoration: InputDecoration(
                    // An example that is cut off helps nobody.
                    hintText: usesLargeText(context)
                        ? null
                        : 'For example, hand cramps',
                  ),
                ),
              ),
              if (error != null) FieldError(error),
              if (_listed.isNotEmpty) ...[
                const SizedBox(height: AppSpace.s6),
                Semantics(
                  header: true,
                  child: Text('Your custom symptoms', style: text.titleMedium),
                ),
                for (final name in _listed)
                  _OwnSymptom(
                    name,
                    isRemoved: !_store.names.contains(name),
                    onRemove: () => _remove(name),
                    onUndo: () => _putBack(name),
                  ),
                Text(
                  "Removing a symptom from this list won't affect your history.",
                  style: text.bodySmall?.copyWith(color: colors.textSecondary),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _OwnSymptom extends StatelessWidget {
  const _OwnSymptom(
    this.name, {
    required this.isRemoved,
    required this.onRemove,
    required this.onUndo,
  });

  final String name;
  final bool isRemoved;
  final VoidCallback onRemove;
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final style = Theme.of(context).textTheme.bodyLarge;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 60),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              liveRegion: isRemoved,
              child: WholeWordText(
                isRemoved ? '$name removed' : name,
                style: isRemoved
                    ? style?.copyWith(color: colors.textSecondary)
                    : style,
              ),
            ),
          ),
          // The two buttons have one place. A second tap of a tremor must not
          // undo what the first one did.
          SettleTouches(
            trigger: isRemoved,
            child: isRemoved
                ? TextActionButton(text: 'Undo', onPressed: onUndo)
                : IconButton(
                    onPressed: onRemove,
                    tooltip: 'Remove $name',
                    icon: Icon(AppIcons.delete, color: colors.error),
                  ),
          ),
        ],
      ),
    );
  }
}
