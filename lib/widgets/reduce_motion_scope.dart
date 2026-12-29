import 'package:flutter/widgets.dart';

/// Makes [MediaQueryData.disableAnimations] true when iOS asks for less
/// motion.
///
/// Android reports its setting as `disableAnimations`, which [MediaQuery]
/// passes on. iOS reports Reduce Motion as `reduceMotion`, which it does not.
/// Below this widget one check covers both.
class ReduceMotionScope extends StatefulWidget {
  const ReduceMotionScope({super.key, required this.child});

  final Widget child;

  @override
  State<ReduceMotionScope> createState() => _ReduceMotionScopeState();
}

class _ReduceMotionScopeState extends State<ReduceMotionScope>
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
      ),
      child: widget.child,
    );
  }
}
