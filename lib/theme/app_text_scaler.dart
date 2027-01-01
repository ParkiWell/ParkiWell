import 'package:flutter/painting.dart';

/// Grows text with the setting of the phone and keeps the order of importance.
///
/// Body text and anything smaller follows the setting in full up to twice its
/// size, the growth that WCAG 1.4.4 asks for. Above that it grows slowly, to
/// about 2.15 times at the largest setting of iOS. A line of a narrow phone
/// then still holds four or five words, and a button stays in the first view
/// together with the text that it belongs to.
///
/// Larger text is easier to read to begin with, so it grows less. A title stays
/// larger than the text below it at every setting.
///
/// Screens set no limit of their own. They change their layout instead: see
/// `usesLargeText` and `AdaptiveRow`.
class AppTextScaler extends TextScaler {
  const AppTextScaler(this.system);

  final TextScaler system;

  /// The size up to which text follows the setting in full, as a share of its
  /// ordinary size.
  static const double _full = 2;

  /// Share of the growth above [_full] that is left.
  static const double _rest = 0.135;

  /// Share of the extra growth that a size receives.
  static const List<(double, double)> _share = <(double, double)>[
    (17, 1),
    (20, 0.8),
    (23, 0.66),
    (27, 0.5),
    (34, 0.34),
    (56, 0.15),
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
    final double wanted = system.scale(fontSize);
    if (wanted <= fontSize) return wanted;
    final double limit = fontSize * _full;
    final double grown = wanted <= limit
        ? wanted
        : limit + (wanted - limit) * _rest;
    return fontSize + (grown - fontSize) * _shareOf(fontSize);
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
