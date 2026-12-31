import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../Manage/dose_day_listener.dart';
import '../Manage/dose_days_chart.dart';
import '../Manage/dose_hero.dart';
import '../Manage/dose_history_screen.dart';
import '../Manage/dose_list.dart';
import '../Manage/health_records.dart';
import '../Manage/medication_day.dart';
import '../Manage/medication_detail_screen.dart';
import '../Manage/record_dose_sheet.dart';
import '../Manage/record_doses.dart';
import '../Manage/symptom_moment.dart';
import '../Manage/symptom_shortcuts.dart';
import '../Manage/symptom_trend_card.dart';
import '../home/dose_recorder.dart' show DoseMark;
import '../home/dose_words.dart';
import '../services/care_focus.dart';
import '../services/home_layout.dart';
import '../services/saved_symptom.dart';
import '../services/today_plan.dart';
import '../settings/reminder_state.dart';
import '../settings/reminders_page.dart';
import '../summary/health_summary_screen.dart';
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
import '../widgets/page_scroll.dart' show bringIntoView;
import '../widgets/reveal.dart';
import '../widgets/settle_touches.dart';
import '../widgets/smooth_size.dart';
import '../widgets/status_card.dart';
import '../widgets/updates_while_shown.dart';

/// The Health tab, with one view for medications and one for symptoms.
class ManageScreen extends StatefulWidget {
  const ManageScreen({super.key});

  @override
  State<ManageScreen> createState() => _ManageScreenState();
}

