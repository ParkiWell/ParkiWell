import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/dose_changes.dart' show isSameMedicationName;
import '../services/medication_schedule.dart' show NewTimesStart;
import '../services/open_work.dart';
import '../settings/reminder_state.dart';
import '../settings/reminders_page.dart';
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
import '../widgets/modern_button.dart';
import 'medication_day.dart';
import 'medication_detail_screen.dart';
import 'medication_name.dart';
import '../widgets/smooth_size.dart';

const Set<int> _everyDay = {1, 2, 3, 4, 5, 6, 7};

const List<({String label, TimeOfDay time})> _presets = [
  (label: 'Morning', time: TimeOfDay(hour: 8, minute: 0)),
  (label: 'Noon', time: TimeOfDay(hour: 12, minute: 0)),
  (label: 'Evening', time: TimeOfDay(hour: 18, minute: 0)),
  (label: 'Bedtime', time: TimeOfDay(hour: 21, minute: 0)),
];

/// Adds a medication, or edits the saved one with [scheduleId].
class EditScheduleScreen extends StatefulWidget {
  final String? scheduleId;

  const EditScheduleScreen({super.key, this.scheduleId});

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

  Set<int> _days = {..._everyDay};
  bool _choosesDays = false;

  /// The days of the last choice, so that a look at "Every day" keeps them.
  Set<int> _specificDays = {};
  Set<TimeOfDay> _times = {};

  /// Every time outside the presets that this form has had. One that is not
  /// selected anymore stays in view, because entering it again takes effort.
  final Set<TimeOfDay> _customTimes = {};

  /// What saving would have stored right after the form opened.
  List<String>? _savedFields;

  /// Free text from an earlier version that names no weekday. It is saved
  /// back unchanged until the person chooses days.
  String? _unreadDays;
  bool _isSaving = false;
  String? _nameError;
  String? _daysError;

  /// What the form showed when it opened or was cleared for the next medication,
  /// to tell whether something changed.
  late (String, String, Set<int>, Set<TimeOfDay>) _opened;

  bool get _isEditing => widget.scheduleId != null;
  bool get _isChanged {
    final (name, details, days, times) = _opened;
    return _name.text != name ||
        _details.text != details ||
        !setEquals(_days, days) ||
        !setEquals(_times, times);
  }

  void _rememberOpened() =>
      _opened = (_name.text, _details.text, {..._days}, {..._times});

  @override
  void initState() {
    super.initState();
    _load();
    _rememberOpened();
  }

  void _load() {
    final id = widget.scheduleId;
    final entry = id == null ? null : MedicationEntry.find(_singleton, id);
    if (entry == null) return;
    _name.text = entry.name;
    _details.text = entry.details;
    _times = entry.times.toSet();
    _days = {...entry.weekdays};
    _keepCustomTimes();
    _choosesDays = _days.length < 7;
    if (_choosesDays) _specificDays = {..._days};
    if (_days.isEmpty && entry.daysText.isNotEmpty) {
      _unreadDays = entry.daysText;
    }
    _savedFields = _fields;
  }

  void _keepCustomTimes() => _customTimes.addAll(
    _times.where((time) => _presets.every((preset) => preset.time != time)),
  );

