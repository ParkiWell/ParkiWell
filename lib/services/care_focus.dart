import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// An area that a person can choose as a health priority, in the standard order
/// of the app.
enum CareFocus { medications, symptoms, movement, speech }

/// The areas that matter to a person: one that comes first, and others without
/// an order between them.
///
/// Priorities decide the order of Home, Health, and Practice. They never hide
/// anything, and they say nothing about weekly goals.
@immutable
class Priorities {
  const Priorities({this.chosen = const {}, CareFocus? first}) : _first = first;

  static const Priorities none = Priorities();

  /// Empty when the person made no choice.
  final Set<CareFocus> chosen;
  final CareFocus? _first;

  /// The area that comes first, or null for the standard order.
  ///
  /// A single choice needs no second answer. Several choices without a first
  /// one come from an earlier version, which did not ask.
  CareFocus? get first => chosen.length == 1
      ? chosen.single
      : chosen.contains(_first)
      ? _first
      : null;

  bool includes(CareFocus focus) => chosen.contains(focus);

  /// [items] in the order of these priorities: the first area, then the other
  /// chosen ones, then the rest. Equal items keep their order.
  List<T> order<T>(List<T> items, CareFocus Function(T item) areaOf) {
    int rank(T item) {
      final area = areaOf(item);
      if (area == first) return 0;
      return includes(area) ? 1 : 2;
    }

    return [
      for (var place = 0; place < 3; place++)
        for (final item in items)
          if (rank(item) == place) item,
    ];
  }
}

/// The saved health priorities. They stay on this device.
class CareFocusStore extends ChangeNotifier {
  CareFocusStore._();

  static final CareFocusStore shared = CareFocusStore._();

  static const String storageKey = 'parkiwell_care_focus_v1';

  /// The area that comes first. Earlier versions do not know this key and still
  /// read the other one.
  static const String firstKey = 'parkiwell_care_focus_first_v1';

  /// Set while Home asks a person who signed in again to choose again.
  static const String askAgainKey = 'parkiwell_care_focus_ask_again_v1';

  Priorities _priorities = Priorities.none;
  bool _asksAgain = false;

  /// Whether the priorities and the weekly goals of this person were lost with
  /// a sign-out. They stay on the device and do not return from the account.
  bool get asksAgain => _asksAgain;

  Priorities get priorities => _priorities;
  Set<CareFocus> get selected => _priorities.chosen;

  /// See [Priorities.first].
  CareFocus? get first => _priorities.first;

  bool includes(CareFocus focus) => _priorities.includes(focus);

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final names = prefs.getStringList(storageKey) ?? const <String>[];
    _priorities = Priorities(
      chosen: Set.unmodifiable({
        for (final focus in CareFocus.values)
          if (names.contains(focus.name)) focus,
      }),
      first: CareFocus.values.asNameMap()[prefs.getString(firstKey)],
    );
    _asksAgain = prefs.getBool(askAgainKey) ?? false;
    notifyListeners();
  }

  /// Asks for the choice again on Home, or stops asking.
  Future<void> setAsksAgain(bool value) async {
    if (value == _asksAgain) return;
    _asksAgain = value;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    value
        ? await prefs.setBool(askAgainKey, true)
        : await prefs.remove(askAgainKey);
  }

  /// Saves the [chosen] areas and the one that comes [first]. A [first] that is
  /// not among them is ignored, so an interrupted save does no harm.
  Future<void> save(Set<CareFocus> chosen, {CareFocus? first}) async {
    _priorities = Priorities(chosen: Set.unmodifiable(chosen), first: first);
    notifyListeners();
    await setAsksAgain(false);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(storageKey, [
      for (final item in chosen) item.name,
    ]);
    first == null
        ? await prefs.remove(firstKey)
        : await prefs.setString(firstKey, first.name);
  }

  /// Forgets the choice, for sign-out and account deletion.
  Future<void> clear() async {
    _priorities = Priorities.none;
    _asksAgain = false;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(storageKey);
    await prefs.remove(firstKey);
    await prefs.remove(askAgainKey);
  }
}
