import 'package:flutter/widgets.dart';

import '../theme/app_text_scaler.dart';

/// Applies the accessibility settings of the phone to the whole app.
///
/// Text grows by [AppTextScaler]. [MediaQueryData.disableAnimations] is true
/// when either platform asks for less motion: Android reports its setting as
/// `disableAnimations`, which [MediaQuery] passes on, and iOS reports Reduce
/// Motion as `reduceMotion`, which it does not.
class AccessibilityScope extends StatefulWidget {
  const AccessibilityScope({super.key, required this.child});

  final Widget child;

  @override
  State<AccessibilityScope> createState() => _AccessibilityScopeState();
}

class _AccessibilityScopeState extends State<AccessibilityScope>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAccessibilityFeatures() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final data = MediaQuery.of(context);
    final features =
        WidgetsBinding.instance.platformDispatcher.accessibilityFeatures;
    return MediaQuery(
      data: data.copyWith(
        disableAnimations: data.disableAnimations || features.reduceMotion,
        textScaler: AppTextScaler(data.textScaler),
      ),
      child: widget.child,
    );
  }
}
