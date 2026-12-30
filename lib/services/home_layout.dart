/// What each page shows first, worked out from the saved priorities alone.
///
/// The records and the time of day are deliberately no input here. They change
/// what a section says and never where it is, so that a button stays where the
/// hand expects it. `TodayPlan` has the part that follows the day.
library;

import 'care_focus.dart';

/// The section below the medications at the top of Home.
enum HomeLead {
  /// A Motion Coach exercise. Also the lead without a first priority.
  movement,

  /// The medications at the top are larger, with the doses left today and the
  /// ways to the history and the reminders. No other section follows them.
  medications,
  symptoms,
  speech,
}

enum HomeTile {
  logSymptom(CareFocus.symptoms),
  movementVideos(CareFocus.movement),
  speechVideos(CareFocus.speech);

  const HomeTile(this.area);

  final CareFocus area;
}

/// The two views of Health.
enum HealthView { medications, symptoms }

class HomeLayout {
  const HomeLayout._({
    required this.lead,
    required this.tiles,
    required this.weekRows,
    required this.practiceKinds,
    required this.healthView,
  });

  factory HomeLayout.of(Priorities priorities) {
    final lead = switch (priorities.first) {
      CareFocus.medications => HomeLead.medications,
      CareFocus.symptoms => HomeLead.symptoms,
      CareFocus.speech => HomeLead.speech,
      CareFocus.movement || null => HomeLead.movement,
    };
    // The lead section already has the action of its tile. The videos stay when
    // movement leads, because Motion Coach leads then and not they.
    final led = switch (lead) {
      HomeLead.symptoms => HomeTile.logSymptom,
      HomeLead.speech => HomeTile.speechVideos,
      HomeLead.movement || HomeLead.medications => null,
    };
    return HomeLayout._(
      lead: lead,
      tiles: [
        for (final tile in priorities.order(
          HomeTile.values,
          (tile) => tile.area,
        ))
          if (tile != led) tile,
      ],
      weekRows: priorities.order(CareFocus.values, (area) => area),
      practiceKinds: priorities.order(const [
        CareFocus.movement,
        CareFocus.speech,
      ], (area) => area),
      healthView: lead == HomeLead.symptoms
          ? HealthView.symptoms
          : HealthView.medications,
    );
  }

  final HomeLead lead;
  final List<HomeTile> tiles;

  /// The areas of the section about this week.
  final List<CareFocus> weekRows;

  /// Movement and speech in the order in which Practice shows their goals and
  /// their videos.
  final List<CareFocus> practiceKinds;

  /// The view with which Health opens.
  final HealthView healthView;

  /// Whether Motion Coach has a card of its own below the tiles.
  bool get hasMotionCoachCard => lead != HomeLead.movement;

  /// Whether Practice leads with a speech session. Otherwise Motion Coach
  /// leads.
  bool get leadsWithSpeech => lead == HomeLead.speech;
}
