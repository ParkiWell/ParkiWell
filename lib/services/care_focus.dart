import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// What a person said they want help with during setup. Home leads with
/// the first focus that has something to do.
enum CareFocus { medications, symptoms, movement, speech }

/// The saved care focus of this device.
class CareFocusStore extends ChangeNotifier {
  CareFocusStore._();

  static final CareFocusStore shared = CareFocusStore._();

  static const String storageKey = 'parkiwell_care_focus_v1';

  Set<CareFocus> _selected = const {};

  /// Empty when the person made no choice.
  Set<CareFocus> get selected => _selected;

  bool includes(CareFocus focus) => _selected.contains(focus);

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final names = prefs.getStringList(storageKey) ?? const <String>[];
    _selected = {
      for (final focus in CareFocus.values)
        if (names.contains(focus.name)) focus,
    };
    notifyListeners();
  }

  Future<void> save(Set<CareFocus> focus) async {
    _selected = Set.unmodifiable(focus);
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(storageKey, [
      for (final item in focus) item.name,
    ]);
  }

  /// Forgets the choice, for sign-out and account deletion.
  Future<void> clear() => save(const {});
}
