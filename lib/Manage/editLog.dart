import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/custom_symptoms.dart';
import '../services/open_work.dart';
import '../singleton.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../utils/log_timestamp.dart';
import '../utils/date_words.dart';
import '../widgets/app_feedback.dart';
import '../widgets/app_page.dart';
import '../widgets/date_time_controls.dart';
import '../widgets/day_chooser.dart';
import '../widgets/labeled_field.dart';
import '../widgets/leave_guard.dart';
import '../widgets/modern_button.dart';
import 'choice_tile.dart';
import 'confirm_delete.dart';
import 'custom_symptom_sheet.dart';
import 'severity_picker.dart';
import 'saved_symptom.dart';
import '../widgets/smooth_size.dart';

/// Logs a new symptom, or edits the saved one with [entryId].
class EditLogScreen extends StatefulWidget {
  final String? entryId;

  /// Selected when the form opens, for a shortcut that names a symptom.
  final String? initialSymptom;

  const EditLogScreen({super.key, this.entryId, this.initialSymptom});

  @override
  State<EditLogScreen> createState() => _EditLogScreenState();
}

class _EditLogScreenState extends State<EditLogScreen> with OpenWorkPage {
  final _singleton = Singleton();
  final _note = TextEditingController();
  final _noteFocus = FocusNode();
  final _symptomKey = GlobalKey();
  final _severityKey = GlobalKey();

  /// The entry as it was when the form opened. A part that the person does
  /// not change is saved back exactly as it was stored.
  SavedSymptom? _original;
  String? _symptom;

  /// What saving would have stored right after the form opened.
  late final List<String> _savedFields;

  /// Null until the person selects a level, so no rating is saved that nobody
  /// chose.
  Severity? _severity;

  /// Null means now for a new entry, and unchanged for a saved one.
  DateTime? _chosenTime;
  bool _whenOpen = false;
  bool _isSaving = false;
  String? _symptomError;
  String? _severityError;

  /// Characters allowed in the note.
  late final int _noteLimit;

  /// What the form showed when it opened, to tell whether something changed.
  late final String? _openedSymptom;
  late final Severity? _openedSeverity;
  late final String _openedNote;

  bool get _isEditing => widget.entryId != null;
  bool get _isChanged =>
      _symptom != _openedSymptom ||
      _severity != _openedSeverity ||
      _note.text != _openedNote ||
      _chosenTime != null;

