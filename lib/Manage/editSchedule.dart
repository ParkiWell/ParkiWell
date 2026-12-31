import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import '../services/dose_changes.dart' show isSameMedicationName;
import '../services/medication_schedule.dart' show NewTimesStart;
import '../services/open_work.dart';
import '../services/record_rows.dart' show MedicationRow;
import '../settings/reminder_state.dart';
import '../settings/reminders_page.dart';
import '../settings/settings_widgets.dart' show openSettingsPage;
import '../singleton.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../utils/date_words.dart';
import '../utils/words.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_feedback.dart';
import '../widgets/app_page.dart';
import '../widgets/choice_row.dart';
import '../widgets/choice_tile.dart';
import '../widgets/date_time_controls.dart';
import '../widgets/labeled_field.dart';
import '../widgets/leave_guard.dart';
import '../widgets/liquid_glass.dart' show SectionHeading;
import '../widgets/modern_button.dart';
import '../widgets/settle_touches.dart';
import 'medication_day.dart';
import 'medication_detail_screen.dart';
import 'medication_name.dart';
import 'schedule.dart';
import '../widgets/smooth_size.dart';

const Set<int> _everyDay = {1, 2, 3, 4, 5, 6, 7};

/// How a medication is planned. [onceADay] and [setTimes] have days, and only
/// [setTimes] has times.
enum _Kind {
  setTimes('At set times'),
  onceADay('Once a day, at any time'),
  asNeeded('As needed');

  const _Kind(this.label);

  final String label;
}

const List<({String label, TimeOfDay time})> _presets = [
  (label: 'Morning', time: TimeOfDay(hour: 8, minute: 0)),
  (label: 'Noon', time: TimeOfDay(hour: 12, minute: 0)),
  (label: 'Evening', time: TimeOfDay(hour: 18, minute: 0)),
  (label: 'Bedtime', time: TimeOfDay(hour: 21, minute: 0)),
];

/// Adds a medication, or edits the saved one with [scheduleId].
///
/// Adding ends on the list of medications, where the new one is in view and the
/// next one can be added.
class EditScheduleScreen extends StatefulWidget {
  final String? scheduleId;

  /// True when the list of medications opened the form. It then gets the id of
  /// the new one back, and the form opens no second list.
  final bool isAboveList;

  const EditScheduleScreen({
    super.key,
    this.scheduleId,
    this.isAboveList = false,
  });

  @override
  State<EditScheduleScreen> createState() => _EditScheduleScreenState();
}

