import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../Manage/choice_tile.dart';
import '../Manage/dose_day_listener.dart';
import '../Manage/dose_hero.dart';
import '../Manage/dose_thread.dart';
import '../Manage/editLog.dart';
import '../Manage/health_records.dart';
import '../Manage/saved_symptom.dart';
import '../Manage/record_doses.dart';
import '../Manage/symptom_row.dart';
import '../home/dose_recorder.dart' show DoseMark;
import '../services/custom_symptoms.dart';
import '../services/today_plan.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/app_page.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/modern_button.dart';
import '../widgets/reveal.dart';
import '../widgets/status_card.dart';
import '../widgets/updates_while_shown.dart';

/// The Health tab: the doses of today, a quick way to log a symptom, and the
/// latest symptoms.
class ManageScreen extends StatefulWidget {
  /// Tour targets.
  final GlobalKey? logSymptomQuickActionKey;
  final GlobalKey? addMedicationQuickActionKey;
  final GlobalKey? medicationsToolCardKey;

  const ManageScreen({
    super.key,
    this.logSymptomQuickActionKey,
    this.addMedicationQuickActionKey,
    this.medicationsToolCardKey,
  });

  @override
  State<ManageScreen> createState() => _ManageScreenState();
}

class _ManageScreenState extends State<ManageScreen>
    with UpdatesWhileShown, HealthRecordsListener, DoseDayListener {
  static const int _recentShown = 3;

  /// Doses in view before the day is unfolded.
  static const int _dosesShown = 5;

  int _medicationCount = 0;
  List<SavedSymptom> _recent = const [];
  LaterDose? _upNext;

  /// The first dose in view. It is set when the plan of the day changes and
  /// not when a dose is recorded, so no row moves under a finger.
  int _firstDose = 0;
  String _plan = '';
  bool _showWholeDay = false;

  @override
  void readRecords() {
    readDoses();
    _medicationCount = singleton.schedule.length;
    _recent = SavedSymptom.readAll(singleton, limit: _recentShown);

    final now = DateTime.now();
    _upNext = laterDose(
      schedule: singleton.schedule,
      scheduleIds: singleton.scheduleIDs,
      now: now,
    );

    final plan = '${DateUtils.dateOnly(now)} ${day.doses.length}';
    if (plan == _plan) return;
    _plan = plan;
    final open = day.doses.indexWhere((dose) => dose.isOpen);
    // One recorded dose stays in view above the first open one.
    _firstDose = (open < 0 ? day.doses.length : open - 1).clamp(
      0,
      math.max(0, day.doses.length - _dosesShown),
    );
  }

  void _open(String route) {
    HapticUtils.lightImpact();
    Navigator.of(context).pushNamed(route);
  }

  void _logSymptom([String? symptom]) {
    HapticUtils.selectionClick();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: '/editLogScreen'),
        builder: (_) => EditLogScreen(initialSymptom: symptom),
      ),
    );
  }

  void _markTaken(List<PlannedDose> doses) =>
      recordDoses(context, recorder, doses, DoseMark.taken);

  void _askAbout(List<PlannedDose> doses) => askAboutDoses(
    context,
    recorder,
    doses,
    onOpenMedications: () => _open('/scheduleScreen'),
  );

  @override
  Widget build(BuildContext context) {
    return PageScroll(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Reveal(
            child: _medicationCount == 0
                ? _buildFirstMedication()
                : DoseHero(
                    moment: moment,
                    settled: settled,
                    day: day,
                    upNext: _upNext,
                    onTaken: _markTaken,
                    onMore: _askAbout,
                  ),
          ),
          if (_medicationCount > 0) _buildToday(context),
          const SizedBox(height: AppSpace.section),
          Reveal(
            delay: const Duration(milliseconds: 110),
            child: _buildSymptomChoices(),
          ),
          if (_recent.isNotEmpty) ...[
            const SizedBox(height: AppSpace.section),
            _buildRecent(),
          ],
        ],
      ),
    );
  }

  Widget _buildFirstMedication() => StatusCard(
    title: 'No medications added',
    lines: const [
      'Add your medications and their schedules to keep track of your doses.',
    ],
    icon: AppIcons.medication,
    actions: [
      ModernButton(
        key: widget.addMedicationQuickActionKey,
        text: 'Add a medication',
        icon: AppIcons.add,
        onPressed: () => _open('/editScheduleScreen'),
      ),
    ],
  );

  Widget _buildToday(BuildContext context) {
    final doses = day.doses;
    final folded = !_showWholeDay && doses.length > _dosesShown + 1;
    final window = folded
        ? doses.sublist(_firstDose, _firstDose + _dosesShown)
        : doses;
    // The card above already shows these doses with their buttons.
    final onCard = moment?.phase == DosePhase.later
        ? const <PlannedDose>[]
        : moment?.doses ?? const [];
    final visible = [
      for (final dose in window)
        if (!onCard.any((shown) => shown.key == dose.key)) dose,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (visible.isNotEmpty) ...[
          const SizedBox(height: AppSpace.section),
          SectionHeading(
            title: "Today's medications",
            // The card gives the counts once the day is complete.
            description: day.isComplete
                ? null
                : '${day.takenCount + day.skippedCount} of ${doses.length} '
                      'doses recorded',
          ),
          const SizedBox(height: AppSpace.heading),
          DoseThread(
            doses: visible,
            animate: recorder.isSettling,
            footer: !folded
                ? null
                : _QuietButton(
                    label: 'View all ${doses.length} doses',
                    onPressed: () {
                      HapticUtils.selectionClick();
                      setState(() => _showWholeDay = true);
                    },
                  ),
            onTaken: (dose) => _markTaken([dose]),
            onOpen: (dose) => _askAbout([dose]),
          ),
        ],
        const SizedBox(height: AppSpace.s2),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: AppSpace.s3,
          children: [
            _QuietButton(
              key: widget.medicationsToolCardKey,
              label: 'View medications',
              onPressed: () => _open('/scheduleScreen'),
            ),
            _QuietButton(
              key: widget.addMedicationQuickActionKey,
              label: 'Add a medication',
              icon: AppIcons.add,
              onPressed: () => _open('/editScheduleScreen'),
            ),
          ],
        ),
      ],
    );
  }

  /// Five shortcuts. Up to two of them are symptoms the person added, the
  /// newest first.
  Iterable<String> get _shortcuts {
    final own = CustomSymptomStore.shared.names.reversed.take(2).toList();
    return commonSymptoms.take(5 - own.length).followedBy(own);
  }

  Widget _buildSymptomChoices() {
    return KeyedSubtree(
      key: widget.logSymptomQuickActionKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionHeading(
            title: 'Log a symptom',
            description: 'Select a symptom to start an entry.',
          ),
          const SizedBox(height: AppSpace.heading),
          ListenableBuilder(
            listenable: CustomSymptomStore.shared,
            builder: (context, _) => ChoiceGrid(
              columns: 3,
              minCellWidth: 100,
              children: [
                for (final symptom in _shortcuts)
                  ChoiceTile(
                    label: symptom,
                    semanticLabel: 'Log $symptom',
                    exclusive: null,
                    onTap: () => _logSymptom(symptom),
                  ),
                ChoiceTile(
                  label: 'Other',
                  semanticLabel: 'Log another symptom',
                  exclusive: null,
                  onTap: _logSymptom,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRecent() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeading(title: 'Recent symptoms'),
        const SizedBox(height: AppSpace.s1),
        for (final entry in _recent)
          SymptomRow(key: ValueKey(entry.id), entry: entry, showDay: true),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: _QuietButton(
            label: 'View symptom history',
            onPressed: () => _open('/logScreen'),
          ),
        ),
      ],
    );
  }
}

/// A text button whose label lines up with the page margin.
class _QuietButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback onPressed;

  const _QuietButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final style = TextButton.styleFrom(
      minimumSize: const Size(64, 52),
      padding: const EdgeInsets.symmetric(horizontal: AppSpace.s1),
    );
    return TextButton.icon(
      style: style,
      onPressed: onPressed,
      icon: icon == null ? null : Icon(icon, size: scaledIconSize(context, 18)),
      label: Text(label, textScaler: buttonTextScaler(context)),
    );
  }
}
