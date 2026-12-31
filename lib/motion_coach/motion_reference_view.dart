import 'dart:async';

import 'package:flutter/material.dart';

import '../services/app_logger.dart';
import 'motion_demonstration_view.dart';
import 'motion_exercise_catalog.dart';
import 'motion_reference_library.dart';

/// The recorded reference loop of an exercise, for the camera session.
///
/// Every other page draws a `MotionFigure`.
class MotionReferenceView extends StatefulWidget {
  const MotionReferenceView({
    super.key,
    required this.exercise,
    this.library,
    this.playing = true,
  });

  final MotionExerciseDefinition exercise;
  final MotionReferenceLibrary? library;
  final bool playing;

  @override
  State<MotionReferenceView> createState() => _MotionReferenceViewState();
}

class _MotionReferenceViewState extends State<MotionReferenceView> {
  MotionDemonstrationLoop? _loop;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(MotionReferenceView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.exercise.exerciseId == widget.exercise.exerciseId) return;
    _loop = null;
    unawaited(_load());
  }

  Future<void> _load() async {
    final int generation = ++_generation;
    try {
      final loop = await (widget.library ?? MotionReferenceLibrary.shared)
          .loadDemonstration(widget.exercise.exerciseId);
      if (mounted && generation == _generation) setState(() => _loop = loop);
    } on Object catch (error, stackTrace) {
      AppLogger().warning(
        'Guide for ${widget.exercise.exerciseId} failed to load',
        error,
        stackTrace,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final loop = _loop;
    if (loop == null) return const SizedBox.expand();
    return MotionDemonstrationView(
      loop: loop,
      playing: widget.playing,
      onDark: true,
    );
  }
}