class _EditScheduleScreenState extends State<EditScheduleScreen>
    with OpenWorkPage {
  final _singleton = Singleton();
  final _name = TextEditingController();
  final _details = TextEditingController();
  final _nameFocus = FocusNode();
  final _nameKey = GlobalKey();
  final _daysKey = GlobalKey();
  final _timesKey = GlobalKey();

  /// The id of a new medication. A second try after an error uses it again.
  final String _newId = const Uuid().v4();

  _Kind _kind = _Kind.setTimes;
  Set<int> _days = {..._everyDay};
  bool _choosesDays = false;

  /// The days of the last choice, so that a look at "Every day" keeps them.
  Set<int> _specificDays = {};
  Set<TimeOfDay> _times = {};

  /// What saving would have stored right after the form opened.
  List<String>? _savedFields;

  /// Free text from an earlier version that names no weekday. It is saved
  /// back unchanged until the person chooses days.
  String? _unreadDays;
  bool _isSaving = false;
  String? _nameError;
  String? _daysError;
  String? _timesError;

  /// What the form showed when it opened, to tell whether something changed.
  late final (String, String, _Kind, Set<int>, Set<TimeOfDay>) _opened;

  bool get _isEditing => widget.scheduleId != null;
  bool get _isChanged {
    final (name, details, kind, days, times) = _opened;
    return _name.text != name ||
        _details.text != details ||
        _kind != kind ||
        !setEquals(_days, days) ||
        !setEquals(_times, times);
  }

  bool get _hasTimes => _kind != _Kind.setTimes || _times.isNotEmpty;
  bool get _hasDays =>
      _kind == _Kind.asNeeded || _days.isNotEmpty || _unreadDays != null;

  @override
  void initState() {
    super.initState();
    _load();
    _opened = (_name.text, _details.text, _kind, {..._days}, {..._times});
  }

  void _load() {
    final id = widget.scheduleId;
    final entry = id == null ? null : MedicationEntry.find(_singleton, id);
    if (entry == null) return;
    _name.text = entry.name;
    _details.text = entry.details;
    _times = entry.times.toSet();
    if (entry.isAsNeeded) {
      // The days of "Every day" wait for a change to another kind.
      _kind = _Kind.asNeeded;
    } else {
      _kind = _times.isEmpty ? _Kind.onceADay : _Kind.setTimes;
      _days = {...entry.weekdays};
      _choosesDays = _days.length < 7;
      if (_choosesDays) _specificDays = {..._days};
      if (_days.isEmpty && entry.daysText.isNotEmpty) {
        _unreadDays = entry.daysText;
      }
    }
    _savedFields = _fields;
  }

  /// The name, the instructions, the days, and the dose times as they are
  /// stored.
  List<String> get _fields => [
    _name.text.trim(),
    _details.text.trim(),
    _kind == _Kind.asNeeded
        ? MedicationRow.asNeeded
        : _unreadDays ?? storedDays(_days),
    _kind == _Kind.setTimes ? storedTimes(_times) : '',
  ];

  @override
  void dispose() {
    _name.dispose();
    _details.dispose();
    _nameFocus.dispose();
    super.dispose();
  }

  void _setDays(Set<int> days) {
    HapticUtils.selectionClick();
    setState(() {
      _days = days;
      _daysError = null;
      _unreadDays = null;
    });
  }

  void _setKind(_Kind kind) {
    if (kind == _kind) return;
    HapticUtils.selectionClick();
    setState(() {
      _kind = kind;
      _timesError = null;
      _daysError = null;
    });
  }

  void _setTimes(Set<TimeOfDay> times) => setState(() {
    _times = times;
    _timesError = null;
  });

  void _toggleTime(TimeOfDay time) {
    HapticUtils.selectionClick();
    _setTimes(
      _times.contains(time) ? ({..._times}..remove(time)) : {..._times, time},
    );
  }

  /// The full hour after the last chosen time, or after now without one.
  TimeOfDay get _nextTime {
    final after = _times.isEmpty ? TimeOfDay.now() : _sortedTimes.last;
    return TimeOfDay(hour: (after.hour + 1) % 24, minute: 0);
  }

  /// Adds a time, or replaces [old] with another one.
  Future<void> _chooseTime([TimeOfDay? old]) async {
    HapticUtils.selectionClick();
    final picked = await showParkiWellTimePicker(
      context: context,
      initialTime: old ?? _nextTime,
      title: old == null ? 'Add a time' : 'Change the time',
      confirmLabel: old == null ? 'Add time' : 'Set time',
    );
    if (picked == null || !mounted) return;
    _setTimes({..._times.where((time) => time != old), picked});
  }

  void _chooseDays(bool specific) {
    if (specific == _choosesDays) return;
    if (_choosesDays) _specificDays = _days;
    _setDays({...(specific ? _specificDays : _everyDay)});
    setState(() => _choosesDays = specific);
  }

  /// Scrolls [key] to the upper third of the page, clear of the top bar.
  void _reveal(GlobalKey key) {
    final target = key.currentContext;
    if (target == null) return;
    Scrollable.ensureVisible(
      target,
      alignment: 0.3,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 240),
      curve: Curves.easeOut,
    );
  }

  Future<void> _save() async {
    if (_isSaving) return;
    final nameMissing = _name.text.trim().isEmpty;
    if (nameMissing || !_hasTimes || !_hasDays) {
      HapticUtils.error();
      setState(() {
        _nameError = nameMissing ? 'Enter the medication name.' : null;
        _timesError = _hasTimes
            ? null
            : 'Add at least one time, or choose another schedule.';
        _daysError = _hasDays ? null : 'Select at least one day.';
      });
      if (nameMissing) {
        _nameFocus.requestFocus();
        _reveal(_nameKey);
      } else {
        _reveal(_hasTimes ? _daysKey : _timesKey);
      }
      return;
    }

    FocusManager.instance.primaryFocus?.unfocus();
    var id = widget.scheduleId;
    var fields = _fields;
    if (id == null) {
      if (!await _mayAdd(fields.first) || !mounted) return;
    } else if (!_singleton.scheduleIDs.contains(id)) {
      if (!await _askToSaveAsNew() || !mounted) return;
      id = null;
    } else {
      final merged = await _withOtherChanges(id, fields);
      if (merged == null || !mounted) return;
      fields = merged;
    }
    final [name, details, days, times] = fields;
    var start = NewTimesStart.tomorrow;
    if (id != null &&
        _singleton.asksWhenTimesStart(
          id,
          days: days,
          doseTimes: times,
          opened: _savedFields,
        )) {
      final answer = await _askForStart();
      if (answer == null || !mounted) return;
      start = answer;
    }
    setState(() => _isSaving = true);
    final saved = id == null
        ? await _singleton.saveSchedule(
                name,
                details,
                days,
                doseTimes: times,
                id: _newId,
              ) !=
              null
        : await _singleton.updateScheduleEntryById(
            id,
            name,
            details,
            days,
            doseTimes: times,
            start: start,
            opened: _savedFields,
          );
    if (!mounted) return;
    setState(() => _isSaving = false);
    if (!saved) {
      HapticUtils.error();
      showAppMessage(context, "Couldn't save the medication. Try again.");
      return;
    }
    HapticUtils.success();
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    if (id != null) {
      showAppMessageOn(messenger, 'Changes saved');
      if (navigator.canPop()) navigator.pop();
      return;
    }
    final added = _rowOf(_newId);
    // The history would keep a dose that was recorded since, without its
    // medication.
    bool canUndo() =>
        added != null &&
        listEquals(_rowOf(_newId), added) &&
        Singleton().doses.of(_newId).isEmpty;
    showAppMessageOn(
      messenger,
      '$name added',
      onUndo: () => _undo(messenger, _newId, isPossible: canUndo()),
      records: _singleton,
      canUndo: canUndo,
    );
    if (widget.isAboveList) {
      navigator.pop(_newId);
    } else {
      unawaited(
        navigator.pushReplacement(
          MaterialPageRoute<void>(
            builder: (_) => ScheduleScreen(addedId: _newId),
          ),
        ),
      );
    }
  }

  /// Whether to add a medication named [name]. The person decides when there is
  /// one already, because one drug can be taken in two forms.
  Future<bool> _mayAdd(String name) async {
    final known = MedicationEntry.readAll(
      _singleton,
    ).where((entry) => isSameMedicationName(entry.name, name)).toList();
    if (known.isEmpty) return true;
    // One in use says more than one that was stopped.
    final entry = known.firstWhere(
      (entry) => !entry.isStopped,
      orElse: () => known.first,
    );
    final opens = await showChoiceDialog<bool>(
      context,
      title: 'You already have a medication named ${entry.name}',
      message: entry.isStopped
          ? "It's one of your inactive medications. You can open it and "
                'resume tracking.'
          : [
              if (entry.details.isNotEmpty) entry.details,
              describeSchedule(context, entry),
            ].join('\n'),
      primary: const DialogChoice('Open it', true),
      others: const [DialogChoice('Add anyway', false)],
      cancelLabel: 'Keep editing',
    );
    if (opens ?? false) {
      if (mounted) {
        unawaited(
          Navigator.of(context).pushReplacement(
            MaterialPageRoute<void>(
              builder: (_) => MedicationDetailScreen(scheduleId: entry.id),
            ),
          ),
        );
      }
      return false;
    }
    return opens != null;
  }

  Future<bool> _askToSaveAsNew() async =>
      await showChoiceDialog<bool>(
        context,
        title: 'This medication was deleted on another device',
        message:
            "You can save it as a new medication. The doses you've already "
            'recorded are still in your dose history.',
        primary: const DialogChoice('Save as a new medication', true),
        cancelLabel: 'Keep editing',
      ) ??
      false;

  /// [fields] after the person decided about each one that another device changed
  /// to something else meanwhile. Null keeps the form open.
  ///
  /// The store keeps the other changes of that device by itself.
  Future<List<String>?> _withOtherChanges(
    String id,
    List<String> fields,
  ) async {
    final opened = _savedFields!;
    final row = _singleton.schedule[_singleton.scheduleIDs.indexOf(id)];
    final current = [
      for (var i = 0; i < fields.length; i++) i < row.length ? row[i] : '',
    ];
    final both = [
      for (var i = 0; i < fields.length; i++)
        if (fields[i] != opened[i] &&
            current[i] != opened[i] &&
            fields[i] != current[i])
          i,
    ];
    if (both.isEmpty) return fields;
    final keepsMine = await showChoiceDialog<bool>(
      context,
      title: 'This medication was changed on another device',
      message: [
        for (final i in both)
          '${_fieldNames[i]}\n'
              'On the other device: ${_inWords(i, current[i])}\n'
              'On this device: ${_inWords(i, fields[i])}',
      ].join('\n\n'),
      primary: const DialogChoice('Keep my changes', true),
      others: const [DialogChoice('Use the other version', false)],
      cancelLabel: 'Keep editing',
    );
    return switch (keepsMine) {
      null => null,
      true => fields,
      false => [
        for (final (i, value) in fields.indexed)
          both.contains(i) ? current[i] : value,
      ],
    };
  }

  /// In the order of [_fields].
  static const List<String> _fieldNames = [
    'Name',
    'Dose and instructions',
    'Scheduled days',
    'Scheduled times',
  ];

  /// The stored [value] of the field [index], as the form shows it.
  String _inWords(int index, String value) {
    final entry = MedicationEntry('', switch (index) {
      2 => ['', '', value],
      3 => ['', '', '', value],
      _ => ['', value],
    });
    final words = switch (index) {
      2 => describeDays(entry.weekdays, daysText: entry.daysText),
      3 => joinWords([
        for (final time in entry.times) timeOfDayText(context, time),
      ]),
      _ => value,
    };
    return words.isEmpty ? 'None' : words;
  }

  /// Asks from when the new schedule applies. Null keeps the form open.
  Future<NewTimesStart?> _askForStart() => showChoiceDialog<NewTimesStart>(
    context,
    title: 'When should the new schedule start?',
    message:
        "You've already recorded a dose today. If you choose Tomorrow, your "
        'current schedule stays in place for the rest of today.\n\n'
        "If reminders are on, they'll follow the new schedule right away.",
    primary: const DialogChoice('Tomorrow', NewTimesStart.tomorrow),
    others: const [DialogChoice('Today', NewTimesStart.today)],
  );

  /// A copy of the stored fields of the medication [id].
  static List<String>? _rowOf(String id) {
    final store = Singleton();
    final index = store.scheduleIDs.indexOf(id);
    return index < 0 ? null : [...store.schedule[index]];
  }

  static Future<void> _undo(
    ScaffoldMessengerState messenger,
    String id, {
    required bool isPossible,
  }) async {
    if (isPossible && await Singleton().deleteScheduleEntryById(id)) {
      HapticUtils.mediumImpact();
      return;
    }
    HapticUtils.error();
    showAppMessageOn(
      messenger,
      "Couldn't undo. You can still delete it from Medications.",
    );
  }

  List<TimeOfDay> get _sortedTimes => _times.toList()..sort(compareTimes);

  @override
  Widget build(BuildContext context) {
    return LeaveGuard(
      changes: Listenable.merge([_name, _details]),
      isChanged: () => _isChanged,
      isSaving: _isSaving,
      title: _isEditing ? 'Save your changes?' : 'Save this medication?',
      message: _isEditing
          ? 'If you leave now, your changes will be lost.'
          : "If you leave now, this medication won't be saved.",
      saveLabel: _isEditing ? 'Save changes' : 'Save medication',
      canSave: () => _name.text.trim().isNotEmpty && _hasTimes && _hasDays,
      onSave: _save,
      discardLabel: _isEditing ? 'Discard changes' : 'Discard medication',
      child: AppPage(
        title: _isEditing ? 'Edit medication' : 'Add a medication',
        dock: ModernButton(
          text: _isEditing ? 'Save changes' : 'Save medication',
          icon: AppIcons.check,
          prefersOneLine: true,
          isLoading: _isSaving,
          onPressed: _save,
        ),
        body: _buildForm(context),
      ),
    );
  }

  Widget _buildForm(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return PageScroll(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LabeledField(
            label: 'Medication name',
            child: TextField(
              key: _nameKey,
              controller: _name,
              focusNode: _nameFocus,
              minLines: 1,
              // The whole name stays in view at every text size.
              maxLines: null,
              textInputAction: TextInputAction.done,
              textCapitalization: TextCapitalization.words,
              autocorrect: false,
              // The server keeps at most 200 characters of a medication name.
              // A longer one would block the queue of unsent changes.
              inputFormatters: [
                FilteringTextInputFormatter.singleLineFormatter,
                LengthLimitingTextInputFormatter(120),
              ],
              style: textTheme.bodyLarge,
              onChanged: (_) {
                if (_nameError != null) setState(() => _nameError = null);
              },
              decoration: InputDecoration(
                errorText: _nameError,
                errorMaxLines: 3,
              ),
            ),
          ),
          const SizedBox(height: AppSpace.tight),
          LabeledField(
            label: 'Dose and instructions (optional)',
            child: TextField(
              controller: _details,
              minLines: 1,
              maxLines: 4,
              textCapitalization: TextCapitalization.sentences,
              inputFormatters: [LengthLimitingTextInputFormatter(500)],
              style: textTheme.bodyLarge,
              decoration: InputDecoration(
                // With large text the example would fill the screen.
                hintText: usesLargeText(context)
                    ? null
                    : 'For example, 1 tablet with food',
                hintMaxLines: 3,
              ),
            ),
          ),
          const SizedBox(height: AppSpace.s6),
          LabeledField(
            label: 'Schedule',
            isGroup: true,
            child: _buildKinds(context),
          ),
          if (_kind == _Kind.setTimes) ...[
            const SizedBox(height: AppSpace.s6),
            LabeledField(
              key: _timesKey,
              label: 'Scheduled times',
              isGroup: true,
              // With large text the choices follow their heading at once.
              help: usesLargeText(context)
                  ? null
                  : 'Choose your usual times, or add your own.',
              child: _buildTimes(context),
            ),
          ],
          if (_kind != _Kind.asNeeded) ...[
            const SizedBox(height: AppSpace.s6),
            LabeledField(
              key: _daysKey,
              label: 'Scheduled days',
              isGroup: true,
              child: _buildDays(context),
            ),
          ],
          const SizedBox(height: AppSpace.section),
          _buildReview(context),
          const SizedBox(height: AppSpace.s4),
          GroupedSection(
            children: [
              GroupedRow(
                title: 'Reminder settings',
                subtitle: 'For all your medications',
                onTap: () {
                  HapticUtils.lightImpact();
                  openSettingsPage<void>(context, const RemindersPage());
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildKinds(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (index, kind) in _Kind.values.indexed) ...[
        if (index > 0) const SizedBox(height: AppSpace.s2),
        ChoiceRow(
          label: kind.label,
          selected: _kind == kind,
          onTap: () => _setKind(kind),
        ),
      ],
    ],
  );

  /// The medication as it will be saved.
  Widget _buildReview(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final days = _hasDays
        ? describeDays(_days, daysText: _unreadDays ?? '')
        : 'Select at least one day';
    final times = switch (_kind) {
      _Kind.setTimes when _times.isEmpty => 'None set',
      _Kind.setTimes => [
        for (final time in _sortedTimes) timeOfDayText(context, time),
      ].join(', '),
      _ => 'Any time',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeading(title: 'Review'),
        const SizedBox(height: AppSpace.s2),
        // The name and details follow the keyboard, so only the schedule is
        // announced as it changes.
        ListenableBuilder(
          listenable: Listenable.merge([_name, _details]),
          builder: (context, _) {
            final name = _name.text.trim();
            final details = _details.text.trim();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (name.isNotEmpty)
                  MedicationName(name, style: textTheme.titleMedium),
                if (details.isNotEmpty)
                  Text(details, style: textTheme.bodyLarge),
                if (name.isNotEmpty || details.isNotEmpty)
                  const SizedBox(height: AppSpace.s2),
              ],
            );
          },
        ),
        Semantics(
          liveRegion: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_kind == _Kind.asNeeded)
                const _ReviewLine('Schedule', 'As needed')
              else ...[
                _ReviewLine('Days', days),
                _ReviewLine('Times', times),
              ],
              RemindersBuilder(
                builder: (context, reminders) => _ReviewLine(
                  'Reminders',
                  _describeReminders(context, reminders),
                ),
              ),
            ],
          ),
        ),
        if (_kind == _Kind.asNeeded) ...[
          const SizedBox(height: AppSpace.s2),
          Text(
            'No set time. Record a dose whenever you take it.',
            style: textTheme.bodyMedium,
          ),
        ],
        if (_isEditing) ...[
          const SizedBox(height: AppSpace.s2),
          Text(
            "Changes apply to your schedule from now on. Doses you've already "
            'recorded stay the same.',
            style: textTheme.bodyMedium,
          ),
        ],
      ],
    );
  }

  String _describeReminders(BuildContext context, Reminders? reminders) =>
      switch (reminders?.state) {
        _ when _kind == _Kind.asNeeded => 'None',
        ReminderState.on when _kind == _Kind.onceADay =>
          'On, at ${timeOfDayText(context, reminders!.defaultTime)}',
        final state => state?.label ?? '',
      };

  Widget _buildTimes(BuildContext context) {
    final own = [
      for (final time in _sortedTimes)
        if (_presets.every((preset) => preset.time != time)) time,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ChoiceGrid(
          columns: 2,
          minCellWidth: 138,
          children: [
            for (final preset in _presets)
              ChoiceTile(
                label: preset.label,
                detail: timeOfDayText(context, preset.time),
                selected: _times.contains(preset.time),
                exclusive: false,
                onTap: () => _toggleTime(preset.time),
              ),
          ],
        ),
        // A row moves up when the one above it goes. A second tap must not
        // remove that one too.
        SettleTouches(
          trigger: own.length,
          child: Column(
            children: [
              for (final time in own)
                Padding(
                  padding: const EdgeInsets.only(top: ChoiceGrid.gap),
                  child: _TimeRow(
                    time: timeOfDayText(context, time),
                    onEdit: () => _chooseTime(time),
                    onRemove: () => _toggleTime(time),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: ChoiceGrid.gap),
        ModernButton(
          text: 'Add a time',
          icon: AppIcons.add,
          isOutlined: true,
          onPressed: _chooseTime,
        ),
        if (_timesError case final error?) FieldError(error),
      ],
    );
  }

  Widget _buildDays(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final choosesDays in [false, true]) ...[
          if (choosesDays) const SizedBox(height: AppSpace.s2),
          ChoiceRow(
            label: choosesDays ? 'Specific days' : 'Every day',
            selected: _choosesDays == choosesDays,
            onTap: () => _chooseDays(choosesDays),
          ),
        ],
        SmoothSize(
          duration: const Duration(milliseconds: 240),
          child: !_choosesDays
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.only(top: ChoiceGrid.gap),
                  child: Column(
                    children: [
                      ChoiceGrid(
                        columns: 2,
                        minCellWidth: 120,
                        children: [
                          for (final (label, days) in const [
                            ('Weekdays', {1, 2, 3, 4, 5}),
                            ('Weekends', {6, 7}),
                          ])
                            ChoiceTile(
                              label: label,
                              selected: setEquals(_days, days),
                              onTap: () => _setDays({...days}),
                            ),
                        ],
                      ),
                      const SizedBox(height: ChoiceGrid.gap),
                      ChoiceGrid(
                        columns: 4,
                        minCellWidth: 60,
                        children: [
                          for (var day = 1; day <= 7; day++)
                            ChoiceTile(
                              label: weekdayNames[day - 1].substring(0, 3),
                              semanticLabel: weekdayNames[day - 1],
                              selected: _days.contains(day),
                              exclusive: false,
                              onTap: () => _setDays(
                                _days.contains(day)
                                    ? ({..._days}..remove(day))
                                    : {..._days, day},
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
        ),
        if (_daysError != null) FieldError(_daysError!),
      ],
    );
  }
}

/// A time that is no preset. A tap changes it, and the button takes it out.
class _TimeRow extends StatelessWidget {
  const _TimeRow({
    required this.time,
    required this.onEdit,
    required this.onRemove,
  });

  final String time;
  final VoidCallback onEdit;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) => ChoiceSurface(
    isSelected: true,
    onTap: onEdit,
    child: Padding(
      padding: const EdgeInsetsDirectional.only(start: AppSpace.s4),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              button: true,
              label: 'Custom time, $time',
              hint: 'Changes this time',
              excludeSemantics: true,
              child: WholeWordText(
                time,
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  color: ChoiceSurface.foregroundOf(context, isSelected: true),
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          IconButton(
            onPressed: onRemove,
            tooltip: 'Remove $time',
            style: IconButton.styleFrom(
              minimumSize: const Size.square(AppSpace.control),
            ),
            icon: Icon(
              AppIcons.close,
              size: scaledIconSize(context, 20),
              color: ChoiceSurface.foregroundOf(context, isSelected: true),
            ),
          ),
        ],
      ),
    ),
  );
}

/// One label with its value. The value stands below the label with large text.
class _ReviewLine extends StatelessWidget {
  const _ReviewLine(this.label, this.value);

  final String label;
  final String value;

  /// The width of the labels, in heights of their letters.
  static const double _labelWidth = 5.8;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final name = Text(
      label,
      style: textTheme.bodyLarge?.copyWith(color: context.colors.textSecondary),
    );
    final words = WholeWordText(value, style: textTheme.bodyLarge);
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpace.hair),
        child: usesLargeText(context)
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [name, words],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width:
                        MediaQuery.textScalerOf(
                          context,
                        ).scale(textTheme.bodyLarge!.fontSize!) *
                        _labelWidth,
                    child: name,
                  ),
                  Expanded(child: words),
                ],
              ),
      ),
    );
  }
}
