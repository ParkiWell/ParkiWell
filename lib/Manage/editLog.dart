import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/custom_symptoms.dart';
import '../services/tutorial_targets.dart';
import '../singleton.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../utils/log_timestamp.dart';
import '../widgets/app_page.dart';
import '../widgets/date_time_controls.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/modern_button.dart';
import 'choice_tile.dart';
import 'confirm_delete.dart';
import 'custom_symptom_sheet.dart';
import 'day_words.dart';
import 'saved_confirmation.dart';
import 'severity_picker.dart';
import 'saved_symptom.dart';

/// Logs a new symptom, or edits the saved one with [entryId].
class EditLogScreen extends StatefulWidget {
  final String? entryId;

  /// Selected when the form opens, for a shortcut that names a symptom.
  final String? initialSymptom;

  const EditLogScreen({super.key, this.entryId, this.initialSymptom});

  @override
  State<EditLogScreen> createState() => _EditLogScreenState();
}

class _EditLogScreenState extends State<EditLogScreen> {
  final _singleton = Singleton();
  final _note = TextEditingController();
  final _noteFocus = FocusNode();
  final _scroll = ScrollController();

  /// The entry as it was when the form opened. A part that the person does
  /// not change is saved back exactly as it was stored.
  SavedSymptom? _original;
  String? _symptom;
  Severity? _severity = Severity.moderate;

  /// Null means now for a new entry, and unchanged for a saved one.
  DateTime? _chosenTime;
  bool _whenOpen = false;
  bool _isSaving = false;
  bool _isSaved = false;
  String? _error;
  Timer? _leave;

  /// Characters allowed in the note.
  late final int _noteLimit;

