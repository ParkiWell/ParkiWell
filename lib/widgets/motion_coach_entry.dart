import 'package:flutter/material.dart';

import '../motion_coach/motion_analysis.dart' show motionCoachAvailable;
import '../motion_coach/motion_coach_home_screen.dart';
import '../utils/haptic_utils.dart';

/// Opens the Motion Coach home, where the device supports it.
void openMotionCoach(BuildContext context) {
  if (!motionCoachAvailable) return;
  HapticUtils.lightImpact();
  Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => const MotionCoachHomeScreen()),
  );
}
