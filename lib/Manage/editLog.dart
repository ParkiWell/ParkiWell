import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import '../services/custom_symptoms.dart';
import '../services/open_work.dart';
import '../services/record_rows.dart';
import '../services/saved_symptom.dart';
import '../services/symptom_draft.dart';
import '../singleton.dart';
import '../state/record_changes.dart' show keepOtherChanges;
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/date_words.dart';
import '../utils/haptic_utils.dart';
import '../utils/log_timestamp.dart';
import '../utils/words.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_feedback.dart';
import '../widgets/app_page.dart';
import '../widgets/choice_tile.dart';
import '../widgets/labeled_field.dart';
import '../widgets/leave_guard.dart';
import '../widgets/modern_button.dart';
import '../widgets/page_scroll.dart' show bringIntoView;
import '../widgets/settle_touches.dart';
import '../widgets/time_wheel.dart' show roundedTime;
import '../widgets/when_field.dart';
import 'confirm_delete.dart';
import 'custom_symptom_sheet.dart';
import 'record_filter.dart' show FilterField;
import 'severity_picker.dart';

/// Logs one or more new symptoms, or edits the saved one with [entryId].
///
/// Symptoms that are logged together share the time and the note, and each has a
/// severity of its own. They are saved as one entry each with the same time.
class EditLogScreen extends StatefulWidget {
  final String? entryId;

  /// Selected when the form opens, for a shortcut that names a symptom.
  final String? initialSymptom;

  final DateTime Function() readClock;

  const EditLogScreen({
    super.key,
    this.entryId,
    this.initialSymptom,
    this.readClock = DateTime.now,
  });

  @override
  State<EditLogScreen> createState() => _EditLogScreenState();
}

class _EditLogScreenState extends State<EditLogScreen> with OpenWorkPage {
  /// Stands for the symptom of an older entry that is only a note.
  static const String _noSymptom = '';

  /// With one tile in a row, a longer list hides the rest of the form.
  static const int _usualTiles = 6;

  /// The last new entry that got another time than now, and when it was saved.
  /// Someone who logs a morning later in the day often logs several things of it.
  static ({String id, DateTime savedAt})? _lastOfOtherTime;
  static const Duration _sameSitting = Duration(minutes: 30);

  final _singleton = Singleton();
  final _note = TextEditingController();
  final _noteFocus = FocusNode();
  final _symptomKey = GlobalKey();
  final _severityKey = GlobalKey();
  final _whenKey = GlobalKey();
  final Map<String, GlobalKey> _panelKeys = {};

  /// The entry as it was when the form opened. A part that the person does
  /// not change is saved back exactly as it was stored.
  SavedSymptom? _original;

  /// What saving would have stored right after the form opened.
  late final List<String> _savedFields;

  /// The chosen symptoms in the order of the taps, so that a new one never moves
  /// the ones above it. An edited entry has exactly one.
  final Map<String, SymptomRating> _chosen = {};

  /// The ids of the new entries. A second try after an error uses them again.
  final Map<String, String> _ids = {};

  /// The symptom whose levels are open.
  String? _open;

  /// Shows only the chosen symptoms, so that the severity follows at once. The
  /// other ones are a tap away.
  late bool _isFolded;

  /// Shows every symptom when large text would leave some out.
  bool _showsAll = false;

  /// Whether the severity was on the screen, so that nobody saves "Not rated"
  /// without having seen it.
  bool _severityWasSeen = false;

  /// Counts how often the page moved by itself. See [SettleTouches].
  int _moves = 0;

  /// Null means now for a new entry, and unchanged for a saved one.
  DateTime? _chosenTime;
  bool _isSaving = false;
  String? _symptomError;
  bool _showsWordsError = false;

  late final AppLifecycleListener _lifecycle;

  /// True while the entry in this form is also kept in [SymptomDraftStore].
  bool _isDraftKept = false;

  /// Characters allowed in the note.
  late final int _noteLimit;

  /// What the form showed when it opened, to tell whether something changed.
  late final String _openedAnswers;
  late final String _openedNote;

  bool get _isEditing => _original != null;

  String get _answers => [
    for (final MapEntry(key: symptom, value: rating) in _chosen.entries)
      '$symptom\n${rating.severity.stored}',
  ].join('\n');

