/// The tabs of the app, in the order in which the bar shows them.
enum AppTab { home, health, practice, community, profile }

/// The views of the tabs that have several. A link to records names one, so the
/// tab opens with the records and not with its usual view.
enum TabView {
  medications(AppTab.health),
  symptoms(AppTab.health),
  practicePlan(AppTab.practice),
  practiceHistory(AppTab.practice);

  const TabView(this.tab);

  final AppTab tab;

  /// The views of [tab], in the order in which its control shows them.
  static List<TabView> of(AppTab tab) => [
    for (final view in values)
      if (view.tab == tab) view,
  ];
}
