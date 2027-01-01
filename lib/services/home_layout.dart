/// What each page shows first, worked out from the saved priorities alone.
///
/// The records and the time of day are deliberately no input here. They change
/// what a section says and never where it is, so that a button stays where the
/// hand expects it. `TodayPlan` has the part that follows the day.
library;

import '../utils/app_tab.dart' show TabView;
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

class HomeLayout {
  const HomeLayout._({
    required this.lead,
    required this.tiles,
    required this.weekRows,
    required this.practiceKinds,
    required this.healthView,
    required this.detailsNextDose,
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
          ? TabView.symptoms
          : TabView.medications,
      detailsNextDose: priorities.includes(CareFocus.medications),
    );
  }

  /// The areas that can be important besides the first one. An area that already
  /// comes next is left out, because choosing it would do nothing. One that is
  /// chosen stays, so that the person can turn it off.
  static List<CareFocus> othersBeside(Priorities priorities) {
    final first = priorities.first;
    String placesOf(Set<CareFocus> chosen) {
      final layout = HomeLayout.of(Priorities(chosen: chosen, first: first));
      return '${layout.tiles} ${layout.weekRows} ${layout.detailsNextDose}';
    }

    return [
      for (final area in CareFocus.values)
        if (area != first &&
            (first == null ||
                priorities.includes(area) ||
                placesOf({first, area}) != placesOf({first})))
          area,
    ];
  }

  final HomeLead lead;
  final List<HomeTile> tiles;

  /// The areas of the section about this week.
  final List<CareFocus> weekRows;

  /// Movement and speech in the order in which Practice shows their goals and
  /// their videos.
  final List<CareFocus> practiceKinds;

  /// The view with which Health opens.
  final TabView healthView;

  /// Whether the card at the top says more about the next dose while no dose
  /// needs a record.
  final bool detailsNextDose;

  /// Whether Motion Coach has a card of its own below the tiles.
  bool get hasMotionCoachCard => lead != HomeLead.movement;

  /// Whether Practice leads with a speech session. Otherwise Motion Coach
  /// leads.
  bool get leadsWithSpeech => lead == HomeLead.speech;
}