  bool get _isChanged =>
      _answers != _openedAnswers ||
      _note.text != _openedNote ||
      _chosenTime != null;

  /// Only an older entry can be a note alone.
  bool get _hasSymptom =>
      _chosen.isNotEmpty &&
      (!_chosen.containsKey(_noSymptom) || _note.text.trim().isNotEmpty);

  /// Where the wheel for another time starts.
  DateTime _startOfOtherTime() {
    if (_original?.at case final at?) return at;
    final now = widget.readClock();
    final last = _lastOfOtherTime;
    final isRecent =
        last != null && now.difference(last.savedAt) <= _sameSitting;
    return (isRecent ? _singleton.findSymptom(last.id)?.at : null) ??
        roundedTime(now);
  }

  bool get _hasValidTime =>
      _chosenTime == null || MomentPicker.isValid(_chosenTime!);

  /// Whether a tap on the main button would save the entry.
  bool get _isComplete =>
      _hasSymptom &&
      _hasValidTime &&
      _chosen.values.every((rating) => rating.isValid);

  @override
  void initState() {
    super.initState();
    final id = widget.entryId;
    final original = _original = id == null ? null : _singleton.findSymptom(id);
    if (original != null) {
      final parts = splitSymptom(original.text);
      _chosen[parts.symptom ?? _noSymptom] = SymptomRating(original.severity);
      _note.text = parts.note;
    } else if (widget.initialSymptom case final symptom?) {
      _chosen[symptom] = SymptomRating();
    }
    _open = _firstUnrated;
    _savedFields = original == null
        ? const []
        : [
            original.storedTime,
            _textFor(_chosen.keys.single),
            original.storedSeverity,
          ];
    // An imported note can be longer, and it must stay editable.
    _noteLimit = math.max(260, _note.text.length);
    _openedAnswers = _answers;
    _openedNote = _note.text;
    _isFolded = _chosen.isNotEmpty;
    _lifecycle = AppLifecycleListener(onHide: _keepDraft, onShow: _dropDraft);
    if (!_isEditing) unawaited(_offerDraft());
    // The message about the last entry would lie over the controls of this one.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) hideAppMessage(ScaffoldMessenger.of(context));
    });
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    for (final rating in _chosen.values) {
      rating.dispose();
    }
    _note.dispose();
    _noteFocus.dispose();
    super.dispose();
  }

  String? get _firstUnrated => [
    for (final MapEntry(key: symptom, value: rating) in _chosen.entries)
      if (rating.severity is NotRated) symptom,
  ].firstOrNull;

  String _textFor(String symptom) =>
      composeSymptom(symptom == _noSymptom ? null : symptom, _note.text);

  static String _titleOf(String symptom) =>
      symptom == _noSymptom ? otherNotes : symptom;

  // The unfinished entry.

  /// The system can close the app in the background, and the entry with it.
  void _keepDraft() {
    if (_isEditing || !_isChanged || _isSaving) return;
    _isDraftKept = true;
    unawaited(
      SymptomDraftStore.shared.keep(
        SymptomDraft(
          at: _chosenTime ?? DateTime.now(),
          symptoms: {
            for (final MapEntry(key: symptom, value: rating) in _chosen.entries)
              symptom: rating.severity.stored,
          },
          note: _note.text,
        ),
      ),
    );
  }

  void _dropDraft() {
    if (!_isDraftKept) return;
    _isDraftKept = false;
    unawaited(SymptomDraftStore.shared.clear());
  }

  /// Asks once about an entry that was open when the system closed the app.
  Future<void> _offerDraft() async {
    final draft = await SymptomDraftStore.shared.read();
    if (draft == null || !mounted || _isChanged) return;
    final now = DateTime.now();
    final severities = {
      for (final MapEntry(key: symptom, value: stored)
          in draft.symptoms.entries)
        symptom: Severity.read(stored),
    };
    final note = draft.note.trim();
    final continues = await showChoiceDialog<bool>(
      context,
      title: 'Continue your unfinished entry?',
      message: [
        for (final MapEntry(key: symptom, value: severity)
            in severities.entries)
          '$symptom, ${severity.phrase}',
        if (note.isNotEmpty) note,
        'From ${shortDayLabel(draft.at, now)}, ${clockTime(context, draft.at)}',
      ].join('\n'),
      primary: const DialogChoice('Continue entry', true),
      others: const [DialogChoice('Start a new entry', false)],
      cancelLabel: null,
    );
    if (continues == null) return;
    await SymptomDraftStore.shared.clear();
    if (!continues || !mounted) return;
    setState(() {
      _chosen.clear();
      for (final MapEntry(key: symptom, value: severity)
          in severities.entries) {
        _chosen[symptom] = SymptomRating(severity);
      }
      _isFolded = _chosen.isNotEmpty;
      _open = _firstUnrated;
      _note.text = draft.note;
      _chosenTime = draft.at.isAfter(now) ? now : draft.at;
    });
  }

  // Choosing symptoms.

  void _toggle(String symptom) {
    HapticUtils.selectionClick();
    setState(() {
      _symptomError = null;
      if (_isEditing) {
        final rating = _chosen.values.single;
        _chosen
          ..clear()
          ..[symptom] = rating;
        if (_open != null) _open = symptom;
        return;
      }
      final removed = _chosen.remove(symptom)?..dispose();
      if (removed == null) {
        _chosen[symptom] = SymptomRating();
        _open ??= symptom;
      } else if (_open == symptom) {
        _open = _firstUnrated;
      }
      if (_chosen.isEmpty) _isFolded = false;
    });
  }

  Future<void> _addCustom() async {
    HapticUtils.lightImpact();
    final name = await showCustomSymptomSheet(context);
    if (!mounted || name == null || _chosen.containsKey(name)) return;
    _toggle(name);
  }

  /// The choices to show. The symptom of a saved entry stays visible after
  /// its name was removed.
  List<String> get _choices {
    final known = [...commonSymptoms, ...CustomSymptomStore.shared.names];
    return [
      ...known,
      for (final symptom in _chosen.keys)
        if (symptom != _noSymptom && !known.contains(symptom)) symptom,
    ];
  }

  /// The choices that this person logs most often, and the chosen ones.
  List<String> _usualOf(List<String> choices) {
    final counts = <String, int>{};
    for (final entry in _singleton.readSymptoms()) {
      counts.update(entry.countedAs, (count) => count + 1, ifAbsent: () => 1);
    }
    int countOf(String symptom) => counts[symptom] ?? 0;
    final ranked = [...choices.indexed]
      ..sort((a, b) {
        final byCount = countOf(b.$2).compareTo(countOf(a.$2));
        return byCount != 0 ? byCount : a.$1.compareTo(b.$1);
      });
    final usual = {
      for (final (_, symptom) in ranked.take(_usualTiles)) symptom,
    };
    return [
      for (final symptom in choices)
        if (usual.contains(symptom) || _chosen.containsKey(symptom)) symptom,
    ];
  }

  // Severity.

  void _setOpen(String? symptom) {
    _chosen[_open]?.settle();
    _open = symptom;
    _showsWordsError = false;
    if (symptom == null) return;
    _moves += 1;
    bringIntoView(() => _panelKeys[symptom]!.currentContext);
  }

  void _chooseLevel(String symptom, SeverityLevel level) => setState(() {
    _chosen[symptom]!.useLevel(level);
    _moves += 1;
    _setOpen(_firstUnrated);
  });

  /// Notices that the severity is in view.
  bool _checkSeverity() {
    final box = _severityWasSeen
        ? null
        : _severityKey.currentContext?.findRenderObject();
    if (box is RenderBox && box.hasSize) {
      // The heading and one row fit above the docked button.
      final visible = MediaQuery.sizeOf(context).height - 200;
      _severityWasSeen = box.localToGlobal(Offset.zero).dy < visible;
    }
    return false;
  }

  // Saving.

  void _fail(GlobalKey part, [VoidCallback? change]) {
    HapticUtils.error();
    setState(() => change?.call());
    bringIntoView(() => part.currentContext);
  }

  /// With [showsSeverity] the first try shows the severity when nobody has seen it
  /// yet.
  Future<void> _save({bool showsSeverity = true}) async {
    if (_isSaving) return;
    if (!_hasSymptom) {
      return _fail(
        _symptomKey,
        () => _symptomError = 'Choose a symptom or add your own.',
      );
    }
    final unclear = _chosen.keys
        .where((symptom) => !_chosen[symptom]!.isValid)
        .firstOrNull;
    if (unclear != null) {
      return _fail(_panelKeys[unclear]!, () {
        _open = unclear;
        _showsWordsError = true;
      });
    }
    if (!_hasValidTime) return _fail(_whenKey);
    _checkSeverity();
    if (showsSeverity && !_severityWasSeen && _firstUnrated != null) {
      _severityWasSeen = true;
      HapticUtils.lightImpact();
      setState(() => _moves += 1);
      return bringIntoView(() => _severityKey.currentContext);
    }
    FocusScope.of(context).unfocus();
    return _isEditing ? _saveChanges() : _saveNew();
  }

  Future<void> _saveNew() async {
    final at = _chosenTime ?? DateTime.now();
    final entries = {
      for (final MapEntry(key: symptom, value: rating) in _chosen.entries)
        _ids.putIfAbsent(symptom, const Uuid().v4): SymptomRow.of(
          time: formatLogTimestamp(at),
          symptom: _textFor(symptom),
          severity: rating.severity.stored,
        ),
    };
    if (!await _store(entries)) return;
    if (_chosenTime != null) {
      _lastOfOtherTime = (id: entries.keys.first, savedAt: widget.readClock());
    }
    final now = DateTime.now();
    final what = _chosen.length == 1
        ? _titleOf(_chosen.keys.single)
        : '${_chosen.length} symptoms';
    _close(
      DateUtils.isSameDay(at, now)
          ? '$what saved'
          : '$what logged for ${weekdayNames[at.weekday - 1]}, '
                '${calendarDay(at, now)}',
      (messenger) => _undoNew(messenger, entries),
      saved: entries,
    );
  }

  Future<void> _saveChanges() async {
    final original = _original!;
    final MapEntry(key: symptom, value: rating) = _chosen.entries.single;
    final edited = SymptomRow.of(
      time: _chosenTime == null
          ? original.storedTime
          : formatLogTimestamp(_chosenTime!),
      symptom: _textFor(symptom),
      severity: rating.severity == original.severity
          ? original.storedSeverity
          : rating.severity.stored,
    );
    final current = _singleton.findSymptom(original.id);
    if (current == null) {
      final again = await showChoiceDialog<bool>(
        context,
        title: 'This entry was deleted on another device',
        message: 'You can save it as a new entry.',
        primary: const DialogChoice('Save as a new entry', true),
      );
      if (again != true || !mounted) return;
      final id = _ids.putIfAbsent(symptom, const Uuid().v4);
      if (!await _store({id: edited})) return;
      return _close(
        '${_titleOf(symptom)} saved',
        (messenger) => _undoNew(messenger, {id: edited}),
        saved: {id: edited},
      );
    }

    final together = _loggedTogether(original);
    var includesOthers = false;
    if (together.isNotEmpty) {
      final count = together.length + 1;
      final all = count == 2 ? 'both' : 'all $count';
      final name = _titleOf(symptom);
      final answer = await showChoiceDialog<bool>(
        context,
        title: 'Change $all symptoms?',
        message:
            'You recorded ${joinWords([symptomInSentence(name), for (final entry in together) symptomInSentence(entry.title)])} in the same entry.',
        primary: DialogChoice('Change $all', true),
        others: [DialogChoice('Only $name', false)],
        cancelLabel: 'Keep editing',
      );
      if (answer == null || !mounted) return;
      includesOthers = answer;
    }
    final before = {
      original.id: _rowOf(current),
      if (includesOthers)
        for (final entry in together) entry.id: _rowOf(entry),
    };
    final after = {
      original.id: SymptomRow(
        keepOtherChanges(
          edited,
          opened: _savedFields,
          current: before[original.id]!,
        ),
      ),
      if (includesOthers)
        for (final entry in together)
          entry.id: SymptomRow.of(
            time: _chosenTime == null ? entry.storedTime : edited.time,
            symptom: _hasNewNote && entry.note == original.note
                ? composeSymptom(entry.symptom, _note.text)
                : entry.text,
            severity: entry.storedSeverity,
          ),
    };
    if (!await _store(after)) return;
    _close(
      'Changes saved',
      (messenger) => _undoChange(messenger, before, after),
      saved: after,
    );
  }

  bool get _hasNewNote => _note.text.trim() != _openedNote.trim();

  /// The other entries that a new time or a new note can also be meant for.
  List<SavedSymptom> _loggedTogether(SavedSymptom original) {
    // The text of an entry without a symptom is its own, and nobody shares it.
    final hasNewNote = _hasNewNote && original.symptom != null;
    if (original.at == null || _chosenTime == null && !hasNewNote) return [];
    final moment = groupByTime(_singleton.readSymptoms())
        .where((moment) => moment.at == original.at)
        .expand((moment) => moment.entries);
    return [
      for (final entry in moment)
        if (entry.id != original.id &&
            (_chosenTime != null || entry.note == original.note))
          entry,
    ];
  }

  static SymptomRow _rowOf(SavedSymptom entry) => SymptomRow.of(
    time: entry.storedTime,
    symptom: entry.text,
    severity: entry.storedSeverity,
  );

  Future<bool> _store(Map<String, SymptomRow> entries) async {
    setState(() => _isSaving = true);
    final isSaved = await _singleton.saveLogs(entries);
    if (!mounted) return false;
    setState(() => _isSaving = false);
    if (isSaved) {
      HapticUtils.success();
      return true;
    }
    HapticUtils.error();
    showAppMessage(context, "Couldn't save your entry. Try again.");
    return false;
  }

  /// Whether no entry of [saved] was changed or deleted since. An undo would
  /// otherwise take that later change back as well.
  static bool _isUntouched(Map<String, SymptomRow> saved) =>
      saved.entries.every((row) {
        final entry = Singleton().findSymptom(row.key);
        return entry != null && listEquals(_rowOf(entry), row.value);
      });

  /// Leaves the form with [message], which offers [undo] for as long as the
  /// entries in [saved] stay as they are. The next page gets true, because there
  /// is something new to show.
  void _close(
    String message,
    Future<void> Function(ScaffoldMessengerState messenger) undo, {
    Map<String, SymptomRow> saved = const {},
  }) {
    final messenger = ScaffoldMessenger.of(context);
    showAppMessageOn(
      messenger,
      message,
      onUndo: () => undo(messenger),
      records: _singleton,
      canUndo: () => _isUntouched(saved),
    );
    final navigator = Navigator.of(context);
    if (navigator.canPop()) navigator.pop(true);
  }

  static Future<void> _undoNew(
    ScaffoldMessengerState messenger,
    Map<String, SymptomRow> saved,
  ) async {
    if (_isUntouched(saved) &&
        await Singleton().deleteLogs(saved.keys.toSet())) {
      HapticUtils.mediumImpact();
      return;
    }
    HapticUtils.error();
    showAppMessageOn(
      messenger,
      "Couldn't undo. You can delete the entry in Symptom history.",
    );
  }

  /// Puts the entries back as they were [before], unless one of them was changed
  /// or deleted since.
  static Future<void> _undoChange(
    ScaffoldMessengerState messenger,
    Map<String, SymptomRow> before,
    Map<String, SymptomRow> after,
  ) async {
    if (_isUntouched(after) && await Singleton().saveLogs(before)) {
      HapticUtils.mediumImpact();
      return;
    }
    HapticUtils.error();
    showAppMessageOn(
      messenger,
      "Couldn't undo. You can edit the entry in Symptom history.",
    );
  }

  // Deleting.

  Future<void> _delete() async {
    HapticUtils.lightImpact();
    // The entry as it is stored now. Another device can have changed it since
    // the form opened.
    final entry = _singleton.findSymptom(widget.entryId!) ?? _original!;
    final others = groupByTime(_singleton.readSymptoms())
        .where((moment) => moment.at != null && moment.at == entry.at)
        .expand((moment) => moment.entries)
        .where((other) => other.id != entry.id)
        .map((other) => other.title)
        .toList();
    final confirmed = await confirmDelete(
      context,
      title: 'Delete this entry?',
      message: others.isEmpty
          ? 'This entry will be removed from your history.'
          : 'Only ${entry.title} will be removed. ${joinWords(others)} will '
                'stay in your history.',
      keepLabel: 'Keep entry',
    );
    if (!confirmed || !mounted) return;
    final deleted = await _singleton.deleteLogById(entry.id);
    if (!mounted) return;
    if (!deleted) {
      HapticUtils.error();
      showAppMessage(context, "Couldn't delete the entry. Try again.");
      return;
    }
    HapticUtils.mediumImpact();
    _close('Entry deleted', (messenger) => _putBack(messenger, entry));
  }

  /// Saves a deleted entry again. It is a new record, because the account keeps
  /// the old one as deleted.
  static Future<void> _putBack(
    ScaffoldMessengerState messenger,
    SavedSymptom entry,
  ) async {
    final id = await Singleton().saveLog(
      entry.storedTime,
      entry.text,
      entry.storedSeverity,
    );
    if (id != null) {
      HapticUtils.mediumImpact();
      return;
    }
    HapticUtils.error();
    showAppMessageOn(messenger, "Couldn't restore the entry.");
  }

  // The page.

  String get _saveLabel => _isEditing
      ? 'Save changes'
      : _chosen.length < 2
      ? 'Save symptom'
      : 'Save ${_chosen.length} symptoms';

  @override
  Widget build(BuildContext context) {
    return LeaveGuard(
      changes: _note,
      isChanged: () => _isChanged,
      isSaving: _isSaving,
      title: _isEditing ? 'Save your changes?' : 'Save this entry?',
      message: _isEditing
          ? 'If you leave now, your changes will be lost.'
          : 'If you leave now, this entry will be lost.',
      saveLabel: _saveLabel,
      canSave: () => _isComplete,
      onSave: () => _save(showsSeverity: false),
      discardLabel: _isEditing ? 'Discard changes' : 'Discard entry',
      child: AppPage(
        title: _isEditing ? 'Edit symptom' : 'Log symptoms',
        dock: ModernButton(
          text: _saveLabel,
          icon: AppIcons.check,
          isLoading: _isSaving,
          onPressed: _save,
        ),
        body: NotificationListener<ScrollMetricsNotification>(
          onNotification: (_) => _checkSeverity(),
          child: NotificationListener<ScrollUpdateNotification>(
            onNotification: (_) => _checkSeverity(),
            child: _buildForm(context),
          ),
        ),
      ),
    );
  }

  Widget _buildForm(BuildContext context) => SettleTouches(
    trigger: _moves,
    child: PageScroll(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildSymptoms(),
          if (_chosen.isNotEmpty) ...[
            const SizedBox(height: AppSpace.s6),
            _buildSeverities(),
          ],
          const SizedBox(height: AppSpace.s6),
          LabeledField(
            key: _whenKey,
            label: 'Date and time',
            isGroup: true,
            child: WhenField(
              suggestion: _original == null
                  ? WhenField.now
                  : _storedTimeLabel(context),
              value: _chosenTime,
              startAt: _startOfOtherTime,
              onChanged: (time) => setState(() => _chosenTime = time),
            ),
          ),
          const SizedBox(height: AppSpace.s6),
          _buildNote(context),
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
    ),
  );

  String _storedTimeLabel(BuildContext context) {
    final at = _original!.at;
    return at == null
        ? 'Date unknown'
        : '${shortDayLabel(at, DateTime.now())}, ${clockTime(context, at)}';
  }

  Widget _buildSymptoms() {
    if (_isEditing && _isFolded) {
      return FilterField(
        label: 'Symptom',
        value: _titleOf(_chosen.keys.single),
        onTap: () => setState(() => _isFolded = false),
      );
    }
    final error = _symptomError;
    return LabeledField(
      key: _symptomKey,
      label: _isEditing ? 'Symptom' : 'Which symptoms did you experience?',
      // With large text it would push the symptoms down.
      help: _isEditing || _isFolded || usesLargeText(context)
          ? null
          : 'Select one or more symptoms.',
      isGroup: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_isFolded)
            _symptomGrid(_chosen.keys, [
              ChoiceTile(
                label: 'Add another',
                semanticLabel: 'Add another symptom',
                exclusive: null,
                onTap: () {
                  HapticUtils.lightImpact();
                  setState(() => _isFolded = false);
                },
              ),
            ])
          else
            LayoutBuilder(builder: _buildAllSymptoms),
          if (error != null) FieldError(error),
        ],
      ),
    );
  }

  Widget _buildAllSymptoms(BuildContext context, BoxConstraints box) {
    final all = _choices;
    final columns = ChoiceGrid.columnsIn(
      context,
      box.maxWidth,
      columns: _columns,
      minCellWidth: _minTileWidth,
    );
    final shown = columns > 1 || _showsAll ? all : _usualOf(all);
    return _symptomGrid(shown, [
      if (shown.length < all.length)
        ChoiceTile(
          label: 'More',
          semanticLabel: 'More symptoms',
          exclusive: null,
          onTap: () {
            HapticUtils.lightImpact();
            setState(() {
              _showsAll = true;
              _moves += 1;
            });
          },
        ),
      // The names that a person added can also be removed there.
      ChoiceTile(
        label: 'Add your own',
        semanticLabel: 'Add your own symptom, or remove one that you added',
        exclusive: null,
        onTap: _addCustom,
      ),
    ]);
  }

  static const int _columns = 3;
  static const double _minTileWidth = 100;

  Widget _symptomGrid(Iterable<String> symptoms, List<Widget> actions) =>
      ChoiceGrid(
        columns: _columns,
        minCellWidth: _minTileWidth,
        widensLast: true,
        children: [
          for (final symptom in symptoms)
            ChoiceTile(
              label: symptom,
              selected: _chosen.containsKey(symptom),
              exclusive: _isEditing,
              onTap: () => _toggle(symptom),
            ),
          ...actions,
        ],
      );

  /// "How severe" does not fit a symptom that is no trouble by name.
  static String? _questionFor(String symptom) => switch (symptom) {
    'Balance' => 'How severe were your balance problems?',
    'Sleep' => 'How much trouble did you have with sleep?',
    'Mood' => 'How much did your mood affect you?',
    _ => null,
  };

  Widget _buildSeverities() {
    final hasSeveral = _chosen.length > 1;
    return LabeledField(
      key: _severityKey,
      label: hasSeveral
          ? 'How severe were your symptoms?'
          : _questionFor(_chosen.keys.single) ?? 'How severe was it?',
      // With large text it would push the levels off the screen.
      help: usesLargeText(context)
          ? null
          : hasSeveral
          ? 'You can rate each symptom or leave it unrated.'
          : 'You can also leave it unrated.',
      isGroup: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (index, MapEntry(key: symptom, value: rating))
              in _chosen.entries.indexed) ...[
            if (index > 0) const SizedBox(height: AppSpace.s2),
            SeverityPanel(
              key: _panelKeys.putIfAbsent(symptom, GlobalKey.new),
              title: _titleOf(symptom),
              rating: rating,
              isOpen: _open == symptom,
              question: hasSeveral ? _questionFor(symptom) : null,
              error: _showsWordsError && !rating.isValid
                  ? 'Describe it in words, for example "worse than usual".'
                  : null,
              onToggle: () {
                HapticUtils.selectionClick();
                setState(() => _setOpen(_open == symptom ? null : symptom));
              },
              onLevel: (level) => _chooseLevel(symptom, level),
              onOwnWords: () => setState(rating.useOwnWords),
              onRemove: () {
                HapticUtils.selectionClick();
                setState(() {
                  rating.remove();
                  _moves += 1;
                });
              },
              onWordsChanged: (words) => setState(() {
                rating.severity = Severity.read(words);
                _showsWordsError = false;
              }),
              onWordsDone: () => setState(() {
                if (rating.isValid && rating.severity is! NotRated) {
                  _setOpen(_firstUnrated);
                }
              }),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildNote(BuildContext context) => LabeledField(
    label: 'Notes (optional)',
    child: TextField(
      controller: _note,
      focusNode: _noteFocus,
      textCapitalization: TextCapitalization.sentences,
      minLines: 1,
      maxLines: 5,
      style: Theme.of(context).textTheme.bodyLarge,
      inputFormatters: [LengthLimitingTextInputFormatter(_noteLimit)],
      onChanged: (_) {
        if (_symptomError != null && _hasSymptom) {
          setState(() => _symptomError = null);
        }
      },
      decoration: InputDecoration(
        // The label says enough, and with large text the hint would fill the
        // screen.
        hintText: usesLargeText(context)
            ? null
            : "Anything else you'd like to note?",
        hintMaxLines: 5,
      ),
    ),
  );
}
