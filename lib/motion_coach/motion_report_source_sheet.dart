import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/haptic_utils.dart';
import '../widgets/app_modal.dart';
import '../widgets/modern_button.dart';
import '../widgets/sheet_frame.dart';
import 'motion_exercise_catalog.dart';
import 'motion_report_framing.dart';

/// Asks where the video comes from. Returns null when the sheet closes
/// without a choice.
Future<ImageSource?> showVideoSourceSheet(
  BuildContext context,
  MotionExerciseDefinition exercise,
) {
  HapticUtils.lightImpact();
  return showAppSheet<ImageSource>(
    context: context,
    builder: (BuildContext context) => SheetFrame.long(
      title: 'Analyze a video',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          MotionReportFraming(
            exercise: exercise,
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
  );
}