  bool get _isEditing => widget.entryId != null;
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
    // An imported note can be longer, and it must stay editable.
    _noteLimit = math.max(260, _note.text.length);
  }

  @override
  void dispose() {
    _leave?.cancel();
    _note.dispose();
    _noteFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _chooseSymptom(String symptom) {
    HapticUtils.selectionClick();
    setState(() {
      // A second tap clears the choice, which leaves the note on its own.
      _symptom = _symptom == symptom ? null : symptom;
      _error = null;
    });
  }

  Future<void> _addOwn() async {
    HapticUtils.lightImpact();
    final name = await showCustomSymptomSheet(context);
    if (!mounted) return;
    setState(() {
      if (name != null) {
        _symptom = name;
        _error = null;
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
    final first = DateTime(2000);
    final shown = _shownTime;
    final date = await showDatePicker(
      context: context,
      initialDate: shown.isBefore(first)
          ? first
          : (shown.isAfter(now) ? now : shown),
      firstDate: first,
      lastDate: now,
      helpText: 'When did this happen?',
      cancelText: 'Cancel',
      confirmText: 'Choose date',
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

  /// Shows the error under the choices and scrolls to them.
  void _showError(String message) {
    HapticUtils.error();
    setState(() => _error = message);
    if (!_scroll.hasClients || _scroll.offset <= 0) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _scroll.jumpTo(0);
    } else {
      _scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOut,
      );
    }
  }

  void _notify(String message) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _save() async {
    if (_isSaving) return;
    final text = composeSymptom(_symptom, _note.text);
    if (text.isEmpty) {
      _showError('Choose a symptom, or describe it in a note.');
      return;
    }
    _noteFocus.unfocus();
    setState(() => _isSaving = true);

    final original = _original;
    final String time;
    if (original != null && _chosenTime == null) {
      time = original.storedTime;
    } else {
      time = formatLogTimestamp(_chosenTime ?? DateTime.now());
    }
    final severity = _severity == original?.severity && original != null
        ? original.storedSeverity
        : (_severity ?? Severity.moderate).stored;

    final entryId = widget.entryId;
    final saved = entryId == null
        ? await _singleton.saveLog(time, text, severity)
        : await _singleton.updateLogEntryById(entryId, time, text, severity);
    if (!mounted) return;
    if (!saved) {
      HapticUtils.error();
      setState(() => _isSaving = false);
      _notify('This symptom was not saved. Try again.');
      return;
    }

    HapticUtils.success();
    if (_isEditing) {
      _notify('Changes saved.');
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _isSaving = false;
      _isSaved = true;
    });
    // A screen reader needs longer to read the confirmation out.
    final reading = MediaQuery.accessibleNavigationOf(context);
    _leave = Timer(Duration(milliseconds: reading ? 2600 : 1150), _finish);
  }

  /// Returns to the screen that opened the form.
  void _finish() {
    if (!mounted) return;
    final navigator = Navigator.of(context);
    if (navigator.canPop() && (ModalRoute.of(context)?.isCurrent ?? false)) {
      navigator.pop();
    }
  }

  Future<void> _delete() async {
    HapticUtils.lightImpact();
    final confirmed = await confirmDelete(
      context,
      title: 'Delete this symptom?',
      message: 'It is removed from your history for good.',
    );
    if (!confirmed || !mounted) return;
    final deleted = await _singleton.deleteLogById(widget.entryId!);
    if (!mounted) return;
    if (!deleted) {
      HapticUtils.error();
      _notify('This symptom was not deleted. Try again.');
      return;
    }
    HapticUtils.mediumImpact();
    _notify('Symptom deleted.');
    Navigator.of(context).pop();
  }

  String _whenLabel(BuildContext context) {
    final time = _chosenTime ?? _original?.at;
    if (time != null) {
      return '${dayLabel(time, DateTime.now())}, ${clockTime(context, time)}';
    }
    return _isEditing ? 'Date unknown' : 'Now';
  }

  @override
  Widget build(BuildContext context) {
    if (_isSaved) {
      final severity = _severity ?? Severity.moderate;
      final time = _chosenTime;
      return AppPage(
        title: 'Log a symptom',
        body: SavedConfirmation(
          title: '${_symptom ?? 'Symptom'} saved',
          detail: [
            severity.label,
            if (time != null) _whenLabel(context),
          ].join('\n'),
        ),
      );
    }
    return AppPage(
      title: _isEditing ? 'Edit symptom' : 'Log a symptom',
      dock: KeyedSubtree(
        key: TutorialTargets.saveSymptomButtonKey,
        child: ModernButton(
          text: _isEditing ? 'Save changes' : 'Save symptom',
          icon: AppIcons.check,
          isLoading: _isSaving,
          onPressed: _save,
        ),
      ),
      // AppPage reports the extent of its bars through MediaQuery, so the
      // padding needs a context below the page.
      body: Builder(builder: _buildForm),
    );
  }

  Widget _buildForm(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final error = _error;
    final still = MediaQuery.disableAnimationsOf(context);

    return SingleChildScrollView(
      controller: _scroll,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: pagePadding(context, top: 4, bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionHeading(title: 'What did you notice?'),
          const SizedBox(height: 14),
          KeyedSubtree(
            key: TutorialTargets.symptomInputKey,
            child: ChoiceGrid(
              columns: 3,
              minCellWidth: 84,
              children: [
                for (final symptom in _choices)
                  ChoiceTile(
                    label: symptom,
                    selected: _symptom == symptom,
                    onTap: () => _chooseSymptom(symptom),
                  ),
              ],
            ),
          ),
          if (error != null) FieldError(error),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _addOwn,
              icon: const Icon(AppIcons.add, size: 20),
              label: const Text('Add your own symptom'),
            ),
          ),
          const SizedBox(height: 14),
          const SectionHeading(title: 'How strong was it?'),
          const SizedBox(height: 6),
          SeverityPicker(
            value: _severity,
            onChanged: (value) => setState(() => _severity = value),
          ),
          const SizedBox(height: 22),
          TextField(
            controller: _note,
            focusNode: _noteFocus,
            textCapitalization: TextCapitalization.sentences,
            minLines: 1,
            maxLines: 5,
            style: textTheme.bodyLarge,
            inputFormatters: [LengthLimitingTextInputFormatter(_noteLimit)],
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            decoration: InputDecoration(
              labelText: _symptom == null ? 'Or describe it' : 'Add a note',
              hintText: 'For example, left hand after lunch',
              hintMaxLines: 3,
            ),
          ),
          const SizedBox(height: AppSpace.tight),
          AnimatedSize(
            duration: still ? Duration.zero : const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: GroupedSection(
              children: [
                ParkiWellDateTimeField(
                  label: 'When',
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
                    value: dayLabel(_shownTime, DateTime.now()),
                    onTap: _pickDate,
                  ),
                  ParkiWellDateTimeField(
                    label: 'Time',
                    value: clockTime(context, _shownTime),
                    onTap: _pickTime,
                  ),
                  if (!_isEditing && _chosenTime != null)
                    Center(
                      child: TextButton(
                        style: TextButton.styleFrom(
                          minimumSize: const Size(96, 56),
                        ),
                        onPressed: () {
                          HapticUtils.selectionClick();
                          setState(() => _chosenTime = null);
                        },
                        child: const Text('Use the current time'),
                      ),
                    ),
                ],
              ],
            ),
          ),
          if (_isEditing) ...[
            const SizedBox(height: 28),
            Center(
              child: TextButton.icon(
                style: TextButton.styleFrom(
                  foregroundColor: colors.error,
                  minimumSize: const Size(96, AppSpace.control),
                ),
                onPressed: _delete,
                icon: const Icon(AppIcons.delete),
                label: const Text('Delete this symptom'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
