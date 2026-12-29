import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/modern_button.dart';
import 'motion_coach_layout.dart';
import 'motion_exercise_catalog.dart';
import 'motion_reference_library.dart';
import 'motion_report_framing.dart';

/// Asks where the video comes from. Returns null when the sheet closes
/// without a choice.
Future<ImageSource?> showVideoSourceSheet(
  BuildContext context,
  MotionExerciseDefinition exercise, {
  MotionReferenceLibrary? library,
}) {
  HapticUtils.lightImpact();
  return showModalBottomSheet<ImageSource>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    clipBehavior: Clip.antiAlias,
    constraints: const BoxConstraints(maxWidth: motionContentMaxWidth),
    builder: (BuildContext context) => SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpace.gutter,
          4,
          AppSpace.gutter,
          AppSpace.gutter,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Semantics(
              header: true,
              child: Text(
                'Analyze a video',
                style: Theme.of(context).textTheme.headlineMedium,
              ),
            ),
            const SizedBox(height: AppSpace.s4),
            MotionReportFraming(
              exercise: exercise,
              library: library,
              lines: const <String>[
                'Record your whole body from the front, with the phone on a '
                    'stable surface.',
              ],
            ),
            const SizedBox(height: AppSpace.s6),
            ModernButton(
              text: 'Choose a video',
              icon: AppIcons.photoLibrary,
              onPressed: () => Navigator.pop(context, ImageSource.gallery),
            ),
            const SizedBox(height: AppSpace.s3),
            ModernButton(
              text: 'Record a video',
              icon: AppIcons.video,
              isOutlined: true,
              onPressed: () => Navigator.pop(context, ImageSource.camera),
            ),
          ],
        ),
      ),
    ),
  );
}