class _ManageScreenState extends State<ManageScreen>
    with UpdatesWhileShown, HealthRecordsListener, DoseDayListener {
  static final List<TabView> _views = TabView.of(AppTab.health);

  static const int _recentShown = 3;

  /// Entries to read for the [_recentShown] times. One time rarely has more than a
  /// few.
  static const int _recentRead = 60;

  /// Doses in view before the day is unfolded.
  static const int _dosesShown = 5;

  /// The view that the person or a link chose. Until then the health priorities
  /// decide, and the choice holds for as long as the app runs.
  TabView? _chosenView;

  List<MedicationEntry> _medications = const [];
  bool _hasDoseRecords = false;
  List<SymptomMoment> _recent = const [];

  /// The headings above the doses of today and the newest symptoms. A new record
  /// is brought into view below them.
  final GlobalKey _today = GlobalKey();
  final GlobalKey _newest = GlobalKey();

  /// The entries for the chart. They are read when the chart is first built,
  /// because a long history takes time and the other view does not need it.
  List<SavedSymptom>? _entries;
  LaterDose? _upNext;

  /// The first dose in view. It is set when the plan of the day changes and
  /// not when a dose is recorded, so no row moves under a finger.
  int _firstDose = 0;
  String _plan = '';
  bool _showWholeDay = false;

  TabView get _view =>
      _chosenView ?? HomeLayout.of(CareFocusStore.shared.priorities).healthView;

  @override
  void initState() {
    super.initState();
    _chosenView = singleton.takeView(AppTab.health);
    singleton.addListener(_showWantedView);
    CareFocusStore.shared.addListener(updateWhenShown);
  }

  @override
  void dispose() {
    singleton.removeListener(_showWantedView);
    CareFocusStore.shared.removeListener(updateWhenShown);
    super.dispose();
  }

  /// Follows a link from another tab to one of the two views.
  void _showWantedView() {
    if (singleton.takeView(AppTab.health) case final view?) _showView(view);
  }

  void _showView(TabView view) {
    if (mounted) setState(() => _chosenView = view);
  }

  @override
  void readRecords() {
    readDoses();
    _medications = MedicationEntry.readAll(singleton);
    _hasDoseRecords = singleton.doses.all.isNotEmpty;
    _recent = groupByTime(
      singleton.readSymptoms(limit: _recentRead),
    ).take(_recentShown).toList();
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

  Future<void> _recordAnyDose() async {
    if (await recordAnyDose(context, recorder)) {
      bringIntoView(() => _today.currentContext);
    }
  }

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
        title: 'Health',
        labels: const ['Medications', 'Symptoms'],
        index: _views.indexOf(view),
        onChanged: (index) => _showView(_views[index]),
        child: KeyedSubtree(
          key: ValueKey(view),
          child: PageScroll.slivers(
            key: PageStorageKey('health-${view.name}'),
            slivers: [
              const FloatingTabsInset(),
              SliverPadding(
                padding: pagePadding(context).copyWith(top: 0),
                sliver: WholePageSliver(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: view == TabView.symptoms
                        ? _symptomSections(context)
                        : _medicationSections(context),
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
    final current = moment;
    // The list below names a dose that comes later today.
    final showsCard = current == null || current.isWaiting || settled != null;
    return [
      SmoothSize(
        child: !showsCard
            ? const SizedBox(width: double.infinity)
            : Padding(
                padding: const EdgeInsets.only(bottom: AppSpace.section),
                child: Reveal(
                  child: inUse == 0 && day.doses.isEmpty
                      ? _buildFirstMedication(stopped)
                      : DoseHero(
                          moment: current,
                          settled: settled,
                          day: day,
                          upNext: _upNext,
                          isCompact: true,
                          isPartial: day.unlisted.isNotEmpty,
                          onTaken: _markTaken,
                          onMore: _askAbout,
                          onOpenMedication: (dose) => _openPage(
                            MedicationDetailScreen(scheduleId: dose.scheduleId),
                          ),
                        ),
                ),
              ),
      ),
      if (inUse > 0)
        RemindersBuilder(
          builder: (context, reminders) =>
              reminders?.state == ReminderState.blocked
              ? const Padding(
                  padding: EdgeInsets.only(bottom: AppSpace.section),
                  child: BlockedRemindersNotice(),
                )
              : const SizedBox.shrink(),
        ),
      // The rows move when the card goes and when the list unfolds.
      if (inUse > 0 || day.doses.isNotEmpty)
        SettleTouches(
          trigger: (showsCard, _showWholeDay),
          child: _buildToday(context),
        ),
      // Before the first medication, the card above is the only way on.
      if (_medications.isNotEmpty || _hasDoseRecords) ...[
        if (inUse > 0 || day.doses.isNotEmpty)
          const SizedBox(height: AppSpace.section),
        GroupedSection(
          children: [
            if (_medications.isNotEmpty)
              GroupedRow(
                title: 'Medications and schedules',
                subtitle: [
                  [
                    if (inUse > 0) counted(inUse, 'medication'),
                    if (stopped > 0) '$stopped inactive',
                  ].join(', '),
                  if (repeated.isNotEmpty)
                    '${joinWords(repeated)} '
                        '${repeated.length == 1 ? 'is' : 'are'} listed more than '
                        'once',
                ].join('\n'),
                onTap: () => _open('/scheduleScreen'),
              ),
            GroupedRow(
              title: 'Dose history',
              onTap: () => _openPage(const DoseHistoryScreen()),
            ),
            const RemindersRow(),
            _summaryRow(),
          ],
        ),
      ],
      if (inUse > 0 || _hasDoseRecords) ...[
        const SizedBox(height: AppSpace.section),
        const SectionHeading(title: "This week's doses"),
        const SizedBox(height: AppSpace.s2),
        DoseDaysChart(
          days: day.week,
          now: DateTime.now(),
          onOpenDay: (day) => _openPage(DoseHistoryScreen(day: day)),
          onOpenDays: () => _openPage(const DoseHistoryScreen()),
        ),
      ],
    ];
  }

  Widget _buildFirstMedication(int stopped) => StatusCard(
    title: stopped == 0 ? 'No medications yet' : 'No active medications',
    lines: [
      stopped == 0
          ? 'Add your medications to start tracking your daily doses.'
          : "Add a medication, or resume tracking one you've used before.",
    ],
    icon: usesLargeText(context) ? null : AppIcons.medication,
    leadsWithActions: true,
    actions: [
      ModernButton(
        text: 'Add a medication',
        icon: AppIcons.add,
        prefersOneLine: true,
        onPressed: () => _open('/editScheduleScreen'),
      ),
    ],
  );

  Widget _buildToday(BuildContext context) {
    final doses = day.doses;
    final folded = !_showWholeDay && doses.length > _dosesShown + 1;
    final earlier = folded
        ? math.min(_firstDose, doses.length - _dosesShown)
        : 0;
    final visible = folded
        ? doses.sublist(earlier, earlier + _dosesShown)
        : doses;
    Widget unfoldRow(String title, IconData icon) => GroupedRow(
      title: title,
      trailing: Icon(
        icon,
        size: scaledIconSize(context, 18),
        color: context.colors.textTertiary,
      ),
      onTap: () {
        HapticUtils.selectionClick();
        setState(() => _showWholeDay = true);
      },
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeading(
          key: _today,
          title: "Today's medications",
          // The card gives the counts once the day is complete.
          description: doses.isEmpty || day.isRecorded
              ? null
              : recordedOfDay(
                  day.recordedCount,
                  doses.length,
                  isPartial: day.unlisted.isNotEmpty,
                ),
          action: TextActionButton(
            text: usesLargeText(context) ? 'Add a medication' : 'Add',
            semanticLabel: 'Add a medication',
            icon: AppIcons.add,
            onPressed: () => _open('/editScheduleScreen'),
          ),
        ),
        const SizedBox(height: AppSpace.heading),
        DoseList(
          doses: visible,
          onCard: dosesOnCard,
          isSettling: recorder.isSettling,
          // The heading counts every dose of the day, so the hidden ones are
          // named where they belong. With large text the row would push the open
          // doses out of view, and the last row opens the whole day.
          headers: [
            if (earlier > 0 && !usesLargeText(context))
              unfoldRow(
                'View ${counted(earlier, 'earlier dose')}',
                AppIcons.up,
              ),
          ],
          footers: [
            if (earlier + visible.length < doses.length ||
                (folded && usesLargeText(context)))
              unfoldRow('View all ${doses.length} doses', AppIcons.down),
            GroupedRow(title: 'Record a dose', onTap: _recordAnyDose),
          ],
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
                  _showView(TabView.medications);
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpace.s6),
      ],
      _shortened(const SectionHeading(title: 'Log symptoms')),
      const SizedBox(height: AppSpace.heading),
      SymptomShortcuts(
        onSaved: () => bringIntoView(() => _newest.currentContext),
      ),
      const SizedBox(height: AppSpace.section),
      if (_recent.isEmpty)
        const EmptyState(
          title: 'No symptom entries yet',
          body: 'Log a symptom to start building your history.',
        )
      else ...[
        SectionHeading(
          key: _newest,
          title: 'Recent symptoms',
          action: TextActionButton(
            text: 'View all',
            semanticLabel: 'View all symptoms',
            onPressed: () => _open('/logScreen'),
          ),
        ),
        const SizedBox(height: AppSpace.s1),
        for (final (index, moment) in _recent.indexed) ...[
          if (index > 0) const SizedBox(height: AppSpace.s2),
          SymptomMomentCard(
            key: ValueKey(moment.entries.first.id),
            moment,
            showsDay: true,
          ),
        ],
      ],
      const SizedBox(height: AppSpace.s6),
      GroupedSection(children: [_summaryRow()]),
      if (_recent.isNotEmpty) ...[
        const SizedBox(height: AppSpace.section),
        const SectionHeading(title: 'Symptom trends'),
        const SizedBox(height: AppSpace.heading),
        SymptomTrendCard(
          entries: _entries ??= singleton.readSymptoms(),
          now: now,
          comparison: insights.hasMeaningfulData ? insights.summary : null,
          sample: insights.sample,
        ),
      ],
    ];
  }

  Widget _summaryRow() => GroupedRow(
    title: 'Health summary',
    subtitle: 'To share with your doctor or keep for yourself',
    onTap: () => _openPage(const HealthSummaryScreen()),
  );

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
