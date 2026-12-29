import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../Manage/choice_tile.dart';
import '../Manage/dose_day_listener.dart';
import '../Manage/dose_hero.dart';
import '../Manage/dose_thread.dart';
import '../Manage/editLog.dart';
import '../Manage/health_records.dart';
import '../Manage/medication_day.dart';
import '../Manage/saved_symptom.dart';
import '../Manage/settling_recorder.dart';
import '../Manage/symptom_row.dart';
import '../home/dose_recorder.dart' show DoseMark;
import '../services/custom_symptoms.dart';
import '../services/today_plan.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/app_page.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/reveal.dart';

/// The tab where records are kept: the doses of today, a quick way to log a
/// symptom, and the latest symptoms.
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
    with HealthRecordsListener, DoseDayListener {
  static const int _recentShown = 3;

  /// Doses in view before the day is unfolded.
  static const int _dosesShown = 5;

  int _medicationCount = 0;
  int _symptomCount = 0;
  List<SavedSymptom> _recent = const [];
  NextDose? _upNext;

  /// The first dose in view. It is set when the plan of the day changes and
  /// not when a dose is recorded, so no row moves under a finger.
  int _firstDose = 0;
  String _plan = '';
  bool _showWholeDay = false;

  @override
  void readRecords() {
    readDoses();
    _medicationCount = singleton.schedule.length;
    _symptomCount = singleton.log.length;
    _recent = SavedSymptom.readAll(singleton, limit: _recentShown);

    final now = DateTime.now();
    _upNext = NextDose.after(MedicationEntry.readAll(singleton), now);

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

  void _record(List<PlannedDose> doses, DoseMark mark) =>
      recordDoses(context, recorder, doses, mark);

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: pagePadding(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Reveal(
            child: _medicationCount == 0
                ? FirstMedicationHero(
                    buttonKey: widget.addMedicationQuickActionKey,
                    onAdd: () => _open('/editScheduleScreen'),
                  )
                : DoseHero(
                    moment: moment,
                    settled: settled,
                    isComplete: day.isComplete,
                    upNext: _upNext?.describe(context),
                    onTaken: (doses) =>
                        recordDoses(context, recorder, doses, DoseMark.taken),
                    onSkipped: (doses) => _record(doses, DoseMark.skipped),
                  ),
          ),
          if (_medicationCount > 0) ...[
            const SizedBox(height: AppSpace.section),
            _buildToday(context),
          ],
          const SizedBox(height: AppSpace.section + 4),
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

  Widget _buildToday(BuildContext context) {
    final doses = day.doses;
    final folded = !_showWholeDay && doses.length > _dosesShown + 1;
    final visible = folded
        ? doses.sublist(_firstDose, _firstDose + _dosesShown)
        : doses;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (doses.isNotEmpty) ...[
          SectionHeading(
            title: 'Today',
            description: '${day.takenCount} of ${doses.length} taken',
          ),
          const SizedBox(height: 14),
          DoseThread(
            doses: visible,
            animate: recorder.isSettling,
            footer: !folded
                ? null
                : _QuietButton(
                    label: 'Show all ${doses.length} doses',
                    onPressed: () {
                      HapticUtils.selectionClick();
                      setState(() => _showWholeDay = true);
                    },
                  ),
            onTaken: (dose) => _record([dose], DoseMark.taken),
            onOpen: (dose) => askAboutDose(
              context,
              recorder,
              dose,
              onOpenMedications: () => _open('/scheduleScreen'),
            ),
          ),
          const SizedBox(height: 8),
        ],
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 12,
          runSpacing: 4,
          children: [
            _QuietButton(
              key: widget.medicationsToolCardKey,
              label: 'All medications',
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
            description: 'Tap what you notice.',
          ),
          const SizedBox(height: 14),
          ListenableBuilder(
            listenable: CustomSymptomStore.shared,
            builder: (context, _) => ChoiceGrid(
              columns: 3,
              minCellWidth: 84,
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
        const SizedBox(height: 6),
        for (final entry in _recent)
          SymptomRow(key: ValueKey(entry.id), entry: entry, showDay: true),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: _QuietButton(
            label: _symptomCount > _recent.length
                ? 'See all $_symptomCount symptoms'
                : 'Symptom history',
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
      padding: const EdgeInsets.symmetric(horizontal: 4),
    );
    return icon == null
        ? TextButton(style: style, onPressed: onPressed, child: Text(label))
        : TextButton.icon(
            style: style,
            onPressed: onPressed,
            icon: Icon(icon, size: 18),
            label: Text(label),
          );
  }
}