  /// Whether a tap on the main button would save the entry.
  bool get _isComplete =>
      composeSymptom(_symptom, _note.text).isNotEmpty &&
      (_severity != null || _original != null);
  DateTime get _shownTime => _chosenTime ?? _original?.at ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    _symptom = widget.initialSymptom;
    final id = widget.entryId;
    final original = _original = id == null
        ? null
        : SavedSymptom.find(_singleton, id);
    if (original != null) {
      final parts = splitSymptom(original.text);
      _symptom = parts.symptom;
      _note.text = parts.note;
      _severity = original.severity;
    }
    _savedFields = [
      original?.storedTime ?? '',
      composeSymptom(_symptom, _note.text),
      original?.storedSeverity ?? '',
    ];
    // An imported note can be longer, and it must stay editable.
    _noteLimit = math.max(260, _note.text.length);
    _openedSymptom = _symptom;
    _openedSeverity = _severity;
    _openedNote = _note.text;
  }

  @override
  void dispose() {
    _note.dispose();
    _noteFocus.dispose();
    super.dispose();
  }

  void _chooseSymptom(String symptom) {
    HapticUtils.selectionClick();
    setState(() {
      // A second tap clears the choice, which leaves the note on its own.
      _symptom = _symptom == symptom ? null : symptom;
      _symptomError = null;
    });
  }

  Future<void> _addCustom() async {
    HapticUtils.lightImpact();
    final name = await showCustomSymptomSheet(context);
    if (!mounted) return;
    setState(() {
      if (name != null) {
        _symptom = name;
        _symptomError = null;
      }
    });
  }

  /// The choices to show. The symptom of a saved entry stays visible after
  /// its name was removed.
  List<String> get _choices {
    final own = CustomSymptomStore.shared.names;
    final chosen = _symptom;
    return [
      ...commonSymptoms,
      ...own,
      if (chosen != null &&
          !commonSymptoms.contains(chosen) &&
          !own.contains(chosen))
        chosen,
    ];
  }

  Future<void> _pickDate() async {
    HapticUtils.selectionClick();
    final now = DateTime.now();
    final shown = _shownTime;
    final date = await showDayChooser(
      context: context,
      title: 'Date of the symptom',
      selected: shown,
      first: DateTime(2000),
      last: now,
    );
    if (date == null || !mounted) return;
    final chosen = DateTime(
      date.year,
      date.month,
      date.day,
      shown.hour,
      shown.minute,
    );
    final latest = DateTime.now();
    setState(() => _chosenTime = chosen.isAfter(latest) ? latest : chosen);
  }

  Future<void> _pickTime() async {
    HapticUtils.selectionClick();
    final shown = _shownTime;
    final time = await showParkiWellTimePicker(
      context: context,
      selectedDate: shown,
      initialTime: TimeOfDay.fromDateTime(shown),
    );
    if (time == null || !mounted) return;
    setState(() {
      _chosenTime = DateTime(
        shown.year,
        shown.month,
        shown.day,
        time.hour,
        time.minute,
      );
    });
  }

  void _reveal(GlobalKey key) {
    final target = key.currentContext;
    if (target == null) return;
    Scrollable.ensureVisible(
      target,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 240),
      curve: Curves.easeOut,
    );
  }

  Future<void> _save() async {
    if (_isSaving) return;
    final text = composeSymptom(_symptom, _note.text);
    final original = _original;
    // An older entry can hold a level that this version does not know. It
    // stays as it is unless the person selects another one.
    final keepsSeverity = original != null && _severity == original.severity;
    final severity = keepsSeverity
        ? original.storedSeverity
        : _severity?.stored;
    if (text.isEmpty || severity == null) {
      HapticUtils.error();
      setState(() {
        _symptomError = text.isEmpty
            ? 'Select a symptom, or describe it in the notes.'
            : null;
        _severityError = severity == null ? 'Select a severity.' : null;
      });
      _reveal(text.isEmpty ? _symptomKey : _severityKey);
      return;
    }
    _noteFocus.unfocus();
    setState(() => _isSaving = true);

    final time = original != null && _chosenTime == null
        ? original.storedTime
        : formatLogTimestamp(_chosenTime ?? DateTime.now());
    final entryId = widget.entryId;
    final newId = entryId == null
        ? await _singleton.saveLog(time, text, severity)
        : null;
    final saved = entryId == null
        ? newId != null
        : await _singleton.updateLogEntryById(
            entryId,
            time,
            text,
            severity,
            opened: _savedFields,
          );
    if (!mounted) return;
    setState(() => _isSaving = false);
    if (!saved) {
      HapticUtils.error();
      showAppMessage(
        context,
        entryId == null || _singleton.logIDs.contains(entryId)
            ? "Couldn't save the symptom. Try again."
            : 'This entry was deleted on another device.',
      );
      return;
    }

    HapticUtils.success();
    final messenger = ScaffoldMessenger.of(context);
    if (_isEditing) {
      showAppMessageOn(messenger, 'Changes saved');
    } else {
      showAppMessageOn(
        messenger,
        '${_symptom ?? 'Symptom'} logged',
        onUndo: () => _undo(messenger, newId!),
      );
    }
    final navigator = Navigator.of(context);
    if (navigator.canPop()) navigator.pop();
  }

  static Future<void> _undo(ScaffoldMessengerState messenger, String id) async {
    if (await Singleton().deleteLogById(id)) {
      HapticUtils.mediumImpact();
      return;
    }
    HapticUtils.error();
    showAppMessageOn(
      messenger,
      "Couldn't undo. You can delete the entry in Symptom history.",
    );
  }

  Future<void> _delete() async {
    HapticUtils.lightImpact();
    final confirmed = await confirmDelete(
      context,
      title: 'Delete this symptom entry?',
      message: 'This permanently removes the entry from your symptom history.',
    );
    if (!confirmed || !mounted) return;
    final deleted = await _singleton.deleteLogById(widget.entryId!);
    if (!mounted) return;
    if (!deleted) {
      HapticUtils.error();
      showAppMessage(context, "Couldn't delete the entry. Try again.");
      return;
    }
    HapticUtils.mediumImpact();
    showAppMessage(context, 'Symptom entry deleted');
    Navigator.of(context).pop();
  }

  /// Balance, sleep, and mood are not symptoms by name, so "mild" alone does
  /// not say what is rated.
  String? get _severityHelp => switch (_symptom) {
    'Balance' => 'Rate how much trouble you had with your balance.',
    'Sleep' => 'Rate how much trouble you had with sleep.',
    'Mood' => 'Rate how much your mood troubled you.',
    _ => null,
  };

  String _whenLabel(BuildContext context) {
    final time = _chosenTime ?? _original?.at;
    if (time != null) {
      return '${shortDayLabel(time, DateTime.now())}, '
          '${clockTime(context, time)}';
    }
    return _isEditing ? 'Date unknown' : 'Now';
  }

  @override
  Widget build(BuildContext context) {
    return LeaveGuard(
      changes: _note,
      isChanged: () => _isChanged && !_isSaving,
      title: _isEditing ? 'Save your changes?' : 'Save this symptom?',
      message: _isEditing
          ? "Your changes to this symptom entry haven't been saved."
          : "This symptom entry hasn't been saved.",
      saveLabel: _isEditing ? 'Save changes' : 'Save symptom',
      canSave: () => _isComplete,
      onSave: _save,
      discardLabel: _isEditing ? 'Discard changes' : 'Discard entry',
      child: AppPage(
        title: _isEditing ? 'Edit symptom entry' : 'Log a symptom',
        dock: ModernButton(
          text: _isEditing ? 'Save changes' : 'Save symptom',
          icon: AppIcons.check,
          isLoading: _isSaving,
          onPressed: _save,
        ),
        body: _buildForm(context),
      ),
    );
  }

  Widget _buildForm(BuildContext context) {
    final symptomError = _symptomError;
    final severityError = _severityError;

    return PageScroll(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LabeledField(
            key: _symptomKey,
            label: 'Symptom',
            isGroup: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ChoiceGrid(
                  columns: 3,
                  minCellWidth: 100,
                  children: [
                    for (final symptom in _choices)
                      ChoiceTile(
                        label: symptom,
                        selected: _symptom == symptom,
                        onTap: () => _chooseSymptom(symptom),
                      ),
                  ],
                ),
                if (symptomError != null) FieldError(symptomError),
                const SizedBox(height: ChoiceGrid.gap),
                ModernButton(
                  // The same sheet removes the names added before.
                  text: CustomSymptomStore.shared.names.isEmpty
                      ? 'Add a custom symptom'
                      : 'Add or remove custom symptoms',
                  icon: AppIcons.add,
                  isOutlined: true,
                  onPressed: _addCustom,
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpace.s6),
          LabeledField(
            key: _severityKey,
            label: 'Severity',
            isGroup: true,
            help: _severityHelp,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SeverityPicker(
                  value: _severity,
                  onChanged: (value) => setState(() {
                    _severity = value;
                    _severityError = null;
                  }),
                ),
                if (severityError != null) FieldError(severityError),
              ],
            ),
          ),
          const SizedBox(height: AppSpace.s6),
          LabeledField(
            label: 'Notes (optional)',
            child: TextField(
              controller: _note,
              focusNode: _noteFocus,
              textCapitalization: TextCapitalization.sentences,
              minLines: 2,
              maxLines: 5,
              style: Theme.of(context).textTheme.bodyLarge,
              inputFormatters: [LengthLimitingTextInputFormatter(_noteLimit)],
              onChanged: (_) {
                if (_symptomError != null) {
                  setState(() => _symptomError = null);
                }
              },
              decoration: const InputDecoration(
                hintText: 'Add any details you want to remember.',
                hintMaxLines: 5,
              ),
            ),
          ),
          const SizedBox(height: AppSpace.s6),
          SmoothSize(
            duration: const Duration(milliseconds: 240),
            child: GroupedSection(
              children: [
                ParkiWellDateTimeField(
                  label: 'Date and time',
                  value: _whenLabel(context),
                  icon: AppIcons.down,
                  onTap: () {
                    HapticUtils.selectionClick();
                    setState(() => _whenOpen = !_whenOpen);
                  },
                ),
                if (_whenOpen) ...[
                  ParkiWellDateTimeField(
                    label: 'Date',
                    value: shortDayLabel(_shownTime, DateTime.now()),
                    onTap: _pickDate,
                  ),
                  ParkiWellDateTimeField(
                    label: 'Time',
                    value: clockTime(context, _shownTime),
                    onTap: _pickTime,
                  ),
                  if (!_isEditing && _chosenTime != null)
                    TextActionButton(
                      text: 'Use the current time',
                      onPressed: () => setState(() => _chosenTime = null),
                    ),
                ],
              ],
            ),
          ),
          if (_isEditing) ...[
            const SizedBox(height: AppSpace.section),
            Center(
              child: TextActionButton(
                text: 'Delete entry',
                icon: AppIcons.delete,
                isDestructive: true,
                onPressed: _delete,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
