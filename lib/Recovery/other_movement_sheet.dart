import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import '../widgets/app_feedback.dart' show FieldError;
import '../widgets/choice_tile.dart';
import '../services/app_logger.dart';
import '../services/practice_week.dart';
import '../singleton.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/adaptive_layout.dart';
import '../widgets/app_modal.dart';
import '../widgets/labeled_field.dart';
import '../widgets/leave_guard.dart';
import '../widgets/modern_button.dart';
import '../widgets/page_scroll.dart' show bringIntoView;
import '../widgets/sheet_frame.dart';
import '../widgets/time_wheel.dart' show roundedTime;
import '../widgets/when_field.dart';
import 'recovery_data.dart' show completionAt;

/// Asks for a movement that is neither an exercise nor a video of the app, such
/// as a walk, and adds it to the history. Returns its name and the id of the new
/// record, or null when the person closed the sheet.
Future<({String name, String id})?> showOtherMovementSheet(
  BuildContext context,
  Singleton singleton,
) => showAppSheet<({String name, String id})>(
  context: context,
  builder: (_) => _OtherMovementSheet(singleton: singleton),
);

final RegExp _lengthAtEnd = RegExp(r'^(.*\S),\s*(\d{1,3}) min(?:utes?)?$');

/// Adds the length to the name of an activity: "Walk, 30 minutes".
///
/// The name holds the length because a record has no field for it in the
/// account, in backup files, and in earlier versions of the app.
String activityTitle(String name, int? minutes) =>
    minutes == null ? name : '${readActivity(name).name}, $minutes minutes';

/// Takes the name of an activity apart again. The length is null when the name
/// has none.
({String name, int? minutes}) readActivity(String title) {
  final match = _lengthAtEnd.firstMatch(title.trim());
  return match == null
      ? (name: title.trim(), minutes: null)
      : (name: match[1]!, minutes: int.parse(match[2]!));
}

/// The names to offer for a tap: the ones used last, then two common ones. A
/// length is left out, because it can differ each time.
List<String> otherMovementNames(List<Map<String, dynamic>> sessions) {
  final used = sessions.where(isOtherMovement).toList()
    ..sort((a, b) => '${b['completed_at']}'.compareTo('${a['completed_at']}'));
  final names = <String, String>{};
  for (final name in [
    for (final session in used) readActivity('${session['title'] ?? ''}').name,
    'Walk',
    'Exercise class',
  ]) {
    names.putIfAbsent(name.toLowerCase(), () => name);
  }
  return names.values.take(3).toList();
}

class _OtherMovementSheet extends StatefulWidget {
  const _OtherMovementSheet({required this.singleton});

  final Singleton singleton;

  @override
  State<_OtherMovementSheet> createState() => _OtherMovementSheetState();
}

class _OtherMovementSheetState extends State<_OtherMovementSheet> {
  /// Longer than any short name.
  static const int _maximumLength = 60;

  /// The account counts code points, and one emoji can have several.
  static const int _maximumStored = 200;

  /// The lengths to choose from, in minutes. Any other length can be part of the
  /// name.
  static const List<int> _lengths = [10, 20, 30, 45, 60, 90];

  final TextEditingController _name = TextEditingController();
  late final List<String> _names = otherMovementNames(
    widget.singleton.recoverySessions,
  );
  int? _minutes;

  /// The day and time that the person set. Null stands for now.
  DateTime? _time;
  final GlobalKey _whenKey = GlobalKey();
  bool _isSaving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _use(String name) {
    HapticUtils.selectionClick();
    _name.value = TextEditingValue(
      text: name,
      selection: TextSelection.collapsed(offset: name.length),
    );
    setState(() => _error = null);
  }

  /// A second tap takes the length away again, because it is optional.
  void _chooseLength(int minutes) {
    HapticUtils.selectionClick();
    setState(() => _minutes = _minutes == minutes ? null : minutes);
  }

  void _fail(String message) {
    HapticUtils.error();
    setState(() {
      _isSaving = false;
      _error = message;
    });
  }

  Future<void> _save() async {
    if (_isSaving) return;
    final typed = _name.text.trim();
    if (typed.isEmpty) {
      return _fail('Enter a name for the activity, such as Walk.');
    }
    final time = _time ?? DateTime.now();
    if (!MomentPicker.isValid(time)) {
      // The line above the wheel says why.
      HapticUtils.error();
      bringIntoView(() => _whenKey.currentContext);
      return;
    }
    setState(() {
      _isSaving = true;
      _error = null;
    });
    // A long name is cut before the length, so the length stays whole.
    final ending = activityTitle('', _minutes).length;
    final name = activityTitle(
      String.fromCharCodes(typed.runes.take(_maximumStored - ending)),
      _minutes,
    );
    final activity = readActivity(name).name;
    final id = const Uuid().v4();
    try {
      await widget.singleton.recordMotionCoachSession(
        recordId: id,
        routineId: otherMovementId(activity),
        title: name,
        completedAt: completionAt(time),
      );
    } on Object catch (error, stackTrace) {
      AppLogger().warning('Movement could not be saved', error, stackTrace);
      if (mounted) _fail("Couldn't save this session. Try again.");
      return;
    }
    if (mounted) Navigator.pop(context, (name: activity, id: id));
  }

  @override
  Widget build(BuildContext context) => LeaveGuard(
    changes: _name,
    isChanged: () => _name.text.trim().isNotEmpty,
    isSaving: _isSaving,
    title: 'Add this session?',
    message: "If you leave now, this session won't be added to your history.",
    saveLabel: 'Add to history',
    onSave: _save,
    discardLabel: 'Discard session',
    child: SheetFrame(
      title: 'Other physical activity',
      action: ModernButton(
        text: 'Add to history',
        isLoading: _isSaving,
        onPressed: _save,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LabeledField(
              label: 'Activity',
              child: TextField(
                controller: _name,
                style: Theme.of(context).textTheme.bodyLarge,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.done,
                inputFormatters: [
                  LengthLimitingTextInputFormatter(_maximumLength),
                ],
                onChanged: (_) => setState(() => _error = null),
                decoration: InputDecoration(
                  hintText: usesLargeText(context)
                      ? null
                      : 'For example, a walk',
                ),
              ),
            ),
            if (_error case final error?) FieldError(error),
            const SizedBox(height: AppSpace.s3),
            ChoiceGrid(
              columns: 2,
              minCellWidth: 120,
              children: [
                for (final name in _names)
                  ChoiceTile(
                    label: name,
                    selected: _name.text.trim() == name,
                    onTap: () => _use(name),
                  ),
              ],
            ),
            const SizedBox(height: AppSpace.s6),
            LabeledField(
              label: 'Duration (optional)',
              isGroup: true,
              child: ChoiceGrid(
                columns: 3,
                minCellWidth: 84,
                children: [
                  for (final minutes in _lengths)
                    ChoiceTile(
                      label: '$minutes min',
                      semanticLabel: '$minutes minutes',
                      selected: _minutes == minutes,
                      onTap: () => _chooseLength(minutes),
                    ),
                ],
              ),
            ),
            const SizedBox(height: AppSpace.s6),
            LabeledField(
              key: _whenKey,
              label: 'Date and time',
              isGroup: true,
              child: WhenField(
                suggestion: WhenField.now,
                value: _time,
                startAt: () => roundedTime(DateTime.now()),
                onChanged: (time) => setState(() => _time = time),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
