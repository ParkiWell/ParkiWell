import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/medication_schedule.dart' show NewTimesStart;
import '../services/open_work.dart';
import '../singleton.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../utils/date_words.dart';
import '../widgets/app_feedback.dart';
import '../widgets/app_page.dart';
import '../widgets/date_time_controls.dart';
import '../widgets/labeled_field.dart';
import '../widgets/leave_guard.dart';
import '../widgets/modern_button.dart';
import 'choice_tile.dart';
import 'medication_day.dart';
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
  Set<TimeOfDay> _times = {};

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
    _choosesDays = _days.length < 7;
    if (_days.isEmpty && entry.daysText.isNotEmpty) {
      _unreadDays = entry.daysText;
    }
    _savedFields = _fields;
  }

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
    setState(() => _times.add(picked));
  }

  void _startAnother() {
    _name.clear();
    _details.clear();
    setState(() {
      _days = {..._everyDay};
      _choosesDays = false;
      _times = {};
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
    final id = widget.scheduleId;
    final [name, details, days, times] = _fields;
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
      showAppMessage(
        context,
        id == null || _singleton.scheduleIDs.contains(id)
            ? "Couldn't save the medication. Try again."
            : 'This medication was deleted on another device.',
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
      isChanged: () => _isChanged && !_isSaving,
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
              decoration: const InputDecoration(
                hintText: 'For example, 1 tablet with food',
                hintMaxLines: 3,
              ),
            ),
          ),
          const SizedBox(height: AppSpace.s6),
          LabeledField(
            label: 'Dose times',
            isGroup: true,
            help:
                'Select the times in your treatment plan. The times below are '
                'only shortcuts.',
            child: _buildTimes(context),
          ),
          const SizedBox(height: AppSpace.s6),
          LabeledField(
            key: _daysKey,
            label: 'Repeat on',
            isGroup: true,
            child: _buildDays(context),
          ),
          const SizedBox(height: AppSpace.s6),
          _buildReview(context),
          const SizedBox(height: AppSpace.s6),
          Semantics(
            header: true,
            child: Text('Reminders', style: textTheme.titleSmall),
          ),
          const SizedBox(height: AppSpace.s1),
          Text(
            _times.isEmpty
                ? 'Reminders are turned on or off in Settings. For a medication '
                      'without a dose time, they use the default time there.'
                : 'Reminders are turned on or off in Settings. When they are '
                      "on, you'll receive a notification at each dose time.",
            style: textTheme.bodyMedium,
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
                if (name.isNotEmpty) Text(name, style: textTheme.bodyLarge),
                if (details.isNotEmpty)
                  Text(details, style: textTheme.bodyMedium),
              ],
            );
          },
        ),
        Semantics(
          liveRegion: true,
          child: Text(_describe(context), style: textTheme.bodyLarge),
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
    final custom = _sortedTimes.where(
      (time) => _presets.every((preset) => preset.time != time),
    );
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
                detail: preset.time.format(context),
                selected: _times.contains(preset.time),
                exclusive: false,
                onTap: () => _toggleTime(preset.time),
              ),
            for (final time in custom)
              ChoiceTile(
                label: 'Custom time',
                detail: time.format(context),
                selected: true,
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
        SegmentedTabs(
          labels: const ['Every day', 'Specific days'],
          index: _choosesDays ? 1 : 0,
          onChanged: (index) {
            if (index == (_choosesDays ? 1 : 0)) return;
            _setDays(index == 0 ? {..._everyDay} : {});
            setState(() => _choosesDays = index == 1);
          },
        ),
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
