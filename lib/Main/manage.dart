import 'dart:math' as math;

import 'package:app_settings/app_settings.dart';
import 'package:flutter/material.dart';

import '../Manage/dose_day_listener.dart';
import '../Manage/dose_days_chart.dart';
import '../Manage/dose_hero.dart';
import '../Manage/dose_history_screen.dart';
import '../Manage/dose_list.dart';
import '../Manage/health_records.dart';
import '../Manage/medication_day.dart';
import '../Manage/record_doses.dart';
import '../Manage/record_summary.dart';
import '../Manage/reminder_state.dart';
import '../Manage/saved_symptom.dart';
import '../Manage/symptom_row.dart';
import '../Manage/symptom_shortcuts.dart';
import '../Manage/symptom_trend_card.dart';
import '../home/dose_recorder.dart' show DoseMark;
import '../home/dose_words.dart';
import '../services/care_focus.dart';
import '../services/home_layout.dart';
import '../services/symptom_trend.dart';
import '../services/today_plan.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/app_tab.dart';
import '../utils/date_words.dart';
import '../utils/haptic_utils.dart';
import '../utils/words.dart';
import '../widgets/adaptive_layout.dart' show usesLargeText;
import '../widgets/app_page.dart';
import '../widgets/empty_state.dart';
import '../widgets/floating_tabs_view.dart';
import '../widgets/liquid_glass.dart' show SectionHeading;
import '../widgets/modern_button.dart';
import '../widgets/reveal.dart';
import '../widgets/settle_touches.dart';
import '../widgets/status_card.dart';
import '../widgets/updates_while_shown.dart';

