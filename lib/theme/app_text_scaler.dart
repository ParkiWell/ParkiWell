import 'package:flutter/painting.dart';

/// Grows text the way iOS Dynamic Type does.
///
/// Body text and anything smaller follows the system setting in full. Larger
/// text is easier to read to begin with, so it grows less, and a title never
/// takes a screen for a few words. At the largest setting, 17 point body text
/// becomes about 53 points and a 30 point page title about 58.
///
/// Screens therefore set no limit of their own. They change their layout
/// instead: see `usesLargeText` and `AdaptiveRow`.
class AppTextScaler extends TextScaler {
  const AppTextScaler(this.system);

  final TextScaler system;

  /// Share of the extra growth that a size receives.
  static const List<(double, double)> _share = <(double, double)>[
    (17, 1),
    (20, 0.8),
    (22, 0.7),
    (28, 0.5),
    (34, 0.36),
    (58, 0.15),
  ];

  static double _shareOf(double size) {
    if (size <= _share.first.$1) return 1;
    for (int i = 1; i < _share.length; i += 1) {
      final (double end, double high) = _share[i];
      if (size > end) continue;
      final (double start, double low) = _share[i - 1];
      return low + (high - low) * (size - start) / (end - start);
    }
    return _share.last.$2;
  }

  @override
  double scale(double fontSize) {
    final double full = system.scale(fontSize);
    if (full <= fontSize) return full;
    return fontSize + (full - fontSize) * _shareOf(fontSize);
  }

  @override
  // Required by the interface until Flutter removes it.
  // ignore: deprecated_member_use
  double get textScaleFactor => system.textScaleFactor;

  @override
  bool operator ==(Object other) =>
      other is AppTextScaler && other.system == system;

  @override
  int get hashCode => Object.hash(AppTextScaler, system);
}
