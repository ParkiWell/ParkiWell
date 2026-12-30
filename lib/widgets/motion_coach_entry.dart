import 'package:flutter/material.dart';

import '../motion_coach/motion_analysis.dart' show motionCoachAvailable;
import '../motion_coach/motion_coach_home_screen.dart';

/// Opens the Motion Coach home, where the device supports it. The control that
/// calls it gives the haptic.
void openMotionCoach(BuildContext context) {
  if (!motionCoachAvailable) return;
  Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => const MotionCoachHomeScreen()),
  );
}
