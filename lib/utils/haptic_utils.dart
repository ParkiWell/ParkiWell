import 'package:flutter/services.dart';

/// Haptic feedback with one meaning per call, so the same event feels the
/// same on every screen.
class HapticUtils {
  HapticUtils._();

  /// A button or a row was pressed.
  static void lightImpact() => HapticFeedback.lightImpact();

  /// Something settled into place, such as a sheet or a moved object.
  static void mediumImpact() => HapticFeedback.mediumImpact();

  /// A choice changed: a tab, an option, or one step of a counter.
  static void selectionClick() => HapticFeedback.selectionClick();

  /// Work finished: a light tap, then a firmer one.
  static void success() {
    HapticFeedback.lightImpact();
    Future.delayed(
      const Duration(milliseconds: 110),
      HapticFeedback.mediumImpact,
    );
  }

  /// Something needs attention: two firm taps close together.
  static void error() {
    HapticFeedback.heavyImpact();
    Future.delayed(
      const Duration(milliseconds: 90),
      HapticFeedback.heavyImpact,
    );
  }

  /// The cloth unfurls at launch: three taps that grow, spread over about
  /// half a second.
  static void unfurl() {
    HapticFeedback.selectionClick();
    Future.delayed(
      const Duration(milliseconds: 180),
      HapticFeedback.lightImpact,
    );
    Future.delayed(
      const Duration(milliseconds: 420),
      HapticFeedback.mediumImpact,
    );
  }

  static void cardTap() => lightImpact();
}