/// The Health tab, with one view for medications and one for symptoms.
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

  /// The view that the person or a link chose. Until then the health priorities
  /// decide, and the choice holds for as long as the app runs.
  HealthView? _chosenView;

  List<MedicationEntry> _medications = const [];
  bool _hasDoseRecords = false;
  List<SavedSymptom> _recent = const [];

  /// The entries for the chart. They are read when the chart is first built,
  /// because a long history takes time and the other view does not need it.
  List<SymptomEntry>? _entries;
  LaterDose? _upNext;

  /// The first dose in view. It is set when the plan of the day changes and
  /// not when a dose is recorded, so no row moves under a finger.
  int _firstDose = 0;
  String _plan = '';
  bool _showWholeDay = false;

  HealthView get _view =>
      _chosenView ?? HomeLayout.of(CareFocusStore.shared.priorities).healthView;

  @override
  void initState() {
    super.initState();
    _chosenView = _wantedView();
    singleton.addListener(_showWantedView);
    CareFocusStore.shared.addListener(updateWhenShown);
  }

  @override
  void dispose() {
    singleton.removeListener(_showWantedView);
    CareFocusStore.shared.removeListener(updateWhenShown);
    super.dispose();
  }

  HealthView? _wantedView() => switch (singleton.takeView(AppTab.health)) {
    TabView.medications => HealthView.medications,
    TabView.symptoms => HealthView.symptoms,
    _ => null,
  };

  /// Follows a link from another tab to one of the two views.
  void _showWantedView() {
    if (_wantedView() case final view?) _showView(view);
  }

  void _showView(HealthView view) {
    if (mounted) setState(() => _chosenView = view);
  }

  @override
  void readRecords() {
    readDoses();
    _medications = MedicationEntry.readAll(singleton);
    _hasDoseRecords = singleton.doses.all.isNotEmpty;
    _recent = SavedSymptom.readAll(singleton, limit: _recentShown);
    _entries = null;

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

  void _openPage(Widget page) {
    HapticUtils.lightImpact();
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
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
    final view = _view;
    return Material(
      type: MaterialType.transparency,
      child: FloatingTabsView(
        labels: const ['Medications', 'Symptoms'],
        semanticLabel: 'Health view',
        index: view.index,
        onChanged: (index) => _showView(HealthView.values[index]),
        // The two views have different controls in one place, so a second tap
        // on the way here must not reach them.
        child: SettleTouches(
          key: ValueKey(view),
          child: PageScroll.slivers(
            key: PageStorageKey('health-${view.name}'),
            slivers: [
              const FloatingTabsInset(),
              SliverPadding(
                padding: pagePadding(context).copyWith(top: 0),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: switch (view) {
                      HealthView.medications => _medicationSections(context),
                      HealthView.symptoms => _symptomSections(context),
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _medicationSections(BuildContext context) {
    final inUse = _medications.where((entry) => !entry.isStopped).length;
    final stopped = _medications.length - inUse;
    final repeated = repeatedNames(_medications);
    return [
      Reveal(
        child: inUse == 0 && day.doses.isEmpty
            ? _buildFirstMedication(stopped)
            : DoseHero(
                moment: moment,
                settled: settled,
                day: day,
                upNext: _upNext,
                onTaken: _markTaken,
                onMore: _askAbout,
              ),
      ),
      if (inUse > 0)
        RemindersBuilder(
          builder: (context, reminders) =>
              reminders?.state == ReminderState.blocked
              ? const Padding(
                  padding: EdgeInsets.only(top: AppSpace.s4),
                  child: _BlockedReminders(),
                )
              : const SizedBox.shrink(),
        ),
      _buildToday(context),
      // Before the first medication, the card above is the only way on.
      if (_medications.isNotEmpty || _hasDoseRecords) ...[
        const SizedBox(height: AppSpace.section),
        GroupedSection(
          children: [
            if (_medications.isNotEmpty)
              GroupedRow(
                key: widget.medicationsToolCardKey,
                title: 'Medications and schedules',
                subtitle: [
                  [
                    if (inUse > 0)
                      inUse == 1 ? '1 medication' : '$inUse medications',
                    if (stopped > 0) '$stopped stopped',
                  ].join(', '),
                  if (repeated.isNotEmpty)
                    '${joinWords(repeated)} '
                        '${repeated.length == 1 ? 'is' : 'are'} listed more than '
                        'once',
                ].join('\n'),
                onTap: () => _open('/scheduleScreen'),
              ),
            if (inUse > 0)
              GroupedRow(
                key: widget.addMedicationQuickActionKey,
                title: 'Add a medication',
                onTap: () => _open('/editScheduleScreen'),
              ),
            GroupedRow(
              title: 'Dose history',
              onTap: () => _openPage(const DoseHistoryScreen()),
            ),
            const RemindersRow(),
          ],
        ),
      ],
      if (inUse > 0 || _hasDoseRecords) ...[
        const SizedBox(height: AppSpace.section),
        const SectionHeading(title: "This week's doses"),
        const SizedBox(height: AppSpace.s2),
        DoseDaysChart(days: day.week, now: DateTime.now()),
      ],
    ];
  }

  Widget _buildFirstMedication(int stopped) => StatusCard(
    title: stopped == 0 ? 'No medications added' : 'No medications in use',
    lines: const [
      'Your scheduled doses will appear here so you can record them.',
    ],
    icon: usesLargeText(context) ? null : AppIcons.medication,
    leadsWithActions: true,
    actions: [
      ModernButton(
        key: widget.addMedicationQuickActionKey,
        text: 'Add a medication',
        icon: AppIcons.add,
        prefersOneLine: true,
        onPressed: () => _open('/editScheduleScreen'),
      ),
    ],
  );

  Widget _buildToday(BuildContext context) {
    final doses = day.doses;
    // The card above already shows these doses with their buttons.
    final onCard = moment?.isWaiting ?? false
        ? {for (final dose in moment!.doses) dose.key}
        : const <String>{};
    final others = [
      for (final dose in doses)
        if (!onCard.contains(dose.key)) dose,
    ];
    if (others.isEmpty) return const SizedBox.shrink();
    final folded = !_showWholeDay && others.length > _dosesShown + 1;
    final before = doses
        .take(_firstDose)
        .where((dose) => !onCard.contains(dose.key))
        .length;
    final visible = folded
        ? others
              .skip(math.min(before, others.length - _dosesShown))
              .take(_dosesShown)
              .toList()
        : others;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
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
        DoseList(
          doses: visible,
          isSettling: recorder.isSettling,
          footer: !folded
              ? null
              : GroupedRow(
                  title: 'View all ${doses.length} doses',
                  trailing: Icon(
                    AppIcons.down,
                    size: scaledIconSize(context, 18),
                    color: context.colors.textTertiary,
                  ),
                  onTap: () {
                    HapticUtils.selectionClick();
                    setState(() => _showWholeDay = true);
                  },
                ),
          onTaken: (dose) => _markTaken([dose]),
          onOpen: (dose) => _askAbout([dose]),
        ),
      ],
    );
  }

  List<Widget> _symptomSections(BuildContext context) {
    final now = DateTime.now();
    final waiting = day.waitingAt(now);
    final insights = singleton.longitudinalInsights;
    return [
      if (waiting.isNotEmpty) ...[
        _shortened(
          GroupedSection(
            children: [
              GroupedRow(
                icon: AppIcons.medication,
                iconColor: context.colors.primary,
                title: waiting.length == 1
                    ? '1 dose to record'
                    : '${waiting.length} doses to record',
                // On a small phone and with large text, the symptoms below need
                // the room.
                subtitle:
                    usesLargeText(context) ||
                        MediaQuery.sizeOf(context).width < 360
                    ? null
                    : _describeWaiting(context, waiting),
                onTap: () {
                  HapticUtils.selectionClick();
                  _showView(HealthView.medications);
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpace.s6),
      ],
      KeyedSubtree(
        key: widget.logSymptomQuickActionKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _shortened(const SectionHeading(title: 'Log a symptom')),
            const SizedBox(height: AppSpace.heading),
            const SymptomShortcuts(),
          ],
        ),
      ),
      const SizedBox(height: AppSpace.section),
      if (_recent.isEmpty)
        const EmptyState(
          title: 'No symptom entries yet',
          body: 'Your recorded symptoms and their trends will appear here.',
        )
      else ...[
        const SectionHeading(title: 'Recent symptoms'),
        const SizedBox(height: AppSpace.s1),
        for (final entry in _recent)
          SymptomRow(key: ValueKey(entry.id), entry: entry, showDay: true),
        const SizedBox(height: AppSpace.section),
        const SectionHeading(title: 'Symptom trends'),
        const SizedBox(height: AppSpace.heading),
        SymptomTrendCard(
          entries: _entries ??= readSymptomEntries(singleton.log),
          now: now,
          comparison: insights.hasMeaningfulData ? insights.summary : null,
        ),
      ],
      const SizedBox(height: AppSpace.section),
      GroupedSection(
        children: [
          if (_recent.isNotEmpty)
            GroupedRow(
              title: 'Symptom history',
              onTap: () => _open('/logScreen'),
            ),
          GroupedRow(
            title: 'Share a summary',
            subtitle: 'Symptoms, doses, and practice in one text',
            onTap: () => _openPage(
              const RecordSummaryScreen(range: TrendRange.threeMonths),
            ),
          ),
        ],
      ),
    ];
  }

  /// Limits how far the text above the first symptom grows, so that the symptom
  /// stays in the first view of a small phone.
  Widget _shortened(Widget child) =>
      MediaQuery.withClampedTextScaling(maxScaleFactor: 1.8, child: child);

  /// "Carbidopa-Levodopa, 2:00 PM", or the names of several.
  String _describeWaiting(BuildContext context, List<PlannedDose> doses) {
    final slots = {for (final dose in doses) dose.slot};
    final slot = slots.length == 1 ? slots.single : null;
    return [
      doseNames([
        for (final (index, dose) in doses.indexed)
          if (!doses.take(index).any((other) => other.name == dose.name)) dose,
      ]),
      if (slot != null) clockTime(context, slot),
    ].join(', ');
  }
}

/// Says that the device holds the reminders back, and leads to the setting.
class _BlockedReminders extends StatelessWidget {
  const _BlockedReminders();

  @override
  Widget build(BuildContext context) => StatusCard(
    title: 'Reminders are blocked',
    lines: const [
      "Notifications are turned off for ParkiWell, so you won't receive "
          'reminders.',
    ],
    tone: StatusTone.attention,
    leadsWithActions: true,
    actions: [
      ModernButton(
        text: 'Open device settings',
        isOutlined: true,
        onPressed: () =>
            AppSettings.openAppSettings(type: AppSettingsType.notification),
      ),
    ],
  );
}
