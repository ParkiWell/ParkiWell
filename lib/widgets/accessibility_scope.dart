import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_text_scaler.dart';
import '../theme/app_theme.dart';

/// Whether surfaces must be opaque: under Increase Contrast, and under Reduce
/// Transparency on iOS.
bool usesSolidSurfaces(BuildContext context) =>
    MediaQuery.highContrastOf(context) ||
    (context.dependOnInheritedWidgetOfExactType<_ReduceTransparency>()?.isOn ??
        false);

/// Applies the accessibility settings of the phone to the whole app.
///
/// - Text grows by [AppTextScaler].
/// - [MediaQueryData.disableAnimations] is true when either platform asks for
///   less motion: Android reports its setting as `disableAnimations`, which
///   [MediaQuery] passes on, and iOS reports Reduce Motion as `reduceMotion`,
///   which it does not.
/// - Bold Text makes each weight of the theme one step heavier. Flutter would
///   set every text to one weight, which makes a title lighter and a selected
///   label the same as the others.
/// - Reduce Transparency reaches [usesSolidSurfaces]. Flutter does not report
///   this setting, so the iOS runner sends it.
class AccessibilityScope extends StatefulWidget {
  const AccessibilityScope({super.key, required this.child});

  final Widget child;

  @override
  State<AccessibilityScope> createState() => _AccessibilityScopeState();
}

class _AccessibilityScopeState extends State<AccessibilityScope>
    with WidgetsBindingObserver {
  /// `AppDelegate.swift` answers `reduceTransparency` with a boolean, and calls
  /// the same method with the new value when the setting changes.
  static const _channel = MethodChannel('parkiwell/accessibility');

  bool _reducesTransparency = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'reduceTransparency') {
        _setReduceTransparency(call.arguments == true);
      }
    });
    // The first frame does not wait for the answer.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => unawaited(_readReduceTransparency()),
    );
  }

  Future<void> _readReduceTransparency() async {
    try {
      final isOn = await _channel.invokeMethod<bool>('reduceTransparency');
      _setReduceTransparency(isOn ?? false);
    } on MissingPluginException {
      // Only iOS has the setting.
    } on PlatformException {
      // Glass stays readable without it.
    }
  }

  void _setReduceTransparency(bool isOn) {
    if (!mounted || isOn == _reducesTransparency) return;
    setState(() => _reducesTransparency = isOn);
  }

  @override
  void dispose() {
    _channel.setMethodCallHandler(null);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAccessibilityFeatures() => setState(() {});

  /// The scope rebuilds on each frame of the keyboard, and a theme is slow to
  /// make.
  final Map<(Brightness, bool), ThemeData> _boldThemes = {};

  ThemeData _boldTheme(Brightness brightness, {required bool highContrast}) =>
      _boldThemes[(brightness, highContrast)] ??= switch ((
        brightness,
        highContrast,
      )) {
        (Brightness.light, false) => AppTheme.lightTheme(bold: true),
        (Brightness.light, true) => AppTheme.highContrastLightTheme(bold: true),
        (Brightness.dark, false) => AppTheme.darkTheme(bold: true),
        (Brightness.dark, true) => AppTheme.highContrastDarkTheme(bold: true),
      };

  @override
  Widget build(BuildContext context) {
    final data = MediaQuery.of(context);
    final theme = Theme.of(context);
    final features =
        WidgetsBinding.instance.platformDispatcher.accessibilityFeatures;
    return MediaQuery(
      data: data.copyWith(
        disableAnimations: data.disableAnimations || features.reduceMotion,
        textScaler: AppTextScaler(data.textScaler),
        boldText: false,
      ),
      child: Theme(
        data: data.boldText
            ? _boldTheme(theme.brightness, highContrast: data.highContrast)
            : theme,
        child: _ReduceTransparency(
          isOn: _reducesTransparency,
          child: widget.child,
        ),
      ),
    );
  }
}

class _ReduceTransparency extends InheritedWidget {
  const _ReduceTransparency({required this.isOn, required super.child});

  final bool isOn;

  @override
  bool updateShouldNotify(_ReduceTransparency oldWidget) =>
      oldWidget.isOn != isOn;
}
