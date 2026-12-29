import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/tutorial_targets.dart';
import '../singleton.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/app_page.dart';
import '../widgets/date_time_controls.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/modern_button.dart';
import 'choice_tile.dart';
import 'day_words.dart';
import 'medication_day.dart';
import 'saved_confirmation.dart';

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

class _EditScheduleScreenState extends State<EditScheduleScreen> {
  final _singleton = Singleton();
  final _name = TextEditingController();
  final _details = TextEditingController();
  final _nameFocus = FocusNode();
  final _daysKey = GlobalKey();

  Set<int> _days = {..._everyDay};
  bool _choosesDays = false;
  Set<TimeOfDay> _times = {};

  /// Free text from an earlier version that names no weekday. It is saved
  /// back unchanged until the person chooses days.
  String? _unreadDays;
  bool _isSaving = false;
  bool _isSaved = false;
  String? _nameError;
  String? _daysError;

  bool get _isEditing => widget.scheduleId != null;

  @override
  void initState() {
    super.initState();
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
  }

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
      title: 'Dose time',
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
      _isSaved = false;
    });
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
    final daysMissing = _days.isEmpty && _unreadDays == null;
    if (nameMissing || daysMissing) {
      HapticUtils.error();
      setState(() {
        _nameError = nameMissing ? 'Enter the medication name.' : null;
        _daysError = daysMissing ? 'Choose at least one day.' : null;
      });
      if (nameMissing) {
        _nameFocus.requestFocus();
        _reveal(TutorialTargets.medicationNameInputKey);
      } else {
        _reveal(_daysKey);
      }
      return;
    }

    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _isSaving = true);
    final id = widget.scheduleId;
    final name = _name.text.trim();
    final details = _details.text.trim();
    final days = _unreadDays ?? storedDays(_days);
    final times = storedTimes(_times);
    final saved = id == null
        ? await _singleton.saveSchedule(name, details, days, doseTimes: times)
        : await _singleton.updateScheduleEntryById(
            id,
            name,
            details,
            days,
            doseTimes: times,
          );
    if (!mounted) return;
    setState(() => _isSaving = false);
    final messenger = ScaffoldMessenger.of(context)..clearSnackBars();
    if (!saved) {
      HapticUtils.error();
      messenger.showSnackBar(
        const SnackBar(
          content: Text('This medication was not saved. Try again.'),
        ),
      );
      return;
    }
    HapticUtils.success();
    if (_isEditing) {
      messenger.showSnackBar(const SnackBar(content: Text('Changes saved.')));
      Navigator.of(context).pop();
    } else {
      setState(() => _isSaved = true);
    }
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
    if (_isSaved) return _buildSaved(context);
    return AppPage(
      title: _isEditing ? 'Edit medication' : 'Add a medication',
      dock: KeyedSubtree(
        key: TutorialTargets.saveMedicationButtonKey,
        child: ModernButton(
          text: _isEditing ? 'Save changes' : 'Save medication',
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

  Widget _buildSaved(BuildContext context) {
    return AppPage(
      title: 'Add a medication',
      body: SavedConfirmation(
        title: '${_name.text.trim()} is saved',
        detail: _describe(context),
      ),
      dock: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ModernButton(
            text: 'Done',
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          const SizedBox(height: 12),
          ModernButton(
            text: 'Add another',
            icon: AppIcons.add,
            isOutlined: true,
            onPressed: _startAnother,
          ),
        ],
      ),
    );
  }

  Widget _buildForm(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;

    return SingleChildScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: pagePadding(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          KeyedSubtree(
            key: TutorialTargets.medicationNameInputKey,
            child: _NameField(
              controller: _name,
              focusNode: _nameFocus,
              error: _nameError,
              onChanged: () {
                if (_nameError != null) setState(() => _nameError = null);
              },
            ),
          ),
          const SizedBox(height: 22),
          TextField(
            controller: _details,
            minLines: 1,
            maxLines: 4,
            textCapitalization: TextCapitalization.sentences,
            inputFormatters: [LengthLimitingTextInputFormatter(500)],
            style: textTheme.bodyLarge,
            decoration: const InputDecoration(
              labelText: 'Dose or instructions',
              hintText: 'For example, 1 tablet with food',
              hintMaxLines: 3,
            ),
          ),
          const SizedBox(height: AppSpace.section),
          const SectionHeading(title: 'What time?'),
          const SizedBox(height: 14),
          _buildTimes(context),
          const SizedBox(height: AppSpace.section),
          _buildDays(context),
          const SizedBox(height: 28),
          Semantics(
            liveRegion: true,
            child: Text(_describe(context), style: textTheme.titleMedium),
          ),
          const SizedBox(height: 4),
          Text(
            _times.isEmpty
                ? 'With no time chosen, reminders use the time set in '
                      'Settings.'
                : 'When reminders are on, one is sent at each time.',
            style: textTheme.bodyMedium?.copyWith(color: colors.textSecondary),
          ),
        ],
      ),
    );
  }

  Widget _buildTimes(BuildContext context) {
    final custom = _sortedTimes.where(
      (time) => _presets.every((preset) => preset.time != time),
    );
    return ChoiceGrid(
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
            label: time.format(context),
            detail: 'Your time',
            selected: true,
            exclusive: false,
            onTap: () => _toggleTime(time),
          ),
        ChoiceTile(
          label: 'Other time',
          detail: 'Pick a time',
          exclusive: null,
          icon: AppIcons.add,
          onTap: _addTime,
        ),
      ],
    );
  }

  Widget _buildDays(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return Column(
      key: _daysKey,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeading(title: 'Which days?'),
        const SizedBox(height: 14),
        SegmentedTabs(
          labels: const ['Every day', 'Certain days'],
          index: _choosesDays ? 1 : 0,
          onChanged: (index) {
            if (index == (_choosesDays ? 1 : 0)) return;
            _setDays(index == 0 ? {..._everyDay} : {});
            setState(() => _choosesDays = index == 1);
          },
        ),
        AnimatedSize(
          duration: still ? Duration.zero : const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: !_choosesDays
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: Column(
                    children: [
                      ChoiceGrid(
                        columns: 2,
                        minCellWidth: 100,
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

/// The medication name in the size of a title, since it names everything
/// else on the page.
class _NameField extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final String? error;
  final VoidCallback onChanged;

  const _NameField({
    required this.controller,
    required this.focusNode,
    required this.error,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final style = Theme.of(context).textTheme.headlineMedium;
    UnderlineInputBorder line(Color color, double width) =>
        UnderlineInputBorder(
          borderSide: BorderSide(color: color, width: width),
        );

    return TextField(
      controller: controller,
      focusNode: focusNode,
      minLines: 1,
      maxLines: 3,
      textInputAction: TextInputAction.done,
      textCapitalization: TextCapitalization.words,
      autocorrect: false,
      // The server keeps at most 200 characters of a medication name. A
      // longer one would block the queue of unsent changes.
      inputFormatters: [
        FilteringTextInputFormatter.singleLineFormatter,
        LengthLimitingTextInputFormatter(120),
      ],
      style: style,
      onChanged: (_) => onChanged(),
      decoration: InputDecoration(
        filled: false,
        hintText: 'Medication name',
        hintStyle: style?.copyWith(color: colors.textTertiary),
        errorText: error,
        errorMaxLines: 3,
        contentPadding: const EdgeInsets.symmetric(vertical: 14),
        border: line(colors.border, 1.4),
        enabledBorder: line(colors.border, 1.4),
        focusedBorder: line(colors.primary, 2.4),
        errorBorder: line(colors.error, 2),
        focusedErrorBorder: line(colors.error, 2.4),
      ),
    );
  }
}