  /// The name, the instructions, the days, and the dose times as they are
  /// stored.
  List<String> get _fields => [
    _name.text.trim(),
    _details.text.trim(),
    _unreadDays ?? storedDays(_days),
    storedTimes(_times),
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

  void _toggleTime(TimeOfDay time) {
    HapticUtils.selectionClick();
    setState(() {
      if (!_times.remove(time)) _times.add(time);
    });
  }

  Future<void> _addTime() async {
    HapticUtils.selectionClick();
    final picked = await showParkiWellTimePicker(
      context: context,
      initialTime: const TimeOfDay(hour: 15, minute: 0),
      title: 'Add a dose time',
    );
    if (picked == null || !mounted) return;
    setState(() {
      _times.add(picked);
      _keepCustomTimes();
    });
  }

  void _chooseDays(bool specific) {
    if (specific == _choosesDays) return;
    if (_choosesDays) _specificDays = _days;
    _setDays({...(specific ? _specificDays : _everyDay)});
    setState(() => _choosesDays = specific);
  }

  void _startAnother() {
    _name.clear();
    _details.clear();
    setState(() {
      _days = {..._everyDay};
      _choosesDays = false;
      _specificDays = {};
      _times = {};
      _customTimes.clear();
      _nameError = null;
      _daysError = null;
      _rememberOpened();
    });
    _reveal(_nameKey);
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

  /// Saves the medication and closes the form, or clears it for the next one
  /// with [addsAnother].
  Future<void> _save({bool addsAnother = false}) async {
    if (_isSaving) return;
    final nameMissing = _name.text.trim().isEmpty;
    final daysMissing = _days.isEmpty && _unreadDays == null;
    if (nameMissing || daysMissing) {
      HapticUtils.error();
      setState(() {
        _nameError = nameMissing ? 'Enter the medication name.' : null;
        _daysError = daysMissing ? 'Select at least one day.' : null;
      });
      if (nameMissing) {
        _nameFocus.requestFocus();
        _reveal(_nameKey);
      } else {
        _reveal(_daysKey);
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
    final newId = id == null
        ? await _singleton.saveSchedule(name, details, days, doseTimes: times)
        : null;
    final saved = id == null
        ? newId != null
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
    if (id != null) {
      showAppMessageOn(messenger, 'Changes saved');
    } else {
      showAppMessageOn(
        messenger,
        '$name added',
        onUndo: () => _undo(messenger, newId!),
      );
      if (addsAnother) {
        _startAnother();
        return;
      }
    }
    final navigator = Navigator.of(context);
    if (navigator.canPop()) navigator.pop();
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
          ? "It's in your stopped medications. You can open it and start it "
                'again.'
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
            'You can save it as a new medication. Doses you recorded before '
            'stay in your dose history.',
        primary: const DialogChoice('Save as new', true),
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
              'Here: ${_inWords(i, fields[i])}',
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
    'Dose or instructions',
    'Repeat',
    'Dose times',
  ];

  /// The stored [value] of the field [index], as the form shows it.
  String _inWords(int index, String value) {
    final entry = MedicationEntry('', switch (index) {
      2 => ['', '', value],
      3 => ['', '', '', value],
      _ => ['', value],
    });
    final words = switch (index) {
      2 => describeSchedule(context, entry),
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
        'You already recorded a dose today. If you choose Tomorrow, the rest '
        'of today keeps the old schedule.\n\n'
        'If reminders are on, they use the new schedule right away.',
    primary: const DialogChoice('Tomorrow', NewTimesStart.tomorrow),
    others: const [DialogChoice('Today', NewTimesStart.today)],
  );

  static Future<void> _undo(ScaffoldMessengerState messenger, String id) async {
    if (await Singleton().deleteScheduleEntryById(id)) {
      HapticUtils.mediumImpact();
      return;
    }
    HapticUtils.error();
    showAppMessageOn(
      messenger,
      "Couldn't undo. You can delete the medication in Medications.",
    );
  }

  List<TimeOfDay> get _sortedTimes => _times.toList()..sort(compareTimes);

  String _describe(BuildContext context) => describeDaysAndTimes(
    context,
    weekdays: _days,
    times: _sortedTimes,
    daysText: _unreadDays ?? '',
  );

  @override
  Widget build(BuildContext context) {
    return LeaveGuard(
      changes: Listenable.merge([_name, _details]),
      isChanged: () => _isChanged,
      isSaving: _isSaving,
      title: _isEditing ? 'Save your changes?' : 'Save this medication?',
      message: _isEditing
          ? "Your changes to this medication haven't been saved."
          : "This medication hasn't been saved.",
      saveLabel: _isEditing ? 'Save changes' : 'Save medication',
      canSave: () =>
          _name.text.trim().isNotEmpty &&
          (_days.isNotEmpty || _unreadDays != null),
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
            label: 'Dose or instructions (optional)',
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
            label: 'Dose times',
            isGroup: true,
            // With large text the choices follow their heading at once.
            help: usesLargeText(context)
                ? null
                : 'Select the times you take it, or add another time.',
            child: _buildTimes(context),
          ),
          const SizedBox(height: AppSpace.s6),
          LabeledField(
            key: _daysKey,
            label: 'Repeat',
            isGroup: true,
            child: _buildDays(context),
          ),
          const SizedBox(height: AppSpace.s6),
          _buildReview(context),
          const SizedBox(height: AppSpace.s6),
          GroupedSection(
            children: [
              RemindersRow(
                describe: (reminders) => switch (reminders.state) {
                  ReminderState.off =>
                    'You can turn them on for all your medications.',
                  ReminderState.on when _times.isEmpty =>
                    "You'll get one at "
                        '${timeOfDayText(context, reminders.defaultTime)}, the default '
                        'reminder time.',
                  ReminderState.on => "You'll get one at each dose time.",
                  ReminderState.incomplete =>
                    "Some of your reminders couldn't be set.",
                  ReminderState.blocked =>
                    '${BlockedRemindersNotice.title}. '
                        '${BlockedRemindersNotice.text}',
                },
              ),
            ],
          ),
          if (!_isEditing) ...[
            const SizedBox(height: AppSpace.s6),
            ModernButton(
              text: 'Save and add another',
              isOutlined: true,
              onPressed: () => _save(addsAnother: true),
            ),
          ],
        ],
      ),
    );
  }

  /// The medication as it will be saved.
  Widget _buildReview(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text('Review', style: textTheme.titleSmall),
        ),
        const SizedBox(height: AppSpace.s1),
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
                  MedicationName(name, style: textTheme.bodyLarge),
                if (details.isNotEmpty)
                  Text(details, style: textTheme.bodyMedium),
              ],
            );
          },
        ),
        Semantics(
          liveRegion: true,
          child: WholeWordText(_describe(context), style: textTheme.bodyLarge),
        ),
        if (_times.isEmpty)
          Text(
            'No dose time. You can record the dose at any time of day.',
            style: textTheme.bodyMedium,
          ),
        if (_isEditing) ...[
          const SizedBox(height: AppSpace.s2),
          Text(
            "Doses you've already recorded won't change. Earlier days keep "
            'the schedule they had.',
            style: textTheme.bodyMedium,
          ),
        ],
      ],
    );
  }

  Widget _buildTimes(BuildContext context) {
    final custom = _customTimes.toList()..sort(compareTimes);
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
            for (final time in custom)
              ChoiceTile(
                label: 'Custom time',
                detail: timeOfDayText(context, time),
                selected: _times.contains(time),
                exclusive: false,
                onTap: () => _toggleTime(time),
              ),
          ],
        ),
        const SizedBox(height: ChoiceGrid.gap),
        ModernButton(
          text: 'Add another time',
          icon: AppIcons.add,
          isOutlined: true,
          onPressed: _addTime,
        ),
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
